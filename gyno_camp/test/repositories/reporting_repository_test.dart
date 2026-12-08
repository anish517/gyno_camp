import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:gyno_camp/core/database/database_service.dart';
import 'package:gyno_camp/core/database/database_tables.dart';
import 'package:gyno_camp/models/camp_model.dart';
import 'package:gyno_camp/models/clinical_visit_model.dart';
import 'package:gyno_camp/models/patient_model.dart';
import 'package:gyno_camp/repositories/audit_repository.dart';
import 'package:gyno_camp/repositories/reporting_repository.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  group('ReportingRepository SQLite Tests', () {
    late Database testDb;
    late DatabaseService dbService;
    late AuditRepository auditRepo;
    late ReportingRepository reportingRepo;
    late Directory tempDir;

    setUp(() async {
      testDb = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
      dbService = DatabaseService();
      await dbService.initializeTestDb(testDb);
      auditRepo = AuditRepository(databaseService: dbService);
      reportingRepo = ReportingRepository(
        databaseService: dbService,
        auditRepository: auditRepo,
      );
      tempDir = Directory.systemTemp.createTempSync('gynocamp_test_reports_');
    });

    tearDown(() async {
      await testDb.close();
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    test('getCampSummary fetches records from SQLite and aggregates metrics', () async {
      // 1. Seed camp
      final camp = CampModel(
        id: 'camp-rep-01',
        campCode: 'REP01',
        name: 'Kathmandu Health Camp',
        district: 'Kathmandu',
        municipality: 'Budhanilkantha',
        ward: '03',
        venue: 'Health Center',
        startDate: DateTime(2026, 3, 1),
        endDate: DateTime(2026, 3, 5),
        createdAt: DateTime(2026, 3, 1),
      );
      await testDb.insert(DatabaseTables.tableCamps, camp.toMap());

      // 2. Seed patients
      final p1 = PatientModel(
        id: 'pat-rep-01',
        patientId: 'GC-REP01-2026-0001',
        campId: 'camp-rep-01',
        campCode: 'REP01',
        intakeDate: DateTime(2026, 3, 2),
        firstName: 'Laxmi',
        surname: 'Tamang',
        age: 38,
        ward: '03',
        mobile: '9841000111',
        createdByUserId: 'usr-1',
        createdByDeviceId: 'dev-1',
        createdAt: DateTime.now(),
      );
      await testDb.insert(DatabaseTables.tablePatients, p1.toMap());

      // 3. Seed clinical visit
      final v1 = ClinicalVisitModel(
        id: 'vis-rep-01',
        patientId: 'GC-REP01-2026-0001',
        campId: 'camp-rep-01',
        visitDate: DateTime(2026, 3, 2),
        popAnteriorStage: 2,
        popMiddleStage: 1,
        highestPopStage: 2,
        diagnoses: ['PID'],
        medications: ['Ciprofloxacin 500mg'],
        createdByUserId: 'usr-1',
        createdAt: DateTime.now(),
      );
      await testDb.insert(DatabaseTables.tableClinicalVisits, v1.toMap());

      // Test specific camp summary
      final summary = await reportingRepo.getCampSummary(campId: 'camp-rep-01');
      expect(summary.totalPatientsRegistered, 1);
      expect(summary.totalVisitsRecorded, 1);
      expect(summary.campCode, 'REP01');
      expect(summary.significantPopCount, 1);
      expect(summary.diagnosisCounts['PID'], 1);

      // Insert orphaned/deleted camp patient (camp not in tableCamps)
      final pDeleted = PatientModel(
        id: 'pat-deleted-99',
        patientId: 'GC-DEL-2026-9999',
        campId: 'camp-deleted-99',
        campCode: 'DEL99',
        intakeDate: DateTime(2026, 3, 2),
        firstName: 'Ghost',
        surname: 'Patient',
        age: 40,
        ward: '01',
        mobile: '9841000999',
        createdByUserId: 'usr-1',
        createdByDeviceId: 'dev-1',
        createdAt: DateTime.now(),
      );
      await testDb.insert(DatabaseTables.tablePatients, pDeleted.toMap());

      // Test all camps summary without allowedCampIds (filters only existing camps via subquery)
      final allSummary = await reportingRepo.getCampSummary(campId: 'all');
      expect(allSummary.totalPatientsRegistered, 1, reason: 'Orphaned/deleted camp patient must not leak into all camps summary');
      expect(allSummary.totalVisitsRecorded, 1);

      // Test scoped allowedCampIds
      final scopedSummary = await reportingRepo.getCampSummary(campId: 'all', allowedCampIds: ['camp-rep-01']);
      expect(scopedSummary.totalPatientsRegistered, 1);
      expect(scopedSummary.totalVisitsRecorded, 1);

      // Test empty allowedCampIds returns empty summary
      final emptySummary = await reportingRepo.getCampSummary(campId: 'all', allowedCampIds: []);
      expect(emptySummary.totalPatientsRegistered, 0);
    });

    test('generatePdfReport and generateExcelReport produce valid binaries', () async {
      final summary = await reportingRepo.getCampSummary(campId: 'all');

      final pdfBytes = await reportingRepo.generatePdfReport(summary);
      expect(pdfBytes, isNotEmpty);
      expect(pdfBytes.length, greaterThan(500));

      final excelBytes = await reportingRepo.generateExcelReport(summary);
      expect(excelBytes, isNotEmpty);
      expect(excelBytes.length, greaterThan(300));
    });

    test('saveReportToFile writes binary bytes to target directory', () async {
      final bytes = [1, 2, 3, 4, 5];
      final path = await reportingRepo.saveReportToFile(
        bytes: bytes,
        filename: 'test_report.bin',
        targetDirectoryPath: tempDir.path,
      );

      expect(File(path).existsSync(), isTrue);
      expect(File(path).readAsBytesSync(), equals(bytes));
    });

    test('auditReportExport records export event in SQLite audit log table', () async {
      await reportingRepo.auditReportExport(
        userId: 'usr-analyst-01',
        userName: 'Bikash Adhikari',
        userRole: 'DATA_ANALYST',
        deviceId: 'dev-tab-01',
        format: 'PDF',
        campCode: 'KTM01',
        totalPatients: 45,
        filePath: '/storage/reports/camp.pdf',
      );

      final logs = await testDb.query(DatabaseTables.tableAuditLogs);
      expect(logs.length, 1);
      expect(logs.first['action'], 'REPORT_PDF_EXPORTED');
      expect(logs.first['entity_id'], 'KTM01');
      expect(logs.first['user_name'], 'Bikash Adhikari');
    });

    test('filters accurately across multi-day dates, follow-up exclusions, word-boundary diagnoses, unrecorded POP, surgery split, and custom lookups', () async {
      final camp = CampModel(
        id: 'camp-flt-01',
        campCode: 'FLT01',
        name: 'Filter Precision Camp',
        district: 'Kathmandu',
        municipality: 'Chandragiri',
        ward: '05',
        venue: 'Health Post',
        startDate: DateTime(2026, 11, 10),
        endDate: DateTime(2026, 11, 15),
        createdAt: DateTime(2026, 11, 1),
      );
      await testDb.insert(DatabaseTables.tableCamps, camp.toMap());

      // Custom Master Lookup item (code != label_en)
      await testDb.insert(DatabaseTables.tableLookupItems, {
        'id': 'lkp-vr-custom',
        'category': 'visit_reason',
        'sub_category': 'General',
        'code': 'post_meno_bleed',
        'label_en': 'Postmenopausal Spotting',
        'label_ne': 'रजोनिवृत्ति पछि रक्तस्राव',
        'is_active': 1,
        'sort_order': 99,
        'tenant_id': 'tenant_default',
        'is_deleted': 0,
      });

      // Patient 1: Registered Day 1 (Nov 10), Examined Day 2 (Nov 11) with PID + Surgical Referral,
      // plus a later Follow-Up visit by Dr. FollowUp (must NOT leak into initial screening filters).
      final p1 = PatientModel(
        id: 'pat-flt-1',
        patientId: '00001',
        campId: 'camp-flt-01',
        campCode: 'FLT01',
        intakeDate: DateTime(2026, 11, 10),
        firstName: 'Sita',
        surname: 'Thapa',
        age: 46,
        ward: '05',
        mobile: '9841000001',
        reasonsForVisit: const ['Postmenopausal Spotting'],
        createdByUserId: 'usr-1',
        createdByDeviceId: 'dev-1',
        createdAt: DateTime(2026, 11, 10),
      );
      // Patient 2: Registered & Examined Nov 10, custom diagnosis "Rapid test negative", past surgeryDone=true (no surgical referral), blank POP
      final p2 = PatientModel(
        id: 'pat-flt-2',
        patientId: '00002',
        campId: 'camp-flt-01',
        campCode: 'FLT01',
        intakeDate: DateTime(2026, 11, 10),
        firstName: 'Gita',
        surname: 'KC',
        age: 0,
        maritalStatus: '',
        ward: '02',
        mobile: '9841000002',
        reasonsForVisit: const ['Lower Backache'],
        createdByUserId: 'usr-1',
        createdByDeviceId: 'dev-1',
        createdAt: DateTime(2026, 11, 10),
      );
      await testDb.insert(DatabaseTables.tablePatients, p1.toMap());
      await testDb.insert(DatabaseTables.tablePatients, p2.toMap());

      final v1Init = ClinicalVisitModel(
        id: 'vis-flt-1-init',
        patientId: '00001',
        campId: 'camp-flt-01',
        visitDate: DateTime(2026, 11, 11),
        highestPopStage: 3,
        diagnoses: const ['Pelvic Inflammatory Disease (PID)'],
        surgicalReferral: 'Model Hospital',
        primaryDoctorName: 'Dr. Anita',
        attendingDoctorNames: const ['Dr. Anita'],
        createdByUserId: 'usr-1',
        createdAt: DateTime(2026, 11, 11),
      );
      final v1FollowUp = ClinicalVisitModel(
        id: 'vis-flt-1-fu',
        patientId: '00001',
        campId: 'camp-flt-01',
        visitDate: DateTime(2026, 11, 20),
        isFollowUp: true,
        highestPopStage: 0,
        primaryDoctorName: 'Dr. FollowUpOnly',
        attendingDoctorNames: const ['Dr. FollowUpOnly'],
        createdByUserId: 'usr-1',
        createdAt: DateTime(2026, 11, 20),
      );
      final v2Init = ClinicalVisitModel(
        id: 'vis-flt-2-init',
        patientId: '00002',
        campId: 'camp-flt-01',
        visitDate: DateTime(2026, 11, 10),
        highestPopStage: null,
        diagnoses: const ['Rapid test negative'],
        surgeryDone: true,
        surgeryType: 'Vaginal route',
        primaryDoctorName: 'Dr. Bikash',
        attendingDoctorNames: const ['Dr. Bikash'],
        createdByUserId: 'usr-1',
        createdAt: DateTime(2026, 11, 10),
      );
      await testDb.insert(DatabaseTables.tableClinicalVisits, v1Init.toMap());
      await testDb.insert(DatabaseTables.tableClinicalVisits, v1FollowUp.toMap());
      await testDb.insert(DatabaseTables.tableClinicalVisits, v2Init.toMap());

      // 1. Multi-day camp date filter on Day 2 (Nov 11) retains p1 + v1Init even though intakeDate was Nov 10
      final day2Summary = await reportingRepo.getCampSummary(
        campId: 'camp-flt-01',
        startDate: DateTime(2026, 11, 11),
        endDate: DateTime(2026, 11, 11),
      );
      expect(day2Summary.totalPatientsRegistered, 1);
      expect(day2Summary.totalVisitsRecorded, 1);
      expect(day2Summary.patients.single.patientId, '00001');

      // 2. Follow-up doctor must not leak into initial camp screening filter
      final fuDocSummary = await reportingRepo.getCampSummary(
        campId: 'camp-flt-01',
        doctorFilter: 'Dr. FollowUpOnly',
      );
      expect(fuDocSummary.totalPatientsRegistered, 0);
      expect(fuDocSummary.totalVisitsRecorded, 0);

      // 3. Word-boundary PID diagnosis matches "(PID)" on p1 without false-matching "Rapid" on p2
      final pidSummary = await reportingRepo.getCampSummary(
        campId: 'camp-flt-01',
        diagnosisFilter: 'PID',
      );
      expect(pidSummary.totalPatientsRegistered, 1);
      expect(pidSummary.patients.single.patientId, '00001');

      // 4. POP 'unrecorded' filter finds p2 (whose highestPopStage is null)
      final unrecordedPop = await reportingRepo.getCampSummary(
        campId: 'camp-flt-01',
        popStageFilter: 'unrecorded',
      );
      expect(unrecordedPop.totalPatientsRegistered, 1);
      expect(unrecordedPop.patients.single.patientId, '00002');

      // 5. 'surgery' (Surgical Referral) vs 'surgery_done' (Surgery History)
      final referralOnly = await reportingRepo.getCampSummary(
        campId: 'camp-flt-01',
        treatmentFilter: 'surgery',
      );
      expect(referralOnly.totalPatientsRegistered, 1);
      expect(referralOnly.totalSurgicalReferrals, 1);
      expect(referralOnly.patients.single.patientId, '00001');

      final historyOnly = await reportingRepo.getCampSummary(
        campId: 'camp-flt-01',
        treatmentFilter: 'surgery_done',
      );
      expect(historyOnly.totalPatientsRegistered, 1);
      expect(historyOnly.patients.single.patientId, '00002');

      // 6. Custom lookup code 'post_meno_bleed' resolves to stored label 'Postmenopausal Spotting'
      final customReason = await reportingRepo.getCampSummary(
        campId: 'camp-flt-01',
        visitReasonFilter: 'post_meno_bleed',
      );
      expect(customReason.totalPatientsRegistered, 1);
      expect(customReason.patients.single.patientId, '00001');

      // 7. Back-pain visit reason matches 'Lower Backache'
      final backReason = await reportingRepo.getCampSummary(
        campId: 'camp-flt-01',
        visitReasonFilter: 'lower_back_pain',
      );
      expect(backReason.totalPatientsRegistered, 1);
      expect(backReason.patients.single.patientId, '00002');

      // 8. Composable AND filters: surgicalReferralFilter + pessaryOnly + treatmentFilter (Medication)
      final p3 = PatientModel(
        id: 'pat-flt-3',
        patientId: '00003',
        campId: 'camp-flt-01',
        campCode: 'FLT01',
        intakeDate: DateTime(2026, 11, 10),
        firstName: 'Maya',
        surname: 'Gurung',
        age: 52,
        ward: '03',
        mobile: '9841000003',
        createdByUserId: 'usr-1',
        createdByDeviceId: 'dev-1',
        createdAt: DateTime(2026, 11, 10),
      );
      await testDb.insert(DatabaseTables.tablePatients, p3.toMap());
      final v3Init = ClinicalVisitModel(
        id: 'vis-flt-3-init',
        patientId: '00003',
        campId: 'camp-flt-01',
        visitDate: DateTime(2026, 11, 11),
        highestPopStage: 2,
        pessaryType: 'Ring',
        pessarySize: '65mm',
        medications: const ['estradiol crème'],
        surgicalReferral: 'Model Hospital',
        primaryDoctorName: 'Dr. Anita',
        attendingDoctorNames: const ['Dr. Anita'],
        createdByUserId: 'usr-1',
        createdAt: DateTime(2026, 11, 11),
      );
      await testDb.insert(DatabaseTables.tableClinicalVisits, v3Init.toMap());

      final composed = await reportingRepo.getCampSummary(
        campId: 'camp-flt-01',
        treatmentFilter: 'med:estradiol crème',
        surgicalReferralFilter: 'model',
        pessaryOnly: true,
      );
      expect(composed.totalPatientsRegistered, 1);
      expect(composed.patients.single.patientId, '00003');
      expect(composed.appliedFilters['Medication'], 'estradiol crème');
      expect(composed.appliedFilters['Surgical Referral'], 'model');
      expect(composed.appliedFilters['Pessary'], 'Pessary Fitted');

      final composedMismatch = await reportingRepo.getCampSummary(
        campId: 'camp-flt-01',
        treatmentFilter: 'med:estradiol crème',
        surgicalReferralFilter: 'scheer',
        pessaryOnly: true,
      );
      expect(composedMismatch.totalPatientsRegistered, 0);

      final surgDoneViaParam = await reportingRepo.getCampSummary(
        campId: 'camp-flt-01',
        surgicalReferralFilter: 'surgery_done',
      );
      expect(surgDoneViaParam.totalPatientsRegistered, 1);
      expect(surgDoneViaParam.patients.single.patientId, '00002');
    });
  });
}
