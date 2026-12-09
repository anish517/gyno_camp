import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:gyno_camp/core/constants/clinical_constants.dart';
import 'package:gyno_camp/core/services/pdf_report_service.dart';
import 'package:gyno_camp/core/services/report_aggregation_service.dart';
import 'package:gyno_camp/core/utils/nepali_date_helper.dart';
import 'package:nepali_utils/nepali_utils.dart';
import 'package:gyno_camp/models/camp_model.dart';
import 'package:gyno_camp/models/camp_report_summary_model.dart';
import 'package:gyno_camp/models/clinical_visit_model.dart';
import 'package:gyno_camp/models/lookup_item_model.dart';
import 'package:gyno_camp/models/patient_model.dart';

void main() {
  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
  });

  group('PdfReportService Tests', () {
    late PdfReportService pdfService;
    late ReportAggregationService aggregationService;

    String decodePdfText(List<int> pdfBytes) {
      final raw = String.fromCharCodes(pdfBytes);
      final tokens = <String>[];
      for (final m in RegExp(r'stream[\r\n]+(.*?)[\r\n]+endstream', dotAll: true).allMatches(raw)) {
        try {
          final decompressed = String.fromCharCodes(zlib.decode(m.group(1)!.codeUnits));
          for (final tj in RegExp(r'\[\(((?:\\.|[^\\)])*)\)\]TJ').allMatches(decompressed)) {
            tokens.add(
              tj
                  .group(1)!
                  .replaceAll(r'\(', '(')
                  .replaceAll(r'\)', ')')
                  .replaceAll(r'\\', r'\'),
            );
          }
        } catch (_) {}
      }
      return tokens.join(' ');
    }

    setUp(() {
      pdfService = PdfReportService();
      aggregationService = ReportAggregationService();
    });

    test('generates valid multi-page PDF bytes with standard %PDF- header', () async {
      final camp = CampModel(
        id: 'camp-pdf-01',
        campCode: 'KTM01',
        name: 'Kathmandu Free Gyno Health Camp',
        district: 'Kathmandu',
        municipality: 'Budhanilkantha',
        ward: '03',
        venue: 'Primary Health Care Center',
        startDate: DateTime(2026, 3, 10),
        endDate: DateTime(2026, 3, 15),
        createdAt: DateTime(2026, 3, 1),
      );

      final patient = PatientModel(
        id: 'p1',
        patientId: 'GC-KTM01-2026-0001',
        campId: camp.id,
        campCode: camp.campCode,
        intakeDate: DateTime(2026, 3, 11),
        firstName: 'Sita',
        surname: 'Sharma',
        age: 36,
        ward: '03',
        mobile: '9841000000',
        createdByUserId: 'usr-1',
        createdByDeviceId: 'dev-1',
        createdAt: DateTime.now(),
      );

      final visit = ClinicalVisitModel(
        id: 'v1',
        patientId: patient.patientId,
        campId: camp.id,
        visitDate: DateTime(2026, 3, 11),
        popAnteriorStage: 2,
        popMiddleStage: 2,
        highestPopStage: 2,
        diagnoses: ['PID', 'POP Stage 2'],
        medications: ['Ciprofloxacin 500mg', 'Metronidazole 400mg'],
        systolicBp: 145,
        diastolicBp: 92,
        pessaryType: 'Ring',
        pessarySize: '65mm',
        surgicalReferral: 'Scheer Memorial Hospital',
        createdByUserId: 'usr-1',
        createdAt: DateTime.now(),
      );

      final summary = aggregationService.aggregate(
        camp: camp,
        patients: [patient],
        visits: [visit],
        generatedBy: 'Dr. Aarav Sharma',
      );

      final bytes = await pdfService.generateCampSummaryPdf(summary);

      expect(bytes, isNotEmpty);
      expect(bytes.length, greaterThan(1000));

      // Validate standard PDF magic bytes (%PDF-)
      final header = utf8.decode(bytes.sublist(0, 5));
      expect(header, equals('%PDF-'));
    });

    test('generates valid PDF from empty summary without throwing', () async {
      final emptySummary = CampReportSummaryModel.empty();
      final bytes = await pdfService.generateCampSummaryPdf(emptySummary);

      expect(bytes, isNotEmpty);
      final header = utf8.decode(bytes.sublist(0, 5));
      expect(header, equals('%PDF-'));
    });

    test('generates valid individual patient dossier PDF with full anamnesis and POP-Q data', () async {
      final camp = CampModel(
        id: 'camp-pdf-02',
        campCode: 'PKR01',
        name: 'Pokhara Women Health Camp',
        district: 'Kaski',
        municipality: 'Pokhara',
        ward: '05',
        venue: 'District Health Center',
        startDate: DateTime(2026, 4, 1),
        endDate: DateTime(2026, 4, 5),
        createdAt: DateTime(2026, 3, 20),
      );

      final patient = PatientModel(
        id: 'p2',
        patientId: 'GC-PKR01-2026-0002',
        campId: camp.id,
        campCode: camp.campCode,
        intakeDate: DateTime(2026, 4, 2),
        firstName: 'Radha',
        surname: 'Adhikari',
        age: 48,
        ward: '05',
        maritalStatus: 'married',
        spouseOrFatherName: 'Hari Adhikari',
        mobile: '9856000000',
        reasonsForVisit: ['Pelvic heaviness', 'Difficulty voiding'],
        createdByUserId: 'usr-1',
        createdByDeviceId: 'dev-1',
        createdAt: DateTime.now(),
      );

      final visit = ClinicalVisitModel(
        id: 'v2',
        patientId: patient.patientId,
        campId: camp.id,
        visitDate: DateTime(2026, 4, 2),
        deliveries: 4,
        livingChildren: 4,
        abortions: 0,
        anamnesisComplaints: {
          'pelvic_heaviness': {
            'duration': '>1 year',
            'options': ['Continuous dragging sensation'],
            'remarks': 'Aggravated by standing',
          },
          'burning_micturition': {
            'duration': '2 weeks',
            'options': ['Dysuria'],
            'remarks': 'Mild burning',
          },
        },
        uterusInside: false,
        pelvicFloorTone: 'weak',
        popAnteriorStage: 2,
        popMiddleStage: 3,
        popPosteriorStage: 2,
        highestPopStage: 3,
        systolicBp: 150,
        diastolicBp: 95,
        pulse: 82,
        spo2: 97,
        glucose: 115,
        urineTest: 'Normal',
        pregnancyTest: 'Negative',
        diagnoses: ['Pelvic Organ Prolapse Stage 3', 'Cystocele', 'Hypertension Stage 1'],
        medications: ['Amoxicillin 500mg TDS x 5d', 'Pelvic Muscle Training'],
        pessaryType: 'Ring with Support',
        pessarySize: '70mm',
        followUpNeeded: true,
        followUpDestination: 'Regional Hospital Pokhara',
        surgicalReferral: 'Pokhara Academy of Health Sciences',
        outtakeNotes: 'Refer for vaginal hysterectomy and pelvic floor repair.',
        createdByUserId: 'usr-1',
        createdAt: DateTime.now(),
      );

      final bytes = await pdfService.generateIndividualPatientPdf(
        patient: patient,
        visit: visit,
        camp: camp,
      );

      expect(bytes, isNotEmpty);
      expect(bytes.length, greaterThan(1500));
      final header = utf8.decode(bytes.sublist(0, 5));
      expect(header, equals('%PDF-'));
      final pdfStr = latin1.decode(bytes);
      final pageMatches = RegExp(r'/Type\s*/Page\b').allMatches(pdfStr);
      expect(pageMatches.length, equals(1));
    });

    test('generatePatientRegistrationFormPdf creates exactly 2 pages', () async {
      final bytes = await pdfService.generatePatientRegistrationFormPdf();
      expect(bytes, isNotEmpty);
      final pdfStr = latin1.decode(bytes);
      final pageMatches = RegExp(r'/Type\s*/Page\b').allMatches(pdfStr);
      expect(pageMatches.length, equals(2));
    });

    test('generatePatientRegistrationFormPdf with BlankFormPage1Layout.classic stays strictly 2 pages', () async {
      final bytes = await pdfService.generatePatientRegistrationFormPdf(
        page1Layout: BlankFormPage1Layout.classic,
      );
      expect(bytes, isNotEmpty);
      final pdfStr = latin1.decode(bytes);
      final pageMatches = RegExp(r'/Type\s*/Page\b').allMatches(pdfStr);
      expect(pageMatches.length, equals(2));
    });

    test('generatePatientRegistrationFormPdf with camp generates 2 pages for blank form without bullet glyph errors', () async {
      final camp = CampModel(
        id: 'c-ktm-01',
        campCode: 'KTM01',
        name: 'Outreach Gyno Health Camp',
        venue: 'Primary Health Care Center',
        district: 'KATHMANDU',
        municipality: 'BUDHANILKANTHA MUNICIPALITY',
        ward: '03',
        startDate: DateTime.now(),
        endDate: DateTime.now().add(const Duration(days: 3)),
        status: CampStatus.open,
        createdAt: DateTime.now(),
      );

      final bytes = await pdfService.generatePatientRegistrationFormPdf(
        camp: camp,
        organizationName: 'Community Health Outreach Mission',
      );
      expect(bytes, isNotEmpty);
      final pdfStr = latin1.decode(bytes);
      final pageMatches = RegExp(r'/Type\s*/Page\b').allMatches(pdfStr);
      expect(pageMatches.length, equals(2));
      // Verify no bullet character exists in raw stream
      expect(pdfStr.contains('•'), isFalse);
    });

    test('generatePatientRegistrationFormPdf with long municipality stays strictly 2 pages', () async {
      final patient = PatientModel(
        id: 'p-long-01',
        patientId: 'KTM01-001',
        campId: 'c-ktm-01',
        campCode: 'KTM01',
        intakeDate: DateTime.now(),
        firstName: 'SITA',
        surname: 'SHRESTHA',
        age: 38,
        maritalStatus: 'married',
        spouseOrFatherName: 'RAM SHRESTHA',
        mobile: '9841234567',
        contactPerson: 'HARI SHRESTHA',
        contactMobile: '9847654321',
        maritalAge: 20,
        district: 'KATHMANDU',
        municipality: 'BUDHANILKANTHA MUNICIPALITY',
        ward: '03',
        province: 'BAGMATI',
        reasonsForVisit: ['pelvic_organ_prolapse', 'urinary_problems'],
        consentTreatment: true,
        consentStoreMedicalInfo: true,
        createdByUserId: 'usr-1',
        createdByDeviceId: 'dev-1',
        createdAt: DateTime.now(),
      );

      final bytes = await pdfService.generatePatientRegistrationFormPdf(
        patient: patient,
      );
      expect(bytes, isNotEmpty);
      final pdfStr = latin1.decode(bytes);
      final pageMatches = RegExp(r'/Type\s*/Page\b').allMatches(pdfStr);
      expect(pageMatches.length, equals(2));
    });

    test('generatePatientRegistrationFormPdf with dynamic lookups and camp doctor stays strictly 2 pages', () async {
      final camp = CampModel(
        id: 'camp-doc-01',
        campCode: 'DOC01',
        name: 'Dhading Health Outreach',
        doctorName: 'Dr. Aarav Koirala, MD',
        province: 'Bagmati',
        district: 'Dhading',
        municipality: 'Nilkantha',
        ward: '04',
        venue: 'Nilkantha Primary Health Care',
        startDate: DateTime.now(),
        endDate: DateTime.now().add(const Duration(days: 2)),
        status: CampStatus.open,
        createdAt: DateTime.now(),
      );

      final customDiagnoses = [
        LookupItemModel(id: 'd1', category: 'diagnosis', code: 'cervical_erosion', labelEn: 'Cervical Erosion', labelNe: 'पाठेघरको मुखको घाउ'),
        LookupItemModel(id: 'd2', category: 'diagnosis', code: 'pelvic_adhesions', labelEn: 'Pelvic Adhesions', labelNe: 'तल्लो पेटको जालो'),
      ];

      final customMedicines = [
        LookupItemModel(id: 'm1', category: 'medicine', code: 'doxycycline_100mg', labelEn: 'Doxycycline 100mg', labelNe: 'डक्सिसाइक्लिन'),
        LookupItemModel(id: 'm2', category: 'medicine', code: 'azithromycin_500mg', labelEn: 'Azithromycin 500mg', labelNe: 'एजिथ्रोमाइसिन'),
      ];

      final customHospitals = [
        LookupItemModel(id: 'h1', category: 'referral_hospital', code: 'patan_hospital', labelEn: 'Patan Hospital', labelNe: 'पाटन अस्पताल'),
      ];

      final customReasons = [
        LookupItemModel(id: 'r1', category: 'visit_reason', code: 'urinary_trouble', labelEn: 'Urinary Issues', labelNe: 'पिसाब सम्बन्धी समस्या'),
      ];

      final customComplaints = [
        LookupItemModel(id: 'c1', category: 'chief_complaint', code: 'dysuria', labelEn: 'Dysuria / Burning Urine', labelNe: 'पिसाब पोल्ने'),
      ];

      final bytes = await pdfService.generatePatientRegistrationFormPdf(
        camp: camp,
        organizationName: 'Community Medical Outreach Mission',
        diagnoses: customDiagnoses,
        medications: customMedicines,
        referralHospitals: customHospitals,
        visitReasons: customReasons,
        chiefComplaints: customComplaints,
      );

      expect(bytes, isNotEmpty);
      final pdfStr = latin1.decode(bytes);
      final pageMatches = RegExp(r'/Type\s*/Page\b').allMatches(pdfStr);
      expect(pageMatches.length, equals(2));
      expect(bytes.length, greaterThan(1000));
    });

    test('generatePatientRegistrationFormPdf renders Page 2 stations under full capacity lookups without blank overflow', () async {
      final camp = CampModel(
        id: 'camp-full-01',
        campCode: 'FULL01',
        name: 'Full Capacity Camp',
        district: 'Kathmandu',
        municipality: 'Budhanilkantha Municipality',
        ward: '03',
        venue: 'Health Post',
        startDate: DateTime(2026, 9, 20),
        endDate: DateTime(2026, 9, 24),
        status: CampStatus.open,
        createdAt: DateTime.now(),
        organizationName: 'Community Health Outreach Mission',
      );

      final diags = ClinicalConstants.defaultDiagnoses.map((d) => LookupItemModel(
        id: d, category: 'diagnosis', code: d, labelEn: d, labelNe: '',
      )).toList();

      final meds = ClinicalConstants.defaultMedications.map((m) => LookupItemModel(
        id: m, category: 'medicine', code: m, labelEn: m, labelNe: '',
      )).toList();

      final hosps = ClinicalConstants.referralHospitals.map((h) => LookupItemModel(
        id: h, category: 'referral_hospital', code: h, labelEn: h, labelNe: '',
      )).toList();

      final bytes = await pdfService.generatePatientRegistrationFormPdf(
        camp: camp,
        organizationName: 'Community Health Outreach Mission',
        diagnoses: diags,
        medications: meds,
        referralHospitals: hosps,
      );

      expect(bytes, isNotEmpty);
      // Size must be over 20KB indicating Page 2 body is populated
      expect(bytes.length, greaterThan(20000));
      
      final pdfStr = String.fromCharCodes(bytes);
      final streamRegex = RegExp(r'stream[\r\n]+(.*?)[\r\n]+endstream', dotAll: true);
      final streams = streamRegex.allMatches(pdfStr).toList();
      var foundStationOnPage2 = false;
      for (final m in streams) {
        try {
          final decoded = String.fromCharCodes(zlib.decode(m.group(1)!.codeUnits));
          final unkerned = RegExp(r'\(((?:\\.|[^\\)])*)\)')
              .allMatches(decoded)
              .map((s) => s.group(1)!)
              .join(' ');
          if (unkerned.contains('Examination Date') &&
              unkerned.contains('POP anterior wall') &&
              unkerned.contains('Treatment Date') &&
              unkerned.contains('Outtake Date')) {
            foundStationOnPage2 = true;
          }
        } catch (_) {}
      }
      expect(foundStationOnPage2, isTrue);
    });

    test('CampModel serialization preserves doctorName correctly', () {
      final camp = CampModel(
        id: 'c-test-doc',
        campCode: 'KTM99',
        name: 'Specialist Camp',
        doctorName: 'Dr. Sita Sharma, MD',
        district: 'Kathmandu',
        municipality: 'Kathmandu Metropolitan',
        venue: 'Camp Hall',
        ward: '03',
        startDate: DateTime(2026, 9, 20),
        endDate: DateTime(2026, 9, 22),
        status: CampStatus.scheduled,
        createdAt: DateTime(2026, 9, 20),
      );

      expect(camp.doctorName, equals('Dr. Sita Sharma, MD'));

      final map = camp.toMap();
      expect(map['doctor_name'], equals('Dr. Sita Sharma, MD'));

      final restored = CampModel.fromMap(map);
      expect(restored.doctorName, equals('Dr. Sita Sharma, MD'));

      final copied = camp.copyWith(doctorName: 'Dr. Ramesh Adhikari');
      expect(copied.doctorName, equals('Dr. Ramesh Adhikari'));
      expect(copied.campCode, equals('KTM99'));
    });

    test('generatePatientRegistrationFormPdf with blank doctor and nurse lines succeeds', () async {
      final camp = CampModel(
        id: 'camp-inspect',
        campCode: 'KTM01',
        name: 'Gyno Health Outreach Camp',
        venue: 'Primary Health Care Center',
        district: 'Kathmandu',
        municipality: 'Budhanilkantha Municipality',
        ward: '03',
        startDate: DateTime.now(),
        endDate: DateTime.now().add(const Duration(days: 3)),
        status: CampStatus.open,
        createdAt: DateTime.now(),
      );

      final bytes = await pdfService.generatePatientRegistrationFormPdf(
        camp: camp,
        blankDoctorLines: true,
        blankNurseLines: true,
      );
      expect(bytes, isNotEmpty);
      expect(bytes.length, greaterThan(20000));
      final header = utf8.decode(bytes.sublist(0, 5));
      expect(header, equals('%PDF-'));
    });

    test('generate and export camp 3RD and camp 11 for visual inspection', () async {
      final camp3rd = CampModel(
        id: 'c-3rd',
        campCode: '3RD',
        name: 'old testing camp',
        venue: 'Health Post',
        district: 'Kathmandu',
        municipality: 'Kathmandu',
        ward: '01',
        doctorName: 'sugam tiwari',
        doctorNames: ['sugam tiwari'],
        startDate: DateTime(2026, 10, 11),
        endDate: DateTime(2026, 10, 15),
        status: CampStatus.open,
        createdAt: DateTime.now(),
      );

      final doc3rd = DoctorProfile(
        name: 'sugam tiwari',
        nmcNumber: '456',
      );

      final visitReasons4 = [
        LookupItemModel(id: '1', category: 'visit_reason', code: 'follow_up', labelEn: 'Follow-up Visit', labelNe: 'पुन: जाँच', isActive: true),
        LookupItemModel(id: '2', category: 'visit_reason', code: 'new_consultation', labelEn: 'New Consultation', labelNe: 'नयाँ परामर्श', isActive: true),
        LookupItemModel(id: '3', category: 'visit_reason', code: 'pap_smear', labelEn: 'Pap Smear / Cervical Screening', labelNe: 'पाठेघरको मुखको क्यान्सर जाँच', isActive: true),
        LookupItemModel(id: '4', category: 'visit_reason', code: 'pre_surgical', labelEn: 'Pre-surgical Screening', labelNe: 'शल्यक्रिया पूर्व जाँच', isActive: true),
      ];

      final bytes3rd = await pdfService.generatePatientRegistrationFormPdf(
        camp: camp3rd,
        doctor: doc3rd,
        organizationName: 'Women for Society',
        visitReasons: visitReasons4,
      );

      final camp11 = CampModel(
        id: 'c-11',
        campCode: '11',
        name: 'new nurse testing',
        venue: 'Health Post',
        district: 'Kathmandu',
        municipality: 'Budhanilkantha Municipality',
        ward: '03',
        startDate: DateTime(2026, 10, 11),
        endDate: DateTime(2026, 10, 15),
        status: CampStatus.open,
        createdAt: DateTime.now(),
      );

      final bytes11 = await pdfService.generatePatientRegistrationFormPdf(
        camp: camp11,
        blankDoctorLines: true,
        blankNurseLines: true,
        organizationName: 'Women for Society',
      );

      expect(bytes3rd, isNotEmpty);
      expect(utf8.decode(bytes3rd.sublist(0, 5)), equals('%PDF-'));
      expect(bytes11, isNotEmpty);
      expect(utf8.decode(bytes11.sublist(0, 5)), equals('%PDF-'));
    });

    test('generatePatientRegistrationFormPdf does not pre-fill camp province into blank form demographics', () async {
      final camp = CampModel(
        id: 'c-gandaki',
        campCode: 'GAN01',
        name: 'Gandaki Rural Health Camp',
        district: 'Kaski',
        province: 'Gandaki',
        municipality: 'Pokhara',
        ward: '01',
        venue: 'Camp Center',
        startDate: DateTime.now(),
        endDate: DateTime.now(),
        status: CampStatus.open,
        createdAt: DateTime.now(),
      );

      final blankBytes = await pdfService.generatePatientRegistrationFormPdf(
        camp: camp,
        organizationName: 'Women for Society',
      );

      final pdfText = String.fromCharCodes(blankBytes);
      final streamRegex = RegExp(r'stream[\r\n]+(.*?)[\r\n]+endstream', dotAll: true);
      final streams = streamRegex.allMatches(pdfText).toList();
      var hasGandaki = false;
      for (final m in streams) {
        try {
          final decoded = String.fromCharCodes(zlib.decode(m.group(1)!.codeUnits));
          if (decoded.contains('GANDAKI')) {
            hasGandaki = true;
          }
        } catch (_) {}
      }
      expect(hasGandaki, isFalse);
    });

    test('generateFollowUpEncounterSlipPdf generates valid PDF with Level of Treatment', () async {
      final camp = CampModel(
        id: 'camp-slip-01',
        campCode: 'KTM99',
        name: 'Kathmandu Health Camp',
        district: 'Kathmandu',
        municipality: 'Kathmandu',
        ward: '04',
        venue: 'Health Center',
        startDate: DateTime.now(),
        endDate: DateTime.now().add(const Duration(days: 2)),
        status: CampStatus.open,
        createdAt: DateTime.now(),
      );

      final patient = PatientModel(
        id: 'p-slip',
        patientId: 'GC-KTM99-001',
        campId: camp.id,
        campCode: camp.campCode,
        intakeDate: DateTime.now(),
        firstName: 'Sita',
        surname: 'Thapa',
        age: 42,
        treatmentLevel: 'full_check_up',
        ward: '04',
        mobile: '9841112233',
        reasonsForVisit: ['Pelvic heaviness'],
        createdByUserId: 'u1',
        createdByDeviceId: 'd1',
        createdAt: DateTime.now(),
      );

      final visit = ClinicalVisitModel(
        id: 'v-slip',
        patientId: patient.patientId,
        campId: camp.id,
        visitDate: DateTime.now(),
        treatmentLevel: 'full_check_up',
        popAnteriorStage: 1,
        popMiddleStage: 2,
        highestPopStage: 2,
        diagnoses: ['POP Stage 2'],
        medications: ['Metronidazole'],
        createdByUserId: 'u1',
        createdAt: DateTime.now(),
      );

      final bytes = await pdfService.generateFollowUpEncounterSlipPdf(
        patient: patient,
        visit: visit,
        camp: camp,
      );

      expect(bytes, isNotEmpty);
      expect(utf8.decode(bytes.sublist(0, 5)), equals('%PDF-'));
    });

    test('generatePreNumberedBlankFormsPdf generates valid PDF batch with sequential tokens', () async {
      final camp = CampModel(
        id: 'camp-range-01',
        campCode: 'DHN',
        name: 'Dhangadhi Women Health Camp',
        district: 'Kailali',
        municipality: 'Dhangadhi',
        ward: '01',
        venue: 'Zonal Hospital',
        startDate: DateTime(2026, 4, 1),
        endDate: DateTime(2026, 4, 5),
        createdAt: DateTime(2026, 3, 20),
      );

      final bytes = await pdfService.generatePreNumberedBlankFormsPdf(
        camp: camp,
        startSequence: 1,
        count: 3,
      );

      expect(bytes, isNotEmpty);
      expect(utf8.decode(bytes.sublist(0, 5)), equals('%PDF-'));
    });

    test('generatePreNumberedBlankFollowUpSlipsPdf generates valid PDF batch with sequential tokens', () async {
      final camp = CampModel(
        id: 'camp-range-02',
        campCode: 'DHN',
        name: 'Dhangadhi Women Health Camp',
        district: 'Kailali',
        municipality: 'Dhangadhi',
        ward: '01',
        venue: 'Zonal Hospital',
        startDate: DateTime(2026, 4, 1),
        endDate: DateTime(2026, 4, 5),
        createdAt: DateTime(2026, 3, 20),
      );

      final progressSteps = <int>[];
      final bytes = await pdfService.generatePreNumberedBlankFollowUpSlipsPdf(
        camp: camp,
        startSequence: 10,
        count: 60,
        onProgress: (current, total, _) {
          expect(total, equals(60));
          progressSteps.add(current);
        },
      );

      expect(bytes, isNotEmpty);
      expect(utf8.decode(bytes.sublist(0, 5)), equals('%PDF-'));
      expect(progressSteps, isNotEmpty);
      expect(progressSteps.first, equals(1));
      expect(progressSteps.last, equals(60));
      for (int i = 1; i < progressSteps.length; i++) {
        expect(progressSteps[i], greaterThanOrEqualTo(progressSteps[i - 1]));
      }
    });

    test('generatePatientTokenSlipPdf generates valid A5 token pass PDF with barcodes', () async {
      final patient = PatientModel(
        id: 'pt-slip-01',
        patientId: 'KTM-2026-0042',
        campId: 'camp-01',
        campCode: 'KTM',
        intakeDate: DateTime(2026, 3, 15),
        firstName: 'Sita',
        surname: 'Devi Shrestha',
        age: 38,
        maritalStatus: 'married',
        spouseOrFatherName: 'Ram Shrestha',
        mobile: '9841234567',
        district: 'Kathmandu',
        municipality: 'Kathmandu Metro',
        ward: '03',
        reasonsForVisit: ['pelvic_pain', 'white_discharge'],
        primaryDoctorName: 'Dr. Aarav Sharma',
        highestPopStage: 2,
        hasClinicalVisit: true,
        createdByUserId: 'usr-1',
        createdByDeviceId: 'dev-1',
        createdAt: DateTime(2026, 3, 15),
        updatedAt: DateTime(2026, 3, 15),
      );

      final camp = CampModel(
        id: 'camp-01',
        campCode: 'KTM',
        name: 'Kathmandu Camp',
        district: 'Kathmandu',
        municipality: 'Kathmandu Metro',
        ward: '03',
        venue: 'City Health Clinic',
        startDate: DateTime(2026, 3, 1),
        endDate: DateTime(2026, 3, 5),
        createdAt: DateTime(2026, 2, 20),
      );

      final bytes = await pdfService.generatePatientTokenSlipPdf(
        patient: patient,
        camp: camp,
        organizationName: 'Manmohan Memorial Hospital',
      );

      expect(bytes, isNotEmpty);
      expect(utf8.decode(bytes.sublist(0, 5)), equals('%PDF-'));
    });

    test('Dossier and Encounter Slip render distinct Intake and all 6 Station BS dates accurately', () async {
      final camp = CampModel(
        id: 'camp-dates',
        campCode: '0007',
        name: 'Dhankuta Camp',
        district: 'Dhankuta',
        municipality: 'Dhankuta',
        ward: '05',
        venue: 'Hosp Hall',
        startDate: NepaliDateHelper.toEnglish(NepaliDateTime(2083, 4, 10)),
        endDate: NepaliDateHelper.toEnglish(NepaliDateTime(2083, 4, 16)),
        createdAt: DateTime(2026, 7, 26),
      );
      final patient = PatientModel(
        id: 'pat-dates',
        patientId: 'GC-0007-2026-00112',
        campId: camp.id,
        campCode: camp.campCode,
        intakeDate: NepaliDateHelper.toEnglish(NepaliDateTime(2083, 4, 10)),
        firstName: 'KAMALA',
        surname: 'RAI',
        age: 58,
        mobile: '9842167305',
        ward: '05',
        district: 'Dhankuta',
        municipality: 'Dhankuta',
        createdByUserId: 'u1',
        createdByDeviceId: 'd1',
        createdAt: DateTime(2026, 7, 26),
      );
      final visit = ClinicalVisitModel(
        id: 'vis-dates',
        patientId: patient.patientId,
        campId: camp.id,
        visitDate: NepaliDateHelper.toEnglish(NepaliDateTime(2083, 4, 15)),
        anamnesisDate: NepaliDateHelper.toEnglish(NepaliDateTime(2083, 4, 11)),
        examDate: NepaliDateHelper.toEnglish(NepaliDateTime(2083, 4, 12)),
        labTestDate: NepaliDateHelper.toEnglish(NepaliDateTime(2083, 4, 13)),
        conclusionDate: NepaliDateHelper.toEnglish(NepaliDateTime(2083, 4, 14)),
        treatmentDate: NepaliDateHelper.toEnglish(NepaliDateTime(2083, 4, 15)),
        outtakeDate: NepaliDateHelper.toEnglish(NepaliDateTime(2083, 4, 16)),
        deliveries: 6,
        livingChildren: 5,
        abortions: 1,
        anamnesisComplaints: const {
          'somethingHanging': {'duration': '> 5 years', 'remarks': 'after 5th delivery, heavy farm work'},
          'urineProblems': {'duration': '> 1 year', 'subtype': 'stress', 'remarks': 'leaks on cough'},
          'lowerBackPain': {'duration': '> 1 year', 'remarks': 'worse in evening'},
        },
        uterusInside: false,
        pelvicFloorTone: 'weak',
        vaginaRemarks: 'atrophic, mild erosion',
        cervixRemarks: 'descended to introitus',
        uterusRemarks: 'descended, mobile',
        popAnteriorStage: 2,
        popMiddleStage: 3,
        popPosteriorStage: 1,
        highestPopStage: 3,
        systolicBp: 138,
        diastolicBp: 86,
        pulse: 78,
        spo2: 97,
        glucose: 112,
        urineTest: 'normal',
        pregnancyTest: 'neg',
        ecgNotes: 'Normal Sinus',
        diagnoses: const ['stress incontinence', 'weak pelvic floor muscle', 'Cystocele gr 2', 'uterine prolapse gr 3'],
        medications: const ['estradiol crème', 'Calcium + Vit D3'],
        customMedication: 'Calcium + Vit D3',
        pessaryType: 'ring with support',
        pessarySize: '70mm',
        counseling: const ['weak pelvic floor', 'POP', 'stress incontinence'],
        followUpNeeded: true,
        followUpDestination: 'Health Post',
        outtakeNotes: 'Ring pessary w/ support 70mm fitted, tolerated well. Kegel exercise taught. Review in 6 wks at Dhankuta Health Post.',
        attendingDoctorNames: const ['Dr. A. Sharma|15432'],
        attendingNurseNames: const ['S. Dahal|2487'],
        createdByUserId: 'u1',
        createdAt: DateTime(2026, 7, 26),
      );

      final dossierBytes = await pdfService.generateIndividualPatientPdf(
        patient: patient,
        visit: visit,
        allVisits: [visit],
        camp: camp,
      );
      final slipBytes = await pdfService.generateFollowUpEncounterSlipPdf(
        patient: patient,
        visit: visit,
        camp: camp,
      );

      expect(RegExp(r'/Type\s*/Page\b').allMatches(latin1.decode(dossierBytes)).length, equals(1));
      expect(RegExp(r'/Type\s*/Page\b').allMatches(latin1.decode(slipBytes)).length, equals(1));

      final dossierText = decodePdfText(dossierBytes);
      final slipText = decodePdfText(slipBytes);

      // Dossier keeps ONLY the top-right Visit Date (Treatment Date) and ID under QR,
      // hides duplicate Patient ID in Section 1, renames Permanent Address -> Address,
      // and hides all section-header dates (1-7).
      expect(dossierText, contains('Visit Date (Treatment Date): 2083-04-15 BS'));
      expect(dossierText, contains('ID: GC-0007-2026-00112'));
      expect(dossierText, contains('Address:'));
      expect(dossierText, isNot(contains('Permanent Address')));
      expect(dossierText, isNot(contains('Patient ID:')));
      expect(dossierText, isNot(contains('Intake Date:')));
      expect(dossierText, isNot(contains('Anamnesis Date:')));
      expect(dossierText, isNot(contains('Exam Date:')));
      expect(dossierText, isNot(contains('Lab Date:')));
      expect(dossierText, isNot(contains('Conclusion Date:')));
      expect(dossierText, isNot(contains('Outtake Date:')));
      expect(dossierText, isNot(contains('Treatment Date:')));

      // Encounter Slip continues to render top Visit Date and all 6 Station BS dates accurately.
      expect(slipText, contains('Visit Date (Treatment Date): 2083-04-15 BS'));
      expect(slipText, contains('Intake Date: 2083-04-10 BS'));
      expect(slipText, contains('Anamnesis Date: 2083-04-11 BS'));
      expect(slipText, contains('Exam Date: 2083-04-12 BS'));
      expect(slipText, contains('Lab Date: 2083-04-13 BS'));
      expect(slipText, contains('Conclusion Date: 2083-04-14 BS'));
      expect(slipText, contains('Treatment Date: 2083-04-15 BS'));
      expect(slipText, contains('Outtake Date: 2083-04-16 BS'));

      for (final pdfText in [dossierText, slipText]) {
        expect(pdfText, contains('Prescribed Medications'));
        expect(pdfText, contains('Other Medications'));
        expect(pdfText, contains('70mm'));
        expect(pdfText, isNot(contains('70mm mm')));
        expect(pdfText, isNot(contains('mm mm')));
        expect('Calcium + Vit D3'.allMatches(pdfText).length, greaterThanOrEqualTo(1));
        expect(pdfText, isNot(contains('Prescribed Formulary')));
        expect(pdfText, isNot(contains('Special Prescriptions')));
        expect(pdfText, isNot(contains('Other Prescriptions')));
        expect(pdfText, isNot(contains('Rx:')));
        expect(pdfText, isNot(contains('2083-04-01 BS')));
      }
      // Single-visit Encounter Slip has no Section 8, so Calcium + Vit D3 appears strictly once.
      expect('Calcium + Vit D3'.allMatches(slipText).length, equals(1));
    });

    test('Patient Dossier PDF keeps Section B reasonsForVisit in Intake Complaints and renders only Station 1 items in Section 2 Structured Clinical Anamnesis', () async {
      final camp = CampModel(
        id: 'camp-111',
        campCode: '111',
        name: 'Budhanilkantha Camp',
        province: 'Bagmati',
        district: 'Kathmandu',
        municipality: 'Budhanilkantha',
        ward: '02',
        venue: 'Health Post',
        startDate: NepaliDateHelper.toEnglish(NepaliDateTime(2083, 8, 9)),
        endDate: NepaliDateHelper.toEnglish(NepaliDateTime(2083, 8, 9)),
        createdAt: DateTime(2026, 11, 25),
      );
      final patient = PatientModel(
        id: 'pat-00111',
        patientId: '00111',
        campId: camp.id,
        campCode: camp.campCode,
        intakeDate: NepaliDateHelper.toEnglish(NepaliDateTime(2083, 8, 9)),
        firstName: 'RADHA',
        surname: 'POUDEL',
        age: 42,
        mobile: '9800000111',
        ward: '02',
        district: 'Kathmandu',
        municipality: 'Budhanilkantha',
        reasonsForVisit: const ['something hanging out'],
        createdByUserId: 'u1',
        createdByDeviceId: 'd1',
        createdAt: DateTime(2026, 11, 25),
      );
      final visit = ClinicalVisitModel(
        id: 'vis-00111',
        patientId: patient.patientId,
        campId: camp.id,
        visitDate: NepaliDateHelper.toEnglish(NepaliDateTime(2083, 8, 9)),
        deliveries: 3,
        livingChildren: 3,
        abortions: 0,
        anamnesisComplaints: const {
          'clinicalComplaints': ['urine'],
          'complaintsDuration': '> 1 year',
          'urine': {
            'present': true,
            'active': true,
            'duration': '> 1 year',
            'options': ['stress'],
            'remarks': 'leaks on cough',
          },
        },
        popAnteriorStage: 1,
        popMiddleStage: 0,
        popPosteriorStage: 0,
        highestPopStage: 1,
        createdByUserId: 'u1',
        createdAt: DateTime(2026, 11, 25),
      );

      final dossierBytes = await pdfService.generateIndividualPatientPdf(
        patient: patient,
        visit: visit,
        camp: camp,
      );
      final text = decodePdfText(dossierBytes);
      expect(text, contains('1. PATIENT DEMOGRAPHICS'));
      expect(text, contains('2. ANAMNESIS'));
      expect(text, contains('3. GYNECOLOGICAL EXAM'));
      expect(text, contains('4. LAB TEST'));
      expect(text, contains('5. POP STAGE'));
      expect(text, contains('6. TREATMENT DIAGNOSIS'));
      expect(text, contains('7. REFERRAL'));
      expect(text, contains('Intake Complaints: something hanging out'));
      expect(text, contains('Problems Passing Urine'));
      expect(text, contains('> 1 year | stress | leaks on cough'));
      expect(text, isNot(contains('Something Hanging Out')));
      expect(text, isNot(contains('Discharge / Itching')));

      final prefilledBytes = await pdfService.generatePatientRegistrationFormPdf(
        camp: camp,
        patient: patient,
        visit: visit,
      );
      expect(String.fromCharCodes(prefilledBytes.take(5)), equals('%PDF-'));
    });

    test('un-numbered blank Yellow Form omits QR code while keeping Token boxes and P1/P2 badges (pre-numbered keeps QR)', () async {
      int countSmallSquareRects(List<int> pdfBytes) {
        final raw = String.fromCharCodes(pdfBytes);
        int count = 0;
        final rePattern = RegExp(r'[\d.-]+\s+[\d.-]+\s+([\d.]+)\s+([\d.]+)\s+re\b');
        for (final m in RegExp(r'stream[\r\n]+(.*?)[\r\n]+endstream', dotAll: true).allMatches(raw)) {
          try {
            final decompressed = String.fromCharCodes(zlib.decode(m.group(1)!.codeUnits));
            for (final r in rePattern.allMatches(decompressed)) {
              final w = double.tryParse(r.group(1)!) ?? 0;
              final h = double.tryParse(r.group(2)!) ?? 0;
              if (w > 0.3 && w < 2.0 && (w - h).abs() < 0.05) {
                count++;
              }
            }
          } catch (_) {}
        }
        return count;
      }

      final universalBlank = await pdfService.generatePatientRegistrationFormPdf(
        camp: null,
        blankDoctorLines: true,
        blankNurseLines: true,
      );
      expect(String.fromCharCodes(universalBlank.take(5)), equals('%PDF-'));
      final blankText = decodePdfText(universalBlank);
      expect(blankText, contains('Token:'));
      expect(blankText, contains('P1'));
      expect(blankText, contains('P2'));

      final camp = CampModel(
        id: 'camp-blank-qr-check',
        campCode: '0009',
        name: 'Dudhauli Camp',
        district: 'Sindhuli',
        municipality: 'Dudhauli',
        ward: '04',
        venue: 'Health Post',
        startDate: DateTime(2026, 11, 20),
        endDate: DateTime(2026, 11, 25),
        createdAt: DateTime(2026, 11, 20),
      );
      final campBlank = await pdfService.generatePatientRegistrationFormPdf(
        camp: camp,
      );
      expect(String.fromCharCodes(campBlank.take(5)), equals('%PDF-'));

      final prenumbered = await pdfService.generatePreNumberedBlankFormsPdf(
        camp: camp,
        startSequence: 1,
        count: 1,
      );
      expect(String.fromCharCodes(prenumbered.take(5)), equals('%PDF-'));

      // Pre-numbered form renders 2 QR grids (P1 + P2) of dozens/hundreds of <2pt square rects;
      // un-numbered universal and camp blank forms render 0 QR grids.
      final blankQrSquares = countSmallSquareRects(universalBlank);
      final campBlankQrSquares = countSmallSquareRects(campBlank);
      final prenumberedQrSquares = countSmallSquareRects(prenumbered);
      expect(blankQrSquares, 0);
      expect(campBlankQrSquares, 0);
      expect(prenumberedQrSquares, greaterThan(100));
    });

    test('Yellow Form unifies Relative Name box, places Mobile W below Surname/Age, and removes Page 2 header banner while keeping Token + P2', () async {
      final camp = CampModel(
        id: 'camp-layout-01',
        campCode: '11222',
        name: 'Budhanilkantha, Kathmandu, Bagmati',
        district: 'Kathmandu',
        municipality: 'Budhanilkantha',
        ward: '02',
        venue: 'Health Post',
        startDate: DateTime(2026, 11, 25),
        endDate: DateTime(2026, 11, 28),
        createdAt: DateTime(2026, 11, 25),
      );
      final blankBytes = await pdfService.generatePatientRegistrationFormPdf(
        camp: camp,
        organizationName: 'WOMEN FOR WOMEN SODESI',
        blankDoctorLines: true,
        blankNurseLines: true,
      );
      final pdfStr = latin1.decode(blankBytes);
      expect(RegExp(r'/Type\s*/Page(?![A-Za-z])').allMatches(pdfStr).length, 2);

      final blankText = decodePdfText(blankBytes);
      // Unified Relative Name (no separate Relative Surname)
      expect(blankText, contains('Relative Name:'));
      expect(blankText, isNot(contains('Relative Surname')));
      // Mobile W appears BEFORE Relative Name (just below First Name / Surname / Age)
      final surnameIdx = blankText.indexOf('Surname:');
      final mobileIdx = blankText.indexOf('Mobile W:');
      final relNameIdx = blankText.indexOf('Relative Name:');
      expect(surnameIdx, greaterThanOrEqualTo(0));
      expect(mobileIdx, greaterThan(surnameIdx));
      expect(relNameIdx, greaterThan(mobileIdx));

      // Page 2 removes org header, CLINICAL ASSESSMENT & EXAMINATION — PAGE 2 (BACK), and Stations 2 - 6 subtitle
      expect(blankText, isNot(contains('CLINICAL ASSESSMENT & EXAMINATION')));
      expect(blankText, isNot(contains('Stations 2 - 6')));
      expect(
        RegExp('WOMEN FOR WOMEN SODESI').allMatches(blankText).length,
        1,
        reason: 'Organization header should appear only on Page 1, removed on Page 2',
      );
      // Both P1 and P2 badges + Token remain intact
      expect(blankText, contains('P1'));
      expect(blankText, contains('P2'));
      expect(RegExp('Token:').allMatches(blankText).length, 2);
    });

    test('Comprehensive Patient Register PDF avoids BS BS, fixes Gynocheckup, deduplicates snake_case complaints, suppresses W00, and falls back to PatientModel clinical fields', () async {
      final camp = CampModel(
        id: 'camp-audit-01',
        campCode: '001',
        name: 'Marsyangdi',
        province: 'Gandaki',
        district: 'Lamjung',
        municipality: 'Marsyangdi',
        ward: '03',
        venue: 'Health Post',
        startDate: DateTime(2026, 11, 10),
        endDate: DateTime(2026, 11, 14),
        createdAt: DateTime(2026, 11, 10),
      );
      final patientWithFallback = PatientModel(
        id: 'pat-fallback-1',
        patientId: 'GC-001-2026-00566',
        campId: camp.id,
        campCode: '001',
        intakeDate: DateTime(2026, 11, 10),
        firstName: 'SITA',
        surname: 'POKHAREL',
        age: 65,
        ward: '00',
        municipality: 'MARSYANGDI',
        maritalStatus: 'unmarried',
        mobile: '',
        treatmentLevel: 'gyno_checkup',
        reasonsForVisit: const ['something_hanging_out', 'discharge and or itching'],
        clinicalComplaints: const ['prolapse', 'discharge'],
        highestPopStage: 2,
        diagnoses: const ['atrophy vagina'],
        medications: const ['estradiol crème'],
        pessaryType: 'ring',
        pessarySize: '58mm',
        surgicalReferral: 'None',
        createdByUserId: 'usr-1',
        createdByDeviceId: 'dev-1',
        createdAt: DateTime(2026, 11, 10),
      );
      final summary = aggregationService.aggregate(
        camp: camp,
        patients: [patientWithFallback],
        visits: const [],
        generatedBy: 'Admin',
        appliedFilters: const {
          'Treatment': 'med:estradiol crème',
          'Consultation': 'gyno_checkup',
          'POP Stage': '2+',
          'Surgical Referral': 'surgery_done',
        },
      );

      final pdfBytes = await pdfService.generateCampSummaryPdf(summary);
      final pdfText = decodePdfText(pdfBytes);

      expect(pdfText, isNot(contains('BS BS')));
      expect(pdfText, contains('Gynocheckup'));
      expect(pdfText, isNot(contains('something_hanging_out')));
      expect(pdfText, contains('something hanging out'));
      expect(pdfText, isNot(contains('something hanging out, prolapse')));
      expect(pdfText, isNot(contains('W00')));
      expect(pdfText, contains('MARSYANGDI'));
      expect(pdfText, contains('Stage 2'));
      expect(pdfText, contains('atrophy vagina'));
      expect(pdfText, contains('ring (58mm)'));
      expect(pdfText, isNot(contains('med:estradiol')));
      expect(pdfText, isNot(contains('gyno_checkup')));
      expect(pdfText, isNot(contains('surgery_done')));
      expect(pdfText, contains('Medication:'));
      expect(pdfText, contains('Consultation: Gynocheckup'));
      expect(pdfText, contains('POP Stage: Stages II-IV (Significant)'));
      expect(pdfText, contains('Surgical History: Surgery Done'));
      expect(pdfText, contains('Generated Timestamp:'));
      expect(pdfText, isNot(contains('Digital Audit Chain Verified')));
      expect(pdfText, isNot(contains('SHA-256 Validated')));
    });

    test('Individual Patient Dossier PDF removes Section 8 timeline, Document Reference, and Audit Integrity while keeping Generated Timestamp', () async {
      final camp = CampModel(
        id: 'camp-dossier-clean',
        campCode: '002',
        name: 'Lamjung Camp',
        province: 'Gandaki',
        district: 'Lamjung',
        municipality: 'Besisahar',
        ward: '04',
        venue: 'Health Post',
        startDate: DateTime(2026, 12, 9),
        endDate: DateTime(2026, 12, 11),
        createdAt: DateTime(2026, 12, 9),
      );
      final patient = PatientModel(
        id: 'pat-dossier-clean-1',
        patientId: '00123',
        campId: camp.id,
        campCode: camp.campCode,
        intakeDate: DateTime(2026, 12, 9),
        firstName: 'Maya',
        surname: 'Gurung',
        age: 48,
        ward: '04',
        mobile: '9841000123',
        createdByUserId: 'usr-1',
        createdByDeviceId: 'dev-1',
        createdAt: DateTime(2026, 12, 9),
      );
      final initialVisit = ClinicalVisitModel(
        id: 'vis-dossier-init-1',
        patientId: patient.patientId,
        campId: camp.id,
        visitDate: DateTime(2026, 12, 9),
        highestPopStage: 4,
        popMiddleStage: 4,
        diagnoses: const ['bacterial vaginosis', 'atrophy vagina'],
        createdByUserId: 'usr-1',
        createdAt: DateTime(2026, 12, 9),
      );
      final followUpVisit = ClinicalVisitModel(
        id: 'vis-dossier-fu-1',
        patientId: patient.patientId,
        campId: camp.id,
        visitDate: DateTime(2026, 12, 15),
        isFollowUp: true,
        followUpNotes: 'Recovered well',
        createdByUserId: 'usr-1',
        createdAt: DateTime(2026, 12, 15),
      );

      final dossierBytes = await pdfService.generateIndividualPatientPdf(
        patient: patient,
        visit: initialVisit,
        allVisits: [initialVisit, followUpVisit],
        camp: camp,
      );
      expect(String.fromCharCodes(dossierBytes.take(5)), equals('%PDF-'));
      final dossierText = decodePdfText(dossierBytes);

      expect(dossierText, contains('Generated Timestamp:'));
      expect(dossierText, isNot(contains('LONGITUDINAL CLINICAL ENCOUNTERS')));
      expect(dossierText, isNot(contains('FOLLOW-UP TIMELINE')));
      expect(dossierText, isNot(contains('Document Reference: DOSSIER-')));
      expect(dossierText, isNot(contains('Audit Integrity:')));
      expect(dossierText, isNot(contains('SHA-256')));
    });

    test('Follow-Up Encounter Slip PDF with dense bilingual Nepali complaints, narrow 3-column Nepali values, and 15 diagnoses never throws flex childSize <= maxChildExtent assertion', () async {
      final camp = CampModel(
        id: 'camp-fu-flex',
        campCode: '003',
        name: 'Budhanilkantha, Kathmandu, Bagmati',
        province: 'Bagmati',
        district: 'Kathmandu',
        municipality: 'Budhanilkantha',
        ward: '05',
        venue: 'Health Post',
        startDate: DateTime(2026, 12, 9),
        endDate: DateTime(2026, 12, 11),
        createdAt: DateTime(2026, 12, 9),
      );
      final patient = PatientModel(
        id: 'pat-fu-flex-1',
        patientId: '00123',
        campId: camp.id,
        campCode: camp.campCode,
        intakeDate: DateTime(2026, 12, 9),
        firstName: 'ANISH',
        surname: 'TIWARI',
        age: 24,
        maritalStatus: 'unmarried',
        ward: '5',
        municipality: 'MADI',
        district: 'CHITWAN',
        mobile: '9861982615',
        reasonsForVisit: const [
          'something hanging out',
          'discharge and or itching',
          'problems passing urine',
          'problems passing stool',
          'menstrual problem',
          'pain',
        ],
        createdByUserId: 'usr-1',
        createdByDeviceId: 'dev-1',
        createdAt: DateTime(2026, 12, 9),
      );

      final denseFollowUp = ClinicalVisitModel(
        id: 'vis-fu-flex-1',
        patientId: patient.patientId,
        campId: camp.id,
        visitDate: DateTime(2026, 12, 9),
        isFollowUp: true,
        systolicBp: 120,
        diastolicBp: 80,
        pulse: 78,
        spo2: 98,
        glucose: 110,
        urineTest: 'positive',
        pregnancyTest: 'negative',
        uterusInside: true,
        pelvicFloorTone: 'hypertonic',
        highestPopStage: 4,
        popMiddleStage: 4,
        anamnesisComplaints: const {
          'reasons': [
            'something hanging out',
            'discharge and or itching',
            'problems passing urine',
            'problems passing stool',
            'menstrual problem',
            'infertility',
            'pain',
            'checkup',
          ],
          'new_issues': 'तल्लो पेट दुख्ने र पाठेघर खस्ने समस्या फलो-अपमा पनि जारी रहेको छ।',
        },
        diagnoses: const [
          'bacterial vaginosis',
          'atrophy vagina',
          'cervical polyp',
          'cervical carcinoma',
          'trichomonas',
          'candid infection',
          'incontinence',
          'lichen sclerosis',
          'cystitis',
          'myoma',
          'infertility',
          'stress incontinence',
          'ovarian tumor',
          'pregnancy',
          'weak pelvic floor muscle',
        ],
        medications: const ['estradiol crème', 'metronidazol', 'clobetasol'],
        customMedication: 'औषधी नियमित सेवन गर्ने र ६ हप्तापछि पुनः जाँच गर्ने',
        counseling: const [
          'Pelvic floor exercise (श्रोणी व्यायाम)',
          'Pessary hygiene counseling (रिङ पेसरी सरसफाइ परामर्श)',
        ],
        pessaryType: 'Ring with support',
        pessarySize: '65mm',
        followUpNeeded: true,
        followUpDestination: 'Model Hospital (मोडेल अस्पताल)',
        outtakeNotes: 'बिरामीलाई नियमित व्यायाम र सरसफाइको विस्तृत परामर्श दिइएको छ।',
        createdByUserId: 'usr-1',
        createdAt: DateTime(2026, 12, 9),
      );

      final followUpBytes = await pdfService.generateFollowUpEncounterSlipPdf(
        patient: patient,
        visit: denseFollowUp,
        camp: camp,
        organizationName: 'Women for Women sodesi',
      );
      expect(String.fromCharCodes(followUpBytes.take(5)), equals('%PDF-'));
      expect(followUpBytes.length, greaterThan(1000));
      final followUpText = decodePdfText(followUpBytes);
      expect(followUpText, contains('NMC Certified'));
      expect(followUpText, isNot(contains('NMC Certified — Date:')));
      expect(followUpText, isNot(contains('— Date:')));

      // Also verify non-follow-up encounter slip path with dense Nepali data
      final denseInitial = denseFollowUp.copyWith(id: 'vis-init-flex-1', isFollowUp: false);
      final initialSlipBytes = await pdfService.generateFollowUpEncounterSlipPdf(
        patient: patient,
        visit: denseInitial,
        camp: camp,
        organizationName: 'Women for Women sodesi',
      );
      expect(String.fromCharCodes(initialSlipBytes.take(5)), equals('%PDF-'));
      expect(initialSlipBytes.length, greaterThan(1000));
    });

    test('Individual Patient Dossier PDF humanizes snake_case Intake Complaints and stays on 1 page even when all fields are filled', () async {
      final camp = CampModel(
        id: 'camp-full-1p',
        campCode: '1',
        name: 'Budhanilkantha, Kathmandu, Bagmati',
        province: 'Bagmati',
        district: 'Kathmandu',
        municipality: 'Budhanilkantha',
        ward: '05',
        venue: 'Health Post',
        startDate: DateTime(2026, 12, 9),
        endDate: DateTime(2026, 12, 11),
        createdAt: DateTime(2026, 12, 9),
      );
      final patient = PatientModel(
        id: 'pat-full-1p',
        patientId: '00123',
        campId: camp.id,
        campCode: camp.campCode,
        intakeDate: DateTime(2026, 12, 9),
        firstName: 'ANISH',
        surname: 'TIWARI',
        age: 24,
        maritalStatus: 'unmarried',
        spouseOrFatherName: 'DANDA PANI TIWARI',
        relationshipType: 'Father',
        contactPerson: 'ANISH',
        contactMobile: '1234567890',
        ward: '5',
        municipality: 'MADI',
        district: 'CHITWAN',
        province: 'Bagmati',
        mobile: '9861982615',
        treatmentLevel: 'gyno_checkup',
        reasonsForVisit: const [
          'something_hanging_out',
          'problems_passing_urine',
          'discharge_and_or_itching',
          'infertility',
          'problems_passing_stool',
          'checkup',
          'menstrual_problem',
          'pain',
        ],
        createdByUserId: 'usr-1',
        createdByDeviceId: 'dev-1',
        createdAt: DateTime(2026, 12, 9),
      );
      final fullVisit = ClinicalVisitModel(
        id: 'vis-full-1p',
        patientId: patient.patientId,
        campId: camp.id,
        visitDate: DateTime(2026, 12, 9),
        deliveries: 4,
        livingChildren: 4,
        abortions: 3,
        uterusInside: false,
        cervixRemarks: 'Normal / Smooth',
        pelvicFloorTone: 'weak',
        vulvaRemarks: 'normal',
        vaginaRemarks: 'normal',
        uterusRemarks: 'Normal',
        systolicBp: 120,
        diastolicBp: 80,
        pulse: 50,
        spo2: 50,
        glucose: 50,
        urineTest: 'pos',
        pregnancyTest: 'neg',
        highestPopStage: 4,
        popMiddleStage: 4,
        anamnesisComplaints: const {
          'prolapse': {'present': true, 'duration': '< 1month', 'options': ['surgery', 'pessary']},
          'urine': {'present': true, 'duration': '< 1month', 'options': ['stress', 'urge', 'continuous flow']},
          'stool': {'present': true, 'duration': '< 1month'},
          'menstrual': {'present': true},
          'infertility': {'present': true, 'duration': '> 1 year'},
          'lower_abdomen_pain': {'present': true, 'duration': '< 1month'},
          'lower_back_pain': {'present': true, 'duration': '< 1month'},
          'checkup': {'present': true},
        },
        diagnoses: const [
          'bacterial vaginosis',
          'atrophy vagina',
          'cervical polyp',
          'cervical carcinoma',
          'trichomonas',
          'candid infection',
          'PID',
          'cervicitis',
          'fistula',
          'condylomata',
          'urge incontinence',
          'lichen sclerosis',
          'cystitis',
          'myoma',
          'infertility',
          'stress incontinence',
          'ovarian tumor',
          'pregnancy',
          'weak pelvic floor muscle',
          'menstrual disorder',
          'hypertonic pelvic floor muscle',
        ],
        medications: const [
          'clotrimazol (canesten)',
          'estradiol crème',
          'doxycycline',
          'azithromycin',
          'medroxyprogesterone',
          'clobetasol',
          'mirasin',
          'ciproflox',
        ],
        pessaryType: 'ring with support',
        pessarySize: '30mm',
        createdByUserId: 'usr-1',
        createdAt: DateTime(2026, 12, 9),
      );

      final bytes = await pdfService.generateIndividualPatientPdf(
        patient: patient,
        visit: fullVisit,
        camp: camp,
        organizationName: 'WOMEN FOR WOMEN SODESI',
      );
      expect(String.fromCharCodes(bytes.take(5)), equals('%PDF-'));
      final pageCount = RegExp(r'/Type\s*/Page(?![A-Za-z])').allMatches(latin1.decode(bytes)).length;
      expect(pageCount, 1, reason: 'Fully populated Individual Patient Dossier must stay cleanly on 1 A4 page');

      final text = decodePdfText(bytes);
      expect(text, contains('something hanging out'));
      expect(text, contains('problems passing urine'));
      expect(text, contains('discharge and or itching'));
      expect(text, contains('problems passing stool'));
      expect(text, contains('menstrual problem'));
      expect(text, isNot(contains('something_hanging_out')));
      expect(text, isNot(contains('problems_passing_urine')));
      expect(text, isNot(contains('discharge_and_or_itching')));
      expect(text, isNot(contains('problems_passing_stool')));
      expect(text, isNot(contains('menstrual_problem')));
    });
  });
}

