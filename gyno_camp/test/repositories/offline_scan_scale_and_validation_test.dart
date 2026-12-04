import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:gyno_camp/core/database/database_service.dart';
import 'package:gyno_camp/core/database/database_tables.dart';
import 'package:gyno_camp/core/services/gemini_ocr_service.dart';
import 'package:gyno_camp/core/services/scan_photo_storage_service.dart';
import 'package:gyno_camp/core/utils/form_page_identifier.dart';
import 'package:gyno_camp/repositories/audit_repository.dart';
import 'package:gyno_camp/repositories/ocr_repository.dart';
import 'package:gyno_camp/repositories/patient_repository.dart';
import 'package:gyno_camp/viewmodels/ocr_scan_viewmodel.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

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

  group('1,000+ Offline Scan Queue Scale & Persistent Disk Storage', () {
    test('metadata-only query loads 1,200 queued scans without Base64 blobs in RAM and hydrates individual photos lazily', () async {
      final ocrRepo = OcrRepository(
        databaseService: dbService,
        patientRepository: patientRepo,
        auditRepository: auditRepo,
      );

      final fakeP1Bytes = Uint8List.fromList([0xFF, 0xD8, 0xFF, 1, 2, 3, 4, 5]);
      final fakeP2Bytes = Uint8List.fromList([0xFF, 0xD8, 0xFF, 6, 7, 8, 9, 10]);
      final p1B64 = base64Encode(fakeP1Bytes);
      final p2B64 = base64Encode(fakeP2Bytes);
      final now = DateTime(2026, 12, 1, 10, 0).toIso8601String();

      await db.transaction((txn) async {
        final batch = txn.batch();
        for (int i = 1; i <= 1200; i++) {
          final token = i.toString().padLeft(5, '0');
          batch.insert(DatabaseTables.tableOfflineScanQueue, {
            'id': 'offscan-scale-$token',
            'camp_id': 'camp-scale',
            'camp_code': 'SC1',
            'page1_image_base64': p1B64,
            'page2_image_base64': p2B64,
            'patient_token_hint': token,
            'status': i % 100 == 0 ? 'conflict' : 'pending',
            'review_status': 'pending',
            'error_message': i % 100 == 0 ? 'Sample conflict' : null,
            'created_by_user_id': 'usr-1',
            'created_by_user_name': 'Field Staff',
            'created_by_user_role': 'DATA_TAKER',
            'device_id': 'dev-1',
            'tenant_id': 'tenant_default',
            'created_at': now,
            'updated_at': now,
          });
        }
        await batch.commit(noResult: true);
      });

      final metaItems = await ocrRepo.getOfflineScanQueueMetadata(campId: 'camp-scale');
      expect(metaItems.length, 1200);
      // Zero Base64 blobs loaded into RAM during metadata listing
      expect(metaItems.first.page1ImageBase64, isNull);
      expect(metaItems.first.page2ImageBase64, isNull);
      expect(metaItems.first.hasPage1, isTrue);
      expect(metaItems.first.hasPage2, isTrue);
      expect(metaItems.last.hasPage1, isTrue);

      // Lazy on-demand hydration loads exact bytes for a single item
      final photos = await ocrRepo.loadOfflineScanPhotos(metaItems[500]);
      expect(photos.page1, equals(fakeP1Bytes));
      expect(photos.page2, equals(fakeP2Bytes));
    });

    test('native managed disk storage writes JPEGs outside SQLite, supports swap, and cleans up files on delete', () async {
      final tempDir = await Directory.systemTemp.createTemp('gyno_offline_scans_test_');
      addTearDown(() async {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });
      ScanPhotoStorageService.testDirectoryOverride = tempDir.path;

      final ocrRepo = OcrRepository(
        databaseService: dbService,
        patientRepository: patientRepo,
        auditRepository: auditRepo,
      );

      final bytesP1 = Uint8List.fromList([0xFF, 0xD8, 0xFF, 11, 22, 33]);
      final bytesP2 = Uint8List.fromList([0xFF, 0xD8, 0xFF, 44, 55, 66]);

      final queued = await ocrRepo.enqueueOfflineScan(
        campId: 'camp-disk',
        campCode: 'DSK',
        page1Bytes: bytesP1,
        page1Path: '00042_page1.jpg',
        page2Bytes: bytesP2,
        page2Path: '00042_page2.jpg',
        userId: 'usr-1',
        userName: 'Field Staff',
        userRole: 'DATA_TAKER',
        deviceId: 'dev-1',
      );

      // Stored as managed files on disk with NULL Base64 columns in SQLite
      expect(queued.page1ImageBase64, isNull);
      expect(queued.page2ImageBase64, isNull);
      expect(ScanPhotoStorageService.isManagedPhotoPath(queued.page1ImagePath), isTrue);
      expect(ScanPhotoStorageService.isManagedPhotoPath(queued.page2ImagePath), isTrue);
      expect(File(queued.page1ImagePath!).existsSync(), isTrue);
      expect(File(queued.page2ImagePath!).existsSync(), isTrue);
      expect(queued.resolvedFormNumber, '00042');

      // Lazy photo loading reads exact bytes from disk
      final loaded = await ocrRepo.loadOfflineScanPhotos(queued);
      expect(loaded.page1, equals(bytesP1));
      expect(loaded.page2, equals(bytesP2));

      // Atomic SQL swap reverses disk paths without Base64 RAM overhead
      await ocrRepo.swapOfflineQueueItemPages(queued.id);
      final afterSwap = await ocrRepo.getOfflineScanQueueItemById(queued.id, includeImages: false);
      expect(afterSwap, isNotNull);
      final swappedPhotos = await ocrRepo.loadOfflineScanPhotos(afterSwap!);
      expect(swappedPhotos.page1, equals(bytesP2));
      expect(swappedPhotos.page2, equals(bytesP1));

      // Deleting page 1 removes only page 1's managed disk file
      final p1PathToDelete = afterSwap.page1ImagePath!;
      final p2PathToKeep = afterSwap.page2ImagePath!;
      await ocrRepo.deleteScanPhoto(queued.id, pageNumber: 1);
      expect(File(p1PathToDelete).existsSync(), isFalse);
      expect(File(p2PathToKeep).existsSync(), isTrue);

      // Deleting queue item cleans up remaining managed file
      await ocrRepo.deleteOfflineScanQueueItem(queued.id);
      expect(File(p2PathToKeep).existsSync(), isFalse);
    });
  });

  group('Strict Non-Yellow-Form & Blank Form Rejection', () {
    test('GeminiOcrService preserves detectedPage == 0 and bulk sync pauses non-Yellow-Form as CONFLICT without committing', () async {
      final mockHttp = MockClient((request) async {
        return http.Response(
          jsonEncode({
            'success': true,
            'text': jsonEncode({
              'detectedPage': 0,
              'formPageCode': null,
              'demographics': {},
              'obstetrics': {},
              'vitals': {},
              'popStaging': {},
              'diagnoses': [],
              'medications': [],
              'counseling': [],
            }),
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      final gemini = GeminiOcrService(
        httpClient: mockHttp,
        baseUrl: 'http://localhost:8080',
        deviceFingerprint: 'fp-test',
        deviceSecret: 'sec-test',
      );
      final ocrRepo = OcrRepository(
        databaseService: dbService,
        patientRepository: patientRepo,
        auditRepository: auditRepo,
        geminiService: gemini,
      );

      final directScan = await gemini.extractFromBytes(
        Uint8List.fromList([0xFF, 0xD8, 0xFF, 1, 2, 3]),
        pageNumber: 1,
      );
      expect(directScan.detectedPage, 0);
      expect(FormPageIdentity.inferPageNumber(directScan), 0);

      final queued = await ocrRepo.enqueueOfflineScan(
        campId: 'camp-reject',
        campCode: 'REJ',
        page1Bytes: Uint8List.fromList([0xFF, 0xD8, 0xFF, 1, 2, 3]),
        page2Bytes: Uint8List.fromList([0xFF, 0xD8, 0xFF, 4, 5, 6]),
        userId: 'usr-1',
        userName: 'Field Staff',
        userRole: 'DATA_TAKER',
        deviceId: 'dev-1',
      );

      final syncedCount = await ocrRepo.syncAndProcessAllOfflineScansResumable(
        campId: 'camp-reject',
      );
      expect(syncedCount, 0);

      final updated = await ocrRepo.getOfflineScanQueueItemById(queued.id, includeImages: false);
      expect(updated?.status, 'conflict');
      expect(updated?.errorMessage, contains('Yellow Form'));

      final patients = await patientRepo.getPatientsByCamp('camp-reject');
      expect(patients, isEmpty);
    });

    test('Completely blank/unreadable Yellow Form pauses as CONFLICT instead of creating an empty patient', () async {
      final mockHttp = MockClient((request) async {
        final reqJson = jsonDecode(request.body) as Map<String, dynamic>;
        final pageNo = reqJson['pageNumber'] as int;
        return http.Response(
          jsonEncode({
            'success': true,
            'text': jsonEncode({
              'detectedPage': pageNo,
              'formPageCode': 'P$pageNo',
              'demographics': {},
              'obstetrics': {},
              'vitals': {},
              'popStaging': {},
              'diagnoses': [],
              'medications': [],
              'counseling': [],
            }),
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      final ocrRepo = OcrRepository(
        databaseService: dbService,
        patientRepository: patientRepo,
        auditRepository: auditRepo,
        geminiService: GeminiOcrService(
          httpClient: mockHttp,
          baseUrl: 'http://localhost:8080',
          deviceFingerprint: 'fp-test',
          deviceSecret: 'sec-test',
        ),
      );

      final queued = await ocrRepo.enqueueOfflineScan(
        campId: 'camp-blank',
        campCode: 'BLK',
        page1Bytes: Uint8List.fromList([0xFF, 0xD8, 0xFF, 1, 2, 3]),
        page2Bytes: Uint8List.fromList([0xFF, 0xD8, 0xFF, 4, 5, 6]),
        userId: 'usr-1',
        userName: 'Field Staff',
        userRole: 'DATA_TAKER',
        deviceId: 'dev-1',
      );

      final syncedCount = await ocrRepo.syncAndProcessAllOfflineScansResumable(
        campId: 'camp-blank',
      );
      expect(syncedCount, 0);

      final updated = await ocrRepo.getOfflineScanQueueItemById(queued.id, includeImages: false);
      expect(updated?.status, 'conflict');
      expect(updated?.errorMessage, contains('No readable patient or clinical data'));

      final patients = await patientRepo.getPatientsByCamp('camp-blank');
      expect(patients, isEmpty);
    });

    test('Offline ML Kit text classifier accurately detects Page 1, banner-free Page 2, Token, and non-Yellow-Form photos', () {
      const p1Text = '''
WOMEN FOR WOMEN SODESI
PATIENT REGISTRATION & ANAMNESIS — PAGE 1 (FRONT)
Token: 00123 P1
SECTION A: PATIENT DEMOGRAPHICS
First Name: SITA  Surname: THAPA
SECTION B: REASON FOR GYNOCAMP & CONSENT
STATION 1: ANAMNESIS & OBSTETRIC HISTORY
''';
      final c1 = FormPageIdentity.classifyOfflineYellowFormText(p1Text);
      expect(c1.isYellowForm, isTrue);
      expect(c1.detectedPage, 1);
      expect(c1.formNumber, '00123');

      // Updated Page 2 without logo/banner (only Token + P2 + Stations 2-6)
      const p2Text = '''
Token: 00123 P2
STATION 2: POP & PHYSICAL EXAMINATION
POP Compartment Staging
STATION 3: POINT-OF-CARE LABS, VITALS & ECG
STATION 4: CONFIRMED DIAGNOSES
STATION 5: TREATMENT & PRESCRIPTIONS
''';
      final c2 = FormPageIdentity.classifyOfflineYellowFormText(p2Text);
      expect(c2.isYellowForm, isTrue);
      expect(c2.detectedPage, 2);
      expect(c2.formNumber, '00123');

      const receiptText = '''
SUPERMART RECEIPT
2x Milk Rs 120
1x Bread Rs 65
Total Rs 185
Thank you for shopping!
''';
      final cNonForm = FormPageIdentity.classifyOfflineYellowFormText(receiptText);
      expect(cNonForm.isYellowForm, isFalse);
      expect(cNonForm.detectedPage, 0);

      final cEmpty = FormPageIdentity.classifyOfflineYellowFormText('   ');
      expect(cEmpty.isYellowForm, isFalse);
      expect(cEmpty.detectedPage, 0);
    });
  });

  group('Resumable Bulk Sync: Crash Recovery, 429 Backoff & Pause', () {
    test('recovers stuck processing rows, retries HTTP 429 with backoff, and respects Pause cancellation', () async {
      int callCount = 0;
      final mockHttp = MockClient((request) async {
        callCount++;
        // Simulate HTTP 429 rate-limit on the very first call
        if (callCount == 1) {
          return http.Response(
            jsonEncode({
              'success': false,
              'code': 'RATE_LIMITED',
              'retryAfterSeconds': 2,
              'error': 'OCR rate limit reached for this device.',
            }),
            429,
            headers: {
              'content-type': 'application/json',
              'retry-after': '2',
            },
          );
        }

        final body = jsonDecode(request.body) as Map<String, dynamic>;
        final pageNo = body['pageNumber'] as int;
        final imgBytes = base64Decode(body['imageBase64'] as String);
        final tokenNum = imgBytes.last.toString().padLeft(5, '0');
        return http.Response(
          jsonEncode({
            'success': true,
            'text': jsonEncode({
              'detectedPage': pageNo,
              'formPageCode': '$tokenNum-P$pageNo',
              'demographics': pageNo == 1
                  ? {
                      'patientTokenId': tokenNum,
                      'firstName': 'Patient$tokenNum',
                      'surname': 'Thapa',
                      'age': 34,
                    }
                  : {
                      'patientTokenId': tokenNum,
                    },
              'obstetrics': {},
              'vitals': pageNo == 2 ? {'systolicBp': 120, 'diastolicBp': 80} : {},
              'popStaging': {},
              'diagnoses': pageNo == 2 ? ['cystitis'] : [],
              'medications': [],
              'counseling': [],
            }),
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      final ocrRepo = OcrRepository(
        databaseService: dbService,
        patientRepository: patientRepo,
        auditRepository: auditRepo,
        geminiService: GeminiOcrService(
          httpClient: mockHttp,
          baseUrl: 'http://localhost:8080',
          deviceFingerprint: 'fp-test',
          deviceSecret: 'sec-test',
        ),
      );

      final q1 = await ocrRepo.enqueueOfflineScan(
        campId: 'camp-sync',
        campCode: 'SYN',
        page1Bytes: Uint8List.fromList([0xFF, 0xD8, 0xFF, 1]),
        page2Bytes: Uint8List.fromList([0xFF, 0xD8, 0xFF, 1]),
        userId: 'usr-1',
        userName: 'Field Staff',
        userRole: 'DATA_TAKER',
        deviceId: 'dev-1',
      );
      final q2 = await ocrRepo.enqueueOfflineScan(
        campId: 'camp-sync',
        campCode: 'SYN',
        page1Bytes: Uint8List.fromList([0xFF, 0xD8, 0xFF, 2]),
        page2Bytes: Uint8List.fromList([0xFF, 0xD8, 0xFF, 2]),
        userId: 'usr-1',
        userName: 'Field Staff',
        userRole: 'DATA_TAKER',
        deviceId: 'dev-1',
      );
      await ocrRepo.enqueueOfflineScan(
        campId: 'camp-sync',
        campCode: 'SYN',
        page1Bytes: Uint8List.fromList([0xFF, 0xD8, 0xFF, 3]),
        page2Bytes: Uint8List.fromList([0xFF, 0xD8, 0xFF, 3]),
        userId: 'usr-1',
        userName: 'Field Staff',
        userRole: 'DATA_TAKER',
        deviceId: 'dev-1',
      );

      // Simulate crash leaving q1 stuck in 'processing'
      await db.update(
        DatabaseTables.tableOfflineScanQueue,
        {'status': 'processing'},
        where: 'id = ?',
        whereArgs: [q1.id],
      );

      final statusMessages = <String>[];
      int completedObserved = 0;
      bool pauseNow = false;

      // Pause right after 1st item completes
      final firstPass = await ocrRepo.syncAndProcessAllOfflineScansResumable(
        campId: 'camp-sync',
        concurrency: 1,
        isCancelled: () => pauseNow,
        retryDelayOverride: (_, _) => Duration.zero,
        onProgress: (completed, total, itemId, updatedItem, statusMsg) {
          if (statusMsg != null) statusMessages.add(statusMsg);
          if (completed > completedObserved) {
            completedObserved = completed;
            if (completed >= 1) pauseNow = true;
          }
        },
      );

      expect(firstPass, 1);
      expect(statusMessages.any((m) => m.contains('auto-resuming')), isTrue);
      // Remaining 2 items stayed cleanly pending (not marked failed!)
      final midQueue = await ocrRepo.getOfflineScanQueueMetadata(campId: 'camp-sync');
      expect(midQueue.where((i) => i.status == 'completed').length, 1);
      expect(midQueue.where((i) => i.status == 'pending').length, 2);
      expect(midQueue.where((i) => i.status == 'failed').length, 0);

      // Resume and finish remaining 2 scans concurrently
      final secondPass = await ocrRepo.syncAndProcessAllOfflineScansResumable(
        campId: 'camp-sync',
        concurrency: 2,
        retryDelayOverride: (_, _) => Duration.zero,
      );
      expect(secondPass, 2);

      final finalQueue = await ocrRepo.getOfflineScanQueueMetadata(campId: 'camp-sync');
      expect(finalQueue.where((i) => i.status == 'completed').length, 3);
      expect(
        finalQueue.firstWhere((i) => i.id == q2.id).committedPatientName,
        contains('Patient00002'),
      );
    });

    test('retries transient HTTP 504 once and surfaces explicit status-504 error if gateway keeps timing out', () async {
      int transientCalls = 0;
      final transientMock = MockClient((request) async {
        transientCalls++;
        if (transientCalls == 1) {
          return http.Response('<html>504 Gateway Time-out</html>', 504);
        }
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        final pageNo = body['pageNumber'] as int;
        return http.Response(
          jsonEncode({
            'success': true,
            'text': jsonEncode({
              'detectedPage': pageNo,
              'formPageCode': '00777-P$pageNo',
              'demographics': pageNo == 1
                  ? {
                      'patientTokenId': '00777',
                      'firstName': 'Gita',
                      'surname': 'Karki',
                      'age': 40,
                    }
                  : {'patientTokenId': '00777'},
              'obstetrics': {},
              'vitals': pageNo == 2 ? {'systolicBp': 120, 'diastolicBp': 80} : {},
              'popStaging': {},
              'diagnoses': [],
              'medications': [],
              'counseling': [],
            }),
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      final repoTransient = OcrRepository(
        databaseService: dbService,
        patientRepository: patientRepo,
        auditRepository: auditRepo,
        geminiService: GeminiOcrService(
          httpClient: transientMock,
          baseUrl: 'http://213.163.200.92',
          deviceFingerprint: 'fp-test',
          deviceSecret: '0123456789abcdef0123456789abcdef',
        ),
      );

      final qOk = await repoTransient.enqueueOfflineScan(
        campId: 'camp-504',
        campCode: '2',
        page1Bytes: Uint8List.fromList([0xFF, 0xD8, 0xFF, 7]),
        page2Bytes: Uint8List.fromList([0xFF, 0xD8, 0xFF, 8]),
        userId: 'usr-1',
        userName: 'Field Staff',
        userRole: 'DATA_TAKER',
        deviceId: 'dev-1',
      );
      final retryMsgs = <String>[];
      final okCount = await repoTransient.syncAndProcessAllOfflineScansResumable(
        campId: 'camp-504',
        concurrency: 1,
        retryDelayOverride: (_, _) => Duration.zero,
        onProgress: (_, _, _, _, msg) {
          if (msg != null) retryMsgs.add(msg);
        },
      );
      expect(okCount, 1);
      expect(retryMsgs.any((m) => m.contains('retrying once')), isTrue);
      final qOkAfter = await repoTransient.getOfflineScanQueueItemById(qOk.id, includeImages: false);
      expect(qOkAfter?.isCompleted, isTrue);

      // Persistent 504 -> fails cleanly after 1 auto-retry and surfaces explicit 504 message
      final persistentRepo = OcrRepository(
        databaseService: dbService,
        patientRepository: patientRepo,
        auditRepository: auditRepo,
        geminiService: GeminiOcrService(
          httpClient: MockClient((_) async => http.Response('<html>504 Gateway Time-out</html>', 504)),
          baseUrl: 'http://213.163.200.92',
          deviceFingerprint: 'fp-test',
          deviceSecret: '0123456789abcdef0123456789abcdef',
        ),
      );
      final qFail = await persistentRepo.enqueueOfflineScan(
        campId: 'camp-504-fail',
        campCode: '2',
        page1Bytes: Uint8List.fromList([0xFF, 0xD8, 0xFF, 9]),
        userId: 'usr-1',
        userName: 'Field Staff',
        userRole: 'DATA_TAKER',
        deviceId: 'dev-1',
      );
      final failCount = await persistentRepo.syncAndProcessAllOfflineScansResumable(
        campId: 'camp-504-fail',
        concurrency: 1,
        retryDelayOverride: (_, _) => Duration.zero,
      );
      expect(failCount, 0);
      final qFailAfter = await persistentRepo.getOfflineScanQueueItemById(qFail.id, includeImages: false);
      expect(qFailAfter?.status, 'failed');
      expect(qFailAfter?.errorMessage, contains('504'));

      final vm = OcrScanViewModel(
        repository: persistentRepo,
        patientRepository: patientRepo,
      );
      await vm.loadOfflineQueue(campId: 'camp-504-fail');
      await vm.syncAllOfflineScans();
      expect(vm.state.errorMessage, contains('504'));
      expect(vm.state.errorMessage, isNot(contains('check Internet connection')));

      await vm.processSingleOfflineQueueItem(vm.state.pendingOfflineQueue.single);
      expect(vm.state.errorMessage, contains('HTTP 504'));
      expect(vm.state.errorMessage, isNot(contains('check Internet connection')));
    });
  });
}
