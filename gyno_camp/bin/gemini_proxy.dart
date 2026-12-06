// ignore_for_file: avoid_print
import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;

import 'package:http/http.dart' as http;

/// Error raised by [GeminiProxy] carrying the HTTP status that the GynoCamp
/// server should return to its own client. Messages are deliberately generic:
/// upstream response bodies and API keys are never surfaced to callers.
class GeminiProxyException implements Exception {
  final int statusCode;
  final String code;
  final String message;

  const GeminiProxyException(this.statusCode, this.code, this.message);

  @override
  String toString() => 'GeminiProxyException($statusCode, $code): $message';
}

/// Sliding-window rate limiter (per key) with a short window and a daily cap.
///
/// Used both to cap OCR calls per approved device and to throttle repeated
/// failed authentication attempts per remote address.
class OcrRateLimiter {
  final int maxPerWindow;
  final Duration window;
  final int maxPerDay;
  final Map<String, List<DateTime>> _hits = {};

  OcrRateLimiter({
    this.maxPerWindow = 20,
    this.window = const Duration(minutes: 10),
    this.maxPerDay = 300,
  });

  /// Returns `null` when [key] may proceed, otherwise how long to wait.
  Duration? check(String key, {DateTime? now}) {
    final t = now ?? DateTime.now();
    final hits = _prune(key, t);
    if (hits.isEmpty) return null;

    if (hits.length >= maxPerDay) {
      final retry = hits.first.add(const Duration(hours: 24)).difference(t);
      return retry.isNegative ? const Duration(seconds: 1) : retry;
    }

    final inWindow = hits.where((h) => t.difference(h) < window).toList();
    if (inWindow.length >= maxPerWindow) {
      final retry = inWindow.first.add(window).difference(t);
      return retry.isNegative ? const Duration(seconds: 1) : retry;
    }
    return null;
  }

  void record(String key, {DateTime? now}) {
    final t = now ?? DateTime.now();
    _prune(key, t).add(t);
  }

  /// Atomically checks and records a hit. Returns `null` when allowed.
  Duration? tryAcquire(String key, {DateTime? now}) {
    final wait = check(key, now: now);
    if (wait != null) return wait;
    record(key, now: now);
    return null;
  }

  List<DateTime> _prune(String key, DateTime now) {
    final hits = _hits.putIfAbsent(key, () => <DateTime>[]);
    hits.removeWhere((h) => now.difference(h) >= const Duration(hours: 24));
    return hits;
  }
}

/// Server-side Gemini client for Yellow Form OCR.
///
/// The Gemini API key exists ONLY here (read from the server environment). The
/// Flutter app never sees it. The prompt is also owned by the server so that
/// authenticated devices cannot use the endpoint as a general Gemini relay.
class GeminiProxy {
  final http.Client _client;
  final String? Function() _apiKeyProvider;
  final List<String> models;
  final Duration requestTimeout;
  final Duration totalDeadline;
  final Duration Function(int attempt) retryDelay;

  static const Set<String> allowedMimeTypes = {'image/jpeg', 'image/png'};

  /// Hard cap for the base64 image payload (~6 MB of binary image data).
  static const int maxImageBase64Chars = 8 * 1024 * 1024;

  /// Active non-deprecated Gemini multimodal vision chain (Nov 2026+):
  /// 1. `gemini-4-hydrogen`: Gemini 4 multimodal reasoning for handwritten boxes & crossed-out checkboxes.
  /// 2. `gemini-3.8-flash`: Official high-accuracy successor to `gemini-2.5-pro`.
  /// 3. `gemini-3.5-flash-lite` / `gemini-flash-latest`: High-availability fast fallbacks.
  static const List<String> defaultModels = [
    'gemini-4-hydrogen',
    'gemini-3.8-flash',
    'gemini-3.5-flash-lite',
    'gemini-flash-latest',
  ];

  GeminiProxy({
    http.Client? client,
    String? Function()? apiKeyProvider,
    List<String>? models,
    this.requestTimeout = const Duration(seconds: 35),
    this.totalDeadline = const Duration(seconds: 95),
    Duration Function(int attempt)? retryDelay,
  })  : _client = client ?? http.Client(),
        _apiKeyProvider = apiKeyProvider ?? _readApiKeyFromEnvironment,
        models = models ?? _readModelsFromEnvironment() ?? defaultModels,
        retryDelay = retryDelay ?? ((attempt) => Duration(milliseconds: attempt * 1500));

  static String? _readApiKeyFromEnvironment() => Platform.environment['GEMINI_API_KEY'];

  static List<String>? _readModelsFromEnvironment() {
    final raw = Platform.environment['GEMINI_OCR_MODELS']?.trim();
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

  /// Calls Gemini and returns clean JSON text together with the winning model and execution mode.
  Future<({String text, String model, String mode})> extractTextWithMeta({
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
    if (!allowedMimeTypes.contains(mimeType)) {
      throw const GeminiProxyException(400, 'BAD_MIME', 'Unsupported image type.');
    }
    if (pageNumber < 0 || pageNumber > 2) {
      throw const GeminiProxyException(400, 'BAD_PAGE', 'pageNumber must be 0, 1 or 2.');
    }
    if (imageBase64.isEmpty || imageBase64.length > maxImageBase64Chars) {
      throw const GeminiProxyException(413, 'BAD_IMAGE', 'Image is missing or too large.');
    }

    String encodePayload({
      required bool includeThinking,
      required bool includeHighRes,
    }) =>
        jsonEncode({
          'contents': [
            {
              'parts': [
                {'text': buildPrompt(pageNumber)},
                {
                  'inline_data': {'mime_type': mimeType, 'data': imageBase64},
                },
              ],
            },
          ],
          'generationConfig': {
            'temperature': 0.0,
            'maxOutputTokens': (includeThinking || includeHighRes) ? 32768 : 8192,
            'responseMimeType': 'application/json',
            if (includeHighRes) 'mediaResolution': 'MEDIA_RESOLUTION_HIGH',
            if (includeThinking)
              'thinkingConfig': {
                'thinkingLevel': 'medium',
              },
          },
        });

    final headers = {
      'Content-Type': 'application/json',
      'x-goog-api-key': apiKey,
    };

    final attempt = await _sendWithRetryAndFailover(
      headers,
      primaryBody: encodePayload(includeThinking: true, includeHighRes: true),
      highResNoThinkingBody: encodePayload(includeThinking: false, includeHighRes: true),
      compatBody: encodePayload(includeThinking: false, includeHighRes: false),
    );
    final response = attempt.response;
    if (response.statusCode != 200) {
      // Log status AND upstream body for debugging.
      print('! [ocr] Gemini upstream status ${response.statusCode} (model=${attempt.model})');
      final errBody = response.body.length > 500 ? response.body.substring(0, 500) : response.body;
      print('! [ocr] Upstream body: $errBody');
      if (response.statusCode == 429 || response.statusCode == 503) {
        throw const GeminiProxyException(503, 'OCR_BUSY', 'OCR service is busy. Please retry shortly.');
      }
      throw const GeminiProxyException(502, 'OCR_UPSTREAM', 'OCR service error.');
    }

    final parseResult = _parseModelJsonResponse(response.body);
    if (parseResult.isEmptyCandidate) {
      throw const GeminiProxyException(502, 'OCR_EMPTY', 'OCR service returned no result.');
    }
    if (parseResult.validJsonText == null) {
      throw const GeminiProxyException(
        502,
        'OCR_PARSE',
        'OCR response was cut off or unreadable. Please retry.',
      );
    }
    return (
      text: parseResult.validJsonText!,
      model: attempt.model,
      mode: attempt.mode,
    );
  }

  /// Calls Gemini and returns the raw model text (a JSON string).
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

  /// Extracts non-thought model text, repairs raw control characters inside JSON
  /// string literals, and verifies the payload is a complete JSON object.
  static ({String? validJsonText, bool isEmptyCandidate, String? finishReason}) _parseModelJsonResponse(
    String responseBody,
  ) {
    try {
      final json = jsonDecode(responseBody) as Map<String, dynamic>;
      final candidates = json['candidates'] as List<dynamic>?;
      if (candidates == null || candidates.isEmpty) {
        return (validJsonText: null, isEmptyCandidate: true, finishReason: null);
      }
      final firstCandidate = candidates[0] as Map<String, dynamic>;
      final finishReason = firstCandidate['finishReason']?.toString();
      final content = firstCandidate['content'] as Map<String, dynamic>?;
      final parts = content?['parts'] as List<dynamic>?;
      final buffer = StringBuffer();
      if (parts != null && parts.isNotEmpty) {
        // Gemini 3.8 / Gemini 4 reasoning models may emit `{"thought": true, "text": "..."}`
        // before (or alongside) one or more non-thought JSON text parts. Concatenate all non-thought parts.
        for (final rawPart in parts) {
          if (rawPart is! Map<String, dynamic>) continue;
          if (rawPart['thought'] == true) continue;
          final candidateText = rawPart['text'] as String?;
          if (candidateText != null && candidateText.isNotEmpty) {
            buffer.write(candidateText);
          }
        }
      }
      final rawText = buffer.toString().trim();
      if (rawText.isEmpty) {
        return (validJsonText: null, isEmptyCandidate: true, finishReason: finishReason);
      }
      final cleaned = sanitizeJsonObjectText(rawText);
      final decoded = jsonDecode(cleaned);
      if (decoded is Map<String, dynamic>) {
        return (validJsonText: cleaned, isEmptyCandidate: false, finishReason: finishReason);
      }
      return (validJsonText: null, isEmptyCandidate: false, finishReason: finishReason);
    } catch (_) {
      return (validJsonText: null, isEmptyCandidate: false, finishReason: null);
    }
  }

  /// Strips markdown code fences and escapes raw control characters (`\n`, `\r`, `\t`)
  /// inside JSON string literals so multiline handwritten remarks never break `jsonDecode`.
  static String sanitizeJsonObjectText(String raw) {
    var s = raw.trim();
    if (s.startsWith('```')) {
      s = s
          .replaceFirst(RegExp(r'^```(?:json)?\s*', caseSensitive: false), '')
          .replaceFirst(RegExp(r'\s*```$'), '')
          .trim();
    }
    final firstBrace = s.indexOf('{');
    final lastBrace = s.lastIndexOf('}');
    if (firstBrace >= 0 && lastBrace > firstBrace) {
      s = s.substring(firstBrace, lastBrace + 1);
    }
    final out = StringBuffer();
    var inString = false;
    var escaped = false;
    for (var i = 0; i < s.length; i++) {
      final ch = s[i];
      final code = s.codeUnitAt(i);
      if (escaped) {
        out.write(ch);
        escaped = false;
        continue;
      }
      if (inString && ch == r'\') {
        out.write(ch);
        escaped = true;
        continue;
      }
      if (ch == '"') {
        out.write(ch);
        inString = !inString;
        continue;
      }
      if (inString && code < 0x20) {
        if (code == 0x0A) {
          out.write(r'\n');
        } else if (code == 0x0D) {
          out.write(r'\r');
        } else if (code == 0x09) {
          out.write(r'\t');
        } else {
          out.write(' ');
        }
        continue;
      }
      out.write(ch);
    }
    return out.toString();
  }

  Future<({http.Response response, String model, String mode})> _sendWithRetryAndFailover(
    Map<String, String> headers, {
    required String primaryBody,
    required String highResNoThinkingBody,
    required String compatBody,
  }) async {
    http.Response? lastResponse;
    String lastModel = models.isNotEmpty ? models.first : '';
    String lastMode = 'highRes+thinking';
    Object? lastError;
    var sawTimeout = false;
    final deadlineAt = DateTime.now().add(totalDeadline);

    for (final model in models) {
      if (!DateTime.now().isBefore(deadlineAt)) break;
      lastModel = model;
      final uri = Uri.parse(
        'https://generativelanguage.googleapis.com/v1beta/models/$model:generateContent',
      );
      var attempts = 0;
      var activeBody = primaryBody;
      var activeMode = 'highRes+thinking';
      while (attempts < 2) {
        final remaining = deadlineAt.difference(DateTime.now());
        if (remaining <= Duration.zero) break;
        final attemptTimeout =
            remaining < requestTimeout ? remaining : requestTimeout;
        attempts++;
        try {
          final res = await _client
              .post(uri, headers: headers, body: activeBody)
              .timeout(attemptTimeout);
          if (res.statusCode == 200) {
            final parsed = _parseModelJsonResponse(res.body);
            if (parsed.validJsonText != null) {
              return (response: res, model: model, mode: activeMode);
            }
            // Truncated (`MAX_TOKENS`) or malformed JSON on HTTP 200: retry or fail over!
            lastResponse = res;
            lastMode = activeMode;
            print(
              '! [ocr] Model $model ($activeMode) returned incomplete/non-JSON output '
              '(finishReason=${parsed.finishReason ?? "unknown"}, empty=${parsed.isEmptyCandidate}) — retrying/failing over',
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
          lastMode = activeMode;
          if (res.statusCode == 404) {
            print('! [ocr] Gemini model $model returned 404 — failing over to next model');
            break; // model alias not available — immediately fail over to next model
          }
          if (res.statusCode == 400 || res.statusCode == 403) {
            final lowerBody = res.body.toLowerCase();
            // Stepwise graceful fallback: if only thinkingConfig is rejected, keep MEDIA_RESOLUTION_HIGH
            // so handwriting & tiny checkbox accuracy does not degrade unnecessarily.
            if (res.statusCode == 400 &&
                activeBody == primaryBody &&
                lowerBody.contains('thinking') &&
                !lowerBody.contains('mediaresolution') &&
                !lowerBody.contains('media_resolution') &&
                !lowerBody.contains('maxoutputtokens') &&
                !lowerBody.contains('max_output_tokens')) {
              print('! [ocr] Gemini model $model rejected thinkingConfig — retrying with highRes only');
              activeBody = highResNoThinkingBody;
              activeMode = 'highRes';
              attempts--;
              continue;
            }
            if (res.statusCode == 400 &&
                activeBody != compatBody &&
                (lowerBody.contains('mediaresolution') ||
                    lowerBody.contains('media_resolution') ||
                    lowerBody.contains('thinking') ||
                    lowerBody.contains('maxoutputtokens') ||
                    lowerBody.contains('max_output_tokens'))) {
              print('! [ocr] Gemini model $model rejected highRes/thinking — degrading to compat mode');
              activeBody = compatBody;
              activeMode = 'compat';
              attempts--; // retry same model cleanly without burning failover budget
              continue;
            }
            // Invalid API key errors apply to every model — fail fast without extra upstream calls.
            if (lowerBody.contains('api key not valid') ||
                lowerBody.contains('api_key_invalid')) {
              return (response: res, model: model, mode: activeMode);
            }
            // Model-specific deprecation / tier restriction: fail over to next model in chain.
            if (lowerBody.contains('deprecated') ||
                lowerBody.contains('no longer available') ||
                lowerBody.contains('not supported') ||
                lowerBody.contains('permission') ||
                lowerBody.contains('access')) {
              print('! [ocr] Gemini model $model unavailable (${res.statusCode}) — failing over');
              break;
            }
          }
          if (res.statusCode == 503 || res.statusCode == 429) {
            if (attempts < 2) {
              final delay = retryDelay(attempts);
              if (delay > Duration.zero) {
                if (deadlineAt.difference(DateTime.now()) <= delay) break;
                await Future<void>.delayed(delay);
              }
              continue;
            }
            break; // fail over to next model
          }
          print('! [ocr] Model $model returned ${res.statusCode} — not retryable');
          return (response: res, model: model, mode: activeMode); // other 4xx/5xx: do not fail over
        } on TimeoutException catch (e) {
          lastError = e;
          sawTimeout = true;
          print(
            '! [ocr] Model $model timed out after ${attemptTimeout.inSeconds}s — failing over to next model',
          );
          break; // skip slow/hanging model immediately instead of burning a second timeout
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
      print('! [ocr] Gemini upstream timeout across failover chain');
      throw const GeminiProxyException(
        504,
        'OCR_TIMEOUT',
        'OCR service timed out waiting for AI extraction. Please retry.',
      );
    }
    print('! [ocr] Gemini network failure: ${lastError.runtimeType}');
    throw const GeminiProxyException(502, 'OCR_NETWORK', 'OCR service is unreachable.');
  }

  /// Prompt tailored to the Nepal MoHP Gynecological Camp Yellow Form.
  String buildPrompt(int pageNumber) {
    final pageFocusHint = switch (pageNumber) {
      1 =>
        'ACTIVE TARGET PAGE FOCUS: This upload is expected to be PAGE 1 (FRONT). Focus your visual inspection on the Header/Triage strip, Section A (Patient Demographics), Section B (Reason for Visit & Consent), and Station 1 (Anamnesis & Obstetric History). Leave Page 2-only fields null/empty unless the actual photo is Page 2 (in which case set detectedPage = 2 and extract Page 2 cleanly).',
      2 =>
        'ACTIVE TARGET PAGE FOCUS: This upload is expected to be PAGE 2 (BACK). Focus your visual inspection on the Top Token/P2 strip, Stations 2-6, and Clinician Sign-off. Leave Page 1-only fields null/empty unless the actual photo is Page 1 (in which case set detectedPage = 1 and extract Page 1 cleanly).',
      _ =>
        'ACTIVE TARGET PAGE FOCUS: Auto-detect whether this image is Page 1 (Front) or Page 2 (Back), set detectedPage accurately, and extract only the fields actually visible on that page.',
    };
    return '''
You are an expert clinical digitization assistant for the official Nepal Ministry of Health and Population (MoHP) Gynecological Camp Yellow Form (गाइनो शिविर फाराम).
Analyze the provided medical intake form image carefully (Target Page: ${pageNumber == 0 ? 'Auto-detect' : 'Page $pageNumber'}).
$pageFocusHint

CRITICAL PAGE & FORM NUMBER VERIFICATION RULES:
- Operators may upload Page 1 and Page 2 in reverse order or upload the same page twice. Do NOT blindly trust Target Page when setting `detectedPage`!
- Inspect the actual image to determine `detectedPage`:
  * Page 1 (Front) has the header "PATIENT REGISTRATION & ANAMNESIS — PAGE 1 (FRONT)", a "P1" badge beside the top-right Token/Patient ID, "Section A: Patient Demographics", "Section B: Reasons for Visit", and "Station 1: Anamnesis & Obstetric History". -> detectedPage = 1.
  * Page 2 (Back) has a "P2" badge beside the top-right Token/Patient ID (with or without a "CLINICAL ASSESSMENT & EXAMINATION — PAGE 2 (BACK)" banner) and Stations 2 - 6 ("STATION 2: POP & PHYSICAL EXAMINATION", "STATION 3: POINT-OF-CARE LABS, VITALS & ECG", "STATION 4: CONFIRMED DIAGNOSES", "STATION 5: TREATMENT & PRESCRIPTIONS", "STATION 6: DISCHARGE & CONTINUITY OF CARE", and Clinician Signatures). -> detectedPage = 2.
  * If the image is completely unrelated / not a Yellow Form at all -> detectedPage = 0.
- Read the 5-digit Form / Patient Token Number from the top-right "Token:" slots/boxes or "PATIENT ID:" text on BOTH Page 1 AND Page 2 (whether pre-printed or handwritten, e.g. "00101") into `demographics.patientTokenId` (return null if the 5 Token slots are blank/empty). Also return `formPageCode` combining the token (if present) and page badge (e.g. "00101-P1", "00101-P2", "P1", or "P2").

CRITICAL RULES:
- The Yellow Form is a standardized 2-page intake instrument. Do NOT invent, assume, or hallucinate fields that are not printed on the physical form.
- Specifically: There is NO caste, NO education, NO occupation, NO gravida, NO respiratory rate, NO temperature, NO weight, and NO height on this form.
- Extract ONLY the actual printed fields, checkboxes, character slots, and handwritten entries.
- If a tick-box or value is blank, unreadable, or not filled in, return null for that field. NEVER guess or invent values.
- For integer fields: return null (NOT 0) if the field is blank or unreadable.
- For string fields: return null (NOT empty string) if the field is blank or unreadable.
- For boolean fields: return null if the checkbox area is blank or ambiguous.
- HANDWRITING & CHECKBOX RECOGNITION RULES (HIGH-PRECISION FIELD CAMP MODE):
  * SEGMENTED CHARACTER & DIGIT SLOTS (OPEN-TOP COMB OR CLOSED BOXES):
    - Forms may print either **open-top ICR comb slots** (a bottom baseline with short light vertical comb dividers) OR **legacy closed rectangular boxes**. Read each cell left-to-right. NEVER mistake printed comb ticks or vertical cell borders (`|`) for the letter 'I' or digit '1'.
    - Carefully disambiguate lookalike handwritten characters in context:
      + In numeric fields (Token, Age, Ward, Mobile, BP, Pulse, SpO2, Glucose, Parity, Pessary Size): distinguish '0' vs '6', '1' vs '7' (horizontal top bar = '7', single vertical/hooked stroke = '1'), '4' vs '9' (open top = '4', closed top loop = '9'), and '5' vs '8'. Convert any handwritten Devanagari digits (० १ २ ३ ४ ५ ६ ७ ८ ९) into standard ASCII digits (0-9).
      + Nepali mobile numbers in "Mobile W." and "Contact Mobile" are 10 digits typically starting with 98, 97, or 96.
      + In name and address cells: distinguish 'M' vs 'N', 'U' vs 'V', 'A' vs 'H', 'S' vs '5', 'B' vs '8', 'G' vs '6', and 'I' vs 'L' vs 'T' even when strokes slightly cross cell dividers.
      + If a name, municipality, or district is handwritten in Nepali Devanagari script (e.g. सीता थापा), transliterate it accurately into uppercase English letters (e.g. "SITA", "THAPA").
  * CHECKBOX MARKS & CROSSED-OUT CORRECTIONS:
    - Intentional positive marks include a tick (✓), cross (✗ / ×), diagonal slash (/), solid fill (■), or circle around the box.
    - Every horizontal checkbox belongs STRICTLY to the label printed immediately to its RIGHT — NEVER attach a checkmark to the label printed to its LEFT!
    - CRITICAL ERROR-CORRECTION RULE: Clinicians sometimes tick a box by mistake, heavily scribble/black-out/scratch over that box to cancel it, and place a clean tick (✓) in another box. Apply this to ALL single-choice rows (Consultation / Level of Treatment, Marital Status, Relation, Province, Consent YES/NO, Station 1 Durations, Uterus Inside, POP Stages 0-4, Urine Test, Pregnancy Test, ECG) AND multi-select checklists (Reasons for Visit, Pelvic Floor Muscle, Diagnoses, Medications, Counseling): ALWAYS ignore heavily scribbled-out / scratched-out mistakes and extract only cleanly ticked marks. Similarly, for strikethrough numeric corrections (e.g. ~~140/90~~ 120/80), extract only the uncrossed final value!
    - Ignore paper fold creases, faint shadow lines, or accidental pen resting dots that do not form a deliberate mark.
  * CURSIVE DOCTOR NOTES & SHORTHAND:
    - Read doctor handwriting and standard gynecological shorthand carefully in Remarks, Other Diagnosis, Other Medication, Hospital Name, and Clinical Notes (e.g. Cx = cervix, NAD = nothing abnormal detected, VH = vaginal hysterectomy, UV prolapse, PID, UTI).
  * HONEST UNCERTAINTY REPORTING:
    - Populate `uncertainFields` with the exact JSON key names (e.g. "intakeDate", "firstName", "mobile", "anteriorStage", "diagnoses", "systolicBp") of ANY field whose handwriting, smudged digit, or borderline checkbox mark was hard to read with high confidence so clinicians can verify it. Return `[]` if all extracted fields were crisp and unambiguous.
- DATE RECOGNITION RULES (NEPALI BIKRAM SAMBAT BS):
  * Date fields across both pages have segmented digit slots: "Date / मिति: [YYYY] - [MM] - [DD] BS".
  * The 4-digit Year is in Bikram Sambat (typically 2083, or between 2080-2085 BS).
  * The 2-digit Month ranges from 01 (Baisakh) to 12 (Chaitra).
  * CRITICAL: Distinguishing digit 7 vs digit 1 in month boxes:
    - Look carefully at the second slot in the month pair [0][X].
    - In handwritten Nepali dates, digit '7' has a distinct horizontal top bar extending across to the right before descending down at an angle. If there is a horizontal top stroke spanning across the slot, it is digit '7' (Month 07 = Kartik / कार्तिक, the primary autumn camp season), NEVER '1'!
    - Digit '1' is a single vertical or slightly slanted stroke without a horizontal top bar.
  * STATION DATES & MONTH CONSISTENCY:
    - Read each section's segmented [YYYY] - [MM] - [DD] BS slots independently — do NOT copy Page 1 "Date / मिति" (intakeDate) into Station 1 "Anamnesis Date:" (anamnesisDate) or Page 2 dates when different days are written (e.g. 2083-07-19 vs 2083-07-20).
    - Apply the 01 vs 07 month stroke check consistently across Page 1 ("Date / मिति" -> intakeDate, "Anamnesis Date:" -> anamnesisDate) and Page 2 ("Examination Date" -> examDate, "Lab test Date" -> labTestDate, "Conclusion Date" -> conclusionDate, "Treatment Date" -> treatmentDate, "Outtake Date" -> outtakeDate) when stations share the same month.

FORM STRUCTURE BY PAGE:

PAGE 1 (FRONT) — PATIENT REGISTRATION & ANAMNESIS:
1. Header & Triage Strip:
   - Top-right "Token: [ ][ ][ ][ ][ ]" (5 digit slots on un-numbered forms) OR "PATIENT ID: 00017" (pre-numbered forms) OR legacy "GC-...-00017" -> patientTokenId (return null if blank/empty)
   - "Date: / मिति:" -> intakeDate (format YYYY-MM-DD, e.g. 2083-07-06; inspect individual slots [YYYY] - [MM] - [DD] BS carefully)
   - "CONSULTATION: परामर्श:" (2 checkboxes: [ ] Counseling / काउन्सिलिङ, [ ] Gynocheckup / गाइनो जाँच; or legacy "Level of Treatment": Council level / Full check up) -> treatmentLevel: "counseling" or "gyno_checkup"
2. Section A: Patient Demographics / बिरामी विवरण:
   - "First Name: पहिलो नाम" (15 letter slots)
   - "Surname: थर" (15 letter slots)
   - "Age: उमेर (वर्ष)" / "Patient Age: उमेर" (2 numeric digit slots)
   - "Mobile W: महिलाको मोबाइल" (10 digit slots -> mobile)
   - "Contact Person: सम्पर्क व्यक्ति" (15 letter slots -> contactPerson)
   - "Contact Mobile: सम्पर्क मोबाइल" (10 digit slots -> contactMobile)
   - "Relative Name: आफन्तको नाम" (25-26 combined letter slots -> full relative name in relativeName, e.g. BHIM BAHADUR THAPA; on older pre-printed forms with a separate "Relative Surname: थर" box to its right, extract first/middle into relativeName and surname into relativeSurname)
   - "Relation: नाता" -> relationType: "Husband" or "Father" (from checked checkbox)
   - "Marital Status: वैवाहिक स्थिति" (4 checkboxes: Married, Unmarried, Widow, Divorced)
   - "Marital Age: विवाह उमेर" / "Age at Marriage" (2 numeric digit slots -> maritalAge)
   - "Palika: गाउँ / न.पा." (15-16 letter slots -> municipality)
   - "Ward: वडा" (2 numeric digit slots — printed on Row 5 between Palika and District on new forms, or Row 4 / Row 2 on earlier prints -> ward)
   - "District: जिल्ला" (14 letter slots)
   - "Province / प्रदेश:" (7 single-row checkboxes: [ ] Koshi  [ ] Madhesh  [ ] Bagmati  [ ] Gandaki  [ ] Lumbini  [ ] Karnali  [ ] Sudurpashchim on new forms; OR 10 letter slots on legacy forms -> extract ONLY the ticked/written province name, or null if all 7 boxes are blank)
3. Section B: Reason for Gynocamp & Consent / शिविरमा आउनुको कारण तथा सहमति:
   - "Reason for visit / आउनुको कारण:" (8 exact printed checkboxes in 2 columns × 4 rows):
     - "something hanging out (पाठेघर खस्ने)"
     - "discharge and or itching (योनी स्राव / चिलाउने)"
     - "problems passing urine (पिसाब सम्बन्धी समस्या)"
     - "problems passing stool (दिसा सम्बन्धी समस्या)"
     - "menstrual problem (महिनावारी सम्बन्धी समस्या)"
     - "infertility (बाँझोपन)"
     - "pain (तल्लो पेट / कम्मर दुखाई)"
     - "checkup (सामान्य जाँच)"
   - Patient Consent:
     - "Consent for Treatment: उपचारको लागि सहमति" [ ] YES [ ] NO -> consentTreatment: bool
     - "Consent for Storage: स्वास्थ्य विवरण सहमति" [ ] YES [ ] NO -> consentStoreMedicalInfo: bool
4. Station 1: Anamnesis & Obstetric History / पहिलो स्टेशन: विगत तथा प्रसूति विवरण (ON PAGE 1 FRONT):
   - CRITICAL SECTION B vs STATION 1 ISOLATION RULES:
     * Section B ("Reason for visit / आउनुको कारण") -> populates ONLY `demographics.reasonsForVisit`.
     * Station 1 ("ANAMNESIS & OBSTETRIC HISTORY") -> populates ONLY `obstetrics.clinicalComplaints` and `obstetrics.complaintDetails`.
     * NEVER copy, mirror, or infer checked items from Section B (`reasonsForVisit`) into Station 1 (`clinicalComplaints` / `complaintDetails`), and NEVER copy Station 1 into Section B. They are independent sections that can differ (for example, a patient may tick "something hanging out" in Section B intake reason, while in Station 1 ONLY "problems passing urine" is ticked).
     * For Station 1 complaints, inspect ONLY the small square checkbox `[ ]` at the far LEFT edge of each of the 9 rows AND that specific row's own inline boxes (`since when`, subtype/colour/treatment, `remarks`).
     * Example: If Section B has `[X] something hanging out` ticked, put `"something hanging out"` in `reasonsForVisit`. Then inspect Station 1 Row 1 `[ ] something hanging out` separately: if its left-margin checkbox in Station 1 is blank `[ ]` and its `since when` / `previous treatment` / `remarks` are all blank, do NOT include `"prolapse"` in `clinicalComplaints` or `complaintDetails`!
     * In `complaintDetails`, output objects ONLY for complaints actually checked/filled in Station 1 (NEVER emit empty placeholder objects with `subOptions: []`, `duration: null`, `remarks: null` for unticked Station 1 rows).
   - "Anamnesis Date:" -> anamnesisDate (format YYYY-MM-DD from boxes [YYYY]-[MM]-[DD] BS at the top of Station 1 on Page 1, e.g. 2083-07-20; read its own boxes independently from Page 1 header Date)
   - "NR deliveries:" [ ] (deliveries)
   - "NR living children:" [ ] (livingChildren)
   - "NR abortion:" [ ] (abortions)
   - Clinical Complaints rows:
     - "something hanging out (पाठेघर खस्ने)": since when: [ ] < 1month [ ] < 1 year [ ] > 1 year [ ] > 5 years [ ] > 10 years, previous treatment: [ ] pessary [ ] surgery, remarks
     - "discharge / itching (पानी बग्ने / चिलाउने)": since when: [ ] < 1month [ ] < 1 year [ ] > 1 year [ ] > 5 years [ ] > 10 years, colour: [ ] white [ ] yellow [ ] green [ ] grey [ ] smelly, remarks
     - "problems passing urine (पिसाब समस्या)": since when: [ ] < 1month [ ] < 1 year [ ] > 1 year [ ] > 5 years [ ] > 10 years, type incontinence: [ ] stress [ ] urge [ ] continuous flow, remarks
     - "problems passing stool (दिसा समस्या)": since when: [ ] < 1month [ ] < 1 year [ ] > 1 year [ ] > 5 years [ ] > 10 years, remarks
     - "menstrual problem (महिनावारी समस्या)": [ ] dysmenorrhoea [ ] metrorrhagia [ ] menorrhagia [ ] postmenopausal bleeding, remarks
     - "infertility (निःसन्तान समस्या)": since when: [ ] > 1 year [ ] > 5 years [ ] > 10 years, remarks
     - "lower abdomen pain (तल्लो पेट दुख्ने)": since when: [ ] < 1month [ ] < 1 year [ ] > 1 year [ ] > 5 years [ ] > 10 years, remarks
     - "lower back pain (कम्मर / ढाड दुख्ने)": since when: [ ] < 1month [ ] < 1 year [ ] > 1 year [ ] > 5 years [ ] > 10 years, remarks
     - "checkup (सामान्य जाँच)": [ ] routine screening, remarks

PAGE 2 (BACK) — CLINICAL ASSESSMENT & EXAMINATION (STATIONS 2-6):
0. PAGE 2 ISOLATION RULE (CRITICAL):
   - Page 2 contains ONLY Stations 2-6 and clinician sign-off. Section B ("Reason for visit") and Station 1 ("Anamnesis & Obstetric History") are NOT printed on Page 2.
   - When `detectedPage == 2`, ALWAYS return `reasonsForVisit: []`, `clinicalComplaints: []`, `complaintDetails: []`, and `complaintsDuration: null`. NEVER infer Station 1 complaints (such as `"prolapse"`) from Station 2 POP staging or Station 4 Diagnoses.
   - Header (if written on Page 2 top margin/header):
     * If a 5-digit Patient Token ID (e.g. 00017) or legacy GC-... Token ID or Date is written or pre-printed at the top of Page 2, also extract it into demographics.patientTokenId and intakeDate / examDate (return null for patientTokenId if the 5 Token boxes are empty).
1. Station 2: POP & Physical Examination / शारीरिक जाँच तथा पाठेघर खस्ने अवस्था:
   - "Examination Date:" -> examDate (format YYYY-MM-DD from boxes [YYYY]-[MM]-[DD] BS, e.g. 2083-07-06)
   - "uterus inside:" (2 checkboxes: [ ] yes  [ ] no -> uterusInside: true if yes is ticked, false if no)
   - "pelvic floor muscle:" (3 checkboxes: [ ] normal  [ ] weak  [ ] hypertonic -> pelvicFloorTone: "normal", "weak", "hypertonic", or "weak, hypertonic" if both weak and hypertonic are ticked)
   - "vulva": [ ] normal checkbox OR handwritten text — report "normal" if normal checkbox is ticked, otherwise handwritten text
   - "vagina": [ ] normal checkbox OR handwritten text — report "normal" if normal checkbox is ticked, otherwise handwritten text
   - "cervix": [ ] normal checkbox OR handwritten text — report "normal" if normal checkbox is ticked, otherwise handwritten text
   - "uterus": [ ] normal checkbox OR handwritten text — report "normal" if normal checkbox is ticked, otherwise handwritten text
   - POP STAGING RULES (CRITICAL CHECKBOX INDEX, COLUMN ALIGNMENT & NON-OVERRIDE):
     In Station 2 and Station 4, examine each horizontal checkbox row left-to-right.
     CRITICAL: Every checkbox belongs STRICTLY to the stage label printed to its RIGHT (never attach a checkmark to the `"stage N"` label printed to its LEFT!):
     Count checkbox positions 1-based from left to right on each row:
     * "POP anterior wall:":  box 1 = stage 0, box 2 = stage 1, box 3 = stage 2, box 4 = stage 3 -> report which stage number (0-3) has the checkmark.
     * "POP middle part:":    box 1 = stage 0, box 2 = stage 1, box 3 = stage 2, box 4 = stage 3, box 5 = stage 4 -> report which stage number (0-4) has the checkmark.
     * "POP posterior wall:": box 1 = stage 0, box 2 = stage 1, box 3 = stage 2, box 4 = stage 3 -> report which stage number (0-3) has the checkmark.
     Verify carefully:
     - Example: If `POP anterior wall` shows `[ ] stage 0  [X] stage 1` (1st box empty, 2nd box marked), report `anteriorStage: 1` (NEVER confuse `[X]` with "stage 0" to its left!).
     - Even if `POP middle part` and `POP posterior wall` below it have box 1 (`stage 0`) marked, inspect `POP anterior wall` independently — do NOT assume all compartments are 0.
     - Verify vertical column alignment across rows: if two rows are checked in the "stage 2" column report 2 for both; if another row is checked in the "stage 1" column report 1 for that row.
     - NEVER ignore or override a checked Station 2 (`POP anterior/middle/posterior`) or Station 4 (`highest POP stage`) box based on `uterus inside: yes` or Station 6 Clinical Notes (e.g. "No visible prolapse found." only means none was visible externally at rest — Stage 1 POP is internal).
     - Cross-check Station 2 compartment stages against Station 4 `highest POP stage`: if any compartment box is stage 1+ or Station 4 `highest POP stage` is `stage 1`+, re-verify every row's exact checked box index.
2. Station 3: Point-of-Care Labs, Vitals & ECG / प्रयोगशाला, सूचक तथा ईसीजी:
   - "Lab test Date:" -> labTestDate (format YYYY-MM-DD from boxes [YYYY]-[MM]-[DD] BS, e.g. 2083-07-06)
   - "urine test:" (Checkboxes: [ ] normal  [ ] pos)
   - "pregnancy test:" (Checkboxes: [ ] neg  [ ] pos)
   - "blood pressure:" handwritten systolic / diastolic on a freehand underline with a pre-printed "/" separator + "mmHg" (do NOT mistake the pre-printed "/" for a digit '1')
   - "pulse:" handwritten bpm on a freehand underline, "SpO2:" handwritten % on a freehand underline, "blood glucose:" handwritten mg/dL on a freehand underline
   - "ECG:" (Checkboxes: [ ] Normal Sinus  [ ] Abnormal  [ ] Not Done, and handwritten "ECG Notes" — leave ecgNotes null if no handwritten note is written)
3. Station 4: Confirmed Diagnoses / निदान:
   - "Conclusion Date:" -> conclusionDate (format YYYY-MM-DD from slots [YYYY]-[MM]-[DD] BS, e.g. 2083-07-06)
   - "highest POP stage:" in Station 4: [ ] stage 0  [ ] stage 1  [ ] stage 2  [ ] stage 3  [ ] stage 4 -> report which stage number (0-4) has the checkmark (e.g. 2).
   - 21 Diagnosis Checkboxes (printed column-by-column in 3 columns × 7 rows with vertical dividers on new forms, or 4 columns on legacy forms — inspect each column top-to-bottom):
     * Col 1: "atrophy vagina", "bacterial vaginosis", "candid infection", "trichomonas", "PID", "cervicitis", "cervical polyp"
     * Col 2: "cervical carcinoma", "condylomata", "fistula", "infertility", "myoma", "cystitis", "lichen sclerosis"
     * Col 3: "stress incontinence", "urge incontinence", "ovarian tumor", "menstrual disorder", "weak pelvic floor muscle", "hypertonic pelvic floor muscle", "pregnancy"
     * Plus any handwritten text under "Other:"
4. Station 5: Treatment & Prescriptions / उपचार तथा औषधि:
   - "Treatment Date:" -> treatmentDate (format YYYY-MM-DD from slots [YYYY]-[MM]-[DD] BS, e.g. 2083-07-06)
   - "spec counseling" (5 checkboxes): "weak pelvic floor", "POP", "stress incontinence", "urge incontinence", "abdominal pain"
   - "pessary" (3 checkboxes): "ring", "ring with support", "ring with knob", "size: [ ][ ]" mm (2 digit comb slots or underline -> ringPessarySize integer)
   - IMPORTANT: Pessary is a DEVICE fitting, NOT a dispensed medication. Do NOT include pessary in the medications list.
   - "referral surgery" (3 checkboxes): "Scheer Memorial", "Model Hospital" (or "Model Hosp" on older forms — always output "Model Hospital"), "loc government"
   - "medication" (10 checkboxes): "clotrimazol (canesten)", "estradiol crème", "metronidazol", "doxycycline", "azithromycin", "nitrofurantoine", "medroxyprogesterone", "ciproflox", "mirasin", "clobetasol", and handwritten text under "other medication:"
5. Station 6: Discharge & Continuity of Care / अनुगमन तथा डिस्चार्ज:
   - "Outtake Date:" -> outtakeDate (format YYYY-MM-DD from boxes [YYYY]-[MM]-[DD] BS, e.g. 2083-07-06)
   - "follow up:" (checkboxes: "Health Post", "GynaeSupport Nurse", "Hospital", "no follow up needed")
     * If "Hospital" is checked, extract any hospital or medical center name handwritten on the blank line following "Hospital:" into followUpHospital (e.g. "GANDAKI PROVINCIAL HOSPITAL", "Bir Hospital", "District Hospital", etc.). Capture whatever handwritten hospital text is written dynamically.
   - Clinical Notes / Outtake Remarks -> clinicalNotes
6. Page 2 Footer / Examining Clinician Sign-off:
   - "Attending Nurse": either a ticked checkbox under "Attending Nurse (Tick on Paper):", a single pre-printed nurse name above "NNC No:" (if signed/present), or a handwritten nurse name. Return null if the blank signature block has no name written.
   - "Examining Doctor": either a ticked checkbox under "Examining Doctor (Tick on Paper):", a single pre-printed doctor name above "NMC No:" (if signed/present), or a handwritten doctor name. Return null if the blank signature block has no name written.
   - IMPORTANT: Never output label placeholders like "Examining Doctor" or "Attending Nurse". The follow-up destination "GynaeSupport Nurse" is NOT an attending nurse — never put it into examiningNurse or attendingNurses.

Extract the information accurately into this EXACT JSON structure:
{
  "pageNumber": ${pageNumber == 0 ? '1 or 2' : pageNumber},
  "detectedPage": 1 or 2 or 0 (TRUE page visible in the image regardless of Target Page: 1 = Page 1 Front, 2 = Page 2 Back, 0 = not a Yellow Form),
  "formPageCode": "Combined Form/Token + Page tag visible on the sheet (e.g. '00101-P1', '00101-P2', 'P1', or 'P2')",
  "treatmentLevel": "counseling or gyno_checkup or null (from Level of Treatment checkbox on Page 1)",
  "intakeDate": "Date from Page 1 header in YYYY-MM-DD format or null",
  "anamnesisDate": "Anamnesis Date from Station 1 on Page 1 in YYYY-MM-DD format or null",
  "examDate": "Examination Date from Page 2 header in YYYY-MM-DD format or null",
  "labTestDate": "Lab/Station 3 date in YYYY-MM-DD format or null",
  "conclusionDate": "Conclusion/Station 4 date in YYYY-MM-DD format or null",
  "treatmentDate": "Treatment/Station 5 date in YYYY-MM-DD format or null",
  "outtakeDate": "Outtake/Station 6 date in YYYY-MM-DD format or null",
  "demographics": {
    "patientTokenId": "5-digit numeric Token ID from the header Token boxes (e.g. 00017) or legacy GC-... ID, or null if blank",
    "firstName": "First name of patient (e.g. MAYA) or null",
    "surname": "Surname (e.g. TAMANG) or null",
    "age": number or null,
    "maritalStatus": "married or widow or unmarried or divorced or null",
    "relativeName": "Full relative name from 'Relative Name: आफन्तको नाम' letter boxes (e.g. BHIM BAHADUR THAPA) or null",
    "relativeSurname": "Only if an older form prints a separate 'Relative Surname: थर' box, else null",
    "relationType": "Husband or Father or null (from checked 'Relation: नाता' checkbox)",
    "mobile": "10-digit phone number or null",
    "maritalAge": number or null,
    "contactPerson": "Secondary contact person name or null",
    "contactMobile": "10-digit contact phone number or null",
    "province": "Province name (e.g. BAGMATI) or null",
    "district": "District name (e.g. KATHMANDU) or null",
    "municipality": "Palika or municipality name (e.g. BUDHANILKANTHA) or null",
    "ward": "Ward number (e.g. 04) or null",
    "reasonsForVisit": ["List of checked visit reasons from Section B, use EXACT keys: something hanging out, discharge and or itching, problems passing urine, problems passing stool, menstrual problem, infertility, pain, checkup"],
    "consentTreatment": true or false or null,
    "consentStoreMedicalInfo": true or false or null
  },
  "obstetrics": {
    "deliveries": number or null,
    "livingChildren": number or null,
    "abortions": number or null,
    "complaintsDuration": "< 1month or < 1 year or > 1 year or > 5 years or > 10 years or null",
    "clinicalComplaints": ["Checked complaints from Station 1 using EXACT keys: prolapse, discharge, urine, stool, menstrual, infertility, lower_abdomen_pain, lower_back_pain, checkup"],
    "complaintDetails": [
      {
        "complaint": "EXACT key from clinicalComplaints (e.g. prolapse, discharge, etc.)",
        "subOptions": ["EXACT checked sub-option labels printed on the form for this complaint (for checkup, ONLY 'routine screening' when ticked — never invent other subtypes)"],
        "duration": "duration if applicable (e.g. > 1 year) or null",
        "remarks": "handwritten remarks for this complaint or null"
      }
    ]
  },
  "popStaging": {
    "uterusInside": true or false or null,
    "pelvicFloorTone": "normal or weak or hypertonic or 'weak, hypertonic' (if both ticked) or null",
    "anteriorStage": number (0-3) or null,
    "middleStage": number (0-4) or null,
    "posteriorStage": number (0-3) or null,
    "highestPopStage": number (0-4) or null,
    "vulvaRemarks": "normal (if checkbox ticked) or handwritten text or null",
    "cervixRemarks": "normal (if checkbox ticked) or handwritten text or null",
    "vaginaRemarks": "normal (if checkbox ticked) or handwritten text or null",
    "uterusRemarks": "normal (if checkbox ticked) or handwritten text or null"
  },
  "vitals": {
    "systolicBp": number or null,
    "diastolicBp": number or null,
    "pulseRate": number or null,
    "spo2": number or null,
    "bloodGlucose": number or null,
    "urineTest": "normal or pos or null",
    "pregnancyTest": "neg or pos or null",
    "ecg": "Normal Sinus or Abnormal or Not Done or null",
    "ecgNotes": "ECG remarks / handwritten notes or null"
  },
  "diagnoses": ["List of checked diagnoses from Station 4, plus Other text if filled. Empty list if none checked."],
  "counseling": ["List of checked spec counseling options from Station 5. Empty list if none checked."],
  "medications": ["List of checked medications ONLY from Station 5 medication section, plus Other text if filled. Do NOT include standalone dosage instructions (e.g. '1 TAB DAILY', 'OD', 'BD'). Do NOT include pessary here. Empty list if none checked."],
  "ringPessary": true or false or null,
  "pessaryType": "ring or ring with support or ring with knob or null",
  "ringPessarySize": number or null,
  "followUpNeeded": true or false or null,
  "followUpDestination": "Health Post or GynaeSupport Nurse or Hospital or No follow up needed or null",
  "followUpHospital": "Handwritten hospital/center name written on the line next to Hospital: if Hospital is checked (e.g. 'GANDAKI PROVINCIAL HOSPITAL'), or null",
  "surgicalReferral": "Scheer Memorial or Model Hospital or loc government or null",
  "examiningDoctor": "Examining doctor name or checked doctor checkbox on Page 2 or null",
  "attendingDoctors": ["All checked or written doctor names on Page 2, empty list if none"],
  "examiningNurse": "Main attending nurse name (checked checkbox or handwritten) on Page 2 or null",
  "attendingNurses": ["All checked or written attending nurse names on Page 2, empty list if none"],
  "clinicalNotes": "Clinical notes / remarks written in Station 6 outtake section or null",
  "uncertainFields": ["Exact JSON key names of any fields with ambiguous handwriting, smudged digits, or borderline ticks needing clinician review (e.g. 'intakeDate', 'firstName', 'anteriorStage', 'diagnoses'). Empty list [] when all reads are clear."],
  "rawSummary": "A concise summary of all visible handwriting and marked fields on the page."
}

Do NOT output markdown blocks or conversational text. Output ONLY the raw JSON object.
''';
  }

  void dispose() => _client.close();
}
