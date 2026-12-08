import 'package:excel/excel.dart';
import 'package:intl/intl.dart';
import '../constants/clinical_constants.dart';
import '../../models/camp_report_summary_model.dart';
import '../../models/clinical_visit_model.dart';
import '../../models/nurse_profile.dart';
import '../utils/nepali_date_helper.dart';
import 'report_aggregation_service.dart';

class ExcelReportService {
  /// Neutralizes Excel formula injection (cells starting with =, +, -, @, tab, CR)
  /// while leaving legitimate international phone numbers like `+977-9841000000` intact.
  static TextCellValue _safeText(String? raw) {
    final s = (raw ?? '').trim();
    if (s.isEmpty) return TextCellValue('');
    final first = s[0];
    if (first == '+' && RegExp(r'^\+\d[\d\s\-()]{6,}$').hasMatch(s)) {
      return TextCellValue(s);
    }
    if (first == '=' || first == '+' || first == '-' || first == '@' || first == '\t' || first == '\r') {
      return TextCellValue("'$s");
    }
    return TextCellValue(s);
  }

  static String _formatDualDate(DateTime dt, DateFormat adFmt) {
    final bs = NepaliDateHelper.formatBsDate(dt);
    return '$bs (${adFmt.format(dt)} AD)';
  }

  static String _extractStation1Complaints(ClinicalVisitModel? visit) {
    if (visit == null || visit.anamnesisComplaints.isEmpty) return 'None';
    const metaKeys = {
      'clinicalcomplaints',
      'clinical_complaints',
      'complaintsduration',
      'complaints_duration',
      'reasons',
      'new_issues',
      'newissues',
      'visitreasons',
    };
    const displayTitles = <String, String>{
      'prolapse': 'Something hanging out',
      'discharge': 'Discharge / Itching',
      'urine': 'Problems passing urine',
      'stool': 'Problems passing stool',
      'menstrual': 'Menstrual problem',
      'infertility': 'Infertility',
      'lower_abdomen_pain': 'Lower abdomen pain',
      'lower_back_pain': 'Lower back pain',
      'checkup': 'Checkup',
    };
    final byCanon = <String, ({String title, String extras})>{};

    String formatExtras(Map m) {
      final dur = (m['duration']?.toString() ?? '').trim();
      final rem = (m['remarks']?.toString() ?? '').trim();
      final subs = <String>[];
      final seenSub = <String>{};
      void addSub(dynamic raw) {
        if (raw == null) return;
        if (raw is List) {
          for (final item in raw) {
            addSub(item);
          }
          return;
        }
        for (final part in raw.toString().split(',')) {
          final clean = part.trim();
          if (clean.isNotEmpty && seenSub.add(clean.toLowerCase())) {
            subs.add(clean);
          }
        }
      }

      addSub(m['subOption']);
      addSub(m['subOptions']);
      addSub(m['options']);
      addSub(m['subtype']);
      return [
        if (dur.isNotEmpty) dur,
        if (subs.isNotEmpty) subs.join(', '),
        if (rem.isNotEmpty) rem,
      ].join('; ');
    }

    final cc = visit.anamnesisComplaints['clinicalComplaints'] ??
        visit.anamnesisComplaints['clinical_complaints'];
    if (cc is List) {
      for (final item in cc) {
        final s = item?.toString().trim() ?? '';
        if (s.isEmpty) continue;
        final canon = ClinicalConstants.canonicalComplaintKey(s).toLowerCase();
        final title = displayTitles[canon] ?? s.replaceAll('_', ' ');
        byCanon.putIfAbsent(canon, () => (title: title, extras: ''));
      }
    }

    for (final entry in visit.anamnesisComplaints.entries) {
      if (metaKeys.contains(entry.key.trim().toLowerCase())) continue;
      if (entry.value is Map) {
        final m = entry.value as Map;
        if (m['active'] == false || m['present'] == false) continue;
        final extras = formatExtras(m);
        final active = m['active'] == true || m['present'] == true || extras.isNotEmpty;
        if (!active) continue;
        final canon = ClinicalConstants.canonicalComplaintKey(entry.key).toLowerCase();
        final title = displayTitles[canon] ?? entry.key.replaceAll('_', ' ').trim();
        final existing = byCanon[canon];
        if (existing == null || (existing.extras.isEmpty && extras.isNotEmpty)) {
          byCanon[canon] = (title: existing?.title ?? title, extras: extras);
        }
      }
    }

    final parts = byCanon.values
        .map((e) => e.extras.isNotEmpty ? '${e.title} (${e.extras})' : e.title)
        .toList();
    return parts.isNotEmpty ? parts.join(', ') : 'None';
  }

  List<int> generateCampSummaryExcel(CampReportSummaryModel summary) {
    final excel = Excel.createExcel();
    final dateFormatter = DateFormat('yyyy-MM-dd');
    final timeFormatter = DateFormat('yyyy-MM-dd HH:mm');

    // 1. Sheet: Camp_Summary
    final summarySheet = excel['Camp_Summary'];
    summarySheet.appendRow([
      TextCellValue('GYNOCAMP HEALTH CLINICAL SUMMARY REPORT'),
    ]);
    summarySheet.appendRow([
      TextCellValue('Camp Name:'),
      _safeText(summary.campName),
      TextCellValue('Camp Code:'),
      _safeText(summary.campCode),
    ]);
    summarySheet.appendRow([
      TextCellValue('Venue:'),
      _safeText(summary.venue),
      TextCellValue('District:'),
      _safeText(summary.district),
      TextCellValue('Municipality:'),
      _safeText(summary.municipality),
    ]);
    summarySheet.appendRow([
      TextCellValue('Start Date:'),
      TextCellValue(_formatDualDate(summary.startDate, dateFormatter)),
      TextCellValue('End Date:'),
      TextCellValue(_formatDualDate(summary.endDate, dateFormatter)),
      TextCellValue('Generated At:'),
      TextCellValue('${NepaliDateHelper.formatBsDate(summary.generatedAt)} (${timeFormatter.format(summary.generatedAt)} AD)'),
    ]);
    if (summary.appliedFilters.isNotEmpty) {
      final filterSummary = summary.appliedFilters.entries
          .map((e) => '${e.key}: ${e.value}')
          .join(' | ');
      summarySheet.appendRow([
        TextCellValue('Filters Applied:'),
        _safeText(filterSummary),
      ]);
    }
    summarySheet.appendRow([TextCellValue('')]);

    // KPI Summary
    summarySheet.appendRow([TextCellValue('KEY PERFORMANCE INDICATORS (KPI)')]);
    summarySheet.appendRow([
      TextCellValue('Metric'),
      TextCellValue('Value'),
      TextCellValue('Unit / Context'),
    ]);
    summarySheet.appendRow([
      TextCellValue('Total Registered Patients'),
      IntCellValue(summary.totalPatientsRegistered),
      TextCellValue('Patients'),
    ]);
    summarySheet.appendRow([
      TextCellValue('Total Clinical Examinations'),
      IntCellValue(summary.totalVisitsRecorded),
      TextCellValue('Yellow Forms Completed'),
    ]);
    summarySheet.appendRow([
      TextCellValue('Clinically Significant Prolapse (POP Stage >= 2)'),
      IntCellValue(summary.significantPopCount),
      TextCellValue('${summary.significantPopPercentage}% of POP-staged'),
    ]);
    summarySheet.appendRow([
      TextCellValue('Total Surgical Referrals'),
      IntCellValue(summary.totalSurgicalReferrals),
      TextCellValue('Referred for specialized surgery'),
    ]);
    summarySheet.appendRow([
      TextCellValue('Total Pessaries Fitted'),
      IntCellValue(summary.totalPessariesInserted),
      TextCellValue('Fitted on-site'),
    ]);
    summarySheet.appendRow([
      TextCellValue('Specific Counseling'),
      IntCellValue(summary.pelvicFloorCounselingCount),
      TextCellValue('Patients instructed'),
    ]);
    summarySheet.appendRow([
      TextCellValue('Hypertension Alert (BP >= 140/90)'),
      IntCellValue(summary.hypertensionCount),
      TextCellValue('Patients flagged'),
    ]);
    summarySheet.appendRow([
      TextCellValue('Hyperglycemia Alert (Glucose >= 140 mg/dL)'),
      IntCellValue(summary.hyperglycemiaCount),
      TextCellValue('Patients flagged'),
    ]);
    summarySheet.appendRow([
      TextCellValue('Urine Test Positive / Abnormal'),
      IntCellValue(summary.urinePositiveCount),
      TextCellValue('Patients flagged'),
    ]);
    summarySheet.appendRow([
      TextCellValue('Pregnancy Test (UPT) Positive'),
      IntCellValue(summary.pregnancyPositiveCount),
      TextCellValue('Patients flagged'),
    ]);
    summarySheet.appendRow([
      TextCellValue('Consultation Level: Gynocheckup (गाइनो जाँच)'),
      IntCellValue(summary.fullCheckUpCount),
      TextCellValue('${summary.totalPatientsRegistered > 0 ? ((summary.fullCheckUpCount / summary.totalPatientsRegistered) * 100).toStringAsFixed(1) : "0.0"}% of registered'),
    ]);
    summarySheet.appendRow([
      TextCellValue('Consultation Level: Counseling (काउन्सिलिङ)'),
      IntCellValue(summary.councilLevelCount),
      TextCellValue('${summary.totalPatientsRegistered > 0 ? ((summary.councilLevelCount / summary.totalPatientsRegistered) * 100).toStringAsFixed(1) : "0.0"}% of registered'),
    ]);
    summarySheet.appendRow([
      TextCellValue('Treatment Level: Unassigned (तह नतोकिएको)'),
      IntCellValue(summary.unassignedTreatmentLevelCount),
      TextCellValue('${summary.totalPatientsRegistered > 0 ? ((summary.unassignedTreatmentLevelCount / summary.totalPatientsRegistered) * 100).toStringAsFixed(1) : "0.0"}% of registered'),
    ]);
    summarySheet.appendRow([TextCellValue('')]);

    // POP Staging Matrix
    summarySheet.appendRow([TextCellValue('PELVIC ORGAN PROLAPSE (POP) STAGING MATRIX')]);
    summarySheet.appendRow([
      TextCellValue('Compartment / Anatomical Site'),
      TextCellValue('Stage 0'),
      TextCellValue('Stage 1'),
      TextCellValue('Stage 2'),
      TextCellValue('Stage 3'),
      TextCellValue('Stage 4'),
    ]);
    summarySheet.appendRow([
      TextCellValue('Anterior Compartment (Cystocele)'),
      IntCellValue(summary.anteriorStages[0] ?? 0),
      IntCellValue(summary.anteriorStages[1] ?? 0),
      IntCellValue(summary.anteriorStages[2] ?? 0),
      IntCellValue(summary.anteriorStages[3] ?? 0),
      TextCellValue('N/A'),
    ]);
    summarySheet.appendRow([
      TextCellValue('Apical Compartment (Uterine/Apex Prolapse)'),
      IntCellValue(summary.middleStages[0] ?? 0),
      IntCellValue(summary.middleStages[1] ?? 0),
      IntCellValue(summary.middleStages[2] ?? 0),
      IntCellValue(summary.middleStages[3] ?? 0),
      IntCellValue(summary.middleStages[4] ?? 0),
    ]);
    summarySheet.appendRow([
      TextCellValue('Posterior Compartment (Rectocele)'),
      IntCellValue(summary.posteriorStages[0] ?? 0),
      IntCellValue(summary.posteriorStages[1] ?? 0),
      IntCellValue(summary.posteriorStages[2] ?? 0),
      IntCellValue(summary.posteriorStages[3] ?? 0),
      TextCellValue('N/A'),
    ]);
    summarySheet.appendRow([
      TextCellValue('Overall Highest POP Stage (पाठेघर खस्ने अवस्था)'),
      IntCellValue(summary.highestPopStages[0] ?? 0),
      IntCellValue(summary.highestPopStages[1] ?? 0),
      IntCellValue(summary.highestPopStages[2] ?? 0),
      IntCellValue(summary.highestPopStages[3] ?? 0),
      IntCellValue(summary.highestPopStages[4] ?? 0),
    ]);
    summarySheet.appendRow([TextCellValue('')]);

    // Demographics
    summarySheet.appendRow([TextCellValue('DEMOGRAPHIC AGE DISTRIBUTION')]);
    summarySheet.appendRow([
      TextCellValue('Age Bucket'),
      TextCellValue('Patient Count'),
      TextCellValue('Percentage'),
    ]);
    for (final e in summary.ageGroups.entries) {
      final pct = summary.totalPatientsRegistered > 0
          ? double.parse(((e.value / summary.totalPatientsRegistered) * 100).toStringAsFixed(1))
          : 0.0;
      summarySheet.appendRow([
        _safeText(e.key),
        IntCellValue(e.value),
        DoubleCellValue(pct),
      ]);
    }
    summarySheet.appendRow([TextCellValue('')]);

    // District Breakdown
    summarySheet.appendRow([TextCellValue('DISTRICT-WISE DISTRIBUTION (जिल्लागत विवरण)')]);
    summarySheet.appendRow([
      TextCellValue('District Name'),
      TextCellValue('Patient Count'),
      TextCellValue('Percentage'),
    ]);
    final sortedDistricts = summary.districtCounts.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    for (final e in sortedDistricts) {
      final pct = summary.totalPatientsRegistered > 0
          ? double.parse(((e.value / summary.totalPatientsRegistered) * 100).toStringAsFixed(1))
          : 0.0;
      summarySheet.appendRow([
        _safeText(e.key),
        IntCellValue(e.value),
        DoubleCellValue(pct),
      ]);
    }
    summarySheet.appendRow([TextCellValue('')]);

    // Consultation Distribution
    summarySheet.appendRow([TextCellValue('CONSULTATION DISTRIBUTION (परामर्श)')]);
    summarySheet.appendRow([
      TextCellValue('Consultation'),
      TextCellValue('Patient Count'),
      TextCellValue('Percentage'),
    ]);
    final fullCheckPct = summary.totalPatientsRegistered > 0
        ? double.parse(((summary.fullCheckUpCount / summary.totalPatientsRegistered) * 100).toStringAsFixed(1))
        : 0.0;
    final councilPct = summary.totalPatientsRegistered > 0
        ? double.parse(((summary.councilLevelCount / summary.totalPatientsRegistered) * 100).toStringAsFixed(1))
        : 0.0;
    final unassignedPct = summary.totalPatientsRegistered > 0
        ? double.parse(((summary.unassignedTreatmentLevelCount / summary.totalPatientsRegistered) * 100).toStringAsFixed(1))
        : 0.0;
    summarySheet.appendRow([
      TextCellValue('Gynocheckup (गाइनो जाँच)'),
      IntCellValue(summary.fullCheckUpCount),
      DoubleCellValue(fullCheckPct),
    ]);
    summarySheet.appendRow([
      TextCellValue('Counseling (काउन्सिलिङ)'),
      IntCellValue(summary.councilLevelCount),
      DoubleCellValue(councilPct),
    ]);
    summarySheet.appendRow([
      TextCellValue('Unassigned (नतोकिएको)'),
      IntCellValue(summary.unassignedTreatmentLevelCount),
      DoubleCellValue(unassignedPct),
    ]);
    summarySheet.appendRow([TextCellValue('')]);

    // 2. Sheet: Patient_Register
    final registerSheet = excel['Patient_Register'];
    registerSheet.appendRow([
      TextCellValue('Patient ID'),
      TextCellValue('First Name'),
      TextCellValue('Surname'),
      TextCellValue('Camp Code'),
      TextCellValue('Age'),
      TextCellValue('Marital Status'),
      TextCellValue('Marital Age'),
      TextCellValue('Mobile Phone'),
      TextCellValue('Province'),
      TextCellValue('District'),
      TextCellValue('Municipality'),
      TextCellValue('Ward'),
      TextCellValue('Relation Type'),
      TextCellValue('Relative / Guardian'),
      TextCellValue('Contact Person'),
      TextCellValue('Contact Mobile'),
      TextCellValue('Consent: Treatment'),
      TextCellValue('Consent: Store Info'),
      TextCellValue('Reasons for Visit (Page 1)'),
      TextCellValue('Clinical Complaints (Station 1)'),
      TextCellValue('Consultation (परामर्श)'),
      TextCellValue('Deliveries (P)'),
      TextCellValue('Living Children (L)'),
      TextCellValue('Abortions (A)'),
      TextCellValue('Uterus Inside'),
      TextCellValue('Pelvic Floor Tone'),
      TextCellValue('Vulva Remarks'),
      TextCellValue('Vagina Remarks'),
      TextCellValue('Cervix Remarks'),
      TextCellValue('Uterus Remarks'),
      TextCellValue('POP Anterior'),
      TextCellValue('POP Middle'),
      TextCellValue('POP Posterior'),
      TextCellValue('Highest POP Stage'),
      TextCellValue('Blood Pressure (mmHg)'),
      TextCellValue('Pulse (bpm)'),
      TextCellValue('SpO2 (%)'),
      TextCellValue('Blood Glucose (mg/dL)'),
      TextCellValue('Urine Test'),
      TextCellValue('Pregnancy Test (UPT)'),
      TextCellValue('ECG'),
      TextCellValue('Diagnoses List'),
      TextCellValue('Specialized Counseling'),
      TextCellValue('Prescribed Medications'),
      TextCellValue('Pessary Fitted'),
      TextCellValue('Surgical Referral'),
      TextCellValue('Surgery Done'),
      TextCellValue('Surgery Type'),
      TextCellValue('Follow-Up Needed'),
      TextCellValue('Follow-up Destination'),
      TextCellValue('Clinical / Outtake Notes'),
      TextCellValue('Examining Doctor'),
      TextCellValue('Attending Nurse'),
      TextCellValue('Intake Date (AD)'),
      TextCellValue('Intake Date (BS)'),
    ]);

    // Build latest initial-visit lookup by patientId / UUID (excluding follow-up visits)
    final visitByPatientId = <String, ClinicalVisitModel>{};
    for (final v in summary.visits) {
      if (v.isFollowUp) continue;
      final key = v.patientId.trim().toLowerCase();
      final prev = visitByPatientId[key];
      if (prev == null || !v.visitDate.isBefore(prev.visitDate)) {
        visitByPatientId[key] = v;
        visitByPatientId[v.patientId] = v;
      }
    }

    for (final p in summary.patients) {
      final v = visitByPatientId[p.patientId] ??
          visitByPatientId[p.patientId.trim().toLowerCase()] ??
          (p.id.trim().isNotEmpty ? visitByPatientId[p.id.trim().toLowerCase()] : null);
      final docName = (v?.attendingDoctorNames.where((d) => d.trim().isNotEmpty).length ?? 0) > 1
          ? v!.attendingDoctorNames.where((d) => d.trim().isNotEmpty).join(', ')
          : ((v?.primaryDoctorName != null && v!.primaryDoctorName!.trim().isNotEmpty)
              ? v.primaryDoctorName!.trim()
              : (v?.attendingDoctorNames.any((d) => d.trim().isNotEmpty) == true
                  ? v!.attendingDoctorNames.where((d) => d.trim().isNotEmpty).first
                  : (p.primaryDoctorName != null && p.primaryDoctorName!.trim().isNotEmpty
                      ? p.primaryDoctorName!.trim()
                      : 'None')));

      final nurseName = (v?.attendingNurseNames.where((n) => n.trim().isNotEmpty).length ?? 0) > 1
          ? v!.attendingNurseNames
              .where((n) => n.trim().isNotEmpty)
              .map((n) => NurseProfile.stripPrefixes(n).trim())
              .where((n) => n.isNotEmpty)
              .join(', ')
          : ((v?.primaryNurseName != null && v!.primaryNurseName!.trim().isNotEmpty)
              ? NurseProfile.stripPrefixes(v.primaryNurseName!).trim()
              : (v?.attendingNurseNames.any((n) => n.trim().isNotEmpty) == true
                  ? NurseProfile.stripPrefixes(v!.attendingNurseNames.first).trim()
                  : (p.primaryNurseName != null && p.primaryNurseName!.trim().isNotEmpty
                      ? NurseProfile.stripPrefixes(p.primaryNurseName!).trim()
                      : (p.attendingNurseNames.any((n) => n.trim().isNotEmpty) == true
                          ? p.attendingNurseNames
                              .where((n) => n.trim().isNotEmpty)
                              .map((n) => NurseProfile.stripPrefixes(n).trim())
                              .where((n) => n.isNotEmpty)
                              .join(', ')
                          : 'None'))));
      final finalNurseName = nurseName.isNotEmpty ? nurseName : 'None';

      final campCode = p.campCode.isNotEmpty
          ? p.campCode
          : (p.patientId.split('-').length >= 2 ? p.patientId.split('-')[1] : summary.campCode);

      final rawMeds = v != null
          ? v.uniqueAllMedications
          : ClinicalConstants.combineUniqueMedications(
              p.medications,
              p.customMedication,
            );
      final allMeds = rawMeds.where((m) {
        final low = m.trim().toLowerCase();
        return low.isNotEmpty &&
            !ReportAggregationService.isDosageInstruction(m) &&
            low != 'ring pessary' &&
            low != 'pessary';
      }).toList();
      final medsStr = allMeds.isNotEmpty ? allMeds.join(', ') : 'None';

      final effPessaryType = (v?.pessaryType?.trim().isNotEmpty == true)
          ? v!.pessaryType!.trim()
          : (p.pessaryType?.trim() ?? '');
      final effPessarySize = (v?.pessarySize?.trim().isNotEmpty == true)
          ? v!.formattedPessarySize
          : (p.pessarySize?.trim() ?? '');
      final hasPessaryType = effPessaryType.isNotEmpty;
      final hasPessarySize = effPessarySize.isNotEmpty;
      final pessaryStr = (hasPessaryType || hasPessarySize)
          ? () {
              final effectiveType = hasPessaryType ? effPessaryType : 'Ring';
              return hasPessarySize ? '$effectiveType ($effPessarySize)' : effectiveType;
            }()
          : 'None';

      final cleanedReasons = p.reasonsForVisit
          .map((r) => r.replaceAll('_', ' ').replaceAll(RegExp(r'\s+'), ' ').trim())
          .where((r) => r.isNotEmpty)
          .toList();
      final reasonsStr = cleanedReasons.isNotEmpty ? cleanedReasons.join(', ') : 'None';
      final station1ComplaintsStr = _extractStation1Complaints(v);

      final rawTLevel = (v?.treatmentLevel?.trim().isNotEmpty == true)
          ? v!.treatmentLevel!.trim()
          : (p.treatmentLevel?.trim() ?? '');
      final treatmentLevelLabel = (rawTLevel == 'gyno_checkup' || rawTLevel == 'full_check_up')
          ? 'Gynocheckup (गाइनो जाँच)'
          : ((rawTLevel == 'counseling' || rawTLevel == 'council_level')
              ? 'Counseling (काउन्सिलिङ)'
              : (rawTLevel.isNotEmpty ? rawTLevel : 'Unassigned'));

      final bpStr = (v?.systolicBp != null || v?.diastolicBp != null)
          ? '${v?.systolicBp ?? "—"}/${v?.diastolicBp ?? "—"}'
          : 'N/A';

      final diagList = (v != null && v.diagnoses.isNotEmpty)
          ? v.diagnoses.where((d) => d.trim().isNotEmpty).toList()
          : p.diagnoses.where((d) => d.trim().isNotEmpty).toList();
      final counselingList = v?.counseling.where((c) => c.trim().isNotEmpty).toList() ?? const <String>[];
      final normSurgRef = ClinicalConstants.normalizeSurgicalReferral(
        v?.surgicalReferral?.trim().isNotEmpty == true ? v!.surgicalReferral : p.surgicalReferral,
      );
      final surgRefStr = normSurgRef ?? 'None';
      final followUpDestStr = (v?.followUpDestination?.trim().isNotEmpty == true)
          ? v!.followUpDestination!.trim()
          : 'None';
      final rawWard = p.ward.trim();
      final wardInt = int.tryParse(rawWard);
      final validWard = (wardInt != null && wardInt > 0)
          ? wardInt.toString().padLeft(2, '0')
          : (rawWard != '0' && rawWard != '00' ? rawWard : '');
      final effHighestPop = v?.highestPopStage ?? p.highestPopStage;
      final notesStr = (v?.outtakeNotes?.trim().isNotEmpty == true)
          ? v!.outtakeNotes!.trim()
          : ((v?.followUpNotes?.trim().isNotEmpty == true) ? v!.followUpNotes!.trim() : '');

      registerSheet.appendRow([
        _safeText(p.patientId),
        _safeText(p.firstName),
        _safeText(p.surname),
        _safeText(campCode),
        p.age > 0 ? IntCellValue(p.age) : TextCellValue('N/A'),
        _safeText(p.maritalStatus.trim().isNotEmpty ? p.maritalStatus : 'Unspecified'),
        p.maritalAge != null && p.maritalAge! > 0 ? IntCellValue(p.maritalAge!) : TextCellValue('N/A'),
        _safeText(p.mobile),
        _safeText(p.province),
        _safeText(p.district),
        _safeText(p.municipality),
        _safeText(validWard),
        _safeText(p.relationshipType ?? ''),
        _safeText(p.spouseOrFatherName ?? ''),
        _safeText(p.contactPerson ?? ''),
        _safeText(p.contactMobile ?? ''),
        TextCellValue(p.consentTreatment ? 'Yes' : 'No'),
        TextCellValue(p.consentStoreMedicalInfo ? 'Yes' : 'No'),
        _safeText(reasonsStr),
        _safeText(station1ComplaintsStr),
        _safeText(treatmentLevelLabel),
        v?.deliveries != null ? IntCellValue(v!.deliveries!) : TextCellValue('N/A'),
        v?.livingChildren != null ? IntCellValue(v!.livingChildren!) : TextCellValue('N/A'),
        v?.abortions != null ? IntCellValue(v!.abortions!) : TextCellValue('N/A'),
        TextCellValue(v?.uterusInside == null ? 'N/A' : (v!.uterusInside! ? 'Yes' : 'No')),
        _safeText(v?.pelvicFloorTone ?? 'N/A'),
        _safeText(v?.vulvaRemarks ?? ''),
        _safeText(v?.vaginaRemarks ?? ''),
        _safeText(v?.cervixRemarks ?? ''),
        _safeText(v?.uterusRemarks ?? ''),
        v?.popAnteriorStage != null ? IntCellValue(v!.popAnteriorStage!) : TextCellValue('N/A'),
        v?.popMiddleStage != null ? IntCellValue(v!.popMiddleStage!) : TextCellValue('N/A'),
        v?.popPosteriorStage != null ? IntCellValue(v!.popPosteriorStage!) : TextCellValue('N/A'),
        effHighestPop != null ? IntCellValue(effHighestPop) : TextCellValue('N/A'),
        _safeText(bpStr),
        v?.pulse != null ? IntCellValue(v!.pulse!) : TextCellValue('N/A'),
        v?.spo2 != null ? IntCellValue(v!.spo2!) : TextCellValue('N/A'),
        v?.glucose != null ? IntCellValue(v!.glucose!) : TextCellValue('N/A'),
        _safeText(v?.urineTest?.trim().isNotEmpty == true ? v!.urineTest! : 'N/A'),
        _safeText(v?.pregnancyTest?.trim().isNotEmpty == true ? v!.pregnancyTest! : 'N/A'),
        _safeText(v?.ecgNotes?.trim().isNotEmpty == true ? v!.ecgNotes! : 'Not Recorded'),
        _safeText(diagList.isNotEmpty ? diagList.join(', ') : 'None'),
        _safeText(counselingList.isNotEmpty ? counselingList.join(', ') : 'None'),
        _safeText(medsStr),
        _safeText(pessaryStr),
        _safeText(surgRefStr),
        TextCellValue(v == null ? 'N/A' : (v.surgeryDone ? 'Yes' : 'No')),
        _safeText(v?.surgeryDone == true ? (v?.surgeryType ?? 'Yes') : 'None'),
        TextCellValue(v == null ? 'N/A' : (v.followUpNeeded ? 'Yes' : 'No')),
        _safeText(followUpDestStr),
        _safeText(notesStr),
        _safeText(docName),
        _safeText(finalNurseName),
        TextCellValue(dateFormatter.format(p.intakeDate)),
        TextCellValue(NepaliDateHelper.formatBsDate(p.intakeDate)),
      ]);
    }

    // 3. Sheet: Pathology_Prescriptions
    final pathologySheet = excel['Pathology_Prescriptions'];
    pathologySheet.appendRow([
      TextCellValue('GYNECOLOGICAL DIAGNOSES & PATHOLOGY FREQUENCY'),
    ]);
    pathologySheet.appendRow([
      TextCellValue('Condition / Diagnosis'),
      TextCellValue('Case Count'),
      TextCellValue('Prevalence Rate (%)'),
    ]);
    for (final e in summary.diagnosisCounts.entries) {
      final pct = summary.totalVisitsRecorded > 0
          ? double.parse(((e.value / summary.totalVisitsRecorded) * 100).toStringAsFixed(1))
          : 0.0;
      pathologySheet.appendRow([
        _safeText(e.key),
        IntCellValue(e.value),
        DoubleCellValue(pct),
      ]);
    }
    pathologySheet.appendRow([TextCellValue('')]);

    pathologySheet.appendRow([
      TextCellValue('MEDICATION DISPENSING & PHARMACY INVENTORY'),
    ]);
    pathologySheet.appendRow([
      TextCellValue('Medication Name'),
      TextCellValue('Prescriptions Dispensed'),
    ]);
    for (final e in summary.medicationDispensedCounts.entries) {
      pathologySheet.appendRow([
        _safeText(e.key),
        IntCellValue(e.value),
      ]);
    }
    pathologySheet.appendRow([TextCellValue('')]);

    pathologySheet.appendRow([
      TextCellValue('SURGICAL REFERRAL DESTINATIONS'),
    ]);
    pathologySheet.appendRow([
      TextCellValue('Hospital / Destination'),
      TextCellValue('Referral Count'),
    ]);
    for (final e in summary.surgicalReferralCounts.entries) {
      pathologySheet.appendRow([
        _safeText(e.key),
        IntCellValue(e.value),
      ]);
    }

    // Delete default Sheet1 if exists
    if (excel.sheets.containsKey('Sheet1')) {
      excel.delete('Sheet1');
    }

    final bytes = excel.encode();
    return bytes ?? <int>[];
  }
}
