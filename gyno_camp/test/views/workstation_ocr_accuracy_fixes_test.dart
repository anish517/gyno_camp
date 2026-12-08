import 'dart:typed_data';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:gyno_camp/core/constants/app_constants.dart';
import 'package:gyno_camp/core/database/database_service.dart';
import 'package:gyno_camp/core/services/duplicate_detection_service.dart';
import 'package:gyno_camp/models/camp_model.dart';
import 'package:gyno_camp/models/camp_report_summary_model.dart';
import 'package:gyno_camp/models/clinical_visit_model.dart';
import 'package:gyno_camp/models/lookup_item_model.dart';
import 'package:gyno_camp/models/ocr_scan_result_model.dart';
import 'package:gyno_camp/models/patient_model.dart';
import 'package:gyno_camp/models/user_model.dart';
import 'package:gyno_camp/repositories/audit_repository.dart';
import 'package:gyno_camp/repositories/lookup_repository.dart';
import 'package:gyno_camp/repositories/ocr_repository.dart';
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

class _FakeCampViewModel extends StateNotifier<CampState> implements CampViewModel {
  _FakeCampViewModel({required CampModel active, required List<CampModel> all})
      : super(CampState(activeCamp: active, selectedCamp: active, camps: all));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeAuthViewModel extends StateNotifier<AuthState> implements AuthViewModel {
  _FakeAuthViewModel(UserModel user) : super(AuthState(currentUser: user));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _TrackingPatientRepository implements IPatientRepository {
  List<PatientModel> storedPatients = [];
  List<ClinicalVisitModel> visits = [];
  int initialVisitFetchCount = 0;

  @override
  Future<List<PatientModel>> getPatientsByCamp([
    String? campId,
    List<String>? allowedCampIds,
  ]) async {
    if (campId != null && campId != 'all') {
      return storedPatients.where((p) => p.campId == campId).toList();
    }
    if (allowedCampIds != null) {
      return storedPatients.where((p) => allowedCampIds.contains(p.campId)).toList();
    }
    return storedPatients;
  }

  @override
  Future<List<ClinicalVisitModel>> getClinicalVisits(
    String patientId, {
    String? patientUuid,
  }) async {
    initialVisitFetchCount++;
    return visits
        .where((v) => v.patientId == patientId || (patientUuid != null && v.patientId == patientUuid))
        .toList();
  }

  @override
  Future<ClinicalVisitModel?> getLatestClinicalVisit(
    String patientId, {
    String? patientUuid,
  }) async {
    final list = await getClinicalVisits(patientId, patientUuid: patientUuid);
    return list.isNotEmpty ? list.last : null;
  }

  @override
  Future<PatientModel?> getPatientByPatientId(String patientId) async {
    for (final p in storedPatients) {
      if (p.patientId == patientId) return p;
    }
    return null;
  }

  @override
  Future<PatientModel> registerPatient(
    PatientModel patient, {
    required String createdByUserId,
    required String createdByUserName,
    required String createdByUserRole,
    required String deviceId,
  }) async {
    storedPatients.add(patient);
    return patient;
  }

  @override
  Future<PatientModel> updatePatient(
    PatientModel patient, {
    required String updatedByUserId,
    required String updatedByUserName,
    required String updatedByUserRole,
    required String deviceId,
  }) async {
    storedPatients.removeWhere((p) => p.id == patient.id);
    storedPatients.add(patient);
    return patient;
  }

  @override
  Future<ClinicalVisitModel> saveClinicalVisit(
    ClinicalVisitModel visit, {
    required String createdByUserId,
    required String deviceId,
  }) async {
    visits.add(visit);
    return visit;
  }

  @override
  Future<List<PatientModel>> searchPatients({
    required String campId,
    required String query,
  }) async =>
      storedPatients;

  @override
  Future<DuplicateCheckResult> checkDuplicate({
    required String campId,
    required String firstName,
    required String surname,
    required int age,
    required String mobile,
    required String ward,
    String? spouseOrFatherName,
    String? maritalStatus,
    String? excludePatientUuid,
  }) async =>
      const DuplicateCheckResult.none();

  @override
  Future<bool> isPatientIdTaken(String patientId) async =>
      storedPatients.any((p) => p.patientId == patientId);

  @override
  Future<void> deletePatient(
    String patientIdOrUuid, {
    String deletedByUserId = 'usr-local',
    String deletedByUserName = 'Field Staff',
    String deletedByUserRole = 'DATA_TAKER',
    String deviceId = 'dev-local',
  }) async {}

  @override
  Future<void> deleteClinicalVisit(
    String visitId, {
    String deletedByUserId = 'usr-local',
    String deletedByUserName = 'Field Staff',
    String deletedByUserRole = 'DATA_TAKER',
    String deviceId = 'dev-local',
  }) async {}

  @override
  Future<ClinicalVisitModel> recordNurseSeenQuickVisit({
    required PatientModel patient,
    required String nurseName,
    List<String> attendingNurses = const [],
    String? treatmentLevel,
    String? notes,
    required String userId,
    required String deviceId,
  }) async =>
      throw UnimplementedError();
}

class _CapturingReportingRepository implements IReportingRepository {
  CampReportSummaryModel? customSummary;
  CampReportSummaryModel? lastExcelSummary;
  CampReportSummaryModel? lastPdfSummary;
  List<ClinicalVisitModel>? lastIndividualPdfAllVisits;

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
    return customSummary ?? CampReportSummaryModel.empty(generatedBy: generatedBy);
  }

  @override
  Future<List<int>> generateExcelReport(CampReportSummaryModel summary) async {
    lastExcelSummary = summary;
    return [1, 2, 3, 4];
  }

  @override
  Future<Uint8List> generateIndividualPatientPdf({
    required PatientModel patient,
    ClinicalVisitModel? visit,
    List<ClinicalVisitModel>? allVisits,
    CampModel? camp,
    String organizationName = AppConstants.defaultOrganizationName,
  }) async {
    lastIndividualPdfAllVisits = allVisits;
    return Uint8List.fromList([0x25, 0x50, 0x44, 0x46]);
  }

  @override
  Future<Uint8List> generatePdfReport(CampReportSummaryModel summary) async {
    lastPdfSummary = summary;
    return Uint8List.fromList([0x25, 0x50, 0x44, 0x46]);
  }

  @override
  Future<String> saveReportToFile({
    required List<int> bytes,
    required String filename,
    String? targetDirectoryPath,
  }) async =>
      '/tmp/$filename';

  @override
  Future<void> auditReportExport({
    required String userId,
    required String userName,
    required String userRole,
    required String deviceId,
    required String format,
    required String campCode,
    required int totalPatients,
    required String filePath,
  }) async {}
}

class _FakeLookupRepository implements ILookupRepository {
  List<LookupItemModel> items = [];

  @override
  Future<List<LookupItemModel>> getAllItems({String? campId, String? tenantId}) async => items;

  @override
  Future<List<LookupItemModel>> getItemsByCategory(
    String category, {
    String? campId,
    String? tenantId,
    List<String>? allowedCampIds,
    bool activeOnly = false,
  }) async {
    return items.where((i) => i.category == category && (!activeOnly || i.isActive)).toList();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  final camp1 = CampModel(
    id: 'camp-1',
    name: 'Budhanilkantha Camp',
    campCode: '4',
    organizationName: 'Women for Women',
    venue: 'Health Post',
    district: 'Kathmandu',
    province: 'Bagmati',
    municipality: 'Budhanilkantha',
    ward: '05',
    startDate: DateTime(2026, 1, 1),
    endDate: DateTime(2026, 1, 5),
    status: CampStatus.open,
    createdAt: DateTime(2026, 1, 1),
  );

  final analystUser = UserModel(
    id: 'usr-analyst',
    name: 'Dr. Analyst',
    email: 'analyst@gynocamp.org',
    phone: '9800000000',
    role: UserRole.dataAnalyst,
    assignedCampIds: const ['camp-1'],
  );

  Widget buildWorkstation({
    required _TrackingPatientRepository patientRepo,
    required _CapturingReportingRepository reportingRepo,
    _FakeLookupRepository? lookupRepo,
  }) {
    return ProviderScope(
      overrides: [
        patientRepositoryProvider.overrideWithValue(patientRepo),
        reportingRepositoryProvider.overrideWithValue(reportingRepo),
        lookupRepositoryProvider.overrideWithValue(lookupRepo ?? _FakeLookupRepository()),
        authStateProvider.overrideWith((ref) => _FakeAuthViewModel(analystUser)),
        campStateProvider.overrideWith((ref) => _FakeCampViewModel(active: camp1, all: [camp1])),
        patientListProvider.overrideWith((ref) => PatientListViewModel(patientRepo)),
        syncStateProvider.overrideWith((ref) => _FakeSyncViewModel()),
        deviceSecurityProvider.overrideWith((ref) => _FakeDeviceSecurityViewModel()),
      ],
      child: const MaterialApp(home: DataAnalystWorkstationPage()),
    );
  }

  group('P0 Shared Canonical Matchers (C3, C4, H2, H5)', () {
    test('C3: surgicalReferralMatchesFilter bridges Yellow Form & OCR normalized names and rejects placeholders', () {
      expect(
        ReportingRepository.surgicalReferralMatchesFilter('Local Government Hospital', 'loc government'),
        isTrue,
      );
      expect(
        ReportingRepository.surgicalReferralMatchesFilter('Scheer Memorial Hospital', 'Scheer Memorial'),
        isTrue,
      );
      expect(
        ReportingRepository.surgicalReferralMatchesFilter('None', 'Scheer Memorial'),
        isFalse,
      );
      expect(
        ReportingRepository.surgicalReferralMatchesFilter('N/A', 'loc government'),
        isFalse,
      );
    });

    test('C4: chiefComplaintMatchesFilter ignores free-text remarks and present:false entries', () {
      final visit = ClinicalVisitModel(
        id: 'v-c4',
        patientId: '00841',
        campId: 'camp-1',
        visitDate: DateTime(2026, 1, 2),
        anamnesisComplaints: const {
          'clinicalComplaints': ['urine'],
          'prolapse': {
            'present': false,
            'remarks': 'no discharge, mild back pain',
          },
          'urine': {
            'present': true,
            'duration': '> 1 year',
            'options': ['stress'],
          },
        },
        createdAt: DateTime(2026, 1, 2),
        createdByUserId: 'u1',
      );

      expect(
        ReportingRepository.chiefComplaintMatchesFilter(visit: visit, targetComplaint: 'urine'),
        isTrue,
      );
      expect(
        ReportingRepository.chiefComplaintMatchesFilter(visit: visit, targetComplaint: 'prolapse'),
        isFalse,
      );
      expect(
        ReportingRepository.chiefComplaintMatchesFilter(visit: visit, targetComplaint: 'discharge'),
        isFalse,
      );
      expect(
        ReportingRepository.chiefComplaintMatchesFilter(visit: visit, targetComplaint: 'lower_back_pain'),
        isFalse,
      );
    });

    test('H2 & H5: diagnosis word-boundary/synonym matching and medication accent folding & dosage filtering', () {
      expect(
        ReportingRepository.diagnosisMatchesFilter('Pelvic Inflammatory Disease (PID)', 'PID'),
        isTrue,
      );
      expect(
        ReportingRepository.diagnosisMatchesFilter('rapid heartbeat', 'PID'),
        isFalse,
      );
      expect(ReportingRepository.foldAccents('estradiol crème'), equals('estradiol cream'));
      expect(ReportingRepository.isRealMedication('1 tab daily'), isFalse);
      expect(ReportingRepository.isRealMedication('ring pessary'), isFalse);
      expect(ReportingRepository.isRealMedication('metronidazol'), isTrue);
    });
  });

  group('P0 & P1 Workstation Accuracy Fixes (C1, C2, C3, C5, H1, H3, H5, H6)', () {
    testWidgets('C2 & C5: Unstaged POP visit shows 0 Evaluated (not 1 Evaluated) and missing visits never infinite-loop', (tester) async {
      tester.view.physicalSize = const Size(1400, 2200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final patientRepo = _TrackingPatientRepository();
      final reportingRepo = _CapturingReportingRepository();

      // Exact screenshot scenario: Anjali Magar (BP 120/78, 1 Rx, null POP stage) + 1 registration-only patient
      final anjali = PatientModel(
        id: 'pat-anjali',
        patientId: '00841',
        campId: 'camp-1',
        campCode: '4',
        intakeDate: DateTime(2026, 1, 2),
        firstName: 'ANJALI',
        surname: 'MAGAR',
        age: 38,
        mobile: '9857612345',
        district: 'Palpa',
        municipality: 'TANSEN',
        ward: '05',
        hasClinicalVisit: true,
        createdAt: DateTime(2026, 1, 2),
        createdByUserId: 'u1',
        createdByDeviceId: 'd1',
      );
      final regOnly = PatientModel(
        id: 'pat-reg-only',
        patientId: '00842',
        campId: 'camp-1',
        campCode: '4',
        intakeDate: DateTime(2026, 1, 2),
        firstName: 'MINA',
        surname: 'LAMA',
        age: 0, // Blank OCR age
        mobile: '',
        district: 'Palpa',
        municipality: 'TANSEN',
        ward: '01',
        hasClinicalVisit: false,
        createdAt: DateTime(2026, 1, 2),
        createdByUserId: 'u1',
        createdByDeviceId: 'd1',
      );

      final anjaliVisit = ClinicalVisitModel(
        id: 'vis-anjali',
        patientId: '00841',
        campId: 'camp-1',
        visitDate: DateTime(2026, 1, 2),
        systolicBp: 120,
        diastolicBp: 78,
        highestPopStage: null,
        medications: const ['metronidazol', '1 tab daily', 'ring pessary'],
        pessarySize: '70mm', // Size without type -> should count in Pessaries Fitted KPI
        surgicalReferral: 'None', // Placeholder -> must NOT count in Surgical Candidates KPI
        createdAt: DateTime(2026, 1, 2),
        createdByUserId: 'u1',
      );

      patientRepo.storedPatients = [anjali, regOnly];
      patientRepo.visits = [anjaliVisit];
      reportingRepo.customSummary = CampReportSummaryModel(
        campId: 'camp-1',
        campCode: '4',
        campName: 'Budhanilkantha Camp',
        district: 'Kathmandu',
        municipality: 'Budhanilkantha',
        venue: 'Health Post',
        startDate: DateTime(2026, 1, 1),
        endDate: DateTime(2026, 1, 5),
        generatedAt: DateTime(2026, 1, 5),
        generatedBy: 'Dr. Analyst',
        totalPatientsRegistered: 2,
        totalVisitsRecorded: 1,
        ageGroups: const {'36-50': 1},
        maritalStatusCounts: const {},
        wardCounts: const {'05': 1},
        anteriorStages: const {0: 0, 1: 0, 2: 0, 3: 0},
        middleStages: const {0: 0, 1: 0, 2: 0, 3: 0, 4: 0},
        posteriorStages: const {0: 0, 1: 0, 2: 0, 3: 0},
        highestPopStages: const {0: 0, 1: 0, 2: 0, 3: 0, 4: 0},
        significantPopCount: 0,
        significantPopPercentage: 0.0,
        diagnosisCounts: const {},
        hypertensionCount: 0,
        hyperglycemiaCount: 0,
        urinePositiveCount: 0,
        pregnancyPositiveCount: 0,
        pessaryCounts: const {'Ring': 1},
        totalPessariesInserted: 1,
        pelvicFloorCounselingCount: 0,
        surgicalReferralCounts: const {},
        totalSurgicalReferrals: 0,
        followUpDestinationCounts: const {},
        medicationDispensedCounts: const {'metronidazol': 1},
        totalPrescriptionsCount: 1,
        patients: [anjali, regOnly],
        visits: [anjaliVisit],
      );

      await tester.pumpWidget(buildWorkstation(
        patientRepo: patientRepo,
        reportingRepo: reportingRepo,
      ));
      await tester.pumpAndSettle();

      // C5: pumpAndSettle finished cleanly and regOnly's visit was only probed ONCE (no infinite loop!)
      expect(patientRepo.initialVisitFetchCount, lessThanOrEqualTo(2));

      // C2: POP Staging chart must read '0 Evaluated' (NOT '1 Evaluated') when highestPopStage == null
      expect(find.text('0 Evaluated'), findsOneWidget);
      expect(find.text('1 Evaluated'), findsNothing);

      // H5: Pessaries Fitted counts size-only pessary (1), placeholder 'None' referral excluded
      expect(find.text('Pessaries Fitted: 1'), findsOneWidget);
      expect(find.text('Ref: None'), findsNothing);

      // H3: Blank age (0) renders 'Age: Not recorded' (NOT 'Age: 0y') and Age chart displays Unspecified Age
      expect(find.textContaining('Age: Not recorded'), findsOneWidget);
      expect(find.textContaining('Age: 0y'), findsNothing);
      expect(find.textContaining('Unspecified Age'), findsOneWidget);
    });

    testWidgets('C1 & H6: Client-only HTN filter updates POP/Treatment charts & Excel export, and PDF Dossier passes allVisits', (tester) async {
      tester.view.physicalSize = const Size(1400, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final patientRepo = _TrackingPatientRepository();
      final reportingRepo = _CapturingReportingRepository();

      final htnPatient = PatientModel(
        id: 'pat-htn',
        patientId: '00901',
        campId: 'camp-1',
        campCode: '4',
        intakeDate: DateTime(2026, 1, 2),
        firstName: 'Sita',
        surname: 'Thapa',
        age: 45,
        mobile: '9846123456',
        district: 'Kaski',
        municipality: 'Pokhara',
        ward: '09',
        hasClinicalVisit: true,
        createdAt: DateTime(2026, 1, 2),
        createdByUserId: 'u1',
        createdByDeviceId: 'd1',
      );
      final normPatient = PatientModel(
        id: 'pat-norm',
        patientId: '00902',
        campId: 'camp-1',
        campCode: '4',
        intakeDate: DateTime(2026, 1, 2),
        firstName: 'Rama',
        surname: 'Gurung',
        age: 32,
        mobile: '9846000001',
        district: 'Kaski',
        municipality: 'Pokhara',
        ward: '03',
        hasClinicalVisit: true,
        createdAt: DateTime(2026, 1, 2),
        createdByUserId: 'u1',
        createdByDeviceId: 'd1',
      );

      final vHtn = ClinicalVisitModel(
        id: 'vis-htn',
        patientId: '00901',
        campId: 'camp-1',
        visitDate: DateTime(2026, 1, 2),
        systolicBp: 155,
        diastolicBp: 95,
        highestPopStage: 3,
        surgicalReferral: 'Local Government Hospital',
        medications: const ['metronidazol'],
        createdAt: DateTime(2026, 1, 2),
        createdByUserId: 'u1',
      );
      final vHtnFollowUp = ClinicalVisitModel(
        id: 'vis-htn-fu',
        patientId: '00901',
        campId: 'camp-1',
        visitDate: DateTime(2026, 2, 2),
        isFollowUp: true,
        followUpNotes: 'BP controlled on follow-up',
        createdAt: DateTime(2026, 2, 2),
        createdByUserId: 'u1',
      );
      final vNorm = ClinicalVisitModel(
        id: 'vis-norm',
        patientId: '00902',
        campId: 'camp-1',
        visitDate: DateTime(2026, 1, 2),
        systolicBp: 118,
        diastolicBp: 76,
        highestPopStage: 0,
        pessaryType: 'ring',
        pessarySize: '70mm',
        createdAt: DateTime(2026, 1, 2),
        createdByUserId: 'u1',
      );

      patientRepo.storedPatients = [htnPatient, normPatient];
      patientRepo.visits = [vHtn, vHtnFollowUp, vNorm];
      reportingRepo.customSummary = CampReportSummaryModel(
        campId: 'camp-1',
        campCode: '4',
        campName: 'Budhanilkantha Camp',
        district: 'Kathmandu',
        municipality: 'Budhanilkantha',
        venue: 'Health Post',
        startDate: DateTime(2026, 1, 1),
        endDate: DateTime(2026, 1, 5),
        generatedAt: DateTime(2026, 1, 5),
        generatedBy: 'Dr. Analyst',
        totalPatientsRegistered: 2,
        totalVisitsRecorded: 2,
        ageGroups: const {'20-35': 1, '36-50': 1},
        maritalStatusCounts: const {},
        wardCounts: const {'09': 1, '03': 1},
        anteriorStages: const {0: 1, 1: 0, 2: 0, 3: 1},
        middleStages: const {0: 0, 1: 0, 2: 0, 3: 0, 4: 0},
        posteriorStages: const {0: 0, 1: 0, 2: 0, 3: 0},
        highestPopStages: const {0: 1, 1: 0, 2: 0, 3: 1, 4: 0},
        significantPopCount: 1,
        significantPopPercentage: 50.0,
        diagnosisCounts: const {},
        hypertensionCount: 1,
        hyperglycemiaCount: 0,
        urinePositiveCount: 0,
        pregnancyPositiveCount: 0,
        pessaryCounts: const {'Ring': 1},
        totalPessariesInserted: 1,
        pelvicFloorCounselingCount: 0,
        surgicalReferralCounts: const {'Local Government Hospital': 1},
        totalSurgicalReferrals: 1,
        followUpDestinationCounts: const {},
        medicationDispensedCounts: const {'metronidazol': 1},
        totalPrescriptionsCount: 1,
        patients: [htnPatient, normPatient],
        visits: [vHtn, vNorm],
      );

      await tester.pumpWidget(buildWorkstation(
        patientRepo: patientRepo,
        reportingRepo: reportingRepo,
      ));
      await tester.pumpAndSettle();

      // Initially 2 Evaluated in POP Staging chart
      expect(find.text('2 Evaluated'), findsOneWidget);

      // Enable client-only Hypertension filter
      final htnChip = find.textContaining('Hypertension Alert (HTN >= 140/90)');
      await tester.ensureVisible(htnChip);
      await tester.tap(htnChip);
      await tester.pumpAndSettle();

      // C1: POP Staging chart must update from '2 Evaluated' -> '1 Evaluated'
      expect(find.text('1 Evaluated'), findsOneWidget);
      expect(find.text('2 Evaluated'), findsNothing);

      // C1: Clicking Export Excel must export ONLY the 1 filtered HTN patient
      final exportExcelBtn = find.text('Export Excel (एक्सेल)');
      await tester.ensureVisible(exportExcelBtn);
      await tester.tap(exportExcelBtn);
      await tester.pumpAndSettle();
      expect(reportingRepo.lastExcelSummary, isNotNull);
      expect(reportingRepo.lastExcelSummary!.patients.length, equals(1));
      expect(reportingRepo.lastExcelSummary!.patients.first.patientId, equals('00901'));

      // Also verify sidebar 'Export Excel Dataset' button exports ONLY the 1 filtered HTN patient
      reportingRepo.lastExcelSummary = null;
      final sidebarExportBtn = find.text('Export Excel Dataset');
      await tester.ensureVisible(sidebarExportBtn);
      await tester.tap(sidebarExportBtn);
      await tester.pumpAndSettle();
      expect(reportingRepo.lastExcelSummary, isNotNull);
      expect(reportingRepo.lastExcelSummary!.patients.length, equals(1));
      expect(reportingRepo.lastExcelSummary!.patients.first.patientId, equals('00901'));

      // Verify sidebar 'Export Filtered PDF (1)' button ALSO exports ONLY the 1 filtered HTN patient
      reportingRepo.lastPdfSummary = null;
      final exportFilteredPdfBtn = find.text('Export Filtered PDF (1)');
      expect(exportFilteredPdfBtn, findsWidgets);
      await tester.ensureVisible(exportFilteredPdfBtn.first);
      await tester.tap(exportFilteredPdfBtn.first);
      await tester.pumpAndSettle();
      expect(reportingRepo.lastPdfSummary, isNotNull);
      expect(reportingRepo.lastPdfSummary!.patients.length, equals(1));
      expect(reportingRepo.lastPdfSummary!.patients.first.patientId, equals('00901'));
      expect(reportingRepo.lastPdfSummary!.appliedFilters['Vitals Alert'], equals('HTN >= 140/90'));

      // H6: Clicking PDF Dossier on Workstation passes ALL visits (including follow-up)
      final pdfDossierBtn = find.text('PDF Dossier');
      await tester.ensureVisible(pdfDossierBtn);
      await tester.tap(pdfDossierBtn);
      await tester.pumpAndSettle();
      expect(reportingRepo.lastIndividualPdfAllVisits, isNotNull);
      expect(reportingRepo.lastIndividualPdfAllVisits!.length, equals(2));
      expect(
        reportingRepo.lastIndividualPdfAllVisits!.any((v) => v.isFollowUp),
        isTrue,
      );
    });

    testWidgets('H1: Inspect Patient Dossier shows Not recorded (no fabricated 0 / Health Post), clean BP/pessary, and full OCR fields', (tester) async {
      tester.view.physicalSize = const Size(1400, 2200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final patientRepo = _TrackingPatientRepository();
      final reportingRepo = _CapturingReportingRepository();

      final p = PatientModel(
        id: 'pat-h1',
        patientId: '00950',
        campId: 'camp-1',
        campCode: '4',
        intakeDate: DateTime(2026, 1, 2),
        firstName: 'Kamala',
        surname: 'Pun',
        age: 0,
        mobile: '9841223344',
        district: 'Palpa',
        municipality: 'Tansen',
        ward: '04',
        reasonsForVisit: const ['something hanging out'],
        treatmentLevel: 'gyno_checkup',
        hasClinicalVisit: true,
        createdAt: DateTime(2026, 1, 2),
        createdByUserId: 'u1',
        createdByDeviceId: 'd1',
      );
      final v = ClinicalVisitModel(
        id: 'vis-h1',
        patientId: '00950',
        campId: 'camp-1',
        visitDate: DateTime(2026, 1, 2),
        deliveries: 3,
        livingChildren: 3,
        abortions: null, // Must render 'Not recorded', NOT '0'
        systolicBp: 120,
        diastolicBp: null, // Must render '120/— mmHg', NOT '120/null mmHg'
        ecgNotes: 'Normal Sinus',
        uterusInside: true,
        pelvicFloorTone: 'weak',
        vaginaRemarks: 'Thin white discharge',
        anamnesisComplaints: const {
          'clinicalComplaints': ['discharge'],
          'discharge': {'present': true, 'duration': '< 1 month', 'options': ['white']},
          'prolapse': {'present': false},
        },
        diagnoses: const ['bacterial vaginosis'],
        counseling: const ['weak pelvic floor'],
        pessaryType: null,
        pessarySize: '70mm', // Size-only must render 'Ring (70mm)', NOT 'None' or 'ring ()'
        followUpDestination: null, // Must render 'Not recorded', NOT 'Health Post'
        outtakeNotes: 'Review after 3 months',
        primaryDoctorName: 'Dr. Anish Tiwari (NMC: 222/222)',
        primaryNurseName: 'Aaayusha (NNC: 333/333)',
        createdAt: DateTime(2026, 1, 2),
        createdByUserId: 'u1',
      );

      patientRepo.storedPatients = [p];
      patientRepo.visits = [v];

      await tester.pumpWidget(buildWorkstation(
        patientRepo: patientRepo,
        reportingRepo: reportingRepo,
      ));
      await tester.pumpAndSettle();

      final inspectBtn = find.widgetWithText(OutlinedButton, 'Inspect');
      await tester.ensureVisible(inspectBtn);
      await tester.tap(inspectBtn);
      await tester.pumpAndSettle();

      // No fabricated defaults or broken formatting
      expect(find.text('Health Post'), findsNothing);
      expect(find.textContaining('120/null'), findsNothing);
      expect(find.text('120/— mmHg'), findsOneWidget);
      expect(find.text('Ring (70mm)'), findsOneWidget);
      expect(find.text('Not recorded'), findsWidgets);

      // Previously omitted OCR clinical fields are now rendered
      expect(find.text('Normal Sinus'), findsOneWidget);
      expect(find.text('weak'), findsOneWidget);
      expect(find.text('Thin white discharge'), findsOneWidget);
      expect(find.text('weak pelvic floor'), findsOneWidget);
      expect(find.text('Review after 3 months'), findsOneWidget);
      expect(find.textContaining('Discharge / Itching (पानी बग्ने / चिलाउने) — Duration: < 1 month • white'), findsOneWidget);
    });
  });

  group('P1 H4: Page-1-Only Registration Scan Does Not Fabricate Empty Clinical Visit', () {
    test('OcrScanResultModel.merge leaves anamnesisDate null when Station 1 is blank, and commitVerifiedScan skips empty visit', () async {
      final testDb = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
      addTearDown(() async => testDb.close());
      final dbService = DatabaseService();
      await dbService.initializeTestDb(testDb);
      final db = await dbService.database;
      await db.insert('camps', camp1.toMap());

      final auditRepo = AuditRepository(databaseService: dbService);
      final patientRepo = PatientRepository(
        databaseService: dbService,
        auditRepository: auditRepo,
      );
      final ocrRepo = OcrRepository(
        databaseService: dbService,
        patientRepository: patientRepo,
        auditRepository: auditRepo,
      );

      final page1RegOnly = OcrScanResultModel(
        pageNumber: 1,
        isDualPage: false,
        rawText: 'Page 1 registration only',
        intakeDate: '2083-04-10',
        anamnesisDate: null,
        demographics: const {
          'firstName': 'GITA',
          'surname': 'SHRESTHA',
          'age': 35,
          'ward': '02',
          'district': 'Kathmandu',
          'municipality': 'Budhanilkantha',
          'intakeDate': '2083-04-10',
        },
        obstetrics: const {},
        vitals: const {},
        popStaging: const {},
        diagnoses: const [],
        medications: const [],
        fieldConfidences: const {'firstName': 0.95},
        overallConfidence: 0.95,
        scannedAt: DateTime(2026, 7, 26),
      );
      final blankPage2 = OcrScanResultModel.empty().copyWith(pageNumber: 2);

      // 1. Merge must NOT auto-populate anamnesisDate when Station 1 has zero data
      final merged = OcrScanResultModel.merge(page1RegOnly, blankPage2);
      expect(merged.anamnesisDate, isNull);

      // 2. Even if anamnesisDate is explicitly set on a registration-only scan with zero clinical data,
      // commitVerifiedScan must NOT fabricate an empty clinical_visits row.
      final regWithHeaderDate = page1RegOnly.copyWith(anamnesisDate: '2083-04-10');
      final savedPatient = await ocrRepo.commitVerifiedScan(
        verifiedScan: regWithHeaderDate,
        campId: camp1.id,
        campCode: camp1.campCode,
        userId: 'usr-1',
        userName: 'Staff',
        userRole: 'DataTaker',
        deviceId: 'dev-1',
      );

      final visits = await patientRepo.getClinicalVisits(
        savedPatient.patientId,
        patientUuid: savedPatient.id,
      );
      expect(visits, isEmpty);
    });
  });
}
