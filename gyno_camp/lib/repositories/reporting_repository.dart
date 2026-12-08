import 'package:flutter/foundation.dart';
import '../core/constants/app_constants.dart';
import '../core/constants/clinical_constants.dart';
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
    String? surgicalReferralFilter,
    bool pessaryOnly = false,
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

  static const Map<String, List<String>> _diagnosisAcronymSynonyms = {
    'uti': ['urinary tract infection', 'urine infection', 'पिसाबको संक्रमण'],
    'pid': ['pelvic inflammatory disease', 'पाठेघरको संक्रमण', 'तल्लो पेटको सुजन'],
    'bv': ['bacterial vaginosis'],
    'sti': ['sexually transmitted infection', 'यौन रोग'],
    'pcos': ['polycystic ovary syndrome', 'polycystic ovarian syndrome'],
    'sui': ['stress urinary incontinence', 'stress incontinence'],
    'uui': ['urge urinary incontinence', 'urge incontinence'],
    'pop': ['pelvic organ prolapse', 'uterine prolapse', 'आङ खस्ने'],
  };

  /// Canonical / word-boundary diagnosis matcher shared by ReportingRepository and CampReportView
  /// so short acronyms like "PID" or "UTI" match "Pelvic Inflammatory Disease (PID)" without
  /// false-matching unrelated substrings (such as "rapid" or "epididymitis").
  static bool diagnosisMatchesFilter(String recordedDiagnosis, String filterDiagnosis) {
    final dClean = recordedDiagnosis.trim().replaceAll('_', ' ').toLowerCase();
    final fClean = filterDiagnosis.trim().replaceAll('_', ' ').toLowerCase();
    if (dClean.isEmpty || fClean.isEmpty) return false;
    if (dClean == fClean) return true;
    final dBase = ClinicalConstants.stripParentheses(dClean).toLowerCase();
    final fBase = ClinicalConstants.stripParentheses(fClean).toLowerCase();
    if (dBase.isNotEmpty && fBase.isNotEmpty && dBase == fBase) return true;
    final escapedF = RegExp.escape(fClean);
    if (RegExp('(^|[^a-z0-9])$escapedF(\$|[^a-z0-9])').hasMatch(dClean)) return true;
    if (fBase.length >= 4) {
      final escapedBase = RegExp.escape(fBase);
      if (RegExp('(^|[^a-z0-9])$escapedBase(\$|[^a-z0-9])').hasMatch(dClean)) return true;
    }
    if (dBase.length >= 4) {
      final escapedDBase = RegExp.escape(dBase);
      if (RegExp('(^|[^a-z0-9])$escapedDBase(\$|[^a-z0-9])').hasMatch(fBase)) return true;
    }
    for (final entry in _diagnosisAcronymSynonyms.entries) {
      final acronym = entry.key;
      final phrases = entry.value;
      final dIsAcronym = RegExp('(^|[^a-z0-9])${RegExp.escape(acronym)}(\$|[^a-z0-9])').hasMatch(dBase);
      final fIsAcronym = RegExp('(^|[^a-z0-9])${RegExp.escape(acronym)}(\$|[^a-z0-9])').hasMatch(fBase);
      final dIsPhrase = phrases.any((ph) => dBase.contains(ph) || dClean.contains(ph));
      final fIsPhrase = phrases.any((ph) => fBase.contains(ph) || fClean.contains(ph));
      if ((dIsAcronym && fIsPhrase) || (fIsAcronym && dIsPhrase)) {
        return true;
      }
    }
    return false;
  }

  static String foldAccents(String input) => ClinicalConstants.foldAccents(input);

  static String _foldAccents(String input) => ClinicalConstants.foldAccents(input);

  /// True when [med] is an actual medication (excluding standalone dosage
  /// instructions and ring pessary entries tracked separately).
  static bool isRealMedication(String med) {
    final low = med.trim().toLowerCase();
    return !ReportAggregationService.isDosageInstruction(med) &&
        low != 'ring pessary' &&
        low != 'pessary';
  }

  /// Canonical Station 1 complaint labels used when Master Lookup items are absent.
  static const Map<String, String> canonicalStation1ComplaintLabels = {
    'prolapse': 'Something Hanging Out (पाठेघर खस्ने)',
    'something hanging out': 'Something Hanging Out (पाठेघर खस्ने)',
    'discharge': 'Discharge / Itching (पानी बग्ने / चिलाउने)',
    'discharge / itching': 'Discharge / Itching (पानी बग्ने / चिलाउने)',
    'discharge and or itching': 'Discharge / Itching (पानी बग्ने / चिलाउने)',
    'urine': 'Problems Passing Urine (पिसाब समस्या)',
    'problems passing urine': 'Problems Passing Urine (पिसाब समस्या)',
    'stool': 'Problems Passing Stool (दिसा समस्या)',
    'problems passing stool': 'Problems Passing Stool (दिसा समस्या)',
    'menstrual': 'Menstrual Problem (महिनावारी समस्या)',
    'menstrual problem': 'Menstrual Problem (महिनावारी समस्या)',
    'infertility': 'Infertility (निःसन्तान समस्या)',
    'lower_abdomen_pain': 'Lower Abdomen Pain (तल्लो पेट दुख्ने)',
    'lower abdomen pain': 'Lower Abdomen Pain (तल्लो पेट दुख्ने)',
    'lower_back_pain': 'Lower Back Pain (कम्मर / ढाड दुख्ने)',
    'lower back pain': 'Lower Back Pain (कम्मर / ढाड दुख्ने)',
    'checkup': 'Checkup (सामान्य जाँच)',
  };

  /// Canonical surgical referral matcher shared by ReportingRepository, CampReportView,
  /// PatientListViewModel, and DataAnalystWorkstation so Yellow Form labels
  /// ('loc government', 'Scheer Memorial') match normalized DB values
  /// ('Local Government Hospital', 'Scheer Memorial Hospital'), while rejecting
  /// placeholder strings ('None', 'N/A').
  static bool surgicalReferralMatchesFilter(
    String? recordedReferral,
    String targetHospital,
  ) {
    final normalizedRecorded = ClinicalConstants.normalizeSurgicalReferral(
      recordedReferral,
    );
    if (normalizedRecorded == null || normalizedRecorded.isEmpty) return false;
    final rawTarget = targetHospital.trim();
    if (rawTarget.isEmpty) return false;
    final targetLow = rawTarget.toLowerCase();
    final targetNorm =
        (ClinicalConstants.normalizeSurgicalReferral(rawTarget) ?? rawTarget)
            .toLowerCase();
    final refRawLow = recordedReferral!.trim().toLowerCase();
    final refNormLow = normalizedRecorded.toLowerCase();
    return refRawLow == targetLow ||
        refNormLow == targetNorm ||
        refNormLow == targetLow ||
        refRawLow.contains(targetLow) ||
        refNormLow.contains(targetNorm) ||
        targetNorm.contains(refNormLow);
  }

  /// Extracts ONLY active, structured Station 1 complaints from [visit] without
  /// ever running raw `anamnesisComplaints.toString()` (which false-matches
  /// free-text remarks or unchecked entries with `present: false` / `active: false`).
  static List<String> extractActiveVisitComplaints(ClinicalVisitModel visit) =>
      ClinicalConstants.extractActiveAnamnesisComplaints(visit.anamnesisComplaints);

  /// Structured Visit Reason matcher shared by ReportingRepository and
  /// DataAnalystWorkstation with length & 'pain' guards to prevent substring false positives.
  static bool visitReasonMatchesFilter({
    required List<String> reasonsForVisit,
    required String targetReason,
    List<String> lookupAliases = const [],
  }) {
    final target = targetReason.trim().toLowerCase().replaceAll('_', ' ');
    if (target.isEmpty || target == 'all') return true;
    final targetBase = ClinicalConstants.stripParentheses(target).toLowerCase();
    final reasons = reasonsForVisit
        .map((r) => r.toLowerCase().replaceAll('_', ' ').trim())
        .where((r) => r.isNotEmpty)
        .toList();
    if (reasons.isEmpty) return false;

    final normalizedAliases = lookupAliases
        .map((a) => a.trim().toLowerCase().replaceAll('_', ' '))
        .where((a) => a.isNotEmpty)
        .toList();

    if (reasons.any((r) =>
        r == target ||
        (targetBase.isNotEmpty && r == targetBase) ||
        (targetBase.length >= 5 && targetBase != 'pain' && r != 'pain' &&
            (r.contains(targetBase) || (r.length >= 5 && targetBase.contains(r)))))) {
      return true;
    }
    if (normalizedAliases.any((alias) => reasons.any((r) =>
        r == alias ||
        (alias.length >= 5 && alias != 'pain' && r != 'pain' &&
            (r.contains(alias) || (r.length >= 5 && alias.contains(r))))))) {
      return true;
    }
    if (target == 'prolapse' || target.contains('hanging') || target.contains('खस्ने') || target.contains('खसेको')) {
      return reasons.any((r) => r.contains('hanging') || r.contains('prolapse') || r.contains('खस्ने') || r.contains('खसेको'));
    }
    if (target == 'discharge' || target.contains('itching') || target.contains('स्राव') || target.contains('चिलाउने') || target.contains('सेतो')) {
      return reasons.any((r) => r.contains('discharge') || r.contains('itching') || r.contains('स्राव') || r.contains('चिलाउने') || r.contains('सेतो'));
    }
    if (target == 'urine' || target.contains('urine') || target.contains('dysuria') || target.contains('पिसाब')) {
      return reasons.any((r) => r.contains('urine') || r.contains('dysuria') || r.contains('पिसाब'));
    }
    if (target == 'stool' || target.contains('stool') || target.contains('bowel') || target.contains('constipation') || target.contains('दिसा')) {
      return reasons.any((r) => r.contains('stool') || r.contains('bowel') || r.contains('constipation') || r.contains('दिसा'));
    }
    if (target.contains('abdomen') || target.contains('abdominal') || (target.contains('तल्लो पेट') && !target.contains('कम्मर'))) {
      return reasons.any((r) => r.contains('abdomen') || r.contains('abdominal') || r.contains('तल्लो पेट'));
    }
    if (target.contains('back') || target.contains('backache') || target.contains('कम्मर') || target.contains('ढाड')) {
      return reasons.any((r) => r.contains('back') || r.contains('backache') || r.contains('कम्मर') || r.contains('ढाड'));
    }
    if (target == 'pain' || (target.contains('pain') && !target.contains('abdomen') && !target.contains('back')) || target.contains('दुखाई') || target.contains('दुख्ने')) {
      return reasons.any((r) => r.contains('pain') || r.contains('दुखाई') || r.contains('दुख्ने') || r.contains('तल्लो पेट') || r.contains('abdomen') || r.contains('back') || r.contains('कम्मर'));
    }
    if (target == 'menstrual' || target.contains('menstrual') || target.contains('महिनावारी') || target.contains('bleeding')) {
      return reasons.any((r) => r.contains('menstrual') || r.contains('महिनावारी') || r.contains('bleeding'));
    }
    if (target == 'infertility' || target.contains('infertility') || target.contains('बाँझोपन') || target.contains('निःसन्तान')) {
      return reasons.any((r) => r.contains('infertility') || r.contains('बाँझोपन') || r.contains('निःसन्तान'));
    }
    if (target == 'checkup' || target.contains('checkup') || target.contains('routine') || target.contains('जाँच')) {
      return reasons.any((r) => r.contains('checkup') || r.contains('routine') || r.contains('जाँच'));
    }
    if (target.contains('oncology') || target.contains('cancer') || target.contains('क्यान्सर')) {
      return reasons.any((r) => r.contains('cancer') || r.contains('oncology') || r.contains('क्यान्सर'));
    }
    return false;
  }

  /// Structured Station 1 Chief Clinical Complaint matcher shared by
  /// ReportingRepository, CampReportView, PatientListViewModel, and DataAnalystWorkstation.
  static bool chiefComplaintMatchesFilter({
    required ClinicalVisitModel? visit,
    required String targetComplaint,
    List<String> lookupAliases = const [],
  }) {
    final target = targetComplaint.trim().toLowerCase().replaceAll('_', ' ');
    if (target.isEmpty || target == 'all') return true;
    if (visit == null) return false;
    return chiefComplaintListMatchesFilter(
      activeComplaints: extractActiveVisitComplaints(visit),
      targetComplaint: targetComplaint,
      lookupAliases: lookupAliases,
    );
  }

  /// List-based variant of [chiefComplaintMatchesFilter] for screens operating on
  /// pre-extracted Station 1 complaint lists (e.g. `PatientModel.clinicalComplaints`).
  static bool chiefComplaintListMatchesFilter({
    required List<String> activeComplaints,
    required String targetComplaint,
    List<String> lookupAliases = const [],
  }) {
    final target = targetComplaint.trim().toLowerCase().replaceAll('_', ' ');
    if (target.isEmpty || target == 'all') return true;
    final normalizedComplaints = activeComplaints
        .map((c) => c.trim().toLowerCase().replaceAll('_', ' '))
        .where((c) => c.isNotEmpty)
        .toList();
    if (normalizedComplaints.isEmpty) return false;

    final targetBase = ClinicalConstants.stripParentheses(target).toLowerCase();
    final normalizedAliases = lookupAliases
        .map((a) => a.trim().toLowerCase().replaceAll('_', ' '))
        .where((a) => a.isNotEmpty)
        .toList();

    if (normalizedComplaints.any((c) =>
        c == target ||
        (targetBase.isNotEmpty && c == targetBase) ||
        (targetBase.length >= 5 && targetBase != 'pain' && c != 'pain' &&
            (c.contains(targetBase) || (c.length >= 5 && targetBase.contains(c)))))) {
      return true;
    }
    if (normalizedAliases.any((alias) => normalizedComplaints.any((c) =>
        c == alias ||
        (alias.length >= 5 && alias != 'pain' && c != 'pain' &&
            (c.contains(alias) || (c.length >= 5 && alias.contains(c))))))) {
      return true;
    }

    if (target.contains('hanging') || target.contains('prolapse') || target.contains('खस्ने')) {
      return normalizedComplaints.any((c) => c.contains('hanging') || c.contains('prolapse') || c.contains('mass') || c.contains('खस्ने'));
    } else if (target.contains('discharge') || target.contains('itching') || target.contains('स्राव') || target.contains('चिलाउने')) {
      return normalizedComplaints.any((c) => c.contains('discharge') || c.contains('itching') || c.contains('स्राव') || c.contains('चिलाउने') || c.contains('सेतो'));
    } else if (target.contains('urine') || target.contains('dysuria') || target.contains('पिसाब')) {
      return normalizedComplaints.any((c) => c.contains('urine') || c.contains('dysuria') || c.contains('पिसाब'));
    } else if (target.contains('stool') || target.contains('bowel') || target.contains('constipation') || target.contains('दिसा')) {
      return normalizedComplaints.any((c) => c.contains('stool') || c.contains('bowel') || c.contains('constipation') || c.contains('दिसा'));
    } else if (target.contains('abdomen') || target.contains('abdominal') || (target.contains('तल्लो पेट') && !target.contains('कम्मर'))) {
      return normalizedComplaints.any((c) => c.contains('abdomen') || c.contains('abdominal') || c.contains('तल्लो पेट'));
    } else if (target.contains('back') || target.contains('backache') || (target.contains('कम्मर') && !target.contains('तल्लो पेट'))) {
      return normalizedComplaints.any((c) => c.contains('back') || c.contains('backache') || c.contains('कम्मर') || c.contains('ढाड'));
    } else if (target == 'pain' || (target.contains('pain') && !target.contains('abdomen') && !target.contains('back')) || target.contains('दुखाई') || target.contains('दुख्ने')) {
      return normalizedComplaints.any((c) => c.contains('pain') || c.contains('दुखाई') || c.contains('दुख्ने') || c.contains('तल्लो पेट') || c.contains('कम्मर'));
    } else if (target.contains('menstrual') || target.contains('महिनावारी') || target.contains('bleeding')) {
      return normalizedComplaints.any((c) => c.contains('menstrual') || c.contains('महिनावारी') || c.contains('bleeding'));
    } else if (target.contains('infertility') || target.contains('बाँझोपन') || target.contains('निःसन्तान')) {
      return normalizedComplaints.any((c) => c.contains('infertility') || c.contains('बाँझोपन') || c.contains('निःसन्तान'));
    } else if (target.contains('checkup') || target.contains('routine') || target.contains('जाँच')) {
      return normalizedComplaints.any((c) => c.contains('checkup') || c.contains('routine') || c.contains('जाँच'));
    } else if (target.contains('oncology') || target.contains('cancer') || target.contains('क्यान्सर')) {
      return normalizedComplaints.any((c) => c.contains('cancer') || c.contains('oncology') || c.contains('क्यान्सर'));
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
    String? surgicalReferralFilter,
    bool pessaryOnly = false,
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
    // Track follow-up surgery outcomes separately before isolating primary screening
    // visits to Initial Camp Screening encounters (`!v.isFollowUp`).
    final allVisits = visitRows.map((r) => ClinicalVisitModel.fromMap(r)).toList();
    final followUpSurgeryKeys = <String>{};
    final followUpSurgeryTypeByKey = <String, String>{};
    for (final v in allVisits) {
      if (v.isFollowUp && v.surgeryDone == true) {
        final key = v.patientId.trim().toLowerCase();
        if (key.isNotEmpty) {
          followUpSurgeryKeys.add(key);
          final sType = v.surgeryType?.trim() ?? '';
          if (sType.isNotEmpty) {
            followUpSurgeryTypeByKey[key] = sType;
          }
        }
      }
    }
    if (followUpSurgeryKeys.isNotEmpty) {
      patients = patients.map((p) {
        final pIdKey = p.patientId.trim().toLowerCase();
        final pUuidKey = p.id.trim().toLowerCase();
        if (followUpSurgeryKeys.contains(pIdKey) ||
            (pUuidKey.isNotEmpty && followUpSurgeryKeys.contains(pUuidKey))) {
          final fType = followUpSurgeryTypeByKey[pIdKey] ?? followUpSurgeryTypeByKey[pUuidKey];
          return p.copyWith(
            surgeryDone: true,
            surgeryType: (fType != null && fType.isNotEmpty) ? fType : p.surgeryType,
          );
        }
        return p;
      }).toList();
    }

    // Strictly evaluate Initial Camp Screening visits (exclude Follow-Up encounters so
    // follow-ups never leak into primary screening filters or get dropped post-filter).
    List<ClinicalVisitModel> visits = allVisits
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

    // Apply Diagnosis Filter if requested (canonical & word-boundary match, with PatientModel fallback)
    if (diagnosisFilter != null && diagnosisFilter.trim().isNotEmpty && diagnosisFilter != 'all') {
      final dxTarget = diagnosisFilter.trim();
      patients = patients.where((p) {
        final v = findLatestVisitForPatient(p, visits);
        final dxList = (v != null && v.diagnoses.isNotEmpty) ? v.diagnoses : p.diagnoses;
        return dxList.any((d) => diagnosisMatchesFilter(d, dxTarget));
      }).toList();
      final matchingPatientKeys = <String>{
        for (final p in patients) ...[
          p.patientId.trim().toLowerCase(),
          if (p.id.trim().isNotEmpty) p.id.trim().toLowerCase(),
        ]
      };
      visits = visits.where((v) => visitMatchesPatientKeys(v, matchingPatientKeys)).toList();
    }

    // Apply POP Staging Filter if requested (with PatientModel highestPopStage fallback)
    if (popStageFilter != null && popStageFilter.trim().isNotEmpty && popStageFilter != 'all') {
      if (popStageFilter == 'unrecorded') {
        patients = patients.where((p) {
          final v = findLatestVisitForPatient(p, visits);
          final hs = v?.highestPopStage ?? p.highestPopStage;
          return hs == null;
        }).toList();
      } else {
        patients = patients.where((p) {
          final v = findLatestVisitForPatient(p, visits);
          final hs = v?.highestPopStage ?? p.highestPopStage;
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
      }
      final matchingPatientKeys = <String>{
        for (final p in patients) ...[
          p.patientId.trim().toLowerCase(),
          if (p.id.trim().isNotEmpty) p.id.trim().toLowerCase(),
        ]
      };
      visits = visits.where((v) => visitMatchesPatientKeys(v, matchingPatientKeys)).toList();
    }

    // Apply Treatment Filter if requested (with PatientModel clinical fallbacks)
    if (treatmentFilter != null && treatmentFilter.trim().isNotEmpty && treatmentFilter != 'all') {
      if (treatmentFilter == 'surgery_done') {
        final initialSurgeryKeys = visits
            .where((v) => v.surgeryDone == true)
            .map((v) => v.patientId.trim().toLowerCase())
            .toSet();
        final allSurgeryKeys = <String>{...initialSurgeryKeys, ...followUpSurgeryKeys};
        patients = patients
            .where((p) => p.surgeryDone == true || patientMatchesVisitIds(p, allSurgeryKeys))
            .toList();
      } else {
        patients = patients.where((p) {
          final v = findLatestVisitForPatient(p, visits);
          final effPessaryType = v?.pessaryType ?? p.pessaryType;
          final effPessarySize = v?.pessarySize ?? p.pessarySize;
          final effSurgRef = (v?.surgicalReferral?.trim().isNotEmpty == true)
              ? v!.surgicalReferral
              : p.surgicalReferral;
          final effCounseling = (v != null && v.counseling.isNotEmpty)
              ? v.counseling
              : p.counseling;
          final effMeds = v != null
              ? v.uniqueAllMedications
              : ClinicalConstants.combineUniqueMedications(
                  p.medications,
                  p.customMedication,
                );
          if (treatmentFilter == 'pessary') {
            return (effPessaryType != null && effPessaryType.trim().isNotEmpty) ||
                (effPessarySize != null && effPessarySize.trim().isNotEmpty);
          }
          if (treatmentFilter == 'surgery') {
            return ClinicalConstants.normalizeSurgicalReferral(effSurgRef) != null;
          }
          if (treatmentFilter == 'counseling') {
            return effCounseling.isNotEmpty;
          }
          if (treatmentFilter == 'medications') {
            return effMeds.any(isRealMedication);
          }
          if (treatmentFilter.startsWith('med:')) {
            final targetMed = _foldAccents(treatmentFilter.substring(4).trim());
            return effMeds.any((m) => _foldAccents(m).contains(targetMed));
          }
          if (treatmentFilter.startsWith('hosp:')) {
            final rawTarget = treatmentFilter.substring(5).trim();
            return surgicalReferralMatchesFilter(effSurgRef, rawTarget);
          }
          return true;
        }).toList();
      }
      final matchingPatientKeys = <String>{
        for (final p in patients) ...[
          p.patientId.trim().toLowerCase(),
          if (p.id.trim().isNotEmpty) p.id.trim().toLowerCase(),
        ]
      };
      visits = visits.where((v) => visitMatchesPatientKeys(v, matchingPatientKeys)).toList();
    }

    // Apply Pessary Fitted filter independently (composable AND with Medication & Surgical Referral)
    if (pessaryOnly) {
      patients = patients.where((p) {
        final v = findLatestVisitForPatient(p, visits);
        final effPessaryType = v?.pessaryType ?? p.pessaryType;
        final effPessarySize = v?.pessarySize ?? p.pessarySize;
        return (effPessaryType != null && effPessaryType.trim().isNotEmpty) ||
            (effPessarySize != null && effPessarySize.trim().isNotEmpty);
      }).toList();
      final matchingPatientKeys = <String>{
        for (final p in patients) ...[
          p.patientId.trim().toLowerCase(),
          if (p.id.trim().isNotEmpty) p.id.trim().toLowerCase(),
        ]
      };
      visits = visits.where((v) => visitMatchesPatientKeys(v, matchingPatientKeys)).toList();
    }

    // Apply Surgical Referral filter independently (composable AND with Medication & Pessary)
    if (surgicalReferralFilter != null &&
        surgicalReferralFilter.trim().isNotEmpty &&
        surgicalReferralFilter != 'all') {
      final sf = surgicalReferralFilter.trim();
      final sfLow = sf.toLowerCase();
      if (sfLow == 'surgery_done') {
        final initialSurgeryKeys = visits
            .where((v) => v.surgeryDone == true)
            .map((v) => v.patientId.trim().toLowerCase())
            .toSet();
        final allSurgeryKeys = <String>{...initialSurgeryKeys, ...followUpSurgeryKeys};
        patients = patients
            .where((p) => p.surgeryDone == true || patientMatchesVisitIds(p, allSurgeryKeys))
            .toList();
      } else {
        patients = patients.where((p) {
          final v = findLatestVisitForPatient(p, visits);
          final effSurgRef = (v?.surgicalReferral?.trim().isNotEmpty == true)
              ? v!.surgicalReferral
              : p.surgicalReferral;
          final normalizedRef = ClinicalConstants.normalizeSurgicalReferral(effSurgRef);
          if (sfLow == 'any' || sfLow == 'referral' || sfLow == 'yes' || sfLow == 'surgery') {
            return normalizedRef != null && normalizedRef.isNotEmpty;
          }
          if (sfLow == 'scheer') {
            return surgicalReferralMatchesFilter(normalizedRef, 'Scheer Memorial');
          }
          if (sfLow == 'model') {
            return surgicalReferralMatchesFilter(normalizedRef, 'Model Hospital');
          }
          if (sfLow == 'government') {
            return surgicalReferralMatchesFilter(normalizedRef, 'loc government');
          }
          if (sfLow == 'none' || sfLow == 'no') {
            return normalizedRef == null || normalizedRef.isEmpty;
          }
          final rawTarget = sfLow.startsWith('hosp:') ? sf.substring(5).trim() : sf;
          return surgicalReferralMatchesFilter(normalizedRef, rawTarget);
        }).toList();
      }
      final matchingPatientKeys = <String>{
        for (final p in patients) ...[
          p.patientId.trim().toLowerCase(),
          if (p.id.trim().isNotEmpty) p.id.trim().toLowerCase(),
        ]
      };
      visits = visits.where((v) => visitMatchesPatientKeys(v, matchingPatientKeys)).toList();
    }

    // Load active Master Lookup aliases when Visit Reason or Chief Complaint filter is active
    Future<List<String>> resolveLookupAliases(String category, String rawTarget) async {
      final t = rawTarget.trim().toLowerCase();
      final tSpaced = t.replaceAll('_', ' ');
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
          final codeSpaced = code.replaceAll('_', ' ');
          final en = (row['label_en'] as String? ?? '').trim().toLowerCase();
          final ne = (row['label_ne'] as String? ?? '').trim().toLowerCase();
          if (code == t ||
              codeSpaced == tSpaced ||
              en == t ||
              en == tSpaced ||
              (ne.isNotEmpty && (ne == t || ne == tSpaced))) {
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
      final target = visitReasonFilter.trim().toLowerCase().replaceAll('_', ' ');
      final lookupAliases = await resolveLookupAliases('visit_reason', target);
      patients = patients
          .where((p) => visitReasonMatchesFilter(
                reasonsForVisit: p.reasonsForVisit,
                targetReason: visitReasonFilter,
                lookupAliases: lookupAliases,
              ))
          .toList();

      final matchingPatientKeys = <String>{
        for (final p in patients) ...[
          p.patientId.trim().toLowerCase(),
          if (p.id.trim().isNotEmpty) p.id.trim().toLowerCase(),
        ]
      };
      visits = visits.where((v) => visitMatchesPatientKeys(v, matchingPatientKeys)).toList();
    }

    // Apply Chief Complaint Filter if requested (Clinical Anamnesis / Exam Symptoms — structured, never raw Map.toString())
    if (complaintFilter != null && complaintFilter.trim().isNotEmpty && complaintFilter != 'all') {
      final target = complaintFilter.trim().toLowerCase().replaceAll('_', ' ');
      final lookupAliases = await resolveLookupAliases('chief_complaint', target);

      final matchingPatients = patients.where((p) {
        final visit = findLatestVisitForPatient(p, visits);
        return chiefComplaintMatchesFilter(
          visit: visit,
          targetComplaint: complaintFilter,
          lookupAliases: lookupAliases,
        );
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

    final appliedFilters = <String, String>{};
    if (startDate != null || endDate != null) {
      final sStr = startDate != null
          ? '${startDate.year}-${startDate.month.toString().padLeft(2, '0')}-${startDate.day.toString().padLeft(2, '0')}'
          : 'Start';
      final eStr = endDate != null
          ? '${endDate.year}-${endDate.month.toString().padLeft(2, '0')}-${endDate.day.toString().padLeft(2, '0')}'
          : 'Present';
      appliedFilters['Date Range'] = '$sStr to $eStr';
    }
    if (doctorFilter != null && doctorFilter.trim().isNotEmpty && doctorFilter != 'all') {
      appliedFilters['Doctor'] = doctorFilter.trim();
    }
    if (nurseFilter != null && nurseFilter.trim().isNotEmpty && nurseFilter != 'all') {
      appliedFilters['Nurse'] = nurseFilter.trim();
    }
    if (diagnosisFilter != null && diagnosisFilter.trim().isNotEmpty && diagnosisFilter != 'all') {
      appliedFilters['Diagnosis'] = diagnosisFilter.trim();
    }
    if (popStageFilter != null && popStageFilter.trim().isNotEmpty && popStageFilter != 'all') {
      appliedFilters['POP Stage'] = popStageFilter.trim();
    }
    if (treatmentFilter != null && treatmentFilter.trim().isNotEmpty && treatmentFilter != 'all') {
      final tf = treatmentFilter.trim();
      if (tf == 'medications') {
        appliedFilters['Medication'] = 'Any Prescribed';
      } else if (tf.toLowerCase().startsWith('med:')) {
        appliedFilters['Medication'] = tf.substring(4).trim();
      } else {
        appliedFilters['Treatment'] = tf;
      }
    }
    if (surgicalReferralFilter != null &&
        surgicalReferralFilter.trim().isNotEmpty &&
        surgicalReferralFilter != 'all') {
      appliedFilters['Surgical Referral'] = surgicalReferralFilter.trim();
    }
    if (pessaryOnly) {
      appliedFilters['Pessary'] = 'Pessary Fitted';
    }
    if (complaintFilter != null && complaintFilter.trim().isNotEmpty && complaintFilter != 'all') {
      appliedFilters['Chief Complaint'] = complaintFilter.trim();
    }
    if (visitReasonFilter != null && visitReasonFilter.trim().isNotEmpty && visitReasonFilter != 'all') {
      appliedFilters['Visit Reason'] = visitReasonFilter.trim();
    }
    if (treatmentLevelFilter != null && treatmentLevelFilter.trim().isNotEmpty && treatmentLevelFilter != 'all') {
      appliedFilters['Consultation'] = treatmentLevelFilter.trim();
    }

    return _aggregationService.aggregate(
      camp: camp,
      patients: patients,
      visits: visits,
      generatedBy: generatedBy,
      appliedFilters: appliedFilters,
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
