import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/constants/nepal_geodata.dart';
import '../core/services/duplicate_detection_service.dart';
import '../models/patient_model.dart';
import '../repositories/patient_repository.dart';

export '../repositories/patient_repository.dart' show PatientRepositoryVisitIsolationX;

class PatientRegistrationState {
  final String? patientId;
  final String firstName;
  final String surname;
  final int? age;
  final String mobile;
  final String province;
  final String district;
  final String municipality;
  final String ward;
  final String spouseOrFatherName;
  final String relationshipType;
  final String? contactPerson;
  final String? contactMobile;
  final String maritalStatus;
  final int? maritalAge;
  final List<String> selectedReasons;
  final String? treatmentLevel;
  final bool consentTreatment;
  final bool consentStoreMedicalInfo;

  final DuplicateCheckResult duplicateResult;
  final bool isSubmitting;
  final String? errorMessage;
  final PatientModel? registeredPatient;
  final String? editingPatientUuid;
  final DateTime? intakeDate;

  const PatientRegistrationState({
    this.patientId,
    this.intakeDate,
    this.firstName = '',
    this.surname = '',
    this.age,
    this.mobile = '',
    this.province = 'Bagmati',
    this.district = '',
    this.municipality = '',
    this.ward = '',
    this.spouseOrFatherName = '',
    this.relationshipType = 'Husband',
    this.contactPerson,
    this.contactMobile,
    this.maritalStatus = 'married',
    this.maritalAge,
    this.selectedReasons = const [],
    this.treatmentLevel,
    this.consentTreatment = true,
    this.consentStoreMedicalInfo = true,
    this.duplicateResult = const DuplicateCheckResult.none(),
    this.isSubmitting = false,
    this.errorMessage,
    this.registeredPatient,
    this.editingPatientUuid,
  });


  String? get validationError {
    if (firstName.trim().isEmpty) return 'First name is required (पहिलो नाम अनिवार्य छ).';
    if (firstName.trim().length < 2) return 'First name must be at least 2 characters.';
    if (surname.trim().isEmpty) return 'Surname is required (थर अनिवार्य छ).';
    if (surname.trim().length < 2) return 'Surname must be at least 2 characters.';
    if (age == null) return 'Age is required (उमेर अनिवार्य छ).';
    if (age! <= 0 || age! > 120) return 'Please enter a valid age between 1 and 120.';
    if (ward.trim().isEmpty) return 'Ward is required (वडा नं अनिवार्य छ).';
    if (mobile.trim().isNotEmpty && !RegExp(r'^\d{10}$').hasMatch(mobile.trim())) {
      return 'Mobile number must be exactly 10 digits (e.g. 9841234567).';
    }
    if (contactMobile != null && contactMobile!.trim().isNotEmpty && !RegExp(r'^\d{10}$').hasMatch(contactMobile!.trim())) {
      return 'Emergency contact mobile must be exactly 10 digits.';
    }
    if (spouseOrFatherName.trim().isNotEmpty && spouseOrFatherName.trim().length < 2) {
      return 'Guardian/Spouse name must be at least 2 characters.';
    }
    if (!consentTreatment || !consentStoreMedicalInfo) {
      return 'Patient consent is required to proceed with registration (उपचारको सहमति अनिवार्य छ).';
    }
    return null;
  }

  bool get isValid => validationError == null;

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

  PatientRegistrationState copyWith({
    String? patientId,
    bool clearPatientId = false,
    DateTime? intakeDate,
    bool clearIntakeDate = false,
    String? firstName,
    String? surname,
    int? age,
    bool clearAge = false,
    String? mobile,
    String? province,
    String? district,
    String? municipality,
    String? ward,
    String? spouseOrFatherName,
    String? relationshipType,
    String? contactPerson,
    String? contactMobile,
    String? maritalStatus,
    int? maritalAge,
    bool clearMaritalAge = false,
    List<String>? selectedReasons,
    String? treatmentLevel,
    bool clearTreatmentLevel = false,
    bool? consentTreatment,
    bool? consentStoreMedicalInfo,
    DuplicateCheckResult? duplicateResult,
    bool? isSubmitting,
    String? errorMessage,
    PatientModel? registeredPatient,
    bool clearRegistered = false,
    String? editingPatientUuid,
    bool clearEditingPatientUuid = false,
  }) {
    return PatientRegistrationState(
      patientId: clearPatientId ? null : (patientId ?? this.patientId),
      intakeDate: clearIntakeDate ? null : (intakeDate ?? this.intakeDate),
      firstName: firstName ?? this.firstName,
      surname: surname ?? this.surname,
      age: clearAge ? null : (age ?? this.age),
      mobile: mobile ?? this.mobile,
      province: province ?? this.province,
      district: district ?? this.district,
      municipality: municipality ?? this.municipality,
      ward: ward ?? this.ward,
      spouseOrFatherName: spouseOrFatherName ?? this.spouseOrFatherName,
      relationshipType: relationshipType ?? this.relationshipType,
      contactPerson: contactPerson ?? this.contactPerson,
      contactMobile: contactMobile ?? this.contactMobile,
      maritalStatus: maritalStatus ?? this.maritalStatus,
      maritalAge: clearMaritalAge ? null : (maritalAge ?? this.maritalAge),
      selectedReasons: selectedReasons ?? this.selectedReasons,
      treatmentLevel: clearTreatmentLevel ? null : (treatmentLevel != null ? PatientModel.normalizeTreatmentLevel(treatmentLevel) : this.treatmentLevel),
      consentTreatment: consentTreatment ?? this.consentTreatment,
      consentStoreMedicalInfo: consentStoreMedicalInfo ?? this.consentStoreMedicalInfo,
      duplicateResult: duplicateResult ?? this.duplicateResult,
      isSubmitting: isSubmitting ?? this.isSubmitting,
      errorMessage: errorMessage,
      registeredPatient: clearRegistered ? null : (registeredPatient ?? this.registeredPatient),
      editingPatientUuid: clearEditingPatientUuid ? null : (editingPatientUuid ?? this.editingPatientUuid),
    );
  }
}

class PatientRegistrationViewModel extends StateNotifier<PatientRegistrationState> {
  final IPatientRepository _patientRepository;

  PatientRegistrationViewModel(this._patientRepository)
      : super(const PatientRegistrationState());

  void updateField({
    String? patientId,
    bool clearPatientId = false,
    String? firstName,
    String? surname,
    int? age,
    bool clearAge = false,
    String? mobile,
    String? province,
    String? district,
    String? municipality,
    String? ward,
    String? spouseOrFatherName,
    String? relationshipType,
    String? contactPerson,
    String? contactMobile,
    String? maritalStatus,
    int? maritalAge,
    bool clearMaritalAge = false,
    DateTime? intakeDate,
    bool? consentTreatment,
    bool? consentStoreMedicalInfo,
  }) {
    String? resolvedRelation = relationshipType ?? state.relationshipType;
    if (maritalStatus != null && maritalStatus != state.maritalStatus) {
      if (maritalStatus == 'unmarried') {
        resolvedRelation = 'Father';
      } else if (maritalStatus == 'married' && state.relationshipType != 'Husband') {
        resolvedRelation = 'Husband';
      }
    }

    final shouldClearAge = clearMaritalAge || (maritalStatus == 'unmarried');

    state = state.copyWith(
      patientId: patientId,
      clearPatientId: clearPatientId,
      intakeDate: intakeDate,
      firstName: firstName,
      surname: surname,
      age: clearAge ? null : (age ?? state.age),
      clearAge: clearAge,
      mobile: mobile,
      province: province,
      district: district,
      municipality: municipality,
      ward: ward,
      spouseOrFatherName: spouseOrFatherName,
      relationshipType: resolvedRelation,
      contactPerson: contactPerson,
      contactMobile: contactMobile,
      maritalStatus: maritalStatus,
      maritalAge: shouldClearAge ? null : (maritalAge ?? state.maritalAge),
      clearMaritalAge: shouldClearAge,
      consentTreatment: consentTreatment,
      consentStoreMedicalInfo: consentStoreMedicalInfo,
    );
  }

  void setIntakeDate(DateTime? date) {
    state = state.copyWith(intakeDate: date);
  }

  void setPatientId(String? id) {
    final clean = id?.trim();
    state = state.copyWith(
      patientId: clean,
      clearPatientId: clean == null || clean.isEmpty,
    );
  }

  void toggleReason(String reason) {
    final list = List<String>.from(state.selectedReasons);
    final targetNorm = reason.trim().toLowerCase().replaceAll('_', ' ');
    final index = list.indexWhere((r) => r.trim().toLowerCase().replaceAll('_', ' ') == targetNorm);
    if (index != -1) {
      list.removeAt(index);
    } else {
      list.add(reason);
    }
    state = state.copyWith(selectedReasons: list);
  }

  void setTreatmentLevel(String? level) {
    final norm = PatientModel.normalizeTreatmentLevel(level);
    state = state.copyWith(treatmentLevel: norm, clearTreatmentLevel: norm == null);
  }

  Future<void> runLiveDuplicateCheck(String campId) async {
    if (state.firstName.trim().isEmpty || state.surname.trim().isEmpty || state.age == null) {
      state = state.copyWith(duplicateResult: const DuplicateCheckResult.none());
      return;
    }

    try {
      final result = await _patientRepository.checkDuplicate(
        campId: campId,
        firstName: state.firstName,
        surname: state.surname,
        age: state.age!,
        mobile: state.mobile,
        ward: state.ward,
        spouseOrFatherName: state.spouseOrFatherName,
        maritalStatus: state.maritalStatus,
        excludePatientUuid: state.editingPatientUuid,
      );

      if (!mounted) return;
      state = state.copyWith(duplicateResult: result);
    } catch (e) {
      debugPrint('[PatientRegVM] duplicate check error: $e');
    }
  }

  Future<PatientModel?> submitRegistration({
    required String campId,
    required String campCode,
    required String staffUserId,
    required String staffUserName,
    required String staffUserRole,
    required String deviceId,
    String tenantId = 'default_tenant',
  }) async {
    if (!state.isValid) {
      state = state.copyWith(errorMessage: state.validationError ?? 'Please fill in required fields properly.');
      return null;
    }

    state = state.copyWith(isSubmitting: true, errorMessage: null);

    try {
      final normalizedId = PatientModel.normalizePatientId(
        rawInput: state.patientId ?? '',
        campCode: campCode,
      );

      final patient = PatientModel(
        id: '', // Generated by repo
        patientId: normalizedId, // Pre-assigned token or auto formatted sequentially by repo if empty
        campId: campId,
        campCode: campCode,
        tenantId: tenantId,
        intakeDate: state.intakeDate ?? DateTime.now(),
        firstName: state.firstName.trim(),
        surname: state.surname.trim(),
        age: state.age!,
        spouseOrFatherName: state.spouseOrFatherName.trim(),
        relationshipType: state.relationshipType,
        mobile: state.mobile.trim(),
        province: state.province.trim(),
        district: state.district.trim(),
        municipality: state.municipality.trim(),
        ward: state.ward.trim(),
        contactPerson: state.contactPerson?.trim(),
        contactMobile: state.contactMobile?.trim(),
        maritalStatus: state.maritalStatus,
        maritalAge: state.maritalAge,
        reasonsForVisit: state.selectedReasons,
        treatmentLevel: state.treatmentLevel,
        consentTreatment: state.consentTreatment,
        consentStoreMedicalInfo: state.consentStoreMedicalInfo,
        createdAt: DateTime.now(),
        createdByUserId: staffUserId,
        createdByDeviceId: deviceId,
      );

      final registered = await _patientRepository.registerPatient(
        patient,
        createdByUserId: staffUserId,
        createdByUserName: staffUserName,
        createdByUserRole: staffUserRole,
        deviceId: deviceId,
      );

      if (!mounted) return registered;
      state = PatientRegistrationState(
        province: state.province,
        district: state.district,
        municipality: state.municipality,
        ward: state.ward,
        isSubmitting: false,
        registeredPatient: registered,
      );

      return registered;
    } catch (e) {
      if (!mounted) return null;
      state = state.copyWith(
        isSubmitting: false,
        errorMessage: 'Registration failed: $e',
      );
      return null;
    }
  }

  void loadPatientForEditing(PatientModel patient) {
    final derivedProvince = patient.province.trim().isNotEmpty
        ? patient.province.trim()
        : NepalGeodata.provinceOf(patient.district);
    state = PatientRegistrationState(
      patientId: patient.patientId,
      intakeDate: patient.intakeDate,
      firstName: patient.firstName,
      surname: patient.surname,
      age: patient.age > 0 ? patient.age : null,
      mobile: patient.mobile,
      province: derivedProvince.isNotEmpty ? derivedProvince : 'Bagmati',
      district: patient.district,
      municipality: patient.municipality,
      ward: patient.ward,
      spouseOrFatherName: patient.spouseOrFatherName ?? '',
      relationshipType: patient.relationshipType ??
          (patient.age > 0 && patient.age < 20 ? 'Father' : 'Husband'),
      contactPerson: patient.contactPerson,
      contactMobile: patient.contactMobile,
      maritalStatus: patient.maritalStatus,
      maritalAge: patient.maritalAge,
      selectedReasons: List<String>.from(patient.reasonsForVisit),
      treatmentLevel: PatientModel.normalizeTreatmentLevel(patient.treatmentLevel),
      consentTreatment: patient.consentTreatment,
      consentStoreMedicalInfo: patient.consentStoreMedicalInfo,
      registeredPatient: patient,
      editingPatientUuid: patient.id.trim().isNotEmpty ? patient.id : null,
    );
  }

  Future<PatientModel?> submitUpdate({
    required PatientModel originalPatient,
    required String staffUserId,
    required String staffUserName,
    required String staffUserRole,
    required String deviceId,
  }) async {
    if (!state.isValid) {
      state = state.copyWith(errorMessage: state.validationError ?? 'Please fill in required fields properly.');
      return null;
    }

    state = state.copyWith(isSubmitting: true, errorMessage: null);

    try {
      final rawInputId = state.patientId?.trim() ?? '';
      final normalizedId = rawInputId.isNotEmpty
          ? PatientModel.normalizePatientId(
              rawInput: rawInputId,
              campCode: originalPatient.campCode,
            )
          : originalPatient.patientId;
      final effectivePatientId =
          normalizedId.isNotEmpty ? normalizedId : originalPatient.patientId;

      if (effectivePatientId.toLowerCase() !=
          originalPatient.patientId.trim().toLowerCase()) {
        final existingOwner =
            await _patientRepository.getPatientByPatientId(effectivePatientId);
        if (existingOwner != null && existingOwner.id != originalPatient.id) {
          if (!mounted) return null;
          state = state.copyWith(
            isSubmitting: false,
            errorMessage:
                'Patient Token ID "$effectivePatientId" is already assigned to ${existingOwner.fullName}.',
          );
          return null;
        }
      }

      final updatedPatient = originalPatient.copyWith(
        patientId: effectivePatientId,
        intakeDate: state.intakeDate ?? originalPatient.intakeDate,
        firstName: state.firstName.trim().toUpperCase(),
        surname: state.surname.trim().toUpperCase(),
        age: state.age,
        spouseOrFatherName: state.spouseOrFatherName.trim().toUpperCase(),
        relationshipType: state.relationshipType,
        mobile: state.mobile.trim(),
        province: state.province.trim(),
        district: state.district.trim(),
        municipality: state.municipality.trim(),
        ward: state.ward.trim(),
        contactPerson: state.contactPerson?.trim().toUpperCase(),
        contactMobile: state.contactMobile?.trim(),
        maritalStatus: state.maritalStatus,
        maritalAge: state.maritalAge,
        clearMaritalAge: state.maritalAge == null,
        reasonsForVisit: state.selectedReasons,
        treatmentLevel: state.treatmentLevel,
        clearTreatmentLevel: state.treatmentLevel == null || state.treatmentLevel!.isEmpty,
        consentTreatment: state.consentTreatment,
        consentStoreMedicalInfo: state.consentStoreMedicalInfo,
        updatedAt: DateTime.now(),
      );

      final result = await _patientRepository.updatePatient(
        updatedPatient,
        updatedByUserId: staffUserId,
        updatedByUserName: staffUserName,
        updatedByUserRole: staffUserRole,
        deviceId: deviceId,
      );

      if (!mounted) return result;
      state = state.copyWith(
        isSubmitting: false,
        registeredPatient: result,
      );

      return result;
    } catch (e) {
      if (!mounted) return null;
      state = state.copyWith(
        isSubmitting: false,
        errorMessage: 'Update failed: $e',
      );
      return null;
    }
  }

  void reset({String province = 'Bagmati', String district = '', String municipality = '', String ward = '', DateTime? intakeDate}) {
    state = PatientRegistrationState(
      province: province,
      district: district,
      municipality: municipality,
      ward: ward,
      intakeDate: intakeDate,
    );
  }
}

final patientRepositoryProvider = Provider<IPatientRepository>((ref) {
  return PatientRepository();
});

final patientRegistrationProvider =
    StateNotifierProvider.autoDispose<PatientRegistrationViewModel, PatientRegistrationState>((ref) {
  final repo = ref.watch(patientRepositoryProvider);
  return PatientRegistrationViewModel(repo);
});
