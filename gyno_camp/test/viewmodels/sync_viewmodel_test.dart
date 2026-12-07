import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:gyno_camp/core/database/database_service.dart';
import 'package:gyno_camp/core/database/database_tables.dart';
import 'package:gyno_camp/core/services/central_api_service.dart';
import 'package:gyno_camp/core/services/http_central_api_service.dart';
import 'package:gyno_camp/core/services/network_connectivity_service.dart';
import 'package:gyno_camp/models/patient_model.dart';
import 'package:gyno_camp/repositories/audit_repository.dart';
import 'package:gyno_camp/repositories/sync_repository.dart';
import 'package:gyno_camp/viewmodels/sync_viewmodel.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  group('SyncViewModel Tests', () {
    late Database testDb;
    late DatabaseService dbService;
    late CentralApiService centralApi;
    late NetworkConnectivityService connectivityService;
    late SyncRepository syncRepo;
    late SyncViewModel viewModel;

    setUp(() async {
      testDb = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
      dbService = DatabaseService();
      await dbService.initializeTestDb(testDb);
      final auditRepo = AuditRepository(databaseService: dbService);
      centralApi = CentralApiService();
      connectivityService = NetworkConnectivityService(initialOnline: true, autoStartPolling: false);
      syncRepo = SyncRepository(
        databaseService: dbService,
        centralApiService: centralApi,
        auditRepository: auditRepo,
      );

      viewModel = SyncViewModel(
        syncRepository: syncRepo,
        connectivityService: connectivityService,
      );
    });

    tearDown(() async {
      viewModel.dispose();
      await testDb.close();
    });

    PatientModel buildTestPatient({
      required String id,
      required String patientId,
      required String firstName,
      required String surname,
      bool isSynced = false,
    }) {
      return PatientModel(
        id: id,
        patientId: patientId,
        campId: 'camp-ktm-01',
        campCode: 'KTM01',
        intakeDate: DateTime(2026, 3, 15),
        firstName: firstName,
        surname: surname,
        age: 30,
        ward: '03',
        maritalStatus: 'married',
        mobile: '9841000000',
        createdByUserId: 'usr-01',
        createdByDeviceId: 'dev-001',
        isSynced: isSynced,
        createdAt: DateTime.now(),
      );
    }

    test('initial state reflects connectivity and empty pending queues', () async {
      expect(viewModel.state.isOnline, isTrue);
      expect(viewModel.state.isSyncing, isFalse);
      expect(viewModel.state.pendingTotalCount, 0);
      expect(viewModel.state.hasPendingRecords, isFalse);
      expect(viewModel.state.isFullySynced, isTrue);
    });

    test('refreshPendingCounts detects newly saved offline records', () async {
      final p = buildTestPatient(
        id: 'pat-vm-01',
        patientId: 'GC-KTM01-2026-0010',
        firstName: 'Radhika',
        surname: 'Gurung',
      );
      await testDb.insert(DatabaseTables.tablePatients, p.toMap());

      await viewModel.refreshPendingCounts();

      expect(viewModel.state.pendingPatientsCount, 1);
      expect(viewModel.state.pendingTotalCount, 1);
      expect(viewModel.state.hasPendingRecords, isTrue);
      expect(viewModel.state.isFullySynced, isFalse);
    });

    test('syncNow fails immediately if device is offline', () async {
      viewModel.toggleConnectionSimulation(false);
      await Future.delayed(const Duration(milliseconds: 20));
      expect(viewModel.state.isOnline, isFalse);

      final success = await viewModel.syncNow(deviceId: 'dev-01', userId: 'usr-01');

      expect(success, isFalse);
      expect(viewModel.state.errorMessage, contains('Device is offline'));
    });

    test('syncNow successfully executes cycle and updates state when online', () async {
      final p = buildTestPatient(
        id: 'pat-vm-02',
        patientId: 'GC-KTM01-2026-0011',
        firstName: 'Meena',
        surname: 'Khadka',
      );
      await testDb.insert(DatabaseTables.tablePatients, p.toMap());
      await viewModel.refreshPendingCounts();
      expect(viewModel.state.pendingTotalCount, 1);

      final success = await viewModel.syncNow(deviceId: 'dev-01', userId: 'usr-01');

      expect(success, isTrue);
      expect(viewModel.state.isSyncing, isFalse);
      expect(viewModel.state.pendingTotalCount, 0);
      expect(viewModel.state.isFullySynced, isTrue);
      expect(viewModel.state.lastSyncedAt, isNotNull);
      expect(viewModel.state.lastSuccessMessage, contains('records uploaded'));
      expect(viewModel.state.history.length, 1);
    });

    test('auto-sync triggers automatically upon network reconnection', () async {
      // 1. Start online, register pending patient
      final p = buildTestPatient(
        id: 'pat-vm-03',
        patientId: 'GC-KTM01-2026-0012',
        firstName: 'Sarita',
        surname: 'Magar',
      );
      await testDb.insert(DatabaseTables.tablePatients, p.toMap());

      // 2. Go offline
      viewModel.toggleConnectionSimulation(false);
      await Future.delayed(const Duration(milliseconds: 20));
      expect(viewModel.state.isOnline, isFalse);

      await viewModel.refreshPendingCounts();
      expect(viewModel.state.pendingTotalCount, 1);

      // 3. Reconnect to internet
      viewModel.toggleConnectionSimulation(true);
      await Future.delayed(const Duration(milliseconds: 20));
      expect(viewModel.state.isOnline, isTrue);

      // Wait for auto-sync listener to trigger and complete execution
      final stopwatch = Stopwatch()..start();
      while (stopwatch.elapsedMilliseconds < 2000 &&
          (viewModel.state.isSyncing || viewModel.state.pendingTotalCount > 0)) {
        await Future.delayed(const Duration(milliseconds: 50));
      }

      expect(viewModel.state.pendingTotalCount, 0);
      expect(viewModel.state.isFullySynced, isTrue);
    });

    test('syncNow handles central server failures gracefully', () async {
      centralApi.simulateNetworkFailure = true;

      final success = await viewModel.syncNow(deviceId: 'dev-01', userId: 'usr-01');

      expect(success, isFalse);
      expect(viewModel.state.isSyncing, isFalse);
      expect(viewModel.state.errorMessage, isNotNull);
      expect(viewModel.state.errorMessage, isNot(contains('Exception')));
      expect(viewModel.state.errorMessage, isNot(contains('192.168')));
      expect(viewModel.state.history.first.isSuccess, isFalse);
      expect(viewModel.state.history.first.errorMessage, isNot(contains('Exception')));
    });

    test('sanitizes raw SocketException/ClientException errors and clears stale banners when going offline', () async {
      final failingClient = MockClient((_) async {
        throw http.ClientException(
          'SocketException: Connection failed (OS Error: Network is unreachable, errno = 101), address = 192.168.110.108, port = 8080',
          Uri.parse('http://192.168.110.108:8080/api/sync/pull?deviceId=dev-1'),
        );
      });
      final httpApi = HttpCentralApiService(
        baseUrl: 'http://192.168.110.108:8080',
        client: failingClient,
      );
      final failingRepo = SyncRepository(
        databaseService: dbService,
        centralApiService: httpApi,
        auditRepository: AuditRepository(databaseService: dbService),
      );
      final vm = SyncViewModel(
        syncRepository: failingRepo,
        connectivityService: connectivityService,
      );
      addTearDown(() => vm.dispose());

      final ok = await vm.syncNow(deviceId: 'dev-1', userId: 'usr-1');
      expect(ok, isFalse);
      expect(vm.state.errorMessage, isNotNull);
      expect(vm.state.errorMessage, isNot(contains('SocketException')));
      expect(vm.state.errorMessage, isNot(contains('ClientException')));
      expect(vm.state.errorMessage, isNot(contains('192.168.110.108')));
      expect(vm.state.history.first.errorMessage, isNot(contains('SocketException')));
      expect(vm.state.history.first.errorMessage, isNot(contains('192.168.110.108')));

      // Transitioning offline clears both stale error and green success banner
      vm.toggleConnectionSimulation(false);
      await Future.delayed(const Duration(milliseconds: 20));
      expect(vm.state.isOnline, isFalse);
      expect(vm.state.errorMessage, isNull);
      expect(vm.state.lastSuccessMessage, isNull);
    });

    test('default syncNow does not auto-drain queued Yellow Form OCR scans so manual bulk/1-by-1 sync stays in operator control', () async {
      final nowIso = DateTime.now().toIso8601String();
      await testDb.insert(DatabaseTables.tableOfflineScanQueue, {
        'id': 'offscan-manual-control-1',
        'camp_id': 'camp-01',
        'camp_code': 'KTM01',
        'page1_image_base64': 'AQID',
        'status': 'pending',
        'review_status': 'pending',
        'created_by_user_id': 'usr-01',
        'created_by_user_name': 'Nurse',
        'created_by_user_role': 'DATA_TAKER',
        'device_id': 'dev-01',
        'tenant_id': 'tenant_default',
        'created_at': nowIso,
        'updated_at': nowIso,
      });

      final ok = await viewModel.syncNow(deviceId: 'dev-01', userId: 'usr-01');
      expect(ok, isTrue);

      final rows = await testDb.query(
        DatabaseTables.tableOfflineScanQueue,
        where: 'id = ?',
        whereArgs: ['offscan-manual-control-1'],
      );
      expect(rows.single['status'], 'pending');
      expect(viewModel.state.pendingOfflineScansCount, 1);
    });

    test('idle syncNow and empty pullNow do not increment dataRevision; actual data updates do', () async {
      final mockClient = MockClient((request) async {
        if (request.url.path == '/api/sync/pull') {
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
        }
        if (request.url.path == '/api/sync/push') {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          final patients = (body['patients'] as List? ?? []);
          return http.Response(
            jsonEncode({
              'success': true,
              'server_timestamp': DateTime.now().toUtc().toIso8601String(),
              'synced_patient_ids': patients.map((p) => (p as Map)['id']).toList(),
            }),
            200,
          );
        }
        return http.Response(jsonEncode({'success': true}), 200);
      });

      final httpApi = HttpCentralApiService(baseUrl: 'http://127.0.0.1:8080', client: mockClient);
      final cleanSyncRepo = SyncRepository(
        databaseService: dbService,
        centralApiService: httpApi,
        auditRepository: AuditRepository(databaseService: dbService),
      );
      final cleanVm = SyncViewModel(
        syncRepository: cleanSyncRepo,
        connectivityService: connectivityService,
      );
      addTearDown(() => cleanVm.dispose());

      // Idle syncNow with 0 pushed and 0 pulled must keep dataRevision at 0
      expect(cleanVm.state.dataRevision, 0);
      await cleanVm.syncNow(deviceId: 'dev-01', userId: 'usr-01');
      expect(cleanVm.state.dataRevision, 0);

      // Empty pullNow must keep dataRevision at 0
      await cleanVm.pullNow(deviceId: 'dev-01', userId: 'usr-01');
      expect(cleanVm.state.dataRevision, 0);

      // Push a new real patient -> dataRevision increments
      final p = buildTestPatient(
        id: 'pat-rev-01',
        patientId: 'GC-KTM01-2026-0099',
        firstName: 'Kala',
        surname: 'Lama',
      );
      await testDb.insert(DatabaseTables.tablePatients, p.toMap());
      await cleanVm.syncNow(deviceId: 'dev-01', userId: 'usr-01');
      expect(cleanVm.state.dataRevision, 1);

      // Next idle syncNow does NOT keep incrementing dataRevision
      await cleanVm.syncNow(deviceId: 'dev-01', userId: 'usr-01');
      expect(cleanVm.state.dataRevision, 1);
    });
  });
}
