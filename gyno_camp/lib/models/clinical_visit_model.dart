import 'dart:convert';
import '../core/constants/clinical_constants.dart';
import '../core/utils/nepali_date_helper.dart';
import 'doctor_profile.dart';
import 'nurse_profile.dart';
import 'patient_model.dart';

class ClinicalVisitModel {
  final String id;
  final String patientId; // References PatientModel.patientId
  final String campId;
  final DateTime visitDate;
  final DateTime? anamnesisDate;
  final DateTime? examDate;
  final DateTime? labTestDate;
  final DateTime? conclusionDate;
  final DateTime? treatmentDate;
  final DateTime? outtakeDate;

  // Obstetric History (Anamnesis Top)
  final int? deliveries; // Parity
  final int? livingChildren;
  final int? abortions;

  // 9 Structured Complaints (Stored as structured JSON map)
  // Each entry has: {duration: '<1month', details: '...', remarks: '...'}
  final Map<String, dynamic> anamnesisComplaints;

  // Physical Examination (Page 2 Top)
  final bool? uterusInside;
  final String? vulvaRemarks;
  final String? vaginaRemarks;
  final String? cervixRemarks;
  final String? uterusRemarks;
  final String? pelvicFloorTone; // 'normal', 'weak', 'hypertonic', or null (not recorded)

  // POP Staging (Pelvic Organ Prolapse)
  final int? popAnteriorStage; // 0 - 3, or null (not recorded)
  final int? popMiddleStage; // 0 - 4, or null (not recorded)
  final int? popPosteriorStage; // 0 - 3, or null (not recorded)
  final int? highestPopStage; // Auto-computed 0 - 4, or null (not recorded)

  // Lab Tests & Vitals (Page 2 Middle)
  final String? urineTest; // 'normal', 'pos'
  final String? pregnancyTest; // 'neg', 'pos'
  final int? systolicBp;
  final int? diastolicBp;
  final int? pulse;
  final int? spo2;
  final int? glucose;
  final String? ecgNotes;

  // Diagnoses & Treatment (Page 2 Middle & Bottom)
  final List<String> diagnoses;
  final List<String> counseling;
  final String? pessaryType; // 'ring', 'ring with support', 'ring with knob'
  final String? pessarySize;
  final String? surgicalReferral; // 'Scheer Memorial', 'Model Hospital', 'loc government'
  final List<String> medications;
  final String? customMedication;
  final String? treatmentLevel;

  // Outtake & Follow-up (Page 2 Bottom)
  final bool followUpNeeded;
  final String? followUpDestination; // 'Health Post', 'GynaeSupport Nurse'
  final String? outtakeNotes;
  final bool isFollowUp;
  final String? followUpNotes;
  final bool surgeryDone;
  final String? surgeryType; // 'Open surgery', 'Laparoscopy', 'Vaginal route'

  // Examining / Attending Doctors
  final List<String> attendingDoctorNames;
  final String? primaryDoctorName;

  // Attending Nurses (camp-roster nurses, not login accounts)
  final List<String> attendingNurseNames;
  final String? primaryNurseName;

  // Metadata
  final DateTime createdAt;
  final DateTime? updatedAt;
  final String createdByUserId;
  final String tenantId;
  final bool isSynced;

  const ClinicalVisitModel({
    required this.id,
    required this.patientId,
    required this.campId,
    required this.visitDate,
    this.anamnesisDate,
    this.examDate,
    this.labTestDate,
    this.conclusionDate,
    this.treatmentDate,
    this.outtakeDate,
    this.deliveries,
    this.livingChildren,
    this.abortions,
    this.anamnesisComplaints = const {},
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
    this.diagnoses = const [],
    this.counseling = const [],
    this.pessaryType,
    this.pessarySize,
    this.surgicalReferral,
    this.medications = const [],
    this.customMedication,
    this.treatmentLevel,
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
    required this.createdAt,
    this.updatedAt,
    required this.createdByUserId,
    this.tenantId = 'tenant_default',
    this.isSynced = false,
  });

  /// Automatically computes the Highest POP Stage from anterior, middle, and posterior
  static int computeHighestPopStage(int anterior, int middle, int posterior) {
    int highest = anterior;
    if (middle > highest) highest = middle;
    if (posterior > highest) highest = posterior;
    return highest.clamp(0, 4);
  }

  /// Nullable variant: returns null when all compartments are unrecorded (null)
  static int? computeHighestPopStageOrNull(int? anterior, int? middle, int? posterior) {
    if (anterior == null && middle == null && posterior == null) return null;
    int highest = anterior ?? 0;
    if ((middle ?? 0) > highest) highest = middle!;
    if ((posterior ?? 0) > highest) highest = posterior!;
    return highest.clamp(0, 4);
  }

  bool get isCounseling {
    final norm = PatientModel.normalizeTreatmentLevel(treatmentLevel);
    return norm == 'counseling' || norm == 'council_level';
  }
  bool get isGynocheckup {
    final norm = PatientModel.normalizeTreatmentLevel(treatmentLevel);
    return norm == 'gyno_checkup' || norm == 'full_check_up';
  }
  bool get isCouncilLevel => isCounseling;
  bool get isFullCheckUp => isGynocheckup;
  bool get isUnassigned => !isCounseling && !isGynocheckup;
  String get consultationLabel => isCounseling ? 'Counseling' : (isGynocheckup ? 'Gynocheckup' : 'Unassigned');
  String get treatmentLabel => consultationLabel;

  /// Returns the station/stage name matching [visitDate] (e.g. 'Treatment Date',
  /// 'Conclusion Date', 'Follow-Up Date'), or null if [visitDate] is custom.
  String? visitDateSourceLabel({DateTime? intakeDate}) {
    bool sameDay(DateTime a, DateTime b) {
      final na = NepaliDateHelper.normalizeNepalCalendarDate(a);
      final nb = NepaliDateHelper.normalizeNepalCalendarDate(b);
      return na.year == nb.year && na.month == nb.month && na.day == nb.day;
    }

    if (isFollowUp) return 'Follow-Up Date';
    final candidates = <(String, DateTime?)>[
      ('Treatment Date', treatmentDate),
      ('Conclusion Date', conclusionDate),
      ('Exam Date', examDate),
      ('Lab Date', labTestDate),
      ('Outtake Date', outtakeDate),
      ('Anamnesis Date', anamnesisDate),
      ('Intake Date', intakeDate),
    ];
    for (final (label, dt) in candidates) {
      if (dt != null && sameDay(visitDate, dt)) {
        return label;
      }
    }
    return null;
  }

  /// Ordered list of all populated station dates on this visit.
  List<({String label, DateTime date})> get recordedStationDates => [
        if (anamnesisDate != null) (label: '1. Anamnesis', date: anamnesisDate!),
        if (examDate != null) (label: '2. Exam', date: examDate!),
        if (labTestDate != null) (label: '3. Lab Test', date: labTestDate!),
        if (conclusionDate != null) (label: '4. Conclusion', date: conclusionDate!),
        if (treatmentDate != null) (label: '5. Treatment', date: treatmentDate!),
        if (outtakeDate != null) (label: '6. Outtake', date: outtakeDate!),
      ];

  String? get normalizedCustomMedication =>
      ClinicalConstants.normalizeCustomMedication(customMedication);

  List<String> get deduplicatedFormularyMedications =>
      ClinicalConstants.deduplicateFormularyMedications(medications, customMedication);

  List<String> get uniqueAllMedications =>
      ClinicalConstants.combineUniqueMedications(medications, customMedication);

  String get formattedPessarySize => ClinicalConstants.formatPessarySize(pessarySize);

  static String _encodeListColumn(List<String> items) {
    final cleaned = items.map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
    if (cleaned.isEmpty) return '';
    if (cleaned.any((e) => e.contains(',') || e.startsWith('['))) {
      return jsonEncode(cleaned);
    }
    return cleaned.join(',');
  }

  static List<String> _decodeListColumn(dynamic raw, {List<String> Function(String)? splitter}) {
    if (raw == null) return [];
    if (raw is List) {
      return raw.map((e) => e.toString().trim()).where((e) => e.isNotEmpty).toList();
    }
    final str = raw.toString().trim();
    if (str.isEmpty) return [];
    if (str.startsWith('[')) {
      try {
        final decoded = jsonDecode(str);
        if (decoded is List) {
          return decoded.map((e) => e.toString().trim()).where((e) => e.isNotEmpty).toList();
        }
      } catch (_) {}
    }
    final parts = splitter != null ? splitter(str) : str.split(',');
    return parts.map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
  }

  /// True when this visit contains at least one recorded clinical finding
  /// (Stations 1–6 or clinician attribution), distinguishing genuine clinical
  /// visits from blank/demographics-only placeholders.
  bool get hasAnyClinicalData {
    if (deliveries != null || livingChildren != null || abortions != null) return true;
    final complaintsList = anamnesisComplaints['clinicalComplaints'];
    if (complaintsList is List && complaintsList.any((e) => e.toString().trim().isNotEmpty)) {
      return true;
    }
    for (final entry in anamnesisComplaints.entries) {
      if (entry.key == 'clinicalComplaints' || entry.key == 'complaintsDuration') continue;
      if (entry.value is Map && ClinicalConstants.hasMeaningfulComplaintDetail(entry.value as Map)) {
        return true;
      }
    }
    return hasStation2To6ClinicalData;
  }

  /// True when this visit contains actual Page 2 (Stations 2–6) clinical assessment data.
  bool get hasStation2To6ClinicalData {
    bool hasStr(String? s) => s != null && s.trim().isNotEmpty;
    return uterusInside != null ||
        hasStr(vulvaRemarks) ||
        hasStr(vaginaRemarks) ||
        hasStr(cervixRemarks) ||
        hasStr(uterusRemarks) ||
        hasStr(pelvicFloorTone) ||
        popAnteriorStage != null ||
        popMiddleStage != null ||
        popPosteriorStage != null ||
        highestPopStage != null ||
        hasStr(urineTest) ||
        hasStr(pregnancyTest) ||
        systolicBp != null ||
        diastolicBp != null ||
        pulse != null ||
        spo2 != null ||
        glucose != null ||
        hasStr(ecgNotes) ||
        diagnoses.any((d) => d.trim().isNotEmpty) ||
        counseling.any((c) => c.trim().isNotEmpty) ||
        hasStr(pessaryType) ||
        hasStr(pessarySize) ||
        hasStr(surgicalReferral) ||
        medications.any((m) => m.trim().isNotEmpty) ||
        hasStr(customMedication) ||
        followUpNeeded ||
        hasStr(followUpDestination) ||
        hasStr(outtakeNotes) ||
        isFollowUp ||
        hasStr(followUpNotes) ||
        surgeryDone ||
        hasStr(surgeryType) ||
        hasStr(primaryDoctorName) ||
        attendingDoctorNames.any((d) => d.trim().isNotEmpty) ||
        hasStr(primaryNurseName) ||
        attendingNurseNames.any((n) => n.trim().isNotEmpty);
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'patient_id': patientId,
      'camp_id': campId,
      'visit_date': NepaliDateHelper.formatCalendarDateForStorage(visitDate),
      'anamnesis_date': anamnesisDate != null ? NepaliDateHelper.formatCalendarDateForStorage(anamnesisDate!) : null,
      'exam_date': examDate != null ? NepaliDateHelper.formatCalendarDateForStorage(examDate!) : null,
      'lab_test_date': labTestDate != null ? NepaliDateHelper.formatCalendarDateForStorage(labTestDate!) : null,
      'conclusion_date': conclusionDate != null ? NepaliDateHelper.formatCalendarDateForStorage(conclusionDate!) : null,
      'treatment_date': treatmentDate != null ? NepaliDateHelper.formatCalendarDateForStorage(treatmentDate!) : null,
      'outtake_date': outtakeDate != null ? NepaliDateHelper.formatCalendarDateForStorage(outtakeDate!) : null,
      'deliveries': deliveries,
      'living_children': livingChildren,
      'abortions': abortions,
      'anamnesis_json': jsonEncode(anamnesisComplaints),
      'uterus_inside': uterusInside == null ? null : (uterusInside! ? 1 : 0),
      'vulva_remarks': vulvaRemarks,
      'vagina_remarks': vaginaRemarks,
      'cervix_remarks': cervixRemarks,
      'uterus_remarks': uterusRemarks,
      'pelvic_floor_tone': pelvicFloorTone,
      'pop_anterior_stage': popAnteriorStage,
      'pop_middle_stage': popMiddleStage,
      'pop_posterior_stage': popPosteriorStage,
      'highest_pop_stage': highestPopStage,
      'urine_test': urineTest,
      'pregnancy_test': pregnancyTest,
      'systolic_bp': systolicBp,
      'diastolic_bp': diastolicBp,
      'pulse': pulse,
      'spo2': spo2,
      'glucose': glucose,
      'ecg_notes': ecgNotes,
      'diagnoses': _encodeListColumn(diagnoses),
      'counseling': _encodeListColumn(counseling),
      'pessary_type': pessaryType,
      'pessary_size': pessarySize,
      'surgical_referral': surgicalReferral,
      'medications': _encodeListColumn(medications),
      'custom_medication': customMedication,
      'treatment_level': PatientModel.normalizeTreatmentLevel(treatmentLevel),
      'follow_up_needed': followUpNeeded ? 1 : 0,
      'follow_up_destination': followUpDestination,
      'outtake_notes': outtakeNotes,
      'is_follow_up': isFollowUp ? 1 : 0,
      'follow_up_notes': followUpNotes,
      'surgery_done': surgeryDone ? 1 : 0,
      'surgery_type': surgeryType,
      'attending_doctor_names': _encodeListColumn(attendingDoctorNames),
      'primary_doctor_name': (primaryDoctorName?.trim().isNotEmpty == true) ? primaryDoctorName!.trim() : null,
      'attending_nurse_names': _encodeListColumn(attendingNurseNames),
      'primary_nurse_name': (primaryNurseName?.trim().isNotEmpty == true) ? primaryNurseName!.trim() : null,
      'created_at': createdAt.toUtc().toIso8601String(),
      'updated_at': updatedAt?.toUtc().toIso8601String(),
      'created_by_user_id': createdByUserId,
      'tenant_id': tenantId,
      'is_synced': isSynced ? 1 : 0,
    };
  }

  factory ClinicalVisitModel.fromMap(Map<String, dynamic> map) {
    Map<String, dynamic> complaints = {};
    if (map['anamnesis_json'] != null && (map['anamnesis_json'] as String).isNotEmpty) {
      try {
        complaints = jsonDecode(map['anamnesis_json'] as String) as Map<String, dynamic>;
      } catch (_) {}
    }

    return ClinicalVisitModel(
      id: map['id'] as String,
      patientId: map['patient_id'] as String,
      campId: map['camp_id'] as String,
      visitDate: NepaliDateHelper.parseStoredCalendarDate(map['visit_date']) ?? DateTime.now(),
      anamnesisDate: NepaliDateHelper.parseStoredCalendarDate(map['anamnesis_date']),
      examDate: NepaliDateHelper.parseStoredCalendarDate(map['exam_date']),
      labTestDate: NepaliDateHelper.parseStoredCalendarDate(map['lab_test_date']),
      conclusionDate: NepaliDateHelper.parseStoredCalendarDate(map['conclusion_date']),
      treatmentDate: NepaliDateHelper.parseStoredCalendarDate(map['treatment_date']),
      outtakeDate: NepaliDateHelper.parseStoredCalendarDate(map['outtake_date']),
      deliveries: map['deliveries'] as int?,
      livingChildren: map['living_children'] as int?,
      abortions: map['abortions'] as int?,
      anamnesisComplaints: complaints,
      uterusInside: map['uterus_inside'] == null
          ? null
          : ((map['uterus_inside'] is int)
              ? (map['uterus_inside'] as int) == 1
              : (map['uterus_inside'] as bool?)),
      vulvaRemarks: map['vulva_remarks'] as String?,
      vaginaRemarks: map['vagina_remarks'] as String?,
      cervixRemarks: map['cervix_remarks'] as String?,
      uterusRemarks: map['uterus_remarks'] as String?,
      pelvicFloorTone: (map['pelvic_floor_tone'] as String?)?.trim().isNotEmpty == true
          ? (map['pelvic_floor_tone'] as String).trim()
          : null,
      popAnteriorStage: (map['pop_anterior_stage'] as num?)?.toInt(),
      popMiddleStage: (map['pop_middle_stage'] as num?)?.toInt(),
      popPosteriorStage: (map['pop_posterior_stage'] as num?)?.toInt(),
      highestPopStage: (map['highest_pop_stage'] as num?)?.toInt(),
      urineTest: map['urine_test'] as String?,
      pregnancyTest: map['pregnancy_test'] as String?,
      systolicBp: map['systolic_bp'] as int?,
      diastolicBp: map['diastolic_bp'] as int?,
      pulse: map['pulse'] as int?,
      spo2: map['spo2'] as int?,
      glucose: map['glucose'] as int?,
      ecgNotes: map['ecg_notes'] as String?,
      diagnoses: _decodeListColumn(map['diagnoses']),
      counseling: _decodeListColumn(map['counseling']),
      pessaryType: map['pessary_type'] as String?,
      pessarySize: map['pessary_size'] as String?,
      surgicalReferral: map['surgical_referral'] as String?,
      medications: _decodeListColumn(map['medications']),
      customMedication: map['custom_medication'] as String?,
      treatmentLevel: PatientModel.normalizeTreatmentLevel(map['treatment_level'] as String?),
      followUpNeeded: (map['follow_up_needed'] is int)
          ? (map['follow_up_needed'] as int) == 1
          : (map['follow_up_needed'] as bool? ?? false),
      followUpDestination: map['follow_up_destination'] as String?,
      outtakeNotes: map['outtake_notes'] as String?,
      isFollowUp: (map['is_follow_up'] is int)
          ? (map['is_follow_up'] as int) == 1
          : (map['is_follow_up'] as bool? ?? false),
      followUpNotes: map['follow_up_notes'] as String?,
      surgeryDone: (map['surgery_done'] is int)
          ? (map['surgery_done'] as int) == 1
          : (map['surgery_done'] as bool? ?? false),
      surgeryType: map['surgery_type'] as String?,
      attendingDoctorNames: () {
        final list = _decodeListColumn(map['attending_doctor_names'], splitter: DoctorProfile.splitList);
        if (list.isNotEmpty) return list;
        final prim = (map['primary_doctor_name'] as String?)?.trim() ?? '';
        return prim.isNotEmpty ? [prim] : const <String>[];
      }(),
      primaryDoctorName: (map['primary_doctor_name'] as String?)?.trim().isNotEmpty == true
          ? (map['primary_doctor_name'] as String).trim()
          : null,
      attendingNurseNames: () {
        final list = _decodeListColumn(map['attending_nurse_names'], splitter: NurseProfile.splitList);
        if (list.isNotEmpty) return list;
        final prim = (map['primary_nurse_name'] as String?)?.trim() ?? '';
        return prim.isNotEmpty ? [prim] : const <String>[];
      }(),
      primaryNurseName: (map['primary_nurse_name'] as String?)?.trim().isNotEmpty == true
          ? (map['primary_nurse_name'] as String).trim()
          : null,
      createdAt: DateTime.tryParse(map['created_at'] as String? ?? '') ?? DateTime.now(),
      updatedAt: map['updated_at'] != null ? DateTime.tryParse(map['updated_at'] as String) : null,
      createdByUserId: map['created_by_user_id'] as String? ?? '',
      tenantId: map['tenant_id'] as String? ?? 'tenant_default',
      isSynced: (map['is_synced'] is int)
          ? (map['is_synced'] as int) == 1
          : (map['is_synced'] as bool? ?? false),
    );
  }

  ClinicalVisitModel copyWith({
    String? id,
    String? patientId,
    String? campId,
    DateTime? visitDate,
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
    int? deliveries,
    int? livingChildren,
    int? abortions,
    Map<String, dynamic>? anamnesisComplaints,
    bool? uterusInside,
    bool clearUterusInside = false,
    String? vulvaRemarks,
    String? vaginaRemarks,
    String? cervixRemarks,
    String? uterusRemarks,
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
    String? pregnancyTest,
    int? systolicBp,
    int? diastolicBp,
    int? pulse,
    int? spo2,
    int? glucose,
    String? ecgNotes,
    List<String>? diagnoses,
    List<String>? counseling,
    String? pessaryType,
    String? pessarySize,
    String? surgicalReferral,
    List<String>? medications,
    String? customMedication,
    String? treatmentLevel,
    bool clearTreatmentLevel = false,
    bool? followUpNeeded,
    String? followUpDestination,
    String? outtakeNotes,
    bool? isFollowUp,
    String? followUpNotes,
    bool? surgeryDone,
    String? surgeryType,
    List<String>? attendingDoctorNames,
    String? primaryDoctorName,
    bool clearPrimaryDoctorName = false,
    List<String>? attendingNurseNames,
    String? primaryNurseName,
    bool clearPrimaryNurseName = false,
    DateTime? createdAt,
    DateTime? updatedAt,
    String? createdByUserId,
    String? tenantId,
    bool? isSynced,
  }) {
    return ClinicalVisitModel(
      id: id ?? this.id,
      patientId: patientId ?? this.patientId,
      campId: campId ?? this.campId,
      visitDate: visitDate ?? this.visitDate,
      anamnesisDate: clearAnamnesisDate ? null : (anamnesisDate ?? this.anamnesisDate),
      examDate: clearExamDate ? null : (examDate ?? this.examDate),
      labTestDate: clearLabTestDate ? null : (labTestDate ?? this.labTestDate),
      conclusionDate: clearConclusionDate ? null : (conclusionDate ?? this.conclusionDate),
      treatmentDate: clearTreatmentDate ? null : (treatmentDate ?? this.treatmentDate),
      outtakeDate: clearOuttakeDate ? null : (outtakeDate ?? this.outtakeDate),
      deliveries: deliveries ?? this.deliveries,
      livingChildren: livingChildren ?? this.livingChildren,
      abortions: abortions ?? this.abortions,
      anamnesisComplaints: anamnesisComplaints ?? this.anamnesisComplaints,
      uterusInside: clearUterusInside ? null : (uterusInside ?? this.uterusInside),
      vulvaRemarks: vulvaRemarks ?? this.vulvaRemarks,
      vaginaRemarks: vaginaRemarks ?? this.vaginaRemarks,
      cervixRemarks: cervixRemarks ?? this.cervixRemarks,
      uterusRemarks: uterusRemarks ?? this.uterusRemarks,
      pelvicFloorTone: clearPelvicFloorTone ? null : (pelvicFloorTone ?? this.pelvicFloorTone),
      popAnteriorStage: clearPopAnteriorStage ? null : (popAnteriorStage ?? this.popAnteriorStage),
      popMiddleStage: clearPopMiddleStage ? null : (popMiddleStage ?? this.popMiddleStage),
      popPosteriorStage: clearPopPosteriorStage ? null : (popPosteriorStage ?? this.popPosteriorStage),
      highestPopStage: clearHighestPopStage ? null : (highestPopStage ?? this.highestPopStage),
      urineTest: urineTest ?? this.urineTest,
      pregnancyTest: pregnancyTest ?? this.pregnancyTest,
      systolicBp: systolicBp ?? this.systolicBp,
      diastolicBp: diastolicBp ?? this.diastolicBp,
      pulse: pulse ?? this.pulse,
      spo2: spo2 ?? this.spo2,
      glucose: glucose ?? this.glucose,
      ecgNotes: ecgNotes ?? this.ecgNotes,
      diagnoses: diagnoses ?? this.diagnoses,
      counseling: counseling ?? this.counseling,
      pessaryType: pessaryType ?? this.pessaryType,
      pessarySize: pessarySize ?? this.pessarySize,
      surgicalReferral: surgicalReferral ?? this.surgicalReferral,
      medications: medications ?? this.medications,
      customMedication: customMedication ?? this.customMedication,
      treatmentLevel: clearTreatmentLevel ? null : (treatmentLevel != null ? PatientModel.normalizeTreatmentLevel(treatmentLevel) : this.treatmentLevel),
      followUpNeeded: followUpNeeded ?? this.followUpNeeded,
      followUpDestination: followUpDestination ?? this.followUpDestination,
      outtakeNotes: outtakeNotes ?? this.outtakeNotes,
      isFollowUp: isFollowUp ?? this.isFollowUp,
      followUpNotes: followUpNotes ?? this.followUpNotes,
      surgeryDone: surgeryDone ?? this.surgeryDone,
      surgeryType: surgeryType ?? this.surgeryType,
      attendingDoctorNames: attendingDoctorNames ?? this.attendingDoctorNames,
      primaryDoctorName: clearPrimaryDoctorName ? null : (primaryDoctorName ?? this.primaryDoctorName),
      attendingNurseNames: attendingNurseNames ?? this.attendingNurseNames,
      primaryNurseName: clearPrimaryNurseName ? null : (primaryNurseName ?? this.primaryNurseName),
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      createdByUserId: createdByUserId ?? this.createdByUserId,
      tenantId: tenantId ?? this.tenantId,
      isSynced: isSynced ?? this.isSynced,
    );
  }
}
