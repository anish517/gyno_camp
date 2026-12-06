import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import '../constants/app_constants.dart';
import '../constants/clinical_constants.dart';
import '../constants/nepal_geodata.dart';
import '../../models/doctor_profile.dart';
import '../../models/nurse_profile.dart';
import '../../models/ocr_scan_result_model.dart';
import '../../models/patient_model.dart';
import '../security/security_service.dart';
import '../utils/form_page_identifier.dart';
import 'http_central_api_service.dart';
import 'report_aggregation_service.dart';
import 'session_service.dart';

class GeminiOcrException implements Exception {
  final String message;
  final int? statusCode;
  final int? retryAfterSeconds;
  const GeminiOcrException(
    this.message, {
    this.statusCode,
    this.retryAfterSeconds,
  });

  bool get isRateLimitedOrBusy => statusCode == 429 || statusCode == 503;
  bool get isGatewayTimeout => statusCode == 502 || statusCode == 504;

  @override
  String toString() => 'OcrServiceException: $message (status: $statusCode)';
}

/// Cloud multimodal OCR client for the Nepal MoHP Yellow Form.
///
/// SECURITY: this client NEVER holds or sends a Gemini API key. Images are sent
/// to the GynoCamp central server (`POST /api/ocr/extract`), which authenticates
/// the approved device, applies rate limits, and calls Gemini using a key that
/// exists only in the server environment.
///
/// Features:
/// - Direct visual parsing of photographed Yellow Intake Forms (Nepal MoHP format).
/// - Built-in image optimization (scales large images to max 1600px to reduce payload size).
/// - Structured JSON output mapped directly to [OcrScanResultModel] with `ocrEngine: 'gemini_flash'`.
/// - Model failover and retry logic live on the server.
class GeminiOcrService {
  final http.Client _client;
  final String? _explicitBaseUrl;
  final String? _explicitFingerprint;
  final String? _explicitDeviceSecret;

  /// The server may fail over across Gemini 4 / 3.8 Flash models (50s each), so allow time.
  static const Duration requestTimeout = Duration(seconds: 110);

  GeminiOcrService({
    http.Client? httpClient,
    String? baseUrl,
    String? deviceFingerprint,
    String? deviceSecret,
  })  : _client = httpClient ?? http.Client(),
        _explicitBaseUrl = baseUrl,
        _explicitFingerprint = deviceFingerprint,
        _explicitDeviceSecret = deviceSecret;

  String get _baseUrl {
    final explicit = _explicitBaseUrl?.trim();
    final raw = (explicit != null && explicit.isNotEmpty)
        ? explicit
        : HttpCentralApiService(client: _client).baseUrl;
    return raw.endsWith('/') ? raw.substring(0, raw.length - 1) : raw;
  }

  String get _deviceFingerprint =>
      (_explicitFingerprint != null && _explicitFingerprint.trim().isNotEmpty)
          ? _explicitFingerprint.trim()
          : SecurityService.generateDeviceFingerprint();

  String get _deviceSecret {
    final explicit = _explicitDeviceSecret?.trim();
    if (explicit != null && explicit.isNotEmpty) return explicit;
    return SessionService.current?.getOrCreateDeviceSecret() ?? '';
  }

  /// Sends an image of a Yellow Form to the GynoCamp server for Gemini extraction.
  ///
  /// [pageNumber]:
  /// - 1: Front page (Demographics, Obstetric History, Section B Visit Reasons, Section C Consent)
  /// - 2: Back page (Station 1 Vitals, Station 2 POP Exam & Staging, Station 3-4 Diagnoses, Station 5 Medications, Station 6 Referral)
  /// - 0: Auto-detect or full form
  Future<OcrScanResultModel> extractFromImage(
    XFile imageFile, {
    int pageNumber = 0,
  }) async {
    final rawBytes = await imageFile.readAsBytes();
    return extractFromBytes(
      rawBytes,
      imagePath: imageFile.path,
      pageNumber: pageNumber,
    );
  }

  /// Sends raw image bytes of a Yellow Form to the GynoCamp server for Gemini extraction.
  Future<OcrScanResultModel> extractFromBytes(
    Uint8List rawBytes, {
    String imagePath = '',
    int pageNumber = 0,
  }) async {
    if (rawBytes.isEmpty) {
      throw const GeminiOcrException('Image file is empty or unreadable.');
    }

    final secret = _deviceSecret.isNotEmpty ? _deviceSecret : 'offline-sync-device-secret';

    HttpCentralApiService.beginActiveRequest();
    try {
      // Prepare & optimize image (sharp <= 2200px JPEG for high-precision handwriting OCR)
      final prepared = await _prepareImage(rawBytes);

      final targetBaseUrl = _baseUrl;
      final uri = Uri.parse('$targetBaseUrl/api/ocr/extract');
      final headers = {
        'Content-Type': 'application/json',
        'X-Device-Fingerprint': _deviceFingerprint,
        'X-Device-Secret': secret,
      };
      final body = jsonEncode({
        'imageBase64': prepared.base64,
        'mimeType': prepared.mimeType,
        'pageNumber': pageNumber,
      });

      if (kDebugMode) {
        debugPrint('[FormOCR] Sending image to server (${rawBytes.length ~/ 1024} KB raw, Page: $pageNumber)...');
      }

      for (var parseAttempt = 1; parseAttempt <= 2; parseAttempt++) {
        late final http.Response response;
        try {
          response = await _client.post(uri, headers: headers, body: body).timeout(requestTimeout);
          if (_explicitBaseUrl == null) {
            HttpCentralApiService.markServerOnline(targetBaseUrl);
          }
        } on TimeoutException {
          throw const GeminiOcrException(
            'Form digitization timed out. Check the server connection and try again.',
            statusCode: 504,
          );
        } catch (e) {
          if (kDebugMode) {
            debugPrint('[FormOCR] Network error: ${e.runtimeType}');
          }
          throw const GeminiOcrException('Cannot reach the GynoCamp server for form digitization.');
        }

        if (response.statusCode != 200) {
          var message = response.statusCode == 504
              ? 'OCR gateway timed out (status 504). Please retry.'
              : 'OCR service unavailable (status ${response.statusCode}).';
          int? retryAfterSec = int.tryParse(
            response.headers['retry-after']?.trim() ?? '',
          );
          try {
            final err = jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
            final serverMessage = err['error'];
            if (serverMessage is String && serverMessage.isNotEmpty) message = serverMessage;
            final bodyRetry = (err['retryAfterSeconds'] as num?)?.toInt();
            if (bodyRetry != null && bodyRetry > 0) {
              retryAfterSec ??= bodyRetry;
            }
          } catch (_) {}
          throw GeminiOcrException(
            message,
            statusCode: response.statusCode,
            retryAfterSeconds: retryAfterSec,
          );
        }

        try {
          final envelope = jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
          final extractedText = envelope['text'] as String?;
          if (extractedText == null || extractedText.trim().isEmpty) {
            throw const GeminiOcrException('OCR service returned no result.');
          }
          final parsedData = _decodeModelJsonObject(extractedText);

          return _mapJsonToScanResult(
            parsedData: parsedData,
            imagePath: imagePath,
            fallbackPageNumber: pageNumber,
          );
        } on GeminiOcrException {
          rethrow;
        } on FormatException catch (e) {
          // If an older un-updated server returned truncated JSON (e.g. MAX_TOKENS mid-string),
          // automatically retry once before failing with a clear actionable message.
          if (parseAttempt < 2) {
            if (kDebugMode) {
              debugPrint('[FormOCR] Truncated/malformed OCR JSON on attempt 1 ($e) — retrying once...');
            }
            continue;
          }
          throw GeminiOcrException(
            'OCR output was cut off mid-page by the server ($targetBaseUrl). '
            'Please pull the latest server update & restart server.dart, or tap Retry.',
          );
        } catch (e) {
          throw GeminiOcrException('Failed to parse OCR output: $e');
        }
      }
      throw const GeminiOcrException('OCR service returned no result.');
    } finally {
      HttpCentralApiService.endActiveRequest();
    }
  }

  /// Cleans markdown fences and escapes raw control characters (`\n`, `\r`, `\t`) inside
  /// JSON string literals before decoding. Throws [FormatException] if still truncated.
  static Map<String, dynamic> _decodeModelJsonObject(String raw) {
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
    final decoded = jsonDecode(out.toString());
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Expected top-level JSON object from OCR.');
    }
    return decoded;
  }

  /// Fast zero-decode JPEG EXIF Orientation header check (~0.1 ms).
  /// Returns true when the JPEG carries a non-upright EXIF Orientation tag (2..8),
  /// meaning `img.bakeOrientation` MUST run before sending to Vision LLMs even when
  /// the image is small enough for the fast path.
  @visibleForTesting
  static bool hasNonNormalExifOrientation(Uint8List bytes) {
    // Must start with JPEG SOI (0xFF 0xD8)
    if (bytes.length < 12 || bytes[0] != 0xFF || bytes[1] != 0xD8) {
      return false;
    }
    int offset = 2;
    while (offset + 4 <= bytes.length) {
      if (bytes[offset] != 0xFF) break;
      final marker = bytes[offset + 1];
      // Start of Scan (0xDA) or End of Image (0xD9) — no EXIF APP1 ahead
      if (marker == 0xDA || marker == 0xD9) break;
      // Standalone markers without length
      if (marker == 0x01 || (marker >= 0xD0 && marker <= 0xD8)) {
        offset += 2;
        continue;
      }
      final segLen = (bytes[offset + 2] << 8) | bytes[offset + 3];
      if (segLen < 2 || offset + 2 + segLen > bytes.length) break;

      // APP1 marker (0xE1) starting with "Exif\0\0"
      if (marker == 0xE1 && segLen >= 16) {
        final exifStart = offset + 4;
        if (bytes[exifStart] == 0x45 && // 'E'
            bytes[exifStart + 1] == 0x78 && // 'x'
            bytes[exifStart + 2] == 0x69 && // 'i'
            bytes[exifStart + 3] == 0x66 && // 'f'
            bytes[exifStart + 4] == 0x00 &&
            bytes[exifStart + 5] == 0x00) {
          final tiffStart = exifStart + 6;
          if (tiffStart + 8 > bytes.length) return false;
          final bool littleEndian;
          if (bytes[tiffStart] == 0x49 && bytes[tiffStart + 1] == 0x49) {
            littleEndian = true; // 'II'
          } else if (bytes[tiffStart] == 0x4D && bytes[tiffStart + 1] == 0x4D) {
            littleEndian = false; // 'MM'
          } else {
            return false;
          }
          int readU16(int pos) => littleEndian
              ? (bytes[pos] | (bytes[pos + 1] << 8))
              : ((bytes[pos] << 8) | bytes[pos + 1]);
          int readU32(int pos) => littleEndian
              ? (bytes[pos] |
                  (bytes[pos + 1] << 8) |
                  (bytes[pos + 2] << 16) |
                  (bytes[pos + 3] << 24))
              : ((bytes[pos] << 24) |
                  (bytes[pos + 1] << 16) |
                  (bytes[pos + 2] << 8) |
                  bytes[pos + 3]);

          final ifdOffset = readU32(tiffStart + 4);
          final ifdPos = tiffStart + ifdOffset;
          if (ifdPos + 2 > bytes.length) return false;
          final entryCount = readU16(ifdPos);
          for (var i = 0; i < entryCount; i++) {
            final entryPos = ifdPos + 2 + i * 12;
            if (entryPos + 12 > bytes.length) break;
            final tag = readU16(entryPos);
            if (tag == 0x0112) {
              // Orientation tag (SHORT, 2 bytes stored in value offset field)
              final orientation = readU16(entryPos + 8);
              return orientation >= 2 && orientation <= 8;
            }
          }
          return false;
        }
      }
      offset += 2 + segLen;
    }
    return false;
  }

  /// Public helper for compressing and base64-encoding scan images for local SQLite storage.
  /// On Android/iOS/Desktop (native isolates), compresses > 1.2 MB images or EXIF-rotated
  /// camera photos off the UI thread so every queued page is upright and crisp for Vision OCR.
  /// On Flutter Web (no native isolates and no Android CursorWindow limit), skips pure-Dart
  /// software decode/re-encode so the browser main thread never freezes on commit.
  Future<({String base64, String mimeType})> prepareImageForStorage(Uint8List bytes) async {
    final isPng = bytes.length > 4 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47;
    final defaultMime = isPng ? 'image/png' : 'image/jpeg';
    final needsOrientationBake = !isPng && hasNonNormalExifOrientation(bytes);

    // Fast path: on Web (single-threaded JS) or when already upright & compact (<= 1.2 MB),
    // encode directly (< 2 ms) without degrading handwriting stroke sharpness.
    if (kIsWeb || (bytes.length <= 1200000 && !needsOrientationBake)) {
      return (base64: base64Encode(bytes), mimeType: defaultMime);
    }

    try {
      final compressed = await compute(_compressForSqliteStorageIsolate, bytes)
          .timeout(const Duration(seconds: 6), onTimeout: () => null);
      if (compressed != null && compressed.isNotEmpty) {
        return (base64: base64Encode(compressed), mimeType: 'image/jpeg');
      }
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[FormOCR] SQLite storage compression failed: $e');
      }
    }

    // Fallback: encode directly (Android SQLite reader safely streams >800KB values via SUBSTR chunks)
    return (base64: base64Encode(bytes), mimeType: defaultMime);
  }

  /// Prepares an image for cloud Vision OCR (Gemini & Claude):
  /// - Always bakes non-normal EXIF rotation tags (even on <= 3.5 MB phone photos) so
  ///   portrait camera captures never arrive sideways at the Vision model.
  /// - Preserves full original sharpness when upright and <= 3.5 MB.
  /// - Resizes > 3.5 MB photos cleanly to <= 2400px JPEG q=90 off the UI thread.
  Future<({String base64, String mimeType})> _prepareImage(Uint8List bytes) async {
    final isPng = bytes.length > 4 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47;
    final defaultMime = isPng ? 'image/png' : 'image/jpeg';
    final needsOrientationBake = !isPng && hasNonNormalExifOrientation(bytes);

    // Fast path: if already upright AND <= 3.5 MB, avoid software recompression entirely
    // to preserve maximum handwriting & checkbox sharpness.
    if (bytes.length <= 3500000 && !needsOrientationBake) {
      return (base64: base64Encode(bytes), mimeType: defaultMime);
    }

    // Heavy / orientation-bake path: bake EXIF orientation and cap at 2400px JPEG q=90.
    // On native platforms, offload to a background isolate (compute) to keep UI thread fluid.
    if (!kIsWeb) {
      try {
        final resized = await compute(_resizeImageIsolate, bytes);
        if (resized != null) {
          return (base64: base64Encode(resized), mimeType: 'image/jpeg');
        }
      } catch (e) {
        if (kDebugMode) {
          debugPrint('[FormOCR] Background resize failed: $e');
        }
      }
    } else {
      // On web, yield to the event loop so the UI can paint before running image resize
      await Future<void>.delayed(Duration.zero);
      try {
        final rawDecoded = img.decodeImage(bytes);
        if (rawDecoded != null) {
          final decoded = img.bakeOrientation(rawDecoded);
          final target = (decoded.width > 2400 || decoded.height > 2400)
              ? img.copyResize(
                  decoded,
                  width: decoded.width > decoded.height ? 2400 : null,
                  height: decoded.height >= decoded.width ? 2400 : null,
                )
              : decoded;
          final compressedJpg = img.encodeJpg(target, quality: 90);
          return (base64: base64Encode(compressedJpg), mimeType: 'image/jpeg');
        }
      } catch (e) {
        if (kDebugMode) {
          debugPrint('[FormOCR] Image resize skipped: $e');
        }
      }
    }

    return (base64: base64Encode(bytes), mimeType: defaultMime);
  }

  /// Maps structured JSON returned by Gemini to [OcrScanResultModel].
  OcrScanResultModel _mapJsonToScanResult({
    required Map<String, dynamic> parsedData,
    required String imagePath,
    required int fallbackPageNumber,
  }) {
    final int? explicitDetectedPage = () {
      final dp = (parsedData['detectedPage'] as num?)?.toInt();
      if (dp == 0 || dp == 1 || dp == 2) return dp;
      final pn = (parsedData['pageNumber'] as num?)?.toInt();
      if (pn == 1 || pn == 2) return pn;
      return null;
    }();
    final int detectedPage = explicitDetectedPage ?? fallbackPageNumber;

    final rawDemo = (parsedData['demographics'] as Map<String, dynamic>?) ?? {};
    final rawFormPageCode = (parsedData['formPageCode'] ??
            rawDemo['formPageCode'] ??
            '')
        .toString()
        .trim();
    final parsedFormPageCode = FormPageIdentity.parse(rawFormPageCode);
    final rawObs = (parsedData['obstetrics'] as Map<String, dynamic>?) ?? {};
    final rawVitals = (parsedData['vitals'] as Map<String, dynamic>?) ?? {};
    final rawPop = (parsedData['popStaging'] as Map<String, dynamic>?) ?? {};
    int? parseHandwrittenInt(dynamic raw) {
      if (raw == null) return null;
      if (raw is int) return raw;
      if (raw is num) return raw.toInt();
      var s = raw.toString().trim();
      if (s.isEmpty || s.toLowerCase() == 'null') return null;
      const dev = ['०', '१', '२', '३', '४', '५', '६', '७', '८', '९'];
      for (int i = 0; i < dev.length; i++) {
        s = s.replaceAll(dev[i], i.toString());
      }
      final m = RegExp(r'-?\d+').firstMatch(s);
      return m != null ? int.tryParse(m.group(0)!) : null;
    }

    String cleanHandwrittenDigits(dynamic raw) {
      if (raw == null) return '';
      var s = raw.toString().trim();
      if (s.isEmpty || s.toLowerCase() == 'null') return '';
      const dev = ['०', '१', '२', '३', '४', '५', '६', '७', '८', '९'];
      for (int i = 0; i < dev.length; i++) {
        s = s.replaceAll(dev[i], i.toString());
      }
      // Strip explicit +977 / 00977 country code, or bare 977 only when total digits > 10
      // (so valid 10-digit NTC mobile numbers like 9779028646 are NEVER corrupted).
      s = s.replaceFirst(RegExp(r'^(?:\+|00)977[\s\-]*'), '');
      var digits = s.replaceAll(RegExp(r'[^0-9]'), '');
      if (digits.length > 10 && digits.startsWith('977')) {
        digits = digits.substring(3);
      }
      return digits;
    }

    bool? parseHandwrittenBool(dynamic raw) {
      if (raw == null) return null;
      if (raw is bool) return raw;
      if (raw is num) return raw != 0;
      final s = raw.toString().trim().toLowerCase();
      if (s.isEmpty || s == 'null' || s == '-' || s == '—') return null;
      if (s == 'true' || s == 'yes' || s == 'y' || s == '1' || s == 'checked' || s == 'हो' || s == 'छ') return true;
      if (s == 'false' || s == 'no' || s == 'n' || s == '0' || s == 'unchecked' || s == 'होइन' || s == 'छैन') return false;
      return null;
    }

    String cleanNullableText(dynamic raw) {
      final s = raw?.toString().trim() ?? '';
      return (s.isEmpty || s.toLowerCase() == 'null' || s == '—' || s == '-') ? '' : s;
    }

    String normalizeDiagnosisItem(String raw) {
      var cleaned = raw.trim().replaceFirst(RegExp(r'^other\s*:\s*', caseSensitive: false), '').trim();
      if (cleaned.isEmpty) return '';
      final low = cleaned.toLowerCase();
      for (final d in ClinicalConstants.defaultDiagnoses) {
        if (d.toLowerCase() == low) return d;
      }
      return switch (low) {
        'candidiasis' || 'candida' || 'vaginal candidiasis' => 'candid infection',
        'bv' || 'bacterial vaginitis' => 'bacterial vaginosis',
        'trichomoniasis' => 'trichomonas',
        'pelvic inflammatory disease' => 'PID',
        'atrophic vaginitis' || 'vaginal atrophy' => 'atrophy vagina',
        'uterine fibroid' || 'fibroid' || 'uterine myoma' => 'myoma',
        'lichen sclerosus' => 'lichen sclerosis',
        'condyloma' || 'genital warts' => 'condylomata',
        'cervical cancer' || 'ca cervix' => 'cervical carcinoma',
        'sui' || 'stress urinary incontinence' => 'stress incontinence',
        'uui' || 'urge urinary incontinence' => 'urge incontinence',
        'weak pelvic floor' => 'weak pelvic floor muscle',
        'hypertonic pelvic floor' => 'hypertonic pelvic floor muscle',
        _ => cleaned,
      };
    }

    String normalizeMedicationItem(String raw) {
      var cleaned = raw.trim().replaceFirst(RegExp(r'^other(?:\s+medication)?\s*:\s*', caseSensitive: false), '').trim();
      if (cleaned.isEmpty) return '';
      final low = cleaned.toLowerCase();
      for (final m in ClinicalConstants.defaultMedications) {
        if (m.toLowerCase() == low) return m;
      }
      return switch (low) {
        'clotrimazole' || 'clotrimazol' || 'clotrimazole (canesten)' || 'canesten' => 'clotrimazol (canesten)',
        'estradiol' || 'estradiol cream' || 'estradiol creme' => 'estradiol crème',
        'metronidazole' || 'flagyl' => 'metronidazol',
        'doxy' => 'doxycycline',
        'azithro' => 'azithromycin',
        'nitrofurantoin' => 'nitrofurantoine',
        'ciprofloxacin' || 'cipro' => 'ciproflox',
        'miracin' => 'mirasin',
        'clobetasol cream' || 'clobetasol ointment' => 'clobetasol',
        _ => cleaned,
      };
    }

    String normalizeCounselingItem(String raw) {
      final low = raw.trim().toLowerCase();
      for (final opt in ClinicalConstants.counselingOptions) {
        if (opt.toLowerCase() == low) return opt;
      }
      return raw.trim();
    }

    final rawDiagnoses = (parsedData['diagnoses'] as List<dynamic>?)
            ?.map((e) => normalizeDiagnosisItem(e.toString()))
            .where((e) => e.isNotEmpty && e.toLowerCase() != 'null')
            .toSet()
            .toList() ??
        <String>[];
    final rawMeds = (parsedData['medications'] as List<dynamic>?)
            ?.map((e) => normalizeMedicationItem(e.toString()))
            .where((e) =>
                e.isNotEmpty &&
                e.toLowerCase() != 'null' &&
                !ReportAggregationService.isDosageInstruction(e))
            .toSet()
            .toList() ??
        <String>[];
    final rawCounseling = (parsedData['counseling'] as List<dynamic>?)
            ?.map((e) => normalizeCounselingItem(e.toString()))
            .where((e) => e.isNotEmpty && e.toLowerCase() != 'null')
            .toSet()
            .toList() ??
        <String>[];
    // Station 5 extra items (Ring Pessary & Surgery)
    // NOTE: Pessary is a device fitting, NOT a dispensed medication.
    // We do NOT inject it into rawMeds. It stays in ringPessary/pessaryType/ringPessarySize.
    final rawPessarySize = parseHandwrittenInt(parsedData['ringPessarySize']) ??
        parseHandwrittenInt(rawPop['ringPessarySize']);
    final bool pessarySizeOutOfRange = rawPessarySize != null && (rawPessarySize < 45 || rawPessarySize > 110);
    final ringPessarySize = pessarySizeOutOfRange ? null : rawPessarySize;
    // Read pessaryType from Gemini (ring / ring with support / ring with knob)
    final rawPessaryType = cleanNullableText(parsedData['pessaryType']).toLowerCase();
    final String? pessaryType = rawPessaryType.isEmpty
        ? null
        : (rawPessaryType.contains('support')
            ? 'ring with support'
            : (rawPessaryType.contains('knob')
                ? 'ring with knob'
                : (rawPessaryType.contains('ring') ? 'ring' : rawPessaryType)));
    final ringPessary = parseHandwrittenBool(parsedData['ringPessary']) == true ||
        parseHandwrittenBool(rawPop['ringPessary']) == true ||
        pessaryType != null ||
        ringPessarySize != null;

    final rawSurgicalRef = cleanNullableText(parsedData['surgicalReferral']);
    final String? surgicalRef = ClinicalConstants.normalizeSurgicalReferral(rawSurgicalRef);
    final bool? parsedFollowUpNeeded = parseHandwrittenBool(parsedData['followUpNeeded']);
    final rawFollowUp = cleanNullableText(parsedData['followUpDestination']);
    final rawFollowUpHospital = cleanNullableText(parsedData['followUpHospital']);
    String? followUp;
    if (rawFollowUpHospital.isNotEmpty) {
      final lowH = rawFollowUpHospital.toLowerCase();
      if (lowH != 'none' && lowH != 'n/a' && lowH != 'na' && lowH != 'nil') {
        followUp = rawFollowUpHospital;
      }
    }
    if (followUp == null && rawFollowUp.isNotEmpty) {
      final stripped = ClinicalConstants.stripParentheses(rawFollowUp);
      final lowF = stripped.toLowerCase();
      if (lowF == 'none' || lowF == 'n/a' || lowF == 'na' || lowF == 'nil') {
        followUp = null;
      } else if (lowF == 'health post') {
        followUp = 'Health Post';
      } else if (lowF == 'gynaesupport nurse') {
        followUp = 'GynaeSupport Nurse';
      } else if (lowF == 'no follow up needed') {
        followUp = 'No follow up needed';
      } else {
        followUp = rawFollowUp;
      }
    }

    String? cleanDoctorEntry(String raw) {
      final cleaned = cleanNullableText(raw);
      if (cleaned.isEmpty) return null;
      final low = cleaned.toLowerCase();
      if (low == 'examining doctor' || low == 'doctor' || low == 'signature' || low == 'signature & nmc no.' || low == 'nmc no') {
        return null;
      }
      final parsed = DoctorProfile.parse(cleaned);
      if (!parsed.isValid) return null;
      return parsed.toStorageString();
    }

    String? cleanNurseEntry(String raw) {
      final cleaned = cleanNullableText(raw);
      if (cleaned.isEmpty) return null;
      final low = cleaned.toLowerCase();
      if (low.contains('gynaesupport') || low == 'attending nurse' || low == 'nurse' || low == 'signature' || low == 'signature & nnc no.' || low == 'nnc no') {
        return null;
      }
      final stripped = NurseProfile.stripPrefixes(cleaned);
      return stripped.isEmpty ? null : stripped;
    }

    final String? examiningDoctor = cleanDoctorEntry(parsedData['examiningDoctor']?.toString() ?? '');
    final List<String> rawAttendingDoctors = (parsedData['attendingDoctors'] as List?)
            ?.map((e) => cleanDoctorEntry(e.toString()))
            .whereType<String>()
            .toSet()
            .toList() ??
        <String>[];
    if (examiningDoctor != null &&
        examiningDoctor.isNotEmpty &&
        !rawAttendingDoctors.any((d) => DoctorProfile.namesMatch(d, examiningDoctor))) {
      rawAttendingDoctors.insert(0, examiningDoctor);
    }
    final String? examiningNurse = cleanNurseEntry(parsedData['examiningNurse']?.toString() ?? '');
    final List<String> rawAttendingNurses = (parsedData['attendingNurses'] as List?)
            ?.map((e) => cleanNurseEntry(e.toString()))
            .whereType<String>()
            .toSet()
            .toList() ??
        <String>[];
    if (examiningNurse != null &&
        examiningNurse.isNotEmpty &&
        !rawAttendingNurses.any((n) => NurseProfile.namesMatch(n, examiningNurse))) {
      rawAttendingNurses.insert(0, examiningNurse);
    }
    final rawSummary = parsedData['rawSummary']?.toString().trim() ?? '';
    final rawTreatmentLevel = parsedData['treatmentLevel']?.toString().trim() ??
        parsedData['levelOfTreatment']?.toString().trim() ??
        parsedData['consultation']?.toString().trim();
    final String? treatmentLevel = PatientModel.normalizeTreatmentLevel(rawTreatmentLevel);

    int editDistance(String a, String b) {
      if (a == b) return 0;
      if (a.isEmpty) return b.length;
      if (b.isEmpty) return a.length;
      var prev = List<int>.generate(b.length + 1, (j) => j);
      for (int i = 1; i <= a.length; i++) {
        final curr = List<int>.filled(b.length + 1, 0);
        curr[0] = i;
        for (int j = 1; j <= b.length; j++) {
          final cost = a[i - 1] == b[j - 1] ? 0 : 1;
          final del = prev[j] + 1;
          final ins = curr[j - 1] + 1;
          final sub = prev[j - 1] + cost;
          curr[j] = del < ins ? (del < sub ? del : sub) : (ins < sub ? ins : sub);
        }
        prev = curr;
      }
      return prev[b.length];
    }

    // Normalize Province (case-insensitive + 10-box truncation + phonetic/numeric/Devanagari aliases + fuzzy match)
    String normProvince(String? raw) {
      if (raw == null || raw.trim().isEmpty || raw.trim().toLowerCase() == 'null') return '';
      var str = raw.trim();
      const devDigits = ['०', '१', '२', '३', '४', '५', '६', '७', '८', '९'];
      for (int i = 0; i < devDigits.length; i++) {
        str = str.replaceAll(devDigits[i], i.toString());
      }
      // Direct Devanagari province name match
      if (str.contains('कोशी') || str.contains('कोसी')) return 'Koshi';
      if (str.contains('मधेश') || str.contains('मधेस')) return 'Madhesh';
      if (str.contains('बागमती') || str.contains('वागमती')) return 'Bagmati';
      if (str.contains('गण्डकी')) return 'Gandaki';
      if (str.contains('लुम्बिनी')) return 'Lumbini';
      if (str.contains('कर्णाली')) return 'Karnali';
      if (str.contains('सुदूर') || str.contains('सुदुर')) return 'Sudurpashchim';

      var clean = str.replaceAll(RegExp(r'[^A-Za-z0-9]'), '').toLowerCase();
      if (clean.isEmpty) return '';
      const provAliases = <String, String>{
        '1': 'koshi',
        'p1': 'koshi',
        'prov1': 'koshi',
        'province1': 'koshi',
        'kosi': 'koshi',
        '2': 'madhesh',
        'p2': 'madhesh',
        'prov2': 'madhesh',
        'province2': 'madhesh',
        'madhes': 'madhesh',
        'madesh': 'madhesh',
        'mades': 'madhesh',
        '3': 'bagmati',
        'p3': 'bagmati',
        'prov3': 'bagmati',
        'province3': 'bagmati',
        'bagamati': 'bagmati',
        'wagmati': 'bagmati',
        '4': 'gandaki',
        'p4': 'gandaki',
        'prov4': 'gandaki',
        'province4': 'gandaki',
        '5': 'lumbini',
        'p5': 'lumbini',
        'prov5': 'lumbini',
        'province5': 'lumbini',
        '6': 'karnali',
        'p6': 'karnali',
        'prov6': 'karnali',
        'province6': 'karnali',
        '7': 'sudurpashchim',
        'p7': 'sudurpashchim',
        'prov7': 'sudurpashchim',
        'province7': 'sudurpashchim',
        'sudurpashc': 'sudurpashchim',
        'sudurpashch': 'sudurpashchim',
        'sudurpasch': 'sudurpashchim',
        'sudurpaschim': 'sudurpashchim',
        'sudarpasch': 'sudurpashchim',
        'sudarpaschim': 'sudurpashchim',
        'sudarpashc': 'sudurpashchim',
        'sudarpashchim': 'sudurpashchim',
        'sudur': 'sudurpashchim',
        'sudar': 'sudurpashchim',
        'farwest': 'sudurpashchim',
        'farwestern': 'sudurpashchim',
      };
      clean = provAliases[clean] ?? clean;
      if (clean.startsWith('sudur') || clean.startsWith('sudar')) {
        return 'Sudurpashchim';
      }
      for (final p in ClinicalConstants.nepalProvinces) {
        final pLow = p.toLowerCase();
        if (pLow == clean || (clean.length >= 4 && pLow.startsWith(clean))) return p;
      }
      if (clean.length >= 4) {
        String? best;
        int bestDist = 99;
        final maxAllowed = clean.length >= 7 ? 2 : 1;
        for (final p in ClinicalConstants.nepalProvinces) {
          final d = editDistance(clean, p.toLowerCase());
          if (d <= maxAllowed && d < bestDist) {
            bestDist = d;
            best = p;
          }
        }
        if (best != null) return best;
      }
      return '';
    }

    // Normalize District (case-insensitive, space-insensitive & fuzzy handwriting match against NepalGeodata)
    String normDistrict(String? raw, String prov) {
      if (raw == null || raw.trim().isEmpty || raw.trim().toLowerCase() == 'null') return '';
      var clean = raw.replaceAll(RegExp(r'[^A-Za-z]'), '').toLowerCase();
      if (clean.isEmpty) return '';
      const phoneticAliases = <String, String>{
        'kavre': 'kavrepalanchok',
        'kabre': 'kavrepalanchok',
        'kavrepalanchowk': 'kavrepalanchok',
        'sindhupalchowk': 'sindhupalchok',
        'chitawan': 'chitwan',
        'makawanpur': 'makwanpur',
        'tanahun': 'tanahu',
        'dhanusa': 'dhanusha',
        'tehrathum': 'terhathum',
        'kapilbastu': 'kapilvastu',
        'parasi': 'nawalparasiwest',
        'nawalparasiwest': 'nawalparasiwest',
        'nawalparasieast': 'nawalparasieast',
      };
      clean = phoneticAliases[clean] ?? clean.replaceAll('chowk', 'chok');

      String cleanGeoKey(String d) => d.replaceAll(RegExp(r'[^A-Za-z]'), '').toLowerCase();

      final provDistricts = NepalGeodata.districtsFor(prov);
      for (final d in provDistricts) {
        if (cleanGeoKey(d) == clean) return d;
      }
      for (final d in provDistricts) {
        final dClean = cleanGeoKey(d);
        if (clean.contains(dClean) || (clean.length >= 4 && dClean.contains(clean))) return d;
      }
      // Search across all 77 districts if province was blank or misidentified
      for (final d in NepalGeodata.allDistricts) {
        if (cleanGeoKey(d) == clean) return d;
      }
      for (final d in NepalGeodata.allDistricts) {
        final dClean = cleanGeoKey(d);
        if (clean.contains(dClean) || (clean.length >= 4 && dClean.contains(clean))) return d;
      }
      // Fuzzy Levenshtein match for 1-2 character handwriting slips (e.g. "KATHMNDU" -> "Kathmandu", "BHAKTPUR" -> "Bhaktapur")
      if (clean.length >= 5) {
        String? bestMatch;
        int bestDist = 99;
        final maxAllowed = clean.length >= 7 ? 2 : 1;
        for (final d in NepalGeodata.allDistricts) {
          final dClean = cleanGeoKey(d);
          final dist = editDistance(clean, dClean);
          if (dist <= maxAllowed && dist < bestDist) {
            bestDist = dist;
            bestMatch = d;
          }
        }
        if (bestMatch != null) return bestMatch;
      }
      return raw.trim();
    }

    // Normalize Reasons for Visit (to canonical keys)
    List<String> normReasons(dynamic raw) {
      if (raw is! List) return <String>[];
      final result = <String>[];
      for (final item in raw) {
        final str = item.toString().toLowerCase().trim();
        if (str.isEmpty) continue;
        if (str.contains('hanging') || str.contains('prolapse') || str.contains('पाठेघर खस्ने') || str.contains('something hanging out')) {
          if (!result.contains('something hanging out')) result.add('something hanging out');
        } else if (str.contains('discharge') || str.contains('itching') || str.contains('स्राव') || str.contains('चिलाउने') || str.contains('खटिरा') || str.contains('discharge and or itching')) {
          if (!result.contains('discharge and or itching')) result.add('discharge and or itching');
        } else if (str.contains('urine') || str.contains('पिसाब') || str.contains('incontinence') || str.contains('problems passing urine')) {
          if (!result.contains('problems passing urine')) result.add('problems passing urine');
        } else if (str.contains('stool') || str.contains('दिसा') || str.contains('problems passing stool')) {
          if (!result.contains('problems passing stool')) result.add('problems passing stool');
        } else if (str.contains('menstrual') || str.contains('महिनावारी') || str.contains('menstrual problem')) {
          if (!result.contains('menstrual problem')) result.add('menstrual problem');
        } else if (str.contains('infertility') || str.contains('बाँझोपन')) {
          if (!result.contains('infertility')) result.add('infertility');
        } else if (str.contains('pain') || str.contains('दुखाई') || str.contains('तल्लो पेट')) {
          if (!result.contains('pain')) result.add('pain');
        } else if (str.contains('checkup') || str.contains('जाँच') || str.contains('check') || str.contains('general checkup')) {
          if (!result.contains('checkup')) result.add('checkup');
        } else if (ClinicalConstants.visitReasonOptions.containsKey(str)) {
          if (!result.contains(str)) result.add(str);
        } else {
          result.add(item.toString().trim());
        }
      }
      return result;
    }

    // Yellow Forms (Page 1 & Page 2) have no "Surgery Performed" field;
    // surgical outcomes belong strictly to Follow-Up encounters.
    const bool rawSurgeryDone = false;
    const String? normSurgeryType = null;

    final bool isConfirmedPage2 = explicitDetectedPage == 2;

    var normProv = normProvince(rawDemo['province']?.toString());
    final normDist = normDistrict(rawDemo['district']?.toString(), normProv);
    bool provinceDistrictMismatch = false;
    if (normProv.isEmpty && normDist.isNotEmpty) {
      normProv = NepalGeodata.provinceOf(normDist);
    } else if (normProv.isNotEmpty && normDist.isNotEmpty) {
      final expectedProv = NepalGeodata.provinceOf(normDist);
      if (expectedProv.isNotEmpty &&
          expectedProv.toLowerCase() != normProv.toLowerCase()) {
        provinceDistrictMismatch = true;
      }
    }
    // Section B does not exist on Page 2; prevent Station 2/4 findings from hallucinating intake reasons.
    final normalizedReasons = isConfirmedPage2
        ? <String>[]
        : normReasons(rawDemo['reasonsForVisit']);

    final rawAge = parseHandwrittenInt(rawDemo['age']);
    final bool ageOutOfRange = rawAge != null && (rawAge < 1 || rawAge > 120);
    final int? validatedAge = ageOutOfRange ? null : rawAge;

    final rawMaritalAge = parseHandwrittenInt(rawDemo['maritalAge']) ??
        parseHandwrittenInt(rawObs['ageAtMarriage']);
    final bool maritalAgeOutOfRange = rawMaritalAge != null &&
        (rawMaritalAge < 5 || rawMaritalAge > 80 || (validatedAge != null && rawMaritalAge > validatedAge));
    final int? validatedMaritalAge = maritalAgeOutOfRange ? null : rawMaritalAge;

    final rawMuni = cleanNullableText(rawDemo['municipality']);
    final String normMuni = () {
      if (rawMuni.isEmpty) return '';
      final expanded = NepalGeodata.normalizeMunicipality(rawMuni, district: normDist);
      // Preserve original casing when rawMuni already matches canonical spelling exactly (case-insensitive)
      if (expanded.toLowerCase() == rawMuni.toLowerCase()) return rawMuni;
      return expanded;
    }();

    // Normalize demographics (strictly Yellow Form Page 1 fields — NO caste/education/occupation)
    final demographics = <String, dynamic>{
      'firstName': cleanNullableText(rawDemo['firstName']),
      'surname': cleanNullableText(rawDemo['surname']),
      'age': validatedAge,
      'maritalStatus': () {
        final norm = ClinicalConstants.normalizeMaritalStatus(rawDemo['maritalStatus']?.toString());
        return norm.isEmpty ? null : norm;
      }(),
      'relativeName': () {
        final relName = cleanNullableText(rawDemo['relativeName']).isNotEmpty
            ? cleanNullableText(rawDemo['relativeName'])
            : cleanNullableText(rawDemo['spouseOrFatherName']);
        final relSur = cleanNullableText(rawDemo['relativeSurname']);
        if (relName.isEmpty) return relSur;
        if (relSur.isNotEmpty &&
            !relName.toLowerCase().contains(relSur.toLowerCase())) {
          return '$relName $relSur'.trim();
        }
        return relName;
      }(),
      'relativeType': () {
        // Read strictly from ticked/circled label on form (supporting both relationType and relativeType keys)
        final raw = cleanNullableText(rawDemo['relationType'] ?? rawDemo['relativeType']);
        if (raw.isNotEmpty) {
          if (raw.toLowerCase().contains('father') || raw.contains('बुबा')) return 'Father';
          if (raw.toLowerCase().contains('husband') || raw.contains('श्रीमान्')) return 'Husband';
          return raw;
        }
        return null;
      }(),
      // Legacy relativeSurname values are merged into relativeName above; keep key empty for backward compatibility.
      'relativeSurname': '',
      'mobile': cleanHandwrittenDigits(rawDemo['mobile']),
      'maritalAge': validatedMaritalAge,
      'contactPerson': cleanNullableText(rawDemo['contactPerson']),
      'contactMobile': cleanHandwrittenDigits(rawDemo['contactMobile']),
      'province': normProv,
      'district': normDist,
      'municipality': normMuni,
      'ward': cleanHandwrittenDigits(rawDemo['ward']),
      'reasonsForVisit': normalizedReasons,
      'consentTreatment': parseHandwrittenBool(rawDemo['consentTreatment']),
      'consentStoreMedicalInfo': parseHandwrittenBool(rawDemo['consentStoreMedicalInfo']),
      'patientId': () {
        final rawId = rawDemo['patientId'] ??
            rawDemo['patientTokenId'] ??
            rawDemo['patient_id'] ??
            rawDemo['tokenNo'] ??
            rawDemo['regNo'] ??
            rawDemo['registrationId'] ??
            parsedData['patientId'] ??
            parsedData['patientTokenId'] ??
            parsedData['patient_id'] ??
            parsedData['tokenNo'] ??
            '';
        final str = rawId.toString().trim();
        final norm = (str.isEmpty || str.toLowerCase() == 'null')
            ? ''
            : PatientModel.normalizePatientId(rawInput: str);
        return norm.isNotEmpty ? norm : (parsedFormPageCode.formNumber ?? '');
      }(),
      'patientTokenId': () {
        final rawId = rawDemo['patientId'] ??
            rawDemo['patientTokenId'] ??
            rawDemo['patient_id'] ??
            rawDemo['tokenNo'] ??
            rawDemo['regNo'] ??
            rawDemo['registrationId'] ??
            parsedData['patientId'] ??
            parsedData['patientTokenId'] ??
            parsedData['patient_id'] ??
            parsedData['tokenNo'] ??
            '';
        final str = rawId.toString().trim();
        final norm = (str.isEmpty || str.toLowerCase() == 'null')
            ? ''
            : PatientModel.normalizePatientId(rawInput: str);
        return norm.isNotEmpty ? norm : (parsedFormPageCode.formNumber ?? '');
      }(),
      if (parsedFormPageCode.formattedCode.isNotEmpty)
        'formPageCode': parsedFormPageCode.formattedCode,
    };

    // Normalize obstetrics (strictly Yellow Form Station 1 fields — NO gravida/deliveries-years-ago).
    // Station 1 is printed ONLY on Page 1; when Page 2 is detected, ignore any hallucinated Station 1 complaints.
    int? validateParity(int? v) => (v != null && v >= 0 && v <= 25) ? v : null;

    String normalizeDurationStr(String raw) {
      final clean = cleanNullableText(raw);
      if (clean.isEmpty) return '';
      final low = clean.toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
      if (low == '<1month' || low == '< 1 month' || low == '<1 month') return '< 1month';
      if (low == '<1year' || low == '<1 year') return '< 1 year';
      if (low == '>1year' || low == '>1 year') return '> 1 year';
      if (low == '>5years' || low == '>5 years' || low == '> 5 year') return '> 5 years';
      if (low == '>10years' || low == '>10 years' || low == '> 10 year') return '> 10 years';
      return clean;
    }

    String normalizeComplaintItem(String item) {
      final s = item.toLowerCase().trim();
      if (s.contains('prolapse') || s.contains('hanging') || s.contains('पाठेघर')) {
        return 'prolapse';
      } else if (s.contains('discharge') || s.contains('itching') || s.contains('स्राव')) {
        return 'discharge';
      } else if (s.contains('urine') || s.contains('पिसाब')) {
        return 'urine';
      } else if (s.contains('stool') || s.contains('दिसा')) {
        return 'stool';
      } else if (s.contains('menstrual') || s.contains('महिनावारी')) {
        return 'menstrual';
      } else if (s.contains('infertility') || s.contains('बाँझोपन') || s.contains('निःसन्तान')) {
        return 'infertility';
      } else if (s == 'lower_abdomen_pain' ||
          s.contains('abdomen') ||
          s.contains('abdominal') ||
          s.contains('तल्लो पेट') ||
          (s.contains('pain') && !s.contains('back'))) {
        return 'lower_abdomen_pain';
      } else if (s == 'lower_back_pain' || s.contains('back') || s.contains('ढाड') || s.contains('कम्मर')) {
        return 'lower_back_pain';
      } else if (s.contains('checkup') || s.contains('जाँच')) {
        return 'checkup';
      }
      return item.trim();
    }

    final List<String> normalizedComplaints = <String>[];
    if (!isConfirmedPage2) {
      final rawList = (rawObs['clinicalComplaints'] as List<dynamic>?)
              ?.map((e) => e.toString().trim())
              .where((e) => e.isNotEmpty)
              .toList() ??
          <String>[];
      for (final item in rawList) {
        final norm = normalizeComplaintItem(item);
        if (norm.isNotEmpty && !normalizedComplaints.contains(norm)) {
          normalizedComplaints.add(norm);
        }
      }
    }

    final Map<String, dynamic> normalizedComplaintDetails = <String, dynamic>{};
    if (!isConfirmedPage2) {
      // Gemini returns complaintDetails as a List of {complaint, subOptions, duration, remarks}.
      // The UI/viewmodel/repository expects a Map keyed by complaint name.
      final rawDetails = rawObs['complaintDetails'];

      void storeCleanDetail(String key, Map<dynamic, dynamic> rawMap) {
        final rawSub = rawMap['subOptions'] ?? rawMap['subOption'] ?? rawMap['options'];
        final subList = (rawSub is List
                ? rawSub.map(cleanNullableText)
                : cleanNullableText(rawSub).split(',').map((e) => e.trim()))
            .map(ClinicalConstants.normalizeComplaintSubOption)
            .where((e) => e.isNotEmpty)
            .toSet()
            .toList();
        final detailMap = <String, dynamic>{
          'duration': normalizeDurationStr(rawMap['duration']?.toString() ?? ''),
          'remarks': cleanNullableText(rawMap['remarks']),
          'subOption': subList.join(', '),
          if (subList.isNotEmpty) 'subOptions': subList,
        };
        // Drop empty placeholder entries so unchecked Station 1 rows never resurrect in repositories.
        if (!ClinicalConstants.hasMeaningfulComplaintDetail(detailMap)) return;
        final canonical = normalizeComplaintItem(key);
        // Promote filled Station 1 row into clinicalComplaints even if the nurse forgot to tick the far-left row checkbox!
        if (canonical.isNotEmpty && !normalizedComplaints.contains(canonical)) {
          normalizedComplaints.add(canonical);
        }
        normalizedComplaintDetails[key] = detailMap;
        if (canonical.isNotEmpty) {
          normalizedComplaintDetails[canonical] = detailMap;
        }
      }

      if (rawDetails is List) {
        for (final item in rawDetails) {
          if (item is Map) {
            final key = cleanNullableText(item['complaint']);
            if (key.isNotEmpty) {
              storeCleanDetail(key, item);
            }
          }
        }
      } else if (rawDetails is Map) {
        for (final entry in rawDetails.entries) {
          final key = cleanNullableText(entry.key);
          if (key.isNotEmpty && entry.value is Map) {
            storeCleanDetail(key, entry.value as Map);
          }
        }
      }
    }

    final obstetrics = <String, dynamic>{
      'deliveries': validateParity(
        parseHandwrittenInt(rawObs['deliveries']) ?? parseHandwrittenInt(rawObs['para']),
      ),
      'livingChildren': validateParity(parseHandwrittenInt(rawObs['livingChildren'])),
      'abortions': validateParity(parseHandwrittenInt(rawObs['abortions'])),
      'complaintsDuration':
          isConfirmedPage2 ? '' : normalizeDurationStr(rawObs['complaintsDuration']?.toString() ?? ''),
      'clinicalComplaints': normalizedComplaints,
      'complaintDetails': normalizedComplaintDetails,
    };

    // Normalize vitals with clinical range validation (strictly Yellow Form Station 3 fields)
    final rawSys = parseHandwrittenInt(rawVitals['systolicBp']);
    final rawDia = parseHandwrittenInt(rawVitals['diastolicBp']);
    final rawPulse = parseHandwrittenInt(rawVitals['pulseRate']) ??
        parseHandwrittenInt(rawVitals['pulse']);
    final rawSpo2 = parseHandwrittenInt(rawVitals['spo2']);
    final rawGlucose = parseHandwrittenInt(rawVitals['bloodGlucose']) ??
        parseHandwrittenInt(rawVitals['glucose']) ??
        parseHandwrittenInt(rawVitals['bloodSugar']);

    final bool bpOutOfRange =
        (rawSys != null && (rawSys < ClinicalConstants.minSystolicError || rawSys > ClinicalConstants.maxSystolicError)) ||
        (rawDia != null && (rawDia < ClinicalConstants.minDiastolicError || rawDia > ClinicalConstants.maxDiastolicError)) ||
        (rawSys != null && rawDia != null && rawSys <= rawDia);
    final bool pulseOutOfRange = rawPulse != null &&
        (rawPulse < ClinicalConstants.minPulseError || rawPulse > ClinicalConstants.maxPulseError);
    final bool spo2OutOfRange = rawSpo2 != null &&
        (rawSpo2 < ClinicalConstants.minSpO2Error || rawSpo2 > ClinicalConstants.maxSpO2Error);
    final bool glucoseOutOfRange = rawGlucose != null &&
        (rawGlucose < ClinicalConstants.minGlucoseError || rawGlucose > ClinicalConstants.maxGlucoseError);

    final parsedSys = (rawSys != null && rawSys >= ClinicalConstants.minSystolicError && rawSys <= ClinicalConstants.maxSystolicError)
        ? rawSys
        : null;
    final parsedDia = (rawDia != null && rawDia >= ClinicalConstants.minDiastolicError && rawDia <= ClinicalConstants.maxDiastolicError)
        ? rawDia
        : null;
    final parsedPulse = pulseOutOfRange ? null : rawPulse;
    final parsedSpo2 = spo2OutOfRange ? null : rawSpo2;
    final parsedGlucose = glucoseOutOfRange ? null : rawGlucose;

    final cleanEcg = () {
      final raw = cleanNullableText(rawVitals['ecg']);
      if (raw.isEmpty) return '';
      final low = raw.toLowerCase();
      if (low == 'normal' || low == 'normal sinus' || low == 'nsr') return 'Normal Sinus';
      if (low == 'abnormal') return 'Abnormal';
      if (low == 'not done' || low == 'not_done') return 'Not Done';
      return raw;
    }();
    final cleanEcgNotes = cleanNullableText(rawVitals['ecgNotes']);

    final vitals = <String, dynamic>{
      'systolicBp': parsedSys,
      'diastolicBp': parsedDia,
      'pulseRate': parsedPulse,
      'pulse': parsedPulse,
      'spo2': parsedSpo2,
      'bloodGlucose': parsedGlucose,
      'glucose': parsedGlucose,
      'urineTest': () {
        final raw = cleanNullableText(rawVitals['urineTest']);
        if (raw.isEmpty) return null;
        final low = raw.toLowerCase();
        if (low == 'normal' || low == 'neg' || low == 'negative') return 'normal';
        if (low == 'pos' || low == 'positive') return 'pos';
        return raw;
      }(),
      'pregnancyTest': () {
        final raw = cleanNullableText(rawVitals['pregnancyTest']).toLowerCase();
        if (raw.isEmpty) return null;
        if (raw.contains('pos')) return 'pos';
        if (raw.contains('not') || raw.contains('done')) return 'not_done';
        if (raw.contains('neg')) return 'neg';
        return null;
      }(),
      'ecg': cleanEcg,
      // Never copy ecg chip value into ecgNotes when handwritten notes are blank
      'ecgNotes': cleanEcgNotes,
    };

    // Normalize POP Staging (strictly Yellow Form Station 2 fields) with bounds enforcement
    // Preserve null for undetected stages — do NOT default to 0
    int? clampPopStage(int? v, int maxAllowed) =>
        (v != null && v >= 0 && v <= maxAllowed) ? v : null;
    final rawAnt = parseHandwrittenInt(rawPop['anteriorStage']);
    final rawMid = parseHandwrittenInt(rawPop['middleStage']);
    final rawPost = parseHandwrittenInt(rawPop['posteriorStage']);
    final int? ant = clampPopStage(rawAnt, ClinicalConstants.maxStageAnterior);
    final int? mid = clampPopStage(rawMid, ClinicalConstants.maxStageMiddle);
    final int? post = clampPopStage(rawPost, ClinicalConstants.maxStagePosterior);
    final List<int> nonNullCompStages = [?ant, ?mid, ?post];
    final int? maxCompStage = nonNullCompStages.isNotEmpty
        ? nonNullCompStages.reduce((a, b) => a > b ? a : b)
        : null;
    final int? rawHighestStage = clampPopStage(
      parseHandwrittenInt(rawPop['highestPopStage']) ??
          parseHandwrittenInt(rawPop['highestStage']) ??
          parseHandwrittenInt(rawPop['stage']),
      ClinicalConstants.maxStageHighest,
    );
    final int? popStageNum = rawHighestStage ?? maxCompStage;
    final bool hasPopStageMismatch =
        rawHighestStage != null && maxCompStage != null && rawHighestStage != maxCompStage;

    String? nullableRemark(dynamic raw) {
      final s = cleanNullableText(raw);
      return s.isEmpty ? null : s;
    }

    final cleanPelvicTone = () {
      final s = cleanNullableText(rawPop['pelvicFloorTone']).toLowerCase();
      if (s.isEmpty) return null;
      final hasWeak = s.contains('weak') || s.contains('lax');
      final hasHyper = s.contains('hypertonic') || s.contains('tight');
      final hasNormal = s.contains('normal');
      if (hasWeak && hasHyper) return 'weak, hypertonic';
      if (hasHyper) return 'hypertonic';
      if (hasWeak) return 'weak';
      if (hasNormal) return 'normal';
      return s;
    }();

    final popStaging = <String, dynamic>{
      'anteriorStage': ant,
      'middleStage': mid,
      'posteriorStage': post,
      'highestPopStage': popStageNum,
      'highestStage': popStageNum,
      'stage': popStageNum,
      'uterusInside': parseHandwrittenBool(rawPop['uterusInside']),
      'pelvicFloorTone': cleanPelvicTone,
      'vulvaRemarks': nullableRemark(rawPop['vulvaRemarks']),
      'cervixRemarks': nullableRemark(rawPop['cervixRemarks'] ?? rawPop['cervixDescription']),
      'vaginaRemarks': nullableRemark(rawPop['vaginaRemarks']),
      'uterusRemarks': nullableRemark(rawPop['uterusRemarks']),
      'ringPessary': ringPessary,
      'ringPessarySize': ringPessarySize,
      'surgeryDone': rawSurgeryDone,
      'surgeryType': normSurgeryType,
    };

    // Compute field confidences
    final confidences = <String, double>{};
    void markConf(String key, dynamic value) {
      if (value != null) {
        if (value is String && value.isNotEmpty) {
          confidences[key] = 0.96;
        } else if (value is num) {
          confidences[key] = 0.98;
        } else if (value is List && value.isNotEmpty) {
          confidences[key] = 0.95;
        } else if (value is bool) {
          confidences[key] = 0.99;
        }
      }
    }

    demographics.forEach(markConf);
    if (demographics['firstName']?.toString().isNotEmpty == true) {
      confidences['firstName'] = 0.96;
      confidences['name'] = 0.96;
    }
    if (demographics['surname']?.toString().isNotEmpty == true) {
      confidences['surname'] = 0.96;
      confidences['name'] = 0.96;
    }
    if (demographics['relativeName']?.toString().isNotEmpty == true) {
      confidences['relativeName'] = 0.96;
      confidences['relative'] = 0.96;
    }
    if (demographics['relativeSurname']?.toString().isNotEmpty == true) {
      confidences['relativeSurname'] = 0.96;
      confidences['relative'] = 0.96;
    }
    obstetrics.forEach(markConf);
    vitals.forEach(markConf);
    popStaging.forEach(markConf);

    // Populate composite Tab-5 verification confidence keys so valid Gemini fields don't show LOW 50%
    if (normProv.isNotEmpty || normDist.isNotEmpty || normMuni.isNotEmpty) {
      confidences['location'] = provinceDistrictMismatch ? 0.55 : 0.95;
    }
    if (provinceDistrictMismatch) {
      confidences['province'] = 0.55;
      confidences['location'] = 0.55;
    }
    if (demographics['consentTreatment'] != null || demographics['consentStoreMedicalInfo'] != null) {
      confidences['consent'] = 0.98;
    }
    if (parsedSys != null || parsedDia != null) {
      confidences['bp'] = bpOutOfRange ? 0.55 : 0.96;
    }
    if (vitals['urineTest'] != null || vitals['pregnancyTest'] != null) {
      confidences['labs'] = 0.96;
    }
    if (ageOutOfRange) confidences['age'] = 0.55;
    if (maritalAgeOutOfRange) confidences['maritalAge'] = 0.55;
    if (bpOutOfRange) {
      confidences['bp'] = 0.55;
      confidences['systolicBp'] = 0.55;
      confidences['diastolicBp'] = 0.55;
    }
    if (pulseOutOfRange) confidences['pulseRate'] = 0.55;
    if (spo2OutOfRange) confidences['spo2'] = 0.55;
    if (glucoseOutOfRange) confidences['bloodGlucose'] = 0.55;
    if (pessarySizeOutOfRange) confidences['ringPessarySize'] = 0.55;
    if (hasPopStageMismatch) {
      // Flag low confidence when Station 4 highest POP stage conflicts with Station 2 compartments
      // so the verification UI highlights POP Staging for manual confirmation.
      confidences['popStaging'] = 0.55;
      for (final popKey in ['anteriorStage', 'middleStage', 'posteriorStage', 'highestPopStage']) {
        if (popStaging[popKey] != null) {
          confidences[popKey] = 0.55;
        }
      }
    }
    if (rawDiagnoses.isNotEmpty) confidences['diagnoses'] = 0.95;
    if (rawMeds.isNotEmpty) confidences['medications'] = 0.95;
    if (surgicalRef != null && surgicalRef.isNotEmpty && surgicalRef != 'None') confidences['surgicalReferral'] = 0.95;
    if (followUp != null && followUp.isNotEmpty) confidences['followUpDestination'] = 0.95;
    if (treatmentLevel != null) confidences['treatmentLevel'] = 0.95;

    // Apply model-reported uncertainFields to flag borderline handwriting/checkbox reads
    // as LOW (0.55) in the verification UI instead of masking them behind synthetic 96% green.
    final rawUncertain = parsedData['uncertainFields'];
    final Set<String> uncertainDateKeys = <String>{};
    if (rawUncertain is List) {
      for (final rawKey in rawUncertain) {
        var key = rawKey?.toString().trim() ?? '';
        if (key.isEmpty || key.toLowerCase() == 'null') continue;
        // Strip optional section prefixes like "demographics.firstName" or "popStaging.anteriorStage"
        final dotIdx = key.lastIndexOf('.');
        if (dotIdx >= 0 && dotIdx < key.length - 1) {
          key = key.substring(dotIdx + 1).trim();
        }
        if (key.isEmpty) continue;
        confidences[key] = 0.55;
        final lower = key.toLowerCase();
        if (lower == 'firstname' || lower == 'surname' || lower == 'name') {
          confidences['name'] = 0.55;
        } else if (lower == 'relativename' || lower == 'relativesurname') {
          confidences['relative'] = 0.55;
        } else if (lower == 'province' || lower == 'district' || lower == 'municipality' || lower == 'palika') {
          confidences['location'] = 0.55;
        } else if (lower == 'systolicbp' || lower == 'diastolicbp' || lower == 'bp') {
          confidences['bp'] = 0.55;
        } else if (lower == 'urinetest' || lower == 'pregnancytest' || lower == 'labs') {
          confidences['labs'] = 0.55;
        } else if (lower == 'consenttreatment' || lower == 'consentstoremedicalinfo') {
          confidences['consent'] = 0.55;
        } else if (lower == 'anteriorstage' ||
            lower == 'middlestage' ||
            lower == 'posteriorstage' ||
            lower == 'highestpopstage' ||
            lower == 'popstaging') {
          confidences['popStaging'] = 0.55;
        } else if (lower.contains('date')) {
          uncertainDateKeys.add(key);
        }
      }
    }

    final overallConf = confidences.isEmpty
        ? 0.50
        : double.parse(
            (confidences.values.reduce((a, b) => a + b) / confidences.length)
                .toStringAsFixed(2),
          );

    // Construct readable rawText for clinical inspection & verification
    final buffer = StringBuffer();
    buffer.writeln('[AUTOMATED FORM OCR]');
    buffer.writeln('Page: $detectedPage');
    if (treatmentLevel != null) {
      buffer.writeln('Consultation: ${(treatmentLevel == "counseling" || treatmentLevel == "council_level") ? "Counseling" : "Gynocheckup"}');
    }
    if (demographics['firstName'] != '' || demographics['surname'] != '') {
      buffer.writeln('Patient Name: ${demographics['firstName']} ${demographics['surname']}');
      final relFull = [
        demographics['relativeName']?.toString().trim() ?? '',
        demographics['relativeSurname']?.toString().trim() ?? '',
      ].where((s) => s.isNotEmpty).join(' ');
      buffer.writeln('Age: ${demographics['age'] ?? 'N/A'}, Marital: ${demographics['maritalStatus']}, Relative: $relFull (${demographics['relativeType'] ?? 'Relative'})');
      buffer.writeln('Location: Ward ${demographics['ward']}, ${demographics['municipality']}, ${demographics['district']}, ${demographics['province']}');
      buffer.writeln('Mobile: ${demographics['mobile']}, Contact: ${demographics['contactPerson']} (${demographics['contactMobile']})');
      final reasons = demographics['reasonsForVisit'] as List?;
      if (reasons != null && reasons.isNotEmpty) {
        buffer.writeln('Reasons for Visit: ${reasons.join(', ')}');
      }
    }
    if (obstetrics['deliveries'] != null) {
      buffer.writeln('Obstetrics: Deliveries(P) ${obstetrics['deliveries']}, Living ${obstetrics['livingChildren']}, Abortions ${obstetrics['abortions']}');
      if (obstetrics['complaintsDuration'] != '') {
        buffer.writeln('Complaints Duration: ${obstetrics['complaintsDuration']}');
      }
      final complaints = obstetrics['clinicalComplaints'] as List?;
      if (complaints != null && complaints.isNotEmpty) {
        buffer.writeln('Clinical Complaints: ${complaints.join(', ')}');
      }
    }
    if (vitals['systolicBp'] != null) {
      buffer.writeln('Vitals: BP ${vitals['systolicBp']}/${vitals['diastolicBp']} mmHg, Pulse ${vitals['pulseRate']} bpm, SpO2 ${vitals['spo2']}%, Blood Glucose ${vitals['bloodGlucose']} mg/dL');
      buffer.writeln('Labs: Urine: ${vitals['urineTest']}, UPT: ${vitals['pregnancyTest']}');
    }
    if (popStaging['highestPopStage'] != null) {
      buffer.writeln('POP Staging: Highest Stage ${popStaging['highestPopStage']} (Anterior: ${popStaging['anteriorStage']}, Middle: ${popStaging['middleStage']}, Posterior: ${popStaging['posteriorStage']})');
      buffer.writeln('POP Exam: Uterus Inside: ${popStaging['uterusInside'] == true ? "Yes" : "No"}, Pelvic Floor Muscle: ${popStaging['pelvicFloorTone']}');
    }
    if (rawDiagnoses.isNotEmpty) {
      buffer.writeln('Diagnoses: ${rawDiagnoses.join(', ')}');
    }
    if (rawMeds.isNotEmpty) {
      buffer.writeln('Prescriptions: ${rawMeds.join(', ')}');
    }
    if (surgicalRef != null && surgicalRef.isNotEmpty && surgicalRef != 'None') {
      buffer.writeln('Surgical Referral: $surgicalRef');
    }
    if (followUp != null && followUp.isNotEmpty) {
      buffer.writeln('Follow-up Destination: $followUp');
    }
    if (examiningDoctor != null && examiningDoctor.isNotEmpty) {
      buffer.writeln('Examining Doctor: $examiningDoctor');
    }
    if (examiningNurse != null && examiningNurse.isNotEmpty) {
      buffer.writeln('Examining Nurse: $examiningNurse');
    }
    if (rawSummary.isNotEmpty) {
      buffer.writeln('\n--- DETECTED TEXT SUMMARY ---\n$rawSummary');
    }

    // Extract station dates from Gemini response (checking both top-level and section maps)
    String? intakeDate = _extractDate(
      parsedData['intakeDate'] ??
          rawDemo['intakeDate'] ??
          parsedData['date'] ??
          rawDemo['date'] ??
          parsedData['registrationDate'] ??
          rawDemo['registrationDate'],
    );
    String? anamnesisDate = _extractDate(
      parsedData['anamnesisDate'] ??
          rawObs['anamnesisDate'] ??
          rawDemo['anamnesisDate'],
    );
    intakeDate ??= anamnesisDate;
    String? examDate = _extractDate(parsedData['examDate'] ?? rawPop['examDate']);
    String? labTestDate = _extractDate(parsedData['labTestDate'] ?? rawVitals['labTestDate']);
    String? conclusionDate = _extractDate(parsedData['conclusionDate']);
    String? treatmentDate = _extractDate(parsedData['treatmentDate']);
    String? outtakeDate = _extractDate(parsedData['outtakeDate']);

    // Single-page station date consensus check: ONLY fix 01 vs 07 month confusion on
    // ALREADY non-null station dates — NEVER backfill intentionally blank station dates!
    final stationDates = [examDate, labTestDate, conclusionDate, treatmentDate, outtakeDate]
        .where((d) => d != null && d.isNotEmpty)
        .map((d) => d!)
        .toList();
    if (stationDates.length >= 2) {
      final counts = <String, int>{};
      for (final d in stationDates) {
        counts[d] = (counts[d] ?? 0) + 1;
      }
      final dominant = counts.entries.reduce((a, b) => a.value > b.value ? a : b).key;
      if ((counts[dominant] ?? 0) >= 2) {
        if (intakeDate != null && _differsOnlyByMonth01vs07(intakeDate, dominant)) {
          intakeDate = dominant;
        }
        if (anamnesisDate != null && _differsOnlyByMonth01vs07(anamnesisDate, dominant)) {
          anamnesisDate = dominant;
        }
        if (examDate != null && _differsOnlyByMonth01vs07(examDate, dominant)) {
          examDate = dominant;
        }
        if (labTestDate != null && _differsOnlyByMonth01vs07(labTestDate, dominant)) {
          labTestDate = dominant;
        }
        if (conclusionDate != null && _differsOnlyByMonth01vs07(conclusionDate, dominant)) {
          conclusionDate = dominant;
        }
        if (treatmentDate != null && _differsOnlyByMonth01vs07(treatmentDate, dominant)) {
          treatmentDate = dominant;
        }
        if (outtakeDate != null && _differsOnlyByMonth01vs07(outtakeDate, dominant)) {
          outtakeDate = dominant;
        }
      }
    }
    if (intakeDate != null && intakeDate.isNotEmpty) {
      confidences['date'] = uncertainDateKeys.isNotEmpty ? 0.55 : 0.96;
      demographics['intakeDate'] = intakeDate;
      demographics['date'] = intakeDate;
      buffer.writeln('Date: $intakeDate BS');
    } else if (stationDates.isNotEmpty) {
      confidences['date'] = uncertainDateKeys.isNotEmpty ? 0.55 : 0.96;
    }
    if (anamnesisDate != null && anamnesisDate.isNotEmpty) {
      demographics['anamnesisDate'] = anamnesisDate;
      buffer.writeln('Anamnesis Date: $anamnesisDate BS');
    }

    // Extract clinical notes from Station 6
    final rawClinicalNotes = parsedData['clinicalNotes']?.toString().trim();
    final String? clinicalNotes = (rawClinicalNotes != null && rawClinicalNotes.isNotEmpty && rawClinicalNotes.toLowerCase() != 'null')
        ? rawClinicalNotes
        : null;

    final initialScan = OcrScanResultModel(
      pageNumber: detectedPage,
      detectedPage: explicitDetectedPage ?? parsedFormPageCode.pageNumber,
      imagePath: imagePath,
      isDualPage: fallbackPageNumber == 0 && explicitDetectedPage == null,
      isSimulated: false,
      ocrEngine: AppConstants.ocrEngineGeminiFlash,
      demographics: demographics,
      obstetrics: obstetrics,
      vitals: vitals,
      popStaging: popStaging,
      diagnoses: rawDiagnoses,
      counseling: rawCounseling,
      medications: rawMeds,
      surgicalReferral: surgicalRef,
      followUpNeeded: parsedFollowUpNeeded,
      followUpDestination: (followUp?.isNotEmpty == true) ? followUp : null,
      surgeryDone: rawSurgeryDone,
      surgeryType: normSurgeryType,
      ringPessary: ringPessary,
      pessaryType: pessaryType,
      ringPessarySize: ringPessarySize,
      examiningDoctor: examiningDoctor,
      attendingDoctors: rawAttendingDoctors.isNotEmpty
          ? rawAttendingDoctors
          : (examiningDoctor != null ? [examiningDoctor] : const []),
      examiningNurse: examiningNurse,
      attendingNurses: rawAttendingNurses,
      treatmentLevel: treatmentLevel,
      clinicalNotes: clinicalNotes,
      intakeDate: intakeDate,
      anamnesisDate: anamnesisDate,
      examDate: examDate,
      labTestDate: labTestDate,
      conclusionDate: conclusionDate,
      treatmentDate: treatmentDate,
      outtakeDate: outtakeDate,
      fieldConfidences: confidences,
      overallConfidence: overallConf,
      rawText: buffer.toString(),
      scannedAt: DateTime.now(),
    );

    final inferredPage = FormPageIdentity.inferPageNumber(initialScan);
    final effectivePage = (explicitDetectedPage == 0 && inferredPage == 0)
        ? 0
        : (fallbackPageNumber == 0 &&
                explicitDetectedPage == null &&
                parsedFormPageCode.pageNumber == null)
            ? 0
            : (inferredPage ?? detectedPage);
    return initialScan.copyWith(
      pageNumber: effectivePage,
      detectedPage: inferredPage,
    );
  }

  /// Extract and validate a date string from Gemini JSON.
  /// Returns canonical YYYY-MM-DD format or null.
  static String? _extractDate(dynamic raw) {
    if (raw == null) return null;
    var str = raw.toString().trim();
    if (str.isEmpty || str.toLowerCase() == 'null' || str == '—' || str == '-') return null;

    // Convert Devanagari numerals to ASCII digits
    const devanagari = ['०', '१', '२', '३', '४', '५', '६', '७', '८', '९'];
    for (int i = 0; i < devanagari.length; i++) {
      str = str.replaceAll(devanagari[i], i.toString());
    }
    str = str.replaceAll(RegExp(r'\s*(BS|AD)\b', caseSensitive: false), '').trim();

    // 1. Match YYYY-MM-DD, YYYY/MM/DD, or YYYY.MM.DD
    final mYmd = RegExp(r'\b(20\d{2})[-/.](\d{1,2})[-/.](\d{1,2})\b').firstMatch(str);
    if (mYmd != null) {
      final y = mYmd.group(1)!;
      var mo = int.tryParse(mYmd.group(2)!) ?? 1;
      var d = int.tryParse(mYmd.group(3)!) ?? 1;
      if (mo > 12 && d <= 12) {
        final tmp = mo;
        mo = d;
        d = tmp;
      }
      return '$y-${mo.clamp(1, 12).toString().padLeft(2, '0')}-${d.clamp(1, 32).toString().padLeft(2, '0')}';
    }

    // 2. Match DD-MM-YYYY, DD/MM/YYYY, or DD.MM.YYYY
    final mDmy = RegExp(r'\b(\d{1,2})[-/.](\d{1,2})[-/.](20\d{2})\b').firstMatch(str);
    if (mDmy != null) {
      var d = int.tryParse(mDmy.group(1)!) ?? 1;
      var mo = int.tryParse(mDmy.group(2)!) ?? 1;
      final y = mDmy.group(3)!;
      if (mo > 12 && d <= 12) {
        final tmp = mo;
        mo = d;
        d = tmp;
      }
      return '$y-${mo.clamp(1, 12).toString().padLeft(2, '0')}-${d.clamp(1, 32).toString().padLeft(2, '0')}';
    }

    // 3. Match 2-digit year e.g. 83-07-06 or 06/07/83
    final mShort = RegExp(r'^(\d{1,2})[-/.](\d{1,2})[-/.](\d{1,2})$').firstMatch(str);
    if (mShort != null) {
      final p0 = int.tryParse(mShort.group(1)!) ?? 1;
      final p1 = int.tryParse(mShort.group(2)!) ?? 1;
      final p2 = int.tryParse(mShort.group(3)!) ?? 1;
      if (p0 >= 75 && p0 <= 99) {
        final y = 2000 + p0;
        return '$y-${p1.clamp(1, 12).toString().padLeft(2, '0')}-${p2.clamp(1, 32).toString().padLeft(2, '0')}';
      } else if (p2 >= 75 && p2 <= 99) {
        final y = 2000 + p2;
        return '$y-${p1.clamp(1, 12).toString().padLeft(2, '0')}-${p0.clamp(1, 32).toString().padLeft(2, '0')}';
      }
    }

    // Try to parse other ISO formats; return null on unparseable garbage
    try {
      final dt = DateTime.parse(str);
      return '${dt.year.toString().padLeft(4, '0')}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
    } catch (_) {
      return null;
    }
  }

  static bool _differsOnlyByMonth01vs07(String a, String b) {
    if (a == b) return false;
    final aClean = a.replaceAll(RegExp(r'\s*BS', caseSensitive: false), '').trim();
    final bClean = b.replaceAll(RegExp(r'\s*BS', caseSensitive: false), '').trim();
    final ap = aClean.split(RegExp(r'[-/]'));
    final bp = bClean.split(RegExp(r'[-/]'));
    if (ap.length == 3 && bp.length == 3) {
      if (ap[0] == bp[0] && ap[2] == bp[2]) {
        final am = int.tryParse(ap[1]);
        final bm = int.tryParse(bp[1]);
        if ((am == 1 && bm == 7) || (am == 7 && bm == 1)) {
          return true;
        }
      }
    }
    return false;
  }

  void dispose() {
    _client.close();
  }
}

/// Top-level worker function for offloading EXIF baking & high-res image resizing to a background isolate.
Uint8List? _resizeImageIsolate(Uint8List bytes) {
  try {
    final rawDecoded = img.decodeImage(bytes);
    if (rawDecoded == null) return null;
    // Bake EXIF orientation before resizing/encoding so phone camera scans stay upright
    final decoded = img.bakeOrientation(rawDecoded);
    if (decoded.width > 2400 || decoded.height > 2400) {
      final resized = img.copyResize(
        decoded,
        width: decoded.width > decoded.height ? 2400 : null,
        height: decoded.height >= decoded.width ? 2400 : null,
      );
      return Uint8List.fromList(img.encodeJpg(resized, quality: 90));
    }
    return Uint8List.fromList(img.encodeJpg(decoded, quality: 90));
  } catch (_) {}
  return null;
}

/// Compresses large or EXIF-rotated scan images into high-clarity upright JPEG bytes
/// (2400px max dimension at 90% quality, stepping down to 84% only if > 1.5 MB) so fine
/// handwritten strokes and checkboxes remain razor-sharp for Gemini & Claude Vision while
/// SQLite streams Base64 safely in 800 KB chunks.
Uint8List? _compressForSqliteStorageIsolate(Uint8List bytes) {
  try {
    final rawDecoded = img.decodeImage(bytes);
    if (rawDecoded == null) return null;
    final decoded = img.bakeOrientation(rawDecoded);
    final img.Image target = (decoded.width > 2400 || decoded.height > 2400)
        ? img.copyResize(
            decoded,
            width: decoded.width > decoded.height ? 2400 : null,
            height: decoded.height >= decoded.width ? 2400 : null,
          )
        : decoded;
    var jpg = Uint8List.fromList(img.encodeJpg(target, quality: 90));
    if (jpg.length > 1500000) {
      jpg = Uint8List.fromList(img.encodeJpg(target, quality: 84));
    }
    return jpg;
  } catch (_) {
    return null;
  }
}
