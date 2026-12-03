import 'dart:convert';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gyno_camp/core/constants/clinical_constants.dart';
import 'package:gyno_camp/core/services/ocr_form_service.dart';
import 'package:gyno_camp/core/services/pdf_report_service.dart';
import 'package:gyno_camp/core/services/report_aggregation_service.dart';
import 'package:gyno_camp/core/theme/app_theme.dart';
import 'package:gyno_camp/models/camp_model.dart';
import 'package:gyno_camp/models/camp_report_summary_model.dart';
import 'package:gyno_camp/models/clinical_visit_model.dart';
import 'package:gyno_camp/models/lookup_item_model.dart';
import 'package:gyno_camp/models/ocr_scan_result_model.dart';
import 'package:gyno_camp/models/patient_model.dart';
import 'package:gyno_camp/models/user_model.dart';
import 'package:gyno_camp/repositories/lookup_repository.dart';
import 'package:gyno_camp/repositories/ocr_repository.dart';
import 'package:gyno_camp/repositories/patient_repository.dart';
import 'package:gyno_camp/repositories/reporting_repository.dart';
import 'package:gyno_camp/viewmodels/auth_viewmodel.dart';
import 'package:gyno_camp/viewmodels/camp_viewmodel.dart';
import 'package:gyno_camp/viewmodels/device_security_viewmodel.dart';
import 'package:gyno_camp/viewmodels/master_lookup_viewmodel.dart';
import 'package:gyno_camp/viewmodels/ocr_scan_viewmodel.dart';
import 'package:gyno_camp/viewmodels/patient_list_viewmodel.dart';
import 'package:gyno_camp/viewmodels/patient_registration_viewmodel.dart';
import 'package:gyno_camp/viewmodels/reporting_viewmodel.dart';
import 'package:gyno_camp/viewmodels/sync_viewmodel.dart';
import 'package:gyno_camp/views/dashboard/home_gateway_view.dart';
import 'package:gyno_camp/views/patient/clinical_assessment_view.dart';
import 'package:gyno_camp/views/patient/clinical_history_panel.dart';
import 'package:gyno_camp/views/scanner/form_scan_view.dart';

class _StubSyncViewModel extends StateNotifier<SyncState> implements SyncViewModel {
  _StubSyncViewModel() : super(const SyncState(isOnline: false));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StubDeviceSecurityViewModel extends StateNotifier<DeviceSecurityState>
    implements DeviceSecurityViewModel {
  _StubDeviceSecurityViewModel()
      : super(const DeviceSecurityState(
          hardwareFingerprint: 'test-fp',
          isInitialized: true,
          isChecking: false,
          isAppLocked: false,
        ));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StubAuthViewModel extends StateNotifier<AuthState> implements AuthViewModel {
  _StubAuthViewModel(UserModel user) : super(AuthState(currentUser: user));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StubCampViewModel extends StateNotifier<CampState> implements CampViewModel {
  _StubCampViewModel(CampModel camp)
      : super(CampState(activeCamp: camp, selectedCamp: camp, camps: [camp]));

  @override
  Future<void> loadCamps({bool silent = false}) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StubLookupRepository implements ILookupRepository {
  final List<LookupItemModel> items;
  _StubLookupRepository([this.items = const []]);

  @override
  Future<List<LookupItemModel>> getAllItems({String? campId, String? tenantId}) async => items;

  @override
  Future<List<LookupItemModel>> getItemsByCategory(
    String category, {
    String? tenantId,
    String? campId,
    List<String>? allowedCampIds,
    bool activeOnly = false,
  }) async {
    return items.where((i) => i.category == category && (!activeOnly || i.isActive)).toList();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StubPatientRepository implements IPatientRepository {
  final List<PatientModel> patients;
  final List<ClinicalVisitModel> visits;

  _StubPatientRepository({this.patients = const [], this.visits = const []});

  @override
  Future<List<PatientModel>> getPatientsByCamp([String? campId, List<String>? allowedCampIds]) async =>
      patients;

  @override
  Future<PatientModel?> getPatientByPatientId(String patientId) async {
    for (final p in patients) {
      if (p.patientId == patientId || p.id == patientId) return p;
    }
    return null;
  }

  @override
  Future<List<ClinicalVisitModel>> getClinicalVisits(String patientId, {String? patientUuid}) async {
    return visits
        .where((v) => v.patientId == patientId || (patientUuid != null && v.patientId == patientUuid))
        .toList();
  }

  @override
  Future<ClinicalVisitModel?> getLatestClinicalVisit(String patientId, {String? patientUuid}) async {
    final list = await getClinicalVisits(patientId, patientUuid: patientUuid);
    return list.isNotEmpty ? list.last : null;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StubOcrRepository implements IOcrRepository {
  @override
  Future<List<OfflineScanQueueItem>> getScanPhotoArchiveForPatient({
    String? patientUuid,
    String? patientId,
    String? campId,
    bool includePending = false,
  }) async =>
      const [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StubReportingRepository implements IReportingRepository {
  final CampReportSummaryModel summary;
  _StubReportingRepository(this.summary);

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
    String? complaintFilter,
    String? visitReasonFilter,
    String? treatmentLevelFilter,
  }) async =>
      summary;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final testCamp = CampModel(
    id: 'camp-rs',
    campCode: 'RS01',
    name: 'Routine Screening Camp',
    organizationName: 'Women for Women',
    province: 'Bagmati',
    district: 'Kathmandu',
    municipality: 'Budhanilkantha',
    ward: '05',
    venue: 'Health Post',
    startDate: DateTime(2026, 4, 1),
    endDate: DateTime(2026, 4, 5),
    status: CampStatus.open,
    createdAt: DateTime(2026, 4, 1),
  );

  const analystUser = UserModel(
    id: 'usr-1',
    name: 'Dr. Analyst',
    email: 'analyst@test.org',
    phone: '9800000000',
    role: UserRole.superAdmin,
  );

  final testPatient = PatientModel(
    id: 'pat-rs-1',
    patientId: '00841',
    campId: 'camp-rs',
    campCode: 'RS01',
    intakeDate: DateTime(2026, 4, 1),
    firstName: 'ANJALI',
    surname: 'MAGAR',
    age: 38,
    mobile: '9857612345',
    province: 'Lumbini',
    district: 'Palpa',
    municipality: 'TANSEN',
    ward: '05',
    reasonsForVisit: const ['checkup'],
    hasClinicalVisit: true,
    createdAt: DateTime(2026, 4, 1),
    createdByUserId: 'usr-1',
    createdByDeviceId: 'dev-1',
  );

  group('Station 1 checkup -> routine screening Unit & OCR Parsing Tests', () {
    test('ClinicalConstants defines canonical routine screening and normalizes legacy wellness variant', () {
      expect(ClinicalConstants.checkupSubOptions, equals(const ['routine screening']));
      expect(ClinicalConstants.normalizeComplaintSubOption('routine screening'), equals('routine screening'));
      expect(ClinicalConstants.normalizeComplaintSubOption('Routine Wellness Screening'), equals('routine screening'));
      expect(ClinicalConstants.normalizeComplaintSubOption('wellness screening'), equals('routine screening'));
      expect(ClinicalConstants.normalizeComplaintSubOption('follow-up checkup'), equals('follow-up checkup'));
    });

    test('OcrFormService parses [X] checkup + [X] routine screening in both grid and flat-text fallback', () {
      final ocrService = OcrFormService();

      // 1. Structured Station 1 grid
      const gridText = '''
STATION 1: ANAMNESIS & OBSTETRIC HISTORY
Anamnesis Date: 2083-01-15 BS  NR deliveries: 2  NR living children: 2  NR abortion: 0
[ ] something hanging out
since when: [ ] < 1month [ ] < 1 year
[ ] discharge / itching
since when: [ ] < 1month
[ ] problems passing urine
since when: [ ] < 1month
[ ] problems passing stool
since when: [ ] < 1month
[ ] menstrual problem
[ ] infertility
[ ] lower abdomen pain
[ ] lower back pain
[X] checkup (सामान्य जाँच)
[X] routine screening remarks: annual camp check
FOR OFFICIAL USE ONLY
''';
      final gridParsed = ocrService.parseFormText(gridText, pageNumber: 1);
      final gridComplaints = (gridParsed.obstetrics['clinicalComplaints'] as List?) ?? const [];
      final gridDetails = (gridParsed.obstetrics['complaintDetails'] as Map?) ?? const {};
      expect(gridComplaints, contains('checkup'));
      expect((gridDetails['checkup'] as Map?)?['options'], equals(const ['routine screening']));
      expect((gridDetails['checkup'] as Map?)?['subOption'], equals('routine screening'));
      expect((gridDetails['checkup'] as Map?)?['remarks'], equals('annual camp check'));

      // 2. Non-grid flat-text fallback
      const fallbackText = '''
STATION 1: ANAMNESIS & OBSTETRIC HISTORY
NR deliveries: 1
[X] routine screening
STATION 2
''';
      final fallbackParsed = ocrService.parseFormText(fallbackText, pageNumber: 1);
      final fbComplaints = (fallbackParsed.obstetrics['clinicalComplaints'] as List?) ?? const [];
      final fbDetails = (fallbackParsed.obstetrics['complaintDetails'] as Map?) ?? const {};
      expect(fbComplaints, contains('checkup'));
      expect((fbDetails['checkup'] as Map?)?['options'], equals(const ['routine screening']));
    });

    test('PdfReportService generates valid Filled Yellow Form & Individual Dossier PDFs from subOption-only routine screening', () async {
      final pdfService = PdfReportService();
      final visit = ClinicalVisitModel(
        id: 'vis-pdf-rs',
        patientId: testPatient.patientId,
        campId: testCamp.id,
        visitDate: DateTime(2026, 4, 1),
        anamnesisComplaints: const {
          'clinicalComplaints': ['checkup'],
          'checkup': {
            'present': true,
            'active': true,
            'subOption': 'routine wellness screening',
            'remarks': 'annual check',
          },
        },
        createdAt: DateTime(2026, 4, 1),
        createdByUserId: 'usr-1',
      );

      final filledFormBytes = await pdfService.generatePatientRegistrationFormPdf(
        camp: testCamp,
        patient: testPatient,
        visit: visit,
      );
      expect(filledFormBytes, isNotEmpty);
      expect(utf8.decode(filledFormBytes.sublist(0, 5)), equals('%PDF-'));

      final dossierBytes = await pdfService.generateIndividualPatientPdf(
        patient: testPatient,
        visit: visit,
        allVisits: [visit],
        camp: testCamp,
      );
      expect(dossierBytes, isNotEmpty);
      expect(utf8.decode(dossierBytes.sublist(0, 5)), equals('%PDF-'));
    });
  });

  group('Station 1 checkup -> routine screening Widget Tests (OCR Review, Clinical Intake, History, Workstation)', () {
    testWidgets('FormScanView shows ONLY routine screening for checkup after OCR scan and highlights it', (tester) async {
      tester.view.physicalSize = const Size(1400, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final container = ProviderContainer(
        overrides: [
          lookupRepositoryProvider.overrideWithValue(_StubLookupRepository()),
          authStateProvider.overrideWith((_) => _StubAuthViewModel(analystUser)),
          campStateProvider.overrideWith((_) => _StubCampViewModel(testCamp)),
          syncStateProvider.overrideWith((_) => _StubSyncViewModel()),
          deviceSecurityProvider.overrideWith((_) => _StubDeviceSecurityViewModel()),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const FormScanView(),
          ),
        ),
      );
      await tester.pump();

      // Inject scanned Page 1 result containing checkup + routine screening
      final scanResult = OcrScanResultModel.empty().copyWith(
        rawText: 'checkup routine screening',
        scannedAt: DateTime(2026, 4, 1),
        pageNumber: 1,
        detectedPage: 1,
        ocrEngine: 'gemini_flash',
        demographics: const {
          'firstName': 'ANJALI',
          'surname': 'MAGAR',
          'age': 38,
          'reasonsForVisit': ['checkup'],
        },
        obstetrics: const {
          'deliveries': 2,
          'livingChildren': 2,
          'abortions': 0,
          'clinicalComplaints': ['checkup'],
          'complaintDetails': {
            'checkup': {
              'duration': '',
              'remarks': 'annual check',
              'subOption': 'routine screening',
              'subOptions': ['routine screening'],
            },
          },
        },
      );
      container.read(ocrScanProvider.notifier).state = container.read(ocrScanProvider).copyWith(
            scanResult: scanResult,
          );
      await tester.pumpAndSettle();

      // Switch to 2. Obstetric History tab
      final obsTab = find.text('2. Obstetric History');
      expect(obsTab, findsOneWidget);
      await tester.tap(obsTab);
      await tester.pumpAndSettle();

      // Scroll to checkup card and assert ONLY 'routine screening' chip exists and is selected
      final rsChipFinder = find.widgetWithText(FilterChip, 'routine screening');
      await tester.scrollUntilVisible(
        rsChipFinder,
        300,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pumpAndSettle();

      expect(rsChipFinder, findsOneWidget);
      expect(tester.widget<FilterChip>(rsChipFinder).selected, isTrue);
      expect(find.text('routine wellness screening'), findsNothing);
      expect(find.text('follow-up checkup'), findsNothing);
      expect(find.text('general counseling'), findsNothing);
    });

    testWidgets('ClinicalAssessmentView Station 1 shows ONLY routine screening (selected) and preserves legacy saved options only when present', (tester) async {
      tester.view.physicalSize = const Size(1280, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final visit = ClinicalVisitModel(
        id: 'vis-ca-rs',
        patientId: testPatient.patientId,
        campId: testCamp.id,
        visitDate: DateTime(2026, 4, 1),
        anamnesisComplaints: const {
          'clinicalComplaints': ['checkup'],
          'checkup': {
            'present': true,
            'active': true,
            'options': ['routine screening'],
            'subOptions': ['routine screening'],
            'subOption': 'routine screening',
            'remarks': '',
          },
        },
        createdAt: DateTime(2026, 4, 1),
        createdByUserId: 'usr-1',
      );

      final stubRepo = _StubPatientRepository(patients: [testPatient], visits: [visit]);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            patientRepositoryProvider.overrideWithValue(stubRepo),
            lookupRepositoryProvider.overrideWithValue(_StubLookupRepository()),
            authStateProvider.overrideWith((_) => _StubAuthViewModel(analystUser)),
            campStateProvider.overrideWith((_) => _StubCampViewModel(testCamp)),
            syncStateProvider.overrideWith((_) => _StubSyncViewModel()),
            deviceSecurityProvider.overrideWith((_) => _StubDeviceSecurityViewModel()),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: ClinicalAssessmentView(
              patient: testPatient,
              initialVisit: visit,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final rsChipFinder = find.widgetWithText(FilterChip, 'routine screening');
      await tester.scrollUntilVisible(
        rsChipFinder,
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();

      expect(rsChipFinder, findsOneWidget);
      expect(tester.widget<FilterChip>(rsChipFinder).selected, isTrue);
      expect(find.text('routine wellness screening'), findsNothing);
      expect(find.text('follow-up checkup'), findsNothing);
      expect(find.text('general counseling'), findsNothing);
    });

    testWidgets('ClinicalHistoryPanel displays Checkup (routine screening) cleanly, normalizes legacy wellness variant, and skips present:false entries', (tester) async {
      tester.view.physicalSize = const Size(1280, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final visit = ClinicalVisitModel(
        id: 'vis-ch-rs',
        patientId: testPatient.patientId,
        campId: testCamp.id,
        visitDate: DateTime(2026, 4, 1),
        anamnesisComplaints: const {
          'clinicalComplaints': ['checkup'],
          'checkup': {
            'present': true,
            'active': true,
            'subOption': 'routine wellness screening',
            'options': ['routine screening'],
            'remarks': 'annual check',
          },
          'prolapse': {
            'present': false,
            'active': false,
            'remarks': 'unchecked leftover note',
          },
        },
        createdAt: DateTime(2026, 4, 1),
        createdByUserId: 'usr-1',
      );

      final stubRepo = _StubPatientRepository(patients: [testPatient], visits: [visit]);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            syncStateProvider.overrideWith((_) => _StubSyncViewModel()),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: Scaffold(
              body: ClinicalHistoryPanel(
                patient: testPatient,
                camp: testCamp,
                orgName: 'Women for Women',
                repo: stubRepo,
                ocrRepo: _StubOcrRepository(),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Complaint: Checkup (routine screening • annual check)'), findsOneWidget);
      expect(find.textContaining('routine wellness screening'), findsNothing);
      expect(find.textContaining('unchecked leftover note'), findsNothing);
    });

    testWidgets('Workstation Inspect Dossier deduplicates routine screening (no double display)', (tester) async {
      tester.view.physicalSize = const Size(1440, 2200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final visit = ClinicalVisitModel(
        id: 'vis-ws-rs',
        patientId: testPatient.patientId,
        campId: testCamp.id,
        visitDate: DateTime(2026, 4, 1),
        anamnesisComplaints: const {
          'clinicalComplaints': ['checkup'],
          'checkup': {
            'present': true,
            'active': true,
            'subOption': 'routine screening',
            'subOptions': ['routine screening'],
            'options': ['routine screening'],
            'remarks': 'annual check',
          },
        },
        createdAt: DateTime(2026, 4, 1),
        createdByUserId: 'usr-1',
      );

      final summary = ReportAggregationService().aggregate(
        camp: testCamp,
        patients: [testPatient],
        visits: [visit],
      );
      final stubPatientRepo = _StubPatientRepository(patients: [testPatient], visits: [visit]);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authStateProvider.overrideWith((_) => _StubAuthViewModel(analystUser)),
            campStateProvider.overrideWith((_) => _StubCampViewModel(testCamp)),
            reportingRepositoryProvider.overrideWithValue(_StubReportingRepository(summary)),
            patientRepositoryProvider.overrideWithValue(stubPatientRepo),
            patientListProvider.overrideWith((_) => PatientListViewModel(stubPatientRepo)),
            lookupRepositoryProvider.overrideWithValue(_StubLookupRepository()),
            syncStateProvider.overrideWith((_) => _StubSyncViewModel()),
            deviceSecurityProvider.overrideWith((_) => _StubDeviceSecurityViewModel()),
          ],
          child: const MaterialApp(home: DataAnalystWorkstationPage()),
        ),
      );
      await tester.pumpAndSettle();

      final inspectBtn = find.widgetWithText(OutlinedButton, 'Inspect');
      expect(inspectBtn, findsOneWidget);
      await tester.ensureVisible(inspectBtn);
      await tester.tap(inspectBtn);
      await tester.pumpAndSettle();

      expect(find.textContaining('Checkup (सामान्य जाँच) — routine screening • Note: annual check'), findsOneWidget);
      expect(find.textContaining('routine screening • routine screening'), findsNothing);
    });
  });
}
