import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:gyno_camp/core/database/database_service.dart';
import 'package:gyno_camp/models/clinical_visit_model.dart';
import 'package:gyno_camp/models/patient_model.dart';
import 'package:gyno_camp/repositories/audit_repository.dart';
import 'package:gyno_camp/repositories/patient_repository.dart';
import 'package:gyno_camp/viewmodels/patient_list_viewmodel.dart';

PatientModel _makePatient({
  String id = 'p1',
  String patientId = 'GC-KTM-2026-00001',
  String campId = 'camp-1',
  String firstName = 'Sita',
  String surname = 'Tamang',
  int age = 35,
  String mobile = '9841000001',
  String ward = '04',
}) {
  return PatientModel(
    id: id,
    patientId: patientId,
    campId: campId,
    campCode: 'KTM',
    intakeDate: DateTime(2026, 3, 15),
    firstName: firstName,
    surname: surname,
    age: age,
    mobile: mobile,
    ward: ward,
    district: 'Kathmandu',
    municipality: 'Budhanilkantha',
    reasonsForVisit: const ['something hanging out'],
    createdAt: DateTime.now(),
    createdByUserId: 'usr-test',
    createdByDeviceId: 'dev-test',
  );
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  group('PatientListViewModel Tests', () {
    late Database testDb;
    late DatabaseService dbService;
    late AuditRepository auditRepo;
    late PatientRepository patientRepo;
    late PatientListViewModel vm;

    setUp(() async {
      testDb = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
      dbService = DatabaseService();
      await dbService.initializeTestDb(testDb);
      auditRepo = AuditRepository(databaseService: dbService);
      patientRepo = PatientRepository(databaseService: dbService, auditRepository: auditRepo);
      vm = PatientListViewModel(patientRepo);
    });

    tearDown(() async {
      await testDb.close();
    });

    test('Initial state is empty and not loaded', () {
      expect(vm.state.patients, isEmpty);
      expect(vm.state.isLoading, isFalse);
      expect(vm.state.hasLoaded, isFalse);
      expect(vm.state.errorMessage, isNull);
    });

    test('loadPatients sets isLoading to false and populates patients', () async {
      await patientRepo.registerPatient(
        _makePatient(),
        createdByUserId: 'usr-1',
        createdByUserName: 'Test Nurse',
        createdByUserRole: 'DATA_TAKER',
        deviceId: 'dev-1',
      );

      await vm.loadPatients('camp-1');

      expect(vm.state.isLoading, isFalse);
      expect(vm.state.hasLoaded, isTrue);
      expect(vm.state.patients.length, 1);
      expect(vm.state.patients.first.firstName, 'Sita');
      expect(vm.state.errorMessage, isNull);
    });

    test('loadPatients returns empty list for a camp with no patients', () async {
      await vm.loadPatients('camp-empty');
      expect(vm.state.isLoading, isFalse);
      expect(vm.state.hasLoaded, isTrue);
      expect(vm.state.patients, isEmpty);
    });

    test('hasClinicalVisit is false for newly registered patients with no visit saved', () async {
      await patientRepo.registerPatient(
        _makePatient(),
        createdByUserId: 'usr-1',
        createdByUserName: 'Test Nurse',
        createdByUserRole: 'DATA_TAKER',
        deviceId: 'dev-1',
      );

      await vm.loadPatients('camp-1');

      expect(vm.state.patients.first.hasClinicalVisit, isFalse);
    });

    test('hasClinicalVisit becomes true after a clinical visit is saved', () async {
      final registered = await patientRepo.registerPatient(
        _makePatient(),
        createdByUserId: 'usr-1',
        createdByUserName: 'Test Nurse',
        createdByUserRole: 'DATA_TAKER',
        deviceId: 'dev-1',
      );

      await patientRepo.saveClinicalVisit(
        ClinicalVisitModel(
          id: '',
          patientId: registered.patientId,
          campId: 'camp-1',
          visitDate: DateTime.now(),
          createdAt: DateTime.now(),
          createdByUserId: 'usr-1',
          isSynced: false,
        ),
        createdByUserId: 'usr-1',
        deviceId: 'dev-1',
      );

      await vm.loadPatients('camp-1');

      expect(vm.state.patients.first.hasClinicalVisit, isTrue);
    });

    test('search by name filters correctly', () async {
      await patientRepo.registerPatient(
        _makePatient(id: 'p1', patientId: 'GC-KTM-2026-00001', firstName: 'Sita', surname: 'Tamang'),
        createdByUserId: 'usr-1', createdByUserName: 'Test Nurse',
        createdByUserRole: 'DATA_TAKER', deviceId: 'dev-1',
      );
      await patientRepo.registerPatient(
        _makePatient(id: 'p2', patientId: 'GC-KTM-2026-00002', firstName: 'Anita', surname: 'Rai', mobile: '9841000002'),
        createdByUserId: 'usr-1', createdByUserName: 'Test Nurse',
        createdByUserRole: 'DATA_TAKER', deviceId: 'dev-1',
      );

      await vm.search('camp-1', 'tamang');

      expect(vm.state.patients.length, 1);
      expect(vm.state.patients.first.surname, 'Tamang');
    });

    test('search by phone number filters correctly', () async {
      await patientRepo.registerPatient(
        _makePatient(id: 'p1', patientId: 'GC-KTM-2026-00001', mobile: '9841111111'),
        createdByUserId: 'usr-1', createdByUserName: 'Test Nurse',
        createdByUserRole: 'DATA_TAKER', deviceId: 'dev-1',
      );
      await patientRepo.registerPatient(
        _makePatient(id: 'p2', patientId: 'GC-KTM-2026-00002', mobile: '9849999999', firstName: 'Anita', surname: 'Rai'),
        createdByUserId: 'usr-1', createdByUserName: 'Test Nurse',
        createdByUserRole: 'DATA_TAKER', deviceId: 'dev-1',
      );

      await vm.search('camp-1', '9849999999');

      expect(vm.state.patients.length, 1);
      expect(vm.state.patients.first.mobile, '9849999999');
    });

    test('search with empty string reloads full list', () async {
      await patientRepo.registerPatient(
        _makePatient(id: 'p1', patientId: 'GC-KTM-2026-00001'),
        createdByUserId: 'usr-1', createdByUserName: 'Test Nurse',
        createdByUserRole: 'DATA_TAKER', deviceId: 'dev-1',
      );
      await patientRepo.registerPatient(
        _makePatient(id: 'p2', patientId: 'GC-KTM-2026-00002', firstName: 'Anita', surname: 'Rai', mobile: '9841000002'),
        createdByUserId: 'usr-1', createdByUserName: 'Test Nurse',
        createdByUserRole: 'DATA_TAKER', deviceId: 'dev-1',
      );

      await vm.search('camp-1', 'sita');
      expect(vm.state.patients.length, 1);

      await vm.search('camp-1', '');
      expect(vm.state.patients.length, 2);
    });

    test('search with non-matching query returns empty list', () async {
      await patientRepo.registerPatient(
        _makePatient(),
        createdByUserId: 'usr-1', createdByUserName: 'Test Nurse',
        createdByUserRole: 'DATA_TAKER', deviceId: 'dev-1',
      );

      await vm.search('camp-1', 'NonExistentGhostPatient');

      expect(vm.state.patients, isEmpty);
      expect(vm.state.errorMessage, isNull);
    });

    test('loadPatients for different camp IDs are independent', () async {
      await patientRepo.registerPatient(
        _makePatient(id: 'p1', patientId: 'GC-KTM-2026-00001', campId: 'camp-A'),
        createdByUserId: 'usr-1', createdByUserName: 'N', createdByUserRole: 'DATA_TAKER', deviceId: 'dev-1',
      );
      await patientRepo.registerPatient(
        _makePatient(id: 'p2', patientId: 'GC-BKT-2026-00001', campId: 'camp-B', firstName: 'Laxmi', surname: 'Bhandari', mobile: '9841000002'),
        createdByUserId: 'usr-1', createdByUserName: 'N', createdByUserRole: 'DATA_TAKER', deviceId: 'dev-1',
      );

      await vm.loadPatients('camp-A');
      expect(vm.state.patients.length, 1);
      expect(vm.state.patients.first.campId, 'camp-A');

      await vm.loadPatients('camp-B');
      expect(vm.state.patients.length, 1);
      expect(vm.state.patients.first.campId, 'camp-B');
    });

    test('loadPatients(null) clears loadedCampId back to null', () async {
      await patientRepo.registerPatient(
        _makePatient(id: 'p1', patientId: 'GC-KTM-2026-00001', campId: 'camp-A'),
        createdByUserId: 'usr-1', createdByUserName: 'N', createdByUserRole: 'DATA_TAKER', deviceId: 'dev-1',
      );

      await vm.loadPatients('camp-A');
      expect(vm.state.loadedCampId, 'camp-A');

      await vm.loadPatients(null);
      expect(vm.state.hasLoaded, isTrue);
      expect(vm.state.loadedCampId, isNull);
    });

    test('ensureCampLoaded reloads when previously loaded for a different camp and resets cleanly', () async {
      await patientRepo.registerPatient(
        _makePatient(id: 'p1', patientId: 'GC-KTM-2026-00001', campId: 'camp-122'),
        createdByUserId: 'usr-1', createdByUserName: 'N', createdByUserRole: 'DATA_TAKER', deviceId: 'dev-1',
      );
      await patientRepo.registerPatient(
        _makePatient(id: 'p2', patientId: 'GC-BKT-2026-00001', campId: 'camp-2222', firstName: 'Laxmi', surname: 'Bhandari', mobile: '9841000002'),
        createdByUserId: 'usr-1', createdByUserName: 'N', createdByUserRole: 'DATA_TAKER', deviceId: 'dev-1',
      );

      // Simulate stale cross-session/cross-screen state loaded for camp-2222
      await vm.loadPatients('camp-2222');
      expect(vm.state.hasLoaded, isTrue);
      expect(vm.state.loadedCampId, 'camp-2222');
      expect(vm.state.patients.first.campId, 'camp-2222');

      // ensureCampLoaded for camp-122 must detect loadedCampId mismatch and reload camp-122
      await vm.ensureCampLoaded('camp-122');
      expect(vm.state.loadedCampId, 'camp-122');
      expect(vm.state.rawPatients.length, 1);
      expect(vm.state.rawPatients.first.campId, 'camp-122');

      // reset clears all stale state
      vm.reset();
      expect(vm.state.hasLoaded, isFalse);
      expect(vm.state.loadedCampId, isNull);
      expect(vm.state.patients, isEmpty);
      expect(vm.state.rawPatients, isEmpty);
    });

    test('loadPatients with clearSearch=true clears stale searchQuery from previous visit', () async {
      await patientRepo.registerPatient(
        _makePatient(id: 'p1', patientId: 'GC-KTM-2026-00001', firstName: 'Sita', surname: 'Tamang'),
        createdByUserId: 'usr-1', createdByUserName: 'N', createdByUserRole: 'DATA_TAKER', deviceId: 'dev-1',
      );
      await patientRepo.registerPatient(
        _makePatient(id: 'p2', patientId: 'GC-KTM-2026-00002', firstName: 'Kamala', surname: 'Rai', mobile: '9841000002'),
        createdByUserId: 'usr-1', createdByUserName: 'N', createdByUserRole: 'DATA_TAKER', deviceId: 'dev-1',
      );

      await vm.search('camp-1', 'Kamala');
      expect(vm.state.searchQuery, 'Kamala');
      expect(vm.state.patients.length, 1);

      // Re-entering PatientListView without initialQuery calls loadPatients(campId, false, true)
      await vm.loadPatients('camp-1', false, true);
      expect(vm.state.searchQuery, '');
      expect(vm.state.patients.length, 2);
    });

    test('allowedCampIds isolates All Camps load for Data Taker without leaking unassigned camps', () async {
      await patientRepo.registerPatient(
        _makePatient(id: 'p1', patientId: '00001', campId: 'camp-assigned'),
        createdByUserId: 'usr-1',
        createdByUserName: 'N',
        createdByUserRole: 'DATA_TAKER',
        deviceId: 'dev-1',
      );
      await patientRepo.registerPatient(
        _makePatient(id: 'p2', patientId: '00002', campId: 'camp-unassigned', firstName: 'Gita', surname: 'Karki', mobile: '9841000099'),
        createdByUserId: 'usr-1',
        createdByUserName: 'N',
        createdByUserRole: 'DATA_TAKER',
        deviceId: 'dev-1',
      );

      await vm.loadPatients('all', false, false, const ['camp-assigned']);
      expect(vm.state.rawPatients.length, 1);
      expect(vm.state.patients.length, 1);
      expect(vm.state.patients.first.campId, 'camp-assigned');

      // Direct load of unassigned camp is also blocked while allowedCampIds is active
      await vm.loadPatients('camp-unassigned');
      expect(vm.state.patients, isEmpty);
    });

    test('blank OCR age (0) is excluded from <20 bracket and matched by onlyUnspecifiedAge', () async {
      await patientRepo.registerPatient(
        _makePatient(id: 'p-blank', patientId: '00010', age: 0, firstName: 'Sunita', surname: 'BlankAge', mobile: '9800000010'),
        createdByUserId: 'usr-1',
        createdByUserName: 'N',
        createdByUserRole: 'DATA_TAKER',
        deviceId: 'dev-1',
      );
      await patientRepo.registerPatient(
        _makePatient(id: 'p-teen', patientId: '00011', age: 17, firstName: 'Rina', surname: 'Teen', mobile: '9800000011'),
        createdByUserId: 'usr-1',
        createdByUserName: 'N',
        createdByUserRole: 'DATA_TAKER',
        deviceId: 'dev-1',
      );

      await vm.loadPatients('camp-1');
      expect(vm.state.patients.length, 2);

      // Under 20 (<20 -> maxAge: 19) must ONLY include age 17, NOT blank age 0
      vm.updateFilters(const PatientFilterCriteria(campId: 'camp-1', maxAge: 19));
      expect(vm.state.patients.map((p) => p.id).toList(), ['p-teen']);

      // Unspecified / Blank Age must ONLY include age 0
      vm.updateFilters(const PatientFilterCriteria(campId: 'camp-1', onlyUnspecifiedAge: true));
      expect(vm.state.patients.map((p) => p.id).toList(), ['p-blank']);
    });

    test('district "all" sentinel, POP 2+ & unrecorded, canonical diagnoses, and separated surgery vs referral filters work accurately', () async {
      final p1 = await patientRepo.registerPatient(
        PatientModel(
          id: 'p-1',
          patientId: '00101',
          campId: 'camp-1',
          campCode: 'KTM',
          intakeDate: DateTime(2026, 3, 15),
          firstName: 'Mina',
          surname: 'Shrestha',
          age: 48,
          mobile: '9841000101',
          ward: '02',
          district: 'Kathmandu',
          municipality: 'Budhanilkantha',
          maritalStatus: 'married',
          treatmentLevel: 'gyno_checkup',
          createdAt: DateTime.now(),
          createdByUserId: 'usr-1',
          createdByDeviceId: 'dev-1',
        ),
        createdByUserId: 'usr-1',
        createdByUserName: 'N',
        createdByUserRole: 'DATA_TAKER',
        deviceId: 'dev-1',
      );
      final p2 = await patientRepo.registerPatient(
        PatientModel(
          id: 'p-2',
          patientId: '00102',
          campId: 'camp-1',
          campCode: 'KTM',
          intakeDate: DateTime(2026, 3, 15),
          firstName: 'Sarita',
          surname: 'Lama',
          age: 0,
          spouseOrFatherName: 'Dawa Lama',
          mobile: '',
          ward: '',
          district: 'Lalitpur',
          municipality: '',
          maritalStatus: '',
          createdAt: DateTime.now(),
          createdByUserId: 'usr-1',
          createdByDeviceId: 'dev-1',
        ),
        createdByUserId: 'usr-1',
        createdByUserName: 'N',
        createdByUserRole: 'DATA_TAKER',
        deviceId: 'dev-1',
      );

      // p1 has POP stage 3, UTI diagnosis, surgicalReferral = Dhulikhel Hospital, surgeryDone = false
      await patientRepo.saveClinicalVisit(
        ClinicalVisitModel(
          id: 'vis-p1',
          patientId: p1.patientId,
          campId: 'camp-1',
          visitDate: DateTime(2026, 3, 15),
          highestPopStage: 3,
          popMiddleStage: 3,
          diagnoses: const ['uti'],
          surgicalReferral: 'Dhulikhel Hospital',
          surgeryDone: false,
          primaryDoctorName: 'Dr. Anita Sharma',
          createdAt: DateTime.now(),
          createdByUserId: 'usr-1',
        ),
        createdByUserId: 'usr-1',
        deviceId: 'dev-1',
      );

      // p2 has nurse-only counseling visit (no POP stage, custom diagnosis 'rapid heart rate note', surgeryDone = true)
      await patientRepo.saveClinicalVisit(
        ClinicalVisitModel(
          id: 'vis-p2',
          patientId: p2.patientId,
          campId: 'camp-1',
          visitDate: DateTime(2026, 3, 15),
          diagnoses: const ['rapid pulse observation'],
          counseling: const ['pelvic floor exercises'],
          surgeryDone: true,
          surgeryType: 'Vaginal route',
          primaryNurseName: 'Sita Sharma (NNC: 14256)',
          createdAt: DateTime.now(),
          createdByUserId: 'usr-1',
        ),
        createdByUserId: 'usr-1',
        deviceId: 'dev-1',
      );

      await vm.loadPatients('camp-1');
      final loadedP1 = vm.state.rawPatients.firstWhere((p) => p.id == 'p-1');
      final loadedP2 = vm.state.rawPatients.firstWhere((p) => p.id == 'p-2');

      // Station completion accuracy from SQLite projection
      expect(loadedP1.hasStation2Completed, isTrue);
      expect(loadedP1.hasStation3To6Completed, isTrue);
      expect(loadedP2.hasStation2Completed, isFalse); // no pelvic exam / POP stage!
      expect(loadedP2.hasStation3To6Completed, isTrue);

      // District 'all' sentinel must NOT wipe out patients
      vm.updateFilters(const PatientFilterCriteria(campId: 'camp-1', district: 'all'));
      expect(vm.state.filters.hasActiveFilters, isFalse);
      expect(vm.state.patients.length, 2);

      // POP Stage '2+' and 'unrecorded'
      vm.updateFilters(const PatientFilterCriteria(campId: 'camp-1', popStage: '2+'));
      expect(vm.state.patients.map((p) => p.id).toList(), ['p-1']);
      vm.updateFilters(const PatientFilterCriteria(campId: 'camp-1', popStage: 'unrecorded'));
      expect(vm.state.patients.map((p) => p.id).toList(), ['p-2']);

      // Canonical acronym diagnosis ('uti' matches 'Urinary Tract Infection (पिसाबको संक्रमण)')
      vm.updateFilters(const PatientFilterCriteria(
        campId: 'camp-1',
        disease: 'Urinary Tract Infection (पिसाबको संक्रमण)',
      ));
      expect(vm.state.patients.map((p) => p.id).toList(), ['p-1']);

      // Word-boundary safety: 'PID' must NOT false-match 'rapid pulse observation'
      vm.updateFilters(const PatientFilterCriteria(campId: 'camp-1', disease: 'PID'));
      expect(vm.state.patients, isEmpty);

      // Decoupled Surgery Performed vs Surgical Referral
      vm.updateFilters(const PatientFilterCriteria(campId: 'camp-1', surgeryDone: 'yes'));
      expect(vm.state.patients.map((p) => p.id).toList(), ['p-2']);

      vm.updateFilters(const PatientFilterCriteria(campId: 'camp-1', surgicalReferral: 'Dhulikhel Hospital'));
      expect(vm.state.patients.map((p) => p.id).toList(), ['p-1']);

      // Unspecified marital & unassigned consultation / doctor
      vm.updateFilters(const PatientFilterCriteria(campId: 'camp-1', maritalStatus: 'unspecified'));
      expect(vm.state.patients.map((p) => p.id).toList(), ['p-2']);

      vm.updateFilters(const PatientFilterCriteria(campId: 'camp-1', treatmentLevel: 'unassigned'));
      expect(vm.state.patients.map((p) => p.id).toList(), ['p-2']);

      vm.updateFilters(const PatientFilterCriteria(campId: 'camp-1', doctor: 'unassigned'));
      expect(vm.state.patients.map((p) => p.id).toList(), ['p-2']);
    });
  });
}
