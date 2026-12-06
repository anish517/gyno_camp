// ignore_for_file: avoid_print
import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:image/image.dart' as img;

import 'gemini_proxy.dart';

/// Supported server-side cloud OCR routing modes (selected via `OCR_PROVIDER`).
enum OcrProvider {
  gemini,
  claude,
  claudeThenGemini,
}

/// Extracted JSON response paired with which upstream provider/model/mode served it.
class OcrExtractionResult {
  final String text;
  final String provider;
  final String? model;
  final String? mode;
  final bool usedFallback;

  const OcrExtractionResult({
    required this.text,
    required this.provider,
    this.model,
    this.mode,
    this.usedFallback = false,
  });
}

/// Routes Yellow Form OCR requests between [GeminiProxy] and [ClaudeProxy].
///
/// The Flutter client contract remains identical across providers: identical input
/// validation, identical server prompt, identical JSON schema, and identical HTTP
/// response envelope (`{'success': true, 'text': ...}`).
class OcrProviderRouter {
  final OcrProvider provider;
  final GeminiProxy gemini;
  final GeminiProxy? geminiFallback;
  final ClaudeProxy claude;

  const OcrProviderRouter({
    required this.provider,
    required this.gemini,
    required this.claude,
    this.geminiFallback,
  });

  static OcrProvider parse(String? raw) {
    final norm = (raw ?? '').trim().toLowerCase();
    return switch (norm) {
      'claude' || 'anthropic' => OcrProvider.claude,
      'claude_then_gemini' || 'claude-gemini' || 'claude_gemini' => OcrProvider.claudeThenGemini,
      _ => OcrProvider.gemini,
    };
  }

  /// Extracts form JSON text using the configured provider / fallback chain.
  Future<OcrExtractionResult> extractTextWithMeta({
    required String imageBase64,
    required String mimeType,
    required int pageNumber,
  }) async {
    switch (provider) {
      case OcrProvider.gemini:
        final gRes = await gemini.extractTextWithMeta(
          imageBase64: imageBase64,
          mimeType: mimeType,
          pageNumber: pageNumber,
        );
        return OcrExtractionResult(
          text: gRes.text,
          provider: 'gemini',
          model: gRes.model,
          mode: gRes.mode,
          usedFallback: false,
        );

      case OcrProvider.claude:
        return claude.extractTextWithMeta(
          imageBase64: imageBase64,
          mimeType: mimeType,
          pageNumber: pageNumber,
        );

      case OcrProvider.claudeThenGemini:
        final fallbackProxy = geminiFallback ?? gemini;
        if (!claude.isConfigured) {
          print('! [ocr] ANTHROPIC_API_KEY not configured — using Gemini fallback');
          final gRes = await fallbackProxy.extractTextWithMeta(
            imageBase64: imageBase64,
            mimeType: mimeType,
            pageNumber: pageNumber,
          );
          return OcrExtractionResult(
            text: gRes.text,
            provider: 'gemini',
            model: gRes.model,
            mode: gRes.mode,
            usedFallback: true,
          );
        }
        try {
          return await claude.extractTextWithMeta(
            imageBase64: imageBase64,
            mimeType: mimeType,
            pageNumber: pageNumber,
          );
        } on GeminiProxyException catch (e) {
          // Propagate client input validation errors directly without wasting a Gemini call.
          if (e.code.startsWith('BAD_')) rethrow;
          print('! [ocr] Claude failed (${e.code}) — falling back to Gemini');
          final gRes = await fallbackProxy.extractTextWithMeta(
            imageBase64: imageBase64,
            mimeType: mimeType,
            pageNumber: pageNumber,
          );
          return OcrExtractionResult(
            text: gRes.text,
            provider: 'gemini',
            model: gRes.model,
            mode: gRes.mode,
            usedFallback: true,
          );
        }
    }
  }

  /// Drop-in text-only convenience wrapper matching [GeminiProxy.extractText].
  Future<String> extractText({
    required String imageBase64,
    required String mimeType,
    required int pageNumber,
  }) async {
    final result = await extractTextWithMeta(
      imageBase64: imageBase64,
      mimeType: mimeType,
      pageNumber: pageNumber,
    );
    return result.text;
  }
}

/// Server-side Anthropic Claude Messages API client for Yellow Form OCR.
///
/// The Anthropic API key exists ONLY here (read from the server environment).
/// Reuses [GeminiProxy]'s server-owned prompt, JSON sanitizer, input limits,
/// and [GeminiProxyException] contract so callers behave identically.
class ClaudeProxy {
  final http.Client _client;
  final String? Function() _apiKeyProvider;
  final List<String> models;
  final Duration requestTimeout;
  final Duration totalDeadline;
  final int maxTokens;
  final int? thinkingBudgetTokens;
  final Duration Function(int attempt) retryDelay;

  static final Uri _messagesEndpoint = Uri.parse('https://api.anthropic.com/v1/messages');
  static const String anthropicVersion = '2023-06-01';

  /// Active Claude vision failover chain (overridable via `CLAUDE_OCR_MODELS`).
  static const List<String> defaultModels = [
    'claude-sonnet-5-5',
    'claude-haiku-5-5',
  ];

  static final GeminiProxy _promptOwner = GeminiProxy(apiKeyProvider: () => null);

  ClaudeProxy({
    http.Client? client,
    String? Function()? apiKeyProvider,
    List<String>? models,
    this.requestTimeout = const Duration(seconds: 30),
    this.totalDeadline = const Duration(seconds: 45),
    this.maxTokens = 16000,
    int? thinkingBudgetTokens,
    Duration Function(int attempt)? retryDelay,
  })  : _client = client ?? http.Client(),
        _apiKeyProvider = apiKeyProvider ?? _readApiKeyFromEnvironment,
        models = models ?? _readModelsFromEnvironment() ?? defaultModels,
        thinkingBudgetTokens = _normalizeThinkingBudget(
          thinkingBudgetTokens ?? _readThinkingBudgetFromEnvironment(),
        ),
        retryDelay = retryDelay ?? ((attempt) => Duration(milliseconds: attempt * 1500));

  static int? _readThinkingBudgetFromEnvironment() =>
      int.tryParse(Platform.environment['CLAUDE_OCR_THINKING_BUDGET']?.trim() ?? '');

  static int? _normalizeThinkingBudget(int? raw) {
    if (raw == null || raw < 1024) return null;
    return raw;
  }

  static String? _readApiKeyFromEnvironment() => Platform.environment['ANTHROPIC_API_KEY'];

  static List<String>? _readModelsFromEnvironment() {
    final raw = Platform.environment['CLAUDE_OCR_MODELS']?.trim();
    if (raw == null || raw.isEmpty) return null;
    final parsed = raw
        .split(',')
        .map((m) => m.trim())
        .where((m) => m.isNotEmpty)
        .toList();
    return parsed.isNotEmpty ? parsed : null;
  }

  String? get _apiKey {
    final key = _apiKeyProvider();
    if (key == null) return null;
    final trimmed = key.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  bool get isConfigured => _apiKey != null;

  /// Reuses the exact server-owned Yellow Form extraction prompt from [GeminiProxy].
  String buildPrompt(int pageNumber) => _promptOwner.buildPrompt(pageNumber);

  /// Calls Claude Messages API and returns clean JSON text + provider/model metadata.
  Future<OcrExtractionResult> extractTextWithMeta({
    required String imageBase64,
    required String mimeType,
    required int pageNumber,
  }) async {
    final apiKey = _apiKey;
    if (apiKey == null) {
      throw const GeminiProxyException(
        503,
        'OCR_NOT_CONFIGURED',
        'OCR service is not configured on the server.',
      );
    }
    if (apiKey.startsWith('apikey_')) {
      print(
        '! [ocr] ANTHROPIC_API_KEY starts with "apikey_" — that is an Anthropic Key ID, '
        'not a callable secret key ("sk-ant-..."). Copy/create the secret key from console.anthropic.com.',
      );
      throw const GeminiProxyException(502, 'OCR_UPSTREAM', 'OCR service error.');
    }
    if (!GeminiProxy.allowedMimeTypes.contains(mimeType)) {
      throw const GeminiProxyException(400, 'BAD_MIME', 'Unsupported image type.');
    }
    if (pageNumber < 0 || pageNumber > 2) {
      throw const GeminiProxyException(400, 'BAD_PAGE', 'pageNumber must be 0, 1 or 2.');
    }
    if (imageBase64.isEmpty || imageBase64.length > GeminiProxy.maxImageBase64Chars) {
      throw const GeminiProxyException(413, 'BAD_IMAGE', 'Image is missing or too large.');
    }

    final promptText = buildPrompt(pageNumber);
    final headers = <String, String>{
      'content-type': 'application/json',
      'x-api-key': apiKey,
      'anthropic-version': anthropicVersion,
    };

    final attempt = await _sendWithRetryAndFailover(
      headers: headers,
      promptText: promptText,
      imageBase64: imageBase64,
      mimeType: mimeType,
    );

    final response = attempt.response;
    if (response.statusCode != 200) {
      print('! [ocr] Claude upstream status ${response.statusCode}');
      final errBody = response.body.length > 500
          ? response.body.substring(0, 500)
          : response.body;
      print('! [ocr] Claude upstream body: $errBody');
      if (response.statusCode == 429 ||
          response.statusCode == 529 ||
          response.statusCode == 503) {
        throw const GeminiProxyException(
          503,
          'OCR_BUSY',
          'OCR service is busy. Please retry shortly.',
        );
      }
      throw const GeminiProxyException(502, 'OCR_UPSTREAM', 'OCR service error.');
    }

    final parsed = _parseModelJsonResponse(response.body);
    if (parsed.isEmptyCandidate) {
      throw const GeminiProxyException(502, 'OCR_EMPTY', 'OCR service returned no result.');
    }
    if (parsed.validJsonText == null || parsed.stopReason == 'max_tokens') {
      throw const GeminiProxyException(
        502,
        'OCR_PARSE',
        'OCR response was cut off or unreadable. Please retry.',
      );
    }

    return OcrExtractionResult(
      text: parsed.validJsonText!,
      provider: 'claude',
      model: attempt.model,
      mode: attempt.mode,
      usedFallback: false,
    );
  }

  /// Calls Claude and returns the raw validated JSON string.
  Future<String> extractText({
    required String imageBase64,
    required String mimeType,
    required int pageNumber,
  }) async {
    final result = await extractTextWithMeta(
      imageBase64: imageBase64,
      mimeType: mimeType,
      pageNumber: pageNumber,
    );
    return result.text;
  }

  String _encodeRequestBody({
    required String model,
    required String promptText,
    required String imageBase64,
    required String mimeType,
    required bool includeSchema,
    required bool includeThinking,
  }) {
    final useThinking = includeThinking && thinkingBudgetTokens != null;
    final effectiveMaxTokens = useThinking && maxTokens <= thinkingBudgetTokens!
        ? thinkingBudgetTokens! + 8192
        : maxTokens;
    return jsonEncode({
      'model': model,
      'max_tokens': effectiveMaxTokens,
      if (useThinking)
        'thinking': {
          'type': 'enabled',
          'budget_tokens': thinkingBudgetTokens,
        }
      else
        'temperature': 0,
      if (includeSchema)
        'output_config': {
          'format': {
            'type': 'json_schema',
            'schema': _yellowFormJsonSchema,
          },
        },
      'messages': [
        {
          'role': 'user',
          'content': [
            {
              'type': 'image',
              'source': {
                'type': 'base64',
                'media_type': mimeType,
                'data': imageBase64,
              },
            },
            {
              'type': 'text',
              'text': promptText,
            },
          ],
        },
      ],
    });
  }

  static ({String base64, String mimeType})? _resizeBase64Image(String imageBase64) {
    try {
      final rawBytes = base64Decode(imageBase64);
      final rawDecoded = img.decodeImage(rawBytes);
      if (rawDecoded == null) return null;
      final oriented = img.bakeOrientation(rawDecoded);
      for (final step in const [
        (maxDim: 2000, quality: 90),
        (maxDim: 1568, quality: 84),
        (maxDim: 1280, quality: 76),
      ]) {
        final target = (oriented.width > step.maxDim || oriented.height > step.maxDim)
            ? img.copyResize(
                oriented,
                width: oriented.width > oriented.height ? step.maxDim : null,
                height: oriented.height >= oriented.width ? step.maxDim : null,
              )
            : oriented;
        final jpg = Uint8List.fromList(img.encodeJpg(target, quality: step.quality));
        final outB64 = base64Encode(jpg);
        if (outB64.length < imageBase64.length) {
          return (base64: outB64, mimeType: 'image/jpeg');
        }
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  Future<({http.Response response, String model, String mode})> _sendWithRetryAndFailover({
    required Map<String, String> headers,
    required String promptText,
    required String imageBase64,
    required String mimeType,
  }) async {
    http.Response? lastResponse;
    String lastModel = models.isNotEmpty ? models.first : '';
    String lastMode = thinkingBudgetTokens != null ? 'schema+thinking' : 'schema';
    Object? lastError;
    var sawTimeout = false;
    final deadlineAt = DateTime.now().add(totalDeadline);

    var activeBase64 = imageBase64;
    var activeMime = mimeType;
    var hasResizedImage = false;

    for (final model in models) {
      if (!DateTime.now().isBefore(deadlineAt)) break;
      lastModel = model;
      var attempts = 0;
      var useSchema = true;
      var useThinking = thinkingBudgetTokens != null;

      while (attempts < 2) {
        final remaining = deadlineAt.difference(DateTime.now());
        if (remaining <= Duration.zero) break;
        final attemptTimeout =
            remaining < requestTimeout ? remaining : requestTimeout;
        attempts++;

        final activeMode = useSchema
            ? (useThinking ? 'schema+thinking' : 'schema')
            : (useThinking ? 'prompt-json+thinking' : 'prompt-json');
        lastMode = activeMode;

        final body = _encodeRequestBody(
          model: model,
          promptText: promptText,
          imageBase64: activeBase64,
          mimeType: activeMime,
          includeSchema: useSchema,
          includeThinking: useThinking,
        );

        try {
          final res = await _client
              .post(_messagesEndpoint, headers: headers, body: body)
              .timeout(attemptTimeout);

          if (res.statusCode == 200) {
            final parsed = _parseModelJsonResponse(res.body);
            if (parsed.validJsonText != null && parsed.stopReason != 'max_tokens') {
              return (response: res, model: model, mode: activeMode);
            }
            lastResponse = res;
            print(
              '! [ocr] Claude model $model ($activeMode) returned incomplete/non-JSON output '
              '(stopReason=${parsed.stopReason ?? "unknown"}, empty=${parsed.isEmptyCandidate}) — retrying/failing over',
            );
            if (attempts < 2) {
              final delay = retryDelay(attempts);
              if (delay > Duration.zero) {
                if (deadlineAt.difference(DateTime.now()) <= delay) break;
                await Future<void>.delayed(delay);
              }
              continue;
            }
            break;
          }

          lastResponse = res;
          final lowerBody = res.body.toLowerCase();

          // Auth / billing failures apply to every model — fail fast.
          if (res.statusCode == 401 ||
              (res.statusCode == 403 &&
                  (lowerBody.contains('authentication') ||
                      lowerBody.contains('invalid') ||
                      lowerBody.contains('api-key') ||
                      lowerBody.contains('api_key')))) {
            return (response: res, model: model, mode: activeMode);
          }

          // Model alias not found — fail over immediately to next model.
          if (res.statusCode == 404 || lowerBody.contains('not_found_error')) {
            break;
          }

          // Thinking rejected by model/endpoint -> drop thinking cleanly and keep schema.
          if (res.statusCode == 400 &&
              useThinking &&
              (lowerBody.contains('thinking') || lowerBody.contains('budget_tokens'))) {
            useThinking = false;
            attempts--;
            continue;
          }

          // Schema rejected by model/endpoint -> degrade gracefully to prompt-only JSON.
          if (res.statusCode == 400 &&
              useSchema &&
              (lowerBody.contains('output_config') ||
                  lowerBody.contains('json_schema') ||
                  lowerBody.contains('format') ||
                  lowerBody.contains('schema'))) {
            useSchema = false;
            attempts--;
            continue;
          }

          // Image exceeds upstream payload/dimension limit -> resize once server-side and retry.
          if ((res.statusCode == 400 || res.statusCode == 413) &&
              !hasResizedImage &&
              (lowerBody.contains('image') ||
                  lowerBody.contains('exceeds') ||
                  lowerBody.contains('too large') ||
                  lowerBody.contains('max_bytes') ||
                  lowerBody.contains('5 mb') ||
                  lowerBody.contains('10 mb') ||
                  lowerBody.contains('dimension') ||
                  lowerBody.contains('pixel'))) {
            final resized = _resizeBase64Image(activeBase64);
            hasResizedImage = true;
            if (resized != null) {
              activeBase64 = resized.base64;
              activeMime = resized.mimeType;
              attempts--;
              continue;
            }
          }

          // Model deprecation / tier restriction -> fail over to next model.
          if ((res.statusCode == 400 || res.statusCode == 403) &&
              (lowerBody.contains('deprecated') ||
                  lowerBody.contains('no longer available') ||
                  lowerBody.contains('not supported') ||
                  lowerBody.contains('permission') ||
                  lowerBody.contains('access'))) {
            break;
          }

          // Rate limited / overloaded -> retry once, then fail over.
          if (res.statusCode == 429 || res.statusCode == 529 || res.statusCode == 503) {
            if (attempts < 2) {
              final delay = retryDelay(attempts);
              if (delay > Duration.zero) {
                if (deadlineAt.difference(DateTime.now()) <= delay) break;
                await Future<void>.delayed(delay);
              }
              continue;
            }
            break;
          }

          print('! [ocr] Claude model $model returned ${res.statusCode} — not retryable');
          return (response: res, model: model, mode: activeMode);
        } on TimeoutException catch (e) {
          lastError = e;
          sawTimeout = true;
          print(
            '! [ocr] Claude model $model timed out after ${attemptTimeout.inSeconds}s — failing over to next model',
          );
          break;
        } catch (e) {
          lastError = e;
          if (attempts < 2) {
            final delay = retryDelay(attempts);
            if (delay > Duration.zero) {
              if (deadlineAt.difference(DateTime.now()) <= delay) break;
              await Future<void>.delayed(delay);
            }
            continue;
          }
          break;
        }
      }
    }

    if (lastResponse != null) {
      return (response: lastResponse, model: lastModel, mode: lastMode);
    }
    if (sawTimeout) {
      print('! [ocr] Claude upstream timeout across failover chain');
      throw const GeminiProxyException(
        504,
        'OCR_TIMEOUT',
        'OCR service timed out waiting for AI extraction. Please retry.',
      );
    }
    print('! [ocr] Claude network failure: ${lastError.runtimeType}');
    throw const GeminiProxyException(502, 'OCR_NETWORK', 'OCR service is unreachable.');
  }

  /// Extracts text blocks from Anthropic Messages JSON, repairs control characters,
  /// and confirms the result decodes to a JSON object.
  static ({String? validJsonText, bool isEmptyCandidate, String? stopReason})
      _parseModelJsonResponse(String responseBody) {
    try {
      final json = jsonDecode(responseBody) as Map<String, dynamic>;
      final stopReason = json['stop_reason']?.toString();
      final content = json['content'] as List<dynamic>?;
      if (content == null || content.isEmpty) {
        return (validJsonText: null, isEmptyCandidate: true, stopReason: stopReason);
      }

      final buffer = StringBuffer();
      for (final rawBlock in content) {
        if (rawBlock is! Map<String, dynamic>) continue;
        if (rawBlock['type'] != 'text') continue;
        final text = rawBlock['text'] as String?;
        if (text != null && text.isNotEmpty) {
          buffer.write(text);
        }
      }

      final rawText = buffer.toString().trim();
      if (rawText.isEmpty) {
        return (validJsonText: null, isEmptyCandidate: true, stopReason: stopReason);
      }

      final cleaned = GeminiProxy.sanitizeJsonObjectText(rawText);
      final decoded = jsonDecode(cleaned);
      if (decoded is Map<String, dynamic>) {
        return (validJsonText: cleaned, isEmptyCandidate: false, stopReason: stopReason);
      }
      return (validJsonText: null, isEmptyCandidate: false, stopReason: stopReason);
    } catch (_) {
      return (validJsonText: null, isEmptyCandidate: false, stopReason: null);
    }
  }

  void dispose() => _client.close();
}

const Map<String, dynamic> _nullableString = {
  'type': ['string', 'null'],
};
const Map<String, dynamic> _nullableInt = {
  'type': ['integer', 'null'],
};
const Map<String, dynamic> _nullableBool = {
  'type': ['boolean', 'null'],
};
const Map<String, dynamic> _stringList = {
  'type': 'array',
  'items': {'type': 'string'},
};

/// JSON Schema aligned 1:1 with [GeminiProxy.buildPrompt] and `GeminiOcrService._mapJsonToScanResult`.
const Map<String, dynamic> _yellowFormJsonSchema = {
  'type': 'object',
  'additionalProperties': false,
  'properties': {
    'pageNumber': {'type': 'integer'},
    'detectedPage': {'type': 'integer'},
    'formPageCode': _nullableString,
    'treatmentLevel': _nullableString,
    'intakeDate': _nullableString,
    'anamnesisDate': _nullableString,
    'examDate': _nullableString,
    'labTestDate': _nullableString,
    'conclusionDate': _nullableString,
    'treatmentDate': _nullableString,
    'outtakeDate': _nullableString,
    'demographics': {
      'type': 'object',
      'additionalProperties': false,
      'properties': {
        'patientTokenId': _nullableString,
        'firstName': _nullableString,
        'surname': _nullableString,
        'age': _nullableInt,
        'maritalStatus': _nullableString,
        'relativeName': _nullableString,
        'relativeSurname': _nullableString,
        'relationType': _nullableString,
        'mobile': _nullableString,
        'maritalAge': _nullableInt,
        'contactPerson': _nullableString,
        'contactMobile': _nullableString,
        'province': _nullableString,
        'district': _nullableString,
        'municipality': _nullableString,
        'ward': _nullableString,
        'reasonsForVisit': _stringList,
        'consentTreatment': _nullableBool,
        'consentStoreMedicalInfo': _nullableBool,
      },
      'required': [
        'patientTokenId',
        'firstName',
        'surname',
        'age',
        'maritalStatus',
        'relativeName',
        'relativeSurname',
        'relationType',
        'mobile',
        'maritalAge',
        'contactPerson',
        'contactMobile',
        'province',
        'district',
        'municipality',
        'ward',
        'reasonsForVisit',
        'consentTreatment',
        'consentStoreMedicalInfo',
      ],
    },
    'obstetrics': {
      'type': 'object',
      'additionalProperties': false,
      'properties': {
        'deliveries': _nullableInt,
        'livingChildren': _nullableInt,
        'abortions': _nullableInt,
        'complaintsDuration': _nullableString,
        'clinicalComplaints': _stringList,
        'complaintDetails': {
          'type': 'array',
          'items': {
            'type': 'object',
            'additionalProperties': false,
            'properties': {
              'complaint': {'type': 'string'},
              'subOptions': _stringList,
              'duration': _nullableString,
              'remarks': _nullableString,
            },
            'required': ['complaint', 'subOptions', 'duration', 'remarks'],
          },
        },
      },
      'required': [
        'deliveries',
        'livingChildren',
        'abortions',
        'complaintsDuration',
        'clinicalComplaints',
        'complaintDetails',
      ],
    },
    'popStaging': {
      'type': 'object',
      'additionalProperties': false,
      'properties': {
        'uterusInside': _nullableBool,
        'pelvicFloorTone': _nullableString,
        'anteriorStage': _nullableInt,
        'middleStage': _nullableInt,
        'posteriorStage': _nullableInt,
        'highestPopStage': _nullableInt,
        'vulvaRemarks': _nullableString,
        'cervixRemarks': _nullableString,
        'vaginaRemarks': _nullableString,
        'uterusRemarks': _nullableString,
      },
      'required': [
        'uterusInside',
        'pelvicFloorTone',
        'anteriorStage',
        'middleStage',
        'posteriorStage',
        'highestPopStage',
        'vulvaRemarks',
        'cervixRemarks',
        'vaginaRemarks',
        'uterusRemarks',
      ],
    },
    'vitals': {
      'type': 'object',
      'additionalProperties': false,
      'properties': {
        'systolicBp': _nullableInt,
        'diastolicBp': _nullableInt,
        'pulseRate': _nullableInt,
        'spo2': _nullableInt,
        'bloodGlucose': _nullableInt,
        'urineTest': _nullableString,
        'pregnancyTest': _nullableString,
        'ecg': _nullableString,
        'ecgNotes': _nullableString,
      },
      'required': [
        'systolicBp',
        'diastolicBp',
        'pulseRate',
        'spo2',
        'bloodGlucose',
        'urineTest',
        'pregnancyTest',
        'ecg',
        'ecgNotes',
      ],
    },
    'diagnoses': _stringList,
    'counseling': _stringList,
    'medications': _stringList,
    'ringPessary': _nullableBool,
    'pessaryType': _nullableString,
    'ringPessarySize': _nullableInt,
    'followUpNeeded': _nullableBool,
    'followUpDestination': _nullableString,
    'followUpHospital': _nullableString,
    'surgicalReferral': _nullableString,
    'examiningDoctor': _nullableString,
    'attendingDoctors': _stringList,
    'examiningNurse': _nullableString,
    'attendingNurses': _stringList,
    'clinicalNotes': _nullableString,
    'uncertainFields': _stringList,
    'rawSummary': _nullableString,
  },
  'required': [
    'pageNumber',
    'detectedPage',
    'formPageCode',
    'treatmentLevel',
    'intakeDate',
    'anamnesisDate',
    'examDate',
    'labTestDate',
    'conclusionDate',
    'treatmentDate',
    'outtakeDate',
    'demographics',
    'obstetrics',
    'popStaging',
    'vitals',
    'diagnoses',
    'counseling',
    'medications',
    'ringPessary',
    'pessaryType',
    'ringPessarySize',
    'followUpNeeded',
    'followUpDestination',
    'followUpHospital',
    'surgicalReferral',
    'examiningDoctor',
    'attendingDoctors',
    'examiningNurse',
    'attendingNurses',
    'clinicalNotes',
    'uncertainFields',
    'rawSummary',
  ],
};
