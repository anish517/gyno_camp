import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:gyno_camp/core/database/database_service.dart';
import 'package:gyno_camp/core/services/gemini_ocr_service.dart';
import 'package:gyno_camp/core/services/ocr_form_service.dart';
import 'package:gyno_camp/core/services/scan_photo_storage_service.dart';
import 'package:gyno_camp/models/ocr_scan_result_model.dart';
import 'package:gyno_camp/repositories/audit_repository.dart';
import 'package:gyno_camp/repositories/ocr_repository.dart';
import 'package:gyno_camp/repositories/patient_repository.dart';
import 'package:gyno_camp/viewmodels/ocr_scan_viewmodel.dart';
import 'package:image_picker/image_picker.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Valid 1x1 PNG bytes so Flutter's Image.memory renders cleanly in widget tests.
final Uint8List _validPngP1 = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
);

/// Valid 1x1 PNG bytes with an extra trailing chunk byte? Actually keep a
/// valid 1x1 PNG (red pixel) distinct from _validPngP1 so bytes differ reliably.
final Uint8List _validPngP2 = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
);

bool _bytesEqual(Uint8List a, Uint8List b) {
  if (a.length != b.length) return false;
  for (int i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

class _ConflictScenarioGeminiService extends GeminiOcrService {
  int extractCallCount = 0;
  String tokenId;
  bool treatSecondSlotAsDuplicatePage1 = false;

  _ConflictScenarioGeminiService({
    this.tokenId = '01267',
    this.treatSecondSlotAsDuplicatePage1 = false,
  });

  OcrScanResultModel _buildPage1({String? overrideToken}) {
    final tok = overrideToken ?? tokenId;
    return OcrScanResultModel(
      pageNumber: 1,
      detectedPage: 1,
      rawText: 'NEPAL GOVERNMENT MOHP FORM #$tok PAGE 1 ANAMNESIS',
      demographics: {
        'patientId': tok,
        'patientTokenId': tok,
        'firstName': 'SITA',
        'surname': 'TAMANG',
        'age': 38,
        'ward': '04',
        'intakeDate': '2083-08-10',
      },
      obstetrics: const {
        'deliveries': 2,
        'livingChildren': 2,
        'abortions': 0,
      },
      popStaging: const {},
      vitals: const {},
      diagnoses: const [],
      medications: const [],
      fieldConfidences: const {'firstName': 0.96},
      overallConfidence: 0.96,
      intakeDate: '2083-08-10',
      scannedAt: DateTime(2026, 12, 1),
    );
  }

  OcrScanResultModel _buildPage2({String? overrideToken}) {
    final tok = overrideToken ?? tokenId;
    return OcrScanResultModel(
      pageNumber: 2,
      detectedPage: 2,
      rawText: 'PHYSICAL EXAM & POP STAGING FORM #$tok PAGE 2 DIAGNOSES',
      demographics: {
        'patientId': tok,
        'patientTokenId': tok,
      },
      obstetrics: const {},
      popStaging: const {
        'anteriorStage': 1,
        'middleStage': 0,
        'posteriorStage': 0,
        'highestPopStage': 1,
      },
      vitals: const {'systolicBp': 120, 'diastolicBp': 80},
      diagnoses: const ['cystocele'],
      medications: const ['Iron Folic'],
      fieldConfidences: const {'popStaging': 0.95},
      overallConfidence: 0.95,
      scannedAt: DateTime(2026, 12, 1),
    );
  }

  @override
  Future<OcrScanResultModel> extractFromBytes(
    Uint8List rawBytes, {
    String imagePath = '',
    int pageNumber = 0,
  }) async {
    extractCallCount++;
    if (treatSecondSlotAsDuplicatePage1 || _bytesEqual(rawBytes, _validPngP1)) {
      return _buildPage1();
    }
    return _buildPage2();
  }

  @override
  Future<OcrScanResultModel> extractFromImage(
    XFile imageFile, {
    int pageNumber = 0,
  }) async {
    final bytes = await imageFile.readAsBytes();
    return extractFromBytes(
      bytes,
      imagePath: imageFile.path,
      pageNumber: pageNumber,
    );
  }
}

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  group('In-Place Offline Scan Conflict Repair', () {
    late Database db;
    late DatabaseService dbService;
    late AuditRepository auditRepo;
    late PatientRepository patientRepo;

    setUp(() async {
      db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
      dbService = DatabaseService();
      await dbService.initializeTestDb(db);
      auditRepo = AuditRepository(databaseService: dbService);
      patientRepo = PatientRepository(
        databaseService: dbService,
        auditRepository: auditRepo,
        enableCentralSync: false,
      );
      ScanPhotoStorageService.testDirectoryOverride = null;
    });

    tearDown(() async {
      ScanPhotoStorageService.testDirectoryOverride = null;
      await db.close();
    });

    test(
      'Repository updateOfflineScanQueueItemPhotos replaces wrong page in-place, preserves createdAt, cleans up superseded file, and resets CONFLICT to pending',
      () async {
        final tempDir = await Directory.systemTemp.createTemp(
          'gyno_conflict_repair_repo_',
        );
        addTearDown(() async {
          if (await tempDir.exists()) {
            await tempDir.delete(recursive: true);
          }
        });
        ScanPhotoStorageService.testDirectoryOverride = tempDir.path;

        final gemini = _ConflictScenarioGeminiService(tokenId: '01267');
        final repo = OcrRepository(
          databaseService: dbService,
          ocrService: const OcrFormService(),
          patientRepository: patientRepo,
          auditRepository: auditRepo,
          geminiService: gemini,
        );

        // Both slots receive Page 1 bytes -> duplicate page conflict upon sync
        final queued = await repo.enqueueOfflineScan(
          campId: 'camp-04',
          campCode: '4',
          page1Bytes: _validPngP1,
          page1Path: '01267_p1.png',
          page2Bytes: Uint8List.fromList(_validPngP1),
          page2Path: '01267_p1_dup.png',
          patientTokenHint: '01267',
          userId: 'usr-1',
          userName: 'Staff',
          userRole: 'DATA_TAKER',
          deviceId: 'dev-1',
        );
        final originalCreatedAt = queued.createdAt;
        final oldP2Path = queued.page2ImagePath!;
        expect(File(oldP2Path).existsSync(), isTrue);

        final syncedFirst = await repo.syncAndProcessAllOfflineScans(
          campId: 'camp-04',
        );
        expect(syncedFirst, 0);

        final afterFail = await repo.getOfflineScanQueueItemById(
          queued.id,
          includeImages: false,
        );
        expect(afterFail, isNotNull);
        expect(afterFail!.isConflict, isTrue);
        expect(afterFail.isPhotoVerificationConflict, isTrue);
        expect(afterFail.isTokenIdConflict, isFalse);
        expect(afterFail.errorMessage, contains('Duplicate page detected'));

        // Simulate a replaced format (.jpg vs old .png) so old path cleanup is also verified
        final jpgLikeBytes = Uint8List.fromList([0xFF, 0xD8, 0xFF, 1, 2, 3, 4]);
        final updated = await repo.updateOfflineScanQueueItemPhotos(
          id: queued.id,
          page1Bytes: _validPngP1,
          page1Path: afterFail.page1ImagePath,
          page2Bytes: jpgLikeBytes,
          page2Path: '01267_p2.jpg',
        );

        expect(updated, isNotNull);
        expect(updated!.id, queued.id);
        expect(updated.status, 'pending');
        expect(updated.errorMessage, isNull);
        expect(updated.createdAt, originalCreatedAt);

        final allRows = await repo.getOfflineScanQueueMetadata(campId: 'camp-04');
        expect(allRows.length, 1);

        // Superseded .png file for page 2 was deleted and new .jpg exists
        expect(File(oldP2Path).existsSync(), isFalse);
        expect(File(updated.page2ImagePath!).existsSync(), isTrue);
        final loaded = await repo.loadOfflineScanPhotos(updated);
        expect(loaded.page1, equals(_validPngP1));
        expect(loaded.page2, equals(jpgLikeBytes));

        // Subsequent sync commits the repaired row cleanly using real valid PNGs
        await repo.updateOfflineScanQueueItemPhotos(
          id: queued.id,
          page1Bytes: _validPngP1,
          page1Path: '01267_p1.png',
          page2Bytes: _validPngP2,
          page2Path: '01267_p2.png',
        );
        final syncedSecond = await repo.syncAndProcessAllOfflineScans(
          campId: 'camp-04',
        );
        expect(syncedSecond, 1);

        final finalRows = await repo.getOfflineScanQueueMetadata(campId: 'camp-04');
        expect(finalRows.single.id, queued.id);
        expect(finalRows.single.isCompleted, isTrue);
        expect((await patientRepo.getPatientsByCamp('camp-04')).length, 1);
      },
    );

    test(
      'ViewModel loads photo conflict with 0 Gemini calls, preserves both images, pauses auto-queue during repair, and updates the SAME row in-place',
      () async {
        final gemini = _ConflictScenarioGeminiService(
          tokenId: '01267',
          treatSecondSlotAsDuplicatePage1: true,
        );
        final repo = OcrRepository(
          databaseService: dbService,
          ocrService: const OcrFormService(),
          patientRepository: patientRepo,
          auditRepository: auditRepo,
          geminiService: gemini,
        );
        final vm = OcrScanViewModel(
          repository: repo,
          patientRepository: patientRepo,
        );
        await vm.loadOfflineQueue(campId: 'camp-04');

        final queued = await repo.enqueueOfflineScan(
          campId: 'camp-04',
          campCode: '4',
          page1Bytes: _validPngP1,
          page2Bytes: Uint8List.fromList(_validPngP1),
          patientTokenHint: '01267',
          userId: 'usr-1',
          userName: 'Staff',
          userRole: 'DATA_TAKER',
          deviceId: 'dev-1',
        );
        await repo.syncAndProcessAllOfflineScans(campId: 'camp-04');
        await vm.loadOfflineQueue(campId: 'camp-04');

        final callsBeforeResolve = gemini.extractCallCount;
        final conflictItem = vm.state.pendingOfflineQueue.single;
        expect(conflictItem.isPhotoVerificationConflict, isTrue);

        // Clicking Resolve loads BOTH photos offline with ZERO Gemini calls
        final openedSplitScreen =
            await vm.processSingleOfflineQueueItem(conflictItem);
        expect(openedSplitScreen, isFalse);
        expect(gemini.extractCallCount, callsBeforeResolve);
        expect(vm.state.hasScanResult, isFalse);
        expect(vm.state.isRepairingOfflineQueueItem, isTrue);
        expect(vm.state.activeArchiveItemId, queued.id);
        expect(vm.state.page1ImageBytes, isNotNull);
        expect(vm.state.page2ImageBytes, isNotNull);

        // Replacing Slot 2 even with Instant Offline Queue Mode ON preserves repair context
        // and does NOT create a duplicate queue entry
        expect(vm.state.autoQueueDualPage, isTrue);
        await vm.stageCapturedImages(
          page2Bytes: _validPngP2,
          page2Path: '01267_page2.png',
          campId: 'camp-04',
          campCode: '4',
        );
        expect(vm.state.isRepairingOfflineQueueItem, isTrue);
        expect(vm.state.activeArchiveItemId, queued.id);
        expect(vm.state.page1ImageBytes, equals(_validPngP1));
        expect(vm.state.page2ImageBytes, equals(_validPngP2));
        expect(vm.state.offlineQueue.length, 1);

        // Saving updates the SAME row in-place and resets CONFLICT -> pending
        final updated = await vm.saveCurrentScanOffline(
          campId: 'camp-04',
          campCode: '4',
          userId: 'usr-1',
          userName: 'Staff',
          userRole: 'DATA_TAKER',
          deviceId: 'dev-1',
        );
        expect(updated, isNotNull);
        expect(updated!.id, queued.id);
        expect(updated.status, 'pending');
        expect(vm.state.isRepairingOfflineQueueItem, isFalse);
        expect(vm.state.activeArchiveItemId, isNull);
        expect(vm.state.offlineQueue.length, 1);
        expect(vm.state.pendingOfflineQueue.single.status, 'pending');
        expect(vm.state.pendingOfflineQueue.single.errorMessage, isNull);
      },
    );

    test(
      'ViewModel immediate digitization during conflict repair commits and marks the SAME queue item completed',
      () async {
        final gemini = _ConflictScenarioGeminiService(tokenId: '01268');
        final repo = OcrRepository(
          databaseService: dbService,
          ocrService: const OcrFormService(),
          patientRepository: patientRepo,
          auditRepository: auditRepo,
          geminiService: gemini,
        );
        final vm = OcrScanViewModel(
          repository: repo,
          patientRepository: patientRepo,
        );

        final queued = await repo.enqueueOfflineScan(
          campId: 'camp-04',
          campCode: '4',
          page1Bytes: _validPngP1,
          page2Bytes: Uint8List.fromList(_validPngP1),
          patientTokenHint: '01268',
          userId: 'usr-1',
          userName: 'Staff',
          userRole: 'DATA_TAKER',
          deviceId: 'dev-1',
        );
        await repo.syncAndProcessAllOfflineScans(campId: 'camp-04');
        await vm.loadOfflineQueue(campId: 'camp-04');

        final conflictItem = vm.state.pendingOfflineQueue.single;
        await vm.processSingleOfflineQueueItem(conflictItem);
        await vm.stageCapturedImages(
          page2Bytes: _validPngP2,
          campId: 'camp-04',
          campCode: '4',
        );

        final extractedOk = await vm.extractCurrentSlotsNow(
          campId: 'camp-04',
          campCode: '4',
        );
        expect(extractedOk, isTrue);
        expect(vm.state.hasScanResult, isTrue);
        expect(vm.state.activeArchiveItemId, queued.id);

        final patient = await vm.confirmAndCommit(
          campId: 'camp-04',
          campCode: '4',
          userId: 'usr-1',
          userName: 'Staff',
          deviceId: 'dev-1',
        );
        await vm.loadOfflineQueue(campId: 'camp-04');
        expect(patient, isNotNull);
        expect(vm.state.pendingOfflineQueue, isEmpty);
        expect(vm.state.completedScanArchive.single.id, queued.id);
        expect(vm.state.completedScanArchive.single.committedPatientUuid, patient!.id);
        expect(vm.state.isRepairingOfflineQueueItem, isFalse);
      },
    );

    test(
      'ViewModel Token ID conflict still opens Split-Screen Review with 0 extra Gemini calls and commits cleanly',
      () async {
        final gemini = _ConflictScenarioGeminiService(tokenId: '00105');
        final repo = OcrRepository(
          databaseService: dbService,
          ocrService: const OcrFormService(),
          patientRepository: patientRepo,
          auditRepository: auditRepo,
          geminiService: gemini,
        );

        final item1 = await repo.enqueueOfflineScan(
          campId: 'camp-04',
          campCode: '4',
          page1Bytes: _validPngP1,
          page2Bytes: _validPngP2,
          userId: 'usr-1',
          userName: 'Staff',
          userRole: 'DATA_TAKER',
          deviceId: 'dev-1',
        );
        await Future<void>.delayed(const Duration(milliseconds: 5));
        final item2 = await repo.enqueueOfflineScan(
          campId: 'camp-04',
          campCode: '4',
          page1Bytes: _validPngP1,
          page2Bytes: _validPngP2,
          userId: 'usr-1',
          userName: 'Staff',
          userRole: 'DATA_TAKER',
          deviceId: 'dev-1',
        );

        final synced = await repo.syncAndProcessAllOfflineScans(campId: 'camp-04');
        expect(synced, 1);

        final vm = OcrScanViewModel(
          repository: repo,
          patientRepository: patientRepo,
        );
        await vm.loadOfflineQueue(campId: 'camp-04');

        final q2 = vm.state.pendingOfflineQueue.firstWhere((i) => i.id == item2.id);
        expect(q2.isConflict, isTrue);
        expect(q2.isTokenIdConflict, isTrue);
        expect(q2.isPhotoVerificationConflict, isFalse);

        final callsBeforeOpen = gemini.extractCallCount;
        final openedSplitScreen = await vm.processSingleOfflineQueueItem(q2);
        expect(openedSplitScreen, isTrue);
        expect(gemini.extractCallCount, callsBeforeOpen);
        expect(vm.state.isPatientIdConflict, isTrue);
        expect(vm.state.isRepairingOfflineQueueItem, isFalse);

        vm.updateDemographic('patientId', '00106', campId: 'camp-04', campCode: '4');
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(vm.state.isPatientIdConflict, isFalse);

        final committed = await vm.confirmAndCommit(
          campId: 'camp-04',
          campCode: '4',
          userId: 'usr-1',
          userName: 'Staff',
          deviceId: 'dev-1',
        );
        await vm.loadOfflineQueue(campId: 'camp-04');
        expect(committed, isNotNull);
        expect(committed!.patientId, '00106');
        expect(vm.state.pendingOfflineQueue, isEmpty);
        expect(vm.state.completedScanArchive.map((e) => e.id), containsAll([item1.id, item2.id]));
      },
    );

    test(
      'Deleting the active conflicted item exits repair mode and clears staged slots cleanly',
      () async {
        final gemini = _ConflictScenarioGeminiService(
          tokenId: '01269',
          treatSecondSlotAsDuplicatePage1: true,
        );
        final repo = OcrRepository(
          databaseService: dbService,
          ocrService: const OcrFormService(),
          patientRepository: patientRepo,
          auditRepository: auditRepo,
          geminiService: gemini,
        );
        final vm = OcrScanViewModel(
          repository: repo,
          patientRepository: patientRepo,
        );

        final queued = await repo.enqueueOfflineScan(
          campId: 'camp-04',
          campCode: '4',
          page1Bytes: _validPngP1,
          page2Bytes: _validPngP1,
          userId: 'usr-1',
          userName: 'Staff',
          userRole: 'DATA_TAKER',
          deviceId: 'dev-1',
        );
        await repo.syncAndProcessAllOfflineScans(campId: 'camp-04');
        await vm.loadOfflineQueue(campId: 'camp-04');

        await vm.processSingleOfflineQueueItem(vm.state.pendingOfflineQueue.single);
        expect(vm.state.isRepairingOfflineQueueItem, isTrue);
        expect(vm.state.hasAnyCapturedImage, isTrue);

        await vm.deleteOfflineQueueItem(queued.id);
        expect(vm.state.isRepairingOfflineQueueItem, isFalse);
        expect(vm.state.activeArchiveItemId, isNull);
        expect(vm.state.hasAnyCapturedImage, isFalse);
        expect(vm.state.pendingOfflineQueue, isEmpty);
      },
    );
  });
}
