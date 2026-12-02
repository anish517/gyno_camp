import '../../core/constants/clinical_constants.dart';
import '../../models/camp_model.dart';
import '../../models/camp_report_summary_model.dart';
import '../../models/clinical_visit_model.dart';
import '../../models/patient_model.dart';

class ReportAggregationService {
  static final RegExp _dosageInstructionPattern = RegExp(
    r'^\d*\s*(tab|tabs|tablet|tablets|cap|caps|capsule|capsules|pill|pills|drop|drops|puff|puffs|tsp|tbsp|sachet|amp|ampoule)?\s*(daily|once daily|twice daily|od|bd|bid|tds|tid|qid|hs|sos|prn|stat|po|per day|times a day|a day)$',
    caseSensitive: false,
  );

  static bool isDosageInstruction(String s) {
    final trimmed = s.trim();
    if (trimmed.isEmpty) return true;
    return _dosageInstructionPattern.hasMatch(trimmed);
  }

  static bool isUrineTestPositive(String? raw) {
    final s = (raw ?? '').trim().toLowerCase();
    if (s.isEmpty) return false;
    if (s == 'normal' || s == 'neg' || s == 'negative' || s == 'nil' || s == 'nad' || s == 'n/a' || s == 'not done' || s == 'not_done') {
      return false;
    }
    if (s.contains('+') || s == 'pos' || s == 'positive' || s.startsWith('pos') || s.contains('abnormal')) {
      return true;
    }
    // Reject explicitly negated multi-word lab remarks (e.g. "Protein: Nil", "Sugar negative", "No pus cells")
    if (RegExp(r'\b(nil|neg|negative|absent|none|normal|nad)\b').hasMatch(s) ||
        RegExp(r'\bno\s+\w+').hasMatch(s)) {
      return false;
    }
    return s.contains('protein') ||
        s.contains('glucose') ||
        s.contains('sugar') ||
        s.contains('blood') ||
        s.contains('leuk') ||
        s.contains('nitrite') ||
        s.contains('pus');
  }

  static bool isPregnancyTestPositive(String? raw) {
    final s = (raw ?? '').trim().toLowerCase();
    if (s.isEmpty) return false;
    if (s == 'neg' || s == 'negative' || s == 'not_done' || s == 'not done' || s == 'n/a') {
      return false;
    }
    return s == 'pos' || s == 'positive' || s.startsWith('pos') || s == '+';
  }

  static String _normalizeWardDisplay(String raw) {
    final clean = raw
        .trim()
        .replaceFirst(RegExp(r'^ward\s*(?:no\.?\s*)?', caseSensitive: false), '')
        .trim();
    if (clean.isEmpty) return '';
    final parsed = int.tryParse(clean);
    if (parsed != null && parsed > 0 && parsed < 10) {
      return parsed.toString().padLeft(2, '0');
    }
    return parsed != null ? parsed.toString() : clean;
  }

  static String _formatPessaryTypeDisplay(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return 'Ring';
    final lower = trimmed.toLowerCase();
    if (lower == 'ring') return 'Ring';
    if (lower == 'ring with support') return 'Ring with support';
    if (lower == 'ring with knob') return 'Ring with knob';
    return '${trimmed[0].toUpperCase()}${trimmed.substring(1)}';
  }

  CampReportSummaryModel aggregate({
    CampModel? camp,
    required List<PatientModel> patients,
    required List<ClinicalVisitModel> visits,
    String generatedBy = 'Data Analyst',
    Map<String, String> appliedFilters = const {},
  }) {
    final now = DateTime.now();

    void incrementNormalized(
      Map<String, int> counts,
      Map<String, String> displayByKey,
      String displayLabel, {
      String? canonicalKey,
    }) {
      final clean = displayLabel.trim();
      if (clean.isEmpty) return;
      final key = (canonicalKey ?? clean).trim().toLowerCase();
      if (key.isEmpty) return;
      final canonicalDisplay = displayByKey.putIfAbsent(key, () => clean);
      counts[canonicalDisplay] = (counts[canonicalDisplay] ?? 0) + 1;
    }

    // 1. Demographics
    final ageGroups = <String, int>{'<20': 0, '20-35': 0, '36-50': 0, '51-65': 0, '>65': 0};
    int unspecifiedAgeCount = 0;
    final maritalStatusCounts = <String, int>{};
    final wardCounts = <String, int>{};
    final districtCounts = <String, int>{};
    final districtKeyMap = <String, String>{};

    DateTime? minIntakeDate;
    DateTime? maxIntakeDate;

    for (final p in patients) {
      if (minIntakeDate == null || p.intakeDate.isBefore(minIntakeDate)) {
        minIntakeDate = p.intakeDate;
      }
      if (maxIntakeDate == null || p.intakeDate.isAfter(maxIntakeDate)) {
        maxIntakeDate = p.intakeDate;
      }

      // Age group (guard against blank/unrecorded OCR age == 0 polluting '<20')
      if (p.age <= 0) {
        unspecifiedAgeCount++;
      } else if (p.age < 20) {
        ageGroups['<20'] = (ageGroups['<20'] ?? 0) + 1;
      } else if (p.age <= 35) {
        ageGroups['20-35'] = (ageGroups['20-35'] ?? 0) + 1;
      } else if (p.age <= 50) {
        ageGroups['36-50'] = (ageGroups['36-50'] ?? 0) + 1;
      } else if (p.age <= 65) {
        ageGroups['51-65'] = (ageGroups['51-65'] ?? 0) + 1;
      } else {
        ageGroups['>65'] = (ageGroups['>65'] ?? 0) + 1;
      }

      // Marital status (canonicalized lowercase, blank -> 'unspecified')
      final normMarital = ClinicalConstants.normalizeMaritalStatus(p.maritalStatus);
      final cleanMStatus = normMarital.isEmpty ? 'unspecified' : normMarital;
      maritalStatusCounts[cleanMStatus] = (maritalStatusCounts[cleanMStatus] ?? 0) + 1;

      // Ward (normalized 01..09 / numeric)
      final ward = _normalizeWardDisplay(p.ward);
      if (ward.isNotEmpty) {
        wardCounts[ward] = (wardCounts[ward] ?? 0) + 1;
      }

      // District (case-insensitive dedup)
      final district = p.district.trim();
      if (district.isNotEmpty) {
        incrementNormalized(districtCounts, districtKeyMap, district);
      } else {
        incrementNormalized(districtCounts, districtKeyMap, 'Unspecified');
      }
    }

    // 2. POP Staging & Clinical Visits
    final anteriorStages = {0: 0, 1: 0, 2: 0, 3: 0};
    final middleStages = {0: 0, 1: 0, 2: 0, 3: 0, 4: 0};
    final posteriorStages = {0: 0, 1: 0, 2: 0, 3: 0};
    final highestPopStages = {0: 0, 1: 0, 2: 0, 3: 0, 4: 0};
    int significantPopCount = 0;

    final diagnosisCounts = <String, int>{};
    final diagnosisKeyMap = <String, String>{};
    int hypertensionCount = 0;
    int hyperglycemiaCount = 0;
    int urinePositiveCount = 0;
    int pregnancyPositiveCount = 0;

    final pessaryCounts = <String, int>{};
    final pessaryKeyMap = <String, String>{};
    int totalPessaries = 0;
    int pelvicCounseling = 0;
    final surgicalReferrals = <String, int>{};
    final surgicalRefKeyMap = <String, String>{};
    final followUpDestinations = <String, int>{};
    final followUpDestKeyMap = <String, String>{};
    final medicationDispensed = <String, int>{};
    final medicationKeyMap = <String, String>{};
    int totalPrescriptions = 0;

    // Map patient UUIDs and lowercase patientIds to canonical patient key so
    // patients with multiple visits (Initial + Follow-Up) are not double-counted
    // in patient-level prevalence distributions.
    final uuidToCanonicalKey = <String, String>{};
    for (final p in patients) {
      final canon = p.patientId.trim().toLowerCase();
      uuidToCanonicalKey[canon] = canon;
      if (p.id.trim().isNotEmpty) {
        uuidToCanonicalKey[p.id.trim().toLowerCase()] = canon;
      }
    }

    final latestVisitPerPatient = <String, ClinicalVisitModel>{};
    for (final v in visits) {
      // Strictly aggregate Initial Clinical Intake visits so Follow-Up visits
      // remain independent and never overwrite primary camp screening KPIs.
      if (v.isFollowUp) continue;
      final rawKey = v.patientId.trim().toLowerCase();
      // Exclude orphan visits only when a non-empty patient roster is supplied
      if (patients.isNotEmpty && !uuidToCanonicalKey.containsKey(rawKey)) {
        continue;
      }
      final canonKey = uuidToCanonicalKey[rawKey] ?? (rawKey.isNotEmpty ? rawKey : v.id);
      final prev = latestVisitPerPatient[canonKey];
      if (prev == null || !v.visitDate.isBefore(prev.visitDate)) {
        latestVisitPerPatient[canonKey] = v;
      }
    }

    final deduplicatedVisits = latestVisitPerPatient.values.toList();

    for (final v in deduplicatedVisits) {
      // Anterior
      if (v.popAnteriorStage != null) {
        final ant = v.popAnteriorStage!.clamp(0, 3);
        anteriorStages[ant] = (anteriorStages[ant] ?? 0) + 1;
      }

      // Middle
      if (v.popMiddleStage != null) {
        final mid = v.popMiddleStage!.clamp(0, 4);
        middleStages[mid] = (middleStages[mid] ?? 0) + 1;
      }

      // Posterior
      if (v.popPosteriorStage != null) {
        final pos = v.popPosteriorStage!.clamp(0, 3);
        posteriorStages[pos] = (posteriorStages[pos] ?? 0) + 1;
      }

      // Highest
      if (v.highestPopStage != null) {
        final highest = v.highestPopStage!.clamp(0, 4);
        highestPopStages[highest] = (highestPopStages[highest] ?? 0) + 1;

        if (highest >= 2) {
          significantPopCount++;
        }
      }

      // Diagnoses (case-insensitive dedup)
      for (final d in v.diagnoses) {
        final cleanD = d.trim();
        if (cleanD.isNotEmpty) {
          incrementNormalized(diagnosisCounts, diagnosisKeyMap, cleanD);
        }
      }

      // Vitals & Lab Alerts
      final isHyperBp = (v.systolicBp != null && v.systolicBp! >= 140) ||
          (v.diastolicBp != null && v.diastolicBp! >= 90);
      if (isHyperBp) hypertensionCount++;

      if (v.glucose != null &&
          v.glucose! >= ClinicalConstants.hyperglycemiaScreeningThreshold) {
        hyperglycemiaCount++;
      }
      if (isUrineTestPositive(v.urineTest)) urinePositiveCount++;
      if (isPregnancyTestPositive(v.pregnancyTest)) pregnancyPositiveCount++;

      // Pessaries (count when either ring type OR size is recorded, normalizing 'ring' -> 'Ring')
      final hasPessaryType = v.pessaryType != null && v.pessaryType!.trim().isNotEmpty;
      final hasPessarySize = v.pessarySize != null && v.pessarySize!.trim().isNotEmpty;
      if (hasPessaryType || hasPessarySize) {
        final effectiveType = _formatPessaryTypeDisplay(hasPessaryType ? v.pessaryType! : 'Ring');
        final label = hasPessarySize
            ? '$effectiveType (${v.formattedPessarySize})'
            : effectiveType;
        incrementNormalized(pessaryCounts, pessaryKeyMap, label);
        totalPessaries++;
      }

      // Counseling
      if (v.counseling.isNotEmpty) {
        pelvicCounseling++;
      }

      // Surgical referrals (reject 'none'/'null'/'n/a' and dedup case-insensitively)
      if (v.surgicalReferral != null && v.surgicalReferral!.trim().isNotEmpty) {
        final rawHosp = v.surgicalReferral!.trim();
        final lowHosp = rawHosp.toLowerCase();
        if (lowHosp != 'none' && lowHosp != 'null' && lowHosp != 'n/a' && lowHosp != 'nil' && lowHosp != '-') {
          incrementNormalized(surgicalReferrals, surgicalRefKeyMap, rawHosp);
        }
      }

      // Follow-up destinations (exclude 'No follow up needed' / 'none' / 'n/a')
      if (v.followUpDestination != null && v.followUpDestination!.trim().isNotEmpty) {
        final rawDest = v.followUpDestination!.trim();
        final destLow = ClinicalConstants.stripParentheses(rawDest).toLowerCase();
        final isNoFollowUp = destLow.isEmpty ||
            destLow == 'none' ||
            destLow == 'n/a' ||
            destLow == 'nil' ||
            destLow.contains('no follow');
        if (!isNoFollowUp) {
          incrementNormalized(followUpDestinations, followUpDestKeyMap, rawDest);
        }
      }

      // Medications (deduplicated, excluding dosage instructions and non-drug 'Ring Pessary')
      for (final cleanMed in v.uniqueAllMedications) {
        final medLow = cleanMed.trim().toLowerCase();
        if (!isDosageInstruction(cleanMed) && medLow != 'ring pessary' && medLow != 'pessary') {
          incrementNormalized(medicationDispensed, medicationKeyMap, cleanMed);
          totalPrescriptions++;
        }
      }
    }

    if (unspecifiedAgeCount > 0) {
      ageGroups['Unspecified'] = unspecifiedAgeCount;
    }

    final totalVisits = deduplicatedVisits.length;
    final stagedPopCount = highestPopStages.values.fold<int>(0, (sum, count) => sum + count);
    final significantPopPct = stagedPopCount > 0
        ? double.parse(((significantPopCount / stagedPopCount) * 100).toStringAsFixed(1))
        : 0.0;

    // Sort diagnoses by frequency descending
    final sortedDiagnoses = Map.fromEntries(
      diagnosisCounts.entries.toList()..sort((a, b) => b.value.compareTo(a.value)),
    );

    // Sort medications by frequency descending
    final sortedMeds = Map.fromEntries(
      medicationDispensed.entries.toList()..sort((a, b) => b.value.compareTo(a.value)),
    );

    int totalSurgical = 0;
    for (final count in surgicalReferrals.values) {
      totalSurgical += count;
    }

    // Level of Treatment Distribution
    int councilLevelCount = 0;
    int fullCheckUpCount = 0;
    int unassignedTreatmentLevelCount = 0;

    for (final p in patients) {
      final v = latestVisitPerPatient[p.patientId.trim().toLowerCase()] ??
          latestVisitPerPatient[p.id.trim().toLowerCase()];
      final level = (v?.treatmentLevel?.trim().isNotEmpty == true)
          ? v!.treatmentLevel!.trim().toLowerCase()
          : (p.treatmentLevel?.trim().toLowerCase() ?? '');
      if (level == 'counseling' || level == 'council_level') {
        councilLevelCount++;
      } else if (level == 'gyno_checkup' || level == 'full_check_up') {
        fullCheckUpCount++;
      } else {
        unassignedTreatmentLevelCount++;
      }
    }

    return CampReportSummaryModel(
      campId: camp?.id ?? 'all',
      campCode: camp?.campCode ?? 'ALL',
      campName: camp?.name ?? 'Comprehensive Health Camp Summary',
      district: camp?.district ?? 'Multiple Districts',
      municipality: camp?.municipality ?? 'Rural Health Clinics',
      venue: camp?.venue ?? 'Various Camp Centers',
      startDate: camp?.startDate ?? minIntakeDate ?? now,
      endDate: camp?.endDate ?? maxIntakeDate ?? now,
      generatedAt: now,
      generatedBy: generatedBy,
      totalPatientsRegistered: patients.length,
      totalVisitsRecorded: totalVisits,
      ageGroups: ageGroups,
      maritalStatusCounts: maritalStatusCounts,
      wardCounts: wardCounts,
      districtCounts: districtCounts,
      anteriorStages: anteriorStages,
      middleStages: middleStages,
      posteriorStages: posteriorStages,
      highestPopStages: highestPopStages,
      significantPopCount: significantPopCount,
      significantPopPercentage: significantPopPct,
      diagnosisCounts: sortedDiagnoses,
      hypertensionCount: hypertensionCount,
      hyperglycemiaCount: hyperglycemiaCount,
      urinePositiveCount: urinePositiveCount,
      pregnancyPositiveCount: pregnancyPositiveCount,
      pessaryCounts: pessaryCounts,
      totalPessariesInserted: totalPessaries,
      pelvicFloorCounselingCount: pelvicCounseling,
      surgicalReferralCounts: surgicalReferrals,
      totalSurgicalReferrals: totalSurgical,
      followUpDestinationCounts: followUpDestinations,
      medicationDispensedCounts: sortedMeds,
      totalPrescriptionsCount: totalPrescriptions,
      councilLevelCount: councilLevelCount,
      fullCheckUpCount: fullCheckUpCount,
      unassignedTreatmentLevelCount: unassignedTreatmentLevelCount,
      patients: patients,
      visits: visits,
      appliedFilters: appliedFilters,
    );
  }
}
