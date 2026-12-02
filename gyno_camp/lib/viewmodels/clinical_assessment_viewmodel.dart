import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/constants/clinical_constants.dart';
import '../core/services/clinical_validation_service.dart';
import '../models/clinical_visit_model.dart';
import '../models/doctor_profile.dart';
import '../models/nurse_profile.dart';
import '../repositories/patient_repository.dart';
import 'patient_registration_viewmodel.dart';

class ClinicalAssessmentState {
  final int currentStationIndex; // 0 to 5

  // Station 1: Obstetric History
  final int? deliveries;
  final int? livingChildren;
  final int? abortions;
  final Map<String, dynamic> complaints;

  // Station 2: Exam & POP
  final bool? uterusInside;
  final String? vulvaRemarks;
  final String? vaginaRemarks;
  final String? cervixRemarks;
  final String? uterusRemarks;
  final String? pelvicFloorTone;
  final int? popAnteriorStage;
  final int? popMiddleStage;
  final int? popPosteriorStage;
  final int? highestPopStage;

  // Station 3: Lab & Vitals
  final String? urineTest;
  final String? pregnancyTest;
  final int? systolicBp;
  final int? diastolicBp;
  final int? pulse;
  final int? spo2;
  final int? glucose;
  final String? ecgNotes;

  // Live Validations
  final ValidationResult systolicValidation;
  final ValidationResult diastolicValidation;
  final ValidationResult pulseValidation;
  final ValidationResult spo2Validation;
  final ValidationResult glucoseValidation;
  final ValidationResult obstetricValidation;

  // Station 4: Diagnoses
  final List<String> selectedDiagnoses;

  // Station 5: Treatment & Medication
  final String? treatmentLevel;
  final List<String> selectedCounseling;
  final String? pessaryType;
  final String? pessarySize;
  final String? surgicalReferral;
  final List<String> selectedMedications;
  final String? customMedication;

  // Station 6: Outtake
  final bool followUpNeeded;
  final String? followUpDestination;
  final String? outtakeNotes;
  final bool isFollowUp;
  final String? followUpNotes;
  final bool surgeryDone;
  final String? surgeryType;

  final List<String> attendingDoctorNames;
  final String? primaryDoctorName;
  final List<String> attendingNurseNames;
  final String? primaryNurseName;

  final bool isSaving;
  final String? errorMessage;
  final ClinicalVisitModel? savedVisit;
  final String? existingVisitId;
  final DateTime? visitDate;
  final DateTime? anamnesisDate;
  final DateTime? examDate;
  final DateTime? labTestDate;
  final DateTime? conclusionDate;
  final DateTime? treatmentDate;
  final DateTime? outtakeDate;

  const ClinicalAssessmentState({
    this.currentStationIndex = 0,
    this.visitDate,
    this.anamnesisDate,
    this.examDate,
    this.labTestDate,
    this.conclusionDate,
    this.treatmentDate,
    this.outtakeDate,
    this.deliveries,
    this.livingChildren,
    this.abortions,
    this.complaints = const {},
    this.uterusInside,
    this.vulvaRemarks,
    this.vaginaRemarks,
    this.cervixRemarks,
    this.uterusRemarks,
    this.pelvicFloorTone,
    this.popAnteriorStage,
    this.popMiddleStage,
    this.popPosteriorStage,
    this.highestPopStage,
    this.urineTest,
    this.pregnancyTest,
    this.systolicBp,
    this.diastolicBp,
    this.pulse,
    this.spo2,
    this.glucose,
    this.ecgNotes,
    this.systolicValidation = const ValidationResult.normal(),
    this.diastolicValidation = const ValidationResult.normal(),
    this.pulseValidation = const ValidationResult.normal(),
    this.spo2Validation = const ValidationResult.normal(),
    this.glucoseValidation = const ValidationResult.normal(),
    this.obstetricValidation = const ValidationResult.normal(),
    this.selectedDiagnoses = const [],
    this.treatmentLevel,
    this.selectedCounseling = const [],
    this.pessaryType,
    this.pessarySize,
    this.surgicalReferral,
    this.selectedMedications = const [],
    this.customMedication,
    this.followUpNeeded = false,
    this.followUpDestination,
    this.outtakeNotes,
    this.isFollowUp = false,
    this.followUpNotes,
    this.surgeryDone = false,
    this.surgeryType,
    this.attendingDoctorNames = const [],
    this.primaryDoctorName,
    this.attendingNurseNames = const [],
    this.primaryNurseName,
    this.isSaving = false,
    this.errorMessage,
    this.savedVisit,
    this.existingVisitId,
  });


  bool get areVitalsValid =>
      systolicValidation.isValid &&
      diastolicValidation.isValid &&
      pulseValidation.isValid &&
      spo2Validation.isValid &&
      glucoseValidation.isValid;

  ClinicalAssessmentState copyWith({
    int? currentStationIndex,
    int? deliveries,
    bool clearDeliveries = false,
    int? livingChildren,
    bool clearLivingChildren = false,
    int? abortions,
    bool clearAbortions = false,
    Map<String, dynamic>? complaints,
    bool? uterusInside,
    bool clearUterusInside = false,
    String? vulvaRemarks,
    bool clearVulvaRemarks = false,
    String? vaginaRemarks,
    bool clearVaginaRemarks = false,
    String? cervixRemarks,
    bool clearCervixRemarks = false,
    String? uterusRemarks,
    bool clearUterusRemarks = false,
    String? pelvicFloorTone,
    bool clearPelvicFloorTone = false,
    int? popAnteriorStage,
    bool clearPopAnteriorStage = false,
    int? popMiddleStage,
    bool clearPopMiddleStage = false,
    int? popPosteriorStage,
    bool clearPopPosteriorStage = false,
    int? highestPopStage,
    bool clearHighestPopStage = false,
    String? urineTest,
    bool clearUrineTest = false,
    String? pregnancyTest,
    bool clearPregnancyTest = false,
    int? systolicBp,
    bool clearSystolicBp = false,
    int? diastolicBp,
    bool clearDiastolicBp = false,
    int? pulse,
    bool clearPulse = false,
    int? spo2,
    bool clearSpo2 = false,
    int? glucose,
    bool clearGlucose = false,
    String? ecgNotes,
    bool clearEcgNotes = false,
    ValidationResult? systolicValidation,
    ValidationResult? diastolicValidation,
    ValidationResult? pulseValidation,
    ValidationResult? spo2Validation,
    ValidationResult? glucoseValidation,
    ValidationResult? obstetricValidation,
    List<String>? selectedDiagnoses,
    String? treatmentLevel,
    bool clearTreatmentLevel = false,
    List<String>? selectedCounseling,
    String? pessaryType,
    bool clearPessaryType = false,
    String? pessarySize,
    bool clearPessarySize = false,
    String? surgicalReferral,
    bool clearSurgicalReferral = false,
    List<String>? selectedMedications,
    String? customMedication,
    bool clearCustomMedication = false,
    bool? followUpNeeded,
    String? followUpDestination,
    bool clearFollowUpDestination = false,
    String? outtakeNotes,
    bool clearOuttakeNotes = false,
    bool? isFollowUp,
    String? followUpNotes,
    bool clearFollowUpNotes = false,
    bool? surgeryDone,
    String? surgeryType,
    bool clearSurgeryType = false,
    List<String>? attendingDoctorNames,
    String? primaryDoctorName,
    bool clearPrimaryDoctorName = false,
    List<String>? attendingNurseNames,
    String? primaryNurseName,
    bool clearPrimaryNurseName = false,
    bool? isSaving,
    String? errorMessage,
    ClinicalVisitModel? savedVisit,
    bool clearSaved = false,
    String? existingVisitId,
    bool clearExistingVisitId = false,
    DateTime? visitDate,
    bool clearVisitDate = false,
    DateTime? anamnesisDate,
    bool clearAnamnesisDate = false,
    DateTime? examDate,
    bool clearExamDate = false,
    DateTime? labTestDate,
    bool clearLabTestDate = false,
    DateTime? conclusionDate,
    bool clearConclusionDate = false,
    DateTime? treatmentDate,
    bool clearTreatmentDate = false,
    DateTime? outtakeDate,
    bool clearOuttakeDate = false,
  }) {
    return ClinicalAssessmentState(
      currentStationIndex: currentStationIndex ?? this.currentStationIndex,
      visitDate: clearVisitDate ? null : (visitDate ?? this.visitDate),
      anamnesisDate: clearAnamnesisDate ? null : (anamnesisDate ?? this.anamnesisDate),
      examDate: clearExamDate ? null : (examDate ?? this.examDate),
      labTestDate: clearLabTestDate ? null : (labTestDate ?? this.labTestDate),
      conclusionDate: clearConclusionDate ? null : (conclusionDate ?? this.conclusionDate),
      treatmentDate: clearTreatmentDate ? null : (treatmentDate ?? this.treatmentDate),
      outtakeDate: clearOuttakeDate ? null : (outtakeDate ?? this.outtakeDate),
      deliveries: clearDeliveries ? null : (deliveries ?? this.deliveries),
      livingChildren: clearLivingChildren ? null : (livingChildren ?? this.livingChildren),
      abortions: clearAbortions ? null : (abortions ?? this.abortions),
      complaints: complaints ?? this.complaints,
      uterusInside: clearUterusInside ? null : (uterusInside ?? this.uterusInside),
      vulvaRemarks: clearVulvaRemarks ? null : (vulvaRemarks ?? this.vulvaRemarks),
      vaginaRemarks: clearVaginaRemarks ? null : (vaginaRemarks ?? this.vaginaRemarks),
      cervixRemarks: clearCervixRemarks ? null : (cervixRemarks ?? this.cervixRemarks),
      uterusRemarks: clearUterusRemarks ? null : (uterusRemarks ?? this.uterusRemarks),
      pelvicFloorTone: clearPelvicFloorTone ? null : (pelvicFloorTone ?? this.pelvicFloorTone),
      popAnteriorStage: clearPopAnteriorStage ? null : (popAnteriorStage ?? this.popAnteriorStage),
      popMiddleStage: clearPopMiddleStage ? null : (popMiddleStage ?? this.popMiddleStage),
      popPosteriorStage: clearPopPosteriorStage ? null : (popPosteriorStage ?? this.popPosteriorStage),
      highestPopStage: clearHighestPopStage ? null : (highestPopStage ?? this.highestPopStage),
      urineTest: clearUrineTest ? null : (urineTest ?? this.urineTest),
      pregnancyTest: clearPregnancyTest ? null : (pregnancyTest ?? this.pregnancyTest),
      systolicBp: clearSystolicBp ? null : (systolicBp ?? this.systolicBp),
      diastolicBp: clearDiastolicBp ? null : (diastolicBp ?? this.diastolicBp),
      pulse: clearPulse ? null : (pulse ?? this.pulse),
      spo2: clearSpo2 ? null : (spo2 ?? this.spo2),
      glucose: clearGlucose ? null : (glucose ?? this.glucose),
      ecgNotes: clearEcgNotes ? null : (ecgNotes ?? this.ecgNotes),
      systolicValidation: systolicValidation ?? this.systolicValidation,
      diastolicValidation: diastolicValidation ?? this.diastolicValidation,
      pulseValidation: pulseValidation ?? this.pulseValidation,
      spo2Validation: spo2Validation ?? this.spo2Validation,
      glucoseValidation: glucoseValidation ?? this.glucoseValidation,
      obstetricValidation: obstetricValidation ?? this.obstetricValidation,
      selectedDiagnoses: selectedDiagnoses ?? this.selectedDiagnoses,
      treatmentLevel: clearTreatmentLevel ? null : (treatmentLevel ?? this.treatmentLevel),
      selectedCounseling: selectedCounseling ?? this.selectedCounseling,
      pessaryType: clearPessaryType ? null : (pessaryType ?? this.pessaryType),
      pessarySize: clearPessarySize ? null : (pessarySize ?? this.pessarySize),
      surgicalReferral: clearSurgicalReferral ? null : (surgicalReferral ?? this.surgicalReferral),
      selectedMedications: selectedMedications ?? this.selectedMedications,
      customMedication: clearCustomMedication ? null : (customMedication ?? this.customMedication),
      followUpNeeded: followUpNeeded ?? this.followUpNeeded,
      followUpDestination: clearFollowUpDestination ? null : (followUpDestination ?? this.followUpDestination),
      outtakeNotes: clearOuttakeNotes ? null : (outtakeNotes ?? this.outtakeNotes),
      isFollowUp: isFollowUp ?? this.isFollowUp,
      followUpNotes: clearFollowUpNotes ? null : (followUpNotes ?? this.followUpNotes),
      surgeryDone: surgeryDone ?? this.surgeryDone,
      surgeryType: clearSurgeryType ? null : (surgeryType ?? this.surgeryType),
      attendingDoctorNames: attendingDoctorNames ?? this.attendingDoctorNames,
      primaryDoctorName: clearPrimaryDoctorName ? null : (primaryDoctorName ?? this.primaryDoctorName),
      attendingNurseNames: attendingNurseNames ?? this.attendingNurseNames,
      primaryNurseName: clearPrimaryNurseName ? null : (primaryNurseName ?? this.primaryNurseName),
      isSaving: isSaving ?? this.isSaving,
      errorMessage: errorMessage,
      savedVisit: clearSaved ? null : (savedVisit ?? this.savedVisit),
      existingVisitId: clearExistingVisitId ? null : (existingVisitId ?? this.existingVisitId),
    );
  }
}

class ClinicalAssessmentViewModel extends StateNotifier<ClinicalAssessmentState> {
  final IPatientRepository _patientRepository;

  ClinicalAssessmentViewModel(this._patientRepository)
      : super(const ClinicalAssessmentState());

  void setVisitDate(DateTime date) {
    state = state.copyWith(visitDate: date);
  }

  void setAnamnesisDate(DateTime date) => state = state.copyWith(anamnesisDate: date);
  void setExamDate(DateTime date) => state = state.copyWith(examDate: date);
  void setLabTestDate(DateTime date) => state = state.copyWith(labTestDate: date);
  void setConclusionDate(DateTime date) => state = state.copyWith(conclusionDate: date);
  void setTreatmentDate(DateTime date) => state = state.copyWith(treatmentDate: date);
  void setOuttakeDate(DateTime date) => state = state.copyWith(outtakeDate: date);

  void setStationDate(int stationIndex, DateTime date) {
    switch (stationIndex) {
      case 0:
        setAnamnesisDate(date);
        break;
      case 1:
        setExamDate(date);
        break;
      case 2:
        setLabTestDate(date);
        break;
      case 3:
        setConclusionDate(date);
        break;
      case 4:
        setTreatmentDate(date);
        break;
      case 5:
        setOuttakeDate(date);
        break;
    }
  }

  void setAttendingDoctors(List<String> doctors) {
    final cleaned = doctors.map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
    state = state.copyWith(
      attendingDoctorNames: cleaned,
      primaryDoctorName: cleaned.isNotEmpty ? cleaned.first : null,
      clearPrimaryDoctorName: cleaned.isEmpty,
    );
  }

  void toggleAttendingDoctor(String doctor) {
    final list = List<String>.from(state.attendingDoctorNames);
    final idx = list.indexWhere((existing) =>
        existing.trim().toLowerCase() == doctor.trim().toLowerCase() ||
        DoctorProfile.namesMatch(existing, doctor));
    if (idx >= 0) {
      list.removeAt(idx);
    } else {
      list.add(doctor);
    }
    state = state.copyWith(
      attendingDoctorNames: list,
      primaryDoctorName: list.isNotEmpty ? list.first : null,
      clearPrimaryDoctorName: list.isEmpty,
    );
  }

  void setAttendingNurses(List<String> nurses) {
    final cleaned = nurses.map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
    state = state.copyWith(
      attendingNurseNames: cleaned,
      primaryNurseName: cleaned.isNotEmpty ? cleaned.first : null,
      clearPrimaryNurseName: cleaned.isEmpty,
    );
  }

  void toggleAttendingNurse(String nurse) {
    final list = List<String>.from(state.attendingNurseNames);
    final idx = list.indexWhere((existing) =>
        existing.trim().toLowerCase() == nurse.trim().toLowerCase() ||
        NurseProfile.namesMatch(existing, nurse));
    if (idx >= 0) {
      list.removeAt(idx);
    } else {
      list.add(nurse);
    }
    state = state.copyWith(
      attendingNurseNames: list,
      primaryNurseName: list.isNotEmpty ? list.first : null,
      clearPrimaryNurseName: list.isEmpty,
    );
  }

  void setStation(int index) {
    state = state.copyWith(currentStationIndex: index.clamp(0, 5));
  }

  void goToStation(int index) => setStation(index);

  void nextStation() {
    if (state.currentStationIndex < 5) {
      state = state.copyWith(currentStationIndex: state.currentStationIndex + 1);
    }
  }

  void previousStation() {
    if (state.currentStationIndex > 0) {
      state = state.copyWith(currentStationIndex: state.currentStationIndex - 1);
    }
  }

  // --- Station 1: Obstetric History ---
  void setObstetricHistory({
    int? deliveries,
    bool clearDeliveries = false,
    int? livingChildren,
    bool clearLivingChildren = false,
    int? abortions,
    bool clearAbortions = false,
  }) {
    final newDeliv = clearDeliveries ? null : (deliveries ?? state.deliveries);
    final newLiving = clearLivingChildren ? null : (livingChildren ?? state.livingChildren);
    final newAbort = clearAbortions ? null : (abortions ?? state.abortions);

    final obsValidation = ClinicalValidationService.validateObstetricCounts(
      deliveries: newDeliv,
      livingChildren: newLiving,
      abortions: newAbort,
    );

    state = state.copyWith(
      deliveries: newDeliv,
      clearDeliveries: clearDeliveries,
      livingChildren: newLiving,
      clearLivingChildren: clearLivingChildren,
      abortions: newAbort,
      clearAbortions: clearAbortions,
      obstetricValidation: obsValidation,
    );
  }

  Map<String, dynamic> _resolveComplaintData(String complaintKey) {
    if (state.complaints.isEmpty) return const {};
    if (state.complaints[complaintKey] is Map && (state.complaints[complaintKey] as Map).isNotEmpty) {
      return Map<String, dynamic>.from(state.complaints[complaintKey] as Map);
    }
    final lowerKey = complaintKey.toLowerCase().trim();
    if (state.complaints[lowerKey] is Map && (state.complaints[lowerKey] as Map).isNotEmpty) {
      return Map<String, dynamic>.from(state.complaints[lowerKey] as Map);
    }
    final withSpaces = lowerKey.replaceAll(RegExp(r'[_\-]+'), ' ').trim();
    final withUnderscores = lowerKey.replaceAll(RegExp(r'[\s\-]+'), '_').trim();
    if (state.complaints[withSpaces] is Map && (state.complaints[withSpaces] as Map).isNotEmpty) {
      return Map<String, dynamic>.from(state.complaints[withSpaces] as Map);
    }
    if (state.complaints[withUnderscores] is Map && (state.complaints[withUnderscores] as Map).isNotEmpty) {
      return Map<String, dynamic>.from(state.complaints[withUnderscores] as Map);
    }

    final List<String> aliases = [];
    if (lowerKey.contains('prolapse') || lowerKey.contains('hanging') || lowerKey.contains('mass')) {
      aliases.addAll(['prolapse', 'something hanging out', 'something_hanging_out']);
    } else if (lowerKey.contains('discharge') || lowerKey.contains('itching')) {
      aliases.addAll(['discharge', 'discharge and or itching', 'discharge_and_or_itching', 'discharge / itching', 'discharge___itching', 'discharge_itching']);
    } else if (lowerKey.contains('urine') || lowerKey.contains('micturition')) {
      aliases.addAll(['urine', 'problems passing urine', 'problems_passing_urine']);
    } else if (lowerKey.contains('stool') || lowerKey.contains('bowel')) {
      aliases.addAll(['stool', 'problems passing stool', 'problems_passing_stool']);
    } else if (lowerKey.contains('menstrual')) {
      aliases.addAll(['menstrual', 'menstrual problem', 'menstrual_problem']);
    } else if (lowerKey.contains('infertility')) {
      aliases.addAll(['infertility']);
    } else if (lowerKey.contains('abdomen')) {
      aliases.addAll(['lower_abdomen_pain', 'lower abdomen pain']);
    } else if (lowerKey.contains('back')) {
      aliases.addAll(['lower_back_pain', 'lower back pain']);
    } else if (lowerKey == 'pain') {
      aliases.addAll(['pain']);
    } else if (lowerKey.contains('checkup')) {
      aliases.addAll(['checkup']);
    }

    for (final a in aliases) {
      if (state.complaints[a] is Map && (state.complaints[a] as Map).isNotEmpty) {
        return Map<String, dynamic>.from(state.complaints[a] as Map);
      }
    }
    return const {};
  }

  List<String> _getComplaintAliases(String complaintKey) {
    final lowerKey = complaintKey.toLowerCase().trim();
    final withSpaces = lowerKey.replaceAll(RegExp(r'[_\-]+'), ' ').trim();
    final withUnderscores = lowerKey.replaceAll(RegExp(r'[\s\-]+'), '_').trim();
    final set = <String>{complaintKey, lowerKey, withSpaces, withUnderscores};
    if (lowerKey.contains('hanging') || lowerKey.contains('prolapse') || lowerKey.contains('mass')) {
      set.addAll(['prolapse', 'something hanging out', 'something_hanging_out']);
    } else if (lowerKey.contains('discharge') || lowerKey.contains('itching')) {
      set.addAll(['discharge', 'discharge and or itching', 'discharge_and_or_itching', 'discharge / itching', 'discharge___itching', 'discharge_itching']);
    } else if (lowerKey.contains('urine') || lowerKey.contains('micturition')) {
      set.addAll(['urine', 'problems passing urine', 'problems_passing_urine']);
    } else if (lowerKey.contains('stool') || lowerKey.contains('bowel')) {
      set.addAll(['stool', 'problems passing stool', 'problems_passing_stool']);
    } else if (lowerKey.contains('menstrual')) {
      set.addAll(['menstrual', 'menstrual problem', 'menstrual_problem']);
    } else if (lowerKey.contains('infertility')) {
      set.addAll(['infertility']);
    } else if (lowerKey.contains('abdomen')) {
      set.addAll(['lower_abdomen_pain', 'lower abdomen pain']);
    } else if (lowerKey.contains('back')) {
      set.addAll(['lower_back_pain', 'lower back pain']);
    } else if (lowerKey == 'pain') {
      set.addAll(['pain']);
    } else if (lowerKey.contains('checkup')) {
      set.addAll(['checkup']);
    }
    return set.toList();
  }

  String _canonicalKey(String key) {
    final k = key.toLowerCase().replaceAll(RegExp(r'[_\-\s]+'), ' ').trim();
    if (k.contains('prolapse') || k.contains('hanging') || k.contains('mass')) return 'prolapse';
    if (k.contains('discharge') || k.contains('itching')) return 'discharge';
    if (k.contains('urine') || k.contains('micturition')) return 'urine';
    if (k.contains('stool') || k.contains('bowel')) return 'stool';
    if (k.contains('menstrual')) return 'menstrual';
    if (k.contains('infertility')) return 'infertility';
    if (k.contains('abdomen') || k.contains('abdominal')) return 'lower_abdomen_pain';
    if (k.contains('back')) return 'lower_back_pain';
    if (k.contains('checkup')) return 'checkup';
    return key;
  }

  void _syncClinicalComplaintsList(Map<String, dynamic> map) {
    const metaKeys = {
      'clinicalComplaints',
      'clinical_complaints',
      'complaints_duration',
      'complaintsDuration',
      'reasons',
      'new_issues',
      'newIssues',
      'visitReasons',
    };

    final activeKeys = <String>{};

    for (final entry in map.entries) {
      if (metaKeys.contains(entry.key)) continue;
      if (entry.value is Map) {
        final m = entry.value as Map;
        final isActive = m['active'] == true ||
            m['present'] == true ||
            ((m['duration'] as String?)?.isNotEmpty == true) ||
            ((m['subOption'] as String?)?.isNotEmpty == true) ||
            (m['options'] is List && (m['options'] as List).isNotEmpty) ||
            ((m['remarks'] as String?)?.isNotEmpty == true);
        if (isActive) {
          final canon = _canonicalKey(entry.key);
          activeKeys.add(canon);
        }
      }
    }

    map['clinicalComplaints'] = activeKeys.toList();
  }

  void updateComplaint(String complaintKey, Map<String, dynamic> data) {
    final map = Map<String, dynamic>.from(state.complaints);
    for (final k in _getComplaintAliases(complaintKey)) {
      if (data.isEmpty) {
        map.remove(k);
      } else {
        map[k] = Map<String, dynamic>.from(data);
      }
    }
    _syncClinicalComplaintsList(map);
    state = state.copyWith(complaints: map);
  }

  void setComplaintDuration(String complaintKey, String duration) {
    final map = Map<String, dynamic>.from(state.complaints);
    final current = Map<String, dynamic>.from(_resolveComplaintData(complaintKey));
    current['duration'] = duration;
    current['active'] = true;
    current['present'] = true;
    for (final k in _getComplaintAliases(complaintKey)) {
      map[k] = Map<String, dynamic>.from(current);
    }
    _syncClinicalComplaintsList(map);
    state = state.copyWith(complaints: map);
  }

  void toggleComplaintOption(String complaintKey, String option) {
    final map = Map<String, dynamic>.from(state.complaints);
    final current = Map<String, dynamic>.from(_resolveComplaintData(complaintKey));
    final rawOptions = current['options'] ?? current['subOptions'] ?? current['subOption'];
    final List<String> optionsList = [];
    if (rawOptions is List) {
      for (final item in rawOptions) {
        final s = item?.toString().trim();
        if (s != null && s.isNotEmpty && !optionsList.contains(s)) {
          optionsList.add(s);
        }
      }
    } else if (rawOptions is String && rawOptions.trim().isNotEmpty) {
      for (final item in rawOptions.split(',')) {
        final s = item.trim();
        if (s.isNotEmpty && !optionsList.contains(s)) {
          optionsList.add(s);
        }
      }
    }

    final normTarget = ClinicalConstants.normalizeComplaintSubOption(option).toLowerCase();
    final matchIdx = optionsList.indexWhere(
      (e) => ClinicalConstants.normalizeComplaintSubOption(e).toLowerCase() == normTarget,
    );
    if (matchIdx >= 0) {
      optionsList.removeAt(matchIdx);
    } else {
      optionsList.add(option);
    }
    current['options'] = optionsList;
    current['subOptions'] = optionsList;
    current['subOption'] = optionsList.join(', ');
    current['active'] = true;
    current['present'] = true;
    for (final k in _getComplaintAliases(complaintKey)) {
      map[k] = Map<String, dynamic>.from(current);
    }
    _syncClinicalComplaintsList(map);
    state = state.copyWith(complaints: map);
  }

  void setComplaintRemarks(String complaintKey, String remarks) {
    final map = Map<String, dynamic>.from(state.complaints);
    final current = Map<String, dynamic>.from(_resolveComplaintData(complaintKey));
    current['remarks'] = remarks;
    current['active'] = true;
    current['present'] = true;
    for (final k in _getComplaintAliases(complaintKey)) {
      map[k] = Map<String, dynamic>.from(current);
    }
    _syncClinicalComplaintsList(map);
    state = state.copyWith(complaints: map);
  }

  // --- Station 2: Exam & POP Staging ---
  void updateExam({
    bool? uterusInside,
    bool clearUterusInside = false,
    String? vulvaRemarks,
    String? vaginaRemarks,
    String? cervixRemarks,
    String? uterusRemarks,
    String? pelvicFloorTone,
    bool clearPelvicFloorTone = false,
  }) {
    state = state.copyWith(
      uterusInside: uterusInside,
      clearUterusInside: clearUterusInside,
      vulvaRemarks: vulvaRemarks,
      clearVulvaRemarks: vulvaRemarks != null && vulvaRemarks.trim().isEmpty,
      vaginaRemarks: vaginaRemarks,
      clearVaginaRemarks: vaginaRemarks != null && vaginaRemarks.trim().isEmpty,
      cervixRemarks: cervixRemarks,
      clearCervixRemarks: cervixRemarks != null && cervixRemarks.trim().isEmpty,
      uterusRemarks: uterusRemarks,
      clearUterusRemarks: uterusRemarks != null && uterusRemarks.trim().isEmpty,
      pelvicFloorTone: pelvicFloorTone,
      clearPelvicFloorTone: clearPelvicFloorTone,
    );
  }

  void setPopStages({
    int? anterior,
    bool clearAnterior = false,
    int? middle,
    bool clearMiddle = false,
    int? posterior,
    bool clearPosterior = false,
    int? highest,
    bool clearHighest = false,
  }) {
    final a = clearAnterior ? null : (anterior ?? state.popAnteriorStage);
    final m = clearMiddle ? null : (middle ?? state.popMiddleStage);
    final p = clearPosterior ? null : (posterior ?? state.popPosteriorStage);
    final computedHighest = ClinicalVisitModel.computeHighestPopStageOrNull(a, m, p);
    final h = clearHighest ? computedHighest : (highest ?? computedHighest);

    state = state.copyWith(
      popAnteriorStage: a,
      clearPopAnteriorStage: a == null,
      popMiddleStage: m,
      clearPopMiddleStage: m == null,
      popPosteriorStage: p,
      clearPopPosteriorStage: p == null,
      highestPopStage: h,
      clearHighestPopStage: h == null,
    );
  }

  void setAnamnesis({int? deliveries, int? livingChildren, int? abortions}) {
    setObstetricHistory(deliveries: deliveries, livingChildren: livingChildren, abortions: abortions);
  }

  void setPhysicalExam({
    bool? uterusInside,
    String? vulvaRemarks,
    String? vaginaRemarks,
    String? cervixRemarks,
    String? uterusRemarks,
    String? pelvicFloorTone,
    int? popAnterior,
    int? popMiddle,
    int? popPosterior,
  }) {
    updateExam(
      uterusInside: uterusInside,
      vulvaRemarks: vulvaRemarks,
      vaginaRemarks: vaginaRemarks,
      cervixRemarks: cervixRemarks,
      uterusRemarks: uterusRemarks,
      pelvicFloorTone: pelvicFloorTone,
    );
    if (popAnterior != null || popMiddle != null || popPosterior != null) {
      setPopStages(anterior: popAnterior, middle: popMiddle, posterior: popPosterior);
    }
  }

  // --- Station 3: Vitals & Lab (Real-time Validation) ---
  void setVitals({
    int? systolic,
    bool clearSystolic = false,
    int? diastolic,
    bool clearDiastolic = false,
    int? pulse,
    bool clearPulse = false,
    int? spo2,
    bool clearSpo2 = false,
    int? glucose,
    bool clearGlucose = false,
    String? urineTest,
    bool clearUrineTest = false,
    String? pregnancyTest,
    bool clearPregnancyTest = false,
    String? ecgNotes,
    bool clearEcgNotes = false,
  }) {
    final s = clearSystolic ? null : (systolic ?? state.systolicBp);
    final d = clearDiastolic ? null : (diastolic ?? state.diastolicBp);
    final p = clearPulse ? null : (pulse ?? state.pulse);
    final o = clearSpo2 ? null : (spo2 ?? state.spo2);
    final g = clearGlucose ? null : (glucose ?? state.glucose);

    final sysVal = ClinicalValidationService.validateSystolicBp(s);
    final diaVal = ClinicalValidationService.validateDiastolicBp(d, systolic: s);
    final pulVal = ClinicalValidationService.validatePulse(p);
    final spoVal = ClinicalValidationService.validateSpO2(o);
    final gluVal = ClinicalValidationService.validateGlucose(g);

    state = state.copyWith(
      systolicBp: s,
      clearSystolicBp: clearSystolic,
      diastolicBp: d,
      clearDiastolicBp: clearDiastolic,
      pulse: p,
      clearPulse: clearPulse,
      spo2: o,
      clearSpo2: clearSpo2,
      glucose: g,
      clearGlucose: clearGlucose,
      urineTest: clearUrineTest ? null : (urineTest ?? state.urineTest),
      clearUrineTest: clearUrineTest,
      pregnancyTest: clearPregnancyTest ? null : (pregnancyTest ?? state.pregnancyTest),
      clearPregnancyTest: clearPregnancyTest,
      ecgNotes: clearEcgNotes ? null : (ecgNotes ?? state.ecgNotes),
      clearEcgNotes: clearEcgNotes,
      systolicValidation: sysVal,
      diastolicValidation: diaVal,
      pulseValidation: pulVal,
      spo2Validation: spoVal,
      glucoseValidation: gluVal,
    );
  }

  // --- Station 4: Diagnoses ---
  void toggleDiagnosis(String diagnosis) {
    final list = List<String>.from(state.selectedDiagnoses);
    final normTarget = diagnosis.trim().toLowerCase();
    final idx = list.indexWhere((d) => d.trim().toLowerCase() == normTarget);
    if (idx >= 0) {
      list.removeAt(idx);
    } else {
      list.add(diagnosis);
    }
    state = state.copyWith(selectedDiagnoses: list);
  }

  // --- Station 5: Treatment & Medications ---
  void setTreatmentLevel(String? level) {
    state = state.copyWith(
      treatmentLevel: level,
      clearTreatmentLevel: level == null || level.isEmpty,
    );
  }

  void toggleCounseling(String point) {
    final list = List<String>.from(state.selectedCounseling);
    final normTarget = point.trim().toLowerCase();
    final idx = list.indexWhere((c) => c.trim().toLowerCase() == normTarget);
    if (idx >= 0) {
      list.removeAt(idx);
    } else {
      list.add(point);
    }
    state = state.copyWith(selectedCounseling: list);
  }

  void setPessary({
    String? type,
    bool clearType = false,
    String? size,
    bool clearSize = false,
  }) {
    state = state.copyWith(
      pessaryType: type,
      clearPessaryType: clearType,
      pessarySize: size,
      clearPessarySize: clearSize,
    );
  }

  void setSurgicalReferral(String? hospital) {
    final trimmed = hospital?.trim();
    final isBlank = trimmed == null || trimmed.isEmpty;
    state = state.copyWith(
      surgicalReferral: isBlank ? null : trimmed,
      clearSurgicalReferral: isBlank,
    );
  }

  void toggleMedication(String med) {
    final list = List<String>.from(state.selectedMedications);
    final normTarget = med.trim().toLowerCase();
    final idx = list.indexWhere((m) => m.trim().toLowerCase() == normTarget);
    if (idx >= 0) {
      list.removeAt(idx);
    } else {
      list.add(med);
    }
    state = state.copyWith(selectedMedications: list);
  }

  void setCustomMedication(String text) {
    state = state.copyWith(
      customMedication: text.trim().isEmpty ? null : text,
      clearCustomMedication: text.trim().isEmpty,
    );
  }

  // --- Station 6: Outtake & Follow-up ---
  void setOuttake({
    bool? followUpNeeded,
    String? destination,
    bool clearDestination = false,
    String? notes,
    bool? isFollowUp,
    String? followUpNotes,
    bool? surgeryDone,
    String? surgeryType,
  }) {
    final shouldClearDest = clearDestination || followUpNeeded == false;
    state = state.copyWith(
      followUpNeeded: followUpNeeded,
      followUpDestination: shouldClearDest ? null : destination,
      clearFollowUpDestination: shouldClearDest,
      outtakeNotes: notes,
      isFollowUp: isFollowUp,
      followUpNotes: followUpNotes,
      surgeryDone: surgeryDone,
      surgeryType: surgeryType,
    );
  }

  void setSurgery({required bool surgeryDone, String? surgeryType}) {
    state = state.copyWith(
      surgeryDone: surgeryDone,
      surgeryType: surgeryType,
      clearSurgeryType: !surgeryDone,
    );
  }

  /// Loads an existing clinical visit for the patient from SQLite if present,
  /// or populates from [initialVisit] when editing a specific encounter.
  /// Always resets previous patient state cleanly so nullable fields (such as
  /// vitals or surgicalReferral) never leak from a previously viewed patient.
  Future<ClinicalVisitModel?> loadPatientAssessment(
    String patientId, {
    String? patientUuid,
    ClinicalVisitModel? initialVisit,
  }) async {
    // Immediately reset state before async fetch to prevent any stale cross-patient values.
    state = const ClinicalAssessmentState(isSaving: true);
    try {
      final visit = initialVisit ??
          await _patientRepository.getInitialClinicalVisit(
            patientId,
            patientUuid: patientUuid,
          );
      if (!mounted) return visit;
      if (visit != null) {
        final cleanRef = visit.surgicalReferral?.trim();
        final cleanPessaryType = visit.pessaryType?.trim();
        final cleanPessarySize = visit.pessarySize?.trim();
        state = ClinicalAssessmentState(
          currentStationIndex: 0,
          existingVisitId: visit.id,
          visitDate: visit.visitDate,
          anamnesisDate: visit.anamnesisDate,
          examDate: visit.examDate,
          labTestDate: visit.labTestDate,
          conclusionDate: visit.conclusionDate,
          treatmentDate: visit.treatmentDate,
          outtakeDate: visit.outtakeDate,
          deliveries: visit.deliveries,
          livingChildren: visit.livingChildren,
          abortions: visit.abortions,
          complaints: visit.anamnesisComplaints,
          uterusInside: visit.uterusInside,
          vulvaRemarks: visit.vulvaRemarks,
          vaginaRemarks: visit.vaginaRemarks,
          cervixRemarks: visit.cervixRemarks,
          uterusRemarks: visit.uterusRemarks,
          pelvicFloorTone: visit.pelvicFloorTone,
          popAnteriorStage: visit.popAnteriorStage,
          popMiddleStage: visit.popMiddleStage,
          popPosteriorStage: visit.popPosteriorStage,
          highestPopStage: visit.highestPopStage,
          urineTest: visit.urineTest,
          pregnancyTest: visit.pregnancyTest,
          systolicBp: (visit.systolicBp != null && visit.systolicBp! > 0) ? visit.systolicBp : null,
          diastolicBp: (visit.diastolicBp != null && visit.diastolicBp! > 0) ? visit.diastolicBp : null,
          pulse: (visit.pulse != null && visit.pulse! > 0) ? visit.pulse : null,
          spo2: (visit.spo2 != null && visit.spo2! > 0) ? visit.spo2 : null,
          glucose: (visit.glucose != null && visit.glucose! > 0) ? visit.glucose : null,
          ecgNotes: visit.ecgNotes,
          selectedDiagnoses: visit.diagnoses,
          treatmentLevel: visit.treatmentLevel,
          selectedCounseling: visit.counseling,
          pessaryType: (cleanPessaryType != null && cleanPessaryType.isNotEmpty) ? cleanPessaryType : null,
          pessarySize: (cleanPessarySize != null && cleanPessarySize.isNotEmpty) ? cleanPessarySize : null,
          surgicalReferral: (cleanRef != null && cleanRef.isNotEmpty) ? cleanRef : null,
          selectedMedications: visit.medications,
          customMedication: visit.customMedication,
          followUpNeeded: visit.followUpNeeded,
          followUpDestination: visit.followUpDestination,
          outtakeNotes: visit.outtakeNotes,
          isFollowUp: visit.isFollowUp,
          followUpNotes: visit.followUpNotes,
          surgeryDone: visit.surgeryDone,
          surgeryType: visit.surgeryType,
          attendingDoctorNames: visit.attendingDoctorNames,
          primaryDoctorName: visit.primaryDoctorName,
          attendingNurseNames: visit.attendingNurseNames,
          primaryNurseName: visit.primaryNurseName,
          isSaving: false,
          savedVisit: visit,
          systolicValidation: (visit.systolicBp != null && visit.systolicBp! > 0)
              ? ClinicalValidationService.validateSystolicBp(visit.systolicBp)
              : const ValidationResult.normal(),
          diastolicValidation: (visit.diastolicBp != null && visit.diastolicBp! > 0)
              ? ClinicalValidationService.validateDiastolicBp(
                  visit.diastolicBp,
                  systolic: (visit.systolicBp != null && visit.systolicBp! > 0) ? visit.systolicBp : null,
                )
              : const ValidationResult.normal(),
          pulseValidation: (visit.pulse != null && visit.pulse! > 0)
              ? ClinicalValidationService.validatePulse(visit.pulse)
              : const ValidationResult.normal(),
          spo2Validation: (visit.spo2 != null && visit.spo2! > 0)
              ? ClinicalValidationService.validateSpO2(visit.spo2)
              : const ValidationResult.normal(),
          glucoseValidation: (visit.glucose != null && visit.glucose! > 0)
              ? ClinicalValidationService.validateGlucose(visit.glucose)
              : const ValidationResult.normal(),
          obstetricValidation: (visit.deliveries != null && visit.livingChildren != null)
              ? ClinicalValidationService.validateObstetricCounts(
                  deliveries: visit.deliveries!,
                  livingChildren: visit.livingChildren!,
                  abortions: visit.abortions ?? 0,
                )
              : const ValidationResult.normal(),
        );
        return visit;
      } else {
        state = const ClinicalAssessmentState();
        return null;
      }
    } catch (e) {
      if (!mounted) return null;
      state = ClinicalAssessmentState(
        isSaving: false,
        errorMessage: 'Failed to load existing visit: $e',
      );
      return null;
    }
  }

  Future<ClinicalVisitModel?> submitAssessment({
    required String patientId,
    required String campId,
    required String staffUserId,
    required String deviceId,
  }) async {
    if (!state.areVitalsValid) {
      state = state.copyWith(
        errorMessage: 'Cannot save: One or more vitals contain critical errors. Please correct.',
      );
      return null;
    }

    state = state.copyWith(isSaving: true, errorMessage: null);

    try {
      final complaintsMap = Map<String, dynamic>.from(state.complaints);
      _syncClinicalComplaintsList(complaintsMap);

      final visit = ClinicalVisitModel(
        id: state.existingVisitId ?? '',
        tenantId: state.savedVisit?.tenantId ?? 'tenant_default',
        patientId: patientId,
        campId: campId,
        visitDate: state.visitDate ?? state.savedVisit?.visitDate ?? DateTime.now(),
        anamnesisDate: state.anamnesisDate ?? state.savedVisit?.anamnesisDate,
        examDate: state.examDate ?? state.savedVisit?.examDate,
        labTestDate: state.labTestDate ?? state.savedVisit?.labTestDate,
        conclusionDate: state.conclusionDate ?? state.savedVisit?.conclusionDate,
        treatmentDate: state.treatmentDate ?? state.savedVisit?.treatmentDate,
        outtakeDate: state.outtakeDate ?? state.savedVisit?.outtakeDate,
        deliveries: state.deliveries,
        livingChildren: state.livingChildren,
        abortions: state.abortions,
        anamnesisComplaints: complaintsMap,
        uterusInside: state.uterusInside,
        vulvaRemarks: state.vulvaRemarks,
        vaginaRemarks: state.vaginaRemarks,
        cervixRemarks: state.cervixRemarks,
        uterusRemarks: state.uterusRemarks,
        pelvicFloorTone: state.pelvicFloorTone,
        popAnteriorStage: state.popAnteriorStage,
        popMiddleStage: state.popMiddleStage,
        popPosteriorStage: state.popPosteriorStage,
        highestPopStage: state.highestPopStage,
        urineTest: state.urineTest,
        pregnancyTest: state.pregnancyTest,
        systolicBp: state.systolicBp,
        diastolicBp: state.diastolicBp,
        pulse: state.pulse,
        spo2: state.spo2,
        glucose: state.glucose,
        ecgNotes: state.ecgNotes,
        treatmentLevel: state.treatmentLevel,
        diagnoses: state.selectedDiagnoses,
        counseling: state.selectedCounseling,
        pessaryType: state.pessaryType,
        pessarySize: state.pessarySize,
        surgicalReferral: state.surgicalReferral,
        medications: state.selectedMedications,
        customMedication: state.customMedication,
        followUpNeeded: state.followUpNeeded,
        followUpDestination: state.followUpDestination,
        outtakeNotes: state.outtakeNotes,
        isFollowUp: state.isFollowUp,
        followUpNotes: state.followUpNotes,
        surgeryDone: state.surgeryDone,
        surgeryType: state.surgeryDone ? state.surgeryType : null,
        attendingDoctorNames: state.attendingDoctorNames,
        primaryDoctorName: state.primaryDoctorName ??
            (state.attendingDoctorNames.isNotEmpty ? state.attendingDoctorNames.first : null),
        attendingNurseNames: state.attendingNurseNames,
        primaryNurseName: state.primaryNurseName ??
            (state.attendingNurseNames.isNotEmpty ? state.attendingNurseNames.first : null),
        createdAt: state.savedVisit?.createdAt ?? DateTime.now().toUtc(),
        createdByUserId: staffUserId,
      );

      final saved = await _patientRepository.saveClinicalVisit(
        visit,
        createdByUserId: staffUserId,
        deviceId: deviceId,
      );

      if (!mounted) return saved;
      state = state.copyWith(isSaving: false, savedVisit: saved, existingVisitId: saved.id);
      return saved;
    } catch (e) {
      if (!mounted) return null;
      state = state.copyWith(
        isSaving: false,
        errorMessage: 'Failed to save clinical assessment: $e',
      );
      return null;
    }
  }

  void reset() {
    state = const ClinicalAssessmentState();
  }
}

final clinicalAssessmentProvider =
    StateNotifierProvider<ClinicalAssessmentViewModel, ClinicalAssessmentState>((ref) {
  final repo = ref.watch(patientRepositoryProvider);
  return ClinicalAssessmentViewModel(repo);
});
