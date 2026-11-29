import 'package:excel/excel.dart';
import 'package:intl/intl.dart';
import '../../models/camp_report_summary_model.dart';
import '../../models/clinical_visit_model.dart';
import '../../models/nurse_profile.dart';

class ExcelReportService {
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
      TextCellValue(summary.campName),
      TextCellValue('Camp Code:'),
      TextCellValue(summary.campCode),
    ]);
    summarySheet.appendRow([
      TextCellValue('Venue:'),
      TextCellValue(summary.venue),
      TextCellValue('District:'),
      TextCellValue(summary.district),
      TextCellValue('Municipality:'),
      TextCellValue(summary.municipality),
    ]);
    summarySheet.appendRow([
      TextCellValue('Start Date:'),
      TextCellValue(dateFormatter.format(summary.startDate)),
      TextCellValue('End Date:'),
      TextCellValue(dateFormatter.format(summary.endDate)),
      TextCellValue('Generated At:'),
      TextCellValue(timeFormatter.format(summary.generatedAt)),
    ]);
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
      TextCellValue('${summary.significantPopPercentage}% of examined'),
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
        TextCellValue(e.key),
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
        TextCellValue(e.key),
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
      TextCellValue('Mobile Phone'),
      TextCellValue('Ward / Municipality'),
      TextCellValue('Marital Status'),
      TextCellValue('Relative / Guardian'),
      TextCellValue('Complaints / Reasons for Visit'),
      TextCellValue('Consultation (परामर्श)'),
      TextCellValue('Highest POP Stage'),
      TextCellValue('Diagnoses List'),
      TextCellValue('Prescribed Medications'),
      TextCellValue('Pessary Fitted'),
      TextCellValue('Surgical Referral'),
      TextCellValue('Follow-up Destination'),
      TextCellValue('Examining Doctor'),
      TextCellValue('Attending Nurse'),
      TextCellValue('Intake Date'),
    ]);

    // Build initial-visit lookup by patientId / UUID (excluding follow-up visits)
    final visitByPatientId = <String, ClinicalVisitModel>{};
    for (final v in summary.visits) {
      if (v.isFollowUp) continue;
      visitByPatientId[v.patientId] = v;
      visitByPatientId[v.patientId.trim().toLowerCase()] = v;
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

      final allMeds = v != null ? v.uniqueAllMedications : const <String>[];
      final medsStr = allMeds.isNotEmpty ? allMeds.join(', ') : 'None';

      final hasPessaryType = v?.pessaryType != null && v!.pessaryType!.trim().isNotEmpty;
      final hasPessarySize = v?.pessarySize != null && v!.pessarySize!.trim().isNotEmpty;
      final pessaryStr = (v != null && (hasPessaryType || hasPessarySize))
          ? () {
              final effectiveType = hasPessaryType ? v.pessaryType!.trim() : 'Ring';
              return hasPessarySize ? '$effectiveType (${v.formattedPessarySize})' : effectiveType;
            }()
          : 'None';

      final complaintsStr = p.reasonsForVisit.isNotEmpty ? p.reasonsForVisit.join(', ') : 'None';

      final rawTLevel = (v?.treatmentLevel?.trim().isNotEmpty == true)
          ? v!.treatmentLevel!.trim()
          : (p.treatmentLevel?.trim() ?? '');
      final treatmentLevelLabel = (rawTLevel == 'gyno_checkup' || rawTLevel == 'full_check_up')
          ? 'Gynocheckup (गाइनो जाँच)'
          : ((rawTLevel == 'counseling' || rawTLevel == 'council_level')
              ? 'Counseling (काउन्सिलिङ)'
              : (rawTLevel.isNotEmpty ? rawTLevel : 'Unassigned'));

      registerSheet.appendRow([
        TextCellValue(p.patientId),
        TextCellValue(p.firstName),
        TextCellValue(p.surname),
        TextCellValue(campCode),
        p.age > 0 ? IntCellValue(p.age) : TextCellValue('N/A'),
        TextCellValue(p.mobile),
        TextCellValue(p.ward.isNotEmpty ? 'Ward ${p.ward}' : (p.municipality.isNotEmpty ? p.municipality : '')),
        TextCellValue(p.maritalStatus.trim().isNotEmpty ? p.maritalStatus : 'Unspecified'),
        TextCellValue(p.spouseOrFatherName ?? ''),
        TextCellValue(complaintsStr),
        TextCellValue(treatmentLevelLabel),
        v?.highestPopStage != null ? IntCellValue(v!.highestPopStage!) : TextCellValue('N/A'),
        TextCellValue(v?.diagnoses.join(', ') ?? 'None'),
        TextCellValue(medsStr),
        TextCellValue(pessaryStr),
        TextCellValue(v?.surgicalReferral ?? 'None'),
        TextCellValue(v?.followUpDestination ?? 'None'),
        TextCellValue(docName),
        TextCellValue(finalNurseName),
        TextCellValue(dateFormatter.format(p.intakeDate)),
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
        TextCellValue(e.key),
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
        TextCellValue(e.key),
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
        TextCellValue(e.key),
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
