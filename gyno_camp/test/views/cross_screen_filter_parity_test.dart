import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:gyno_camp/core/database/database_service.dart';
import 'package:gyno_camp/core/database/database_tables.dart';
import 'package:gyno_camp/core/services/report_aggregation_service.dart';
import 'package:gyno_camp/models/camp_model.dart';
import 'package:gyno_camp/models/camp_report_summary_model.dart';
import 'package:gyno_camp/models/clinical_visit_model.dart';
import 'package:gyno_camp/models/lookup_item_model.dart';
import 'package:gyno_camp/models/patient_model.dart';
import 'package:gyno_camp/models/user_model.dart';
import 'package:gyno_camp/repositories/audit_repository.dart';
import 'package:gyno_camp/repositories/lookup_repository.dart';
import 'package:gyno_camp/repositories/patient_repository.dart';
import 'package:gyno_camp/repositories/reporting_repository.dart';
import 'package:gyno_camp/viewmodels/auth_viewmodel.dart';
import 'package:gyno_camp/viewmodels/camp_viewmodel.dart';
import 'package:gyno_camp/viewmodels/device_security_viewmodel.dart';
import 'package:gyno_camp/viewmodels/master_lookup_viewmodel.dart';
import 'package:gyno_camp/viewmodels/patient_list_viewmodel.dart';
import 'package:gyno_camp/viewmodels/patient_registration_viewmodel.dart';
import 'package:gyno_camp/viewmodels/reporting_viewmodel.dart';
import 'package:gyno_camp/viewmodels/sync_viewmodel.dart';
import 'package:gyno_camp/views/dashboard/home_gateway_view.dart';
import 'package:gyno_camp/views/reports/camp_report_view.dart';

class _FakeSyncViewModel extends StateNotifier<SyncState> implements SyncViewModel {
  _FakeSyncViewModel() : super(const SyncState(isOnline: false));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeDeviceSecurityViewModel extends StateNotifier<DeviceSecurityState>
    implements DeviceSecurityViewModel {
  _FakeDeviceSecurityViewModel()
      : super(const DeviceSecurityState(
          hardwareFingerprint: 'test-fp',
          isInitialized: true,
          isChecking: false,
          isAppLocked: false,
        ));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeAuthViewModel extends StateNotifier<AuthState> implements AuthViewModel {
  _FakeAuthViewModel(UserModel user) : super(AuthState(currentUser: user));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeCampViewModel extends StateNotifier<CampState> implements CampViewModel {
  _FakeCampViewModel(List<CampModel> camps)
      : super(CampState(
          camps: camps,
          activeCamp: camps.isNotEmpty ? camps.first : null,
          selectedCamp: camps.isNotEmpty ? camps.first : null,
        ));

  @override
  Future<void> loadCamps({bool silent = false}) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeReportingRepository implements IReportingRepository {
  final CampReportSummaryModel summary;
  String? lastTreatmentFilter;
  String? lastSurgicalReferralFilter;
  bool lastPessaryOnly = false;
  String? lastTreatmentLevelFilter;

  _FakeReportingRepository(this.summary);

  @override
  Future<CampReportSummaryModel> getCampSummary({
    String? campId,
    List<String>? allowedCampIds,
    String generatedBy = 'Data Analyst',
    DateTime? startDate,
    DateTime? endDate,
    String? doctorFilter,
    String? nurseFilter,
    String? diagnosisFilter,
    String? popStageFilter,
    String? treatmentFilter,
    String? surgicalReferralFilter,
    bool pessaryOnly = false,
    String? complaintFilter,
    String? visitReasonFilter,
    String? treatmentLevelFilter,
  }) async {
    lastTreatmentFilter = treatmentFilter;
    lastSurgicalReferralFilter = surgicalReferralFilter;
    lastPessaryOnly = pessaryOnly;
    lastTreatmentLevelFilter = treatmentLevelFilter;
    return summary;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakePatientRepository implements IPatientRepository {
  final List<PatientModel> patients;
  final Map<String, ClinicalVisitModel> visitsByPatientId;

  _FakePatientRepository(this.patients, this.visitsByPatientId);

  @override
  Future<List<PatientModel>> getPatientsByCamp([String? campId, List<String>? allowedCampIds]) async {
    if (campId == null || campId == 'all') return patients;
    return patients.where((p) => p.campId == campId).toList();
  }

  @override
  Future<List<ClinicalVisitModel>> getClinicalVisits(String patientId, {String? patientUuid}) async {
    final v = visitsByPatientId[patientId];
    return v != null ? [v] : const [];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeLookupRepository implements ILookupRepository {
  final Map<String, List<LookupItemModel>> byCategory;
  _FakeLookupRepository(this.byCategory);

  @override
  Future<List<LookupItemModel>> getAllItems({String? campId, String? tenantId}) async =>
      byCategory.values.expand((e) => e).toList();

  @override
  Future<List<LookupItemModel>> getItemsByCategory(
    String category, {
    String? tenantId,
    String? campId,
    List<String>? allowedCampIds,
    bool activeOnly = false,
  }) async {
    final list = byCategory[category] ?? const [];
    return activeOnly ? list.where((i) => i.isActive).toList() : list;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  group('Cross-Screen Filter P0/P1 Unit & Repository Parity Tests', () {
    late Database db;
    late DatabaseService dbService;
    late AuditRepository auditRepo;
    late PatientRepository patientRepo;
    late ReportingRepository reportingRepo;
    late PatientListViewModel patientListVm;

    setUp(() async {
      db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
      dbService = DatabaseService();
      await dbService.initializeTestDb(db);
      auditRepo = AuditRepository(databaseService: dbService);
      patientRepo = PatientRepository(databaseService: dbService, auditRepository: auditRepo);
      reportingRepo = ReportingRepository(
        databaseService: dbService,
        auditRepository: auditRepo,
      );
      patientListVm = PatientListViewModel(patientRepo);

      await db.insert(DatabaseTables.tableCamps, {
        'id': 'camp-audit',
        'camp_code': 'AUD01',
        'name': 'Audit Camp',
        'province': 'Gandaki',
        'district': 'Kaski',
        'municipality': 'Rupa',
        'venue': 'Health Post',
        'start_date': DateTime(2026, 4, 1).toIso8601String(),
        'end_date': DateTime(2026, 4, 5).toIso8601String(),
        'status': 'OPEN',
        'created_at': DateTime(2026, 4, 1).toIso8601String(),
      });
    });

    tearDown(() async {
      await db.close();
    });

    test('C1: PatientModel.fromMap extracts map-keyed Station 1 complaints & Patient Roll matches them', () async {
      final p = await patientRepo.registerPatient(
        PatientModel(
          id: 'pat-c1',
          patientId: '00201',
          campId: 'camp-audit',
          campCode: 'AUD01',
          intakeDate: DateTime(2026, 4, 1),
          firstName: 'Kamala',
          surname: 'Gurung',
          age: 42,
          mobile: '9841000201',
          province: 'Gandaki',
          district: 'Kaski',
          municipality: 'Rupa',
          ward: '03',
          reasonsForVisit: const ['checkup'],
          createdAt: DateTime(2026, 4, 1),
          createdByUserId: 'usr-1',
          createdByDeviceId: 'dev-1',
        ),
        createdByUserId: 'usr-1',
        createdByUserName: 'Nurse',
        createdByUserRole: 'DATA_TAKER',
        deviceId: 'dev-1',
      );

      await patientRepo.saveClinicalVisit(
        ClinicalVisitModel(
          id: 'vis-c1',
          patientId: p.patientId,
          campId: 'camp-audit',
          visitDate: DateTime(2026, 4, 1),
          anamnesisComplaints: const {
            'discharge': {'present': true, 'duration': '< 1 month'},
            'prolapse': {'active': false, 'remarks': 'no prolapse'},
            'lower_back_pain': {'duration': '> 1 year'},
          },
          createdAt: DateTime(2026, 4, 1),
          createdByUserId: 'usr-1',
        ),
        createdByUserId: 'usr-1',
        deviceId: 'dev-1',
      );

      await patientListVm.loadPatients('camp-audit');
      expect(patientListVm.state.rawPatients.length, 1);
      final loaded = patientListVm.state.rawPatients.first;
      expect(loaded.clinicalComplaints, contains('discharge'));
      expect(loaded.clinicalComplaints, contains('lower back pain'));
      expect(loaded.clinicalComplaints, isNot(contains('prolapse')));

      // Chief Complaint = discharge matches (even though Page 1 Visit Reason was 'checkup')
      patientListVm.updateFilters(const PatientFilterCriteria(
        campId: 'camp-audit',
        chiefComplaint: 'discharge',
      ));
      expect(patientListVm.state.patients.map((x) => x.id), ['pat-c1']);

      // Chief Complaint = prolapse (active: false) must NOT match
      patientListVm.updateFilters(const PatientFilterCriteria(
        campId: 'camp-audit',
        chiefComplaint: 'prolapse',
      ));
      expect(patientListVm.state.patients, isEmpty);

      // Chief Complaint = unrecorded must NOT match
      patientListVm.updateFilters(const PatientFilterCriteria(
        campId: 'camp-audit',
        chiefComplaint: 'unrecorded',
      ));
      expect(patientListVm.state.patients, isEmpty);
    });

    test('H1: PatientRepository prefers clinical_visits.treatment_level over stale patients.treatment_level', () async {
      final p = await patientRepo.registerPatient(
        PatientModel(
          id: 'pat-h1',
          patientId: '00202',
          campId: 'camp-audit',
          campCode: 'AUD01',
          intakeDate: DateTime(2026, 4, 1),
          firstName: 'Maya',
          surname: 'Thapa',
          age: 38,
          mobile: '9841000202',
          province: 'Gandaki',
          district: 'Kaski',
          municipality: 'Rupa',
          ward: '02',
          treatmentLevel: 'counseling',
          createdAt: DateTime(2026, 4, 1),
          createdByUserId: 'usr-1',
          createdByDeviceId: 'dev-1',
        ),
        createdByUserId: 'usr-1',
        createdByUserName: 'Nurse',
        createdByUserRole: 'DATA_TAKER',
        deviceId: 'dev-1',
      );

      // Clinician upgrades clinical_visits.treatment_level to gyno_checkup without touching patients table
      await db.insert(DatabaseTables.tableClinicalVisits, {
        'id': 'vis-h1',
        'patient_id': p.patientId,
        'camp_id': 'camp-audit',
        'visit_date': DateTime(2026, 4, 1).toIso8601String(),
        'is_follow_up': 0,
        'treatment_level': 'gyno_checkup',
        'created_by_user_id': 'usr-1',
        'created_at': DateTime(2026, 4, 1).toIso8601String(),
      });

      final rollPatients = await patientRepo.getPatientsByCamp('camp-audit');
      expect(rollPatients.first.treatmentLevel, 'gyno_checkup');

      final reportGyno = await reportingRepo.getCampSummary(
        campId: 'camp-audit',
        treatmentLevelFilter: 'gyno_checkup',
      );
      final reportCounsel = await reportingRepo.getCampSummary(
        campId: 'camp-audit',
        treatmentLevelFilter: 'counseling',
      );
      expect(reportGyno.totalPatientsRegistered, 1);
      expect(reportCounsel.totalPatientsRegistered, 0);
    });

    test('H2 & H3: Follow-up surgery_done is projected in PatientRepository & matched in ReportingRepository without polluting initial KPIs', () async {
      final p = await patientRepo.registerPatient(
        PatientModel(
          id: 'pat-h2',
          patientId: '00203',
          campId: 'camp-audit',
          campCode: 'AUD01',
          intakeDate: DateTime(2026, 4, 1),
          firstName: 'Radha',
          surname: 'Pun',
          age: 54,
          mobile: '9841000203',
          province: 'Gandaki',
          district: 'Kaski',
          municipality: 'Rupa',
          ward: '05',
          createdAt: DateTime(2026, 4, 1),
          createdByUserId: 'usr-1',
          createdByDeviceId: 'dev-1',
        ),
        createdByUserId: 'usr-1',
        createdByUserName: 'Nurse',
        createdByUserRole: 'DATA_TAKER',
        deviceId: 'dev-1',
      );

      // Initial camp visit: POP stage 3, NO surgicalReferral, surgeryDone = false
      await patientRepo.saveClinicalVisit(
        ClinicalVisitModel(
          id: 'vis-init-h2',
          patientId: p.patientId,
          campId: 'camp-audit',
          visitDate: DateTime(2026, 4, 1),
          isFollowUp: false,
          highestPopStage: 3,
          popMiddleStage: 3,
          surgeryDone: false,
          createdAt: DateTime(2026, 4, 1),
          createdByUserId: 'usr-1',
        ),
        createdByUserId: 'usr-1',
        deviceId: 'dev-1',
      );

      // Follow-up visit records completed surgery + route, with different POP stage (0)
      await patientRepo.saveClinicalVisit(
        ClinicalVisitModel(
          id: 'vis-fu-h2',
          patientId: p.patientId,
          campId: 'camp-audit',
          visitDate: DateTime(2026, 5, 10),
          isFollowUp: true,
          highestPopStage: 0,
          surgeryDone: true,
          surgeryType: 'Vaginal route',
          createdAt: DateTime(2026, 5, 10),
          createdByUserId: 'usr-1',
        ),
        createdByUserId: 'usr-1',
        deviceId: 'dev-1',
      );

      // 1. PatientRepository projects follow-up surgery_done & surgery_type while keeping initial POP stage 3
      final roll = await patientRepo.getPatientsByCamp('camp-audit');
      expect(roll.first.surgeryDone, isTrue);
      expect(roll.first.surgeryType, 'Vaginal route');
      expect(roll.first.highestPopStage, 3);
      expect(roll.first.isFollowUp, isTrue);

      // 2. ReportingRepository matches treatmentFilter = 'surgery_done', NOT 'surgery' (no referral)
      final doneSummary = await reportingRepo.getCampSummary(
        campId: 'camp-audit',
        treatmentFilter: 'surgery_done',
      );
      expect(doneSummary.totalPatientsRegistered, 1);
      expect(doneSummary.patients.first.surgeryDone, isTrue);
      expect(doneSummary.patients.first.surgeryType, 'Vaginal route');
      expect(doneSummary.totalVisitsRecorded, 1); // Strictly initial visit
      expect(doneSummary.highestPopStages[3], 1); // Follow-up stage 0 did not overwrite initial stage 3

      final refSummary = await reportingRepo.getCampSummary(
        campId: 'camp-audit',
        treatmentFilter: 'surgery',
      );
      expect(refSummary.totalPatientsRegistered, 0);
    });

    test('H4, H5, M1, L1: Patient Roll normalizes referrals, separates Visit Reason vs Chief Complaint with aliases, avoids Bagmati coercion & substring district/palika, and supports POP 3+', () async {
      // Insert pat-none with explicit NULL province and 'None' surgicalReferral, municipality 'Rupakot'
      await db.insert(DatabaseTables.tablePatients, {
        'id': 'pat-none',
        'patient_id': '00204',
        'camp_id': 'camp-audit',
        'camp_code': 'AUD01',
        'intake_date': DateTime(2026, 4, 1).toIso8601String(),
        'first_name': 'Gita',
        'surname': 'Karki',
        'age': 31,
        'mobile': '9841000204',
        'province': null,
        'district': 'Kaski',
        'municipality': 'Rupakot',
        'ward': '01',
        'reasons_for_visit': '["Custom Intake Code"]',
        'created_at': DateTime(2026, 4, 1).toIso8601String(),
        'created_by_user_id': 'usr-1',
        'created_by_device_id': 'dev-1',
      });
      await patientRepo.saveClinicalVisit(
        ClinicalVisitModel(
          id: 'vis-none',
          patientId: '00204',
          campId: 'camp-audit',
          visitDate: DateTime(2026, 4, 1),
          highestPopStage: 2,
          surgicalReferral: 'None',
          anamnesisComplaints: const {'clinicalComplaints': ['urine']},
          createdAt: DateTime(2026, 4, 1),
          createdByUserId: 'usr-1',
        ),
        createdByUserId: 'usr-1',
        deviceId: 'dev-1',
      );

      // Second patient: Gandaki / Rupa / POP Stage 3 / Local Government Hospital
      await patientRepo.registerPatient(
        PatientModel(
          id: 'pat-ref',
          patientId: '00205',
          campId: 'camp-audit',
          campCode: 'AUD01',
          intakeDate: DateTime(2026, 4, 1),
          firstName: 'Bina',
          surname: 'Magar',
          age: 58,
          mobile: '9841000205',
          province: 'Gandaki',
          district: 'Kaski',
          municipality: 'Rupa',
          ward: '04',
          reasonsForVisit: const ['something hanging out'],
          createdAt: DateTime(2026, 4, 1),
          createdByUserId: 'usr-1',
          createdByDeviceId: 'dev-1',
        ),
        createdByUserId: 'usr-1',
        createdByUserName: 'Nurse',
        createdByUserRole: 'DATA_TAKER',
        deviceId: 'dev-1',
      );
      await patientRepo.saveClinicalVisit(
        ClinicalVisitModel(
          id: 'vis-ref',
          patientId: '00205',
          campId: 'camp-audit',
          visitDate: DateTime(2026, 4, 1),
          highestPopStage: 3,
          surgicalReferral: 'Local Government Hospital',
          anamnesisComplaints: const {'clinicalComplaints': ['Custom Exam Code']},
          createdAt: DateTime(2026, 4, 1),
          createdByUserId: 'usr-1',
        ),
        createdByUserId: 'usr-1',
        deviceId: 'dev-1',
      );

      await patientListVm.loadPatients('camp-audit');
      expect(patientListVm.state.rawPatients.length, 2);

      // M1: NULL province is '' (NOT coerced to Bagmati!)
      final nullProvPatient = patientListVm.state.rawPatients.firstWhere((p) => p.id == 'pat-none');
      expect(nullProvPatient.province, isEmpty);
      patientListVm.updateFilters(const PatientFilterCriteria(campId: 'camp-audit', province: 'Bagmati'));
      expect(patientListVm.state.patients, isEmpty);

      // M1: Municipality 'Rupa' must NOT substring-match 'Rupakot'
      patientListVm.updateFilters(const PatientFilterCriteria(campId: 'camp-audit', municipality: 'Rupa'));
      expect(patientListVm.state.patients.map((p) => p.id), ['pat-ref']);

      // H4: Surgical Referral 'any' rejects 'None', 'none' includes 'None', 'loc government' matches 'Local Government Hospital'
      patientListVm.updateFilters(const PatientFilterCriteria(campId: 'camp-audit', surgicalReferral: 'any'));
      expect(patientListVm.state.patients.map((p) => p.id), ['pat-ref']);

      patientListVm.updateFilters(const PatientFilterCriteria(campId: 'camp-audit', surgicalReferral: 'none'));
      expect(patientListVm.state.patients.map((p) => p.id), ['pat-none']);

      patientListVm.updateFilters(const PatientFilterCriteria(campId: 'camp-audit', surgicalReferral: 'loc government'));
      expect(patientListVm.state.patients.map((p) => p.id), ['pat-ref']);

      // L1: POP Stage 3+ excludes stage 2 and matches stage 3
      patientListVm.updateFilters(const PatientFilterCriteria(campId: 'camp-audit', popStage: '3+'));
      expect(patientListVm.state.patients.map((p) => p.id), ['pat-ref']);

      // H5: Separate Visit Reason vs Chief Complaint + Lookup Aliases
      patientListVm.updateFilters(const PatientFilterCriteria(
        campId: 'camp-audit',
        visitReason: 'custom_intake',
        visitReasonAliases: ['custom_intake', 'Custom Intake Code'],
      ));
      expect(patientListVm.state.patients.map((p) => p.id), ['pat-none']);

      patientListVm.updateFilters(const PatientFilterCriteria(
        campId: 'camp-audit',
        chiefComplaint: 'custom_exam',
        chiefComplaintAliases: ['custom_exam', 'Custom Exam Code'],
      ));
      expect(patientListVm.state.patients.map((p) => p.id), ['pat-ref']);

      // Visit Reason 'urine' must NOT match Station 1 complaint 'urine'
      patientListVm.updateFilters(const PatientFilterCriteria(
        campId: 'camp-audit',
        visitReason: 'urine',
      ));
      expect(patientListVm.state.patients, isEmpty);
    });

    test('H6: ReportAggregationService canonicalizes referral hospitals & folds accented medications', () {
      final p1 = PatientModel(
        id: 'p1',
        patientId: '00301',
        campId: 'camp-audit',
        campCode: 'AUD01',
        intakeDate: DateTime(2026, 4, 1),
        firstName: 'A',
        surname: 'One',
        age: 40,
        mobile: '',
        ward: '01',
        createdAt: DateTime(2026, 4, 1),
        createdByUserId: 'u1',
        createdByDeviceId: 'd1',
      );
      final p2 = p1.copyWith(id: 'p2', patientId: '00302');
      final p3 = p1.copyWith(id: 'p3', patientId: '00303');

      final summary = ReportAggregationService().aggregate(
        patients: [p1, p2, p3],
        visits: [
          ClinicalVisitModel(
            id: 'v1',
            patientId: '00301',
            campId: 'camp-audit',
            visitDate: DateTime(2026, 4, 1),
            surgicalReferral: 'loc government',
            medications: const ['Estradiol Crème'],
            createdAt: DateTime(2026, 4, 1),
            createdByUserId: 'u1',
          ),
          ClinicalVisitModel(
            id: 'v2',
            patientId: '00302',
            campId: 'camp-audit',
            visitDate: DateTime(2026, 4, 1),
            surgicalReferral: 'Local Government Hospital',
            medications: const ['estradiol cream'],
            createdAt: DateTime(2026, 4, 1),
            createdByUserId: 'u1',
          ),
          ClinicalVisitModel(
            id: 'v3',
            patientId: '00303',
            campId: 'camp-audit',
            visitDate: DateTime(2026, 4, 1),
            surgicalReferral: 'N/A',
            createdAt: DateTime(2026, 4, 1),
            createdByUserId: 'u1',
          ),
        ],
      );

      expect(summary.surgicalReferralCounts, {'Local Government Hospital': 2});
      expect(summary.totalSurgicalReferrals, 2);
      expect(summary.medicationDispensedCounts.length, 1);
      expect(summary.medicationDispensedCounts.values.first, 2);
    });

    test('ReportingRepository.getCampSummary filters diagnosis, POP stage, accented medication, and pessary across UUID-linked visits', () async {
      final patient = PatientModel(
        id: 'pat-fallback-repo-1',
        patientId: '00401',
        campId: 'camp-audit',
        campCode: 'AUD01',
        intakeDate: DateTime(2026, 4, 1),
        firstName: 'Kamala',
        surname: 'Fallback',
        age: 52,
        mobile: '9800000401',
        ward: '02',
        createdAt: DateTime(2026, 4, 1),
        createdByUserId: 'u1',
        createdByDeviceId: 'd1',
      );
      await db.insert(DatabaseTables.tablePatients, patient.toMap());
      final visit = ClinicalVisitModel(
        id: 'vis-fallback-repo-1',
        patientId: patient.id, // UUID link instead of Token ID
        campId: 'camp-audit',
        visitDate: DateTime(2026, 4, 1),
        highestPopStage: 3,
        diagnoses: const ['atrophy vagina'],
        medications: const ['estradiol crème'],
        pessaryType: 'ring',
        pessarySize: '58mm',
        surgicalReferral: 'Model Hospital',
        createdAt: DateTime(2026, 4, 1),
        createdByUserId: 'u1',
      );
      await db.insert(DatabaseTables.tableClinicalVisits, visit.toMap());

      final byDx = await reportingRepo.getCampSummary(
        campId: 'camp-audit',
        diagnosisFilter: 'atrophy vagina',
      );
      expect(byDx.patients.map((p) => p.id), contains('pat-fallback-repo-1'));

      final byPop = await reportingRepo.getCampSummary(
        campId: 'camp-audit',
        popStageFilter: '3',
      );
      expect(byPop.patients.map((p) => p.id), contains('pat-fallback-repo-1'));

      final byUnrecorded = await reportingRepo.getCampSummary(
        campId: 'camp-audit',
        popStageFilter: 'unrecorded',
      );
      expect(byUnrecorded.patients.map((p) => p.id), isNot(contains('pat-fallback-repo-1')));

      final byMed = await reportingRepo.getCampSummary(
        campId: 'camp-audit',
        treatmentFilter: 'med:estradiol cream',
      );
      expect(byMed.patients.map((p) => p.id), contains('pat-fallback-repo-1'));

      final byPessary = await reportingRepo.getCampSummary(
        campId: 'camp-audit',
        treatmentFilter: 'pessary',
      );
      expect(byPessary.patients.map((p) => p.id), contains('pat-fallback-repo-1'));
    });
  });

  group('Cross-Screen Widget Verification (CampReportView & Workstation)', () {
    final testCamp = CampModel(
      id: 'camp-ui',
      campCode: 'UI01',
      name: 'UI Audit Camp',
      organizationName: 'Women for Women',
      province: 'Bagmati',
      district: 'Kathmandu',
      municipality: 'Budhanilkantha',
      ward: '05',
      venue: 'Clinic',
      startDate: DateTime(2026, 4, 1),
      endDate: DateTime(2026, 4, 3),
      status: CampStatus.open,
      createdAt: DateTime(2026, 4, 1),
    );
    const analystUser = UserModel(
      id: 'usr-analyst',
      name: 'Dr. Analyst',
      email: 'analyst@test.org',
      phone: '9800000000',
      role: UserRole.superAdmin,
    );

    testWidgets('H6, H7, M5: CampReportView deduplicates hospitals & accented meds, includes map-keyed complaints, and hides Surgery Ref badge on "None"', (tester) async {
      tester.view.physicalSize = const Size(1680, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final p1 = PatientModel(
        id: 'p1',
        patientId: '00401',
        campId: 'camp-ui',
        campCode: 'UI01',
        intakeDate: DateTime(2026, 4, 1),
        firstName: 'Sita',
        surname: 'NoneRef',
        age: 45,
        mobile: '9841000401',
        ward: '01',
        surgeryDone: true,
        createdAt: DateTime(2026, 4, 1),
        createdByUserId: 'usr-1',
        createdByDeviceId: 'dev-1',
      );
      final p2 = p1.copyWith(
        id: 'p2',
        patientId: '00402',
        firstName: 'Rita',
        surname: 'GovRef',
        surgeryDone: false,
      );
      final v1 = ClinicalVisitModel(
        id: 'v1',
        patientId: '00401',
        campId: 'camp-ui',
        visitDate: DateTime(2026, 4, 1),
        surgicalReferral: 'None',
        medications: const ['Estradiol Crème'],
        anamnesisComplaints: const {
          'custom_pelvic_issue': {'present': true},
        },
        createdAt: DateTime(2026, 4, 1),
        createdByUserId: 'usr-1',
      );
      final v2 = ClinicalVisitModel(
        id: 'v2',
        patientId: '00402',
        campId: 'camp-ui',
        visitDate: DateTime(2026, 4, 1),
        surgicalReferral: 'Local Government Hospital',
        medications: const ['estradiol cream'],
        createdAt: DateTime(2026, 4, 1),
        createdByUserId: 'usr-1',
      );

      final summary = ReportAggregationService().aggregate(
        camp: testCamp,
        patients: [p1, p2],
        visits: [v1, v2],
      );
      final fakeReportRepo = _FakeReportingRepository(summary);
      final fakePatientRepo = _FakePatientRepository([p1, p2], {'00401': v1, '00402': v2});
      final fakeLookupRepo = _FakeLookupRepository({
        'referral_hospital': const [
          LookupItemModel(
            id: 'h1',
            category: 'referral_hospital',
            code: 'loc_gov',
            labelEn: 'loc government',
            labelNe: 'सरकारी अस्पताल',
            isActive: true,
          ),
        ],
        'medicine': const [
          LookupItemModel(
            id: 'm1',
            category: 'medicine',
            code: 'estradiol',
            labelEn: 'estradiol crème',
            labelNe: 'इस्ट्राडियोल क्रिम',
            isActive: true,
          ),
        ],
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authStateProvider.overrideWith((_) => _FakeAuthViewModel(analystUser)),
            campStateProvider.overrideWith((_) => _FakeCampViewModel([testCamp])),
            reportingRepositoryProvider.overrideWithValue(fakeReportRepo),
            patientRepositoryProvider.overrideWithValue(fakePatientRepo),
            patientListProvider.overrideWith((_) => PatientListViewModel(fakePatientRepo)),
            lookupRepositoryProvider.overrideWithValue(fakeLookupRepo),
            syncStateProvider.overrideWith((_) => _FakeSyncViewModel()),
            deviceSecurityProvider.overrideWith((_) => _FakeDeviceSecurityViewModel()),
          ],
          child: const MaterialApp(home: CampReportView(initialCampId: 'camp-ui')),
        ),
      );
      await tester.pumpAndSettle();

      // 1. Open Medication dropdown: verify deduplicated accented medicine without Rx:/Ref: prefixes
      final medDropdown = find.byKey(const ValueKey('camp_report_medication_dropdown'));
      expect(medDropdown, findsOneWidget);
      await tester.ensureVisible(medDropdown);
      await tester.tap(medDropdown);
      await tester.pumpAndSettle();
      // Strictly medication-only without Rx: or Ref: prefixes
      expect(find.textContaining('Rx:'), findsNothing);
      expect(find.textContaining('Ref:'), findsNothing);
      // Only ONE Estradiol option (deduped between 'estradiol crème' lookup & 'estradiol cream' OCR)
      expect(find.textContaining('estradiol'), findsOneWidget);
      // Dismiss dropdown
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();

      // 1b. Open dedicated Surgical Referral dropdown: verify deduplicated Local Government + Surgery History / Done
      final surgDropdown = find.byKey(const ValueKey('camp_report_surgery_dropdown'));
      expect(surgDropdown, findsOneWidget);
      await tester.ensureVisible(surgDropdown);
      await tester.tap(surgDropdown);
      await tester.pumpAndSettle();
      expect(find.text('Local Government'), findsOneWidget);
      // Follow-up surgery history option is visible because p1.surgeryDone == true
      expect(find.textContaining('Surgery History / Done'), findsWidgets);
      // Dismiss dropdown
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();

      // 2. Open Chief Complaint dropdown: verify map-keyed Station 1 complaint 'custom pelvic issue' appears
      final complaintDropdown = find.text('All Complaints');
      expect(complaintDropdown, findsWidgets);
      await tester.ensureVisible(complaintDropdown.first);
      await tester.tap(complaintDropdown.first);
      await tester.pumpAndSettle();
      expect(find.textContaining('custom pelvic issue'), findsWidgets);
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();

      // 3. Open Patient Records tab and verify only 1 Surgery Ref badge renders (for Rita, NOT Sita with 'None')
      final recordsTab = find.textContaining('Patient Records');
      expect(recordsTab, findsWidgets);
      await tester.tap(recordsTab.first);
      await tester.pumpAndSettle();

      expect(find.textContaining('Sita NoneRef'), findsWidgets);
      expect(find.textContaining('Rita GovRef'), findsWidgets);
      expect(find.text('🏥 Surgery Ref'), findsOneWidget);
      // Sita's detail pane must NOT show "• Surgical Referral: None"
      expect(find.textContaining('Surgical Referral: None'), findsNothing);
    });

    testWidgets('H3 & M2: Workstation includes Unassigned consultation, custom referral hospital, and separates surgery vs surgery_done', (tester) async {
      tester.view.physicalSize = const Size(1440, 2200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final pDoneNoRef = PatientModel(
        id: 'pw1',
        patientId: '00501',
        campId: 'camp-ui',
        campCode: 'UI01',
        intakeDate: DateTime(2026, 4, 1),
        firstName: 'Nirmala',
        surname: 'SurgeryDone',
        age: 52,
        mobile: '9841000501',
        ward: '02',
        surgeryDone: true,
        treatmentLevel: null,
        hasClinicalVisit: true,
        createdAt: DateTime(2026, 4, 1),
        createdByUserId: 'usr-1',
        createdByDeviceId: 'dev-1',
      );
      final pCustomRef = PatientModel(
        id: 'pw2',
        patientId: '00502',
        campId: 'camp-ui',
        campCode: 'UI01',
        intakeDate: DateTime(2026, 4, 1),
        firstName: 'Shanta',
        surname: 'DhulikhelRef',
        age: 49,
        mobile: '9841000502',
        ward: '04',
        surgicalReferral: 'Dhulikhel Hospital',
        treatmentLevel: 'gyno_checkup',
        hasClinicalVisit: true,
        createdAt: DateTime(2026, 4, 1),
        createdByUserId: 'usr-1',
        createdByDeviceId: 'dev-1',
      );
      final v1 = ClinicalVisitModel(
        id: 'vw1',
        patientId: '00501',
        campId: 'camp-ui',
        visitDate: DateTime(2026, 4, 1),
        surgeryDone: false,
        createdAt: DateTime(2026, 4, 1),
        createdByUserId: 'usr-1',
      );
      final v2 = ClinicalVisitModel(
        id: 'vw2',
        patientId: '00502',
        campId: 'camp-ui',
        visitDate: DateTime(2026, 4, 1),
        surgicalReferral: 'Dhulikhel Hospital',
        treatmentLevel: 'gyno_checkup',
        createdAt: DateTime(2026, 4, 1),
        createdByUserId: 'usr-1',
      );

      final summary = ReportAggregationService().aggregate(
        camp: testCamp,
        patients: [pDoneNoRef, pCustomRef],
        visits: [v1, v2],
      );
      final fakeReportRepo = _FakeReportingRepository(summary);
      final fakePatientRepo = _FakePatientRepository([pDoneNoRef, pCustomRef], {'00501': v1, '00502': v2});

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authStateProvider.overrideWith((_) => _FakeAuthViewModel(analystUser)),
            campStateProvider.overrideWith((_) => _FakeCampViewModel([testCamp])),
            reportingRepositoryProvider.overrideWithValue(fakeReportRepo),
            patientRepositoryProvider.overrideWithValue(fakePatientRepo),
            patientListProvider.overrideWith((_) => PatientListViewModel(fakePatientRepo)),
            lookupRepositoryProvider.overrideWithValue(_FakeLookupRepository(const {})),
            syncStateProvider.overrideWith((_) => _FakeSyncViewModel()),
            deviceSecurityProvider.overrideWith((_) => _FakeDeviceSecurityViewModel()),
          ],
          child: const MaterialApp(home: DataAnalystWorkstationPage()),
        ),
      );
      await tester.pumpAndSettle();

      // 1. Consultation dropdown now offers 'Unassigned / Blank (उल्लेख नभएको)'
      final consultDropdown = find.byKey(const ValueKey('treatment_level_filter_all'));
      expect(consultDropdown, findsOneWidget);
      await tester.ensureVisible(consultDropdown);
      await tester.tap(consultDropdown);
      await tester.pumpAndSettle();
      final unassignedOption = find.text('Unassigned / Blank (उल्लेख नभएको)').last;
      expect(unassignedOption, findsOneWidget);
      await tester.tap(unassignedOption);
      await tester.pumpAndSettle();

      expect(find.textContaining('Nirmala SurgeryDone'), findsOneWidget);
      expect(find.textContaining('Shanta DhulikhelRef'), findsNothing);

      // Reset Consultation back to All
      final consultDropdownNone = find.byKey(const ValueKey('treatment_level_filter_none'));
      await tester.ensureVisible(consultDropdownNone);
      await tester.tap(consultDropdownNone);
      await tester.pumpAndSettle();
      await tester.tap(find.text('All Consultations (सबै परामर्श)').last);
      await tester.pumpAndSettle();

      // 2. Surgical Referral dropdown dynamically includes custom 'Dhulikhel Hospital'
      final surgeryDropdown = find.byKey(const ValueKey('surgery_filter_all'));
      await tester.ensureVisible(surgeryDropdown);
      await tester.tap(surgeryDropdown);
      await tester.pumpAndSettle();
      final dhulikhelOption = find.text('Dhulikhel Hospital').last;
      expect(dhulikhelOption, findsOneWidget);
      await tester.tap(dhulikhelOption);
      await tester.pumpAndSettle();

      expect(find.textContaining('Shanta DhulikhelRef'), findsOneWidget);
      expect(find.textContaining('Nirmala SurgeryDone'), findsNothing);

      // Reset Surgical Referral back to All
      final surgeryDropdownCustom = find.byKey(const ValueKey('surgery_filter_hosp:dhulikhel hospital'));
      await tester.ensureVisible(surgeryDropdownCustom);
      await tester.tap(surgeryDropdownCustom);
      await tester.pumpAndSettle();
      await tester.tap(find.text('All / Any (सबै)').last);
      await tester.pumpAndSettle();

      // 3. Surgical Referral dropdown separates 'Referred for Surgery' from 'Surgery History / Done'
      final surgDropdown = find.byKey(const ValueKey('surgery_filter_all'));
      await tester.ensureVisible(surgDropdown);
      await tester.tap(surgDropdown);
      await tester.pumpAndSettle();
      final surgRefOption = find.text('Referred for Surgery (सिफारिस)').last;
      expect(surgRefOption, findsOneWidget);
      await tester.tap(surgRefOption);
      await tester.pumpAndSettle();

      // Nirmala (surgeryDone=true, NO surgicalReferral) must NOT match Referred for Surgery
      expect(find.textContaining('Shanta DhulikhelRef'), findsOneWidget);
      expect(find.textContaining('Nirmala SurgeryDone'), findsNothing);

      // Selecting 'Surgery History / Done' matches ONLY Nirmala
      final surgDropdownAny = find.byKey(const ValueKey('surgery_filter_any'));
      await tester.ensureVisible(surgDropdownAny);
      await tester.tap(surgDropdownAny);
      await tester.pumpAndSettle();
      final surgDoneOption = find.text('Surgery History / Done (शल्यक्रिया भएको)').last;
      expect(surgDoneOption, findsOneWidget);
      await tester.tap(surgDoneOption);
      await tester.pumpAndSettle();

      expect(find.textContaining('Nirmala SurgeryDone'), findsOneWidget);
      expect(find.textContaining('Shanta DhulikhelRef'), findsNothing);
      expect(fakeReportRepo.lastSurgicalReferralFilter, 'surgery_done');
    });
  });
}
