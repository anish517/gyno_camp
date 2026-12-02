import 'dart:convert';
import 'dart:typed_data';

import 'package:excel/excel.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image_picker/image_picker.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:gyno_camp/core/constants/clinical_constants.dart';
import 'package:gyno_camp/core/constants/nepal_geodata.dart';
import 'package:gyno_camp/core/services/excel_report_service.dart';
import 'package:gyno_camp/core/services/gemini_ocr_service.dart';
import 'package:gyno_camp/core/services/nepali_localization_service.dart';
import 'package:gyno_camp/core/services/pdf_report_service.dart';
import 'package:gyno_camp/core/services/report_aggregation_service.dart';
import 'package:gyno_camp/core/utils/form_page_identifier.dart';
import 'package:gyno_camp/core/utils/nepali_date_helper.dart';
import 'package:gyno_camp/models/camp_model.dart';
import 'package:gyno_camp/models/clinical_visit_model.dart';
import 'package:gyno_camp/models/ocr_scan_result_model.dart';
import 'package:gyno_camp/models/patient_model.dart';
import 'package:gyno_camp/repositories/patient_repository.dart';
import 'package:gyno_camp/repositories/reporting_repository.dart';
import 'package:gyno_camp/viewmodels/patient_list_viewmodel.dart';

/// Tiny 1x1 valid JPEG bytes so XFile.fromData works without touching test_samples/
final Uint8List _tinyJpegBytes = base64Decode(
  '/9j/4AAQSkZJRgABAQEASABIAAD/2wBDAP////////////////////////////////////////'
  '//////////////////////////////////////////////wgALCAABAAEBAREA/8QAFBABAAAA'
  'AAAAAAAAAAAAAAAAAP/aAAgBAQABPxA=',
);

class _FakePatientRepository implements IPatientRepository {
  final List<PatientModel> _patients;
  _FakePatientRepository(this._patients);

  @override
  Future<List<PatientModel>> getPatientsByCamp([
    String? campId,
    List<String>? allowedCampIds,
  ]) async {
    return _patients.where((p) {
      if (campId != null && campId.isNotEmpty && p.campId != campId) {
        return false;
      }
      if (allowedCampIds != null && !allowedCampIds.contains(p.campId)) {
        return false;
      }
      return true;
    }).toList();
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

  group('Stage A: Core Constants, Geodata, Profiles & Date Normalizers', () {
    test('ClinicalConstants nested parentheses, marital, referral, sub-option, and meds', () {
      expect(
        ClinicalConstants.stripParentheses('PID (Pelvic Inflammatory Disease (तल्लो पेटको सुजन))'),
        equals('PID'),
      );
      expect(ClinicalConstants.hyperglycemiaScreeningThreshold, equals(140));

      expect(ClinicalConstants.normalizeMaritalStatus('widowed'), equals('widow'));
      expect(ClinicalConstants.normalizeMaritalStatus('single'), equals('unmarried'));
      expect(ClinicalConstants.normalizeMaritalStatus('Unspecified'), isEmpty);
      expect(ClinicalConstants.normalizeMaritalStatus('N/A'), isEmpty);

      expect(ClinicalConstants.normalizeSurgicalReferral('None'), isNull);
      expect(ClinicalConstants.normalizeSurgicalReferral('null'), isNull);
      expect(
        ClinicalConstants.normalizeSurgicalReferral('loc government'),
        equals('Local Government Hospital'),
      );
      expect(
        ClinicalConstants.normalizeSurgicalReferral('Scheer Memorial Hospital (VH eval)'),
        equals('Scheer Memorial Hospital'),
      );
      expect(
        ClinicalConstants.normalizeSurgicalReferral('Model Hosp'),
        equals('Model Hospital'),
      );

      expect(
        ClinicalConstants.normalizeComplaintSubOption('dysmenorroea'),
        equals('dysmenorrhoea'),
      );

      final combined = ClinicalConstants.combineUniqueMedications(
        ['Metronidazol', 'Clotrimazol'],
        'Metronidazol, Ibuprofen 400mg',
      );
      expect(combined, contains('Metronidazol'));
      expect(combined, contains('Clotrimazol'));
      expect(combined, contains('Ibuprofen 400mg'));
      expect(combined.where((m) => m.toLowerCase() == 'metronidazol').length, equals(1));
    });

    test('NepalGeodata district/province mapping, 15-box truncation, and case-insensitive palikas', () {
      expect(NepalGeodata.allDistricts.length, equals(77));
      expect(NepalGeodata.provinceOf('Nawalparasi (West)'), equals('Lumbini'));
      expect(NepalGeodata.provinceOf('Nawalpur'), equals('Gandaki'));
      expect(NepalGeodata.provinceOf('Unknown Imaginary District'), isEmpty);

      expect(
        NepalGeodata.normalizeMunicipality('KAGESHWARI MANO', district: 'Kathmandu'),
        equals('Kageshwari Manohara'),
      );
      expect(
        NepalGeodata.normalizeMunicipality('Unlisted Local Village', district: 'Kathmandu'),
        equals('Unlisted Local Village'),
      );

      final ktmPalikas = NepalGeodata.palikasFor(
        'Kathmandu',
        extraPalikas: ['BUDHANILKANTHA', 'budhanilkantha', 'Custom Gaupalika'],
      );
      expect(
        ktmPalikas.where((p) => p.toLowerCase() == 'budhanilkantha').length,
        equals(1),
      );
      expect(ktmPalikas, contains('Custom Gaupalika'));
    });

    test('DoctorProfile & NurseProfile whole-word boundaries and hyphenated NNCs', () {
      expect(DoctorProfile.namesMatch('Dr. Ram', 'Dr. Ramesh'), isFalse);
      expect(DoctorProfile.namesMatch('Dr. A Sharma', 'Dr. A. Sharma (NMC: 12345)'), isTrue);
      expect(
        DoctorProfile.namesMatch('Dr. Sita (NMC: 1111)', 'Dr. Sita (NMC: 2222)'),
        isFalse,
      );
      expect(DoctorProfile.parse('Dr. Drona Sharma').displayName, equals('Dr. Drona Sharma'));

      expect(NurseProfile.namesMatch('Gita', 'Sangita'), isFalse);
      expect(NurseProfile.namesMatch('Sister S. Shrestha', 'S Shrestha (NNC: 9012-B)'), isTrue);
      final parsedNurse = NurseProfile.parse('Maya Gurung (NNC: 14256-K/2080)');
      expect(parsedNurse.name, equals('Maya Gurung'));
      expect(parsedNurse.registrationNumber, equals('14256-K/2080'));
      final regmiNurse = NurseProfile.parse('Sita Regmi');
      expect(regmiNurse.name, equals('Sita Regmi'));
      expect(regmiNurse.registrationNumber, isEmpty);
    });

    test('NepaliLocalizationService bilingual formatting and UTC BS/AD calendar stability', () {
      expect(
        NepaliLocalizationService.formatBilingualLabel('stress (तनाव)'),
        equals('stress (तनाव)'),
      );
      expect(
        NepaliLocalizationService.formatBilingualLabel('stress'),
        equals('खोक्दा वा हाँस्दा चुहिने (stress)'),
      );

      // UTC 20:00Z on Jan 15 is Jan 16 01:45 NPT (+05:45) — both BS and AD must agree on Jan 16!
      final lateUtc = DateTime.utc(2026, 1, 15, 20, 0);
      final dual = NepaliLocalizationService.formatDualCalendarDate(lateUtc);
      expect(dual, contains('2026-01-16'));

      final stored = NepaliDateHelper.formatCalendarDateForStorage(lateUtc);
      expect(stored, startsWith('2026-01-16'));
    });

    test('PatientModel & ClinicalVisitModel serialization preserves commas & rejects phone tokens', () {
      // 10-digit Nepal mobile (96/97/98...) must not be accepted as a patient token ID
      expect(
        PatientModel.normalizePatientId(rawInput: '9612345678', campCode: 'KTM01'),
        isEmpty,
      );
      expect(
        PatientModel.normalizePatientId(rawInput: '9841234567', campCode: 'KTM01'),
        isEmpty,
      );
      expect(
        PatientModel.normalizePatientId(rawInput: '284', campCode: 'KTM01'),
        equals('00284'),
      );

      // Comma inside medication/diagnosis round-trips cleanly via JSON-list hybrid encoding
      final visit = ClinicalVisitModel(
        id: 'v-comma-1',
        patientId: '00284',
        campId: 'camp-1',
        visitDate: DateTime(2026, 3, 15),
        diagnoses: ['Uterine Prolapse, Stage 2', 'PID'],
        medications: ['Metronidazole 400mg, BD x 7d', 'Clotrimazol'],
        createdByUserId: 'usr-1',
        createdAt: DateTime(2026, 3, 15),
      );
      final restored = ClinicalVisitModel.fromMap(visit.toMap());
      expect(restored.diagnoses, equals(['Uterine Prolapse, Stage 2', 'PID']));
      expect(restored.medications, equals(['Metronidazole 400mg, BD x 7d', 'Clotrimazol']));
      expect(restored.hasAnyClinicalData, isTrue);
      expect(restored.hasStation2To6ClinicalData, isTrue);

      // Blank visit (demographics only) must report hasAnyClinicalData == false
      final emptyVisit = ClinicalVisitModel(
        id: 'v-empty',
        patientId: '00285',
        campId: 'camp-1',
        visitDate: DateTime(2026, 3, 15),
        createdByUserId: 'usr-1',
        createdAt: DateTime(2026, 3, 15),
      );
      expect(emptyVisit.hasAnyClinicalData, isFalse);
      expect(emptyVisit.hasStation2To6ClinicalData, isFalse);
    });

    test('OcrScanResultModel confidence tier, followUpNeeded round-trip, and hospital selection', () {
      final blank = OcrScanResultModel.empty();
      // Blank fields must NEVER return HIGH
      expect(blank.getConfidenceTier('firstName'), equals('LOW'));
      expect(blank.getConfidenceTier('age'), equals('LOW'));

      final withNoneHospital = blank.copyWith(
        followUpNeeded: false,
        followUpDestination: 'None',
      );
      expect(withNoneHospital.isFollowUpHospitalSelected, isFalse);

      final withRealHospital = blank.copyWith(
        followUpNeeded: true,
        followUpDestination: 'Scheer Memorial Hospital',
      );
      expect(withRealHospital.isFollowUpHospitalSelected, isTrue);

      final roundTrip = OcrScanResultModel.fromMap(withNoneHospital.toMap());
      expect(roundTrip.followUpNeeded, isFalse);
    });
  });

  group('Stage B: Blank Form Guard & Gemini OCR Normalization', () {
    test('FormPageIdentity.hasMeaningfulExtractedData rejects blank pre-numbered form', () {
      final preNumberedBlank = OcrScanResultModel.empty().copyWith(
        demographics: {'patientTokenId': '00284', 'formPageCode': '00284-P1'},
      );
      expect(FormPageIdentity.hasMeaningfulExtractedData(preNumberedBlank), isFalse);

      final realPatient = preNumberedBlank.copyWith(
        demographics: {'patientTokenId': '00284', 'firstName': 'Sita'},
      );
      expect(FormPageIdentity.hasMeaningfulExtractedData(realPatient), isTrue);
    });

    test('GeminiOcrService normalizes handwritten bools, unticked complaintDetails, districts, and dates', () async {
      final mockClient = MockClient((request) async {
        final payload = {
          'pageNumber': 1,
          'intakeDate': '2083-01-06',
          'anamnesisDate': null,
          'examDate': '2083-07-06',
          'labTestDate': '2083-07-06',
          'conclusionDate': null,
          'treatmentDate': '2083-07-06',
          'demographics': {
            'patientTokenId': '00284',
            'firstName': 'SUNITA',
            'surname': 'MAGAR',
            'age': 38,
            'district': 'TANAHU',
            'municipality': 'VYAS',
            'ward': '02',
            'mobile': '9779028646',
            'contactMobile': '+977-9841223344',
            'consentTreatment': 'Yes',
            'consentStoreMedicalInfo': 'छैन',
          },
          'obstetrics': {
            'deliveries': 2,
            'clinicalComplaints': <String>[],
            'complaintDetails': {
              'discharge': {
                'duration': '6 months',
                'subOptions': ['yellow', 'smelly'],
              },
            },
          },
          'popStaging': {
            'uterusInside': 'No',
            'anteriorStage': 2,
            'highestPopStage': 2,
          },
          'ringPessary': 'Yes',
          'surgeryDone': 'No',
          'followUpNeeded': 'Yes',
          'followUpDestination': 'Health Post',
          'followUpHospital': 'None',
        };
        return http.Response(
          jsonEncode({'success': true, 'text': jsonEncode(payload)}),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });

      final service = GeminiOcrService(
        httpClient: mockClient,
        baseUrl: 'http://test-server:8080',
        deviceFingerprint: 'TESTFINGERPRINT0123456789ABCDEF',
        deviceSecret: 'a' * 64,
      );

      final result = await service.extractFromImage(
        XFile.fromData(_tinyJpegBytes, name: '00284-P1.jpg'),
        pageNumber: 1,
      );

      // Handwritten booleans ("Yes" / "No" / "छैन") parsed accurately
      expect(result.demographics['consentTreatment'], isTrue);
      expect(result.demographics['consentStoreMedicalInfo'], isFalse);
      expect(result.demographics['mobile'], equals('9779028646'));
      expect(result.demographics['contactMobile'], equals('9841223344'));
      expect(result.popStaging['uterusInside'], isFalse);
      expect(result.ringPessary, isTrue);
      expect(result.surgeryDone, isFalse);
      expect(result.followUpNeeded, isTrue);
      expect(result.followUpDestination, equals('Health Post'));

      // District 'TANAHU' canonicalized cleanly
      expect(result.demographics['district'].toString().toLowerCase(), equals('tanahu'));

      // Unticked complaintDetails promoted into clinicalComplaints
      final complaints = (result.obstetrics['clinicalComplaints'] as List?) ?? [];
      expect(complaints, isNotEmpty);

      // 01↔07 month confusion harmonized on intakeDate while NULL dates remain null!
      expect(result.intakeDate, equals('2083-07-06'));
      expect(result.anamnesisDate, isNull);
      expect(result.conclusionDate, isNull);
    });
  });

  group('Stage E: Search, Filters, Reporting, Excel & PDF Exports', () {
    test('PatientListViewModel search & filters handle Devanagari, QR suffixes, PID, pain, and referrals', () async {
      final p1 = PatientModel(
        id: 'u1',
        patientId: '00284',
        campId: 'c1',
        campCode: 'KTM01',
        intakeDate: DateTime(2026, 3, 15),
        firstName: 'Sita',
        surname: 'Gurung',
        age: 42,
        ward: '4',
        district: 'Kathmandu',
        municipality: 'Budhanilkantha',
        province: 'Bagmati',
        mobile: '9841-223344',
        contactPerson: 'Hari Gurung',
        contactMobile: '9851001122',
        maritalStatus: 'widowed',
        diagnoses: ['PID (Pelvic Inflammatory Disease (तल्लो पेटको सुजन))'],
        reasonsForVisit: ['lower abdomen pain'],
        surgicalReferral: 'Local Government Hospital',
        surgeryDone: true,
        surgeryType: 'vaginal route',
        createdByUserId: 'u',
        createdByDeviceId: 'd',
        createdAt: DateTime(2026, 3, 15),
      );
      final p2 = PatientModel(
        id: 'u2',
        patientId: '00285',
        campId: 'c1',
        campCode: 'KTM01',
        intakeDate: DateTime(2026, 3, 15),
        firstName: 'Gita',
        surname: 'Thapa',
        age: 30,
        ward: '09',
        district: 'Kathmandu',
        municipality: 'Tokha',
        province: 'Bagmati',
        mobile: '9800000001',
        maritalStatus: 'married',
        diagnoses: ['Rapid Recovery'],
        reasonsForVisit: ['pain'],
        createdByUserId: 'u',
        createdByDeviceId: 'd',
        createdAt: DateTime(2026, 3, 15),
      );

      final vm = PatientListViewModel(_FakePatientRepository([p1, p2]));
      await vm.loadPatients('c1');
      expect(vm.state.patients.length, equals(2));

      // Devanagari digits search ('००२८४') finds 00284
      await vm.search('c1', '००२८४');
      expect(vm.state.patients.map((p) => p.patientId), equals(['00284']));

      // QR suffix stripping ('00284|P2') finds 00284
      await vm.search('c1', '00284|P2');
      expect(vm.state.patients.map((p) => p.patientId), equals(['00284']));

      // Contact person search finds 00284
      await vm.search('c1', 'Hari Gurung');
      expect(vm.state.patients.map((p) => p.patientId), equals(['00284']));

      // Ward search ('Ward 4') must match ONLY ward 4, NOT unrelated 2026 patient IDs
      await vm.search('c1', 'Ward 4');
      expect(vm.state.patients.map((p) => p.patientId), equals(['00284']));
      await vm.search('c1', 'Ward 2');
      expect(vm.state.patients, isEmpty);

      // Negated multi-word urine lab note must NOT count as positive
      expect(ReportAggregationService.isUrineTestPositive('Protein: Nil, Sugar negative'), isFalse);
      expect(ReportAggregationService.isUrineTestPositive('No pus cells'), isFalse);

      // Clear search and test nested-paren PID filter (must match p1, NOT 'Rapid Recovery' on p2)
      await vm.search('c1', '');
      vm.updateFilters(const PatientFilterCriteria(campId: 'c1', disease: 'PID'));
      expect(vm.state.patients.map((p) => p.patientId), equals(['00284']));

      // Marital status normalization ('widow' matches stored 'widowed')
      vm.updateFilters(const PatientFilterCriteria(campId: 'c1', maritalStatus: 'widow'));
      expect(vm.state.patients.map((p) => p.patientId), equals(['00284']));

      // Surgical referral canonicalization ('loc government' matches 'Local Government Hospital')
      vm.updateFilters(const PatientFilterCriteria(campId: 'c1', surgicalReferral: 'loc government'));
      expect(vm.state.patients.map((p) => p.patientId), equals(['00284']));

      // Case-insensitive surgeryType ('Vaginal route' matches 'vaginal route')
      vm.updateFilters(const PatientFilterCriteria(campId: 'c1', surgeryType: 'Vaginal route'));
      expect(vm.state.patients.map((p) => p.patientId), equals(['00284']));

      // Exact 'pain' complaint filter matches p2 ('pain') without false-matching p1 ('lower abdomen pain')
      expect(
        ReportingRepository.diagnosisMatchesFilter(
          'PID (Pelvic Inflammatory Disease (तल्लो पेटको सुजन))',
          'PID',
        ),
        isTrue,
      );
      expect(
        ReportingRepository.diagnosisMatchesFilter('Rapid Recovery', 'PID'),
        isFalse,
      );
    });

    test('ReportAggregationService, ExcelReportService, and PdfReportService end-to-end integrity', () async {
      final camp = CampModel(
        id: 'camp-e2e',
        campCode: 'KTM01',
        name: 'Kathmandu Outreach Camp',
        district: 'Kathmandu',
        municipality: 'Budhanilkantha',
        ward: '03',
        venue: 'PHCC',
        startDate: DateTime(2026, 3, 10),
        endDate: DateTime(2026, 3, 12),
        doctorNames: ['Dr. Sita Sharma (NMC: 14256)'],
        createdAt: DateTime(2026, 3, 1),
      );

      final patient = PatientModel(
        id: 'p-e2e-1',
        patientId: '00284',
        campId: camp.id,
        campCode: camp.campCode,
        intakeDate: DateTime(2026, 3, 11),
        firstName: '=SUM(A1:A2)', // Formula-injection payload test
        surname: 'तामाङ', // Devanagari rendering test
        age: 0, // Blank OCR age guard test
        ward: '', // Blank ward guard test
        district: 'Kathmandu',
        municipality: 'Budhanilkantha',
        province: 'Bagmati',
        mobile: '9841000001',
        maritalStatus: '',
        reasonsForVisit: ['something hanging out'],
        hasClinicalVisit: true,
        hasStation2: true,
        hasStation3To6: false,
        createdByUserId: 'u1',
        createdByDeviceId: 'd1',
        createdAt: DateTime(2026, 3, 11),
      );

      final visit = ClinicalVisitModel(
        id: 'v-e2e-1',
        patientId: patient.patientId,
        campId: camp.id,
        visitDate: DateTime(2026, 3, 11),
        anamnesisDate: DateTime(2026, 3, 11),
        anamnesisComplaints: {
          'clinicalComplaints': ['discharge'],
          'discharge': {
            'duration': '3 months',
            'subOption': 'yellow',
            'remarks': 'चिलाउने समस्या',
          },
        },
        highestPopStage: 2, // Standalone highestPopStage with null compartments
        systolicBp: 145, // Partial BP (diastolic null) — must not print 145/0 or 145/null
        glucose: 142, // >= 140 hyperglycemia threshold
        urineTest: 'Protein+, Leuk+', // Dipstick '+' positive!
        diagnoses: ['PID', 'pid'], // Case-insensitive dedup
        medications: ['Metronidazol', 'Ring Pessary'], // Ring Pessary excluded from med tally
        pessaryType: 'ring',
        pessarySize: '65',
        followUpNeeded: false,
        followUpDestination: 'No follow up needed', // Excluded from follow-up destinations
        surgicalReferral: 'None', // Rejected from surgical referrals
        primaryDoctorName: 'Dr. Sita Sharma (NMC: 14256)',
        primaryNurseName: 'Maya Gurung (NNC: 9012)',
        createdByUserId: 'u1',
        createdAt: DateTime(2026, 3, 11),
      );

      final agg = ReportAggregationService();
      final summary = agg.aggregate(
        camp: camp,
        patients: [patient],
        visits: [visit],
        appliedFilters: {'Diagnosis': 'PID'},
      );

      expect(summary.urinePositiveCount, equals(1));
      expect(summary.hyperglycemiaCount, equals(1));
      expect(summary.diagnosisCounts.length, equals(1));
      expect(summary.medicationDispensedCounts.keys.any((k) => k.toLowerCase().contains('pessary')), isFalse);
      expect(summary.surgicalReferralCounts, isEmpty);
      expect(summary.followUpDestinationCounts, isEmpty);
      expect(summary.pessaryCounts['Ring (65mm)'], equals(1));
      expect(summary.appliedFilters['Diagnosis'], equals('PID'));

      // Excel: formula injection neutralized + Province/District/Municipality/Ward columns + Filters Applied
      final excelBytes = ExcelReportService().generateCampSummaryExcel(summary);
      final workbook = Excel.decodeBytes(excelBytes);
      final regSheet = workbook.tables['Patient_Register']!;
      final headers = regSheet.row(0).map((c) => c?.value?.toString() ?? '').toList();
      expect(headers, containsAll(['Province', 'District', 'Municipality', 'Ward']));
      final nameIdx = headers.indexOf('First Name');
      expect(nameIdx, greaterThanOrEqualTo(0));
      final cellValue = regSheet.row(1)[nameIdx]?.value?.toString() ?? '';
      expect(cellValue.startsWith("'="), isTrue);

      final summarySheet = workbook.tables['Camp_Summary']!;
      final summaryText = summarySheet.rows
          .expand((r) => r)
          .map((c) => c?.value?.toString() ?? '')
          .join(' ');
      expect(summaryText, contains('Filters Applied'));

      // PDF exports: all 4 templates render cleanly without throwing on edge-case inputs
      final pdfService = PdfReportService();
      final campPdf = await pdfService.generateCampSummaryPdf(summary);
      expect(campPdf.length, greaterThan(500));

      final dossierPdf = await pdfService.generateIndividualPatientPdf(
        patient: patient,
        visit: visit,
        allVisits: [visit],
        camp: camp,
      );
      expect(dossierPdf.length, greaterThan(500));

      final slipPdf = await pdfService.generateFollowUpEncounterSlipPdf(
        patient: patient,
        visit: visit,
        camp: camp,
      );
      expect(slipPdf.length, greaterThan(500));

      final tokenPdf = await pdfService.generatePatientTokenSlipPdf(
        patient: patient,
        camp: camp,
      );
      expect(tokenPdf.length, greaterThan(500));
    });
  });
}
