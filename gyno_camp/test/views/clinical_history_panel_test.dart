import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gyno_camp/core/services/network_connectivity_service.dart';
import 'package:gyno_camp/core/utils/nepali_date_helper.dart';
import 'package:gyno_camp/models/camp_model.dart';
import 'package:gyno_camp/models/clinical_visit_model.dart';
import 'package:gyno_camp/models/ocr_scan_result_model.dart';
import 'package:gyno_camp/models/patient_model.dart';
import 'package:gyno_camp/models/sync_payload_model.dart';
import 'package:gyno_camp/repositories/ocr_repository.dart';
import 'package:gyno_camp/repositories/patient_repository.dart';
import 'package:gyno_camp/repositories/sync_repository.dart';
import 'package:gyno_camp/viewmodels/ocr_scan_viewmodel.dart';
import 'package:gyno_camp/viewmodels/sync_viewmodel.dart';
import 'package:gyno_camp/views/patient/clinical_history_panel.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nepali_utils/nepali_utils.dart';

class _StubPatientRepo implements IPatientRepository {
  PatientModel? patient;
  List<ClinicalVisitModel> visits;
  _StubPatientRepo(this.visits, {this.patient});

  @override
  Future<PatientModel?> getPatientByPatientId(String patientId) async => patient;

  @override
  Future<List<ClinicalVisitModel>> getClinicalVisits(String patientId, {String? patientUuid}) async => visits;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _MutableSyncRepo implements ISyncRepository {
  SyncPullResponse nextPull = SyncPullResponse(success: true, serverTimestamp: DateTime.now().toUtc());
  DateTime? lastSync;
  final List<SyncHistoryItem> _history = [];

  @override
  Future<Map<String, int>> getPendingCounts() async => const {'patients': 0, 'visits': 0, 'total': 0};

  @override
  Future<SyncPushResponse> pushDelta({required String deviceId, required String userId}) async =>
      SyncPushResponse(success: true, serverTimestamp: DateTime.now().toUtc());

  @override
  Future<SyncPullResponse> pullDelta({required String deviceId, required String userId}) async => nextPull;

  @override
  Future<SyncHistoryItem> executeFullSyncCycle({required String deviceId, required String userId}) async {
    lastSync = DateTime.now().toUtc();
    final item = SyncHistoryItem(
      id: 'sync-${_history.length}',
      timestamp: lastSync!,
      hasDataChanges: nextPull.hasDataUpdates,
      isSuccess: true,
    );
    _history.insert(0, item);
    return item;
  }

  @override
  Future<List<SyncHistoryItem>> getSyncHistory() async => _history;

  @override
  Future<DateTime?> getLastSyncedAt() async => lastSync;
}

void main() {
  testWidgets('ClinicalHistoryPanel labels Intake Date, Visit Date source, and all 6 Station Dates without overflow', (tester) async {
    final camp = CampModel(
      id: 'camp-1',
      campCode: '0007',
      name: '1st testing camp',
      district: 'Dhankuta',
      municipality: 'Dhankuta Mun',
      ward: '05',
      venue: 'Hosp Hall',
      startDate: NepaliDateHelper.toEnglish(NepaliDateTime(2083, 4, 10)),
      endDate: NepaliDateHelper.toEnglish(NepaliDateTime(2083, 4, 16)),
      createdAt: DateTime(2026, 7, 26),
    );
    final patient = PatientModel(
      id: 'pat-1',
      patientId: 'GC-0007-2026-00012',
      campId: camp.id,
      campCode: camp.campCode,
      intakeDate: NepaliDateHelper.toEnglish(NepaliDateTime(2083, 4, 10)),
      firstName: 'KAMALA',
      surname: 'RAI',
      age: 58,
      mobile: '9842167305',
      ward: '05',
      district: 'Dhankuta',
      municipality: 'Dhankuta Mun',
      createdByUserId: 'u1',
      createdByDeviceId: 'd1',
      createdAt: DateTime(2026, 7, 26),
    );
    final visit = ClinicalVisitModel(
      id: 'vis-1',
      patientId: patient.patientId,
      campId: camp.id,
      visitDate: NepaliDateHelper.toEnglish(NepaliDateTime(2083, 4, 15)),
      anamnesisDate: NepaliDateHelper.toEnglish(NepaliDateTime(2083, 4, 11)),
      examDate: NepaliDateHelper.toEnglish(NepaliDateTime(2083, 4, 12)),
      labTestDate: NepaliDateHelper.toEnglish(NepaliDateTime(2083, 4, 13)),
      conclusionDate: NepaliDateHelper.toEnglish(NepaliDateTime(2083, 4, 14)),
      treatmentDate: NepaliDateHelper.toEnglish(NepaliDateTime(2083, 4, 15)),
      outtakeDate: NepaliDateHelper.toEnglish(NepaliDateTime(2083, 4, 16)),
      diagnoses: const ['stress incontinence'],
      medications: const ['estradiol crème', 'Calcium + Vit D3'],
      customMedication: 'Calcium + Vit D3',
      createdByUserId: 'u1',
      createdAt: DateTime(2026, 7, 26),
    );

    await tester.binding.setSurfaceSize(const Size(1100, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ClinicalHistoryPanel(
            patient: patient,
            camp: camp,
            orgName: 'Women for Women',
            repo: _StubPatientRepo([visit]),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Clinical History & Dossier'), findsOneWidget);
    expect(find.text('1st testing camp'), findsOneWidget);
    // Patient name and ID appear once in left sidebar (not duplicated in top bar)
    expect(find.text('KAMALA RAI'), findsOneWidget);
    expect(find.text('GC-0007-2026-00012'), findsOneWidget);
    expect(find.text('Dhankuta, Ward 05'), findsNothing);
    expect(find.text('Age 58'), findsNothing);

    expect(find.textContaining('Intake Date: 2083-04-10 BS', findRichText: true), findsOneWidget);
    expect(find.textContaining('1st Visit (Treatment)'), findsOneWidget);
    expect(find.text('Visit Date (Treatment Date): 2083-04-15 BS (2026-07-31 AD)'), findsOneWidget);
    expect(find.text('Station Dates (BS / AD):'), findsOneWidget);
    expect(find.textContaining('1. Anamnesis: 2083-04-11 BS'), findsOneWidget);
    expect(find.textContaining('2. Exam: 2083-04-12 BS'), findsOneWidget);
    expect(find.textContaining('3. Lab Test: 2083-04-13 BS'), findsOneWidget);
    expect(find.textContaining('4. Conclusion: 2083-04-14 BS'), findsOneWidget);
    expect(find.textContaining('5. Treatment: 2083-04-15 BS'), findsOneWidget);
    expect(find.textContaining('6. Outtake: 2083-04-16 BS'), findsOneWidget);
    expect(find.text('estradiol crème'), findsOneWidget);
    expect(find.text('Calcium + Vit D3'), findsNothing);
    expect(find.text('Other Medication: Calcium + Vit D3'), findsOneWidget);
    expect(find.textContaining('Rx:'), findsNothing);
    expect(find.text('Download Slip'), findsNothing);
    expect(find.text('Full Clinical Dossier (PDF)'), findsOneWidget);
  });

  testWidgets('ClinicalHistoryPanel mobile layout renders Encounter and Profile tabs without overflow', (tester) async {
    final camp = CampModel(
      id: 'camp-m',
      campCode: '0007',
      name: '1st testing camp',
      district: 'Dhankuta',
      municipality: 'Dhankuta Mun',
      ward: '05',
      venue: 'Hosp Hall',
      startDate: NepaliDateHelper.toEnglish(NepaliDateTime(2083, 4, 10)),
      endDate: NepaliDateHelper.toEnglish(NepaliDateTime(2083, 4, 16)),
      createdAt: DateTime(2026, 7, 26),
    );
    final patient = PatientModel(
      id: 'pat-m',
      patientId: 'GC-0007-2026-00012',
      campId: camp.id,
      campCode: camp.campCode,
      intakeDate: NepaliDateHelper.toEnglish(NepaliDateTime(2083, 4, 10)),
      firstName: 'KAMALA',
      surname: 'RAI',
      age: 58,
      mobile: '9842167305',
      ward: '05',
      district: 'Dhankuta',
      municipality: 'Dhankuta Mun',
      createdByUserId: 'u1',
      createdByDeviceId: 'd1',
      createdAt: DateTime(2026, 7, 26),
    );
    final visit = ClinicalVisitModel(
      id: 'vis-m',
      patientId: patient.patientId,
      campId: camp.id,
      visitDate: NepaliDateHelper.toEnglish(NepaliDateTime(2083, 4, 15)),
      anamnesisDate: NepaliDateHelper.toEnglish(NepaliDateTime(2083, 4, 11)),
      treatmentDate: NepaliDateHelper.toEnglish(NepaliDateTime(2083, 4, 15)),
      diagnoses: const ['stress incontinence'],
      medications: const ['estradiol crème'],
      createdByUserId: 'u1',
      createdAt: DateTime(2026, 7, 26),
    );

    await tester.binding.setSurfaceSize(const Size(360, 720));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ClinicalHistoryPanel(
            patient: patient,
            camp: camp,
            orgName: 'Women for Women',
            repo: _StubPatientRepo([visit]),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Clinical History & Dossier'), findsOneWidget);
    expect(find.text('1st testing camp'), findsOneWidget);
    expect(find.text('KAMALA RAI'), findsNothing);
    expect(find.text('Slip'), findsNothing);
    expect(find.text('Download Slip'), findsNothing);
    expect(find.text('Full Dossier (PDF)'), findsOneWidget);
    expect(find.text('Visit Date (Treatment Date): 2083-04-15 BS (2026-07-31 AD)'), findsOneWidget);

    await tester.tap(find.text('Patient Profile & History'));
    await tester.pumpAndSettle();

    expect(find.text('KAMALA RAI'), findsOneWidget);
    expect(find.text('GC-0007-2026-00012'), findsOneWidget);
    expect(find.text('Dhankuta, Ward 05'), findsNothing);
    expect(find.text('Age 58'), findsNothing);
    expect(find.textContaining('Intake Date: 2083-04-10 BS', findRichText: true), findsOneWidget);
    expect(find.textContaining('1st Visit (Treatment)'), findsOneWidget);
  });

  testWidgets('ClinicalHistoryPanel reacts when scan photos are deleted from archive via ocrScanProvider', (tester) async {
    const valid1x1PngBase64 =
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==';
    final camp = CampModel(
      id: 'camp-1111',
      campCode: '1111',
      name: 'Bhaktapur Camp',
      district: 'Bhaktapur',
      municipality: 'Bhaktapur',
      ward: '05',
      venue: 'Health Post',
      startDate: DateTime(2026, 11, 20),
      endDate: DateTime(2026, 11, 26),
      createdAt: DateTime(2026, 11, 20),
    );
    final patient = PatientModel(
      id: 'pat-99',
      patientId: '00099',
      campId: camp.id,
      campCode: camp.campCode,
      intakeDate: DateTime(2026, 11, 26),
      firstName: 'Anish',
      surname: 'Tiwari',
      age: 21,
      mobile: '',
      ward: '05',
      district: 'Bhaktapur',
      municipality: 'Bhaktapur',
      createdByUserId: 'u1',
      createdByDeviceId: 'd1',
      createdAt: DateTime(2026, 11, 26),
    );
    final fakeOcrRepo = _StubOcrArchiveRepo([
      OfflineScanQueueItem(
        id: 'scanarch-pat-99',
        campId: 'camp-1111',
        campCode: '1111',
        page1ImageBase64: valid1x1PngBase64,
        page2ImageBase64: valid1x1PngBase64,
        status: 'completed',
        reviewStatus: 'verified',
        committedPatientUuid: 'pat-99',
        committedPatientId: '00099',
        committedPatientName: 'Anish Tiwari',
        createdByUserId: 'u1',
        deviceId: 'd1',
        createdAt: DateTime(2026, 11, 26),
        updatedAt: DateTime(2026, 11, 26),
      ),
    ]);

    final container = ProviderContainer(
      overrides: [
        ocrRepositoryProvider.overrideWithValue(fakeOcrRepo),
        ocrScanProvider.overrideWith((ref) => OcrScanViewModel(repository: fakeOcrRepo)),
      ],
    );
    addTearDown(container.dispose);

    await tester.binding.setSurfaceSize(const Size(1100, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Scaffold(
            body: ClinicalHistoryPanel(
              patient: patient,
              camp: camp,
              orgName: 'Women for Women',
              repo: _StubPatientRepo(const []),
              ocrRepo: fakeOcrRepo,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Scanned Yellow Form Photos'), findsOneWidget);
    expect(find.text('Page 1 & Page 2'), findsOneWidget);

    // Simulate deleting the photo from Scanned Form Photos archive
    await container.read(ocrScanProvider.notifier).deleteAllScanPhotos(campId: camp.id);
    await tester.pumpAndSettle();

    expect(find.text('Scanned Yellow Form Photos'), findsNothing);
    expect(find.text('Page 1 & Page 2'), findsNothing);
  });

  testWidgets('ClinicalHistoryPanel preserves initial Obstetric History & 1st Visit date when Follow-Up exists (DESC order) and formats blank OCR fields cleanly', (tester) async {
    final camp = CampModel(
      id: 'camp-fu',
      campCode: '0122',
      name: 'Dudhauli Camp',
      district: 'Sindhuli',
      municipality: 'Dudhauli',
      ward: '04',
      venue: 'Dudhauli Hospital',
      startDate: DateTime(2026, 7, 10),
      endDate: DateTime(2026, 7, 15),
      createdAt: DateTime(2026, 7, 10),
    );
    final patient = PatientModel(
      id: 'pat-fu',
      patientId: '00099',
      campId: camp.id,
      campCode: camp.campCode,
      intakeDate: DateTime(2026, 7, 10),
      firstName: 'SUNITA',
      surname: 'TAMANG',
      age: 0, // Blank OCR age
      spouseOrFatherName: 'DAWA TAMANG',
      maritalStatus: 'married',
      mobile: '',
      ward: '', // Blank ward
      district: '', // Blank district
      municipality: '', // Blank municipality
      createdByUserId: 'u1',
      createdByDeviceId: 'd1',
      createdAt: DateTime(2026, 7, 10),
    );

    final followUpNewestFirst = ClinicalVisitModel(
      id: 'vis-followup',
      patientId: patient.patientId,
      campId: camp.id,
      visitDate: DateTime(2026, 9, 20),
      isFollowUp: true,
      followUpNotes: 'Pessary comfortable',
      createdByUserId: 'u1',
      createdAt: DateTime(2026, 9, 20),
    );
    final initialVisitOlder = ClinicalVisitModel(
      id: 'vis-initial',
      patientId: patient.patientId,
      campId: camp.id,
      visitDate: DateTime(2026, 7, 10),
      isFollowUp: false,
      deliveries: 4,
      livingChildren: 3,
      abortions: 5,
      diagnoses: const ['uterine prolapse'],
      createdByUserId: 'u1',
      createdAt: DateTime(2026, 7, 10),
    );

    await tester.binding.setSurfaceSize(const Size(1100, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ClinicalHistoryPanel(
            patient: patient,
            camp: camp,
            orgName: 'Women for Women',
            // Sorted DESC just like PatientRepository.getClinicalVisits!
            repo: _StubPatientRepo([followUpNewestFirst, initialVisitOlder]),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Blank OCR age & address format cleanly (never '0 yrs' or 'Ward , ')
    expect(find.textContaining('0 yrs', findRichText: true), findsNothing);
    expect(find.textContaining('Ward ,', findRichText: true), findsNothing);
    expect(find.textContaining('Age: Not recorded', findRichText: true), findsOneWidget);
    expect(find.textContaining('Husband: DAWA TAMANG', findRichText: true), findsOneWidget);
    expect(find.textContaining('Father: DAWA TAMANG', findRichText: true), findsNothing);

    // Obstetric History in left sidebar AND timeline card both show 4 / 3 / 1 instead of 'Not recorded'
    final sidebar = find.byWidgetPredicate((w) => w is SizedBox && w.width == 240);
    expect(find.descendant(of: sidebar, matching: find.text('Deliveries (P)')), findsOneWidget);
    expect(find.descendant(of: sidebar, matching: find.text('4')), findsOneWidget);
    expect(find.descendant(of: sidebar, matching: find.text('Living (L)')), findsOneWidget);
    expect(find.descendant(of: sidebar, matching: find.text('3')), findsOneWidget);
    expect(find.descendant(of: sidebar, matching: find.text('Losses (A)')), findsOneWidget);
    expect(find.descendant(of: sidebar, matching: find.text('5')), findsOneWidget);

    // 1st Visit badge shows the initial July 2026 date, NOT the September Follow-Up date
    expect(find.descendant(of: sidebar, matching: find.textContaining('10 Jul 2026')), findsOneWidget);
  });

  testWidgets('ClinicalHistoryPanel updates in-place on dataRevision without showing loading spinner on idle ticks', (tester) async {
    final camp = CampModel(
      id: 'camp-live',
      campCode: '0009',
      name: 'Dudhauli Camp',
      district: 'Sindhuli',
      municipality: 'Dudhauli',
      ward: '04',
      venue: 'Health Post',
      startDate: DateTime(2026, 11, 20),
      endDate: DateTime(2026, 11, 30),
      createdAt: DateTime(2026, 11, 20),
    );
    final patient = PatientModel(
      id: 'pat-live',
      patientId: '00111',
      campId: camp.id,
      campCode: camp.campCode,
      intakeDate: DateTime(2026, 11, 25),
      firstName: 'RADHA',
      surname: 'POUDEL',
      age: 42,
      mobile: '9800000111',
      ward: '02',
      district: 'Kathmandu',
      municipality: 'Budhanilkantha',
      createdByUserId: 'u1',
      createdByDeviceId: 'd1',
      createdAt: DateTime(2026, 11, 25),
    );
    final visit = ClinicalVisitModel(
      id: 'vis-live',
      patientId: patient.patientId,
      campId: camp.id,
      visitDate: DateTime(2026, 11, 25),
      deliveries: 3,
      livingChildren: 3,
      abortions: 0,
      diagnoses: const ['stress incontinence'],
      outtakeNotes: 'Initial advice',
      createdByUserId: 'u1',
      createdAt: DateTime(2026, 11, 25),
    );

    final stubRepo = _StubPatientRepo([visit], patient: patient);
    final syncRepo = _MutableSyncRepo();
    final net = NetworkConnectivityService(initialOnline: true, autoStartPolling: false);
    addTearDown(() => net.dispose());

    final syncVm = SyncViewModel(
      syncRepository: syncRepo,
      connectivityService: net,
    );
    final container = ProviderContainer(
      overrides: [
        syncStateProvider.overrideWith((ref) => syncVm),
        ocrRepositoryProvider.overrideWithValue(_StubOcrArchiveRepo(const [])),
        ocrScanProvider.overrideWith((ref) => OcrScanViewModel(repository: _StubOcrArchiveRepo(const []))),
      ],
    );
    addTearDown(container.dispose);

    await tester.binding.setSurfaceSize(const Size(1100, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Scaffold(
            body: ClinicalHistoryPanel(
              patient: patient,
              camp: camp,
              orgName: 'Women for Women',
              repo: stubRepo,
              ocrRepo: _StubOcrArchiveRepo(const []),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('RADHA POUDEL'), findsOneWidget);
    expect(find.textContaining('42 yrs', findRichText: true), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);

    // 1. Empty pullNow -> no spinner, no change, dataRevision stays 0
    await syncVm.pullNow(deviceId: 'd1', userId: 'u1');
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('RADHA POUDEL'), findsOneWidget);

    // 2. Remote pull brings updated patient name & age -> pullNow updates panel seamlessly without spinner
    final updatedPat = patient.copyWith(firstName: 'KRIPA', age: 43);
    stubRepo.patient = updatedPat;
    syncRepo.nextPull = SyncPullResponse(
      success: true,
      serverTimestamp: DateTime.now().toUtc(),
      patients: [updatedPat],
    );
    await syncVm.pullNow(deviceId: 'd1', userId: 'u1');
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsNothing);
    await tester.pumpAndSettle();

    expect(find.text('KRIPA POUDEL'), findsOneWidget);
    expect(find.textContaining('43 yrs', findRichText: true), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });
}

class _StubOcrArchiveRepo implements IOcrRepository {
  final List<OfflineScanQueueItem> items;
  _StubOcrArchiveRepo(this.items);

  @override
  Future<List<OfflineScanQueueItem>> getOfflineScanQueue({String? campId}) async {
    return items.where((i) => campId == null || campId.isEmpty || i.campId == campId).toList();
  }

  @override
  Future<List<OfflineScanQueueItem>> getScanPhotoArchiveForPatient({
    String? patientUuid,
    String? patientId,
    String? campId,
    bool includePending = false,
  }) async {
    return items
        .where(
          (i) =>
              (campId == null || campId.isEmpty || i.campId == campId) &&
              (includePending || i.status == 'completed') &&
              (i.committedPatientUuid == patientUuid || i.committedPatientId == patientId),
        )
        .toList();
  }

  @override
  Future<int> deleteAllScanPhotos({String? campId}) async {
    final removed = items.where((i) => campId == null || campId.isEmpty || i.campId == campId).toList();
    items.removeWhere((i) => removed.contains(i));
    return removed.length;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
