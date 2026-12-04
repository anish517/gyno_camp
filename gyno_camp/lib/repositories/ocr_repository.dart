import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';
import 'package:nepali_utils/nepali_utils.dart';

import '../core/constants/app_constants.dart';
import '../core/constants/clinical_constants.dart';
import '../core/constants/nepal_geodata.dart';
import '../core/database/database_service.dart';
import '../core/database/database_tables.dart';
import '../core/utils/form_page_identifier.dart';
import '../core/utils/nepali_date_helper.dart';
import '../core/services/gemini_ocr_service.dart';
import '../core/services/mlkit_ocr_service.dart';
import '../core/services/ocr_form_service.dart';
import '../core/services/scan_photo_storage_service.dart';
import '../models/clinical_visit_model.dart';
import '../models/doctor_profile.dart';
import '../models/nurse_profile.dart';
import '../models/ocr_scan_result_model.dart';
import '../models/patient_model.dart';
import 'audit_repository.dart';
import 'patient_repository.dart';

/// Safely extracts complaintDetails as `Map<String, dynamic>` regardless of
/// whether it's a List (from Gemini) or already a Map.
Map<String, dynamic> _safeComplaintDetailsMap(dynamic raw) {
  if (raw is Map) return Map<String, dynamic>.from(raw);
  if (raw is List) {
    final result = <String, dynamic>{};
    for (final item in raw) {
      if (item is Map) {
        final key = item['complaint']?.toString().trim();
        if (key != null && key.isNotEmpty) {
          result[key] = <String, dynamic>{
            'duration': item['duration']?.toString() ?? '',
            'remarks': item['remarks']?.toString() ?? '',
            'subOption': item['subOptions'] is List
                ? (item['subOptions'] as List).join(', ')
                : (item['subOption']?.toString() ?? ''),
          };
        }
      }
    }
    return result;
  }
  return <String, dynamic>{};
}

enum OcrEngineMode { auto, onlineGemini, offlineOnly }

class TokenIdConflictException implements Exception {
  final String tokenId;
  final String existingPatientName;
  final String message;

  const TokenIdConflictException({
    required this.tokenId,
    required this.existingPatientName,
    required this.message,
  });

  @override
  String toString() => message;
}

class FormPageVerificationException implements Exception {
  /// `'FORM_NUMBER_MISMATCH'`, `'DUPLICATE_PAGE'`, `'NOT_YELLOW_FORM'`, or `'EMPTY_UNREADABLE_FORM'`.
  final String code;
  final String message;
  final String? page1FormNumber;
  final String? page2FormNumber;
  final int? slot1DetectedPage;
  final int? slot2DetectedPage;

  const FormPageVerificationException({
    required this.code,
    required this.message,
    this.page1FormNumber,
    this.page2FormNumber,
    this.slot1DetectedPage,
    this.slot2DetectedPage,
  });

  @override
  String toString() => message;
}

abstract class IOcrRepository {
  Future<OcrScanResultModel> processTextScan(
    String text, {
    int pageNumber = 0,
    String? imagePath,
  });
  Future<OcrScanResultModel> processImageScan(
    XFile imageFile, {
    int pageNumber = 0,
    OcrEngineMode engineMode = OcrEngineMode.auto,
  });
  Future<OcrScanResultModel> processDualPageScan({
    required XFile page1File,
    required XFile page2File,
    OcrEngineMode engineMode = OcrEngineMode.auto,
  });
  Future<PatientModel> commitVerifiedScan({
    required OcrScanResultModel verifiedScan,
    required String campId,
    required String campCode,
    required String userId,
    required String userName,
    String userRole = 'NURSE',
    required String deviceId,
    String? primaryDoctorName,
    List<String> attendingDoctorNames = const [],
    String? primaryNurseName,
    List<String> attendingNurseNames = const [],
    String? existingPatientUuid,
    String? existingVisitId,
    String? archiveItemId,
    DateTime? fallbackScanDate,
    Uint8List? page1ImageBytes,
    String? page1ImagePath,
    Uint8List? page2ImageBytes,
    String? page2ImagePath,
    String reviewStatus = 'verified',
    bool preservePhotoArchive = true,
    bool allowUpdateExistingByTokenId = false,
  });

  Future<OfflineScanQueueItem> enqueueOfflineScan({
    required String campId,
    required String campCode,
    Uint8List? page1Bytes,
    String? page1Path,
    Uint8List? page2Bytes,
    String? page2Path,
    String? patientTokenHint,
    String? patientIdHint,
    String? intakeDateHint,
    String? examiningNurseHint,
    String? examiningDoctorHint,
    required String userId,
    required String userName,
    required String userRole,
    required String deviceId,
    String tenantId = 'tenant_default',
  });

  Future<List<OfflineScanQueueItem>> getOfflineScanQueue({String? campId});
  Future<List<OfflineScanQueueItem>> getScanPhotoArchiveForPatient({
    String? patientUuid,
    String? patientId,
    String? campId,
    bool includePending = false,
  });
  Future<int> getPendingOfflineScanCount({String? campId});
  Future<void> swapOfflineQueueItemPages(String id);

  /// Replaces Page 1 / Page 2 photos of an EXISTING queued offline scan in-place
  /// (same row id, original `created_at` preserved). When
  /// [clearErrorAndResetToPending] is true and the row is not `completed`, the
  /// row is reset from `conflict`/`failed` back to `pending` with its error and
  /// cached extraction cleared so it can be synced again.
  Future<OfflineScanQueueItem?> updateOfflineScanQueueItemPhotos({
    required String id,
    Uint8List? page1Bytes,
    String? page1Path,
    Uint8List? page2Bytes,
    String? page2Path,
    String? patientTokenHint,
    String? intakeDateHint,
    bool clearErrorAndResetToPending = true,
  });
  Future<void> deleteOfflineScanQueueItem(String id);
  Future<void> deleteScanPhoto(String id, {int? pageNumber});
  Future<int> deleteAllScanPhotos({String? campId});
  Future<OcrScanResultModel> extractQueuedOfflineItem(
    OfflineScanQueueItem item,
  );
  Future<bool> syncSingleOfflineQueueItem(
    OfflineScanQueueItem item, {
    String? defaultUserId,
    String? defaultUserName,
    String? defaultUserRole,
    String? defaultDeviceId,
  });
  Future<int> syncAndProcessAllOfflineScans({
    String? campId,
    String? defaultUserId,
    String? defaultUserName,
    String? defaultUserRole,
    String? defaultDeviceId,
    FutureOr<void> Function(int completed, int total, String currentItemId)?
    onProgress,
  });
}

/// Optional high-scale capability interface implemented by [OcrRepository]
/// for metadata-only 1,000+ queue listing, lazy photo hydration, crash-safe
/// resumable bulk sync, and fast Android offline wrong-page pre-checks.
abstract class IScalableOfflineScanRepository {
  Future<List<OfflineScanQueueItem>> getOfflineScanQueueMetadata({
    String? campId,
  });
  Future<OfflineScanQueueItem?> getOfflineScanQueueItemById(
    String id, {
    bool includeImages = true,
  });
  Future<({Uint8List? page1, Uint8List? page2})> loadOfflineScanPhotos(
    OfflineScanQueueItem item,
  );
  Future<int> resetStuckProcessingScans({String? campId});
  Future<OfflineFormClassification?> quickClassifyOfflinePhoto(
    XFile file, {
    String campCode = '',
  });
  Future<int> syncAndProcessAllOfflineScansResumable({
    String? campId,
    String? defaultUserId,
    String? defaultUserName,
    String? defaultUserRole,
    String? defaultDeviceId,
    int concurrency = 2,
    bool Function()? isCancelled,
    Duration Function(int attempt, int? retryAfterSeconds)? retryDelayOverride,
    FutureOr<void> Function(
      int completed,
      int total,
      String currentItemId,
      OfflineScanQueueItem? updatedItem,
      String? statusMessage,
    )?
    onProgress,
  });
}

class OcrRepository implements IOcrRepository, IScalableOfflineScanRepository {
  final DatabaseService _databaseService;
  final OcrFormService _ocrService;
  final IPatientRepository _patientRepository;
  final AuditRepository _auditRepository;
  final GeminiOcrService _geminiService;
  final MlKitOcrService Function() _mlkitFactory;
  final Uuid _uuid = const Uuid();

  OcrRepository({
    DatabaseService? databaseService,
    OcrFormService? ocrService,
    IPatientRepository? patientRepository,
    AuditRepository? auditRepository,
    GeminiOcrService? geminiService,
    MlKitOcrService Function()? mlkitFactory,
  }) : _databaseService = databaseService ?? DatabaseService(),
       _ocrService = ocrService ?? const OcrFormService(),
       _patientRepository = patientRepository ?? PatientRepository(),
       _auditRepository = auditRepository ?? AuditRepository(),
       _geminiService = geminiService ?? GeminiOcrService(),
       _mlkitFactory = mlkitFactory ?? (() => MlKitOcrService());

  @override
  Future<OcrScanResultModel> processTextScan(
    String text, {
    int pageNumber = 0,
    String? imagePath,
  }) async {
    return _ocrService.parseFormText(
      text,
      pageNumber: pageNumber,
      imagePath: imagePath,
    );
  }

  @override
  Future<OcrScanResultModel> processImageScan(
    XFile imageFile, {
    int pageNumber = 0,
    OcrEngineMode engineMode = OcrEngineMode.auto,
  }) async {
    final path = imageFile.path;
    final lowerPath = path.toLowerCase();

    // Determine which form page this image represents
    final int detectedPage;
    if (pageNumber == 1 ||
        lowerPath.contains('page1') ||
        lowerPath.contains('front')) {
      detectedPage = 1;
    } else if (pageNumber == 2 ||
        lowerPath.contains('page2') ||
        lowerPath.contains('back')) {
      detectedPage = 2;
    } else {
      detectedPage = pageNumber;
    }

    // 1. If engineMode is onlineGemini or auto: try Gemini Flash multimodal OCR first
    if (engineMode == OcrEngineMode.onlineGemini ||
        engineMode == OcrEngineMode.auto) {
      try {
        if (kDebugMode) {
          debugPrint(
            '[OcrRepo] 🌐 Attempting server OCR for page $detectedPage...',
          );
        }
        final geminiResult = await _geminiService.extractFromImage(
          imageFile,
          pageNumber: detectedPage,
        );
        if (kDebugMode) {
          debugPrint(
            '[OcrRepo] ✅ Server OCR extraction succeeded for page $detectedPage',
          );
          debugPrint(
            '[OcrRepo] Demographics: ${geminiResult.demographics["firstName"]} ${geminiResult.demographics["surname"]}',
          );
        }
        return geminiResult;
      } catch (e) {
        if (engineMode == OcrEngineMode.onlineGemini) {
          // Strict online mode: propagate failure to user
          if (kDebugMode) {
            debugPrint(
              '[OcrRepo] ❌ Server OCR failed in strict online mode: $e',
            );
          }
          rethrow;
        }
        // Auto mode: log warning and smoothly fall back to On-Device OCR
        if (kDebugMode) {
          debugPrint(
            '[OcrRepo] ⚠️ Server OCR failed in AUTO mode: $e. Falling back to On-Device OCR.',
          );
        }
      }
    }

    // 2. Offline / On-Device ML Kit OCR (Android/iOS ML Kit, Windows WinRT OCR)
    return _processOfflineMlKitScan(imageFile, detectedPage: detectedPage);
  }

  Future<OcrScanResultModel> _processOfflineMlKitScan(
    XFile imageFile, {
    required int detectedPage,
  }) async {
    final path = imageFile.path;
    final mlkit = _mlkitFactory();
    String extractedText = '';
    String? ocrError;
    try {
      extractedText = await mlkit.extractText(imageFile);
      if (kDebugMode) {
        debugPrint(
          '[OcrRepo] ✅ ML Kit extracted ${extractedText.length} chars for page $detectedPage',
        );
        debugPrint('[OcrRepo] Image path: $path');
      }
    } catch (e) {
      ocrError = e.toString();
      extractedText = '';
      if (kDebugMode) {
        debugPrint(
          '[OcrRepo] ❌ ML Kit OCR FAILED for page $detectedPage: $ocrError',
        );
        debugPrint('[OcrRepo] Image path: $path');
        debugPrint('[OcrRepo] Falling back to sample text (SIMULATION MODE)');
      }
    } finally {
      await mlkit.dispose();
    }

    // extractedText is empty when OCR failed or is unavailable (Web / bad image)
    final isSimulated = extractedText.trim().isEmpty;
    final String textToProcess;
    if (isSimulated) {
      if (kDebugMode) {
        debugPrint(
          '[OcrRepo] ⚠️  SIMULATION MODE active for page $detectedPage',
        );
        if (ocrError != null) {
          debugPrint('[OcrRepo] Reason: OCR engine error — $ocrError');
        } else {
          debugPrint(
            '[OcrRepo] Reason: OCR returned empty text (image may be too blurry/dark)',
          );
        }
      }
      textToProcess = detectedPage == 1
          ? OcrFormService.samplePage1Text
          : (detectedPage == 2
                ? OcrFormService.samplePage2Text
                : OcrFormService.sampleFullFormText);
    } else {
      textToProcess = extractedText;
    }

    final result = _ocrService.parseFormText(
      textToProcess,
      pageNumber: detectedPage,
      imagePath: path,
    );

    if (kDebugMode) {
      final demo = result.demographics;
      debugPrint(
        '[OcrRepo] Parsed fields → Name: ${demo['firstName']} ${demo['surname']}, '
        'Age: ${demo['age']}, Mobile: ${demo['mobile']}, Ward: ${demo['ward']}',
      );
      debugPrint(
        '[OcrRepo] Overall confidence: ${(result.overallConfidence * 100).toStringAsFixed(0)}%',
      );
    }

    return result.copyWith(
      isSimulated: isSimulated,
      ocrEngine: isSimulated
          ? AppConstants.ocrEngineSimulation
          : AppConstants.ocrEngineMlKitOffline,
    );
  }

  /// Verifies a dual-page scan pair by Form/Token Number and Page 1 vs Page 2 identity.
  /// - Throws [FormPageVerificationException] (`FORM_NUMBER_MISMATCH`) if both pages have
  ///   different non-empty Form Numbers (e.g. `00101` vs `00102`).
  /// - Throws [FormPageVerificationException] (`DUPLICATE_PAGE`) if both images are Page 1
  ///   or both images are Page 2.
  /// - Automatically swaps `slot1Scan` and `slot2Scan` (`swapped: true`) if Page 2 was
  ///   placed in Slot 1 and Page 1 was placed in Slot 2.
  static ({
    OcrScanResultModel page1Scan,
    OcrScanResultModel page2Scan,
    bool swapped,
  })
  verifyAndOrderDualPages({
    required OcrScanResultModel slot1Scan,
    required OcrScanResultModel slot2Scan,
    String campCode = '',
  }) {
    final p1 = FormPageIdentity.inferPageNumber(slot1Scan);
    final p2 = FormPageIdentity.inferPageNumber(slot2Scan);
    final tok1 = FormPageIdentity.extractFormNumber(
      slot1Scan,
      campCode: campCode,
    );
    final tok2 = FormPageIdentity.extractFormNumber(
      slot2Scan,
      campCode: campCode,
    );

    if (p1 == 0 || p2 == 0) {
      final badSlot = (p1 == 0 && p2 == 0)
          ? 'Neither uploaded photo appears'
          : (p1 == 0
                ? 'Page 1 (Slot 1) photo does not appear'
                : 'Page 2 (Slot 2) photo does not appear');
      throw FormPageVerificationException(
        code: 'NOT_YELLOW_FORM',
        page1FormNumber: tok1,
        page2FormNumber: tok2,
        slot1DetectedPage: p1,
        slot2DetectedPage: p2,
        message:
            '$badSlot to be a Nepal MoHP Yellow Form. Please replace or delete the wrong photo.',
      );
    }

    if (tok1 != null &&
        tok2 != null &&
        tok1.toUpperCase() != tok2.toUpperCase()) {
      throw FormPageVerificationException(
        code: 'FORM_NUMBER_MISMATCH',
        page1FormNumber: tok1,
        page2FormNumber: tok2,
        slot1DetectedPage: p1,
        slot2DetectedPage: p2,
        message:
            'Form Number mismatch: one page has Form #$tok1 and the other has Form #$tok2. Both pages must belong to the same patient form.',
      );
    }

    if ((p1 == 1 && p2 == 1) || (p1 == 2 && p2 == 2)) {
      final dupLabel = p1 == 1 ? 'Page 1 (Front)' : 'Page 2 (Back)';
      final missingLabel = p1 == 1 ? 'Page 2 (Back)' : 'Page 1 (Front)';
      final formTag = (tok1 ?? tok2) != null ? ' (Form #${tok1 ?? tok2})' : '';
      throw FormPageVerificationException(
        code: 'DUPLICATE_PAGE',
        page1FormNumber: tok1,
        page2FormNumber: tok2,
        slot1DetectedPage: p1,
        slot2DetectedPage: p2,
        message:
            'Duplicate page detected: both uploaded images are $dupLabel$formTag. Please replace one slot with $missingLabel.',
      );
    }

    final isReversed =
        (p1 == 2 && p2 == 1) ||
        (p1 == 2 && p2 == null) ||
        (p1 == null && p2 == 1);
    if (isReversed) {
      return (
        page1Scan: slot2Scan.copyWith(pageNumber: 1, detectedPage: 1),
        page2Scan: slot1Scan.copyWith(pageNumber: 2, detectedPage: 2),
        swapped: true,
      );
    }

    return (
      page1Scan: slot1Scan.copyWith(pageNumber: 1, detectedPage: p1 ?? 1),
      page2Scan: slot2Scan.copyWith(pageNumber: 2, detectedPage: p2 ?? 2),
      swapped: false,
    );
  }

  @override
  Future<OcrScanResultModel> processDualPageScan({
    required XFile page1File,
    required XFile page2File,
    OcrEngineMode engineMode = OcrEngineMode.auto,
  }) async {
    final scan1 = await processImageScan(
      page1File,
      pageNumber: 1,
      engineMode: engineMode,
    );
    final scan2 = await processImageScan(
      page2File,
      pageNumber: 2,
      engineMode: engineMode,
    );
    final verified = verifyAndOrderDualPages(
      slot1Scan: scan1,
      slot2Scan: scan2,
    );
    return OcrScanResultModel.merge(verified.page1Scan, verified.page2Scan);
  }

  /// Parses form/OCR BS (years 2070..2120) or AD date strings into Gregorian AD DateTimes.
  /// Clamps out-of-range BS days against the actual month length instead of resetting to day 1.
  @visibleForTesting
  static DateTime? parseFormDateOrNull(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    var clean = raw.trim();
    if (clean.toLowerCase() == 'null' || clean == '—' || clean == '-') {
      return null;
    }
    const devanagari = ['०', '१', '२', '३', '४', '५', '६', '७', '८', '९'];
    for (int i = 0; i < devanagari.length; i++) {
      clean = clean.replaceAll(devanagari[i], i.toString());
    }
    clean = clean
        .replaceAll(RegExp(r'\s*(BS|AD)\b', caseSensitive: false), '')
        .trim();

    DateTime? bsToAdSafe(int year, int month, int day) {
      final safeMonth = month.clamp(1, 12);
      final maxDays = NepaliDateHelper.getDaysInBsMonth(
        year,
        safeMonth,
      ).clamp(1, 32);
      for (int tryDay = day.clamp(1, maxDays); tryDay >= 1; tryDay--) {
        try {
          return NepaliDateHelper.toEnglish(
            NepaliDateTime(year, safeMonth, tryDay),
          );
        } catch (_) {}
      }
      return null;
    }

    try {
      final parts = clean
          .split(RegExp(r'[-/.\s]+'))
          .where((s) => s.isNotEmpty)
          .toList();
      if (parts.length == 3) {
        final p0 = int.tryParse(parts[0]);
        final p1 = int.tryParse(parts[1]);
        final p2 = int.tryParse(parts[2]);
        if (p0 != null && p1 != null && p2 != null) {
          int y;
          int m;
          int d;
          if (p0 >= 1900) {
            y = p0;
            m = p1;
            d = p2;
          } else if (p2 >= 1900) {
            // DD-MM-YYYY or DD/MM/YYYY
            d = p0;
            m = p1;
            y = p2;
          } else if (p0 >= 75 && p0 <= 99) {
            y = 2000 + p0;
            m = p1;
            d = p2;
          } else if (p2 >= 75 && p2 <= 99) {
            d = p0;
            m = p1;
            y = 2000 + p2;
          } else {
            y = p0;
            m = p1;
            d = p2;
          }
          if (m > 12 && d <= 12) {
            final tmp = m;
            m = d;
            d = tmp;
          }
          m = m.clamp(1, 12);
          if (y >= 2070 && y <= 2120) {
            return bsToAdSafe(y, m, d);
          } else if (y >= 1900 && y < 2070) {
            return DateTime(y, m, d.clamp(1, 31));
          }
        }
      }
      final iso = DateTime.tryParse(clean);
      if (iso != null) {
        if (iso.year >= 2070 && iso.year <= 2120) {
          return bsToAdSafe(iso.year, iso.month, iso.day) ?? iso;
        }
        return iso;
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<PatientModel> commitVerifiedScan({
    required OcrScanResultModel verifiedScan,
    required String campId,
    required String campCode,
    required String userId,
    required String userName,
    String userRole = 'NURSE',
    required String deviceId,
    String? primaryDoctorName,
    List<String> attendingDoctorNames = const [],
    String? primaryNurseName,
    List<String> attendingNurseNames = const [],
    String? existingPatientUuid,
    String? existingVisitId,
    String? archiveItemId,
    DateTime? fallbackScanDate,
    Uint8List? page1ImageBytes,
    String? page1ImagePath,
    Uint8List? page2ImageBytes,
    String? page2ImagePath,
    String reviewStatus = 'verified',
    bool preservePhotoArchive = true,
    bool allowUpdateExistingByTokenId = false,
  }) async {
    final demo = verifiedScan.demographics;
    final obs = verifiedScan.obstetrics;
    final vitals = verifiedScan.vitals;
    final pop = verifiedScan.popStaging;

    // 1. Construct Patient Model
    final rawToken =
        (demo['patientId'] as String? ??
                demo['patientTokenId'] as String? ??
                '')
            .trim();

    DateTime? resolvedQueueScanDate = fallbackScanDate;
    String? queueTenantId;
    if (archiveItemId != null && archiveItemId.trim().isNotEmpty) {
      try {
        final db = await _databaseService.database;
        final qRows = await db.query(
          DatabaseTables.tableOfflineScanQueue,
          columns: ['created_at', 'tenant_id'],
          where: 'id = ?',
          whereArgs: [archiveItemId.trim()],
          limit: 1,
        );
        if (qRows.isNotEmpty) {
          resolvedQueueScanDate ??= NepaliDateHelper.parseStoredCalendarDate(
            qRows.first['created_at'],
          );
          final qt = (qRows.first['tenant_id'] as String?)?.trim();
          if (qt != null && qt.isNotEmpty) queueTenantId = qt;
        }
      } catch (_) {}
    }
    final DateTime effectiveFallbackDate = resolvedQueueScanDate != null
        ? NepaliDateHelper.normalizeNepalCalendarDate(resolvedQueueScanDate)
        : DateTime.now();

    DateTime? parseDateOrNull(String? raw) => parseFormDateOrNull(raw);

    DateTime parseDateSafe(String? raw) {
      return parseDateOrNull(raw) ?? effectiveFallbackDate;
    }

    final parsedIntake = parseDateSafe(
      verifiedScan.intakeDate ??
          demo['intakeDate'] as String? ??
          demo['date'] as String? ??
          verifiedScan.effectiveAnamnesisDate ??
          verifiedScan.anamnesisDate ??
          verifiedScan.examDate ??
          verifiedScan.treatmentDate ??
          verifiedScan.conclusionDate ??
          verifiedScan.labTestDate ??
          verifiedScan.outtakeDate,
    );
    final parsedVisit = parseDateSafe(
      verifiedScan.treatmentDate ??
          verifiedScan.conclusionDate ??
          verifiedScan.examDate ??
          verifiedScan.labTestDate ??
          verifiedScan.outtakeDate ??
          verifiedScan.effectiveAnamnesisDate ??
          verifiedScan.anamnesisDate ??
          verifiedScan.intakeDate ??
          demo['intakeDate'] as String? ??
          demo['date'] as String?,
    );

    final normalizedPatientId = PatientModel.normalizePatientId(
      rawInput: rawToken,
      campCode: campCode,
      year: parsedIntake.year,
    );

    // Resolve existing patient FIRST (Review & Correction mode) so we preserve its campId/campCode/tenantId
    PatientModel? existingPatient;
    final cleanExistingUuid = existingPatientUuid?.trim() ?? '';
    if (cleanExistingUuid.isNotEmpty) {
      final db = await _databaseService.database;
      final rows = await db.query(
        DatabaseTables.tablePatients,
        where: 'id = ?',
        whereArgs: [cleanExistingUuid],
        limit: 1,
      );
      if (rows.isNotEmpty) {
        existingPatient = PatientModel.fromMap(rows.first);
      }
      if (normalizedPatientId.isNotEmpty) {
        final tokenOwner = await _patientRepository.getPatientByPatientId(
          normalizedPatientId,
        );
        if (tokenOwner != null && tokenOwner.id != cleanExistingUuid) {
          throw TokenIdConflictException(
            tokenId: normalizedPatientId,
            existingPatientName: tokenOwner.fullName,
            message:
                'Patient Token ID "$normalizedPatientId" is already registered to ${tokenOwner.fullName}. Please enter an unused Token ID or leave blank to auto-generate.',
          );
        }
      }
    } else if (normalizedPatientId.isNotEmpty) {
      final tokenOwner = await _patientRepository.getPatientByPatientId(
        normalizedPatientId,
      );
      if (tokenOwner != null) {
        if (!allowUpdateExistingByTokenId) {
          throw TokenIdConflictException(
            tokenId: normalizedPatientId,
            existingPatientName: tokenOwner.fullName,
            message:
                'Patient Token ID "$normalizedPatientId" is already registered to ${tokenOwner.fullName}. Please change the Token ID or leave blank to auto-generate.',
          );
        }
        existingPatient = tokenOwner;
      }
    }

    final effectiveCampId =
        (existingPatient != null && existingPatient.campId.trim().isNotEmpty)
        ? existingPatient.campId.trim()
        : campId;
    final effectiveCampCode =
        (existingPatient != null && existingPatient.campCode.trim().isNotEmpty)
        ? existingPatient.campCode.trim()
        : campCode;

    // Resolve camp location, tenantId, and clinician roster for canonical matching
    String campProvince = '';
    String campDistrict = '';
    String campMunicipality = '';
    String campWard = '';
    String? campTenantId;
    List<DoctorProfile> campDoctorProfiles = const [];
    List<NurseProfile> campNurseProfiles = const [];
    try {
      final db = await _databaseService.database;
      final campRows = await db.query(
        DatabaseTables.tableCamps,
        columns: [
          'province',
          'district',
          'municipality',
          'ward',
          'tenant_id',
          'doctor_names',
          'doctor_name',
          'nurse_names',
        ],
        where: 'id = ?',
        whereArgs: [effectiveCampId],
        limit: 1,
      );
      if (campRows.isNotEmpty) {
        final cr = campRows.first;
        campProvince = (cr['province'] as String?)?.trim() ?? '';
        campDistrict = (cr['district'] as String?)?.trim() ?? '';
        campMunicipality = (cr['municipality'] as String?)?.trim() ?? '';
        campWard = (cr['ward'] as String?)?.trim() ?? '';
        final ct = (cr['tenant_id'] as String?)?.trim();
        if (ct != null && ct.isNotEmpty) campTenantId = ct;
        final rawDocs =
            (cr['doctor_names'] as String?)?.trim().isNotEmpty == true
            ? (cr['doctor_names'] as String)
            : ((cr['doctor_name'] as String?) ?? '');
        if (rawDocs.trim().isNotEmpty) {
          campDoctorProfiles = DoctorProfile.parseList(rawDocs);
        }
        final rawNurses = (cr['nurse_names'] as String?) ?? '';
        if (rawNurses.trim().isNotEmpty) {
          campNurseProfiles = NurseProfile.parseList(rawNurses);
        }
      }
    } catch (_) {}

    final effectiveTenantId =
        (existingPatient != null && existingPatient.tenantId.trim().isNotEmpty)
        ? existingPatient.tenantId.trim()
        : (queueTenantId ?? campTenantId ?? 'tenant_default');

    final resolvedDistrict = () {
      final d = (demo['district'] as String?)?.trim() ?? '';
      return d.isNotEmpty ? d : campDistrict;
    }();

    final resolvedProvince = () {
      final rawProv = (demo['province'] as String?)?.trim() ?? '';
      if (rawProv.isNotEmpty &&
          (resolvedDistrict.isEmpty ||
              NepalGeodata.districtsFor(rawProv).any(
                (d) => d.toLowerCase() == resolvedDistrict.toLowerCase(),
              ))) {
        return rawProv;
      }
      if (resolvedDistrict.isNotEmpty) {
        final mapped = NepalGeodata.provinceOf(resolvedDistrict);
        if (mapped.isNotEmpty) return mapped;
      }
      return rawProv.isNotEmpty ? rawProv : campProvince;
    }();

    final resolvedMunicipality = () {
      final m = (demo['municipality'] as String?)?.trim() ?? '';
      return m.isNotEmpty ? m : campMunicipality;
    }();

    final resolvedWard = () {
      final w = (demo['ward'] as String?)?.trim() ?? '';
      if (w.isNotEmpty) return w.padLeft(2, '0');
      if (campWard.isNotEmpty) return campWard.padLeft(2, '0');
      return '';
    }();

    bool? parseSafeBool(dynamic raw) {
      if (raw == null) return null;
      if (raw is bool) return raw;
      if (raw is num) return raw != 0;
      final s = raw.toString().trim().toLowerCase();
      if (s == 'true' || s == 'yes' || s == '1') return true;
      if (s == 'false' || s == 'no' || s == '0') return false;
      return null;
    }

    final patient = PatientModel(
      id: 'pat-${_uuid.v4()}',
      patientId: normalizedPatientId, // Pre-assigned token or auto-generated sequentially by repository if empty
      campId: effectiveCampId,
      campCode: effectiveCampCode,
      intakeDate: parsedIntake,
      firstName: (demo['firstName'] as String? ?? '').trim(),
      surname: (demo['surname'] as String? ?? '').trim(),
      age: (demo['age'] as num?)?.toInt() ?? 0,
      spouseOrFatherName: () {
        final relName = (demo['relativeName'] as String? ?? '').trim();
        final relSur = (demo['relativeSurname'] as String? ?? '').trim();
        if (relName.isEmpty) return relSur.isNotEmpty ? relSur : null;
        if (relSur.isNotEmpty &&
            !relName.toLowerCase().contains(relSur.toLowerCase())) {
          return '$relName $relSur';
        }
        return relName;
      }(),
      relationshipType: () {
        final rt = (demo['relativeType'] as String?)?.trim();
        return (rt != null && rt.isNotEmpty) ? rt : null;
      }(),
      mobile: (demo['mobile'] as String? ?? '').trim(),
      // Contact fields — now parsed by OCR service and carried through to DB
      contactPerson: demo['contactPerson'] as String?,
      contactMobile: demo['contactMobile'] as String?,
      // Marriage age — parsed from 'Age at Marriage' field on form
      maritalAge: (demo['maritalAge'] as num?)?.toInt(),
      province: resolvedProvince,
      district: resolvedDistrict,
      municipality: resolvedMunicipality,
      ward: resolvedWard,
      maritalStatus: ClinicalConstants.normalizeMaritalStatus(
        demo['maritalStatus'] as String?,
      ),
      reasonsForVisit: List<String>.from(
        demo['reasonsForVisit'] as List? ?? const <String>[],
      ),
      // Preserve consent default (true) when unextracted/null on Page-2-only or faint scans;
      // only record false when NO was explicitly marked.
      consentTreatment:
          parseSafeBool(demo['consentTreatment']) ??
          (existingPatient?.consentTreatment ?? true),
      consentStoreMedicalInfo:
          parseSafeBool(demo['consentStoreMedicalInfo']) ??
          (existingPatient?.consentStoreMedicalInfo ?? true),
      treatmentLevel: PatientModel.normalizeTreatmentLevel(
        verifiedScan.treatmentLevel ??
            demo['treatmentLevel'] as String? ??
            demo['levelOfTreatment'] as String?,
      ),
      createdAt: existingPatient?.createdAt ?? DateTime.now(),
      createdByUserId: existingPatient?.createdByUserId.isNotEmpty == true
          ? existingPatient!.createdByUserId
          : userId,
      createdByDeviceId: existingPatient?.createdByDeviceId.isNotEmpty == true
          ? existingPatient!.createdByDeviceId
          : deviceId,
      tenantId: effectiveTenantId,
    );

    final PatientRepository? concreteRepo =
        _patientRepository is PatientRepository ? _patientRepository : null;

    final PatientModel registeredPatient;
    if (existingPatient != null) {
      final updated = patient.copyWith(
        id: existingPatient.id,
        patientId: normalizedPatientId.isNotEmpty
            ? normalizedPatientId
            : existingPatient.patientId,
        campId: existingPatient.campId,
        campCode: existingPatient.campCode,
        createdAt: existingPatient.createdAt,
        createdByUserId: existingPatient.createdByUserId,
        createdByDeviceId: existingPatient.createdByDeviceId,
        tenantId: existingPatient.tenantId,
        clearTreatmentLevel: patient.treatmentLevel == null,
      );
      registeredPatient = concreteRepo != null
          ? await concreteRepo.updatePatient(
              updated,
              updatedByUserId: userId,
              updatedByUserName: userName,
              updatedByUserRole: userRole,
              deviceId: deviceId,
              pushToServer: false,
            )
          : await _patientRepository.updatePatient(
              updated,
              updatedByUserId: userId,
              updatedByUserName: userName,
              updatedByUserRole: userRole,
              deviceId: deviceId,
            );
    } else {
      registeredPatient = concreteRepo != null
          ? await concreteRepo.registerPatient(
              patient,
              createdByUserId: userId,
              createdByUserName: userName,
              createdByUserRole: userRole,
              deviceId: deviceId,
              pushToServer: false,
            )
          : await _patientRepository.registerPatient(
              patient,
              createdByUserId: userId,
              createdByUserName: userName,
              createdByUserRole: userRole,
              deviceId: deviceId,
            );
    }

    // 2. Construct Clinical Visit Model
    final rawComplaints = obs['clinicalComplaints'];
    final List<String> complaintsList = rawComplaints is List
        ? rawComplaints
              .map((e) => e.toString().trim())
              .where((e) => e.isNotEmpty)
              .toList()
        : [];
    final bool hasExplicitComplaintsList = rawComplaints is List;
    final duration = obs['complaintsDuration'] as String? ?? '';
    final Map<String, dynamic> anamnesisMap = {
      'clinicalComplaints': complaintsList,
      if (complaintsList.length == 1 && duration.isNotEmpty)
        'complaintsDuration': duration,
    };
    final complaintDetails = _safeComplaintDetailsMap(obs['complaintDetails']);

    // Helper to find complaint details across all alias formats
    Map<String, dynamic> findDetails(String key) {
      if (complaintDetails.containsKey(key)) {
        return Map<String, dynamic>.from(complaintDetails[key] as Map? ?? {});
      }
      final lk = key.toLowerCase().trim();
      if (complaintDetails.containsKey(lk)) {
        return Map<String, dynamic>.from(complaintDetails[lk] as Map? ?? {});
      }
      final withSpaces = lk.replaceAll(RegExp(r'[_\-]+'), ' ').trim();
      if (complaintDetails.containsKey(withSpaces)) {
        return Map<String, dynamic>.from(
          complaintDetails[withSpaces] as Map? ?? {},
        );
      }
      final withUnderscores = lk.replaceAll(RegExp(r'[\s\-]+'), '_').trim();
      if (complaintDetails.containsKey(withUnderscores)) {
        return Map<String, dynamic>.from(
          complaintDetails[withUnderscores] as Map? ?? {},
        );
      }
      for (final entry in complaintDetails.entries) {
        if (ClinicalConstants.complaintsReferToSameSymptom(entry.key, lk)) {
          return Map<String, dynamic>.from(entry.value as Map? ?? {});
        }
      }
      return const {};
    }

    void storeAnamnesisItem(
      String primaryKey,
      Map<String, dynamic> itemDetails,
    ) {
      final rawItemDur = (itemDetails['duration'] as String?)?.trim() ?? '';
      final itemDur = rawItemDur.isNotEmpty
          ? rawItemDur
          : (complaintsList.length == 1 && complaintDetails.length <= 1
                ? duration
                : '');
      final itemRemarks = (itemDetails['remarks'] as String?) ?? '';
      final rawSub =
          itemDetails['subOption'] ??
          itemDetails['subOptions'] ??
          itemDetails['options'];
      final List<String> optionsList = [];
      if (rawSub is List) {
        for (final o in rawSub) {
          final s = ClinicalConstants.normalizeComplaintSubOption(
            o?.toString() ?? '',
          );
          if (s.isNotEmpty && !optionsList.contains(s)) optionsList.add(s);
        }
      } else if (rawSub is String && rawSub.trim().isNotEmpty) {
        for (final o in rawSub.split(',')) {
          final s = ClinicalConstants.normalizeComplaintSubOption(o);
          if (s.isNotEmpty && !optionsList.contains(s)) optionsList.add(s);
        }
      }
      final subOptionStr = optionsList.join(', ');

      final entryData = {
        'present': true,
        'active': true,
        'duration': itemDur,
        'remarks': itemRemarks,
        'subOption': subOptionStr,
        'subOptions': optionsList,
        'options': optionsList,
      };

      for (final alias in ClinicalConstants.complaintDetailAliases(
        primaryKey,
      )) {
        anamnesisMap[alias] = entryData;
      }
    }

    // Process authoritative checked Station 1 complaints
    final syncedClinicalComplaints = <String>{};
    for (final c in complaintsList) {
      final details = findDetails(c);
      storeAnamnesisItem(c, details);
      syncedClinicalComplaints.add(c);
    }

    // Only fall back to complaintDetails when an explicit clinicalComplaints list was NOT provided.
    // (When staff unchecks a complaint during Review & Correction, clinicalComplaints is authoritative
    // and leftover complaintDetails entries must NEVER resurrect unchecked complaints.)
    if (!hasExplicitComplaintsList) {
      for (final entry in complaintDetails.entries) {
        if (entry.value is! Map) continue;
        final val = Map<String, dynamic>.from(entry.value as Map);
        final hasData =
            ClinicalConstants.hasMeaningfulComplaintDetail(val) ||
            val['present'] == true ||
            val['active'] == true;
        if (!hasData) continue;
        final alreadyMatched = syncedClinicalComplaints.any(
          (c) => ClinicalConstants.complaintsReferToSameSymptom(c, entry.key),
        );
        if (!alreadyMatched) {
          storeAnamnesisItem(entry.key, val);
          syncedClinicalComplaints.add(entry.key.trim());
        }
      }
    }

    // Keep Station 1 clinicalComplaints strictly scoped to Station 1 complaints extracted/verified.
    // Page 1 Section B (reasonsForVisit) stays on PatientModel.reasonsForVisit only.
    anamnesisMap['clinicalComplaints'] = syncedClinicalComplaints.toList();

    final defaultMedsLow = ClinicalConstants.defaultMedications
        .map((m) => m.toLowerCase())
        .toSet();
    final formularyMeds = <String>[];
    final nonDefaultMeds = <String>[];
    for (final rawMed in verifiedScan.medications) {
      final clean = rawMed.trim();
      if (clean.isEmpty) continue;
      final low = clean.toLowerCase();
      // Pessary is a device fitting (pessaryType/pessarySize), NEVER a dispensed medication.
      if (low == 'ring pessary' || low == 'pessary') continue;
      if (defaultMedsLow.contains(low)) {
        formularyMeds.add(clean);
      } else {
        nonDefaultMeds.add(clean);
      }
    }

    String resolvedVisitId = 'vis-${_uuid.v4()}';
    ClinicalVisitModel? existingVisit;
    if (existingVisitId != null && existingVisitId.trim().isNotEmpty) {
      resolvedVisitId = existingVisitId.trim();
      try {
        final visits = await _patientRepository.getClinicalVisits(
          registeredPatient.patientId,
          patientUuid: registeredPatient.id,
        );
        existingVisit = visits
            .where((v) => v.id == resolvedVisitId)
            .firstOrNull;
      } catch (_) {}
    } else if (existingPatient != null) {
      existingVisit = await _patientRepository.getInitialClinicalVisit(
        registeredPatient.patientId,
        patientUuid: registeredPatient.id,
      );
      if (existingVisit != null && existingVisit.id.isNotEmpty) {
        resolvedVisitId = existingVisit.id;
      }
    }

    // Canonicalize doctors & nurses against camp roster when present (preserving clinician attribution
    // even when blank-form printing toggles show_doctor_on_forms / show_nurse_on_forms are OFF).
    List<String> canonicalizeDoctors(List<String> rawList, String? primary) {
      final combined = <String>[
        if (primary != null && primary.trim().isNotEmpty) primary.trim(),
        ...rawList.map((e) => e.trim()).where((e) => e.isNotEmpty),
      ];
      final out = <String>[];
      for (final raw in combined) {
        final matchedRoster = campDoctorProfiles
            .where((p) => DoctorProfile.namesMatch(p.toStorageString(), raw))
            .firstOrNull;
        final resolved = matchedRoster != null
            ? matchedRoster.toStorageString()
            : DoctorProfile.parse(raw).toStorageString();
        if (resolved.isNotEmpty &&
            !out.any((e) => DoctorProfile.namesMatch(e, resolved))) {
          out.add(resolved);
        }
      }
      return out;
    }

    List<String> canonicalizeNurses(List<String> rawList, String? primary) {
      final combined = <String>[
        if (primary != null && primary.trim().isNotEmpty) primary.trim(),
        ...rawList.map((e) => e.trim()).where((e) => e.isNotEmpty),
      ];
      final out = <String>[];
      for (final raw in combined) {
        final matchedRoster = campNurseProfiles
            .where((p) => NurseProfile.namesMatch(p.toStorageString(), raw))
            .firstOrNull;
        final resolved = matchedRoster != null
            ? matchedRoster.toStorageString()
            : NurseProfile.parse(raw).toStorageString();
        if (resolved.isNotEmpty &&
            !out.any((e) => NurseProfile.namesMatch(e, resolved))) {
          out.add(resolved);
        }
      }
      return out;
    }

    final resolvedAttendingDoctors = canonicalizeDoctors(
      attendingDoctorNames.isNotEmpty
          ? attendingDoctorNames
          : verifiedScan.attendingDoctors,
      primaryDoctorName ?? verifiedScan.examiningDoctor,
    );
    final resolvedPrimaryDoctor = resolvedAttendingDoctors.isNotEmpty
        ? resolvedAttendingDoctors.first
        : null;
    final resolvedAttendingNurses = canonicalizeNurses(
      attendingNurseNames.isNotEmpty
          ? attendingNurseNames
          : verifiedScan.attendingNurses,
      primaryNurseName ?? verifiedScan.examiningNurse,
    );
    final resolvedPrimaryNurse = resolvedAttendingNurses.isNotEmpty
        ? resolvedAttendingNurses.first
        : null;

    final computedHighestPop = () {
      final explicit =
          ((pop['highestPopStage'] ?? pop['highestStage'] ?? pop['stage'])
                  as num?)
              ?.toInt();
      if (explicit != null) return explicit;
      return ClinicalVisitModel.computeHighestPopStageOrNull(
        (pop['anteriorStage'] as num?)?.toInt(),
        (pop['middleStage'] as num?)?.toInt(),
        (pop['posteriorStage'] as num?)?.toInt(),
      );
    }();

    final cleanFollowUpDest = verifiedScan.followUpDestination?.trim();
    final String? normalizedFollowUpDest =
        (cleanFollowUpDest != null && cleanFollowUpDest.isNotEmpty)
        ? cleanFollowUpDest
        : null;
    final lowFollowUpDest = normalizedFollowUpDest != null
        ? ClinicalConstants.stripParentheses(normalizedFollowUpDest)
              .toLowerCase()
        : '';
    final bool isExplicitNoFollowUp =
        lowFollowUpDest == 'no follow up needed' ||
        lowFollowUpDest == 'none' ||
        lowFollowUpDest == 'n/a' ||
        lowFollowUpDest == 'na' ||
        lowFollowUpDest == 'nil';
    final bool resolvedFollowUpNeeded =
        verifiedScan.followUpNeeded ??
        (isExplicitNoFollowUp ? false : (normalizedFollowUpDest != null));

    // Yellow Form OCR covers initial registration & Station 1-6 intake, which have
    // no "Surgery Performed" field (surgical outcomes belong on Follow-Up Visits).
    final bool resolvedSurgeryDone;
    final String? resolvedSurgeryType;
    if (existingVisit != null && existingVisit.isFollowUp) {
      resolvedSurgeryDone = existingVisit.surgeryDone;
      resolvedSurgeryType = resolvedSurgeryDone
          ? existingVisit.surgeryType
          : null;
    } else {
      resolvedSurgeryDone = false;
      resolvedSurgeryType = null;
    }

    final clinicalVisit = ClinicalVisitModel(
      id: resolvedVisitId,
      patientId: registeredPatient.patientId,
      campId: effectiveCampId,
      tenantId: registeredPatient.tenantId,
      visitDate: parsedVisit,
      anamnesisDate: parseDateOrNull(
        verifiedScan.anamnesisDate ?? demo['anamnesisDate'] as String?,
      ),
      examDate: parseDateOrNull(verifiedScan.examDate),
      labTestDate: parseDateOrNull(verifiedScan.labTestDate),
      conclusionDate: parseDateOrNull(verifiedScan.conclusionDate),
      treatmentDate: parseDateOrNull(verifiedScan.treatmentDate),
      outtakeDate: parseDateOrNull(verifiedScan.outtakeDate),
      deliveries: (obs['deliveries'] as num?)?.toInt(),
      livingChildren: (obs['livingChildren'] as num?)?.toInt(),
      abortions: (obs['abortions'] as num?)?.toInt(),
      anamnesisComplaints: anamnesisMap,
      uterusInside: parseSafeBool(pop['uterusInside']),
      pelvicFloorTone: () {
        final t = (pop['pelvicFloorTone'] as String?)?.trim().toLowerCase();
        return (t != null && t.isNotEmpty && t != 'null') ? t : null;
      }(),
      cervixRemarks: () {
        final s = (pop['cervixRemarks'] as String?)?.trim();
        return (s != null && s.isNotEmpty && s.toLowerCase() != 'null')
            ? s
            : null;
      }(),
      vaginaRemarks: () {
        final s = (pop['vaginaRemarks'] as String?)?.trim();
        return (s != null && s.isNotEmpty && s.toLowerCase() != 'null')
            ? s
            : null;
      }(),
      vulvaRemarks: () {
        final s = (pop['vulvaRemarks'] as String?)?.trim();
        return (s != null && s.isNotEmpty && s.toLowerCase() != 'null')
            ? s
            : null;
      }(),
      uterusRemarks: () {
        final s = (pop['uterusRemarks'] as String?)?.trim();
        return (s != null && s.isNotEmpty && s.toLowerCase() != 'null')
            ? s
            : null;
      }(),
      popAnteriorStage: (pop['anteriorStage'] as num?)?.toInt(),
      popMiddleStage: (pop['middleStage'] as num?)?.toInt(),
      popPosteriorStage: (pop['posteriorStage'] as num?)?.toInt(),
      highestPopStage: computedHighestPop,
      systolicBp: () {
        final v = (vitals['systolicBp'] as num?)?.toInt();
        return (v != null && v > 0) ? v : null;
      }(),
      diastolicBp: () {
        final v = (vitals['diastolicBp'] as num?)?.toInt();
        return (v != null && v > 0) ? v : null;
      }(),
      pulse: () {
        final v = ((vitals['pulseRate'] ?? vitals['pulse']) as num?)?.toInt();
        return (v != null && v > 0) ? v : null;
      }(),
      spo2: () {
        final v = (vitals['spo2'] as num?)?.toInt();
        return (v != null && v > 0) ? v : null;
      }(),
      glucose: () {
        final v = ((vitals['bloodGlucose'] ?? vitals['glucose']) as num?)
            ?.toInt();
        return (v != null && v > 0) ? v : null;
      }(),
      urineTest: () {
        final u = (vitals['urineTest'] as String?)?.trim();
        return (u != null && u.isNotEmpty && u.toLowerCase() != 'null')
            ? u
            : null;
      }(),
      pregnancyTest: () {
        final p = (vitals['pregnancyTest'] as String?)?.trim();
        return (p != null && p.isNotEmpty && p.toLowerCase() != 'null')
            ? p
            : null;
      }(),
      ecgNotes: () {
        final rawEcg = (vitals['ecg'] as String?)?.trim();
        final rawNotes = (vitals['ecgNotes'] as String?)?.trim();
        if (rawNotes != null &&
            rawNotes.isNotEmpty &&
            rawNotes.toLowerCase() != 'null') {
          if (rawEcg != null &&
              rawEcg.isNotEmpty &&
              rawEcg.toLowerCase() != 'null') {
            final lowNotes = rawNotes.toLowerCase();
            final lowEcg = rawEcg.toLowerCase();
            if (lowNotes == lowEcg || lowNotes.startsWith('$lowEcg:')) {
              return rawNotes;
            }
            // Strip any stale leading ECG status label before prepending the updated ECG status
            final strippedNotes = rawNotes
                .replaceFirst(
                  RegExp(
                    r'^(?:Normal Sinus|Abnormal|Not Done)\s*:?\s*',
                    caseSensitive: false,
                  ),
                  '',
                )
                .trim();
            return strippedNotes.isNotEmpty
                ? '$rawEcg: $strippedNotes'
                : rawEcg;
          }
          return rawNotes;
        }
        return (rawEcg != null &&
                rawEcg.isNotEmpty &&
                rawEcg.toLowerCase() != 'null')
            ? rawEcg
            : null;
      }(),
      diagnoses: verifiedScan.diagnoses,
      counseling: verifiedScan.counseling,
      medications: formularyMeds,
      customMedication: nonDefaultMeds.isNotEmpty
          ? nonDefaultMeds.join(', ')
          : null,
      pessaryType:
          verifiedScan.pessaryType ??
          ((verifiedScan.ringPessary ||
                  parseSafeBool(pop['ringPessary']) == true)
              ? (pop['pessaryType'] as String? ?? 'ring')
              : null),
      pessarySize: verifiedScan.ringPessarySize != null
          ? '${verifiedScan.ringPessarySize}mm'
          : (pop['ringPessarySize'] != null
                ? '${pop['ringPessarySize']}mm'
                : null),
      surgeryDone: resolvedSurgeryDone,
      surgeryType: resolvedSurgeryType,
      surgicalReferral: ClinicalConstants.normalizeSurgicalReferral(
        verifiedScan.surgicalReferral,
      ),
      followUpNeeded: resolvedFollowUpNeeded,
      followUpDestination: normalizedFollowUpDest,
      outtakeNotes: verifiedScan.clinicalNotes,
      isFollowUp: existingVisit?.isFollowUp ?? false,
      followUpNotes: existingVisit?.followUpNotes,
      primaryDoctorName: resolvedPrimaryDoctor,
      attendingDoctorNames: resolvedAttendingDoctors,
      primaryNurseName: resolvedPrimaryNurse,
      attendingNurseNames: resolvedAttendingNurses,
      treatmentLevel: PatientModel.normalizeTreatmentLevel(
        verifiedScan.treatmentLevel ??
            demo['treatmentLevel'] as String? ??
            demo['levelOfTreatment'] as String?,
      ),
      createdAt: existingVisit?.createdAt ?? DateTime.now(),
      createdByUserId: existingVisit?.createdByUserId.isNotEmpty == true
          ? existingVisit!.createdByUserId
          : userId,
    );

    // Only persist a clinical_visits row when the scan actually contains Station 1–6 clinical
    // data (or updates an existing visit). Pure Page-1 Registration-only scans must NOT insert
    // empty clinical_visits rows that falsely mark unexamined patients as CLINICAL COMPLETED,
    // even if anamnesisDate defaulted to intakeDate.
    final bool shouldSaveVisit =
        existingVisit != null ||
        clinicalVisit.hasAnyClinicalData ||
        clinicalVisit.examDate != null ||
        clinicalVisit.labTestDate != null ||
        clinicalVisit.conclusionDate != null ||
        clinicalVisit.treatmentDate != null ||
        clinicalVisit.outtakeDate != null;

    ClinicalVisitModel? savedVisit;
    if (shouldSaveVisit) {
      savedVisit = concreteRepo != null
          ? await concreteRepo.saveClinicalVisit(
              clinicalVisit,
              createdByUserId: userId,
              deviceId: deviceId,
              pushToServer: false,
            )
          : await _patientRepository.saveClinicalVisit(
              clinicalVisit,
              createdByUserId: userId,
              deviceId: deviceId,
            );
    }

    // Push patient (+ clinical visit if saved) together in one central sync payload
    if (concreteRepo != null) {
      unawaited(
        concreteRepo.pushPatientAndVisitToServer(
          patient: registeredPatient,
          visit: savedVisit,
          deviceId: deviceId,
        ),
      );
    }

    // 2b. Persist or update the scanned Yellow Form photos (Page 1 & Page 2) in local archive
    // so staff can review and correct extracted fields later or delete the photos when done.
    try {
      await _persistCommittedScanPhotoArchive(
        archiveItemId: archiveItemId,
        verifiedScan: verifiedScan,
        registeredPatient: registeredPatient,
        savedVisit: savedVisit,
        campId: effectiveCampId,
        campCode: effectiveCampCode,
        userId: userId,
        userName: userName,
        userRole: userRole,
        deviceId: deviceId,
        page1ImageBytes: page1ImageBytes,
        page1ImagePath:
            page1ImagePath ??
            verifiedScan.page1ImagePath ??
            verifiedScan.imagePath,
        page2ImageBytes: page2ImageBytes,
        page2ImagePath: page2ImagePath ?? verifiedScan.page2ImagePath,
        reviewStatus: reviewStatus,
        preservePhotoArchive: preservePhotoArchive,
      );
    } catch (_) {}

    // 3. Log Audit Activity with SHA-256 Chaining
    await _auditRepository.logActivity(
      userId: userId,
      userName: userName,
      userRole: userRole,
      action: AppConstants.auditActionPatientRegisteredViaOcr,
      entityType: 'PATIENT',
      entityId: registeredPatient.id,
      detailsJson: jsonEncode({
        'patientId': registeredPatient.patientId,
        'confidence': verifiedScan.overallConfidence,
        'ocrEngine': verifiedScan.ocrEngine,
        'primaryDoctor': clinicalVisit.primaryDoctorName,
        'attendingDoctors': clinicalVisit.attendingDoctorNames,
        'primaryNurse': clinicalVisit.primaryNurseName,
        'attendingNurses': clinicalVisit.attendingNurseNames,
      }),
      deviceId: deviceId,
    );

    return registeredPatient;
  }

  @override
  Future<OfflineScanQueueItem> enqueueOfflineScan({
    required String campId,
    required String campCode,
    Uint8List? page1Bytes,
    String? page1Path,
    Uint8List? page2Bytes,
    String? page2Path,
    String? patientTokenHint,
    String? patientIdHint,
    String? intakeDateHint,
    String? examiningNurseHint,
    String? examiningDoctorHint,
    required String userId,
    required String userName,
    required String userRole,
    required String deviceId,
    String tenantId = 'tenant_default',
  }) async {
    final db = await _databaseService.database;
    final itemId = 'offscan-${_uuid.v4()}';

    final rawTokenHint =
        (patientTokenHint != null && patientTokenHint.trim().isNotEmpty)
        ? patientTokenHint.trim()
        : patientIdHint?.trim();
    final hintIdentity = FormPageIdentity.parse(
      rawTokenHint,
      campCode: campCode,
    );
    final path1Identity = FormPageIdentity.parseFromFilePath(page1Path);
    final path2Identity = FormPageIdentity.parseFromFilePath(page2Path);

    Uint8List? orderedP1Bytes = page1Bytes;
    String? orderedP1Path = page1Path;
    Uint8List? orderedP2Bytes = page2Bytes;
    String? orderedP2Path = page2Path;

    final hasRawP1 =
        (orderedP1Bytes != null && orderedP1Bytes.isNotEmpty) ||
        (orderedP1Path != null && orderedP1Path.isNotEmpty);
    final hasRawP2 =
        (orderedP2Bytes != null && orderedP2Bytes.isNotEmpty) ||
        (orderedP2Path != null && orderedP2Path.isNotEmpty);

    // Auto-route or swap based on explicit page tags in token hint or filename before persisting
    if (hasRawP1 &&
        hasRawP2 &&
        path1Identity.pageNumber == 2 &&
        path2Identity.pageNumber == 1) {
      final tmpB = orderedP1Bytes;
      final tmpP = orderedP1Path;
      orderedP1Bytes = orderedP2Bytes;
      orderedP1Path = orderedP2Path;
      orderedP2Bytes = tmpB;
      orderedP2Path = tmpP;
    } else if (hasRawP1 &&
        !hasRawP2 &&
        (hintIdentity.pageNumber == 2 || path1Identity.pageNumber == 2)) {
      orderedP2Bytes = orderedP1Bytes;
      orderedP2Path = orderedP1Path;
      orderedP1Bytes = null;
      orderedP1Path = null;
    } else if (!hasRawP1 &&
        hasRawP2 &&
        (hintIdentity.pageNumber == 1 || path2Identity.pageNumber == 1)) {
      orderedP1Bytes = orderedP2Bytes;
      orderedP1Path = orderedP2Path;
      orderedP2Bytes = null;
      orderedP2Path = null;
    }

    // Persist compressed JPEGs concurrently (managed files on Android/Desktop; Canvas-compressed Base64 on Web)
    final persisted =
        await Future.wait<
          ({String? base64, String? managedPath, String mimeType})?
        >([
          (orderedP1Bytes != null && orderedP1Bytes.isNotEmpty)
              ? ScanPhotoStorageService.persistScanPhoto(
                  itemId: itemId,
                  pageNumber: 1,
                  bytes: orderedP1Bytes,
                  originalPath: orderedP1Path,
                )
              : Future.value(null),
          (orderedP2Bytes != null && orderedP2Bytes.isNotEmpty)
              ? ScanPhotoStorageService.persistScanPhoto(
                  itemId: itemId,
                  pageNumber: 2,
                  bytes: orderedP2Bytes,
                  originalPath: orderedP2Path,
                )
              : Future.value(null),
        ]);

    String? finalP1Base64 = persisted[0]?.base64;
    String? finalP1Path = persisted[0]?.managedPath ?? orderedP1Path;
    String? finalP2Base64 = persisted[1]?.base64;
    String? finalP2Path = persisted[1]?.managedPath ?? orderedP2Path;

    String? effectiveTokenHint;
    if (rawTokenHint != null && rawTokenHint.isNotEmpty) {
      effectiveTokenHint = hintIdentity.hasPageNumber
          ? hintIdentity.formNumber
          : rawTokenHint;
    } else if (path1Identity.hasFormNumber &&
        (!path2Identity.hasFormNumber ||
            path1Identity.formNumber == path2Identity.formNumber)) {
      effectiveTokenHint = path1Identity.formNumber;
    } else if (path2Identity.hasFormNumber && !path1Identity.hasFormNumber) {
      effectiveTokenHint = path2Identity.formNumber;
    }
    final normalizedPairToken =
        hintIdentity.formNumber ??
        ((effectiveTokenHint != null && effectiveTokenHint.isNotEmpty)
            ? FormPageIdentity.parse(
                effectiveTokenHint,
                campCode: campCode,
              ).formNumber
            : null);

    final now = DateTime.now();
    final finalHasP1 =
        (finalP1Base64 != null && finalP1Base64.isNotEmpty) ||
        (finalP1Path != null && finalP1Path.isNotEmpty);
    final finalHasP2 =
        (finalP2Base64 != null && finalP2Base64.isNotEmpty) ||
        (finalP2Path != null && finalP2Path.isNotEmpty);

    // Auto-pair separate single-page queued scans sharing the same Form Number in this camp
    if ((finalHasP1 ^ finalHasP2) &&
        normalizedPairToken != null &&
        normalizedPairToken.isNotEmpty) {
      final pendingCandidates = await _queryOfflineScanItems(
        db,
        where: "camp_id = ? AND status IN ('pending', 'failed', 'conflict')",
        whereArgs: [campId],
        orderBy: 'updated_at DESC, created_at DESC',
        includeImages: false,
      );
      for (final candMeta in pendingCandidates) {
        final candNeedsP1 = !candMeta.hasPage1 && candMeta.hasPage2;
        final candNeedsP2 = candMeta.hasPage1 && !candMeta.hasPage2;
        final isComplementary =
            (finalHasP1 && candNeedsP1) || (finalHasP2 && candNeedsP2);
        if (!isComplementary) continue;
        final candToken = candMeta.resolvedFormNumber;
        if (candToken != null &&
            candToken.toUpperCase() == normalizedPairToken.toUpperCase()) {
          final loadedCand = await getOfflineScanQueueItemById(
            candMeta.id,
            includeImages: true,
          );
          final cand = loadedCand ?? candMeta;
          final mergedP1B64 = finalHasP1
              ? finalP1Base64
              : cand.page1ImageBase64;
          final mergedP1Path = finalHasP1 ? finalP1Path : cand.page1ImagePath;
          final mergedP2B64 = finalHasP2
              ? finalP2Base64
              : cand.page2ImageBase64;
          final mergedP2Path = finalHasP2 ? finalP2Path : cand.page2ImagePath;
          final mergedIntake = cand.intakeDateHint ?? intakeDateHint?.trim();
          final mergedNurse =
              cand.examiningNurseHint ?? examiningNurseHint?.trim();
          final mergedDoctor =
              cand.examiningDoctorHint ?? examiningDoctorHint?.trim();

          await db.update(
            DatabaseTables.tableOfflineScanQueue,
            {
              'page1_image_base64': mergedP1B64,
              'page1_image_path': mergedP1Path,
              'page2_image_base64': mergedP2B64,
              'page2_image_path': mergedP2Path,
              'patient_token_hint':
                  cand.patientTokenHint ??
                  effectiveTokenHint ??
                  normalizedPairToken,
              'intake_date_hint': mergedIntake,
              'examining_nurse_hint': mergedNurse,
              'examining_doctor_hint': mergedDoctor,
              'status': 'pending',
              'error_message': null,
              'extracted_json': null,
              'updated_at': now.toIso8601String(),
            },
            where: 'id = ?',
            whereArgs: [cand.id],
          );

          final refreshed = await _queryOfflineScanItems(
            db,
            where: 'id = ?',
            whereArgs: [cand.id],
            limit: 1,
          );
          if (refreshed.isNotEmpty) {
            return refreshed.first;
          }
        }
      }
    }

    final item = OfflineScanQueueItem(
      id: itemId,
      campId: campId,
      campCode: campCode,
      page1ImageBase64: finalP1Base64,
      page1ImagePath: finalP1Path,
      page2ImageBase64: finalP2Base64,
      page2ImagePath: finalP2Path,
      patientTokenHint: effectiveTokenHint,
      intakeDateHint: intakeDateHint?.trim(),
      examiningNurseHint: examiningNurseHint?.trim(),
      examiningDoctorHint: examiningDoctorHint?.trim(),
      status: 'pending',
      createdByUserId: userId,
      createdByUserName: userName,
      createdByUserRole: userRole,
      deviceId: deviceId,
      tenantId: tenantId,
      createdAt: now,
      updatedAt: now,
    );

    await db.insert(
      DatabaseTables.tableOfflineScanQueue,
      item.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );

    await _auditRepository.logActivity(
      userId: userId,
      userName: userName,
      userRole: userRole,
      action: AppConstants.auditActionOfflineScanQueued,
      entityType: 'OfflineScanQueue',
      entityId: item.id,
      detailsJson: jsonEncode({
        'campId': campId,
        'campCode': campCode,
        'hasPage1': item.hasPage1,
        'hasPage2': item.hasPage2,
        'patientTokenHint': item.patientTokenHint,
        'intakeDateHint': item.intakeDateHint,
      }),
      deviceId: deviceId,
    );

    return item;
  }

  Future<void> _persistCommittedScanPhotoArchive({
    String? archiveItemId,
    required OcrScanResultModel verifiedScan,
    required PatientModel registeredPatient,
    ClinicalVisitModel? savedVisit,
    required String campId,
    required String campCode,
    required String userId,
    required String userName,
    required String userRole,
    required String deviceId,
    Uint8List? page1ImageBytes,
    String? page1ImagePath,
    Uint8List? page2ImageBytes,
    String? page2ImagePath,
    required String reviewStatus,
    required bool preservePhotoArchive,
  }) async {
    final db = await _databaseService.database;
    final nowIso = DateTime.now().toIso8601String();
    final extractedJsonStr = jsonEncode(verifiedScan.toMap());

    final storageId = (archiveItemId != null && archiveItemId.trim().isNotEmpty)
        ? archiveItemId.trim()
        : 'scanarch-${registeredPatient.id}';

    // Persist Page 1 & Page 2 in parallel (managed compressed JPEG files on native;
    // Canvas-compressed Base64 on Web).
    final preparedPages =
        await Future.wait<
          ({String? base64, String? managedPath, String mimeType})?
        >([
          (page1ImageBytes != null && page1ImageBytes.isNotEmpty)
              ? ScanPhotoStorageService.persistScanPhoto(
                  itemId: storageId,
                  pageNumber: 1,
                  bytes: page1ImageBytes,
                  originalPath: page1ImagePath,
                )
              : Future.value(null),
          (page2ImageBytes != null && page2ImageBytes.isNotEmpty)
              ? ScanPhotoStorageService.persistScanPhoto(
                  itemId: storageId,
                  pageNumber: 2,
                  bytes: page2ImageBytes,
                  originalPath: page2ImagePath,
                )
              : Future.value(null),
        ]);
    final String? p1Base64 = preparedPages[0]?.base64;
    final String? p1StoredPath =
        preparedPages[0]?.managedPath ?? page1ImagePath;
    final String? p2Base64 = preparedPages[1]?.base64;
    final String? p2StoredPath =
        preparedPages[1]?.managedPath ?? page2ImagePath;

    if (archiveItemId != null && archiveItemId.trim().isNotEmpty) {
      final targetArchiveId = archiveItemId.trim();
      final updateMap = <String, dynamic>{
        'status': 'completed',
        'review_status': reviewStatus,
        'error_message': null,
        'committed_patient_uuid': registeredPatient.id,
        'committed_patient_id': registeredPatient.patientId,
        'committed_patient_name': registeredPatient.fullName,
        'committed_visit_id': savedVisit?.id,
        'patient_token_hint': registeredPatient.patientId,
        'extracted_json': extractedJsonStr,
        'updated_at': nowIso,
      };
      if (preparedPages[0] != null) {
        updateMap['page1_image_base64'] = p1Base64;
        if (p1StoredPath != null && p1StoredPath.trim().isNotEmpty) {
          updateMap['page1_image_path'] = p1StoredPath.trim();
        }
      } else if (page1ImagePath != null && page1ImagePath.trim().isNotEmpty) {
        updateMap['page1_image_path'] = page1ImagePath.trim();
      }
      if (preparedPages[1] != null) {
        updateMap['page2_image_base64'] = p2Base64;
        if (p2StoredPath != null && p2StoredPath.trim().isNotEmpty) {
          updateMap['page2_image_path'] = p2StoredPath.trim();
        }
      } else if (page2ImagePath != null && page2ImagePath.trim().isNotEmpty) {
        updateMap['page2_image_path'] = page2ImagePath.trim();
      }
      await db.update(
        DatabaseTables.tableOfflineScanQueue,
        updateMap,
        where: 'id = ?',
        whereArgs: [targetArchiveId],
      );
      // Clean up any duplicate completed archive rows for this same patient UUID
      await db.delete(
        DatabaseTables.tableOfflineScanQueue,
        where:
            "status = 'completed' AND committed_patient_uuid = ? AND id != ?",
        whereArgs: [registeredPatient.id, targetArchiveId],
      );
      return;
    }

    if (!preservePhotoArchive) return;
    final hasAnyPhoto =
        (p1Base64 != null && p1Base64.isNotEmpty) ||
        (p2Base64 != null && p2Base64.isNotEmpty) ||
        (p1StoredPath != null && p1StoredPath.trim().isNotEmpty) ||
        (p2StoredPath != null && p2StoredPath.trim().isNotEmpty);
    if (!hasAnyPhoto) return;

    final canonicalArchiveId = 'scanarch-${registeredPatient.id}';
    // Ensure at most one completed archive row exists per committed patient UUID
    await db.delete(
      DatabaseTables.tableOfflineScanQueue,
      where: "status = 'completed' AND committed_patient_uuid = ? AND id != ?",
      whereArgs: [registeredPatient.id, canonicalArchiveId],
    );

    final now = DateTime.now();
    final archiveItem = OfflineScanQueueItem(
      id: canonicalArchiveId,
      campId: campId,
      campCode: campCode,
      page1ImageBase64: p1Base64,
      page1ImagePath: p1StoredPath,
      page2ImageBase64: p2Base64,
      page2ImagePath: p2StoredPath,
      patientTokenHint: registeredPatient.patientId,
      intakeDateHint: verifiedScan.intakeDate,
      examiningNurseHint: savedVisit?.primaryNurseName,
      examiningDoctorHint: savedVisit?.primaryDoctorName,
      status: 'completed',
      reviewStatus: reviewStatus,
      committedPatientUuid: registeredPatient.id,
      committedPatientId: registeredPatient.patientId,
      committedPatientName: registeredPatient.fullName,
      committedVisitId: savedVisit?.id,
      extractedJson: extractedJsonStr,
      createdByUserId: userId,
      createdByUserName: userName,
      createdByUserRole: userRole,
      deviceId: deviceId,
      tenantId: registeredPatient.tenantId,
      createdAt: now,
      updatedAt: now,
    );
    await db.insert(
      DatabaseTables.tableOfflineScanQueue,
      archiveItem.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// Reads a potentially large TEXT column (such as Base64 scan images) in 800 KB
  /// SUBSTR chunks so it NEVER exceeds Android's 2 MB SQLite CursorWindow limit,
  /// even for legacy uncompressed multi-megabyte rows already stored on disk.
  Future<String?> _readChunkedTextColumn(
    Database db,
    String rowId,
    String columnName,
    int totalLen,
  ) async {
    if (totalLen <= 0) return null;
    const int chunkSize = 800000;
    if (totalLen <= chunkSize) {
      final rows = await db.rawQuery(
        'SELECT $columnName AS val FROM ${DatabaseTables.tableOfflineScanQueue} WHERE id = ? LIMIT 1',
        [rowId],
      );
      if (rows.isEmpty) return null;
      return rows.first['val'] as String?;
    }

    final buffer = StringBuffer();
    int offset = 1; // SQLite SUBSTR is 1-indexed
    while (offset <= totalLen) {
      final rows = await db.rawQuery(
        'SELECT SUBSTR($columnName, ?, ?) AS chunk FROM ${DatabaseTables.tableOfflineScanQueue} WHERE id = ? LIMIT 1',
        [offset, chunkSize, rowId],
      );
      if (rows.isEmpty) break;
      final chunk = rows.first['chunk'] as String?;
      if (chunk == null || chunk.isEmpty) break;
      buffer.write(chunk);
      offset += chunkSize;
    }
    final result = buffer.toString();
    return result.isNotEmpty ? result : null;
  }

  /// Queries `offline_scan_queue` safely across all platforms.
  /// - When [includeImages] is `false` (metadata-only mode for 1,000+ queue lists),
  ///   runs a SINGLE lightweight query across ALL platforms without loading Base64
  ///   image blobs into RAM, while preserving `hasPage1` / `hasPage2` via SQL LENGTH checks.
  /// - When [includeImages] is `true`, reads large Base64 columns in 800 KB SUBSTR
  ///   chunks on native platforms so Android's 2 MB SQLite CursorWindow never overflows.
  Future<List<OfflineScanQueueItem>> _queryOfflineScanItems(
    Database db, {
    String? where,
    List<Object?>? whereArgs,
    String orderBy = 'updated_at DESC, created_at DESC',
    int? limit,
    bool includeImages = true,
  }) async {
    final whereClause = (where != null && where.trim().isNotEmpty)
        ? 'WHERE $where'
        : '';
    final limitClause = limit != null ? 'LIMIT $limit' : '';

    if (!includeImages) {
      final metaRows = await db.rawQuery('''
        SELECT id, camp_id, camp_code, page1_image_path, page2_image_path,
               patient_token_hint, intake_date_hint, examining_nurse_hint, examining_doctor_hint,
               status, review_status, error_message,
               committed_patient_uuid, committed_patient_id, committed_patient_name, committed_visit_id,
               extracted_json, created_by_user_id, created_by_user_name, created_by_user_role,
               device_id, tenant_id, created_at, updated_at,
               (CASE WHEN LENGTH(page1_image_base64) > 0 THEN 1 ELSE 0 END) AS has_p1_blob,
               (CASE WHEN LENGTH(page2_image_base64) > 0 THEN 1 ELSE 0 END) AS has_p2_blob
        FROM ${DatabaseTables.tableOfflineScanQueue}
        $whereClause
        ORDER BY $orderBy
        $limitClause
        ''', whereArgs);
      return metaRows.map((r) => OfflineScanQueueItem.fromMap(r)).toList();
    }

    if (kIsWeb) {
      final rows = await db.query(
        DatabaseTables.tableOfflineScanQueue,
        where: where,
        whereArgs: whereArgs,
        orderBy: orderBy,
        limit: limit,
      );
      return rows.map((r) => OfflineScanQueueItem.fromMap(r)).toList();
    }

    final metaRows = await db.rawQuery('''
      SELECT id, camp_id, camp_code, page1_image_path, page2_image_path,
             patient_token_hint, intake_date_hint, examining_nurse_hint, examining_doctor_hint,
             status, review_status, error_message,
             committed_patient_uuid, committed_patient_id, committed_patient_name, committed_visit_id,
             extracted_json, created_by_user_id, created_by_user_name, created_by_user_role,
             device_id, tenant_id, created_at, updated_at,
             LENGTH(page1_image_base64) AS p1_len,
             LENGTH(page2_image_base64) AS p2_len
      FROM ${DatabaseTables.tableOfflineScanQueue}
      $whereClause
      ORDER BY $orderBy
      $limitClause
      ''', whereArgs);

    final items = <OfflineScanQueueItem>[];
    for (final meta in metaRows) {
      final rowId = meta['id'] as String? ?? '';
      if (rowId.isEmpty) continue;
      final p1Len = (meta['p1_len'] as num?)?.toInt() ?? 0;
      final p2Len = (meta['p2_len'] as num?)?.toInt() ?? 0;

      final p1Base64 = await _readChunkedTextColumn(
        db,
        rowId,
        'page1_image_base64',
        p1Len,
      );
      final p2Base64 = await _readChunkedTextColumn(
        db,
        rowId,
        'page2_image_base64',
        p2Len,
      );

      final fullMap = Map<String, dynamic>.from(meta)
        ..['page1_image_base64'] = p1Base64
        ..['page2_image_base64'] = p2Base64;
      items.add(OfflineScanQueueItem.fromMap(fullMap));
    }
    return items;
  }

  @override
  Future<List<OfflineScanQueueItem>> getOfflineScanQueue({
    String? campId,
  }) async {
    final db = await _databaseService.database;
    final hasCampFilter =
        campId != null && campId.isNotEmpty && campId != 'all';
    return _queryOfflineScanItems(
      db,
      where: hasCampFilter ? 'camp_id = ?' : null,
      whereArgs: hasCampFilter ? [campId] : null,
      orderBy: 'updated_at DESC, created_at DESC',
      includeImages: true,
    );
  }

  @override
  Future<List<OfflineScanQueueItem>> getOfflineScanQueueMetadata({
    String? campId,
  }) async {
    final db = await _databaseService.database;
    final hasCampFilter =
        campId != null && campId.isNotEmpty && campId != 'all';
    return _queryOfflineScanItems(
      db,
      where: hasCampFilter ? 'camp_id = ?' : null,
      whereArgs: hasCampFilter ? [campId] : null,
      orderBy: 'updated_at DESC, created_at DESC',
      includeImages: false,
    );
  }

  @override
  Future<OfflineScanQueueItem?> getOfflineScanQueueItemById(
    String id, {
    bool includeImages = true,
  }) async {
    final db = await _databaseService.database;
    final rows = await _queryOfflineScanItems(
      db,
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
      includeImages: includeImages,
    );
    return rows.isNotEmpty ? rows.first : null;
  }

  @override
  Future<({Uint8List? page1, Uint8List? page2})> loadOfflineScanPhotos(
    OfflineScanQueueItem item,
  ) async {
    // 1. Try inline Base64 or persistent disk path on the item directly
    Uint8List? p1 = await ScanPhotoStorageService.readPhotoBytes(
      base64Data: item.page1ImageBase64,
      filePath: item.page1ImagePath,
    );
    Uint8List? p2 = await ScanPhotoStorageService.readPhotoBytes(
      base64Data: item.page2ImageBase64,
      filePath: item.page2ImagePath,
    );

    // 2. If item was loaded metadata-only and still has SQLite Base64 blobs (Web / legacy native),
    //    hydrate that single row on demand.
    final needsDbP1 =
        p1 == null &&
        (item.hasPage1Blob == true ||
            (item.hasPage1 && item.page1ImageBase64 == null));
    final needsDbP2 =
        p2 == null &&
        (item.hasPage2Blob == true ||
            (item.hasPage2 && item.page2ImageBase64 == null));
    if ((needsDbP1 || needsDbP2) && item.id.isNotEmpty) {
      final hydrated = await getOfflineScanQueueItemById(
        item.id,
        includeImages: true,
      );
      if (hydrated != null) {
        p1 ??= await ScanPhotoStorageService.readPhotoBytes(
          base64Data: hydrated.page1ImageBase64,
          filePath: hydrated.page1ImagePath,
        );
        p2 ??= await ScanPhotoStorageService.readPhotoBytes(
          base64Data: hydrated.page2ImageBase64,
          filePath: hydrated.page2ImagePath,
        );
      }
    }

    return (page1: p1, page2: p2);
  }

  @override
  Future<int> resetStuckProcessingScans({String? campId}) async {
    final db = await _databaseService.database;
    final cleanCampId = campId?.trim() ?? '';
    final hasCampFilter = cleanCampId.isNotEmpty && cleanCampId != 'all';
    return db.update(
      DatabaseTables.tableOfflineScanQueue,
      {'status': 'pending', 'updated_at': DateTime.now().toIso8601String()},
      where: hasCampFilter
          ? "camp_id = ? AND status = 'processing'"
          : "status = 'processing'",
      whereArgs: hasCampFilter ? [cleanCampId] : null,
    );
  }

  @override
  Future<OfflineFormClassification?> quickClassifyOfflinePhoto(
    XFile file, {
    String campCode = '',
  }) async {
    if (kIsWeb) return null;
    final mlkit = _mlkitFactory();
    try {
      final rawText = await mlkit.quickExtractLatinText(file);
      if (rawText.trim().isEmpty) {
        // On non-mobile platforms quickExtractLatinText returns '' intentionally
        return null;
      }
      return FormPageIdentity.classifyOfflineYellowFormText(
        rawText,
        campCode: campCode,
      );
    } catch (_) {
      return null;
    } finally {
      try {
        await mlkit.dispose();
      } catch (_) {}
    }
  }

  @override
  Future<List<OfflineScanQueueItem>> getScanPhotoArchiveForPatient({
    String? patientUuid,
    String? patientId,
    String? campId,
    bool includePending = false,
  }) async {
    final db = await _databaseService.database;
    final cleanUuid = patientUuid?.trim() ?? '';
    final cleanPid = patientId?.trim() ?? '';
    final cleanCampId = campId?.trim() ?? '';
    if (cleanUuid.isEmpty && cleanPid.isEmpty) return const [];

    final idClauses = <String>[];
    final args = <Object?>[];
    if (cleanUuid.isNotEmpty) {
      idClauses.add('committed_patient_uuid = ? OR id = ?');
      args.addAll([cleanUuid, 'scanarch-$cleanUuid']);
    }
    if (cleanPid.isNotEmpty) {
      if (cleanUuid.isNotEmpty) {
        idClauses.add(
          "((committed_patient_uuid IS NULL OR TRIM(committed_patient_uuid) = '' OR committed_patient_uuid = ?) "
          'AND (LOWER(committed_patient_id) = LOWER(?) OR LOWER(patient_token_hint) = LOWER(?)))',
        );
        args.addAll([cleanUuid, cleanPid, cleanPid]);
      } else {
        idClauses.add(
          '(LOWER(committed_patient_id) = LOWER(?) OR LOWER(patient_token_hint) = LOWER(?))',
        );
        args.addAll([cleanPid, cleanPid]);
      }
    }

    final whereParts = <String>['(${idClauses.join(' OR ')})'];
    if (cleanCampId.isNotEmpty && cleanCampId != 'all') {
      whereParts.add('camp_id = ?');
      args.add(cleanCampId);
    }
    if (!includePending) {
      whereParts.add("status = 'completed'");
    }

    final items = await _queryOfflineScanItems(
      db,
      where: whereParts.join(' AND '),
      whereArgs: args,
      orderBy: 'updated_at DESC, created_at DESC',
      includeImages: true,
    );
    // For single-patient archive display (e.g. ClinicalHistoryPanel), hydrate any
    // disk-backed JPEG files into inline Base64 so synchronous thumbnail getters work seamlessly.
    final hydrated = <OfflineScanQueueItem>[];
    for (final item in items) {
      if (!item.hasAnyImage) continue;
      String? p1B64 = item.page1ImageBase64;
      String? p2B64 = item.page2ImageBase64;
      if ((p1B64 == null || p1B64.isEmpty) &&
          item.page1ImagePath != null &&
          item.page1ImagePath!.isNotEmpty) {
        final bytes = await ScanPhotoStorageService.readPhotoBytes(
          filePath: item.page1ImagePath,
        );
        if (bytes != null && bytes.isNotEmpty) {
          p1B64 = base64Encode(bytes);
        }
      }
      if ((p2B64 == null || p2B64.isEmpty) &&
          item.page2ImagePath != null &&
          item.page2ImagePath!.isNotEmpty) {
        final bytes = await ScanPhotoStorageService.readPhotoBytes(
          filePath: item.page2ImagePath,
        );
        if (bytes != null && bytes.isNotEmpty) {
          p2B64 = base64Encode(bytes);
        }
      }
      hydrated.add(
        item.copyWith(page1ImageBase64: p1B64, page2ImageBase64: p2B64),
      );
    }
    return hydrated;
  }

  @override
  Future<int> getPendingOfflineScanCount({String? campId}) async {
    final db = await _databaseService.database;
    final hasCampFilter =
        campId != null && campId.isNotEmpty && campId != 'all';
    final count = Sqflite.firstIntValue(
      await db.rawQuery(
        hasCampFilter
            ? "SELECT COUNT(*) FROM ${DatabaseTables.tableOfflineScanQueue} WHERE camp_id = ? AND status IN ('pending', 'failed')"
            : "SELECT COUNT(*) FROM ${DatabaseTables.tableOfflineScanQueue} WHERE status IN ('pending', 'failed')",
        hasCampFilter ? [campId] : null,
      ),
    );
    return count ?? 0;
  }

  @override
  Future<void> swapOfflineQueueItemPages(String id) async {
    final db = await _databaseService.database;
    final rows = await db.query(
      DatabaseTables.tableOfflineScanQueue,
      columns: ['status'],
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return;
    final status = (rows.first['status'] as String?) ?? 'pending';
    final isCompleted = status == 'completed';
    final nextStatus = (status == 'conflict' || status == 'failed')
        ? 'pending'
        : status;
    // Atomic SQL swap — never loads multi-MB Base64 columns into Dart RAM
    await db.rawUpdate(
      '''
      UPDATE ${DatabaseTables.tableOfflineScanQueue}
      SET page1_image_base64 = page2_image_base64,
          page2_image_base64 = page1_image_base64,
          page1_image_path = page2_image_path,
          page2_image_path = page1_image_path,
          ${!isCompleted ? 'extracted_json = NULL, error_message = NULL,' : ''}
          status = ?,
          updated_at = ?
      WHERE id = ?
      ''',
      [nextStatus, DateTime.now().toIso8601String(), id],
    );
  }

  @override
  Future<OfflineScanQueueItem?> updateOfflineScanQueueItemPhotos({
    required String id,
    Uint8List? page1Bytes,
    String? page1Path,
    Uint8List? page2Bytes,
    String? page2Path,
    String? patientTokenHint,
    String? intakeDateHint,
    bool clearErrorAndResetToPending = true,
  }) async {
    final cleanId = id.trim();
    if (cleanId.isEmpty) return null;
    final db = await _databaseService.database;
    final rows = await db.query(
      DatabaseTables.tableOfflineScanQueue,
      columns: ['status', 'camp_code', 'page1_image_path', 'page2_image_path'],
      where: 'id = ?',
      whereArgs: [cleanId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final existing = rows.first;
    final existingStatus = (existing['status'] as String?) ?? 'pending';
    final campCode = (existing['camp_code'] as String?) ?? '';
    final oldP1Path = existing['page1_image_path'] as String?;
    final oldP2Path = existing['page2_image_path'] as String?;

    Uint8List? orderedP1Bytes = page1Bytes;
    String? orderedP1Path = page1Path;
    Uint8List? orderedP2Bytes = page2Bytes;
    String? orderedP2Path = page2Path;

    bool hasData(Uint8List? b, String? path) =>
        (b != null && b.isNotEmpty) || (path != null && path.trim().isNotEmpty);
    final hasRawP1 = hasData(orderedP1Bytes, orderedP1Path);
    final hasRawP2 = hasData(orderedP2Bytes, orderedP2Path);
    if (!hasRawP1 && !hasRawP2) {
      throw ArgumentError('At least one Yellow Form page photo is required.');
    }

    // If either kept slot references an existing managed file without in-memory
    // bytes (e.g. direct repo callers after a page swap), read it before writing.
    String? nonEmpty(String? s) =>
        (s != null && s.trim().isNotEmpty) ? s.trim() : null;
    if ((orderedP1Bytes == null || orderedP1Bytes.isEmpty) &&
        ScanPhotoStorageService.isManagedPhotoPath(orderedP1Path)) {
      orderedP1Bytes = await ScanPhotoStorageService.readPhotoBytes(
        filePath: orderedP1Path,
      );
    }
    if ((orderedP2Bytes == null || orderedP2Bytes.isEmpty) &&
        ScanPhotoStorageService.isManagedPhotoPath(orderedP2Path)) {
      orderedP2Bytes = await ScanPhotoStorageService.readPhotoBytes(
        filePath: orderedP2Path,
      );
    }

    // Same explicit filename page-tag ordering guard used by enqueueOfflineScan
    final path1Identity = FormPageIdentity.parseFromFilePath(orderedP1Path);
    final path2Identity = FormPageIdentity.parseFromFilePath(orderedP2Path);
    if (hasRawP1 &&
        hasRawP2 &&
        path1Identity.pageNumber == 2 &&
        path2Identity.pageNumber == 1) {
      final tmpB = orderedP1Bytes;
      final tmpP = orderedP1Path;
      orderedP1Bytes = orderedP2Bytes;
      orderedP1Path = orderedP2Path;
      orderedP2Bytes = tmpB;
      orderedP2Path = tmpP;
    }

    final persisted =
        await Future.wait<
          ({String? base64, String? managedPath, String mimeType})?
        >([
          (orderedP1Bytes != null && orderedP1Bytes.isNotEmpty)
              ? ScanPhotoStorageService.persistScanPhoto(
                  itemId: cleanId,
                  pageNumber: 1,
                  bytes: orderedP1Bytes,
                  originalPath: orderedP1Path,
                )
              : Future.value(null),
          (orderedP2Bytes != null && orderedP2Bytes.isNotEmpty)
              ? ScanPhotoStorageService.persistScanPhoto(
                  itemId: cleanId,
                  pageNumber: 2,
                  bytes: orderedP2Bytes,
                  originalPath: orderedP2Path,
                )
              : Future.value(null),
        ]);

    final String? newP1Base64 = persisted[0]?.base64;
    final String? newP1Path = nonEmpty(
      persisted[0]?.managedPath ?? orderedP1Path,
    );
    final String? newP2Base64 = persisted[1]?.base64;
    final String? newP2Path = nonEmpty(
      persisted[1]?.managedPath ?? orderedP2Path,
    );

    String? effectiveTokenHint;
    final rawHint = patientTokenHint?.trim();
    if (rawHint != null && rawHint.isNotEmpty) {
      final hintIdentity = FormPageIdentity.parse(rawHint, campCode: campCode);
      effectiveTokenHint = hintIdentity.hasPageNumber
          ? hintIdentity.formNumber
          : rawHint;
    } else {
      final id1 = FormPageIdentity.parseFromFilePath(newP1Path);
      final id2 = FormPageIdentity.parseFromFilePath(newP2Path);
      if (id1.hasFormNumber &&
          (!id2.hasFormNumber || id1.formNumber == id2.formNumber)) {
        effectiveTokenHint = id1.formNumber;
      } else if (id2.hasFormNumber && !id1.hasFormNumber) {
        effectiveTokenHint = id2.formNumber;
      }
    }

    final isCompleted = existingStatus == 'completed';
    final updateMap = <String, Object?>{
      'page1_image_base64': newP1Base64,
      'page1_image_path': newP1Path,
      'page2_image_base64': newP2Base64,
      'page2_image_path': newP2Path,
      if (effectiveTokenHint != null && effectiveTokenHint.isNotEmpty)
        'patient_token_hint': effectiveTokenHint,
      if (intakeDateHint != null && intakeDateHint.trim().isNotEmpty)
        'intake_date_hint': intakeDateHint.trim(),
      if (clearErrorAndResetToPending && !isCompleted) ...{
        'status': 'pending',
        'error_message': null,
        'extracted_json': null,
      },
      'updated_at': DateTime.now().toIso8601String(),
    };
    await db.update(
      DatabaseTables.tableOfflineScanQueue,
      updateMap,
      where: 'id = ?',
      whereArgs: [cleanId],
    );

    // Clean up replaced managed photo files (never deletes a path still in use)
    final stillUsed = <String>{?newP1Path, ?newP2Path};
    for (final old in <String?>[oldP1Path, oldP2Path]) {
      final cleanOld = nonEmpty(old);
      if (cleanOld == null || stillUsed.contains(cleanOld)) continue;
      await ScanPhotoStorageService.deleteManagedPhotoFile(cleanOld);
    }

    return getOfflineScanQueueItemById(cleanId, includeImages: false);
  }

  @override
  Future<void> deleteOfflineScanQueueItem(String id) async {
    final db = await _databaseService.database;
    final pathRows = await db.query(
      DatabaseTables.tableOfflineScanQueue,
      columns: ['page1_image_path', 'page2_image_path'],
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    await db.delete(
      DatabaseTables.tableOfflineScanQueue,
      where: 'id = ?',
      whereArgs: [id],
    );
    if (pathRows.isNotEmpty) {
      await ScanPhotoStorageService.deleteManagedPhotoFile(
        pathRows.first['page1_image_path'] as String?,
      );
      await ScanPhotoStorageService.deleteManagedPhotoFile(
        pathRows.first['page2_image_path'] as String?,
      );
    }
  }

  @override
  Future<void> deleteScanPhoto(String id, {int? pageNumber}) async {
    final db = await _databaseService.database;
    if (pageNumber == null) {
      final metaRows = await db.query(
        DatabaseTables.tableOfflineScanQueue,
        columns: ['camp_id', 'status', 'committed_patient_uuid'],
        where: 'id = ?',
        whereArgs: [id],
        limit: 1,
      );
      await deleteOfflineScanQueueItem(id);
      if (metaRows.isNotEmpty) {
        final meta = metaRows.first;
        final status = (meta['status'] as String?)?.trim() ?? '';
        final patUuid =
            (meta['committed_patient_uuid'] as String?)?.trim() ?? '';
        final rowCampId = (meta['camp_id'] as String?)?.trim() ?? '';
        if (status == 'completed' && patUuid.isNotEmpty) {
          final dupWhere = rowCampId.isNotEmpty
              ? "status = 'completed' AND committed_patient_uuid = ? AND camp_id = ?"
              : "status = 'completed' AND committed_patient_uuid = ?";
          final dupArgs = rowCampId.isNotEmpty
              ? [patUuid, rowCampId]
              : [patUuid];
          final dupPaths = await db.query(
            DatabaseTables.tableOfflineScanQueue,
            columns: ['page1_image_path', 'page2_image_path'],
            where: dupWhere,
            whereArgs: dupArgs,
          );
          await db.delete(
            DatabaseTables.tableOfflineScanQueue,
            where: dupWhere,
            whereArgs: dupArgs,
          );
          for (final pRow in dupPaths) {
            await ScanPhotoStorageService.deleteManagedPhotoFile(
              pRow['page1_image_path'] as String?,
            );
            await ScanPhotoStorageService.deleteManagedPhotoFile(
              pRow['page2_image_path'] as String?,
            );
          }
        }
      }
      return;
    }
    final rows = await db.rawQuery(
      '''
      SELECT id, page1_image_path, page2_image_path,
             LENGTH(page1_image_base64) AS p1_len,
             LENGTH(page2_image_base64) AS p2_len
      FROM ${DatabaseTables.tableOfflineScanQueue}
      WHERE id = ?
      LIMIT 1
      ''',
      [id],
    );
    if (rows.isEmpty) return;

    final row = rows.first;
    final p1Path = row['page1_image_path'] as String?;
    final p2Path = row['page2_image_path'] as String?;
    final hasP1 =
        ((row['p1_len'] as num?)?.toInt() ?? 0) > 0 ||
        (p1Path?.trim().isNotEmpty ?? false);
    final hasP2 =
        ((row['p2_len'] as num?)?.toInt() ?? 0) > 0 ||
        (p2Path?.trim().isNotEmpty ?? false);
    final clearPage1 = pageNumber == 1;
    final clearPage2 = pageNumber == 2;
    final remainingHasPage1 = !clearPage1 && hasP1;
    final remainingHasPage2 = !clearPage2 && hasP2;

    if (!remainingHasPage1 && !remainingHasPage2) {
      await deleteOfflineScanQueueItem(id);
      return;
    }

    await db.update(
      DatabaseTables.tableOfflineScanQueue,
      {
        if (clearPage1) 'page1_image_base64': null,
        if (clearPage1) 'page1_image_path': null,
        if (clearPage2) 'page2_image_base64': null,
        if (clearPage2) 'page2_image_path': null,
        'updated_at': DateTime.now().toIso8601String(),
      },
      where: 'id = ?',
      whereArgs: [id],
    );
    if (clearPage1) {
      await ScanPhotoStorageService.deleteManagedPhotoFile(p1Path);
    }
    if (clearPage2) {
      await ScanPhotoStorageService.deleteManagedPhotoFile(p2Path);
    }
  }

  @override
  Future<int> deleteAllScanPhotos({String? campId}) async {
    final db = await _databaseService.database;
    final cleanCampId = campId?.trim() ?? '';
    final hasCampFilter = cleanCampId.isNotEmpty && cleanCampId != 'all';
    final where = hasCampFilter
        ? "status = 'completed' AND camp_id = ?"
        : "status = 'completed'";
    final whereArgs = hasCampFilter ? <Object?>[cleanCampId] : null;
    final pathRows = await db.query(
      DatabaseTables.tableOfflineScanQueue,
      columns: ['page1_image_path', 'page2_image_path'],
      where: where,
      whereArgs: whereArgs,
    );
    final deleted = await db.delete(
      DatabaseTables.tableOfflineScanQueue,
      where: where,
      whereArgs: whereArgs,
    );
    for (final pRow in pathRows) {
      await ScanPhotoStorageService.deleteManagedPhotoFile(
        pRow['page1_image_path'] as String?,
      );
      await ScanPhotoStorageService.deleteManagedPhotoFile(
        pRow['page2_image_path'] as String?,
      );
    }
    return deleted;
  }

  @override
  Future<OcrScanResultModel> extractQueuedOfflineItem(
    OfflineScanQueueItem item,
  ) async {
    OcrScanResultModel? result = item.parsedExtractedResult;

    if (result == null) {
      // Hydrate bytes on demand (supports metadata-only items, native persistent JPEG files,
      // Web IndexedDB Base64, and legacy multi-MB Base64 rows).
      final photos = await loadOfflineScanPhotos(item);
      final bytes1 = photos.page1;
      final bytes2 = photos.page2;

      Future<OcrScanResultModel?> runPage1() async {
        if (bytes1 != null && bytes1.isNotEmpty) {
          return _geminiService.extractFromBytes(
            bytes1,
            imagePath: item.page1ImagePath ?? 'offline_page1.jpg',
            pageNumber: 1,
          );
        } else if (item.page1ImagePath != null &&
            item.page1ImagePath!.isNotEmpty) {
          return _geminiService.extractFromImage(
            XFile(item.page1ImagePath!),
            pageNumber: 1,
          );
        }
        return null;
      }

      Future<OcrScanResultModel?> runPage2() async {
        if (bytes2 != null && bytes2.isNotEmpty) {
          return _geminiService.extractFromBytes(
            bytes2,
            imagePath: item.page2ImagePath ?? 'offline_page2.jpg',
            pageNumber: 2,
          );
        } else if (item.page2ImagePath != null &&
            item.page2ImagePath!.isNotEmpty) {
          return _geminiService.extractFromImage(
            XFile(item.page2ImagePath!),
            pageNumber: 2,
          );
        }
        return null;
      }

      // Extract Page 1 and Page 2 in parallel (~2x faster per dual-page form)
      final pageResults = await Future.wait<OcrScanResultModel?>([
        runPage1(),
        runPage2(),
      ]);
      OcrScanResultModel? scan1 = pageResults[0];
      OcrScanResultModel? scan2 = pageResults[1];

      if (scan1 != null && scan2 != null) {
        final verified = verifyAndOrderDualPages(
          slot1Scan: scan1,
          slot2Scan: scan2,
          campCode: item.campCode,
        );
        if (verified.swapped && item.id.isNotEmpty) {
          final db = await _databaseService.database;
          await db.rawUpdate(
            '''
            UPDATE ${DatabaseTables.tableOfflineScanQueue}
            SET page1_image_base64 = page2_image_base64,
                page2_image_base64 = page1_image_base64,
                page1_image_path = page2_image_path,
                page2_image_path = page1_image_path,
                updated_at = ?
            WHERE id = ?
            ''',
            [DateTime.now().toIso8601String(), item.id],
          );
        }
        result = OcrScanResultModel.merge(
          verified.page1Scan,
          verified.page2Scan,
        );
      } else if (scan1 != null) {
        final p1 = FormPageIdentity.inferPageNumber(scan1);
        if (p1 == 0) {
          throw const FormPageVerificationException(
            code: 'NOT_YELLOW_FORM',
            slot1DetectedPage: 0,
            message: 'Uploaded photo does not appear to be a Nepal MoHP Yellow Form. Please replace or delete this photo.',
          );
        }
        if (p1 == 2) {
          scan1 = scan1.copyWith(pageNumber: 2, detectedPage: 2);
          if (item.id.isNotEmpty) {
            final db = await _databaseService.database;
            await db.rawUpdate(
              '''
              UPDATE ${DatabaseTables.tableOfflineScanQueue}
              SET page2_image_base64 = page1_image_base64,
                  page2_image_path = page1_image_path,
                  page1_image_base64 = NULL,
                  page1_image_path = NULL,
                  updated_at = ?
              WHERE id = ?
              ''',
              [DateTime.now().toIso8601String(), item.id],
            );
          }
        }
        result = scan1;
      } else if (scan2 != null) {
        final p2 = FormPageIdentity.inferPageNumber(scan2);
        if (p2 == 0) {
          throw const FormPageVerificationException(
            code: 'NOT_YELLOW_FORM',
            slot2DetectedPage: 0,
            message: 'Uploaded photo does not appear to be a Nepal MoHP Yellow Form. Please replace or delete this photo.',
          );
        }
        if (p2 == 1) {
          scan2 = scan2.copyWith(pageNumber: 1, detectedPage: 1);
          if (item.id.isNotEmpty) {
            final db = await _databaseService.database;
            await db.rawUpdate(
              '''
              UPDATE ${DatabaseTables.tableOfflineScanQueue}
              SET page1_image_base64 = page2_image_base64,
                  page1_image_path = page2_image_path,
                  page2_image_base64 = NULL,
                  page2_image_path = NULL,
                  updated_at = ?
              WHERE id = ?
              ''',
              [DateTime.now().toIso8601String(), item.id],
            );
          }
        }
        result = scan2;
      } else {
        throw const GeminiOcrException(
          'Offline scan item contains no readable image data.',
        );
      }
    }

    // Apply any operator-supplied hints recorded when queued offline
    final updatedDemo = Map<String, dynamic>.from(result.demographics);
    String? effectiveIntake = result.intakeDate;
    if (item.patientTokenHint != null &&
        item.patientTokenHint!.trim().isNotEmpty) {
      final parsedHint = FormPageIdentity.parse(
        item.patientTokenHint!.trim(),
        campCode: item.campCode,
      );
      final cleanHint = parsedHint.hasPageNumber
          ? (parsedHint.formNumber ?? '')
          : item.patientTokenHint!.trim();
      if (cleanHint.isNotEmpty) {
        updatedDemo['patientId'] = cleanHint;
        updatedDemo['patientTokenId'] = cleanHint;
      }
    }
    if (item.intakeDateHint != null && item.intakeDateHint!.trim().isNotEmpty) {
      effectiveIntake = item.intakeDateHint!.trim();
      updatedDemo['intakeDate'] = effectiveIntake;
      updatedDemo['date'] = effectiveIntake;
    }

    return result.copyWith(
      demographics: updatedDemo,
      intakeDate: effectiveIntake,
      examiningNurse:
          (item.examiningNurseHint != null &&
              item.examiningNurseHint!.trim().isNotEmpty)
          ? item.examiningNurseHint!.trim()
          : result.examiningNurse,
      attendingNurses:
          (item.examiningNurseHint != null &&
              item.examiningNurseHint!.trim().isNotEmpty)
          ? <String>{
              ...result.attendingNurses,
              item.examiningNurseHint!.trim(),
            }.toList()
          : result.attendingNurses,
      examiningDoctor:
          (item.examiningDoctorHint != null &&
              item.examiningDoctorHint!.trim().isNotEmpty)
          ? item.examiningDoctorHint!.trim()
          : result.examiningDoctor,
      attendingDoctors:
          (item.examiningDoctorHint != null &&
              item.examiningDoctorHint!.trim().isNotEmpty)
          ? <String>{
              ...result.attendingDoctors,
              item.examiningDoctorHint!.trim(),
            }.toList()
          : result.attendingDoctors,
      scannedAt: item.createdAt,
    );
  }

  /// When an offline-queued scan has NO app date hint AND all paper form date boxes
  /// (Header Date + Stations 1-6) are blank, defaults `intakeDate` to the BS calendar
  /// date of [queuedCreatedAt] (the exact day the form was scanned offline) rather than
  /// the later sync day.
  static OcrScanResultModel applyOfflineScanDateFallback(
    OcrScanResultModel scan,
    DateTime queuedCreatedAt,
  ) {
    final demo = scan.demographics;
    final candidates = <String?>[
      scan.intakeDate,
      demo['intakeDate']?.toString(),
      demo['date']?.toString(),
      scan.effectiveAnamnesisDate,
      scan.anamnesisDate,
      scan.examDate,
      scan.labTestDate,
      scan.conclusionDate,
      scan.treatmentDate,
      scan.outtakeDate,
    ];
    final hasAnyFormOrHintDate = candidates.any(
      (raw) => parseFormDateOrNull(raw) != null,
    );
    if (hasAnyFormOrHintDate) {
      return scan.copyWith(scannedAt: queuedCreatedAt);
    }

    final normalizedWall = NepaliDateHelper.normalizeNepalCalendarDate(
      queuedCreatedAt,
    );
    final bs = NepaliDateHelper.toNepali(normalizedWall);
    final bsStr =
        '${bs.year}-${bs.month.toString().padLeft(2, '0')}-${bs.day.toString().padLeft(2, '0')}';
    final updatedDemo = Map<String, dynamic>.from(demo)
      ..['intakeDate'] = bsStr
      ..['date'] = bsStr;
    return scan.copyWith(
      demographics: updatedDemo,
      intakeDate: bsStr,
      scannedAt: queuedCreatedAt,
    );
  }

  /// Attempts to find and merge a complementary single-page scan sharing the same
  /// Form / Token Number among pending offline queue items in the same camp.
  Future<({OcrScanResultModel scan, String? pairedItemId})>
  _tryPairSinglePageItemDuringSync({
    required Database db,
    required OfflineScanQueueItem primaryItem,
    required OcrScanResultModel primaryScan,
    Set<String>? consumedIds,
  }) async {
    if (primaryItem.hasPage1 && primaryItem.hasPage2) {
      return (scan: primaryScan, pairedItemId: null);
    }
    final primaryFormNo = FormPageIdentity.extractFormNumber(
      primaryScan,
      campCode: primaryItem.campCode,
    );
    final primaryPage = FormPageIdentity.inferPageNumber(primaryScan);
    if (primaryFormNo == null ||
        primaryFormNo.isEmpty ||
        (primaryPage != 1 && primaryPage != 2)) {
      return (scan: primaryScan, pairedItemId: null);
    }

    final rawCandidates = await _queryOfflineScanItems(
      db,
      where: "camp_id = ? AND id != ? AND status IN ('pending', 'failed')",
      whereArgs: [primaryItem.campId, primaryItem.id],
      orderBy: 'created_at ASC',
    );
    final singlePageCandidates = rawCandidates.where((c) {
      if (consumedIds != null && consumedIds.contains(c.id)) return false;
      return c.hasPage1 ^ c.hasPage2;
    }).toList();
    if (singlePageCandidates.isEmpty) {
      return (scan: primaryScan, pairedItemId: null);
    }

    // Check explicit matching hints/filenames first, then un-hinted single-page items
    final prioritized = <OfflineScanQueueItem>[
      ...singlePageCandidates.where(
        (c) =>
            c.resolvedFormNumber != null &&
            c.resolvedFormNumber!.toUpperCase() == primaryFormNo.toUpperCase(),
      ),
      ...singlePageCandidates.where((c) => c.resolvedFormNumber == null),
    ];

    for (final cand in prioritized) {
      OcrScanResultModel candScan;
      try {
        if (cand.parsedExtractedResult != null) {
          candScan = cand.parsedExtractedResult!;
        } else {
          candScan = await extractQueuedOfflineItem(cand);
          final candTok = FormPageIdentity.extractFormNumber(
            candScan,
            campCode: cand.campCode,
          );
          await db.update(
            DatabaseTables.tableOfflineScanQueue,
            {
              'extracted_json': jsonEncode(candScan.toMap()),
              if (candTok != null && candTok.isNotEmpty)
                'patient_token_hint': candTok,
              'updated_at': DateTime.now().toIso8601String(),
            },
            where: 'id = ?',
            whereArgs: [cand.id],
          );
        }
      } catch (_) {
        continue;
      }

      final candFormNo = FormPageIdentity.extractFormNumber(
        candScan,
        campCode: cand.campCode,
      );
      if (candFormNo == null ||
          candFormNo.toUpperCase() != primaryFormNo.toUpperCase()) {
        continue;
      }

      final candPage = FormPageIdentity.inferPageNumber(candScan);
      if ((primaryPage == 1 && candPage == 2) ||
          (primaryPage == 2 && candPage == 1)) {
        // Reload latest image columns for both items in case single-page slot normalization moved them
        final refreshedPrimaryRows = await _queryOfflineScanItems(
          db,
          where: 'id = ?',
          whereArgs: [primaryItem.id],
          limit: 1,
        );
        final refreshedCandRows = await _queryOfflineScanItems(
          db,
          where: 'id = ?',
          whereArgs: [cand.id],
          limit: 1,
        );
        final pRow = refreshedPrimaryRows.isNotEmpty
            ? refreshedPrimaryRows.first
            : primaryItem;
        final cRow = refreshedCandRows.isNotEmpty
            ? refreshedCandRows.first
            : cand;

        final frontRow = primaryPage == 1 ? pRow : cRow;
        final backRow = primaryPage == 2 ? pRow : cRow;
        final frontScan = (primaryPage == 1 ? primaryScan : candScan).copyWith(
          pageNumber: 1,
          detectedPage: 1,
        );
        final backScan = (primaryPage == 2 ? primaryScan : candScan).copyWith(
          pageNumber: 2,
          detectedPage: 2,
        );

        final p1B64 = frontRow.page1ImageBase64 ?? frontRow.page2ImageBase64;
        final p1Path = frontRow.page1ImagePath ?? frontRow.page2ImagePath;
        final p2B64 = backRow.page2ImageBase64 ?? backRow.page1ImageBase64;
        final p2Path = backRow.page2ImagePath ?? backRow.page1ImagePath;

        final earliestCreatedAt = pRow.createdAt.isBefore(cRow.createdAt)
            ? pRow.createdAt
            : cRow.createdAt;
        final mergedScan = OcrScanResultModel.merge(
          frontScan,
          backScan,
        ).copyWith(scannedAt: earliestCreatedAt);
        await db.update(
          DatabaseTables.tableOfflineScanQueue,
          {
            'page1_image_base64': p1B64,
            'page1_image_path': p1Path,
            'page2_image_base64': p2B64,
            'page2_image_path': p2Path,
            'patient_token_hint': primaryFormNo,
            'extracted_json': jsonEncode(mergedScan.toMap()),
            'created_at': earliestCreatedAt.toIso8601String(),
            'updated_at': DateTime.now().toIso8601String(),
          },
          where: 'id = ?',
          whereArgs: [primaryItem.id],
        );
        await deleteOfflineScanQueueItem(cand.id);
        consumedIds?.add(cand.id);
        return (scan: mergedScan, pairedItemId: cand.id);
      }
    }

    return (scan: primaryScan, pairedItemId: null);
  }

  @override
  Future<bool> syncSingleOfflineQueueItem(
    OfflineScanQueueItem item, {
    String? defaultUserId,
    String? defaultUserName,
    String? defaultUserRole,
    String? defaultDeviceId,
  }) async {
    final db = await _databaseService.database;
    OcrScanResultModel? extracted;
    try {
      await db.update(
        DatabaseTables.tableOfflineScanQueue,
        {
          'status': 'processing',
          'updated_at': DateTime.now().toIso8601String(),
        },
        where: 'id = ?',
        whereArgs: [item.id],
      );

      extracted = await extractQueuedOfflineItem(item);
      DateTime effectiveScanDate = item.createdAt;
      if (!(item.hasPage1 && item.hasPage2)) {
        final paired = await _tryPairSinglePageItemDuringSync(
          db: db,
          primaryItem: item,
          primaryScan: extracted,
        );
        extracted = paired.scan;
        if (paired.pairedItemId != null) {
          effectiveScanDate = extracted.scannedAt;
        }
      }
      extracted = applyOfflineScanDateFallback(extracted, effectiveScanDate);
      if (!FormPageIdentity.hasMeaningfulExtractedData(extracted)) {
        throw const FormPageVerificationException(
          code: 'EMPTY_UNREADABLE_FORM',
          message: 'No readable patient or clinical data was detected on this Yellow Form (blank or blurry photo). Preview the photo or fill manually before committing.',
        );
      }
      await commitVerifiedScan(
        verifiedScan: extracted,
        campId: item.campId,
        campCode: item.campCode,
        userId: item.createdByUserId.isNotEmpty
            ? item.createdByUserId
            : (defaultUserId ?? 'usr-local'),
        userName: item.createdByUserName.isNotEmpty
            ? item.createdByUserName
            : (defaultUserName ?? 'Field Staff'),
        userRole: item.createdByUserRole.isNotEmpty
            ? item.createdByUserRole
            : (defaultUserRole ?? 'DATA_TAKER'),
        deviceId: item.deviceId.isNotEmpty
            ? item.deviceId
            : (defaultDeviceId ?? 'dev-local'),
        primaryDoctorName: extracted.examiningDoctor,
        attendingDoctorNames: extracted.attendingDoctors,
        primaryNurseName: extracted.examiningNurse,
        attendingNurseNames: extracted.attendingNurses,
        archiveItemId: item.id,
        fallbackScanDate: effectiveScanDate,
        reviewStatus: 'needs_review',
      );
      return true;
    } on FormPageVerificationException catch (verifyErr) {
      await db.update(
        DatabaseTables.tableOfflineScanQueue,
        {
          'status': 'conflict',
          'error_message': verifyErr.message,
          'extracted_json': null,
          'updated_at': DateTime.now().toIso8601String(),
        },
        where: 'id = ?',
        whereArgs: [item.id],
      );
      return false;
    } on TokenIdConflictException catch (conflictErr) {
      await db.update(
        DatabaseTables.tableOfflineScanQueue,
        {
          'status': 'conflict',
          'error_message': conflictErr.message,
          if (extracted != null)
            'extracted_json': jsonEncode(extracted.toMap()),
          'updated_at': DateTime.now().toIso8601String(),
        },
        where: 'id = ?',
        whereArgs: [item.id],
      );
      return false;
    } catch (e) {
      await db.update(
        DatabaseTables.tableOfflineScanQueue,
        {
          'status': 'failed',
          'error_message': e.toString(),
          'updated_at': DateTime.now().toIso8601String(),
        },
        where: 'id = ?',
        whereArgs: [item.id],
      );
      return false;
    }
  }

  @override
  Future<int> syncAndProcessAllOfflineScans({
    String? campId,
    String? defaultUserId,
    String? defaultUserName,
    String? defaultUserRole,
    String? defaultDeviceId,
    FutureOr<void> Function(int completed, int total, String currentItemId)?
    onProgress,
  }) {
    return syncAndProcessAllOfflineScansResumable(
      campId: campId,
      defaultUserId: defaultUserId,
      defaultUserName: defaultUserName,
      defaultUserRole: defaultUserRole,
      defaultDeviceId: defaultDeviceId,
      onProgress: onProgress != null
          ? (completed, total, currentItemId, updatedItem, statusMessage) =>
                onProgress(completed, total, currentItemId)
          : null,
    );
  }

  @override
  Future<int> syncAndProcessAllOfflineScansResumable({
    String? campId,
    String? defaultUserId,
    String? defaultUserName,
    String? defaultUserRole,
    String? defaultDeviceId,
    int concurrency = 2,
    bool Function()? isCancelled,
    Duration Function(int attempt, int? retryAfterSeconds)? retryDelayOverride,
    FutureOr<void> Function(
      int completed,
      int total,
      String currentItemId,
      OfflineScanQueueItem? updatedItem,
      String? statusMessage,
    )?
    onProgress,
  }) async {
    final db = await _databaseService.database;
    final cleanCampId = campId?.trim() ?? '';
    final hasCampFilter = cleanCampId.isNotEmpty && cleanCampId != 'all';

    // Recover any abandoned 'processing' rows from prior Android screen lock, OS kill, or browser refresh
    await resetStuckProcessingScans(campId: campId);

    // Load metadata ONLY upfront — handles 1,000–5,000+ queued scans in < 2 MB RAM
    final items = await _queryOfflineScanItems(
      db,
      where: hasCampFilter
          ? "camp_id = ? AND status IN ('pending', 'failed')"
          : "status IN ('pending', 'failed')",
      whereArgs: hasCampFilter ? [cleanCampId] : null,
      orderBy: 'created_at ASC',
      includeImages: false,
    );
    if (items.isEmpty) return 0;

    final totalCount = items.length;
    final hasSinglePageItems = items.any((it) => it.hasPage1 ^ it.hasPage2);
    // Run 2 dual-page forms concurrently when no single-page cross-row pairing is needed;
    // keep sequential (1) when single-page pairing candidates exist for deterministic pairing.
    final workerCount = hasSinglePageItems ? 1 : concurrency.clamp(1, 3);

    int nextIndex = 0;
    int completedCount = 0;
    int processedCount = 0;
    bool abortRemaining = false;
    final consumedIds = <String>{};

    // Serialize SQLite patient/visit commits across concurrent OCR workers so
    // duplicate Token IDs across queued forms are detected deterministically.
    Future<void> commitChain = Future<void>.value();
    Future<T> withCommitLock<T>(Future<T> Function() fn) {
      final next = commitChain.then((_) => fn());
      commitChain = next.then<void>((_) {}, onError: (_) {});
      return next;
    }

    Future<void> processOne(OfflineScanQueueItem originalMeta) async {
      if (consumedIds.contains(originalMeta.id)) {
        completedCount++;
        if (onProgress != null) {
          await onProgress(
            completedCount,
            totalCount,
            originalMeta.id,
            null,
            null,
          );
        }
        return;
      }

      // Refresh row metadata in case an earlier single-page iteration cached extracted_json
      final freshItem = await getOfflineScanQueueItemById(
        originalMeta.id,
        includeImages: false,
      );
      if (freshItem == null) {
        completedCount++;
        return;
      }

      if (onProgress != null) {
        await onProgress(completedCount, totalCount, freshItem.id, null, null);
      }

      OcrScanResultModel? extracted;
      int rateLimitAttempts = 0;
      int timeoutAttempts = 0;

      Future<bool> waitAndRetry(Duration delay, String statusMsg) async {
        await db.update(
          DatabaseTables.tableOfflineScanQueue,
          {
            'status': 'pending',
            'updated_at': DateTime.now().toIso8601String(),
          },
          where: 'id = ?',
          whereArgs: [freshItem.id],
        );
        if (onProgress != null) {
          await onProgress(
            completedCount,
            totalCount,
            freshItem.id,
            null,
            statusMsg,
          );
        }
        if (delay > Duration.zero) {
          await Future<void>.delayed(delay);
        }
        if (isCancelled?.call() ?? false) {
          abortRemaining = true;
          return false;
        }
        return true;
      }

      while (true) {
        if (abortRemaining || (isCancelled?.call() ?? false)) {
          return;
        }
        try {
          await db.update(
            DatabaseTables.tableOfflineScanQueue,
            {
              'status': 'processing',
              'updated_at': DateTime.now().toIso8601String(),
            },
            where: 'id = ?',
            whereArgs: [freshItem.id],
          );

          extracted = await extractQueuedOfflineItem(freshItem);
          DateTime effectiveScanDate = freshItem.createdAt;
          if (!(freshItem.hasPage1 && freshItem.hasPage2)) {
            final paired = await _tryPairSinglePageItemDuringSync(
              db: db,
              primaryItem: freshItem,
              primaryScan: extracted,
              consumedIds: consumedIds,
            );
            extracted = paired.scan;
            if (paired.pairedItemId != null) {
              effectiveScanDate = extracted.scannedAt;
            }
          }
          extracted = applyOfflineScanDateFallback(
            extracted,
            effectiveScanDate,
          );
          if (!FormPageIdentity.hasMeaningfulExtractedData(extracted)) {
            throw const FormPageVerificationException(
              code: 'EMPTY_UNREADABLE_FORM',
              message: 'No readable patient or clinical data was detected on this Yellow Form (blank or blurry photo). Preview the photo or fill manually before committing.',
            );
          }
          await withCommitLock(
            () => commitVerifiedScan(
              verifiedScan: extracted!,
              campId: freshItem.campId,
              campCode: freshItem.campCode,
              userId: freshItem.createdByUserId.isNotEmpty
                  ? freshItem.createdByUserId
                  : (defaultUserId ?? 'usr-local'),
              userName: freshItem.createdByUserName.isNotEmpty
                  ? freshItem.createdByUserName
                  : (defaultUserName ?? 'Field Staff'),
              userRole: freshItem.createdByUserRole.isNotEmpty
                  ? freshItem.createdByUserRole
                  : (defaultUserRole ?? 'DATA_TAKER'),
              deviceId: freshItem.deviceId.isNotEmpty
                  ? freshItem.deviceId
                  : (defaultDeviceId ?? 'dev-local'),
              primaryDoctorName: extracted.examiningDoctor,
              attendingDoctorNames: extracted.attendingDoctors,
              primaryNurseName: extracted.examiningNurse,
              attendingNurseNames: extracted.attendingNurses,
              archiveItemId: freshItem.id,
              fallbackScanDate: effectiveScanDate,
              reviewStatus: 'needs_review',
            ),
          );

          processedCount++;
          completedCount++;
          final updatedMeta = await getOfflineScanQueueItemById(
            freshItem.id,
            includeImages: false,
          );
          if (onProgress != null) {
            await onProgress(
              completedCount,
              totalCount,
              freshItem.id,
              updatedMeta,
              null,
            );
          }
          return;
        } on FormPageVerificationException catch (verifyErr) {
          await db.update(
            DatabaseTables.tableOfflineScanQueue,
            {
              'status': 'conflict',
              'error_message': verifyErr.message,
              'extracted_json': null,
              'updated_at': DateTime.now().toIso8601String(),
            },
            where: 'id = ?',
            whereArgs: [freshItem.id],
          );
          completedCount++;
          final updatedMeta = await getOfflineScanQueueItemById(
            freshItem.id,
            includeImages: false,
          );
          if (onProgress != null) {
            await onProgress(
              completedCount,
              totalCount,
              freshItem.id,
              updatedMeta,
              null,
            );
          }
          return;
        } on TokenIdConflictException catch (conflictErr) {
          await db.update(
            DatabaseTables.tableOfflineScanQueue,
            {
              'status': 'conflict',
              'error_message': conflictErr.message,
              if (extracted != null)
                'extracted_json': jsonEncode(extracted.toMap()),
              'updated_at': DateTime.now().toIso8601String(),
            },
            where: 'id = ?',
            whereArgs: [freshItem.id],
          );
          completedCount++;
          final updatedMeta = await getOfflineScanQueueItemById(
            freshItem.id,
            includeImages: false,
          );
          if (onProgress != null) {
            await onProgress(
              completedCount,
              totalCount,
              freshItem.id,
              updatedMeta,
              null,
            );
          }
          return;
        } on GeminiOcrException catch (ocrErr) {
          if (ocrErr.isRateLimitedOrBusy && rateLimitAttempts < 3) {
            rateLimitAttempts++;
            final delay = retryDelayOverride != null
                ? retryDelayOverride(
                    rateLimitAttempts,
                    ocrErr.retryAfterSeconds,
                  )
                : Duration(
                    seconds:
                        (ocrErr.retryAfterSeconds ?? (rateLimitAttempts * 10))
                            .clamp(3, 90),
                  );
            final waitSec = delay.inSeconds > 0 ? delay.inSeconds : 1;
            final shouldRetry = await waitAndRetry(
              delay,
              'Server busy / rate-limited — auto-resuming in ${waitSec}s (retry $rateLimitAttempts/3)...',
            );
            if (!shouldRetry) return;
            continue;
          }
          if (ocrErr.isGatewayTimeout && timeoutAttempts < 1) {
            timeoutAttempts++;
            final delay = retryDelayOverride != null
                ? retryDelayOverride(timeoutAttempts, 3)
                : const Duration(seconds: 3);
            final shouldRetry = await waitAndRetry(
              delay,
              'OCR server timed out — retrying once (1/1)...',
            );
            if (!shouldRetry) return;
            continue;
          }

          final isOfflineUnreachable = ocrErr.message.contains('Cannot reach');
          await db.update(
            DatabaseTables.tableOfflineScanQueue,
            {
              'status': isOfflineUnreachable ? 'pending' : 'failed',
              'error_message': isOfflineUnreachable ? null : ocrErr.toString(),
              'updated_at': DateTime.now().toIso8601String(),
            },
            where: 'id = ?',
            whereArgs: [freshItem.id],
          );
          final updatedMeta = await getOfflineScanQueueItemById(
            freshItem.id,
            includeImages: false,
          );
          if (isOfflineUnreachable) {
            abortRemaining = true;
            if (onProgress != null) {
              await onProgress(
                completedCount,
                totalCount,
                freshItem.id,
                updatedMeta,
                'Server unreachable — paused cleanly with remaining scans preserved.',
              );
            }
            return;
          }
          completedCount++;
          if (onProgress != null) {
            await onProgress(
              completedCount,
              totalCount,
              freshItem.id,
              updatedMeta,
              null,
            );
          }
          return;
        } catch (e) {
          await db.update(
            DatabaseTables.tableOfflineScanQueue,
            {
              'status': 'failed',
              'error_message': e.toString(),
              'updated_at': DateTime.now().toIso8601String(),
            },
            where: 'id = ?',
            whereArgs: [freshItem.id],
          );
          completedCount++;
          final updatedMeta = await getOfflineScanQueueItemById(
            freshItem.id,
            includeImages: false,
          );
          if (onProgress != null) {
            await onProgress(
              completedCount,
              totalCount,
              freshItem.id,
              updatedMeta,
              null,
            );
          }
          return;
        }
      }
    }

    Future<void> runWorker() async {
      while (!abortRemaining && !(isCancelled?.call() ?? false)) {
        if (nextIndex >= items.length) break;
        final current = items[nextIndex++];
        await processOne(current);
      }
    }

    if (workerCount <= 1) {
      await runWorker();
    } else {
      await Future.wait(List.generate(workerCount, (_) => runWorker()));
    }

    return processedCount;
  }
}
