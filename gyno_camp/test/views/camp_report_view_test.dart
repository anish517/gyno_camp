import 'dart:typed_data';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gyno_camp/core/theme/app_theme.dart';
import 'package:gyno_camp/models/camp_model.dart';
import 'package:gyno_camp/models/camp_report_summary_model.dart';
import 'package:gyno_camp/models/clinical_visit_model.dart';
import 'package:gyno_camp/models/lookup_item_model.dart';
import 'package:gyno_camp/models/patient_model.dart';
import 'package:gyno_camp/repositories/lookup_repository.dart';
import 'package:gyno_camp/repositories/reporting_repository.dart';
import 'package:gyno_camp/viewmodels/master_lookup_viewmodel.dart';
import 'package:gyno_camp/viewmodels/reporting_viewmodel.dart';
import 'package:gyno_camp/views/reports/camp_report_view.dart';

class FakeLookupRepositoryForReport implements ILookupRepository {
  @override
  Future<List<LookupItemModel>> getItemsByCategory(
    String category, {
    String? campId,
    String? tenantId,
    List<String>? allowedCampIds,
    bool activeOnly = false,
  }) async {
    if (category == 'visit_reason') {
      return const [
        LookupItemModel(
          id: 'reason-7',
          category: 'visit_reason',
          code: 'pain',
          labelEn: 'pain',
          labelNe: 'तल्लो पेट / कम्मर दुखाई',
          isActive: true,
        ),
        LookupItemModel(
          id: 'reason-dup-test',
          category: 'visit_reason',
          code: 'pain',
          labelEn: 'Lower Abdominal Pain',
          labelNe: 'तल्लो पेट दुखाई',
          isActive: true,
        ),
      ];
    }
    if (category == 'chief_complaint') {
      return const [
        LookupItemModel(
          id: 'complaint-7',
          category: 'chief_complaint',
          code: 'lower_abdomen_pain',
          labelEn: 'lower abdomen pain',
          labelNe: 'तल्लो पेट दुख्ने',
          isActive: true,
        ),
      ];
    }
    return const [];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakeReportingRepository implements IReportingRepository {
  String? lastVisitReasonFilter;
  String? lastComplaintFilter;
  String? lastTreatmentFilter;
  String? lastSurgicalReferralFilter;
  bool lastPessaryOnly = false;
  CampReportSummaryModel summary = CampReportSummaryModel(
    campId: 'camp-ui-01',
    campCode: 'KTM01',
    campName: 'Kathmandu Health Camp',
    district: 'Kathmandu',
    municipality: 'Budhanilkantha',
    venue: 'Health Post',
    startDate: DateTime(2026, 3, 1),
    endDate: DateTime(2026, 3, 5),
    generatedAt: DateTime.now(),
    generatedBy: 'Data Analyst',
    totalPatientsRegistered: 42,
    totalVisitsRecorded: 42,
    ageGroups: {'<20': 5, '20-35': 15, '36-50': 12, '51-65': 7, '>65': 3},
    maritalStatusCounts: {'married': 35, 'widow': 5, 'unmarried': 2},
    wardCounts: {'01': 20, '02': 22},
    anteriorStages: {0: 10, 1: 15, 2: 12, 3: 5},
    middleStages: {0: 15, 1: 12, 2: 10, 3: 4, 4: 1},
    posteriorStages: {0: 20, 1: 12, 2: 8, 3: 2},
    highestPopStages: {0: 8, 1: 14, 2: 12, 3: 6, 4: 2},
    significantPopCount: 20,
    significantPopPercentage: 47.6,
    diagnosisCounts: {'PID': 18, 'POP Stage 2': 12, 'Cervicitis': 8},
    hypertensionCount: 6,
    hyperglycemiaCount: 4,
    urinePositiveCount: 5,
    pregnancyPositiveCount: 2,
    pessaryCounts: {'Ring (65mm)': 8},
    totalPessariesInserted: 8,
    pelvicFloorCounselingCount: 25,
    surgicalReferralCounts: {'Scheer Memorial': 5, 'Model Hospital': 2},
    totalSurgicalReferrals: 7,
    followUpDestinationCounts: {'Health Post': 20},
    medicationDispensedCounts: {'Ciprofloxacin 500mg': 18, 'Metronidazole 400mg': 18},
    totalPrescriptionsCount: 36,
  );

  @override
  Future<CampReportSummaryModel> getCampSummary({
    String? campId,
    List<String>? allowedCampIds,
    String? doctorFilter,
    String? nurseFilter,
    String generatedBy = 'Data Analyst',
    DateTime? startDate,
    DateTime? endDate,
    String? diagnosisFilter,
    String? popStageFilter,
    String? treatmentFilter,
    String? surgicalReferralFilter,
    bool pessaryOnly = false,
    String? treatmentLevelFilter,
    String? complaintFilter,
    String? visitReasonFilter,
  }) async {
    lastVisitReasonFilter = visitReasonFilter;
    lastComplaintFilter = complaintFilter;
    lastTreatmentFilter = treatmentFilter;
    lastSurgicalReferralFilter = surgicalReferralFilter;
    lastPessaryOnly = pessaryOnly;
    return summary;
  }

  @override
  Future<Uint8List> generatePdfReport(CampReportSummaryModel summary) async {
    return Uint8List.fromList([37, 80, 68, 70, 45]);
  }

  @override
  Future<Uint8List> generateIndividualPatientPdf({
    required PatientModel patient,
    ClinicalVisitModel? visit,
    List<ClinicalVisitModel>? allVisits,
    CampModel? camp,
    String organizationName = 'Nepal Gyno Health Outreach Network',
  }) async {
    return Uint8List.fromList([37, 80, 68, 70, 45]);
  }

  @override
  Future<List<int>> generateExcelReport(CampReportSummaryModel summary) async {
    return [80, 75, 3, 4];
  }

  @override
  Future<String> saveReportToFile({
    required List<int> bytes,
    required String filename,
    String? targetDirectoryPath,
  }) async {
    return '/storage/emulated/0/Download/$filename';
  }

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

void main() {
  group('CampReportView Widget Tests', () {
    late FakeReportingRepository fakeRepo;

    setUp(() {
      fakeRepo = FakeReportingRepository();
    });

    testWidgets('renders KPI cards, demographic tabs, and export buttons', (WidgetTester tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            reportingRepositoryProvider.overrideWithValue(fakeRepo),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const CampReportView(),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Camp Clinical Reports'), findsOneWidget);
      expect(find.text('Registered'), findsOneWidget);
      expect(find.text('42'), findsWidgets);
      expect(find.text('47.6%'), findsOneWidget);
      expect(find.text('Export PDF (पिडिएफ)'), findsOneWidget);
      expect(find.text('Export Excel (एक्सेल)'), findsOneWidget);
      expect(find.text('Demographics'), findsOneWidget);
      expect(find.text('POP Staging'), findsOneWidget);
      expect(find.text('Diagnoses'), findsOneWidget);
      expect(find.text('Treatment'), findsOneWidget);
      expect(find.text('Patient Records'), findsOneWidget);
    });

    testWidgets('switching tabs displays corresponding clinical sections', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            reportingRepositoryProvider.overrideWithValue(fakeRepo),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const CampReportView(),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Tap POP Staging Tab
      await tester.tap(find.text('POP Staging'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.textContaining('Highest POP Stage'), findsOneWidget);
      expect(find.textContaining('Clinically Significant Prolapse'), findsOneWidget);

      // Tap Diagnoses Tab
      await tester.tap(find.text('Diagnoses'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Ranked Pathologies Identified'), findsOneWidget);
      expect(find.text('PID'), findsOneWidget);

      // Tap Treatment Tab
      await tester.tap(find.text('Treatment'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Interventions & Referrals'), findsOneWidget);
      expect(find.text('• Pessaries Fitted: 8 patients'), findsOneWidget);

      // Tap Patient Records Tab
      await tester.tap(find.text('Patient Records'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.textContaining('Search patients in this camp'), findsOneWidget);
    });

    testWidgets('tapping Export PDF generates report and displays success banner', (WidgetTester tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            reportingRepositoryProvider.overrideWithValue(fakeRepo),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const CampReportView(),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Tap Export PDF button
      final pdfBtn = find.text('Export PDF (पिडिएफ)');
      expect(pdfBtn, findsOneWidget);
      await tester.tap(pdfBtn);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.textContaining('PDF report generated:'), findsOneWidget);
    });

    testWidgets('selecting desktop POP filter keeps active chart tab open and dossier prefers Initial Visit over Follow-Up', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final p1 = PatientModel(
        id: 'pat-ui-1',
        patientId: '00010',
        campId: 'camp-ui-01',
        campCode: 'KTM01',
        intakeDate: DateTime(2026, 3, 2),
        firstName: 'Kamala',
        surname: 'Rai',
        age: 0,
        maritalStatus: '',
        ward: '02',
        mobile: '9841000010',
        createdByUserId: 'usr-1',
        createdByDeviceId: 'dev-1',
        createdAt: DateTime(2026, 3, 2),
      );
      final initialVisit = ClinicalVisitModel(
        id: 'vis-ui-init',
        patientId: '00010',
        campId: 'camp-ui-01',
        visitDate: DateTime(2026, 3, 2),
        highestPopStage: 3,
        systolicBp: 148,
        diastolicBp: null,
        pessarySize: '70mm',
        diagnoses: const ['PID'],
        createdByUserId: 'usr-1',
        createdAt: DateTime(2026, 3, 2),
      );
      final followUpVisit = ClinicalVisitModel(
        id: 'vis-ui-fu',
        patientId: '00010',
        campId: 'camp-ui-01',
        visitDate: DateTime(2026, 3, 20),
        isFollowUp: true,
        highestPopStage: null,
        diagnoses: const [],
        createdByUserId: 'usr-1',
        createdAt: DateTime(2026, 3, 20),
      );

      fakeRepo.summary = CampReportSummaryModel(
        campId: 'camp-ui-01',
        campCode: 'KTM01',
        campName: 'Kathmandu Health Camp',
        district: 'Kathmandu',
        municipality: 'Budhanilkantha',
        venue: 'Health Post',
        startDate: DateTime(2026, 3, 1),
        endDate: DateTime(2026, 3, 5),
        generatedAt: DateTime.now(),
        generatedBy: 'Data Analyst',
        totalPatientsRegistered: 1,
        totalVisitsRecorded: 1,
        ageGroups: const {'<20': 0, '20-35': 0, '36-50': 0, '51-65': 0, '>65': 0, 'Unspecified': 1},
        maritalStatusCounts: const {'unspecified': 1},
        wardCounts: const {'02': 1},
        anteriorStages: const {0: 0, 1: 0, 2: 0, 3: 1},
        middleStages: const {0: 0, 1: 0, 2: 0, 3: 1, 4: 0},
        posteriorStages: const {0: 1, 1: 0, 2: 0, 3: 0},
        highestPopStages: const {0: 0, 1: 0, 2: 0, 3: 1, 4: 0},
        significantPopCount: 1,
        significantPopPercentage: 100.0,
        diagnosisCounts: const {'PID': 1},
        hypertensionCount: 1,
        hyperglycemiaCount: 0,
        urinePositiveCount: 0,
        pregnancyPositiveCount: 0,
        pessaryCounts: const {'Ring (70mm)': 1},
        totalPessariesInserted: 1,
        pelvicFloorCounselingCount: 0,
        surgicalReferralCounts: const {},
        totalSurgicalReferrals: 0,
        followUpDestinationCounts: const {},
        medicationDispensedCounts: const {},
        totalPrescriptionsCount: 0,
        patients: [p1],
        visits: [initialVisit, followUpVisit],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            reportingRepositoryProvider.overrideWithValue(fakeRepo),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const CampReportView(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Open POP Staging tab and select a POP Stage filter — must stay on POP Staging tab!
      await tester.tap(find.text('POP Staging'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Highest POP Stage'), findsOneWidget);

      await tester.tap(find.text('All POP Stages (Highest)').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Stage 3 (Severe Prolapse)').last);
      await tester.pumpAndSettle();

      // Still on POP Staging tab (not force-jumped to Patient Records)
      expect(find.textContaining('Highest POP Stage'), findsOneWidget);

      // Switch to Patient Records and verify blank age ("N/A"), partial BP ("148/—"),
      // size-only pessary, and Initial Visit Stage 3 (not overwritten by Follow-Up!)
      await tester.tap(find.text('Patient Records'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Age: N/A'), findsWidgets);
      expect(find.text('148/—'), findsOneWidget);
      expect(find.textContaining('Ring (Size: 70mm)'), findsOneWidget);
      expect(find.text('Stage 3'), findsOneWidget);
    });

    testWidgets('selecting pain in Reason for Visit (Dynamic) never throws duplicate DropdownButton assertion', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final painPatient = PatientModel(
        id: 'pat-pain-1',
        patientId: '00099',
        campId: 'camp-ui-01',
        campCode: 'KTM01',
        intakeDate: DateTime(2026, 3, 2),
        firstName: 'Sunita',
        surname: 'Tamang',
        age: 32,
        maritalStatus: 'married',
        ward: '04',
        mobile: '9800000099',
        reasonsForVisit: const ['pain'],
        createdByUserId: 'usr-1',
        createdByDeviceId: 'dev-1',
        createdAt: DateTime(2026, 3, 2),
      );
      final painVisit = ClinicalVisitModel(
        id: 'vis-pain-1',
        patientId: '00099',
        campId: 'camp-ui-01',
        visitDate: DateTime(2026, 3, 2),
        anamnesisComplaints: const {
          'clinicalComplaints': ['lower abdomen pain'],
        },
        createdByUserId: 'usr-1',
        createdAt: DateTime(2026, 3, 2),
      );

      fakeRepo.summary = CampReportSummaryModel(
        campId: 'camp-ui-01',
        campCode: 'KTM01',
        campName: 'Kathmandu Health Camp',
        district: 'Kathmandu',
        municipality: 'Budhanilkantha',
        venue: 'Health Post',
        startDate: DateTime(2026, 3, 1),
        endDate: DateTime(2026, 3, 5),
        generatedAt: DateTime.now(),
        generatedBy: 'Data Analyst',
        totalPatientsRegistered: 1,
        totalVisitsRecorded: 1,
        ageGroups: const {'20-35': 1},
        maritalStatusCounts: const {'married': 1},
        wardCounts: const {'04': 1},
        anteriorStages: const {},
        middleStages: const {},
        posteriorStages: const {},
        highestPopStages: const {},
        significantPopCount: 0,
        significantPopPercentage: 0.0,
        diagnosisCounts: const {},
        hypertensionCount: 0,
        hyperglycemiaCount: 0,
        urinePositiveCount: 0,
        pregnancyPositiveCount: 0,
        pessaryCounts: const {},
        totalPessariesInserted: 0,
        pelvicFloorCounselingCount: 0,
        surgicalReferralCounts: const {},
        totalSurgicalReferrals: 0,
        followUpDestinationCounts: const {},
        medicationDispensedCounts: const {},
        totalPrescriptionsCount: 0,
        patients: [painPatient],
        visits: [painVisit],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            reportingRepositoryProvider.overrideWithValue(fakeRepo),
            lookupRepositoryProvider.overrideWithValue(FakeLookupRepositoryForReport()),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const CampReportView(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Open 'Reason for Visit (Dynamic)' dropdown and select the pain option
      final visitReasonDropdown = find.text('All Visit Reasons').first;
      await tester.ensureVisible(visitReasonDropdown);
      await tester.tap(visitReasonDropdown);
      await tester.pumpAndSettle();

      // Must have deduplicated seeded 'pain' + standardVisitReasons 'pain' into a single item!
      expect(find.textContaining('तल्लो पेट'), findsOneWidget);
      await tester.tap(find.textContaining('तल्लो पेट').last);
      await tester.pumpAndSettle();

      // Active chip + repository call succeeded with 0 DropdownButton assertion failures
      expect(fakeRepo.lastVisitReasonFilter, 'pain');
      expect(find.textContaining('Reason:'), findsOneWidget);
    });

    testWidgets('Medication dropdown is medicine-only (no Rx:/Ref:/Surgery/Pessary/Counseling) and composes with Surgical Referral + Pessary chip', (tester) async {
      tester.view.physicalSize = const Size(1400, 1800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final fakeRepo = FakeReportingRepository();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            reportingRepositoryProvider.overrideWithValue(fakeRepo),
            lookupRepositoryProvider.overrideWithValue(FakeLookupRepositoryForReport()),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const CampReportView(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Pessary Fitted is available as a dedicated quick FilterChip with count
      final pessaryChip = find.byKey(const ValueKey('camp_report_pessary_chip'));
      expect(pessaryChip, findsOneWidget);
      expect(find.text('Pessary Fitted (रिङ पेसरी) (8)'), findsOneWidget);

      // Open Medication dropdown: strictly medicines without Rx: prefix, no Ref:/Counseling/Surgery/Pessary
      final medDropdown = find.byKey(const ValueKey('camp_report_medication_dropdown'));
      expect(medDropdown, findsOneWidget);
      await tester.ensureVisible(medDropdown);
      await tester.tap(medDropdown);
      await tester.pumpAndSettle();

      expect(find.text('Any Medication Prescribed (औषधी दिइएको)'), findsWidgets);
      expect(find.text('Ciprofloxacin 500mg'), findsWidgets);
      expect(find.text('Metronidazole 400mg'), findsWidgets);
      expect(find.textContaining('Rx:'), findsNothing);
      expect(find.textContaining('Ref:'), findsNothing);
      expect(find.text('Specific Counseling (विशेष परामर्श)'), findsNothing);
      expect(find.text('All Treatments'), findsNothing);

      // Select Metronidazole 400mg
      await tester.tap(find.text('Metronidazole 400mg').last);
      await tester.pumpAndSettle();
      expect(fakeRepo.lastTreatmentFilter, 'med:metronidazole 400mg');
      expect(fakeRepo.lastSurgicalReferralFilter, isNull);
      expect(fakeRepo.lastPessaryOnly, isFalse);

      // Toggle Pessary Fitted chip -> composes with Medication (AND)
      await tester.ensureVisible(pessaryChip);
      await tester.tap(pessaryChip);
      await tester.pumpAndSettle();
      expect(fakeRepo.lastTreatmentFilter, 'med:metronidazole 400mg');
      expect(fakeRepo.lastPessaryOnly, isTrue);

      // Select Model Hospital from dedicated Surgical Referral dropdown -> composes all three (AND)
      final surgDropdown = find.byKey(const ValueKey('camp_report_surgery_dropdown'));
      expect(surgDropdown, findsOneWidget);
      await tester.ensureVisible(surgDropdown);
      await tester.tap(surgDropdown);
      await tester.pumpAndSettle();

      expect(find.text('Referred for Surgery (सिफारिस)'), findsWidgets);
      expect(find.text('Model Hospital'), findsWidgets);
      expect(find.text('No Referral (सिफारिस नभएको)'), findsWidgets);

      await tester.tap(find.text('Model Hospital').last);
      await tester.pumpAndSettle();
      expect(fakeRepo.lastTreatmentFilter, 'med:metronidazole 400mg');
      expect(fakeRepo.lastSurgicalReferralFilter, 'model');
      expect(fakeRepo.lastPessaryOnly, isTrue);
    });
  });
}
