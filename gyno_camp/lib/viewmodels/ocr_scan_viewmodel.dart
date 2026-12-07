import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import '../core/constants/clinical_constants.dart';
import '../core/database/database_service.dart';
import '../core/services/document_capture_service.dart';
import '../core/services/gemini_ocr_service.dart';
import '../core/utils/form_page_identifier.dart';
import '../core/utils/nepali_date_helper.dart';
import '../core/utils/sync_error_formatter.dart';
import '../models/clinical_visit_model.dart';
import '../models/doctor_profile.dart';
import '../models/nurse_profile.dart';
import '../models/ocr_scan_result_model.dart';
import '../models/patient_model.dart';
import '../repositories/ocr_repository.dart';

import '../core/services/duplicate_detection_service.dart';
import '../repositories/patient_repository.dart';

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

class OcrScanState {
  final bool isProcessing;
  final String? processingStep;
  final bool isSaving;
  final OcrScanResultModel? page1Scan;
  final OcrScanResultModel? page2Scan;
  final OcrScanResultModel? scanResult;
  final Uint8List? page1ImageBytes;
  final String? page1ImagePath;
  final Uint8List? page2ImageBytes;
  final String? page2ImagePath;
  final List<OfflineScanQueueItem> offlineQueue;
  final bool isOfflineModeDetected;
  final int activeInspectionPage; // 1 = Front Page, 2 = Back Page
  final OcrEngineMode engineMode; // onlineGemini
  final String? errorMessage;
  final String? successMessage;
  final PatientModel? committedPatient;
  final DuplicateCheckResult duplicateResult;
  final bool isPatientIdConflict;
  final String? patientIdConflictReason;
  final String? activeArchiveItemId;
  final String? reviewingPatientUuid;
  final String? reviewingVisitId;
  final bool autoQueueDualPage;
  final bool isQueueSyncing;
  final bool isBulkSyncPauseRequested;
  final String? bulkSyncStatusMessage;
  final String? pendingOfflinePreCheckWarning;
  final Set<String> syncingQueueItemIds;
  final int bulkSyncCompletedCount;
  final int bulkSyncTotalCount;

  const OcrScanState({
    this.isProcessing = false,
    this.processingStep,
    this.isSaving = false,
    this.page1Scan,
    this.page2Scan,
    this.scanResult,
    this.page1ImageBytes,
    this.page1ImagePath,
    this.page2ImageBytes,
    this.page2ImagePath,
    this.offlineQueue = const [],
    this.isOfflineModeDetected = false,
    this.activeInspectionPage = 1,
    this.engineMode = OcrEngineMode.onlineGemini,
    this.errorMessage,
    this.successMessage,
    this.committedPatient,
    this.duplicateResult = const DuplicateCheckResult.none(),
    this.isPatientIdConflict = false,
    this.patientIdConflictReason,
    this.activeArchiveItemId,
    this.reviewingPatientUuid,
    this.reviewingVisitId,
    this.autoQueueDualPage = true,
    this.isQueueSyncing = false,
    this.isBulkSyncPauseRequested = false,
    this.bulkSyncStatusMessage,
    this.pendingOfflinePreCheckWarning,
    this.syncingQueueItemIds = const <String>{},
    this.bulkSyncCompletedCount = 0,
    this.bulkSyncTotalCount = 0,
  });

  bool get hasPage1 => page1Scan != null;
  bool get hasPage2 => page2Scan != null;
  bool get hasPage1Image =>
      (page1ImageBytes != null && page1ImageBytes!.isNotEmpty) ||
      (page1ImagePath != null && page1ImagePath!.isNotEmpty) ||
      (page1Scan?.imagePath != null && page1Scan!.imagePath!.isNotEmpty);
  bool get hasPage2Image =>
      (page2ImageBytes != null && page2ImageBytes!.isNotEmpty) ||
      (page2ImagePath != null && page2ImagePath!.isNotEmpty) ||
      (page2Scan?.imagePath != null && page2Scan!.imagePath!.isNotEmpty);
  bool get hasAnyCapturedImage => hasPage1Image || hasPage2Image;
  bool get isDualReady => hasPage1 && hasPage2;
  bool get hasScanResult => scanResult != null;
  bool get hasDuplicate => duplicateResult.hasDuplicate;
  List<OfflineScanQueueItem> get pendingOfflineQueue =>
      offlineQueue.where((i) => i.isPendingOrFailed).toList();
  List<OfflineScanQueueItem> get completedScanArchive =>
      offlineQueue.where((i) => i.isCompleted && i.hasAnyImage).toList();
  bool get isReviewingCommittedScan =>
      (reviewingPatientUuid != null && reviewingPatientUuid!.isNotEmpty) ||
      (activeArchiveItemId != null &&
          offlineQueue.any(
            (i) => i.id == activeArchiveItemId && i.isCompleted,
          ));

  /// The non-completed offline queue item currently loaded into the capture
  /// slots for in-place conflict repair (if any).
  OfflineScanQueueItem? get activeRepairingQueueItem {
    final activeId = activeArchiveItemId;
    if (activeId == null || activeId.isEmpty) return null;
    for (final i in offlineQueue) {
      if (i.id == activeId) return i.isCompleted ? null : i;
    }
    return null;
  }

  /// True while a queued (pending/failed/conflict) scan is loaded into the
  /// Page 1 / Page 2 capture slots for photo repair (before any OCR result).
  bool get isRepairingOfflineQueueItem =>
      activeRepairingQueueItem != null && !hasScanResult;

  OcrScanState copyWith({
    bool? isProcessing,
    String? processingStep,
    bool clearProcessingStep = false,
    bool? isSaving,
    OcrScanResultModel? page1Scan,
    OcrScanResultModel? page2Scan,
    OcrScanResultModel? scanResult,
    Uint8List? page1ImageBytes,
    String? page1ImagePath,
    Uint8List? page2ImageBytes,
    String? page2ImagePath,
    List<OfflineScanQueueItem>? offlineQueue,
    bool? isOfflineModeDetected,
    int? activeInspectionPage,
    OcrEngineMode? engineMode,
    String? errorMessage,
    String? successMessage,
    PatientModel? committedPatient,
    DuplicateCheckResult? duplicateResult,
    bool? isPatientIdConflict,
    String? patientIdConflictReason,
    String? activeArchiveItemId,
    bool clearActiveArchiveItem = false,
    String? reviewingPatientUuid,
    String? reviewingVisitId,
    bool clearReviewContext = false,
    bool clearPatientIdConflict = false,
    bool clearPage1 = false,
    bool clearPage2 = false,
    bool clearPage1Scan = false,
    bool clearPage2Scan = false,
    bool clearPage1Image = false,
    bool clearPage2Image = false,
    bool clearScanResult = false,
    bool? autoQueueDualPage,
    bool? isQueueSyncing,
    bool? isBulkSyncPauseRequested,
    String? bulkSyncStatusMessage,
    bool clearBulkSyncStatus = false,
    String? pendingOfflinePreCheckWarning,
    bool clearOfflinePreCheckWarning = false,
    Set<String>? syncingQueueItemIds,
    int? bulkSyncCompletedCount,
    int? bulkSyncTotalCount,
  }) {
    return OcrScanState(
      isProcessing: isProcessing ?? this.isProcessing,
      processingStep: clearProcessingStep ? null : (processingStep ?? ((isProcessing == false) ? null : this.processingStep)),
      isSaving: isSaving ?? this.isSaving,
      page1Scan: (clearPage1 || clearPage1Scan) ? null : (page1Scan ?? this.page1Scan),
      page2Scan: (clearPage2 || clearPage2Scan) ? null : (page2Scan ?? this.page2Scan),
      scanResult: clearScanResult ? null : (scanResult ?? this.scanResult),
      page1ImageBytes: (clearPage1 || clearPage1Image) ? null : (page1ImageBytes ?? this.page1ImageBytes),
      page1ImagePath: (clearPage1 || clearPage1Image) ? null : (page1ImagePath ?? this.page1ImagePath),
      page2ImageBytes: (clearPage2 || clearPage2Image) ? null : (page2ImageBytes ?? this.page2ImageBytes),
      page2ImagePath: (clearPage2 || clearPage2Image) ? null : (page2ImagePath ?? this.page2ImagePath),
      offlineQueue: offlineQueue ?? this.offlineQueue,
      isOfflineModeDetected: isOfflineModeDetected ?? this.isOfflineModeDetected,
      activeInspectionPage: activeInspectionPage ?? this.activeInspectionPage,
      engineMode: engineMode ?? this.engineMode,
      errorMessage: errorMessage,
      successMessage: successMessage,
      committedPatient: committedPatient ?? this.committedPatient,
      duplicateResult: duplicateResult ?? this.duplicateResult,
      isPatientIdConflict: clearPatientIdConflict ? false : (isPatientIdConflict ?? this.isPatientIdConflict),
      patientIdConflictReason: clearPatientIdConflict ? null : (patientIdConflictReason ?? this.patientIdConflictReason),
      activeArchiveItemId: (clearReviewContext || clearActiveArchiveItem)
          ? null
          : (activeArchiveItemId ?? this.activeArchiveItemId),
      reviewingPatientUuid: clearReviewContext ? null : (reviewingPatientUuid ?? this.reviewingPatientUuid),
      reviewingVisitId: clearReviewContext ? null : (reviewingVisitId ?? this.reviewingVisitId),
      autoQueueDualPage: autoQueueDualPage ?? this.autoQueueDualPage,
      isQueueSyncing: isQueueSyncing ?? this.isQueueSyncing,
      isBulkSyncPauseRequested: isBulkSyncPauseRequested ?? this.isBulkSyncPauseRequested,
      bulkSyncStatusMessage: clearBulkSyncStatus
          ? null
          : (bulkSyncStatusMessage ?? this.bulkSyncStatusMessage),
      pendingOfflinePreCheckWarning: clearOfflinePreCheckWarning
          ? null
          : (pendingOfflinePreCheckWarning ?? this.pendingOfflinePreCheckWarning),
      syncingQueueItemIds: syncingQueueItemIds ?? this.syncingQueueItemIds,
      bulkSyncCompletedCount: bulkSyncCompletedCount ?? this.bulkSyncCompletedCount,
      bulkSyncTotalCount: bulkSyncTotalCount ?? this.bulkSyncTotalCount,
    );
  }
}

class OcrScanViewModel extends StateNotifier<OcrScanState> {
  final IOcrRepository _repository;
  final IPatientRepository _patientRepository;
  final DocumentCaptureService _captureService;
  String? _scopedCampId;
  bool _bulkSyncCancelRequested = false;

  OcrScanViewModel({
    IOcrRepository? repository,
    IPatientRepository? patientRepository,
    DocumentCaptureService? captureService,
  })  : _repository = repository ?? OcrRepository(),
        _patientRepository = patientRepository ?? PatientRepository(),
        _captureService = captureService ?? DocumentCaptureService(),
        super(OcrScanState(engineMode: _loadInitialEngineMode())) {
    loadOfflineQueue();
  }

  static OcrEngineMode _loadInitialEngineMode() {
    return OcrEngineMode.onlineGemini;
  }

  Future<void> setEngineMode(OcrEngineMode mode) async {
    state = state.copyWith(engineMode: OcrEngineMode.onlineGemini);
  }

  /// Loads metadata-only offline scan queue when supported by [_repository]
  /// (handles 1,000+ scans in < 2 MB RAM), falling back to full load for legacy fakes.
  Future<List<OfflineScanQueueItem>> _fetchQueueSnapshot({String? campId}) async {
    final repo = _repository;
    if (repo is IScalableOfflineScanRepository) {
      return (repo as IScalableOfflineScanRepository).getOfflineScanQueueMetadata(
        campId: campId,
      );
    }
    return repo.getOfflineScanQueue(campId: campId);
  }

  /// Lazily loads raw Page 1 / Page 2 image bytes for a single queue/archive item
  /// on demand (from persistent disk file on Android/Desktop, or SQLite Base64 on Web/legacy).
  Future<({Uint8List? page1, Uint8List? page2})> loadItemPhotos(
    OfflineScanQueueItem item,
  ) async {
    final inlineP1 = item.page1Bytes;
    final inlineP2 = item.page2Bytes;
    if ((inlineP1 != null && inlineP1.isNotEmpty) ||
        (inlineP2 != null && inlineP2.isNotEmpty)) {
      if ((!item.hasPage1 || (inlineP1 != null && inlineP1.isNotEmpty)) &&
          (!item.hasPage2 || (inlineP2 != null && inlineP2.isNotEmpty))) {
        return (page1: inlineP1, page2: inlineP2);
      }
    }
    final repo = _repository;
    if (repo is IScalableOfflineScanRepository) {
      return (repo as IScalableOfflineScanRepository).loadOfflineScanPhotos(item);
    }
    return (page1: inlineP1, page2: inlineP2);
  }

  /// Requests a clean pause of an in-progress bulk offline sync after active item(s) finish.
  void pauseBulkSync() {
    if (!state.isQueueSyncing) return;
    _bulkSyncCancelRequested = true;
    state = state.copyWith(
      isBulkSyncPauseRequested: true,
      bulkSyncStatusMessage: 'Pausing after current form(s) finish — progress is saved.',
      errorMessage: state.errorMessage,
      successMessage: state.successMessage,
    );
  }

  void clearOfflinePreCheckWarning() {
    if (state.pendingOfflinePreCheckWarning == null) return;
    state = state.copyWith(
      clearOfflinePreCheckWarning: true,
      errorMessage: state.errorMessage,
      successMessage: state.successMessage,
    );
  }

  /// Loads queued offline scans from SQLite (scoped to [campId] when supplied).
  /// Also recovers any abandoned `processing` rows from prior interruptions.
  Future<void> loadOfflineQueue({String? campId}) async {
    if (campId != null) {
      _scopedCampId = campId.isEmpty ? null : campId;
    }
    try {
      final repo = _repository;
      if (repo is IScalableOfflineScanRepository && !state.isQueueSyncing) {
        await (repo as IScalableOfflineScanRepository).resetStuckProcessingScans(
          campId: _scopedCampId,
        );
      }
      final items = await _fetchQueueSnapshot(campId: _scopedCampId);
      if (!mounted) return;
      state = state.copyWith(offlineQueue: items);
    } catch (_) {}
  }

  /// Toggles automatic background queueing once both Page 1 and Page 2 are captured.
  void setAutoQueueDualPage(bool enabled) {
    state = state.copyWith(
      autoQueueDualPage: enabled,
      errorMessage: state.errorMessage,
      successMessage: state.successMessage,
    );
  }

  /// Saves currently captured/picked Page 1 and/or Page 2 images to local SQLite offline queue
  /// in the background while immediately freeing Slot 1 & Slot 2 for the next form.
  Future<OfflineScanQueueItem?> saveCurrentScanOffline({
    required String campId,
    required String campCode,
    required String userId,
    required String userName,
    required String userRole,
    required String deviceId,
    String? patientTokenHint,
    String? patientIdHint,
    String? intakeDateHint,
    String? examiningNurseHint,
    String? examiningDoctorHint,
  }) async {
    if (!state.hasAnyCapturedImage) {
      state = state.copyWith(errorMessage: 'Please capture or select at least one Yellow Form image first.');
      return null;
    }
    final p1Bytes = state.page1ImageBytes;
    final p1Path = state.page1ImagePath ?? state.page1Scan?.imagePath;
    final p2Bytes = state.page2ImageBytes;
    final p2Path = state.page2ImagePath ?? state.page2Scan?.imagePath;
    final repairingId =
        state.isRepairingOfflineQueueItem ? state.activeArchiveItemId : null;

    // Immediately clear capture slots so the operator can scan the next patient form with zero delay
    state = OcrScanState(
      offlineQueue: state.offlineQueue,
      autoQueueDualPage: state.autoQueueDualPage,
      isQueueSyncing: state.isQueueSyncing,
      syncingQueueItemIds: state.syncingQueueItemIds,
      bulkSyncCompletedCount: state.bulkSyncCompletedCount,
      bulkSyncTotalCount: state.bulkSyncTotalCount,
      successMessage: repairingId != null
          ? 'Updating conflicted queued scan in-place…'
          : 'Saving Yellow Form scan to local queue in background — slots ready for next form!',
    );

    if (repairingId != null) {
      try {
        final updated = await _repository.updateOfflineScanQueueItemPhotos(
          id: repairingId,
          page1Bytes: p1Bytes,
          page1Path: p1Path,
          page2Bytes: p2Bytes,
          page2Path: p2Path,
          patientTokenHint: patientTokenHint ?? patientIdHint,
          intakeDateHint: intakeDateHint,
        );
        final updatedQueue = await _fetchQueueSnapshot(campId: _scopedCampId ?? campId);
        if (!mounted) return updated;
        if (updated == null) {
          state = state.copyWith(
            offlineQueue: updatedQueue,
            errorMessage:
                'The conflicted queued scan no longer exists (it may have been deleted). Please capture the form again.',
          );
          return null;
        }
        state = state.copyWith(
          offlineQueue: updatedQueue,
          errorMessage: null,
          successMessage:
              'Conflicted scan updated in-place & reset to Pending — ready to sync below.',
        );
        return updated;
      } catch (e) {
        if (!mounted) return null;
        state = state.copyWith(
          isSaving: false,
          errorMessage: 'Failed to update conflicted queued scan: $e',
        );
        return null;
      }
    }

    try {
      final item = await _repository.enqueueOfflineScan(
        campId: campId,
        campCode: campCode,
        page1Bytes: p1Bytes,
        page1Path: p1Path,
        page2Bytes: p2Bytes,
        page2Path: p2Path,
        patientTokenHint: patientTokenHint ?? patientIdHint,
        intakeDateHint: intakeDateHint,
        examiningNurseHint: examiningNurseHint,
        examiningDoctorHint: examiningDoctorHint,
        userId: userId,
        userName: userName,
        userRole: userRole,
        deviceId: deviceId,
      );
      final updatedQueue = await _fetchQueueSnapshot(campId: _scopedCampId ?? campId);
      if (!mounted) return item;
      state = state.copyWith(
        offlineQueue: updatedQueue,
        errorMessage: null,
        successMessage: 'Yellow Form queued locally! Sync anytime in bulk or one-by-one below.',
      );
      return item;
    } catch (e) {
      if (!mounted) return null;
      state = state.copyWith(
        isSaving: false,
        errorMessage: 'Failed to save offline scan locally: $e',
      );
      return null;
    }
  }

  /// Deletes a queued offline scan item from SQLite
  Future<void> deleteOfflineQueueItem(String id) async {
    try {
      await _repository.deleteOfflineScanQueueItem(id);
      if (mounted && state.activeArchiveItemId == id && !state.hasScanResult) {
        // The operator was repairing this queued scan — exit repair mode cleanly
        resetScan();
      }
      await loadOfflineQueue();
    } catch (_) {}
  }

  /// Swaps Page 1 (Front) and Page 2 (Back) images/scans currently staged in capture slots.
  void swapCapturedPages() {
    if (!state.hasAnyCapturedImage && !state.hasPage1 && !state.hasPage2) return;
    final nextP1Bytes = state.page2ImageBytes;
    final nextP1Path = state.page2ImagePath;
    final nextP2Bytes = state.page1ImageBytes;
    final nextP2Path = state.page1ImagePath;
    final nextP1Scan = state.page2Scan?.copyWith(pageNumber: 1, detectedPage: 1);
    final nextP2Scan = state.page1Scan?.copyWith(pageNumber: 2, detectedPage: 2);
    final nextMerged = (nextP1Scan != null && nextP2Scan != null)
        ? OcrScanResultModel.merge(nextP1Scan, nextP2Scan)
        : (nextP1Scan ?? nextP2Scan);

    state = OcrScanState(
      page1Scan: nextP1Scan,
      page2Scan: nextP2Scan,
      scanResult: state.hasScanResult ? nextMerged : null,
      page1ImageBytes: nextP1Bytes,
      page1ImagePath: nextP1Path,
      page2ImageBytes: nextP2Bytes,
      page2ImagePath: nextP2Path,
      offlineQueue: state.offlineQueue,
      engineMode: state.engineMode,
      autoQueueDualPage: state.autoQueueDualPage,
      isQueueSyncing: state.isQueueSyncing,
      syncingQueueItemIds: state.syncingQueueItemIds,
      bulkSyncCompletedCount: state.bulkSyncCompletedCount,
      bulkSyncTotalCount: state.bulkSyncTotalCount,
      activeArchiveItemId: state.activeArchiveItemId,
      reviewingPatientUuid: state.reviewingPatientUuid,
      reviewingVisitId: state.reviewingVisitId,
      successMessage: 'Swapped Page 1 (Front) ↔ Page 2 (Back).',
    );
  }

  /// Swaps Page 1 and Page 2 photos stored inside an offline queue item.
  Future<void> swapQueuedItemPages(String id) async {
    try {
      await _repository.swapOfflineQueueItemPages(id);
      if (state.activeArchiveItemId == id && !state.hasScanResult) {
        swapCapturedPages();
      }
      final updatedQueue =
          await _fetchQueueSnapshot(campId: _scopedCampId);
      if (!mounted) return;
      state = state.copyWith(
        offlineQueue: updatedQueue,
        errorMessage: null,
        successMessage: 'Swapped Page 1 ↔ Page 2 on queued scan.',
      );
    } catch (e) {
      if (!mounted) return;
      state = state.copyWith(errorMessage: 'Failed to swap queued pages: $e');
    }
  }

  /// Granularly deletes Page 1, Page 2, or all stored Yellow Form photos for a scan
  /// without deleting the committed patient or clinical visit record.
  Future<void> deleteScanPhoto(String id, {int? pageNumber}) async {
    try {
      await _repository.deleteScanPhoto(id, pageNumber: pageNumber);
      final updatedQueue = await _fetchQueueSnapshot(campId: _scopedCampId);
      if (!mounted) return;
      if (state.activeArchiveItemId == id) {
        if (pageNumber == 1) {
          final remainingP2Path = state.page2ImagePath ?? state.scanResult?.page2ImagePath;
          state = state.copyWith(
            offlineQueue: updatedQueue,
            clearPage1Image: true,
            page1Scan: state.page1Scan?.copyWith(clearImagePath: true, clearPage1ImagePath: true),
            scanResult: state.scanResult?.copyWith(
              clearPage1ImagePath: true,
              imagePath: remainingP2Path,
              clearImagePath: remainingP2Path == null || remainingP2Path.isEmpty,
            ),
            activeInspectionPage: state.hasPage2Image ? 2 : 1,
            successMessage:
                'Page 1 photo deleted. The patient & visit record remains intact.',
          );
          return;
        } else if (pageNumber == 2) {
          final remainingP1Path = state.page1ImagePath ?? state.scanResult?.page1ImagePath;
          state = state.copyWith(
            offlineQueue: updatedQueue,
            clearPage2Image: true,
            page2Scan: state.page2Scan?.copyWith(clearImagePath: true, clearPage2ImagePath: true),
            scanResult: state.scanResult?.copyWith(
              clearPage2ImagePath: true,
              imagePath: remainingP1Path,
              clearImagePath: remainingP1Path == null || remainingP1Path.isEmpty,
            ),
            activeInspectionPage: state.hasPage1Image ? 1 : 2,
            successMessage:
                'Page 2 photo deleted. The patient & visit record remains intact.',
          );
          return;
        } else {
          state = state.copyWith(
            offlineQueue: updatedQueue,
            clearPage1Image: true,
            clearPage2Image: true,
            clearActiveArchiveItem: true,
            page1Scan: state.page1Scan?.copyWith(clearImagePath: true, clearPage1ImagePath: true),
            page2Scan: state.page2Scan?.copyWith(clearImagePath: true, clearPage2ImagePath: true),
            scanResult: state.scanResult?.copyWith(
              clearImagePath: true,
              clearPage1ImagePath: true,
              clearPage2ImagePath: true,
            ),
            successMessage:
                'All stored scan photos deleted. The patient & visit record remains intact.',
          );
          return;
        }
      }
      state = state.copyWith(
        offlineQueue: updatedQueue,
        successMessage: pageNumber != null
            ? 'Page $pageNumber photo deleted. The committed patient record remains intact.'
            : 'Scanned form photo(s) deleted. The committed patient record remains intact.',
      );
    } catch (_) {}
  }

  /// Deletes all completed Yellow Form scan photos in the archive for the scoped
  /// camp without deleting pending offline scans or committed patient/visit records.
  Future<int> deleteAllScanPhotos({String? campId}) async {
    try {
      final targetCampId = campId ?? _scopedCampId;
      final deletedCount = await _repository.deleteAllScanPhotos(campId: targetCampId);
      final updatedQueue = await _fetchQueueSnapshot(campId: _scopedCampId);
      if (!mounted) return deletedCount;
      final activeItemRemoved = state.activeArchiveItemId != null &&
          !updatedQueue.any((i) => i.id == state.activeArchiveItemId);
      state = state.copyWith(
        offlineQueue: updatedQueue,
        clearPage1Image: activeItemRemoved,
        clearPage2Image: activeItemRemoved,
        clearActiveArchiveItem: activeItemRemoved,
        page1Scan: activeItemRemoved
            ? state.page1Scan?.copyWith(clearImagePath: true, clearPage1ImagePath: true)
            : null,
        page2Scan: activeItemRemoved
            ? state.page2Scan?.copyWith(clearImagePath: true, clearPage2ImagePath: true)
            : null,
        scanResult: activeItemRemoved
            ? state.scanResult?.copyWith(
                clearImagePath: true,
                clearPage1ImagePath: true,
                clearPage2ImagePath: true,
              )
            : null,
        successMessage: deletedCount > 0
            ? 'Deleted stored scan photos for $deletedCount record(s). Committed patient & visit records remain intact.'
            : 'No stored scan photos to delete.',
      );
      return deletedCount;
    } catch (_) {
      return 0;
    }
  }

  /// Opens an already-committed or archived Yellow Form scan (Page 1 & Page 2 photos +
  /// live SQLite patient/visit fields overlaid onto cached extracted fields) in split-screen
  /// mode so interim edits made in Registration or Clinical Assessment are never overwritten.
  Future<bool> openArchivedScanForReview(OfflineScanQueueItem item) async {
    final photos = await loadItemPhotos(item);
    final p1Bytes = photos.page1;
    final p2Bytes = photos.page2;
    final cachedResult = item.parsedExtractedResult;

    if (cachedResult != null) {
      String? resolvedPatientUuid = item.committedPatientUuid;
      String? resolvedVisitId = item.committedVisitId;
      PatientModel? livePatient;
      ClinicalVisitModel? liveVisit;

      if (DatabaseService().hasOpenDatabase) {
        try {
          final lookupToken = (item.committedPatientId ?? item.patientIdHint ?? '').trim();
          if (lookupToken.isNotEmpty) {
            livePatient = await _patientRepository.getPatientByPatientId(lookupToken);
          }
          if (livePatient == null && resolvedPatientUuid != null && resolvedPatientUuid.isNotEmpty) {
            final campPatients = await _patientRepository.getPatientsByCamp(item.campId);
            livePatient = campPatients.where((p) => p.id == resolvedPatientUuid).firstOrNull;
          }
          if (livePatient != null) {
            resolvedPatientUuid = livePatient.id;
            final allVisits = await _patientRepository.getClinicalVisits(
              livePatient.patientId,
              patientUuid: livePatient.id,
            );
            if (resolvedVisitId != null && resolvedVisitId.isNotEmpty) {
              liveVisit = allVisits.where((v) => v.id == resolvedVisitId).firstOrNull;
            }
            liveVisit ??= allVisits.where((v) => !v.isFollowUp).firstOrNull;
            resolvedVisitId ??= liveVisit?.id;
          } else if (resolvedVisitId == null || resolvedVisitId.isEmpty) {
            final initialVisit = await _patientRepository.getInitialClinicalVisit(
              lookupToken,
              patientUuid: resolvedPatientUuid,
            );
            liveVisit = initialVisit;
            resolvedVisitId = initialVisit?.id;
          }
        } catch (_) {}
      }

      // Overlay live SQLite patient & visit state onto cachedResult so Review & Correction
      // reflects any edits made since the original OCR scan (avoiding stale snapshot overwrites).
      OcrScanResultModel hydrated = cachedResult;
      String? bsDateStr(DateTime? dt) {
        if (dt == null) return null;
        final np = NepaliDateHelper.toNepali(dt);
        return '${np.year}-${np.month.toString().padLeft(2, '0')}-${np.day.toString().padLeft(2, '0')}';
      }

      if (livePatient != null) {
        final liveDemo = Map<String, dynamic>.from(hydrated.demographics);
        liveDemo['patientId'] = livePatient.patientId;
        liveDemo['patientTokenId'] = livePatient.patientId;
        liveDemo['firstName'] = livePatient.firstName;
        liveDemo['surname'] = livePatient.surname;
        liveDemo['age'] = livePatient.age > 0 ? livePatient.age : null;
        liveDemo['maritalStatus'] = livePatient.maritalStatus.isNotEmpty ? livePatient.maritalStatus : null;
        liveDemo['maritalAge'] = livePatient.maritalAge;
        liveDemo['relativeName'] = livePatient.spouseOrFatherName ?? '';
        liveDemo['relativeSurname'] = '';
        liveDemo['relativeType'] = livePatient.relationshipType;
        liveDemo['mobile'] = livePatient.mobile;
        liveDemo['contactPerson'] = livePatient.contactPerson ?? '';
        liveDemo['contactMobile'] = livePatient.contactMobile ?? '';
        liveDemo['province'] = livePatient.province;
        liveDemo['district'] = livePatient.district;
        liveDemo['municipality'] = livePatient.municipality;
        liveDemo['ward'] = livePatient.ward;
        liveDemo['reasonsForVisit'] = List<String>.from(livePatient.reasonsForVisit);
        liveDemo['consentTreatment'] = livePatient.consentTreatment;
        liveDemo['consentStoreMedicalInfo'] = livePatient.consentStoreMedicalInfo;
        final liveIntakeBs = bsDateStr(livePatient.intakeDate);
        if (liveIntakeBs != null) {
          liveDemo['intakeDate'] = liveIntakeBs;
          liveDemo['date'] = liveIntakeBs;
        }
        hydrated = hydrated.copyWith(
          demographics: liveDemo,
          intakeDate: liveIntakeBs ?? hydrated.intakeDate,
          treatmentLevel: livePatient.treatmentLevel,
          clearTreatmentLevel: livePatient.treatmentLevel == null,
        );
      }

      if (liveVisit != null) {
        final liveObs = Map<String, dynamic>.from(hydrated.obstetrics);
        liveObs['deliveries'] = liveVisit.deliveries;
        liveObs['livingChildren'] = liveVisit.livingChildren;
        liveObs['abortions'] = liveVisit.abortions;
        final rawComplaints = liveVisit.anamnesisComplaints['clinicalComplaints'];
        liveObs['clinicalComplaints'] = rawComplaints is List
            ? rawComplaints.map((e) => e.toString()).toList()
            : <String>[];
        final detailsCopy = Map<String, dynamic>.from(liveVisit.anamnesisComplaints)
          ..remove('clinicalComplaints')
          ..remove('complaintsDuration');
        liveObs['complaintDetails'] = detailsCopy;
        liveObs['complaintsDuration'] = liveVisit.anamnesisComplaints['complaintsDuration'];

        final liveVitals = Map<String, dynamic>.from(hydrated.vitals);
        liveVitals['systolicBp'] = liveVisit.systolicBp;
        liveVitals['diastolicBp'] = liveVisit.diastolicBp;
        liveVitals['pulseRate'] = liveVisit.pulse;
        liveVitals['pulse'] = liveVisit.pulse;
        liveVitals['spo2'] = liveVisit.spo2;
        liveVitals['bloodGlucose'] = liveVisit.glucose;
        liveVitals['glucose'] = liveVisit.glucose;
        liveVitals['urineTest'] = liveVisit.urineTest;
        liveVitals['pregnancyTest'] = liveVisit.pregnancyTest;
        final ecgRaw = liveVisit.ecgNotes?.trim() ?? '';
        if (ecgRaw.isNotEmpty) {
          final lowEcg = ecgRaw.toLowerCase();
          if (lowEcg.startsWith('abnormal')) {
            liveVitals['ecg'] = 'Abnormal';
          } else if (lowEcg.startsWith('not done')) {
            liveVitals['ecg'] = 'Not Done';
          } else if (lowEcg.startsWith('normal sinus') || lowEcg == 'normal') {
            liveVitals['ecg'] = 'Normal Sinus';
          } else {
            liveVitals['ecg'] = null;
          }
          final strippedNote = ecgRaw.replaceFirst(
            RegExp(r'^(?:Normal Sinus|Abnormal|Not Done)\s*:?\s*', caseSensitive: false),
            '',
          ).trim();
          liveVitals['ecgNotes'] = strippedNote;
        } else {
          liveVitals['ecg'] = null;
          liveVitals['ecgNotes'] = '';
        }

        final livePop = Map<String, dynamic>.from(hydrated.popStaging);
        livePop['uterusInside'] = liveVisit.uterusInside;
        livePop['pelvicFloorTone'] = liveVisit.pelvicFloorTone;
        livePop['vulvaRemarks'] = liveVisit.vulvaRemarks;
        livePop['vaginaRemarks'] = liveVisit.vaginaRemarks;
        livePop['cervixRemarks'] = liveVisit.cervixRemarks;
        livePop['uterusRemarks'] = liveVisit.uterusRemarks;
        livePop['anteriorStage'] = liveVisit.popAnteriorStage;
        livePop['middleStage'] = liveVisit.popMiddleStage;
        livePop['posteriorStage'] = liveVisit.popPosteriorStage;
        livePop['highestPopStage'] = liveVisit.highestPopStage;
        livePop['highestStage'] = liveVisit.highestPopStage;
        livePop['stage'] = liveVisit.highestPopStage;
        final parsedPessarySize = int.tryParse(
          (liveVisit.pessarySize ?? '').replaceAll(RegExp(r'[^0-9]'), ''),
        );
        final hasPessary = (liveVisit.pessaryType?.trim().isNotEmpty ?? false) || parsedPessarySize != null;
        livePop['ringPessary'] = hasPessary;
        livePop['pessaryType'] = liveVisit.pessaryType;
        livePop['ringPessarySize'] = parsedPessarySize;
        livePop['surgeryDone'] = false;
        livePop['surgeryType'] = null;

        final allMeds = ClinicalConstants.combineUniqueMedications(
          liveVisit.medications,
          liveVisit.customMedication,
        );
        final liveAnamBs = bsDateStr(liveVisit.anamnesisDate);
        final liveDemo = Map<String, dynamic>.from(hydrated.demographics);
        if (liveAnamBs != null) {
          liveDemo['anamnesisDate'] = liveAnamBs;
        } else {
          liveDemo.remove('anamnesisDate');
        }

        hydrated = hydrated.copyWith(
          demographics: liveDemo,
          obstetrics: liveObs,
          vitals: liveVitals,
          popStaging: livePop,
          diagnoses: List<String>.from(liveVisit.diagnoses),
          counseling: List<String>.from(liveVisit.counseling),
          medications: allMeds,
          ringPessary: hasPessary,
          pessaryType: liveVisit.pessaryType,
          clearPessaryType: liveVisit.pessaryType == null,
          ringPessarySize: parsedPessarySize,
          clearRingPessarySize: parsedPessarySize == null,
          surgeryDone: false,
          surgeryType: null,
          clearSurgeryType: true,
          surgicalReferral: liveVisit.surgicalReferral,
          clearSurgicalReferral: liveVisit.surgicalReferral == null,
          followUpNeeded: liveVisit.followUpNeeded,
          followUpDestination: liveVisit.followUpDestination,
          clearFollowUpDestination: liveVisit.followUpDestination == null,
          clinicalNotes: liveVisit.outtakeNotes,
          clearClinicalNotes: liveVisit.outtakeNotes == null,
          examiningDoctor: liveVisit.primaryDoctorName,
          clearExaminingDoctor: liveVisit.primaryDoctorName == null,
          attendingDoctors: List<String>.from(liveVisit.attendingDoctorNames),
          examiningNurse: liveVisit.primaryNurseName,
          clearExaminingNurse: liveVisit.primaryNurseName == null,
          attendingNurses: List<String>.from(liveVisit.attendingNurseNames),
          anamnesisDate: liveAnamBs,
          clearAnamnesisDate: liveAnamBs == null,
          examDate: bsDateStr(liveVisit.examDate),
          clearExamDate: liveVisit.examDate == null,
          labTestDate: bsDateStr(liveVisit.labTestDate),
          clearLabTestDate: liveVisit.labTestDate == null,
          conclusionDate: bsDateStr(liveVisit.conclusionDate),
          clearConclusionDate: liveVisit.conclusionDate == null,
          treatmentDate: bsDateStr(liveVisit.treatmentDate),
          clearTreatmentDate: liveVisit.treatmentDate == null,
          outtakeDate: bsDateStr(liveVisit.outtakeDate),
          clearOuttakeDate: liveVisit.outtakeDate == null,
          treatmentLevel: liveVisit.treatmentLevel ?? hydrated.treatmentLevel,
        );
      }

      if (!mounted) return true;
      state = state.copyWith(
        isProcessing: false,
        isOfflineModeDetected: false,
        page1ImageBytes: p1Bytes,
        page1ImagePath: item.page1ImagePath,
        page2ImageBytes: p2Bytes,
        page2ImagePath: item.page2ImagePath,
        clearPage1Image: p1Bytes == null || p1Bytes.isEmpty,
        clearPage2Image: p2Bytes == null || p2Bytes.isEmpty,
        page1Scan: item.hasPage1 ? hydrated : null,
        page2Scan: item.hasPage2 ? hydrated : null,
        clearPage1: !item.hasPage1,
        clearPage2: !item.hasPage2,
        scanResult: hydrated,
        activeInspectionPage: item.hasPage1 ? 1 : 2,
        activeArchiveItemId: item.id,
        reviewingPatientUuid: resolvedPatientUuid,
        reviewingVisitId: resolvedVisitId,
        duplicateResult: const DuplicateCheckResult.none(),
        clearPatientIdConflict: true,
        errorMessage: null,
        successMessage:
            'Loaded stored Yellow Form scan for review & correction. Saving will update the existing patient record.',
      );
      if (DatabaseService().hasOpenDatabase) {
        try {
          await validateExtractedScan(campId: item.campId, campCode: item.campCode);
        } catch (_) {}
      }
      return true;
    }

    return processSingleOfflineQueueItem(item);
  }

  /// Loads a queued offline scan into the preview/verification slots and attempts Gemini Cloud OCR
  Future<bool> processSingleOfflineQueueItem(OfflineScanQueueItem item) async {
    final initialPhotos = await loadItemPhotos(item);
    final Uint8List? p1Bytes = initialPhotos.page1;
    final Uint8List? p2Bytes = initialPhotos.page2;

    if (item.isPhotoVerificationConflict) {
      // Photo-level conflict (duplicate / mismatched / non-Yellow-Form / blank page):
      // OCR already proved this photo pair is wrong, so skip Gemini entirely (0 API
      // calls, works offline) and load both stored photos into the capture slots
      // for in-place repair of THIS queue row.
      List<OfflineScanQueueItem> latestQueue = state.offlineQueue;
      if (!latestQueue.any((q) => q.id == item.id)) {
        try {
          latestQueue = await _fetchQueueSnapshot(campId: _scopedCampId);
        } catch (_) {}
      }
      if (!mounted) return false;
      final effectiveQueue = latestQueue.any((q) => q.id == item.id)
          ? latestQueue
          : <OfflineScanQueueItem>[item, ...latestQueue];
      final hasP1 = p1Bytes != null && p1Bytes.isNotEmpty;
      final hasP2 = p2Bytes != null && p2Bytes.isNotEmpty;
      state = OcrScanState(
        isProcessing: false,
        isOfflineModeDetected: false,
        offlineQueue: effectiveQueue,
        engineMode: state.engineMode,
        autoQueueDualPage: state.autoQueueDualPage,
        isQueueSyncing: state.isQueueSyncing,
        isBulkSyncPauseRequested: state.isBulkSyncPauseRequested,
        bulkSyncStatusMessage: state.bulkSyncStatusMessage,
        syncingQueueItemIds: state.syncingQueueItemIds,
        bulkSyncCompletedCount: state.bulkSyncCompletedCount,
        bulkSyncTotalCount: state.bulkSyncTotalCount,
        page1ImageBytes: hasP1 ? p1Bytes : null,
        page1ImagePath: item.page1ImagePath,
        page2ImageBytes: hasP2 ? p2Bytes : null,
        page2ImagePath: item.page2ImagePath,
        activeInspectionPage: hasP1 ? 1 : (hasP2 ? 2 : 1),
        activeArchiveItemId: item.id,
        errorMessage: item.errorMessage ??
            'Verification conflict — replace the wrong page photo, then update the queued scan.',
      );
      return false;
    }

    state = OcrScanState(
      isProcessing: true,
      processingStep: 'Processing queued offline scan...',
      offlineQueue: state.offlineQueue,
      engineMode: state.engineMode,
      autoQueueDualPage: state.autoQueueDualPage,
      isQueueSyncing: state.isQueueSyncing,
      isBulkSyncPauseRequested: state.isBulkSyncPauseRequested,
      bulkSyncStatusMessage: state.bulkSyncStatusMessage,
      syncingQueueItemIds: state.syncingQueueItemIds,
      bulkSyncCompletedCount: state.bulkSyncCompletedCount,
      bulkSyncTotalCount: state.bulkSyncTotalCount,
      page1ImageBytes: (p1Bytes != null && p1Bytes.isNotEmpty) ? p1Bytes : null,
      page1ImagePath: item.page1ImagePath,
      page2ImageBytes: (p2Bytes != null && p2Bytes.isNotEmpty) ? p2Bytes : null,
      page2ImagePath: item.page2ImagePath,
      activeArchiveItemId: item.id,
      reviewingPatientUuid: item.committedPatientUuid,
      reviewingVisitId: item.committedVisitId,
    );
    try {
      final extracted = await _repository.extractQueuedOfflineItem(item);
      final updatedQueue = await _fetchQueueSnapshot(campId: _scopedCampId);
      if (!mounted) return true;
      OfflineScanQueueItem? refreshed;
      for (final q in updatedQueue) {
        if (q.id == item.id) {
          refreshed = q;
          break;
        }
      }
      final latestItem = refreshed ?? item;
      final latestPhotos = await loadItemPhotos(latestItem);
      final latestP1Bytes = latestPhotos.page1 ?? p1Bytes;
      final latestP2Bytes = latestPhotos.page2 ?? p2Bytes;
      final resolvedExtracted = OcrRepository.applyOfflineScanDateFallback(
        extracted,
        latestItem.createdAt,
      );
      state = state.copyWith(
        isProcessing: false,
        isOfflineModeDetected: false,
        offlineQueue: updatedQueue,
        page1ImageBytes: latestP1Bytes,
        page1ImagePath: latestItem.page1ImagePath,
        page2ImageBytes: latestP2Bytes,
        page2ImagePath: latestItem.page2ImagePath,
        clearPage1Image: latestP1Bytes == null || latestP1Bytes.isEmpty,
        clearPage2Image: latestP2Bytes == null || latestP2Bytes.isEmpty,
        page1Scan: latestItem.hasPage1 ? resolvedExtracted : null,
        page2Scan: latestItem.hasPage2 ? resolvedExtracted : null,
        clearPage1: !latestItem.hasPage1,
        clearPage2: !latestItem.hasPage2,
        scanResult: resolvedExtracted,
        activeInspectionPage: latestItem.hasPage1 ? 1 : 2,
        activeArchiveItemId: item.id,
        reviewingPatientUuid: item.committedPatientUuid,
        reviewingVisitId: item.committedVisitId,
        clearPatientIdConflict: true,
        duplicateResult: const DuplicateCheckResult.none(),
        successMessage: 'Queued offline scan extracted! Review & commit below.',
      );
      await validateExtractedScan(
        campId: item.campId,
        campCode: item.campCode,
      );
      return true;
    } on FormPageVerificationException catch (verifyErr) {
      final updatedQueue =
          await _fetchQueueSnapshot(campId: _scopedCampId);
      if (!mounted) return false;
      state = state.copyWith(
        isProcessing: false,
        isOfflineModeDetected: false,
        offlineQueue: updatedQueue,
        clearPage1Scan: true,
        clearPage2Scan: true,
        clearScanResult: true,
        page1ImageBytes: p1Bytes,
        page1ImagePath: item.page1ImagePath,
        page2ImageBytes: p2Bytes,
        page2ImagePath: item.page2ImagePath,
        activeArchiveItemId: item.id,
        errorMessage: verifyErr.message,
      );
      return false;
    } catch (e) {
      if (!mounted) return false;
      final hasServerStatus = e is GeminiOcrException && e.statusCode != null;
      state = state.copyWith(
        isProcessing: false,
        errorMessage: hasServerStatus
            ? 'Cannot process offline scan (HTTP ${e.statusCode}): ${e.message}'
            : 'Cannot process offline scan yet (check Internet connection): ${e is GeminiOcrException ? e.message : e}',
      );
      return false;
    }
  }

  /// Syncs & commits a single queued offline scan item in the background without blocking the screen.
  Future<bool> syncSingleOfflineQueueItem(
    OfflineScanQueueItem item, {
    String? defaultUserId,
    String? defaultUserName,
    String? defaultUserRole,
    String? defaultDeviceId,
  }) async {
    if (state.syncingQueueItemIds.contains(item.id)) return false;
    state = state.copyWith(
      syncingQueueItemIds: {...state.syncingQueueItemIds, item.id},
      errorMessage: null,
      successMessage: state.successMessage,
    );
    try {
      final ok = await _repository.syncSingleOfflineQueueItem(
        item,
        defaultUserId: defaultUserId,
        defaultUserName: defaultUserName,
        defaultUserRole: defaultUserRole,
        defaultDeviceId: defaultDeviceId,
      );
      final updatedQueue = await _fetchQueueSnapshot(campId: _scopedCampId);
      if (!mounted) return ok;
      final remainingIds = {...state.syncingQueueItemIds}..remove(item.id);
      OfflineScanQueueItem? refreshedItem;
      for (final q in updatedQueue) {
        if (q.id == item.id) {
          refreshedItem = q;
          break;
        }
      }
      final isConflict = refreshedItem?.isConflict == true;
      state = state.copyWith(
        syncingQueueItemIds: remainingIds,
        offlineQueue: updatedQueue,
        errorMessage: (!ok && !isConflict)
            ? (refreshedItem?.errorMessage ?? 'Could not sync scan — check Internet connection.')
            : null,
        successMessage: ok
            ? 'Queued scan digitized & committed in background!'
            : (isConflict
                ? (refreshedItem?.errorMessage ??
                    'Paused: verification conflict detected — resolve on the queued item below.')
                : state.successMessage),
      );
      return ok;
    } catch (e) {
      debugPrint('[OcrScanVM] Single scan sync failed: $e');
      if (!mounted) return false;
      final remainingIds = {...state.syncingQueueItemIds}..remove(item.id);
      state = state.copyWith(
        syncingQueueItemIds: remainingIds,
        errorMessage: SyncErrorFormatter.formatForUser(e),
      );
      return false;
    }
  }

  /// Processes and auto-commits all pending offline scans non-blockingly in the background
  /// so operators can keep capturing new forms while earlier forms digitize & sync.
  /// Supports 1,000+ scans via O(1) incremental state updates, Pause/Resume, and 429/503 backoff.
  Future<int> syncAllOfflineScans({
    String? defaultUserId,
    String? defaultUserName,
    String? defaultUserRole,
    String? defaultDeviceId,
  }) async {
    if (state.isQueueSyncing) return 0;
    _bulkSyncCancelRequested = false;
    final eligibleTotal = state.offlineQueue
        .where((i) => i.status == 'pending' || i.status == 'failed' || i.status == 'processing')
        .length;
    state = state.copyWith(
      isQueueSyncing: true,
      isBulkSyncPauseRequested: false,
      clearBulkSyncStatus: true,
      bulkSyncCompletedCount: 0,
      bulkSyncTotalCount: eligibleTotal,
      errorMessage: null,
      successMessage: null,
    );
    try {
      final repo = _repository;
      final int count;
      if (repo is IScalableOfflineScanRepository) {
        count = await (repo as IScalableOfflineScanRepository)
            .syncAndProcessAllOfflineScansResumable(
          campId: _scopedCampId,
          defaultUserId: defaultUserId,
          defaultUserName: defaultUserName,
          defaultUserRole: defaultUserRole,
          defaultDeviceId: defaultDeviceId,
          isCancelled: () => _bulkSyncCancelRequested || !mounted,
          onProgress: (completed, total, currentItemId, updatedItem, statusMessage) {
            if (!mounted) return;
            List<OfflineScanQueueItem> nextQueue = state.offlineQueue;
            if (updatedItem != null) {
              // O(1) single-item patch — never reloads 1,000+ rows from SQLite mid-sync
              final idx = nextQueue.indexWhere((q) => q.id == updatedItem.id);
              if (idx >= 0) {
                nextQueue = List<OfflineScanQueueItem>.from(nextQueue);
                nextQueue[idx] = updatedItem;
              } else {
                nextQueue = [updatedItem, ...nextQueue];
              }
            }
            final nextSyncing = Set<String>.from(state.syncingQueueItemIds);
            if (updatedItem != null || completed >= total) {
              nextSyncing.remove(currentItemId);
            } else {
              nextSyncing.add(currentItemId);
            }
            state = state.copyWith(
              isQueueSyncing: true,
              offlineQueue: nextQueue,
              bulkSyncCompletedCount: completed,
              bulkSyncTotalCount: total,
              bulkSyncStatusMessage: statusMessage,
              clearBulkSyncStatus: statusMessage == null && !state.isBulkSyncPauseRequested,
              syncingQueueItemIds: nextSyncing,
              errorMessage: state.errorMessage,
              successMessage: state.successMessage,
            );
          },
        );
      } else {
        count = await repo.syncAndProcessAllOfflineScans(
          campId: _scopedCampId,
          defaultUserId: defaultUserId,
          defaultUserName: defaultUserName,
          defaultUserRole: defaultUserRole,
          defaultDeviceId: defaultDeviceId,
          onProgress: (completed, total, currentItemId) async {
            if (!mounted) return;
            if (completed > state.bulkSyncCompletedCount) {
              final liveQueue = await _fetchQueueSnapshot(campId: _scopedCampId);
              if (!mounted) return;
              state = state.copyWith(
                isQueueSyncing: true,
                offlineQueue: liveQueue,
                bulkSyncCompletedCount: completed,
                bulkSyncTotalCount: total,
                syncingQueueItemIds: completed < total ? {currentItemId} : const <String>{},
                errorMessage: state.errorMessage,
                successMessage: state.successMessage,
              );
            } else {
              state = state.copyWith(
                isQueueSyncing: true,
                bulkSyncCompletedCount: completed,
                bulkSyncTotalCount: total,
                syncingQueueItemIds: {currentItemId},
                errorMessage: state.errorMessage,
                successMessage: state.successMessage,
              );
            }
          },
        );
      }
      final wasPaused = _bulkSyncCancelRequested;
      _bulkSyncCancelRequested = false;
      final updatedQueue = await _fetchQueueSnapshot(campId: _scopedCampId);
      if (!mounted) return count;
      final failedErrors = updatedQueue
          .where((i) => i.status == 'failed')
          .map(
            (i) => (i.errorMessage ?? '')
                .replaceFirst(RegExp(r'^OcrServiceException:\s*'), '')
                .replaceAll(' (status: null)', '')
                .trim(),
          )
          .where((s) => s.isNotEmpty)
          .toList();
      final zeroErrorMsg = (!wasPaused && count == 0 && failedErrors.isNotEmpty)
          ? 'Could not extract scans: ${failedErrors.first}'
          : null;
      state = state.copyWith(
        isQueueSyncing: false,
        isBulkSyncPauseRequested: false,
        clearBulkSyncStatus: true,
        syncingQueueItemIds: const <String>{},
        bulkSyncCompletedCount: 0,
        bulkSyncTotalCount: 0,
        isOfflineModeDetected: false,
        offlineQueue: updatedQueue,
        errorMessage: zeroErrorMsg,
        successMessage: wasPaused
            ? 'Paused bulk sync after extracting $count scan(s). Remaining scans stay queued — resume anytime.'
            : (count > 0
                ? '$count offline scan(s) extracted and committed to camp database!'
                : (zeroErrorMsg == null
                    ? 'No offline scans were processed (check Internet connection).'
                    : null)),
      );
      return count;
    } catch (e) {
      debugPrint('[OcrScanVM] Offline scan sync failed: $e');
      _bulkSyncCancelRequested = false;
      if (!mounted) return 0;
      state = state.copyWith(
        isQueueSyncing: false,
        isBulkSyncPauseRequested: false,
        clearBulkSyncStatus: true,
        syncingQueueItemIds: const <String>{},
        bulkSyncCompletedCount: 0,
        bulkSyncTotalCount: 0,
        errorMessage: SyncErrorFormatter.formatForUser(e),
      );
      return 0;
    }
  }

  /// Loads a high-fidelity sample Yellow Form (Front page, Back page, or Full form)
  Future<void> loadSample(String sampleType) async {
    state = state.copyWith(isProcessing: true, errorMessage: null, successMessage: null);
    try {
      if (sampleType == 'page1') {
        final text = _captureService.getSampleFormText('page1');
        final res = await _repository.processTextScan(text, pageNumber: 1, imagePath: 'test_samples/yellow_form_sample_page1.jpg');
        if (!mounted) return;
        state = state.copyWith(
          isProcessing: false,
          page1Scan: res,
          scanResult: state.hasPage2 ? OcrScanResultModel.merge(res, state.page2Scan!) : null,
          successMessage: 'Page 1 (Demographics & Obstetric History) parsed.',
        );
        if (state.scanResult != null) {
          await validateExtractedScan();
        }
      } else if (sampleType == 'page2') {
        final text = _captureService.getSampleFormText('page2');
        final res = await _repository.processTextScan(text, pageNumber: 2, imagePath: 'test_samples/yellow_form_sample_page2.jpg');
        if (!mounted) return;
        state = state.copyWith(
          isProcessing: false,
          page2Scan: res,
          scanResult: state.hasPage1 ? OcrScanResultModel.merge(state.page1Scan!, res) : null,
          successMessage: 'Page 2 (POP Exam, Vitals & Treatment) parsed.',
        );
        if (state.scanResult != null) {
          await validateExtractedScan();
        }
      } else {
        // Full 2-page combined
        final text1 = _captureService.getSampleFormText('page1');
        final text2 = _captureService.getSampleFormText('page2');
        final res1 = await _repository.processTextScan(text1, pageNumber: 1, imagePath: 'test_samples/yellow_form_sample_page1.jpg');
        final res2 = await _repository.processTextScan(text2, pageNumber: 2, imagePath: 'test_samples/yellow_form_sample_page2.jpg');
        if (!mounted) return;
        final merged = OcrScanResultModel.merge(res1, res2);
        state = state.copyWith(
          isProcessing: false,
          page1Scan: res1,
          page2Scan: res2,
          scanResult: merged,
          successMessage: 'Complete 2-Page Yellow Form successfully digitized & merged.',
        );
        await validateExtractedScan();
      }
    } catch (e) {
      if (!mounted) return;
      state = state.copyWith(
        isProcessing: false,
        errorMessage: 'Failed to process Yellow Form sample: ${e.toString()}',
      );
    }
  }

  /// Places captured Page 1 and/or Page 2 image bytes into Slot 1 / Slot 2 immediately
  /// with zero OCR delay (works identically online and offline).
  /// When [autoQueueDualPage] is enabled and both Page 1 & Page 2 images are present
  /// (and [campId] or [_scopedCampId] is set), automatically queues the dual-page pair
  /// to local SQLite in the background and clears Slot 1 & Slot 2 for the next form.
  Future<OfflineScanQueueItem?> stageCapturedImages({
    Uint8List? page1Bytes,
    String? page1Path,
    Uint8List? page2Bytes,
    String? page2Path,
    String? campId,
    String? campCode,
    String userId = 'usr-local',
    String userName = 'Field Staff',
    String userRole = 'DATA_TAKER',
    String deviceId = 'dev-local',
  }) async {
    final hasNewP1 = (page1Bytes != null && page1Bytes.isNotEmpty) ||
        (page1Path != null && page1Path.isNotEmpty);
    final hasNewP2 = (page2Bytes != null && page2Bytes.isNotEmpty) ||
        (page2Path != null && page2Path.isNotEmpty);
    if (!hasNewP1 && !hasNewP2) return null;

    var incomingP1Bytes = page1Bytes;
    var incomingP1Path = page1Path;
    var incomingP2Bytes = page2Bytes;
    var incomingP2Path = page2Path;
    var effHasNewP1 = hasNewP1;
    var effHasNewP2 = hasNewP2;
    String? preVerifyError;
    bool autoSwappedByFilename = false;

    final id1 = FormPageIdentity.parseFromFilePath(incomingP1Path);
    final id2 = FormPageIdentity.parseFromFilePath(incomingP2Path);

    if (effHasNewP1 && effHasNewP2) {
      if (id1.hasFormNumber &&
          id2.hasFormNumber &&
          id1.formNumber!.toUpperCase() != id2.formNumber!.toUpperCase()) {
        preVerifyError =
            'Form Number mismatch in selected files: Form #${id1.formNumber} vs Form #${id2.formNumber}. Please select pages from the same patient form.';
      } else if ((id1.pageNumber == 1 && id2.pageNumber == 1) ||
          (id1.pageNumber == 2 && id2.pageNumber == 2)) {
        final dupLabel = id1.pageNumber == 1 ? 'Page 1 (Front)' : 'Page 2 (Back)';
        preVerifyError =
            'Duplicate page detected: both selected files appear to be $dupLabel. Please replace one slot with the other page.';
      } else if (id1.pageNumber == 2 && id2.pageNumber == 1) {
        final tmpB = incomingP1Bytes;
        final tmpP = incomingP1Path;
        incomingP1Bytes = incomingP2Bytes;
        incomingP1Path = incomingP2Path;
        incomingP2Bytes = tmpB;
        incomingP2Path = tmpP;
        autoSwappedByFilename = true;
      }
    } else if (effHasNewP1 &&
        !effHasNewP2 &&
        !state.hasPage1Image &&
        !state.hasPage2Image &&
        id1.pageNumber == 2) {
      incomingP2Bytes = incomingP1Bytes;
      incomingP2Path = incomingP1Path;
      incomingP1Bytes = null;
      incomingP1Path = null;
      effHasNewP1 = false;
      effHasNewP2 = true;
    }

    // Fast on-device Android ML Kit offline pre-check (~250ms, no-op on Web/Desktop)
    // Catches non-Yellow-Form photos, duplicate pages, swapped pages, or token mismatches
    // immediately while offline before auto-queueing.
    String? offlinePreCheckWarning;
    String? mlkitInferredToken;
    final repo = _repository;
    if (preVerifyError == null && repo is IScalableOfflineScanRepository) {
      final scalableRepo = repo as IScalableOfflineScanRepository;
      OfflineFormClassification? cls1;
      OfflineFormClassification? cls2;
      if (effHasNewP1 && incomingP1Path != null && incomingP1Path.trim().isNotEmpty) {
        cls1 = await scalableRepo.quickClassifyOfflinePhoto(
          XFile(incomingP1Path),
          campCode: campCode ?? '',
        );
      }
      if (effHasNewP2 && incomingP2Path != null && incomingP2Path.trim().isNotEmpty) {
        cls2 = await scalableRepo.quickClassifyOfflinePhoto(
          XFile(incomingP2Path),
          campCode: campCode ?? '',
        );
      }
      if (!mounted) return null;

      if (cls1 != null && cls2 != null) {
        if (!cls1.isYellowForm && !cls2.isYellowForm) {
          offlinePreCheckWarning =
              'Neither photo looks like a Nepal MoHP Yellow Form. Please retake or replace the wrong photos.';
        } else if (!cls1.isYellowForm) {
          offlinePreCheckWarning =
              'Page 1 (Slot 1) photo does not look like a Yellow Form. Please retake or replace Slot 1.';
        } else if (!cls2.isYellowForm) {
          offlinePreCheckWarning =
              'Page 2 (Slot 2) photo does not look like a Yellow Form. Please retake or replace Slot 2.';
        } else if (cls1.formNumber != null &&
            cls2.formNumber != null &&
            cls1.formNumber!.toUpperCase() != cls2.formNumber!.toUpperCase()) {
          offlinePreCheckWarning =
              'Form Number mismatch detected offline: Form #${cls1.formNumber} vs Form #${cls2.formNumber}. Please scan both pages of the same patient form.';
        } else if ((cls1.detectedPage == 1 && cls2.detectedPage == 1) ||
            (cls1.detectedPage == 2 && cls2.detectedPage == 2)) {
          final dupLabel =
              cls1.detectedPage == 1 ? 'Page 1 (Front)' : 'Page 2 (Back)';
          offlinePreCheckWarning =
              'Duplicate page detected offline: both photos look like $dupLabel. Please replace one slot with the other page.';
        } else if (cls1.detectedPage == 2 && cls2.detectedPage == 1) {
          final tmpB = incomingP1Bytes;
          final tmpP = incomingP1Path;
          incomingP1Bytes = incomingP2Bytes;
          incomingP1Path = incomingP2Path;
          incomingP2Bytes = tmpB;
          incomingP2Path = tmpP;
          autoSwappedByFilename = true;
        }
        mlkitInferredToken = cls1.formNumber ?? cls2.formNumber;
      } else if (cls1 != null) {
        if (!cls1.isYellowForm) {
          offlinePreCheckWarning =
              'Captured photo for Page 1 does not look like a Nepal MoHP Yellow Form. Please retake or confirm below.';
        } else if (cls1.detectedPage == 2 && !effHasNewP2 && state.page2ImageBytes == null && state.page2ImagePath == null) {
          incomingP2Bytes = incomingP1Bytes;
          incomingP2Path = incomingP1Path;
          incomingP1Bytes = null;
          incomingP1Path = null;
          effHasNewP2 = true;
          effHasNewP1 = false;
          autoSwappedByFilename = true;
        }
        mlkitInferredToken = cls1.formNumber;
      } else if (cls2 != null) {
        if (!cls2.isYellowForm) {
          offlinePreCheckWarning =
              'Captured photo for Page 2 does not look like a Nepal MoHP Yellow Form. Please retake or confirm below.';
        } else if (cls2.detectedPage == 1 && !effHasNewP1 && state.page1ImageBytes == null && state.page1ImagePath == null) {
          incomingP1Bytes = incomingP2Bytes;
          incomingP1Path = incomingP2Path;
          incomingP2Bytes = null;
          incomingP2Path = null;
          effHasNewP1 = true;
          effHasNewP2 = false;
          autoSwappedByFilename = true;
        }
        mlkitInferredToken = cls2.formNumber;
      }
    }

    final resolvedP1Bytes = effHasNewP1 ? incomingP1Bytes : state.page1ImageBytes;
    final resolvedP1Path = effHasNewP1 ? incomingP1Path : state.page1ImagePath;
    final resolvedP2Bytes = effHasNewP2 ? incomingP2Bytes : state.page2ImageBytes;
    final resolvedP2Path = effHasNewP2 ? incomingP2Path : state.page2ImagePath;
    final nextHasP1 = (resolvedP1Bytes != null && resolvedP1Bytes.isNotEmpty) ||
        (resolvedP1Path != null && resolvedP1Path.isNotEmpty);
    final nextHasP2 = (resolvedP2Bytes != null && resolvedP2Bytes.isNotEmpty) ||
        (resolvedP2Path != null && resolvedP2Path.isNotEmpty);

    // Also check combined slot1 + slot2 filename hints when filling the second slot manually
    if (preVerifyError == null && nextHasP1 && nextHasP2) {
      final slot1Id = FormPageIdentity.parseFromFilePath(resolvedP1Path);
      final slot2Id = FormPageIdentity.parseFromFilePath(resolvedP2Path);
      if (slot1Id.hasFormNumber &&
          slot2Id.hasFormNumber &&
          slot1Id.formNumber!.toUpperCase() != slot2Id.formNumber!.toUpperCase()) {
        preVerifyError =
            'Form Number mismatch: Slot 1 is Form #${slot1Id.formNumber} and Slot 2 is Form #${slot2Id.formNumber}.';
      } else if ((slot1Id.pageNumber == 1 && slot2Id.pageNumber == 1) ||
          (slot1Id.pageNumber == 2 && slot2Id.pageNumber == 2)) {
        final dupLabel =
            slot1Id.pageNumber == 1 ? 'Page 1 (Front)' : 'Page 2 (Back)';
        preVerifyError =
            'Duplicate page detected: both slots appear to hold $dupLabel.';
      }
    }

    final repairingItem = state.activeRepairingQueueItem;
    state = OcrScanState(
      page1Scan: effHasNewP1 ? null : state.page1Scan,
      page2Scan: effHasNewP2 ? null : state.page2Scan,
      page1ImageBytes: resolvedP1Bytes,
      page1ImagePath: resolvedP1Path,
      page2ImageBytes: resolvedP2Bytes,
      page2ImagePath: resolvedP2Path,
      offlineQueue: state.offlineQueue,
      engineMode: state.engineMode,
      autoQueueDualPage: state.autoQueueDualPage,
      isQueueSyncing: state.isQueueSyncing,
      isBulkSyncPauseRequested: state.isBulkSyncPauseRequested,
      bulkSyncStatusMessage: state.bulkSyncStatusMessage,
      pendingOfflinePreCheckWarning: offlinePreCheckWarning,
      syncingQueueItemIds: state.syncingQueueItemIds,
      bulkSyncCompletedCount: state.bulkSyncCompletedCount,
      bulkSyncTotalCount: state.bulkSyncTotalCount,
      // Keep in-place repair context so replacing a page updates the SAME queued row
      activeArchiveItemId: repairingItem?.id,
      reviewingPatientUuid: repairingItem != null ? state.reviewingPatientUuid : null,
      reviewingVisitId: repairingItem != null ? state.reviewingVisitId : null,
      errorMessage: preVerifyError ?? offlinePreCheckWarning,
      successMessage: (preVerifyError != null || offlinePreCheckWarning != null)
          ? null
          : (repairingItem != null
              ? 'Photo replaced on queued scan — tap "Update Queued Scan & Clear Conflict" or Digitize now.'
              : ((nextHasP1 && nextHasP2)
                  ? (autoSwappedByFilename
                      ? 'Auto-ordered Page 1 & Page 2! Ready to save to local queue or extract.'
                      : 'Page 1 & Page 2 captured! Ready to save to local queue or extract.')
                  : (effHasNewP1
                      ? 'Page 1 (Front) captured! Scan Page 2 (Back) next.'
                      : 'Page 2 (Back) captured! Scan Page 1 (Front) next.'))),
    );

    final effectiveCampId = (campId != null && campId.trim().isNotEmpty)
        ? campId.trim()
        : _scopedCampId;
    if (preVerifyError == null &&
        offlinePreCheckWarning == null &&
        repairingItem == null &&
        nextHasP1 &&
        nextHasP2 &&
        state.autoQueueDualPage &&
        effectiveCampId != null &&
        effectiveCampId.isNotEmpty) {
      final inferredToken = FormPageIdentity.parseFromFilePath(resolvedP1Path).formNumber ??
          FormPageIdentity.parseFromFilePath(resolvedP2Path).formNumber ??
          mlkitInferredToken;
      return saveCurrentScanOffline(
        campId: effectiveCampId,
        campCode: (campCode != null && campCode.trim().isNotEmpty)
            ? campCode.trim()
            : 'CAMP',
        patientTokenHint: inferredToken,
        userId: userId,
        userName: userName,
        userRole: userRole,
        deviceId: deviceId,
      );
    }
    return null;
  }

  /// Explicitly digitizes the currently held Slot 1 / Slot 2 image(s) immediately
  /// for operators who want instant split-screen verification without queuing first.
  Future<bool> extractCurrentSlotsNow({
    String? campId,
    String? campCode,
  }) async {
    if (!state.hasAnyCapturedImage) {
      state = state.copyWith(
        errorMessage: 'Please capture or select at least one Yellow Form image first.',
      );
      return false;
    }

    final p1Bytes = state.page1ImageBytes;
    final p1Path = state.page1ImagePath;
    final p2Bytes = state.page2ImageBytes;
    final p2Path = state.page2ImagePath;
    final hasP1 = (p1Bytes != null && p1Bytes.isNotEmpty) ||
        (p1Path != null && p1Path.isNotEmpty);
    final hasP2 = (p2Bytes != null && p2Bytes.isNotEmpty) ||
        (p2Path != null && p2Path.isNotEmpty);

    state = state.copyWith(
      isProcessing: true,
      processingStep: hasP1 && hasP2
          ? 'Digitizing Page 1 & Page 2 of Yellow Form...'
          : 'Digitizing Yellow Form page...',
      errorMessage: null,
    );

    try {
      final wasReviewMode = state.isReviewingCommittedScan;
      OcrScanResultModel? res1;
      OcrScanResultModel? res2;
      if (hasP1) {
        final file1 = (p1Bytes != null && p1Bytes.isNotEmpty)
            ? XFile.fromData(
                p1Bytes,
                name: (p1Path != null && p1Path.isNotEmpty) ? p1Path : 'page1.jpg',
                mimeType: 'image/jpeg',
              )
            : XFile(p1Path!);
        res1 = await _repository.processImageScan(
          file1,
          pageNumber: 1,
          engineMode: OcrEngineMode.onlineGemini,
        );
        if (!mounted) return false;
      }
      if (hasP2) {
        if (hasP1) {
          state = state.copyWith(
            isProcessing: true,
            processingStep: 'Page 1 complete! Digitizing Page 2 (POP Exam & Vitals)...',
          );
        }
        final file2 = (p2Bytes != null && p2Bytes.isNotEmpty)
            ? XFile.fromData(
                p2Bytes,
                name: (p2Path != null && p2Path.isNotEmpty) ? p2Path : 'page2.jpg',
                mimeType: 'image/jpeg',
              )
            : XFile(p2Path!);
        res2 = await _repository.processImageScan(
          file2,
          pageNumber: 2,
          engineMode: OcrEngineMode.onlineGemini,
        );
        if (!mounted) return false;
      }

      bool autoSwapped = false;
      Uint8List? finalP1Bytes = p1Bytes;
      String? finalP1Path = p1Path;
      Uint8List? finalP2Bytes = p2Bytes;
      String? finalP2Path = p2Path;

      if (res1 != null && res2 != null) {
        final verified = OcrRepository.verifyAndOrderDualPages(
          slot1Scan: res1,
          slot2Scan: res2,
          campCode: campCode ?? '',
        );
        res1 = verified.page1Scan;
        res2 = verified.page2Scan;
        if (verified.swapped) {
          autoSwapped = true;
          finalP1Bytes = p2Bytes;
          finalP1Path = p2Path;
          finalP2Bytes = p1Bytes;
          finalP2Path = p1Path;
        }
      } else if (res1 != null && res2 == null) {
        final inferred = FormPageIdentity.inferPageNumber(res1);
        if (inferred == 0) {
          throw const FormPageVerificationException(
            code: 'NOT_YELLOW_FORM',
            message: 'Uploaded photo does not appear to be a Nepal MoHP Yellow Form. Please capture a valid Yellow Form page.',
          );
        }
        if (inferred == 2) {
          res2 = res1.copyWith(pageNumber: 2, detectedPage: 2);
          res1 = null;
          finalP2Bytes = p1Bytes;
          finalP2Path = p1Path;
          finalP1Bytes = null;
          finalP1Path = null;
          autoSwapped = true;
        }
      } else if (res2 != null && res1 == null) {
        final inferred = FormPageIdentity.inferPageNumber(res2);
        if (inferred == 0) {
          throw const FormPageVerificationException(
            code: 'NOT_YELLOW_FORM',
            message: 'Uploaded photo does not appear to be a Nepal MoHP Yellow Form. Please capture a valid Yellow Form page.',
          );
        }
        if (inferred == 1) {
          res1 = res2.copyWith(pageNumber: 1, detectedPage: 1);
          res2 = null;
          finalP1Bytes = p2Bytes;
          finalP1Path = p2Path;
          finalP2Bytes = null;
          finalP2Path = null;
          autoSwapped = true;
        }
      }

      final merged = (res1 != null && res2 != null)
          ? OcrScanResultModel.merge(res1, res2)
          : (res1 ?? res2);
      if (merged != null && !FormPageIdentity.hasMeaningfulExtractedData(merged)) {
        throw const FormPageVerificationException(
          code: 'EMPTY_UNREADABLE_FORM',
          message:
              'No readable handwritten or ticked data was detected on this Yellow Form (blank or blurry photo). Please retake or fill manually.',
        );
      }
      state = state.copyWith(
        isProcessing: false,
        isOfflineModeDetected: false,
        page1ImageBytes: finalP1Bytes,
        page1ImagePath: finalP1Path,
        page2ImageBytes: finalP2Bytes,
        page2ImagePath: finalP2Path,
        clearPage1Image: finalP1Bytes == null && finalP1Path == null,
        clearPage2Image: finalP2Bytes == null && finalP2Path == null,
        page1Scan: res1,
        page2Scan: res2,
        clearPage1: res1 == null,
        clearPage2: res2 == null,
        scanResult: merged,
        activeInspectionPage: res1 != null ? 1 : 2,
        successMessage: wasReviewMode
            ? 'Re-digitized stored Yellow Form photos! Review & tap Verify & Commit to save changes.'
            : (autoSwapped
                ? 'Auto-identified & placed Page 1 / Page 2 into the right slot! Review extracted fields below.'
                : 'Form digitized! Review & verify extracted fields below.'),
      );
      await validateExtractedScan(campId: campId, campCode: campCode);
      return true;
    } on FormPageVerificationException catch (verifyErr) {
      if (!mounted) return false;
      state = state.copyWith(
        isProcessing: false,
        isOfflineModeDetected: false,
        errorMessage: verifyErr.message,
      );
      return false;
    } catch (e) {
      if (!mounted) return false;
      final msg = e.toString();
      final isHttpResponseError = e is GeminiOcrException && e.statusCode != null;
      final isOffline = !isHttpResponseError &&
          (e is GeminiOcrException ||
              msg.contains('Cannot reach') ||
              msg.contains('SocketException') ||
              msg.contains('timed out'));
      state = state.copyWith(
        isProcessing: false,
        isOfflineModeDetected: isOffline ? true : state.isOfflineModeDetected,
        errorMessage: isOffline
            ? null
            : (isHttpResponseError
                ? 'Form digitization failed (HTTP ${e.statusCode}): ${e.message}'
                : 'Form digitization error: $msg'),
        successMessage: isOffline
            ? 'Offline mode detected — tap Save Scan to Local Storage to sync later.'
            : state.successMessage,
      );
      return false;
    }
  }

  /// Captures specific page (1 or 2) using edge-detecting document scanner or camera
  /// and stages/queues it locally without blocking on network OCR.
  Future<OfflineScanQueueItem?> capturePage(
    int pageNumber, {
    String? campId,
    String? campCode,
    String userId = 'usr-local',
    String userName = 'Field Staff',
    String userRole = 'DATA_TAKER',
    String deviceId = 'dev-local',
  }) async {
    state = state.copyWith(errorMessage: null, successMessage: state.successMessage);
    try {
      final photo = await _captureService.scanSingleDocumentPage();
      if (photo == null) {
        return null; // user cancelled — nothing to do
      }
      final rawBytes = await photo.readAsBytes();
      if (!mounted) return null;
      return await stageCapturedImages(
        page1Bytes: pageNumber == 1 ? rawBytes : null,
        page1Path: pageNumber == 1 ? photo.path : null,
        page2Bytes: pageNumber == 2 ? rawBytes : null,
        page2Path: pageNumber == 2 ? photo.path : null,
        campId: campId,
        campCode: campCode,
        userId: userId,
        userName: userName,
        userRole: userRole,
        deviceId: deviceId,
      );
    } catch (e) {
      if (!mounted) return null;
      final msg = e.toString();
      final friendlyMsg = msg.contains('camera_access_denied') || msg.contains('permission')
          ? 'Camera permission was denied. Please grant camera permission or use "Upload File".'
          : 'Camera capture error: $msg';
      state = state.copyWith(
        isProcessing: false,
        errorMessage: friendlyMsg,
      );
      return null;
    }
  }

  /// Legacy single camera capture
  Future<OfflineScanQueueItem?> captureWithCamera() => capturePage(1);

  /// Picks image for specific page slot (1 or 2) and stages/queues it locally without blocking on OCR.
  Future<OfflineScanQueueItem?> pickPage(
    int pageNumber, {
    String? campId,
    String? campCode,
    String userId = 'usr-local',
    String userName = 'Field Staff',
    String userRole = 'DATA_TAKER',
    String deviceId = 'dev-local',
  }) async {
    state = state.copyWith(errorMessage: null, successMessage: state.successMessage);
    try {
      final photo = await _captureService.pickFromGallery();
      if (photo == null) {
        return null; // user cancelled — nothing to do
      }
      final rawBytes = await photo.readAsBytes();
      if (!mounted) return null;
      return await stageCapturedImages(
        page1Bytes: pageNumber == 1 ? rawBytes : null,
        page1Path: pageNumber == 1 ? photo.path : null,
        page2Bytes: pageNumber == 2 ? rawBytes : null,
        page2Path: pageNumber == 2 ? photo.path : null,
        campId: campId,
        campCode: campCode,
        userId: userId,
        userName: userName,
        userRole: userRole,
        deviceId: deviceId,
      );
    } catch (e) {
      if (!mounted) return null;
      state = state.copyWith(
        isProcessing: false,
        errorMessage: 'Image pick error: $e',
      );
      return null;
    }
  }

  /// Legacy single gallery picker
  Future<OfflineScanQueueItem?> pickFromGallery() => pickPage(1);

  /// Selects both Page 1 and Page 2 at once via multi-image picker and queues locally without OCR wait.
  Future<OfflineScanQueueItem?> pickBothPages({
    String? campId,
    String? campCode,
    String userId = 'usr-local',
    String userName = 'Field Staff',
    String userRole = 'DATA_TAKER',
    String deviceId = 'dev-local',
  }) async {
    state = state.copyWith(errorMessage: null, successMessage: state.successMessage);
    try {
      final photos = await _captureService.pickMultipleImages();
      if (photos.isEmpty) {
        return null; // user cancelled — nothing to do
      }
      final bytes1 = await photos[0].readAsBytes();
      final bytes2 = photos.length > 1 ? await photos[1].readAsBytes() : null;
      if (!mounted) return null;
      return await stageCapturedImages(
        page1Bytes: bytes1,
        page1Path: photos[0].path,
        page2Bytes: bytes2,
        page2Path: photos.length > 1 ? photos[1].path : null,
        campId: campId,
        campCode: campCode,
        userId: userId,
        userName: userName,
        userRole: userRole,
        deviceId: deviceId,
      );
    } catch (e) {
      if (!mounted) return null;
      state = state.copyWith(
        isProcessing: false,
        errorMessage: 'Multi-image pick error: $e',
      );
      return null;
    }
  }

  /// Scans both Page 1 and Page 2 in a unified edge-detecting document scanner session
  /// and queues locally without blocking on OCR.
  Future<OfflineScanQueueItem?> scanBothPagesWithDocumentScanner({
    String? campId,
    String? campCode,
    String userId = 'usr-local',
    String userName = 'Field Staff',
    String userRole = 'DATA_TAKER',
    String deviceId = 'dev-local',
  }) async {
    state = state.copyWith(errorMessage: null, successMessage: state.successMessage);
    try {
      final photos = await _captureService.scanDocumentPages(pageLimit: 2);
      if (photos.isEmpty) return null;
      final bytes1 = await photos[0].readAsBytes();
      final bytes2 = photos.length > 1 ? await photos[1].readAsBytes() : null;
      if (!mounted) return null;
      return await stageCapturedImages(
        page1Bytes: bytes1,
        page1Path: photos[0].path,
        page2Bytes: bytes2,
        page2Path: photos.length > 1 ? photos[1].path : null,
        campId: campId,
        campCode: campCode,
        userId: userId,
        userName: userName,
        userRole: userRole,
        deviceId: deviceId,
      );
    } catch (e) {
      if (!mounted) return null;
      state = state.copyWith(
        isProcessing: false,
        errorMessage: 'Document scanner error: $e',
      );
      return null;
    }
  }

  /// Combines Page 1 and Page 2 and proceeds to verification
  void mergeAndProceed() {
    if (state.hasPage1 && state.hasPage2) {
      try {
        final verified = OcrRepository.verifyAndOrderDualPages(
          slot1Scan: state.page1Scan!,
          slot2Scan: state.page2Scan!,
        );
        final merged = OcrScanResultModel.merge(verified.page1Scan, verified.page2Scan);
        state = state.copyWith(
          page1Scan: verified.page1Scan,
          page2Scan: verified.page2Scan,
          page1ImageBytes: verified.swapped ? state.page2ImageBytes : state.page1ImageBytes,
          page1ImagePath: verified.swapped ? state.page2ImagePath : state.page1ImagePath,
          page2ImageBytes: verified.swapped ? state.page1ImageBytes : state.page2ImageBytes,
          page2ImagePath: verified.swapped ? state.page1ImagePath : state.page2ImagePath,
          scanResult: merged,
          errorMessage: null,
        );
      } on FormPageVerificationException catch (e) {
        state = state.copyWith(errorMessage: e.message);
        return;
      }
    } else if (state.hasPage1) {
      state = state.copyWith(scanResult: state.page1Scan);
    } else if (state.hasPage2) {
      state = state.copyWith(scanResult: state.page2Scan);
    }
    if (state.scanResult != null) {
      unawaited(validateExtractedScan());
    }
  }

  /// Returns from verification pane to the dual-slot capture screen.
  /// When exiting Review & Correction Mode for an already-committed archived scan,
  /// resets the review state cleanly so Page 1 & Page 2 slots return empty for a new scan.
  /// During an active uncommitted capture, preserves captured slots so the user can
  /// upload or retake the other page without losing work.
  void returnToCaptureSlots() {
    if (state.isReviewingCommittedScan) {
      resetScan();
      return;
    }
    state = state.copyWith(
      clearScanResult: true,
      clearPatientIdConflict: true,
      duplicateResult: const DuplicateCheckResult.none(),
    );
  }

  /// Switches active inspection tab between Page 1 and Page 2
  void switchInspectionPage(int page) {
    state = state.copyWith(activeInspectionPage: page);
  }

  /// Clears a specific page slot
  void clearSlot(int pageNumber) {
    final willClearScan = pageNumber == 1 ? !state.hasPage2 : !state.hasPage1;
    if (pageNumber == 1) {
      state = state.copyWith(
        clearPage1: true,
        clearScanResult: willClearScan,
        clearPatientIdConflict: willClearScan,
        duplicateResult: willClearScan ? const DuplicateCheckResult.none() : null,
      );
    } else {
      state = state.copyWith(
        clearPage2: true,
        clearScanResult: willClearScan,
        clearPatientIdConflict: willClearScan,
        duplicateResult: willClearScan ? const DuplicateCheckResult.none() : null,
      );
    }
  }

  /// Updates a demographic field during human verification
  void updateDemographic(String key, dynamic value, {String? campId, String? campCode}) {
    if (state.scanResult == null) return;
    final updatedDemo = Map<String, dynamic>.from(state.scanResult!.demographics);
    updatedDemo[key] = value;
    if (key == 'relativeName') {
      // Clear any legacy split surname so edits in the unified Relative Name box are canonical at commit time.
      updatedDemo['relativeSurname'] = '';
    }
    if (key == 'patientId' || key == 'patientTokenId') {
      updatedDemo['patientId'] = value;
      updatedDemo['patientTokenId'] = value;
    }
    String? updatedIntake = state.scanResult!.intakeDate;
    if (key == 'intakeDate' || key == 'date') {
      final cleanDate = value?.toString().trim();
      updatedIntake = (cleanDate != null && cleanDate.isNotEmpty) ? cleanDate : null;
      updatedDemo['intakeDate'] = updatedIntake;
      updatedDemo['date'] = updatedIntake;
    }
    state = state.copyWith(
      scanResult: state.scanResult!.copyWith(
        demographics: updatedDemo,
        intakeDate: updatedIntake,
        clearIntakeDate: (key == 'intakeDate' || key == 'date') && updatedIntake == null,
      ),
    );
    if (key == 'patientId' || key == 'patientTokenId') {
      checkPatientIdAvailability(value?.toString() ?? '', campCode: campCode);
    }
    if (campId != null && campId.isNotEmpty) {
      runLiveDuplicateCheck(campId);
    }
  }

  /// Checks whether a scanned or manually entered patient token ID is already taken.
  /// Returns `true` when [candidateId] conflicts with an existing patient record.
  Future<bool> checkPatientIdAvailability(String candidateId, {String? campCode}) async {
    final clean = candidateId.trim();
    if (clean.isEmpty) {
      if (mounted) {
        state = state.copyWith(
          clearPatientIdConflict: true,
          errorMessage: state.errorMessage,
          successMessage: state.successMessage,
        );
      }
      return false;
    }
    final normalized = PatientModel.normalizePatientId(
      rawInput: clean,
      campCode: campCode ?? '',
    );
    final target = normalized.isNotEmpty ? normalized : clean;
    final existing = await _patientRepository.getPatientByPatientId(target);
    if (!mounted) return false;
    final isOwnRecord = existing != null &&
        state.reviewingPatientUuid != null &&
        state.reviewingPatientUuid!.isNotEmpty &&
        existing.id == state.reviewingPatientUuid;
    final isTaken = !isOwnRecord &&
        (existing != null || await _patientRepository.isPatientIdTaken(target));
    if (!mounted) return isTaken;
    if (isTaken) {
      final ownerLabel = existing != null && existing.fullName.trim().isNotEmpty
          ? ' to ${existing.fullName}'
          : '';
      state = state.copyWith(
        isPatientIdConflict: true,
        patientIdConflictReason:
            'Token ID "$target" is already registered$ownerLabel. Change the Token ID or tap Auto-Generate.',
        errorMessage: state.errorMessage,
        successMessage: state.successMessage,
      );
      return true;
    } else {
      state = state.copyWith(
        clearPatientIdConflict: true,
        errorMessage: state.errorMessage,
        successMessage: state.successMessage,
      );
      return false;
    }
  }

  /// Validates both Token ID uniqueness and demographic duplicate rules for the current [scanResult].
  Future<void> validateExtractedScan({String? campId, String? campCode}) async {
    final scan = state.scanResult;
    if (scan == null) {
      if (mounted) {
        state = state.copyWith(
          clearPatientIdConflict: true,
          duplicateResult: const DuplicateCheckResult.none(),
          errorMessage: state.errorMessage,
          successMessage: state.successMessage,
        );
      }
      return;
    }
    final demo = scan.demographics;
    final rawToken =
        (demo['patientId'] as String? ?? demo['patientTokenId'] as String? ?? '').trim();
    await checkPatientIdAvailability(rawToken, campCode: campCode);
    if (!mounted) return;
    final effectiveCampId =
        (campId != null && campId.trim().isNotEmpty) ? campId.trim() : _scopedCampId;
    if (effectiveCampId != null && effectiveCampId.isNotEmpty) {
      await runLiveDuplicateCheck(effectiveCampId);
    }
  }

  /// Runs duplicate detection against SQLite camp registry
  Future<void> runLiveDuplicateCheck(String campId) async {
    if (state.scanResult == null) {
      state = state.copyWith(
        duplicateResult: const DuplicateCheckResult.none(),
        errorMessage: state.errorMessage,
        successMessage: state.successMessage,
      );
      return;
    }
    final demo = state.scanResult!.demographics;
    final firstName = demo['firstName'] as String? ?? '';
    final surname = demo['surname'] as String? ?? '';
    final age = demo['age'] as int? ?? 0;
    final mobile = demo['mobile'] as String? ?? '';
    final ward = demo['ward'] as String? ?? '';
    final spouseOrFather = demo['relativeName'] as String?;
    final maritalStatus = demo['maritalStatus'] as String?;

    if (firstName.trim().isEmpty && mobile.trim().isEmpty) {
      state = state.copyWith(
        duplicateResult: const DuplicateCheckResult.none(),
        errorMessage: state.errorMessage,
        successMessage: state.successMessage,
      );
      return;
    }

    final result = await _patientRepository.checkDuplicate(
      campId: campId,
      firstName: firstName,
      surname: surname,
      age: age,
      mobile: mobile,
      ward: ward,
      spouseOrFatherName: spouseOrFather,
      maritalStatus: maritalStatus,
      excludePatientUuid: state.reviewingPatientUuid,
    );

    if (!mounted) return;
    state = state.copyWith(
      duplicateResult: result,
      errorMessage: state.errorMessage,
      successMessage: state.successMessage,
    );
  }

  /// Updates an obstetric / anamnesis field during human verification
  void updateObstetric(String key, dynamic value) {
    if (state.scanResult == null) return;
    final updatedObs = Map<String, dynamic>.from(state.scanResult!.obstetrics);
    updatedObs[key] = value;
    state = state.copyWith(
      scanResult: state.scanResult!.copyWith(obstetrics: updatedObs),
    );
  }

  /// Toggles clinical complaint in obstetrics.
  /// When unchecking a complaint, also clears matching keys from `complaintDetails`
  /// so subsequent commits never resurrect the removed complaint.
  void toggleClinicalComplaint(String complaint) {
    if (state.scanResult == null) return;
    final updatedObs = Map<String, dynamic>.from(state.scanResult!.obstetrics);
    final rawList = updatedObs['clinicalComplaints'];
    final List<String> complaints = rawList is List
        ? rawList.map((e) => e.toString().trim()).where((e) => e.isNotEmpty).toList()
        : [];

    final hadMatch = complaints.any(
      (c) => ClinicalConstants.complaintsReferToSameSymptom(c, complaint),
    );

    if (hadMatch) {
      complaints.removeWhere(
        (c) => ClinicalConstants.complaintsReferToSameSymptom(c, complaint),
      );
      final details = _safeComplaintDetailsMap(updatedObs['complaintDetails']);
      if (details.isNotEmpty) {
        final aliasesToRemove = ClinicalConstants.complaintDetailAliases(complaint)
            .map((a) => a.toLowerCase().trim())
            .toSet();
        details.removeWhere((k, _) {
          final kLow = k.toLowerCase().trim();
          return aliasesToRemove.contains(kLow) ||
              ClinicalConstants.complaintsReferToSameSymptom(kLow, complaint);
        });
        updatedObs['complaintDetails'] = details;
      }
      if (complaints.isEmpty) {
        updatedObs['complaintsDuration'] = '';
      }
    } else {
      complaints.add(complaint);
    }
    updatedObs['clinicalComplaints'] = complaints;
    state = state.copyWith(
      scanResult: state.scanResult!.copyWith(obstetrics: updatedObs),
    );
  }

  /// Updates a vital sign field during human verification
  void updateVital(String key, dynamic value) {
    if (state.scanResult == null) return;
    final updatedVitals = Map<String, dynamic>.from(state.scanResult!.vitals);
    updatedVitals[key] = value;
    // Mirror dual vital alias keys so clearing pulseRate/bloodGlucose never reverts to stale pulse/glucose
    if (key == 'pulseRate' || key == 'pulse') {
      updatedVitals['pulseRate'] = value;
      updatedVitals['pulse'] = value;
    } else if (key == 'bloodGlucose' || key == 'glucose') {
      updatedVitals['bloodGlucose'] = value;
      updatedVitals['glucose'] = value;
    }
    state = state.copyWith(
      scanResult: state.scanResult!.copyWith(vitals: updatedVitals),
    );
  }

  /// Updates POP staging
  void updatePopStage(String key, dynamic value) {
    if (state.scanResult == null) return;
    final updatedPop = Map<String, dynamic>.from(state.scanResult!.popStaging);
    updatedPop[key] = value;

    if (key == 'highestPopStage' || key == 'highestStage' || key == 'stage') {
      updatedPop['highestPopStage'] = value;
      updatedPop['highestStage'] = value;
      updatedPop['stage'] = value;
    } else if (key == 'anteriorStage' || key == 'middleStage' || key == 'posteriorStage') {
      // Recalculate highest if anterior, middle, or posterior wall changed
      final ant = updatedPop['anteriorStage'] as int?;
      final mid = updatedPop['middleStage'] as int?;
      final post = updatedPop['posteriorStage'] as int?;
      if (ant != null || mid != null || post != null) {
        final calc = [ant ?? 0, mid ?? 0, post ?? 0].reduce((a, b) => a > b ? a : b);
        updatedPop['highestPopStage'] = calc;
        updatedPop['highestStage'] = calc;
        updatedPop['stage'] = calc;
      } else {
        updatedPop['highestPopStage'] = null;
        updatedPop['highestStage'] = null;
        updatedPop['stage'] = null;
      }
    }

    state = state.copyWith(
      scanResult: state.scanResult!.copyWith(popStaging: updatedPop),
    );
  }

  /// Toggles diagnosis on/off (case-insensitive to avoid duplicate chips)
  void toggleDiagnosis(String diagnosis) {
    if (state.scanResult == null) return;
    final list = List<String>.from(state.scanResult!.diagnoses);
    final idx = list.indexWhere((d) => d.trim().toLowerCase() == diagnosis.trim().toLowerCase());
    if (idx >= 0) {
      list.removeAt(idx);
    } else {
      list.add(diagnosis.trim());
    }
    state = state.copyWith(
      scanResult: state.scanResult!.copyWith(diagnoses: list),
    );
  }

  /// Explicitly adds a diagnosis if not already present
  void addDiagnosis(String diagnosis) {
    if (state.scanResult == null) return;
    final trimmed = diagnosis.trim();
    if (trimmed.isEmpty) return;
    final list = List<String>.from(state.scanResult!.diagnoses);
    if (!list.any((d) => d.trim().toLowerCase() == trimmed.toLowerCase())) {
      list.add(trimmed);
      state = state.copyWith(
        scanResult: state.scanResult!.copyWith(diagnoses: list),
      );
    }
  }

  /// Explicitly removes a diagnosis
  void removeDiagnosis(String diagnosis) {
    if (state.scanResult == null) return;
    final list = List<String>.from(state.scanResult!.diagnoses);
    final before = list.length;
    list.removeWhere((d) => d.trim().toLowerCase() == diagnosis.trim().toLowerCase());
    if (list.length != before) {
      state = state.copyWith(
        scanResult: state.scanResult!.copyWith(diagnoses: list),
      );
    }
  }

  /// Toggles medication on/off (case-insensitive to avoid duplicate chips)
  void toggleMedication(String medication) {
    if (state.scanResult == null) return;
    final list = List<String>.from(state.scanResult!.medications);
    final idx = list.indexWhere((m) => m.trim().toLowerCase() == medication.trim().toLowerCase());
    if (idx >= 0) {
      list.removeAt(idx);
    } else {
      list.add(medication.trim());
    }
    state = state.copyWith(
      scanResult: state.scanResult!.copyWith(medications: list),
    );
  }

  /// Explicitly adds a medication if not already present
  void addMedication(String medication) {
    if (state.scanResult == null) return;
    final trimmed = medication.trim();
    if (trimmed.isEmpty) return;
    final list = List<String>.from(state.scanResult!.medications);
    if (!list.any((m) => m.trim().toLowerCase() == trimmed.toLowerCase())) {
      list.add(trimmed);
      state = state.copyWith(
        scanResult: state.scanResult!.copyWith(medications: list),
      );
    }
  }

  /// Explicitly removes a medication
  void removeMedication(String medication) {
    if (state.scanResult == null) return;
    final list = List<String>.from(state.scanResult!.medications);
    final before = list.length;
    list.removeWhere((m) => m.trim().toLowerCase() == medication.trim().toLowerCase());
    if (list.length != before) {
      state = state.copyWith(
        scanResult: state.scanResult!.copyWith(medications: list),
      );
    }
  }

  /// Updates surgical referral hospital destination
  void updateSurgicalReferral(String? referral) {
    if (state.scanResult == null) return;
    state = state.copyWith(
      scanResult: state.scanResult!.copyWith(
        surgicalReferral: referral,
        clearSurgicalReferral: referral == null,
      ),
    );
  }

  /// Updates follow-up destination and synchronizes followUpNeeded flag
  void updateFollowUpDestination(String? destination, {bool? followUpNeeded}) {
    if (state.scanResult == null) return;
    final clean = destination?.trim() ?? '';
    final lower = clean.toLowerCase();
    final isNoFollowUp = lower.contains('no follow') || lower == 'none' || lower == 'n/a';
    final bool? resolvedNeeded = followUpNeeded ??
        (clean.isEmpty ? null : !isNoFollowUp);
    state = state.copyWith(
      scanResult: state.scanResult!.copyWith(
        followUpNeeded: resolvedNeeded,
        clearFollowUpNeeded: resolvedNeeded == null,
        followUpDestination: clean.isEmpty ? null : clean,
        clearFollowUpDestination: clean.isEmpty,
      ),
    );
  }

  /// Updates follow-up hospital name dynamically
  void updateFollowUpHospitalName(String? hospitalName) {
    if (state.scanResult == null) return;
    final clean = hospitalName?.trim();
    final effectiveDest = (clean != null && clean.isNotEmpty) ? clean : 'Hospital';
    updateFollowUpDestination(effectiveDest);
  }

  /// Updates surgery done and surgery route during human verification
  void updateSurgery({required bool done, String? type}) {
    if (state.scanResult == null) return;
    final updatedPop = Map<String, dynamic>.from(state.scanResult!.popStaging);
    updatedPop['surgeryDone'] = done;
    updatedPop['surgeryType'] = done ? type : null;

    final updatedScan = state.scanResult!.copyWith(
      surgeryDone: done,
      surgeryType: done ? type : null,
      clearSurgeryType: !done,
      popStaging: updatedPop,
    );

    final updatedPage2 = state.page2Scan?.copyWith(
      surgeryDone: done,
      surgeryType: done ? type : null,
      clearSurgeryType: !done,
      popStaging: updatedPop,
    );

    state = state.copyWith(
      scanResult: updatedScan,
      page2Scan: updatedPage2,
    );
  }

  /// Updates per-complaint duration or details in obstetrics
  void updateComplaintDetail(String complaint, {String? duration, String? remarks, dynamic subOption}) {
    if (state.scanResult == null) return;
    final updatedObs = Map<String, dynamic>.from(state.scanResult!.obstetrics);
    final details = _safeComplaintDetailsMap(updatedObs['complaintDetails']);

    // Find existing item from complaint or any alias
    Map<String, dynamic> findExisting() {
      if (details.containsKey(complaint)) return Map<String, dynamic>.from(details[complaint] as Map? ?? {});
      final lk = complaint.toLowerCase().trim();
      if (details.containsKey(lk)) return Map<String, dynamic>.from(details[lk] as Map? ?? {});
      final sp = lk.replaceAll(RegExp(r'[_\-]+'), ' ').trim();
      if (details.containsKey(sp)) return Map<String, dynamic>.from(details[sp] as Map? ?? {});
      final us = lk.replaceAll(RegExp(r'[\s\-]+'), '_').trim();
      if (details.containsKey(us)) return Map<String, dynamic>.from(details[us] as Map? ?? {});
      for (final entry in details.entries) {
        if (ClinicalConstants.complaintsReferToSameSymptom(entry.key, lk)) {
          return Map<String, dynamic>.from(entry.value as Map? ?? {});
        }
      }
      return {};
    }

    final item = findExisting();
    if (duration != null) item['duration'] = duration;
    if (remarks != null) item['remarks'] = remarks;
    if (subOption != null) {
      if (subOption is List) {
        item['subOption'] = subOption.join(', ');
        item['subOptions'] = subOption;
        item['options'] = subOption;
      } else {
        item['subOption'] = subOption.toString();
        item['subOptions'] = subOption.toString().split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
        item['options'] = item['subOptions'];
      }
    }

    // Mirror to all aliases
    final aliases = ClinicalConstants.complaintDetailAliases(complaint);
    for (final a in aliases) {
      details[a] = Map<String, dynamic>.from(item);
    }
    updatedObs['complaintDetails'] = details;

    state = state.copyWith(
      scanResult: state.scanResult!.copyWith(obstetrics: updatedObs),
    );
  }

  /// Toggles specialized counseling topics (case-insensitive exact or canonical match)
  void toggleCounseling(String topic) {
    if (state.scanResult == null) return;
    final cleanTopic = topic.trim();
    final tLow = cleanTopic.toLowerCase();
    if (tLow.isEmpty) return;
    final tBase = ClinicalConstants.stripParentheses(tLow).toLowerCase();
    final current = List<String>.from(state.scanResult!.counseling);
    bool matchesTopic(String c) {
      final cl = c.trim().toLowerCase();
      if (cl.isEmpty) return false;
      final cBase = ClinicalConstants.stripParentheses(cl).toLowerCase();
      return cl == tLow || (cBase.isNotEmpty && tBase.isNotEmpty && cBase == tBase);
    }

    if (current.any(matchesTopic)) {
      current.removeWhere(matchesTopic);
    } else {
      current.add(cleanTopic);
    }

    final updatedScan = state.scanResult!.copyWith(counseling: current);
    final updatedPage2 = state.page2Scan?.copyWith(counseling: current);

    state = state.copyWith(
      scanResult: updatedScan,
      page2Scan: updatedPage2,
    );
  }

  /// Updates pessary insertion status, pessary type (ring, ring with support, ring with knob), and size (mm)
  void updatePessary({required bool ringPessary, String? pessaryType, int? size}) {
    if (state.scanResult == null) return;
    final cleanType = (pessaryType != null && pessaryType.trim().isNotEmpty) ? pessaryType.trim() : null;
    final updatedPop = Map<String, dynamic>.from(state.scanResult!.popStaging);
    updatedPop['ringPessary'] = ringPessary;
    updatedPop['pessaryType'] = ringPessary ? cleanType : null;
    updatedPop['ringPessarySize'] = ringPessary ? size : null;

    final updatedScan = state.scanResult!.copyWith(
      ringPessary: ringPessary,
      pessaryType: ringPessary ? cleanType : null,
      clearPessaryType: !ringPessary || cleanType == null,
      ringPessarySize: ringPessary ? size : null,
      clearRingPessarySize: !ringPessary || size == null,
      popStaging: updatedPop,
    );

    final updatedPage2 = state.page2Scan?.copyWith(
      ringPessary: ringPessary,
      pessaryType: ringPessary ? cleanType : null,
      clearPessaryType: !ringPessary || cleanType == null,
      ringPessarySize: ringPessary ? size : null,
      clearRingPessarySize: !ringPessary || size == null,
      popStaging: updatedPop,
    );

    state = state.copyWith(
      scanResult: updatedScan,
      page2Scan: updatedPage2,
    );
  }

  /// Updates ring pessary status and size during human verification
  void updateRingPessary({required bool ringPessary, int? size}) {
    updatePessary(ringPessary: ringPessary, pessaryType: ringPessary ? 'ring' : null, size: size);
  }

  /// Sets examining doctor on scan result during human verification
  void setExaminingDoctor(String? doctor) {
    if (state.scanResult == null) return;
    final clean = doctor?.trim();
    final updated = state.scanResult!.copyWith(
      examiningDoctor: clean,
      clearExaminingDoctor: clean == null || clean.isEmpty,
      attendingDoctors: clean != null && clean.isNotEmpty ? [clean] : const [],
    );
    state = state.copyWith(scanResult: updated);
  }

  /// Toggles attending doctor in multi-doctor list during verification
  /// Uses canonical DoctorProfile.namesMatch so deselecting an OCR doctor chip removes instead of duplicating.
  void toggleAttendingDoctor(String doctor) {
    if (state.scanResult == null) return;
    final clean = doctor.trim();
    if (clean.isEmpty) return;
    final list = List<String>.from(state.scanResult!.attendingDoctors);
    final existingPrimary = state.scanResult!.examiningDoctor?.trim();
    if (list.isEmpty && existingPrimary != null && existingPrimary.isNotEmpty) {
      list.add(existingPrimary);
    }
    final hasMatch = list.any((existing) => DoctorProfile.namesMatch(existing, clean));
    if (hasMatch) {
      list.removeWhere((existing) => DoctorProfile.namesMatch(existing, clean));
    } else {
      list.add(clean);
    }
    final primary = list.isNotEmpty ? list.first : null;
    final updated = state.scanResult!.copyWith(
      examiningDoctor: primary,
      clearExaminingDoctor: primary == null,
      attendingDoctors: list,
    );
    state = state.copyWith(scanResult: updated);
  }

  /// Sets examining nurse on scan result during human verification
  void setExaminingNurse(String? nurse) {
    if (state.scanResult == null) return;
    final clean = nurse?.trim();
    final updated = state.scanResult!.copyWith(
      examiningNurse: clean,
      clearExaminingNurse: clean == null || clean.isEmpty,
      attendingNurses: clean != null && clean.isNotEmpty ? [clean] : const [],
    );
    state = state.copyWith(scanResult: updated);
  }

  /// Toggles attending nurse in multi-nurse list during verification
  /// Uses canonical NurseProfile.namesMatch so deselecting an OCR nurse chip removes instead of duplicating.
  void toggleAttendingNurse(String nurse) {
    if (state.scanResult == null) return;
    final clean = nurse.trim();
    if (clean.isEmpty) return;
    final list = List<String>.from(state.scanResult!.attendingNurses);
    final existingPrimary = state.scanResult!.examiningNurse?.trim();
    if (list.isEmpty && existingPrimary != null && existingPrimary.isNotEmpty) {
      list.add(existingPrimary);
    }
    final hasMatch = list.any((existing) => NurseProfile.namesMatch(existing, clean));
    if (hasMatch) {
      list.removeWhere((existing) => NurseProfile.namesMatch(existing, clean));
    } else {
      list.add(clean);
    }
    final primary = list.isNotEmpty ? list.first : null;
    final updated = state.scanResult!.copyWith(
      examiningNurse: primary,
      clearExaminingNurse: primary == null,
      attendingNurses: list,
    );
    state = state.copyWith(scanResult: updated);
  }

  /// Sets level of treatment on scan result during human verification
  void setTreatmentLevel(String? level) {
    if (state.scanResult == null) return;
    final clean = (level == null || level.trim().isEmpty || level.trim() == 'none') ? null : level.trim();
    final updated = state.scanResult!.copyWith(
      treatmentLevel: clean,
      clearTreatmentLevel: clean == null,
    );
    state = state.copyWith(scanResult: updated);
  }

  /// Updates clinical notes (Station 6) on scan result
  void updateClinicalNotes(String? notes) {
    if (state.scanResult == null) return;
    final clean = (notes == null || notes.trim().isEmpty) ? null : notes.trim();
    final updated = state.scanResult!.copyWith(
      clinicalNotes: clean,
      clearClinicalNotes: clean == null,
    );
    state = state.copyWith(scanResult: updated);
  }

  /// Updates relative type ('Husband', 'Father', 'Mother', 'Guardian', 'Other')
  void updateRelativeType(String type) {
    if (state.scanResult == null) return;
    final updatedDemo = Map<String, dynamic>.from(state.scanResult!.demographics);
    updatedDemo['relativeType'] = type;
    state = state.copyWith(
      scanResult: state.scanResult!.copyWith(demographics: updatedDemo),
    );
  }

  /// Updates station dates on scan result
  void updateStationDate(String field, String? dateStr) {
    if (state.scanResult == null) return;
    final clean = (dateStr == null || dateStr.trim().isEmpty) ? null : dateStr.trim();
    final updated = switch (field) {
      'intakeDate' => state.scanResult!.copyWith(
          intakeDate: clean,
          clearIntakeDate: clean == null,
          demographics: {
            ...state.scanResult!.demographics,
            'intakeDate': clean,
            'date': clean,
          },
        ),
      'anamnesisDate' => state.scanResult!.copyWith(
          anamnesisDate: clean,
          clearAnamnesisDate: clean == null,
          demographics: {
            ...state.scanResult!.demographics,
            'anamnesisDate': clean,
          },
        ),
      'examDate' => state.scanResult!.copyWith(examDate: clean, clearExamDate: clean == null),
      'treatmentDate' => state.scanResult!.copyWith(treatmentDate: clean, clearTreatmentDate: clean == null),
      'conclusionDate' => state.scanResult!.copyWith(conclusionDate: clean, clearConclusionDate: clean == null),
      'labTestDate' => state.scanResult!.copyWith(labTestDate: clean, clearLabTestDate: clean == null),
      'outtakeDate' => state.scanResult!.copyWith(outtakeDate: clean, clearOuttakeDate: clean == null),
      _ => state.scanResult!,
    };
    state = state.copyWith(scanResult: updated);
  }

  /// Synchronizes all 6 station dates simultaneously
  void syncAllStationDates(String? dateStr) {
    if (state.scanResult == null) return;
    final clean = (dateStr == null || dateStr.trim().isEmpty) ? null : dateStr.trim();
    final updated = state.scanResult!.copyWith(
      intakeDate: clean,
      clearIntakeDate: clean == null,
      anamnesisDate: clean,
      clearAnamnesisDate: clean == null,
      examDate: clean,
      clearExamDate: clean == null,
      treatmentDate: clean,
      clearTreatmentDate: clean == null,
      conclusionDate: clean,
      clearConclusionDate: clean == null,
      labTestDate: clean,
      clearLabTestDate: clean == null,
      outtakeDate: clean,
      clearOuttakeDate: clean == null,
      demographics: {
        ...state.scanResult!.demographics,
        'intakeDate': clean,
        'date': clean,
        'anamnesisDate': clean,
      },
    );
    state = state.copyWith(scanResult: updated);
  }

  /// Commits verified scanned patient and clinical record to SQLite
  Future<PatientModel?> confirmAndCommit({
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
  }) async {
    if (state.scanResult == null) return null;

    state = state.copyWith(isSaving: true, errorMessage: null, successMessage: null);
    try {
      final effectiveDoctor = primaryDoctorName ?? state.scanResult!.examiningDoctor;
      final effectiveAttending = attendingDoctorNames.isNotEmpty
          ? attendingDoctorNames
          : (state.scanResult!.attendingDoctors.isNotEmpty
              ? state.scanResult!.attendingDoctors
              : (effectiveDoctor != null ? [effectiveDoctor] : const <String>[]));

      final effectiveNurse = primaryNurseName ?? state.scanResult!.examiningNurse;
      final effectiveAttendingNurses = attendingNurseNames.isNotEmpty
          ? attendingNurseNames
          : (state.scanResult!.attendingNurses.isNotEmpty
              ? state.scanResult!.attendingNurses
              : (effectiveNurse != null ? [effectiveNurse] : const <String>[]));

      final savedPatient = await _repository.commitVerifiedScan(
        verifiedScan: state.scanResult!,
        campId: campId,
        campCode: campCode,
        userId: userId,
        userName: userName,
        userRole: userRole,
        deviceId: deviceId,
        primaryDoctorName: effectiveDoctor,
        attendingDoctorNames: effectiveAttending,
        primaryNurseName: effectiveNurse,
        attendingNurseNames: effectiveAttendingNurses,
        existingPatientUuid: state.reviewingPatientUuid,
        existingVisitId: state.reviewingVisitId,
        archiveItemId: state.activeArchiveItemId,
        page1ImageBytes: state.page1ImageBytes,
        page1ImagePath: state.isReviewingCommittedScan
            ? state.page1ImagePath
            : (state.page1ImagePath ?? state.page1Scan?.imagePath),
        page2ImageBytes: state.page2ImageBytes,
        page2ImagePath: state.isReviewingCommittedScan
            ? state.page2ImagePath
            : (state.page2ImagePath ?? state.page2Scan?.imagePath),
        reviewStatus: 'verified',
        preservePhotoArchive: true,
      );

      if (!mounted) return savedPatient;
      state = state.copyWith(
        isSaving: false,
        committedPatient: savedPatient,
        reviewingPatientUuid: savedPatient.id,
        successMessage: 'Patient ${savedPatient.patientId} verified & saved directly to local database!',
      );
      unawaited(loadOfflineQueue(campId: campId));
      return savedPatient;
    } on TokenIdConflictException catch (conflictErr) {
      if (!mounted) return null;
      state = state.copyWith(
        isSaving: false,
        isPatientIdConflict: true,
        patientIdConflictReason: conflictErr.message,
        errorMessage: conflictErr.message,
      );
      return null;
    } catch (e) {
      if (!mounted) return null;
      state = state.copyWith(
        isSaving: false,
        errorMessage: 'Failed to save scanned record: ${e.toString()}',
      );
      return null;
    }
  }

  /// Clears state to start a new scan while keeping offlineQueue and active background sync intact
  void resetScan() {
    state = OcrScanState(
      offlineQueue: state.offlineQueue,
      autoQueueDualPage: state.autoQueueDualPage,
      isQueueSyncing: state.isQueueSyncing,
      syncingQueueItemIds: state.syncingQueueItemIds,
      bulkSyncCompletedCount: state.bulkSyncCompletedCount,
      bulkSyncTotalCount: state.bulkSyncTotalCount,
    );
  }
}

final ocrRepositoryProvider = Provider<IOcrRepository>((ref) {
  return OcrRepository();
});

final ocrScanProvider = StateNotifierProvider<OcrScanViewModel, OcrScanState>((ref) {
  return OcrScanViewModel(repository: ref.watch(ocrRepositoryProvider));
});
