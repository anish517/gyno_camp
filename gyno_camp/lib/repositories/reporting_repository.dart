import 'package:flutter/foundation.dart';
import '../core/constants/app_constants.dart';
import '../core/database/database_service.dart';
import '../core/database/database_tables.dart';
import '../core/services/excel_report_service.dart';
import '../core/services/file_download_helper.dart';
import '../core/services/pdf_report_service.dart';
import '../core/services/report_aggregation_service.dart';
import '../models/camp_model.dart';
import '../models/camp_report_summary_model.dart';
import '../models/clinical_visit_model.dart';
import '../models/patient_model.dart';
import 'audit_repository.dart';

abstract class IReportingRepository {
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
  });
  Future<Uint8List> generatePdfReport(CampReportSummaryModel summary);
  Future<Uint8List> generateIndividualPatientPdf({
    required PatientModel patient,
    ClinicalVisitModel? visit,
    List<ClinicalVisitModel>? allVisits,
    CampModel? camp,
    String organizationName = AppConstants.defaultOrganizationName,
  });
  Future<List<int>> generateExcelReport(CampReportSummaryModel summary);
  Future<String> saveReportToFile({
    required List<int> bytes,
    required String filename,
    String? targetDirectoryPath,
  });
  Future<void> auditReportExport({
    required String userId,
    required String userName,
    required String userRole,
    required String deviceId,
    required String format, // 'PDF' or 'EXCEL'
    required String campCode,
    required int totalPatients,
    required String filePath,
  });
}

class ReportingRepository implements IReportingRepository {
  final DatabaseService _databaseService;
  final ReportAggregationService _aggregationService;
  final PdfReportService _pdfReportService;
  final ExcelReportService _excelReportService;
  final AuditRepository _auditRepository;

  ReportingRepository({
    DatabaseService? databaseService,
    ReportAggregationService? aggregationService,
    PdfReportService? pdfReportService,
    ExcelReportService? excelReportService,
    AuditRepository? auditRepository,
  })  : _databaseService = databaseService ?? DatabaseService(),
        _aggregationService = aggregationService ?? ReportAggregationService(),
        _pdfReportService = pdfReportService ?? PdfReportService(),
        _excelReportService = excelReportService ?? ExcelReportService(),
        _auditRepository = auditRepository ?? AuditRepository();

  /// Canonical / word-boundary diagnosis matcher shared by ReportingRepository and CampReportView
  /// so short acronyms like "PID" or "UTI" match "Pelvic Inflammatory Disease (PID)" without
  /// false-matching unrelated substrings (such as "rapid" or "epididymitis").
  static bool diagnosisMatchesFilter(String recordedDiagnosis, String filterDiagnosis) {
    final dClean = recordedDiagnosis.trim().toLowerCase();
    final fClean = filterDiagnosis.trim().toLowerCase();
    if (dClean.isEmpty || fClean.isEmpty) return false;
    if (dClean == fClean) return true;
    String stripParens(String s) => s.replaceAll(RegExp(r'\s*\([^)]*\)'), '').trim();
    final dBase = stripParens(dClean);
    final fBase = stripParens(fClean);
    if (dBase.isNotEmpty && fBase.isNotEmpty && dBase == fBase) return true;
    final escapedF = RegExp.escape(fClean);
    if (RegExp('(^|[^a-z0-9])$escapedF(\$|[^a-z0-9])').hasMatch(dClean)) return true;
    if (fBase.length >= 4) {
      final escapedBase = RegExp.escape(fBase);
      if (RegExp('(^|[^a-z0-9])$escapedBase(\$|[^a-z0-9])').hasMatch(dClean)) return true;
    }
    return false;
  }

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
  }) async {
    final db = await _databaseService.database;

    CampModel? camp;
    if (campId != null && campId != 'all') {
      final campRows = await db.query(
        DatabaseTables.tableCamps,
        where: 'id = ?',
        whereArgs: [campId],
      );
      if (campRows.isNotEmpty) {
        camp = CampModel.fromMap(campRows.first);
      }
    }

    if (allowedCampIds != null && allowedCampIds.isEmpty) {
      return CampReportSummaryModel.empty(generatedBy: generatedBy);
    }

    // Fetch Patients scoped by camp / allowedCampIds
    final List<Map<String, dynamic>> patientRows;
    if (campId != null && campId != 'all') {
      patientRows = await db.query(
        DatabaseTables.tablePatients,
        where: 'camp_id = ?',
        whereArgs: [campId],
        orderBy: 'created_at ASC',
      );
    } else if (allowedCampIds != null) {
      final placeholders = List.filled(allowedCampIds.length, '?').join(', ');
      patientRows = await db.query(
        DatabaseTables.tablePatients,
        where: 'camp_id IN ($placeholders)',
        whereArgs: allowedCampIds,
        orderBy: 'created_at ASC',
      );
    } else {
      patientRows = await db.query(
        DatabaseTables.tablePatients,
        where: 'camp_id IN (SELECT id FROM ${DatabaseTables.tableCamps})',
        orderBy: 'created_at ASC',
      );
    }
    List<PatientModel> patients = patientRows.map((r) => PatientModel.fromMap(r)).toList();

    // Fetch Clinical Visits scoped by camp / allowedCampIds
    final List<Map<String, dynamic>> visitRows;
    if (campId != null && campId != 'all') {
      visitRows = await db.query(
        DatabaseTables.tableClinicalVisits,
        where: 'camp_id = ?',
        whereArgs: [campId],
        orderBy: 'created_at ASC',
      );
    } else if (allowedCampIds != null) {
      final placeholders = List.filled(allowedCampIds.length, '?').join(', ');
      visitRows = await db.query(
        DatabaseTables.tableClinicalVisits,
        where: 'camp_id IN ($placeholders)',
        whereArgs: allowedCampIds,
        orderBy: 'created_at ASC',
      );
    } else {
      visitRows = await db.query(
        DatabaseTables.tableClinicalVisits,
        where: 'camp_id IN (SELECT id FROM ${DatabaseTables.tableCamps})',
        orderBy: 'created_at ASC',
      );
    }
    // Strictly evaluate Initial Camp Screening visits (exclude Follow-Up encounters so
    // follow-ups never leak into primary screening filters or get dropped post-filter).
    List<ClinicalVisitModel> visits = visitRows
        .map((r) => ClinicalVisitModel.fromMap(r))
        .where((v) => !v.isFollowUp)
        .toList();

    bool patientMatchesVisitIds(PatientModel p, Set<String> visitPatientKeys) {
      return visitPatientKeys.contains(p.patientId.trim().toLowerCase()) ||
          (p.id.trim().isNotEmpty && visitPatientKeys.contains(p.id.trim().toLowerCase()));
    }

    bool visitMatchesPatientKeys(ClinicalVisitModel v, Set<String> patientKeys) {
      return patientKeys.contains(v.patientId.trim().toLowerCase());
    }

    ClinicalVisitModel? findLatestVisitForPatient(PatientModel p, List<ClinicalVisitModel> visitList) {
      final pId = p.patientId.trim().toLowerCase();
      final pUuid = p.id.trim().toLowerCase();
      ClinicalVisitModel? latest;
      for (final v in visitList) {
        final vKey = v.patientId.trim().toLowerCase();
        if (vKey == pId || (pUuid.isNotEmpty && vKey == pUuid)) {
          if (latest == null || !v.visitDate.isBefore(latest.visitDate)) {
            latest = v;
          }
        }
      }
      return latest;
    }

    // Apply Date Range Filter: retain a patient + her initial visit when EITHER her
    // registration intakeDate OR her clinical visitDate falls inside [startDate, endDate]
    // (supporting multi-day camps where registration is Day 1 and examination is Day 2).
    if (startDate != null || endDate != null) {
      final startBound = startDate != null
          ? DateTime(startDate.year, startDate.month, startDate.day)
          : null;
      final endBound = endDate != null
          ? DateTime(endDate.year, endDate.month, endDate.day, 23, 59, 59, 999)
          : null;
      bool inRange(DateTime dt) {
        final dayOnly = DateTime(dt.year, dt.month, dt.day, dt.hour, dt.minute, dt.second);
        if (startBound != null && dayOnly.isBefore(startBound)) return false;
        if (endBound != null && dayOnly.isAfter(endBound)) return false;
        return true;
      }

      final matchingVisitPatientKeys = visits
          .where((v) => inRange(v.visitDate))
          .map((v) => v.patientId.trim().toLowerCase())
          .toSet();

      patients = patients.where((p) {
        return inRange(p.intakeDate) || patientMatchesVisitIds(p, matchingVisitPatientKeys);
      }).toList();

      final pKeys = <String>{
        for (final p in patients) ...[
          p.patientId.trim().toLowerCase(),
          if (p.id.trim().isNotEmpty) p.id.trim().toLowerCase(),
        ]
      };
      visits = visits.where((v) => visitMatchesPatientKeys(v, pKeys)).toList();
    }

    // Apply Doctor Filter if requested
    if (doctorFilter != null && doctorFilter.trim().isNotEmpty && doctorFilter != 'all') {
      final matchingVisits = visits.where((v) {
        final primaryMatch = v.primaryDoctorName != null && DoctorProfile.namesMatch(v.primaryDoctorName!, doctorFilter);
        final attendingMatch = v.attendingDoctorNames.any((d) => DoctorProfile.namesMatch(d, doctorFilter));
        return primaryMatch || attendingMatch;
      }).toList();

      final matchingPatientKeys = matchingVisits.map((v) => v.patientId.trim().toLowerCase()).toSet();
      visits = matchingVisits;
      patients = patients.where((p) => patientMatchesVisitIds(p, matchingPatientKeys)).toList();
    }

    // Apply Nurse Filter if requested (visit-based only, no solo-nurse-queue fallback)
    if (nurseFilter != null && nurseFilter.trim().isNotEmpty && nurseFilter != 'all') {
      final matchingVisits = visits.where((v) {
        final primaryMatch = v.primaryNurseName != null && NurseProfile.namesMatch(v.primaryNurseName!, nurseFilter);
        final attendingMatch = v.attendingNurseNames.any((n) => NurseProfile.namesMatch(n, nurseFilter));
        return primaryMatch || attendingMatch;
      }).toList();

      final matchingPatientKeys = matchingVisits.map((v) => v.patientId.trim().toLowerCase()).toSet();
      visits = matchingVisits;
      patients = patients.where((p) => patientMatchesVisitIds(p, matchingPatientKeys)).toList();
    }

    // Apply Diagnosis Filter if requested (canonical & word-boundary match)
    if (diagnosisFilter != null && diagnosisFilter.trim().isNotEmpty && diagnosisFilter != 'all') {
      final dxTarget = diagnosisFilter.trim();
      final matchingVisits = visits.where((v) {
        return v.diagnoses.any((d) => diagnosisMatchesFilter(d, dxTarget));
      }).toList();
      final matchingPatientKeys = matchingVisits.map((v) => v.patientId.trim().toLowerCase()).toSet();
      visits = matchingVisits;
      patients = patients.where((p) => patientMatchesVisitIds(p, matchingPatientKeys)).toList();
    }

    // Apply POP Staging Filter if requested
    if (popStageFilter != null && popStageFilter.trim().isNotEmpty && popStageFilter != 'all') {
      if (popStageFilter == 'unrecorded') {
        patients = patients.where((p) {
          final v = findLatestVisitForPatient(p, visits);
          return v == null || v.highestPopStage == null;
        }).toList();
        final matchingPatientKeys = <String>{
          for (final p in patients) ...[
            p.patientId.trim().toLowerCase(),
            if (p.id.trim().isNotEmpty) p.id.trim().toLowerCase(),
          ]
        };
        visits = visits.where((v) => visitMatchesPatientKeys(v, matchingPatientKeys)).toList();
      } else {
        final matchingVisits = visits.where((v) {
          final hs = v.highestPopStage;
          if (hs == null) return false;
          if (popStageFilter == '0') return hs == 0;
          if (popStageFilter == '1') return hs == 1;
          if (popStageFilter == '2') return hs == 2;
          if (popStageFilter == '3') return hs == 3;
          if (popStageFilter == '4') return hs == 4;
          if (popStageFilter == '2+' || popStageFilter == 'significant') return hs >= 2;
          if (popStageFilter == '3+') return hs >= 3;
          return true;
        }).toList();
        final matchingPatientKeys = matchingVisits.map((v) => v.patientId.trim().toLowerCase()).toSet();
        visits = matchingVisits;
        patients = patients.where((p) => patientMatchesVisitIds(p, matchingPatientKeys)).toList();
      }
    }

    // Apply Treatment Filter if requested
    if (treatmentFilter != null && treatmentFilter.trim().isNotEmpty && treatmentFilter != 'all') {
      final matchingVisits = visits.where((v) {
        if (treatmentFilter == 'pessary') {
          return (v.pessaryType != null && v.pessaryType!.trim().isNotEmpty) ||
              (v.pessarySize != null && v.pessarySize!.trim().isNotEmpty);
        }
        if (treatmentFilter == 'surgery') {
          return v.surgicalReferral != null && v.surgicalReferral!.trim().isNotEmpty;
        }
        if (treatmentFilter == 'surgery_done') {
          return v.surgeryDone == true ||
              (v.surgeryType != null && v.surgeryType!.trim().isNotEmpty);
        }
        if (treatmentFilter == 'counseling') {
          return v.counseling.isNotEmpty;
        }
        if (treatmentFilter == 'medications') {
          return v.uniqueAllMedications.any((m) => !ReportAggregationService.isDosageInstruction(m));
        }
        if (treatmentFilter.startsWith('med:')) {
          final targetMed = treatmentFilter.substring(4).toLowerCase().trim();
          return v.uniqueAllMedications.any((m) => m.toLowerCase().contains(targetMed));
        }
        if (treatmentFilter.startsWith('hosp:')) {
          final targetHosp = treatmentFilter.substring(5).toLowerCase().trim();
          return v.surgicalReferral?.toLowerCase().contains(targetHosp) ?? false;
        }
        return true;
      }).toList();
      final matchingPatientKeys = matchingVisits.map((v) => v.patientId.trim().toLowerCase()).toSet();
      visits = matchingVisits;
      patients = patients.where((p) => patientMatchesVisitIds(p, matchingPatientKeys)).toList();
    }

    // Load active Master Lookup aliases when Visit Reason or Chief Complaint filter is active
    Future<List<String>> resolveLookupAliases(String category, String rawTarget) async {
      final t = rawTarget.trim().toLowerCase();
      if (t.isEmpty) return const <String>[];
      try {
        final rows = await db.query(
          DatabaseTables.tableLookupItems,
          where: 'category = ? AND is_deleted = 0',
          whereArgs: [category],
        );
        final aliases = <String>{};
        for (final row in rows) {
          final code = (row['code'] as String? ?? '').trim().toLowerCase();
          final en = (row['label_en'] as String? ?? '').trim().toLowerCase();
          final ne = (row['label_ne'] as String? ?? '').trim().toLowerCase();
          if (code == t || en == t || (ne.isNotEmpty && ne == t)) {
            if (code.isNotEmpty) aliases.add(code);
            if (en.isNotEmpty) aliases.add(en);
            if (ne.isNotEmpty) aliases.add(ne);
          }
        }
        return aliases.toList();
      } catch (_) {
        return const <String>[];
      }
    }

    // Apply Visit Reason Filter if requested (Station 1 intake reason)
    if (visitReasonFilter != null && visitReasonFilter.trim().isNotEmpty && visitReasonFilter != 'all') {
      final target = visitReasonFilter.trim().toLowerCase();
      final lookupAliases = await resolveLookupAliases('visit_reason', target);
      patients = patients.where((p) {
        final reasons = p.reasonsForVisit.map((r) => r.toLowerCase().trim()).toList();
        if (reasons.any((r) => r == target || r.contains(target) || target.contains(r))) return true;
        if (lookupAliases.any((alias) => reasons.any((r) => r == alias || r.contains(alias) || alias.contains(r)))) {
          return true;
        }
        if (target == 'prolapse' || target.contains('hanging') || target.contains('खस्ने') || target.contains('खसेको')) {
          return reasons.any((r) => r.contains('hanging') || r.contains('prolapse') || r.contains('खस्ने') || r.contains('खसेको'));
        }
        if (target == 'discharge' || target.contains('itching') || target.contains('स्राव') || target.contains('चिलाउने') || target.contains('सेतो')) {
          return reasons.any((r) => r.contains('discharge') || r.contains('itching') || r.contains('स्राव') || r.contains('चिलाउने') || r.contains('सेतो'));
        }
        if (target == 'urine' || target.contains('dysuria') || target.contains('पिसाब')) {
          return reasons.any((r) => r.contains('urine') || r.contains('dysuria') || r.contains('पिसाब'));
        }
        if (target == 'stool' || target.contains('bowel') || target.contains('constipation') || target.contains('दिसा')) {
          return reasons.any((r) => r.contains('stool') || r.contains('bowel') || r.contains('constipation') || r.contains('दिसा'));
        }
        if (target.contains('abdomen') || target.contains('abdominal') || (target.contains('तल्लो पेट') && !target.contains('कम्मर'))) {
          return reasons.any((r) => r.contains('abdomen') || r.contains('abdominal') || r.contains('pain') || r.contains('तल्लो पेट') || r.contains('दुखाई') || r.contains('दुख्ने'));
        }
        if (target.contains('back') || target.contains('backache') || target.contains('कम्मर') || target.contains('ढाड')) {
          return reasons.any((r) => r.contains('back') || r.contains('backache') || r.contains('कम्मर') || r.contains('ढाड') || r.contains('pain') || r.contains('दुखाई'));
        }
        if (target == 'pain' || target.contains('दुखाई') || target.contains('दुख्ने') || target.contains('तल्लो पेट')) {
          return reasons.any((r) => r.contains('pain') || r.contains('दुखाई') || r.contains('दुख्ने') || r.contains('तल्लो पेट') || r.contains('abdomen') || r.contains('back') || r.contains('कम्मर'));
        }
        if (target == 'menstrual' || target.contains('महिनावारी') || target.contains('bleeding')) {
          return reasons.any((r) => r.contains('menstrual') || r.contains('महिनावारी') || r.contains('bleeding'));
        }
        if (target == 'infertility' || target.contains('बाँझोपन') || target.contains('निःसन्तान')) {
          return reasons.any((r) => r.contains('infertility') || r.contains('बाँझोपन') || r.contains('निःसन्तान'));
        }
        if (target == 'checkup' || target.contains('routine') || target.contains('जाँच')) {
          return reasons.any((r) => r.contains('checkup') || r.contains('routine') || r.contains('जाँच'));
        }
        return false;
      }).toList();

      final matchingPatientKeys = <String>{
        for (final p in patients) ...[
          p.patientId.trim().toLowerCase(),
          if (p.id.trim().isNotEmpty) p.id.trim().toLowerCase(),
        ]
      };
      visits = visits.where((v) => visitMatchesPatientKeys(v, matchingPatientKeys)).toList();
    }

    // Apply Chief Complaint Filter if requested (Clinical Anamnesis / Exam Symptoms)
    if (complaintFilter != null && complaintFilter.trim().isNotEmpty && complaintFilter != 'all') {
      final target = complaintFilter.trim().toLowerCase();
      final lookupAliases = await resolveLookupAliases('chief_complaint', target);

      final matchingPatients = patients.where((p) {
        final visit = findLatestVisitForPatient(p, visits);
        if (visit == null) return false;
        final anamnesis = visit.anamnesisComplaints.toString().toLowerCase();
        final clinicalComplaints = (visit.anamnesisComplaints['clinicalComplaints'] as List?)
            ?.map((e) => e.toString().toLowerCase())
            .toList() ?? [];

        if (clinicalComplaints.any((c) => c == target || c.contains(target) || target.contains(c))) {
          return true;
        }
        if (lookupAliases.any((alias) =>
            clinicalComplaints.any((c) => c == alias || c.contains(alias) || alias.contains(c)) ||
            anamnesis.contains(alias))) {
          return true;
        }

        if (target == 'something hanging out' || target == 'prolapse' || target == 'pelvic_organ_prolapse') {
          return anamnesis.contains('hanging') || anamnesis.contains('prolapse') || anamnesis.contains('खस्ने') || anamnesis.contains('pelvic_organ_prolapse');
        } else if (target == 'discharge and or itching' || target == 'discharge') {
          return anamnesis.contains('discharge') || anamnesis.contains('itching') || anamnesis.contains('स्राव') || anamnesis.contains('चिलाउने') || anamnesis.contains('सेतो');
        } else if (target == 'problems passing urine' || target == 'urine') {
          return anamnesis.contains('urine') || anamnesis.contains('dysuria') || anamnesis.contains('पिसाब');
        } else if (target == 'problems passing stool' || target == 'stool') {
          return anamnesis.contains('stool') || anamnesis.contains('bowel') || anamnesis.contains('constipation') || anamnesis.contains('दिसा');
        } else if (target.contains('abdomen') || target.contains('abdominal') || (target.contains('तल्लो पेट') && !target.contains('कम्मर'))) {
          return anamnesis.contains('abdomen') || anamnesis.contains('abdominal') || anamnesis.contains('तल्लो पेट');
        } else if (target.contains('back') || target.contains('backache') || (target.contains('कम्मर') && !target.contains('तल्लो पेट'))) {
          return anamnesis.contains('back') || anamnesis.contains('backache') || anamnesis.contains('कम्मर') || anamnesis.contains('ढाड');
        } else if (target == 'pain' || target.contains('pain')) {
          return anamnesis.contains('pain') || anamnesis.contains('दुखाई') || anamnesis.contains('दुख्ने') || anamnesis.contains('तल्लो पेट') || anamnesis.contains('कम्मर');
        } else if (target == 'menstrual problem' || target == 'menstrual' || target == 'menstrual_disorder') {
          return anamnesis.contains('menstrual') || anamnesis.contains('महिनावारी') || anamnesis.contains('bleeding') || anamnesis.contains('menstrual_disorder');
        } else if (target == 'infertility' || target == 'infertility_screening') {
          return anamnesis.contains('infertility') || anamnesis.contains('बाँझोपन') || anamnesis.contains('निःसन्तान') || anamnesis.contains('infertility_screening');
        } else if (target == 'checkup' || target == 'routine_checkup') {
          return anamnesis.contains('checkup') || anamnesis.contains('routine') || anamnesis.contains('जाँच') || anamnesis.contains('routine_checkup');
        } else if (target == 'gynaecological_oncology' || target == 'oncology' || target == 'cancer') {
          return anamnesis.contains('cancer') || anamnesis.contains('oncology') || anamnesis.contains('क्यान्सर') || anamnesis.contains('gynaecological_oncology');
        } else {
          return anamnesis.contains(target);
        }
      }).toList();

      final matchingPatientKeys = <String>{
        for (final p in matchingPatients) ...[
          p.patientId.trim().toLowerCase(),
          if (p.id.trim().isNotEmpty) p.id.trim().toLowerCase(),
        ]
      };
      patients = matchingPatients;
      visits = visits.where((v) => visitMatchesPatientKeys(v, matchingPatientKeys)).toList();
    }

    // Apply Level of Treatment Filter if requested (Council level vs Full check up vs None)
    if (treatmentLevelFilter != null && treatmentLevelFilter.trim().isNotEmpty && treatmentLevelFilter != 'all') {
      final target = treatmentLevelFilter.trim().toLowerCase();

      patients = patients.where((p) {
        final v = findLatestVisitForPatient(p, visits);
        final level = (v?.treatmentLevel?.trim().isNotEmpty == true)
            ? v!.treatmentLevel!.trim().toLowerCase()
            : (p.treatmentLevel?.trim().toLowerCase() ?? '');
        if (target == 'counseling' || target == 'council_level') {
          return level == 'counseling' || level == 'council_level';
        } else if (target == 'gyno_checkup' || target == 'full_check_up') {
          return level == 'gyno_checkup' || level == 'full_check_up';
        } else if (target == 'none' || target == 'unassigned') {
          return level.isEmpty;
        }
        return level == target;
      }).toList();

      final matchingPatientKeys = <String>{
        for (final p in patients) ...[
          p.patientId.trim().toLowerCase(),
          if (p.id.trim().isNotEmpty) p.id.trim().toLowerCase(),
        ]
      };
      visits = visits.where((v) => visitMatchesPatientKeys(v, matchingPatientKeys)).toList();
    }

    return _aggregationService.aggregate(
      camp: camp,
      patients: patients,
      visits: visits,
      generatedBy: generatedBy,
    );
  }

  @override
  Future<Uint8List> generatePdfReport(CampReportSummaryModel summary) async {
    return _pdfReportService.generateCampSummaryPdf(summary);
  }

  @override
  Future<Uint8List> generateIndividualPatientPdf({
    required PatientModel patient,
    ClinicalVisitModel? visit,
    List<ClinicalVisitModel>? allVisits,
    CampModel? camp,
    String organizationName = AppConstants.defaultOrganizationName,
  }) async {
    return _pdfReportService.generateIndividualPatientPdf(
      patient: patient,
      visit: visit,
      allVisits: allVisits,
      camp: camp,
      organizationName: organizationName,
    );
  }

  @override
  Future<List<int>> generateExcelReport(CampReportSummaryModel summary) async {
    return _excelReportService.generateCampSummaryExcel(summary);
  }

  @override
  Future<String> saveReportToFile({
    required List<int> bytes,
    required String filename,
    String? targetDirectoryPath,
  }) async {
    final result = await FileDownloadHelper.saveAndDownloadFile(
      bytes: bytes,
      filename: filename,
      targetDirectoryPath: targetDirectoryPath,
    );
    return result.filePath ?? result.displayLocation;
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
  }) async {
    final action = format.toUpperCase() == 'PDF'
        ? AppConstants.auditActionReportPdfExport
        : AppConstants.auditActionReportExcelExport;

    await _auditRepository.logActivity(
      userId: userId,
      userName: userName,
      userRole: userRole,
      action: action,
      entityType: 'CampReport',
      entityId: campCode,
      detailsJson: '{"format":"$format","campCode":"$campCode","patients":$totalPatients,"path":"$filePath"}',
      deviceId: deviceId,
    );
  }
}
