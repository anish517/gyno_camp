import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:gyno_camp/core/constants/app_constants.dart';
import 'package:gyno_camp/core/database/database_service.dart';
import 'package:gyno_camp/core/database/database_tables.dart';
import 'package:gyno_camp/core/services/central_api_service.dart';
import 'package:gyno_camp/core/services/http_central_api_service.dart';
import 'package:gyno_camp/core/services/network_connectivity_service.dart';
import 'package:gyno_camp/core/services/session_service.dart';
import 'package:gyno_camp/models/camp_model.dart';
import 'package:gyno_camp/models/clinical_visit_model.dart';
import 'package:gyno_camp/models/lookup_item_model.dart';
import 'package:gyno_camp/models/patient_model.dart';
import 'package:gyno_camp/models/sync_payload_model.dart';
import 'package:gyno_camp/repositories/audit_repository.dart';
import 'package:gyno_camp/repositories/patient_repository.dart';
import 'package:gyno_camp/repositories/sync_repository.dart';
import 'package:gyno_camp/viewmodels/clinical_assessment_viewmodel.dart';
import 'package:gyno_camp/viewmodels/patient_registration_viewmodel.dart';
import 'package:gyno_camp/viewmodels/sync_viewmodel.dart';

import '../../bin/server.dart';

/// Isolated [DatabaseService] backed by its own [Database] handle so two
/// simulated devices can run pushes/pulls concurrently in the same isolate.
class _IsolatedDatabaseService implements DatabaseService {
  final Database _ownedDb;
  final DatabaseService _helper = DatabaseService();

  _IsolatedDatabaseService._(this._ownedDb);

  static Future<_IsolatedDatabaseService> create(List<Database> tracked) async {
    final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    tracked.add(db);
    final svc = _IsolatedDatabaseService._(db);
    // Temporarily use DatabaseService schema creation on this standalone handle
    await svc.initializeTestDb(db);
    return svc;
  }

  @override
  Future<Database> get database async => _ownedDb;

  @override
  Future<void> initializeTestDb(Database db) async {
    await _helper.initializeTestDb(db);
    _helper.setDatabaseForTesting(db);
  }

  @override
  Future<Set<String>> getDeletedCampIds(DatabaseExecutor executor) =>
      _helper.getDeletedCampIds(executor);

  @override
  Future<Set<String>> addDeletedCampIds(
    DatabaseExecutor executor,
    Iterable<String> campIds,
  ) =>
      _helper.addDeletedCampIds(executor, campIds);

  @override
  Future<void> removeDeletedCampId(DatabaseExecutor executor, String campId) =>
      _helper.removeDeletedCampId(executor, campId);

  @override
  Future<void> purgeConfirmedDeletedTombstones(
    DatabaseExecutor executor, {
    required String entityType,
    required List<String> pushedIds,
    required List<String>? confirmedIds,
  }) =>
      _helper.purgeConfirmedDeletedTombstones(
        executor,
        entityType: entityType,
        pushedIds: pushedIds,
        confirmedIds: confirmedIds,
      );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _SlowPullCentralApiService implements ICentralApiService {
  final Completer<void> pullStarted = Completer<void>();
  final Completer<void> allowPullResponse = Completer<void>();
  final List<PatientModel> serverPatients = [];
  final List<ClinicalVisitModel> serverVisits = [];
  final List<SyncPushPayload> recordedPushes = [];

  @override
  Future<bool> pingServer() async => true;

  @override
  Future<SyncPushResponse> pushDelta(SyncPushPayload payload) async {
    recordedPushes.add(payload);
    for (final p in payload.patients) {
      serverPatients.removeWhere((x) => x.id == p.id);
      serverPatients.add(p.copyWith(isSynced: true));
    }
    for (final v in payload.clinicalVisits) {
      serverVisits.removeWhere((x) => x.id == v.id);
      serverVisits.add(v.copyWith(isSynced: true));
    }
    return SyncPushResponse(
      success: true,
      serverTimestamp: DateTime.now().toUtc(),
      hasAuthoritativeServerTimestamp: true,
      syncedPatientIds: payload.patients.map((p) => p.id).toList(),
      syncedVisitIds: payload.clinicalVisits.map((v) => v.id).toList(),
    );
  }

  @override
  Future<SyncPullResponse> pullDelta({
    DateTime? since,
    required String deviceId,
  }) async {
    if (!pullStarted.isCompleted) {
      pullStarted.complete();
      await allowPullResponse.future;
    }
    return SyncPullResponse(
      success: true,
      serverTimestamp: DateTime.now().toUtc(),
      hasAuthoritativeServerTimestamp: true,
      patients: List<PatientModel>.from(serverPatients),
      clinicalVisits: List<ClinicalVisitModel>.from(serverVisits),
    );
  }

  @override
  List<ClinicalVisitModel> get serverStoredVisits => serverVisits;

  @override
  List<PatientModel> get serverStoredPatients => serverPatients;

  @override
  void setMockServerCamps(List<CampModel> camps) {}

  @override
  void setMockServerLookupItems(List<LookupItemModel> items) {}
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  group('Cross-Device Patient & Visit Update Sync Regression Tests', () {
    final openedDbs = <Database>[];

    setUp(() async {
      HttpCentralApiService.resetStaticStateForTest();
      SharedPreferences.setMockInitialValues({});
      await SessionService.getInstance(await SharedPreferences.getInstance());
    });

    tearDown(() async {
      for (final db in openedDbs) {
        if (db.isOpen) await db.close();
      }
      openedDbs.clear();
      HttpCentralApiService.resetStaticStateForTest();
    });

    test(
      'HttpCentralApiService.pullDelta serializes since in UTC (with Z) even when given a non-UTC DateTime',
      () async {
        Uri? capturedUri;
        final mockClient = MockClient((request) async {
          capturedUri = request.url;
          return http.Response(
            jsonEncode({
              'success': true,
              'server_timestamp': DateTime.now().toUtc().toIso8601String(),
              'camps': <dynamic>[],
              'users': <dynamic>[],
              'lookup_items': <dynamic>[],
              'patients': <dynamic>[],
              'clinical_visits': <dynamic>[],
            }),
            200,
          );
        });

        final api = HttpCentralApiService(
          baseUrl: 'http://127.0.0.1:8080',
          client: mockClient,
        );

        final localSince = DateTime(2026, 11, 30, 11, 38, 0);
        final res = await api.pullDelta(since: localSince, deviceId: 'dev-op-1');

        expect(capturedUri, isNotNull);
        final sentSince = capturedUri!.queryParameters['since']!;
        expect(sentSince, endsWith('Z'));
        expect(DateTime.parse(sentSince), equals(localSince.toUtc()));
        expect(res.hasAuthoritativeServerTimestamp, isTrue);
      },
    );

    test(
      'SyncRepository one-time UTC migration clears legacy local-time last_sync_at and stores UTC cursors going forward',
      () async {
        final dbService = await _IsolatedDatabaseService.create(openedDbs);
        final db = await dbService.database;
        final auditRepo = AuditRepository(databaseService: dbService);

        // Simulate pre-fix local-timezone cursor saved without Z
        await db.insert(
          DatabaseTables.tableMetadata,
          {
            'key': 'last_sync_at',
            'value': '2026-11-30T11:38:00.000',
            'updated_at': '2026-11-30T11:38:00.000',
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );

        final seenSinceParams = <DateTime?>[];
        final mockApi = MockClient((request) async {
          if (request.url.path == '/api/sync/pull') {
            final rawSince = request.url.queryParameters['since'];
            seenSinceParams.add(
              rawSince != null ? DateTime.parse(rawSince) : null,
            );
            return http.Response(
              jsonEncode({
                'success': true,
                'server_timestamp': '2026-11-30T06:00:00.000Z',
                'camps': <dynamic>[],
                'users': <dynamic>[],
                'lookup_items': <dynamic>[],
                'patients': <dynamic>[],
                'clinical_visits': <dynamic>[],
              }),
              200,
            );
          }
          return http.Response(jsonEncode({'success': true}), 200);
        });

        final api = HttpCentralApiService(
          baseUrl: 'http://127.0.0.1:8080',
          client: mockApi,
        );
        final syncRepo = SyncRepository(
          databaseService: dbService,
          centralApiService: api,
          auditRepository: auditRepo,
        );

        // First cycle after upgrade clears stale cursor so missed edits are recovered (since == null)
        await syncRepo.executeFullSyncCycle(
          deviceId: 'dev-chrome-01',
          userId: 'usr-01',
        );
        expect(seenSinceParams.first, isNull);

        // Persisted last_sync_at and server_sync_cursor are now explicit UTC (with Z)
        final lastRows = await db.query(
          DatabaseTables.tableMetadata,
          where: 'key = ?',
          whereArgs: ['last_sync_at'],
        );
        expect(lastRows.single['value'].toString(), endsWith('Z'));

        final cursorRows = await db.query(
          DatabaseTables.tableMetadata,
          where: 'key = ?',
          whereArgs: ['server_sync_cursor'],
        );
        expect(cursorRows.single['value'], '2026-11-30T06:00:00.000Z');

        // Second cycle uses UTC server_sync_cursor minus 60s safety overlap
        await syncRepo.executeFullSyncCycle(
          deviceId: 'dev-chrome-01',
          userId: 'usr-01',
        );
        expect(
          seenSinceParams[1],
          equals(DateTime.utc(2026, 11, 30, 5, 59, 0)),
        );
      },
    );

    test(
      'End-to-end 2-device sync via GynoCampSyncServer: Page 1 & Page 2 updates on Device 1 reflect on Device 2',
      () async {
        final server = GynoCampSyncServer(
          pgHost: '127.0.0.1',
          pgPort: 5432,
          pgDatabase: 'test',
          pgUsername: 'test',
          pgPassword: '',
        );
        final httpServer = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() async => httpServer.close(force: true));
        httpServer.listen((request) async {
          await server.handleRequest(request);
        });

        final baseUrl = 'http://127.0.0.1:${httpServer.port}';
        final api1 = HttpCentralApiService(baseUrl: baseUrl);
        final api2 = HttpCentralApiService(baseUrl: baseUrl);

        final dbSvc1 = await _IsolatedDatabaseService.create(openedDbs);
        final dbSvc2 = await _IsolatedDatabaseService.create(openedDbs);
        final db1 = await dbSvc1.database;
        final db2 = await dbSvc2.database;

        final audit1 = AuditRepository(databaseService: dbSvc1);
        final audit2 = AuditRepository(databaseService: dbSvc2);

        final patientRepo1 = PatientRepository(
          databaseService: dbSvc1,
          auditRepository: audit1,
          centralApiService: api1,
        );
        final patientRepo2 = PatientRepository(
          databaseService: dbSvc2,
          auditRepository: audit2,
          centralApiService: api2,
        );

        final syncRepo1 = SyncRepository(
          databaseService: dbSvc1,
          centralApiService: api1,
          auditRepository: audit1,
        );
        final syncRepo2 = SyncRepository(
          databaseService: dbSvc2,
          centralApiService: api2,
          auditRepository: audit2,
        );

        final camp = CampModel(
          id: 'camp-sync-e2e-1',
          campCode: '123',
          name: 'Aathrai Triveni Camp',
          district: 'Taplejung',
          municipality: 'Aathrai Triveni',
          ward: '02',
          venue: 'Health Post',
          startDate: DateTime(2026, 11, 20),
          endDate: DateTime(2026, 11, 30),
          status: CampStatus.open,
          createdAt: DateTime.now().toUtc().subtract(const Duration(hours: 2)),
          updatedAt: DateTime.now().toUtc().subtract(const Duration(hours: 2)),
        );
        await db1.insert(
          DatabaseTables.tableCamps,
          camp.toMap(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
        await db2.insert(
          DatabaseTables.tableCamps,
          camp.toMap(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );

        // Register initial patient & clinical visit on Device 1 (an hour ago)
        final initialPatient = await patientRepo1.registerPatient(
          PatientModel(
            id: 'pat-00111-uuid',
            patientId: '00111',
            campId: camp.id,
            campCode: camp.campCode,
            intakeDate: DateTime(2026, 11, 25),
            firstName: 'RADHA',
            surname: 'POUDEL',
            age: 42,
            mobile: '9800000111',
            district: 'Taplejung',
            municipality: 'Aathrai Triveni',
            ward: '02',
            reasonsForVisit: const ['something hanging out'],
            treatmentLevel: 'counseling',
            createdAt: DateTime.now().toUtc().subtract(const Duration(hours: 1)),
            createdByUserId: 'usr-1',
            createdByDeviceId: 'dev-opera-1',
          ),
          createdByUserId: 'usr-1',
          createdByUserName: 'Nurse',
          createdByUserRole: AppConstants.roleDataTaker,
          deviceId: 'dev-opera-1',
          pushToServer: false,
        );

        await patientRepo1.saveClinicalVisit(
          ClinicalVisitModel(
            id: 'vis-00111-uuid',
            patientId: initialPatient.patientId,
            campId: camp.id,
            visitDate: DateTime(2026, 11, 25),
            deliveries: 2,
            livingChildren: 2,
            abortions: 0,
            diagnoses: const ['stress incontinence'],
            treatmentLevel: 'counseling',
            outtakeNotes: 'Initial note',
            followUpNeeded: false,
            createdAt: DateTime.now().toUtc().subtract(const Duration(hours: 1)),
            createdByUserId: 'usr-1',
          ),
          createdByUserId: 'usr-1',
          deviceId: 'dev-opera-1',
          pushToServer: false,
        );

        // Both devices sync initially (so Device 2 now has a non-null last_sync_at!)
        await syncRepo1.executeFullSyncCycle(
          deviceId: 'dev-opera-1',
          userId: 'usr-1',
        );
        await syncRepo2.executeFullSyncCycle(
          deviceId: 'dev-chrome-2',
          userId: 'usr-2',
        );

        final dev2Before = await patientRepo2.getPatientByPatientId('00111');
        expect(dev2Before, isNotNull);
        expect(dev2Before!.age, 42);
        expect(dev2Before.treatmentLevel, 'counseling');

        // Wait a beat, then Device 1 edits Page 1 (via PatientRegistrationViewModel)
        await Future.delayed(const Duration(milliseconds: 20));
        final regVm1 = PatientRegistrationViewModel(patientRepo1);
        regVm1.loadPatientForEditing(initialPatient);
        regVm1.updateField(age: 43, ward: '05', mobile: '9811111111');
        regVm1.toggleReason('problems passing urine');
        regVm1.setTreatmentLevel('gyno_checkup');

        final updatedP1 = await regVm1.submitUpdate(
          originalPatient: initialPatient,
          staffUserId: 'usr-1',
          staffUserName: 'Nurse',
          staffUserRole: AppConstants.roleDataTaker,
          deviceId: 'dev-opera-1',
        );
        expect(updatedP1, isNotNull);

        // Wait for fire-and-forget push or run Device 1 full sync cycle
        await syncRepo1.executeFullSyncCycle(
          deviceId: 'dev-opera-1',
          userId: 'usr-1',
        );

        // Device 1 also edits Page 2 (via ClinicalAssessmentViewModel)
        final assessmentVm1 = ClinicalAssessmentViewModel(patientRepo1);
        await assessmentVm1.loadPatientAssessment(
          updatedP1!.patientId,
          patientUuid: updatedP1.id,
        );
        assessmentVm1.setVitals(systolic: 124, diastolic: 82);
        assessmentVm1.toggleDiagnosis('PID');
        assessmentVm1.setTreatmentLevel('gyno_checkup');
        assessmentVm1.setOuttake(
          followUpNeeded: true,
          destination: 'GynaeSupport Nurse',
          notes: 'NO VISIBLE PROLAPSE FOUND. STRESS INCONTINENCE, EXERCISES TAUGHT.',
        );
        final savedV2 = await assessmentVm1.submitAssessment(
          patientId: updatedP1.patientId,
          campId: camp.id,
          staffUserId: 'usr-1',
          deviceId: 'dev-opera-1',
        );
        expect(savedV2, isNotNull);

        await syncRepo1.executeFullSyncCycle(
          deviceId: 'dev-opera-1',
          userId: 'usr-1',
        );

        // Device 2 performs incremental sync (with since!)
        await syncRepo2.executeFullSyncCycle(
          deviceId: 'dev-chrome-2',
          userId: 'usr-2',
        );

        // Verify Page 1 edits reflected on Device 2
        final dev2After = await patientRepo2.getPatientByPatientId('00111');
        expect(dev2After, isNotNull);
        expect(dev2After!.age, 43);
        expect(dev2After.ward, '05');
        expect(dev2After.mobile, '9811111111');
        expect(dev2After.treatmentLevel, 'gyno_checkup');
        expect(
          dev2After.reasonsForVisit,
          containsAll(['something hanging out', 'problems passing urine']),
        );

        // Verify Page 2 clinical intake edits reflected on Device 2
        final dev2Visit = await patientRepo2.getInitialClinicalVisit(
          dev2After.patientId,
          patientUuid: dev2After.id,
        );
        expect(dev2Visit, isNotNull);
        expect(dev2Visit!.systolicBp, 124);
        expect(dev2Visit.diastolicBp, 82);
        expect(dev2Visit.diagnoses, contains('PID'));
        expect(dev2Visit.treatmentLevel, 'gyno_checkup');
        expect(dev2Visit.followUpNeeded, isTrue);
        expect(dev2Visit.followUpDestination, 'GynaeSupport Nurse');
        expect(
          dev2Visit.outtakeNotes,
          'NO VISIBLE PROLAPSE FOUND. STRESS INCONTINENCE, EXERCISES TAUGHT.',
        );
      },
    );

    test(
      'SyncViewModel queues follow-up sync when syncNow is called mid-cycle and does not clobber concurrent local edits',
      () async {
        final dbService = await _IsolatedDatabaseService.create(openedDbs);
        final db = await dbService.database;
        final auditRepo = AuditRepository(databaseService: dbService);
        final slowApi = _SlowPullCentralApiService();

        final initialPatient = PatientModel(
          id: 'pat-race-01',
          patientId: '00201',
          campId: 'camp-ktm-01',
          campCode: 'KTM01',
          intakeDate: DateTime(2026, 11, 25),
          firstName: 'SITA',
          surname: 'THAPA',
          age: 30,
          mobile: '9800000201',
          ward: '01',
          createdAt: DateTime.now().toUtc().subtract(const Duration(hours: 1)),
          updatedAt: DateTime.now().toUtc().subtract(const Duration(hours: 1)),
          createdByUserId: 'usr-1',
          createdByDeviceId: 'dev-1',
          isSynced: true,
        );
        slowApi.serverPatients.add(initialPatient);
        await db.insert(DatabaseTables.tablePatients, initialPatient.toMap());

        final patientRepo = PatientRepository(
          databaseService: dbService,
          auditRepository: auditRepo,
          centralApiService: slowApi,
        );
        final syncRepo = SyncRepository(
          databaseService: dbService,
          centralApiService: slowApi,
          auditRepository: auditRepo,
        );
        final net = NetworkConnectivityService(
          initialOnline: true,
          autoStartPolling: false,
        );
        addTearDown(() => net.dispose());

        final syncVm = SyncViewModel(
          syncRepository: syncRepo,
          connectivityService: net,
        );
        addTearDown(() => syncVm.dispose());

        // Start a background sync cycle (paused while waiting for pull response)
        final firstSyncFuture = syncVm.syncNow(
          deviceId: 'dev-1',
          userId: 'usr-1',
        );
        await slowApi.pullStarted.future;
        expect(syncVm.state.isSyncing, isTrue);

        // User edits patient while background pull is in-flight, then view calls syncNow()
        final edited = await patientRepo.updatePatient(
          initialPatient.copyWith(age: 35, mobile: '9899999999'),
          updatedByUserId: 'usr-1',
          updatedByUserName: 'Nurse',
          updatedByUserRole: AppConstants.roleDataTaker,
          deviceId: 'dev-1',
        );
        expect(edited.age, 35);

        // Mid-cycle syncNow returns false immediately, but MUST queue a follow-up sync
        final queuedResult = await syncVm.syncNow(
          deviceId: 'dev-1',
          userId: 'usr-1',
        );
        expect(queuedResult, isFalse);

        // Release the slow pull response (which carries stale age: 30)
        slowApi.allowPullResponse.complete();
        await firstSyncFuture;

        // Allow microtask queued follow-up sync to execute
        await Future.delayed(const Duration(milliseconds: 80));
        while (syncVm.state.isSyncing) {
          await Future.delayed(const Duration(milliseconds: 20));
        }

        // Local DB and server must BOTH preserve the edited age 35 (never clobbered back to 30)
        final localAfter = await patientRepo.getPatientByPatientId('00201');
        expect(localAfter!.age, 35);
        expect(localAfter.mobile, '9899999999');
        expect(slowApi.serverStoredPatients.single.age, 35);
      },
    );

    test(
      'SessionService.getEffectiveDeviceId provides distinct IDs when device is not yet registered',
      () {
        final effective = SessionService.current!.getEffectiveDeviceId();
        expect(effective, isNotEmpty);
        expect(effective, startsWith('GC-DEV-'));
        expect(effective, isNot('dev-field'));
        expect(effective, isNot('dev-local'));
      },
    );
  });
}
