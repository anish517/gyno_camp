import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/constants/clinical_constants.dart';
import '../models/doctor_profile.dart';
import '../models/nurse_profile.dart';
import '../models/patient_model.dart';
import '../repositories/patient_repository.dart';
import '../repositories/reporting_repository.dart';
import 'patient_registration_viewmodel.dart';

class PatientFilterCriteria {
  final String? campId; // null or 'all'
  final int? minAge;
  final int? maxAge;
  final bool onlyUnspecifiedAge; // true when filtering blank/0 OCR ages
  final String? district;
  final String? province;
  final String? municipality;
  final String? maritalStatus; // 'all', 'married', 'unmarried', 'widow', 'divorced', 'unspecified'
  final String? disease; // diagnosis label/code or 'unrecorded'
  final String? surgeryDone; // 'all', 'yes', 'no'
  final String? surgicalReferral; // 'all', 'any', 'none', or specific referral hospital
  final String? surgeryType; // 'Open surgery', 'Laparoscopy', 'Vaginal route'
  final String? popStage; // 'all', '0', '1', '2', '3', '4', '2+', '3+', 'unrecorded'
  final String? visitReason; // Page 1 Reason for Visit key or 'unrecorded'
  final List<String> visitReasonAliases; // Master Lookup aliases for visitReason
  final String? chiefComplaint; // Station 1 Chief Clinical Complaint key or 'unrecorded'
  final List<String> chiefComplaintAliases; // Master Lookup aliases for chiefComplaint
  final String? clinicalIntake; // 'all', 'completed', 'pending', 'followup'
  final String? treatmentLevel; // 'all', 'counseling', 'gyno_checkup', 'unassigned'
  final String? doctor; // 'all', 'unassigned', or specific doctor name
  final String? nurse; // 'all', 'unassigned', or specific nurse name
  final Map<String, List<String>> campDoctorsMap; // campId -> doctorNames list

  const PatientFilterCriteria({
    this.campId,
    this.minAge,
    this.maxAge,
    this.onlyUnspecifiedAge = false,
    this.district,
    this.province,
    this.municipality,
    this.maritalStatus,
    this.disease,
    this.surgeryDone,
    this.surgicalReferral,
    this.surgeryType,
    this.popStage,
    this.visitReason,
    this.visitReasonAliases = const [],
    this.chiefComplaint,
    this.chiefComplaintAliases = const [],
    this.clinicalIntake,
    this.treatmentLevel,
    this.doctor,
    this.nurse,
    this.campDoctorsMap = const {},
  });

  bool get hasActiveFilters =>
      minAge != null ||
      maxAge != null ||
      onlyUnspecifiedAge ||
      (district != null && district!.trim().isNotEmpty && district != 'all') ||
      (province != null && province!.trim().isNotEmpty && province != 'all') ||
      (municipality != null && municipality!.trim().isNotEmpty && municipality != 'all') ||
      (maritalStatus != null && maritalStatus != 'all') ||
      (disease != null && disease!.trim().isNotEmpty && disease != 'all') ||
      (surgeryDone != null && surgeryDone != 'all') ||
      (surgicalReferral != null && surgicalReferral!.trim().isNotEmpty && surgicalReferral != 'all') ||
      (surgeryType != null && surgeryType!.trim().isNotEmpty && surgeryType != 'all') ||
      (popStage != null && popStage != 'all') ||
      (visitReason != null && visitReason!.trim().isNotEmpty && visitReason != 'all') ||
      (chiefComplaint != null && chiefComplaint!.trim().isNotEmpty && chiefComplaint != 'all') ||
      (clinicalIntake != null && clinicalIntake != 'all') ||
      (treatmentLevel != null && treatmentLevel != 'all' && treatmentLevel!.trim().isNotEmpty) ||
      (doctor != null && doctor != 'all' && doctor!.trim().isNotEmpty) ||
      (nurse != null && nurse != 'all' && nurse!.trim().isNotEmpty);

  int get activeFilterCount {
    int count = 0;
    if (minAge != null || maxAge != null || onlyUnspecifiedAge) count++;
    if (district != null && district!.trim().isNotEmpty && district != 'all') count++;
    if (province != null && province!.trim().isNotEmpty && province != 'all') count++;
    if (municipality != null && municipality!.trim().isNotEmpty && municipality != 'all') count++;
    if (maritalStatus != null && maritalStatus != 'all') count++;
    if (disease != null && disease!.trim().isNotEmpty && disease != 'all') count++;
    if (surgeryDone != null && surgeryDone != 'all') count++;
    if (surgicalReferral != null && surgicalReferral!.trim().isNotEmpty && surgicalReferral != 'all') count++;
    if (surgeryType != null && surgeryType!.trim().isNotEmpty && surgeryType != 'all') count++;
    if (popStage != null && popStage != 'all') count++;
    if (visitReason != null && visitReason!.trim().isNotEmpty && visitReason != 'all') count++;
    if (chiefComplaint != null && chiefComplaint!.trim().isNotEmpty && chiefComplaint != 'all') count++;
    if (clinicalIntake != null && clinicalIntake != 'all') count++;
    if (treatmentLevel != null && treatmentLevel != 'all' && treatmentLevel!.trim().isNotEmpty) count++;
    if (doctor != null && doctor != 'all' && doctor!.trim().isNotEmpty) count++;
    if (nurse != null && nurse != 'all' && nurse!.trim().isNotEmpty) count++;
    return count;
  }

  PatientFilterCriteria copyWith({
    String? campId,
    int? minAge,
    int? maxAge,
    bool? onlyUnspecifiedAge,
    String? district,
    String? province,
    String? municipality,
    String? maritalStatus,
    String? disease,
    String? surgeryDone,
    String? surgicalReferral,
    String? surgeryType,
    String? popStage,
    String? visitReason,
    List<String>? visitReasonAliases,
    String? chiefComplaint,
    List<String>? chiefComplaintAliases,
    String? clinicalIntake,
    String? treatmentLevel,
    String? doctor,
    String? nurse,
    Map<String, List<String>>? campDoctorsMap,
    bool clearMinAge = false,
    bool clearMaxAge = false,
    bool clearOnlyUnspecifiedAge = false,
    bool clearDistrict = false,
    bool clearProvince = false,
    bool clearMunicipality = false,
    bool clearMaritalStatus = false,
    bool clearDisease = false,
    bool clearSurgeryDone = false,
    bool clearSurgicalReferral = false,
    bool clearSurgeryType = false,
    bool clearPopStage = false,
    bool clearVisitReason = false,
    bool clearChiefComplaint = false,
    bool clearClinicalIntake = false,
    bool clearTreatmentLevel = false,
    bool clearDoctor = false,
    bool clearNurse = false,
  }) {
    return PatientFilterCriteria(
      campId: campId ?? this.campId,
      minAge: clearMinAge ? null : (minAge ?? this.minAge),
      maxAge: clearMaxAge ? null : (maxAge ?? this.maxAge),
      onlyUnspecifiedAge: clearOnlyUnspecifiedAge ? false : (onlyUnspecifiedAge ?? this.onlyUnspecifiedAge),
      district: clearDistrict ? null : (district ?? this.district),
      province: clearProvince ? null : (province ?? this.province),
      municipality: clearMunicipality ? null : (municipality ?? this.municipality),
      maritalStatus: clearMaritalStatus ? null : (maritalStatus ?? this.maritalStatus),
      disease: clearDisease ? null : (disease ?? this.disease),
      surgeryDone: clearSurgeryDone ? null : (surgeryDone ?? this.surgeryDone),
      surgicalReferral: clearSurgicalReferral ? null : (surgicalReferral ?? this.surgicalReferral),
      surgeryType: clearSurgeryType ? null : (surgeryType ?? this.surgeryType),
      popStage: clearPopStage ? null : (popStage ?? this.popStage),
      visitReason: clearVisitReason ? null : (visitReason ?? this.visitReason),
      visitReasonAliases: clearVisitReason ? const [] : (visitReasonAliases ?? this.visitReasonAliases),
      chiefComplaint: clearChiefComplaint ? null : (chiefComplaint ?? this.chiefComplaint),
      chiefComplaintAliases: clearChiefComplaint ? const [] : (chiefComplaintAliases ?? this.chiefComplaintAliases),
      clinicalIntake: clearClinicalIntake ? null : (clinicalIntake ?? this.clinicalIntake),
      treatmentLevel: clearTreatmentLevel ? null : (treatmentLevel ?? this.treatmentLevel),
      doctor: clearDoctor ? null : (doctor ?? this.doctor),
      nurse: clearNurse ? null : (nurse ?? this.nurse),
      campDoctorsMap: campDoctorsMap ?? this.campDoctorsMap,
    );
  }
}

class PatientListState {
  final bool isLoading;
  final bool hasLoaded;
  final String? loadedCampId;
  final String? errorMessage;
  final String searchQuery;
  final List<PatientModel> rawPatients;
  final List<PatientModel> patients;
  final PatientFilterCriteria filters;

  const PatientListState({
    this.isLoading = false,
    this.hasLoaded = false,
    this.loadedCampId,
    this.errorMessage,
    this.searchQuery = '',
    this.rawPatients = const [],
    this.patients = const [],
    this.filters = const PatientFilterCriteria(),
  });

  PatientListState copyWith({
    bool? isLoading,
    bool? hasLoaded,
    String? loadedCampId,
    bool clearLoadedCampId = false,
    String? errorMessage,
    String? searchQuery,
    List<PatientModel>? rawPatients,
    List<PatientModel>? patients,
    PatientFilterCriteria? filters,
  }) {
    return PatientListState(
      isLoading: isLoading ?? this.isLoading,
      hasLoaded: hasLoaded ?? this.hasLoaded,
      loadedCampId: clearLoadedCampId ? null : (loadedCampId ?? this.loadedCampId),
      errorMessage: errorMessage,
      searchQuery: searchQuery ?? this.searchQuery,
      rawPatients: rawPatients ?? this.rawPatients,
      patients: patients ?? this.patients,
      filters: filters ?? this.filters,
    );
  }
}

class PatientListViewModel extends StateNotifier<PatientListState> {
  final IPatientRepository _patientRepository;
  int _loadRequestId = 0;
  bool _isFetching = false;
  String? _inFlightCampId;
  List<String>? _allowedCampIds;

  PatientListViewModel(this._patientRepository) : super(const PatientListState());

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

  /// Canonical & word-boundary diagnosis matcher shared across Camp Patient Roll filters.
  /// Matches English/Nepali bilingual labels, short codes (e.g. 'candid', 'uti', 'pid'),
  /// and custom diagnoses without substring false positives (such as 'pid' matching 'rapid').
  static bool matchesDiagnosisFilter(String recordedDiagnosis, String filterDiagnosis) {
    final recNorm = recordedDiagnosis.trim().replaceAll('_', ' ');
    final filNorm = filterDiagnosis.trim().replaceAll('_', ' ');
    if (recNorm.isEmpty || filNorm.isEmpty) return false;
    if (ReportingRepository.diagnosisMatchesFilter(recNorm, filNorm)) return true;

    final dBase = ClinicalConstants.stripParentheses(recNorm).toLowerCase();
    final fBase = ClinicalConstants.stripParentheses(filNorm).toLowerCase();
    if (dBase.isEmpty || fBase.isEmpty) return false;
    if (dBase == fBase) return true;

    // Reverse whole-word match when recorded diagnosis is a >=4-char canonical root (e.g. 'candid' vs 'Candid Infection (कन्डिडा)')
    if (dBase.length >= 4) {
      final escapedD = RegExp.escape(dBase);
      if (RegExp('(^|[^a-z0-9])$escapedD(\$|[^a-z0-9])').hasMatch(fBase)) return true;
    }

    // Clinical acronym <-> expanded diagnosis synonym check
    for (final entry in _diagnosisAcronymSynonyms.entries) {
      final acronym = entry.key;
      final phrases = entry.value;
      final dIsAcronym = RegExp('(^|[^a-z0-9])${RegExp.escape(acronym)}(\$|[^a-z0-9])').hasMatch(dBase);
      final fIsAcronym = RegExp('(^|[^a-z0-9])${RegExp.escape(acronym)}(\$|[^a-z0-9])').hasMatch(fBase);
      final dIsPhrase = phrases.any((ph) => dBase.contains(ph) || recNorm.toLowerCase().contains(ph));
      final fIsPhrase = phrases.any((ph) => fBase.contains(ph) || filNorm.toLowerCase().contains(ph));
      if ((dIsAcronym && fIsPhrase) || (fIsAcronym && dIsPhrase)) {
        return true;
      }
    }
    return false;
  }

  /// Updates the active user's allowed camp scope (`null` for SuperAdmin; assigned camp IDs for Data Takers).
  void setAllowedCampIds(List<String>? allowedCampIds) {
    _allowedCampIds = allowedCampIds == null ? null : List<String>.unmodifiable(allowedCampIds);
  }

  /// Resets in-memory patient list, camp scope, search query, and filters
  /// (used on sign-out / account switch so stale cross-user camp data never leaks).
  void reset() {
    _loadRequestId++;
    _isFetching = false;
    _inFlightCampId = null;
    _allowedCampIds = null;
    state = const PatientListState();
  }

  /// Ensures patients for [campId] are loaded without firing duplicate concurrent
  /// SQLite queries if a load for the exact same camp is already in flight.
  Future<void> ensureCampLoaded(String campId, {List<String>? allowedCampIds}) async {
    if (allowedCampIds != null) {
      setAllowedCampIds(allowedCampIds);
    }
    final clean = campId.trim();
    if (clean.isEmpty) return;
    if (state.hasLoaded && state.loadedCampId == clean) return;
    if (_isFetching && _inFlightCampId == clean) return;
    await loadPatients(clean, true, false, allowedCampIds);
  }

  Future<void> loadPatients([
    String? campId,
    bool silent = false,
    bool clearSearch = false,
    List<String>? allowedCampIds,
  ]) async {
    if (allowedCampIds != null) {
      setAllowedCampIds(allowedCampIds);
    }
    final cleanCampId = (campId == null || campId == 'all' || campId.trim().isEmpty) ? null : campId.trim();
    final isDifferentCamp = cleanCampId != state.loadedCampId;
    final requestId = ++_loadRequestId;
    _isFetching = true;
    _inFlightCampId = cleanCampId;

    final updatedFilters = cleanCampId != null
        ? state.filters.copyWith(campId: cleanCampId)
        : (campId == 'all' || (campId == null && state.filters.campId == 'all')
            ? state.filters.copyWith(campId: 'all')
            : state.filters);
    final effectiveQuery = clearSearch ? '' : state.searchQuery;

    if (!silent) {
      state = state.copyWith(
        isLoading: true,
        errorMessage: null,
        searchQuery: effectiveQuery,
        // Clear stale patients if switching to a different camp to prevent 3 -> 1 flash
        patients: isDifferentCamp ? const [] : state.patients,
        rawPatients: isDifferentCamp ? const [] : state.rawPatients,
        filters: updatedFilters,
      );
    } else if (clearSearch && state.searchQuery.isNotEmpty) {
      state = state.copyWith(searchQuery: '');
    }
    try {
      final List<PatientModel> list;
      if (cleanCampId != null && _allowedCampIds != null && !_allowedCampIds!.contains(cleanCampId)) {
        list = const <PatientModel>[];
      } else {
        list = await _patientRepository.getPatientsByCamp(cleanCampId, _allowedCampIds);
      }
      if (!mounted || requestId != _loadRequestId) return;
      final latestQuery = clearSearch ? '' : state.searchQuery;
      final filtered = _filterList(list, latestQuery, updatedFilters);
      state = state.copyWith(
        isLoading: false,
        hasLoaded: true,
        loadedCampId: cleanCampId,
        clearLoadedCampId: cleanCampId == null,
        searchQuery: latestQuery,
        rawPatients: list,
        patients: filtered,
        filters: updatedFilters,
      );
    } catch (e) {
      if (!mounted || requestId != _loadRequestId) return;
      state = state.copyWith(
        isLoading: false,
        hasLoaded: true,
        loadedCampId: cleanCampId,
        clearLoadedCampId: cleanCampId == null,
        errorMessage: 'Failed to load patients: $e',
      );
    } finally {
      if (requestId == _loadRequestId) {
        _isFetching = false;
        _inFlightCampId = null;
      }
    }
  }

  Future<void> search(String? campId, String query, {List<String>? allowedCampIds}) async {
    if (allowedCampIds != null) {
      setAllowedCampIds(allowedCampIds);
    }
    final cleanCampId = (campId == null || campId == 'all' || campId.trim().isEmpty) ? null : campId.trim();
    final needsLoad = !state.hasLoaded || cleanCampId != state.loadedCampId;

    // Immediately record the latest search query and filter current in-memory list
    // so rapid keystrokes on mobile never race or drop characters.
    final immediateFiltered = _filterList(state.rawPatients, query, state.filters);
    state = state.copyWith(
      searchQuery: query,
      patients: immediateFiltered,
    );

    if (needsLoad) {
      await loadPatients(campId, false, false, _allowedCampIds);
      if (!mounted) return;
      final filtered = _filterList(state.rawPatients, state.searchQuery, state.filters);
      state = state.copyWith(patients: filtered);
    }
  }

  void updateFilters(PatientFilterCriteria newFilters) {
    final filtered = _filterList(state.rawPatients, state.searchQuery, newFilters);
    state = state.copyWith(
      filters: newFilters,
      patients: filtered,
    );
  }

  void resetFilters() {
    final preservedCampId = state.filters.campId;
    final defaultFilters = PatientFilterCriteria(campId: preservedCampId);
    final filtered = _filterList(state.rawPatients, state.searchQuery, defaultFilters);
    state = state.copyWith(
      filters: defaultFilters,
      patients: filtered,
    );
  }

  void setTreatmentLevelFilter(String? level) {
    updateFilters(state.filters.copyWith(
      treatmentLevel: (level == null || level == 'all') ? null : level,
      clearTreatmentLevel: level == null || level == 'all',
    ));
  }

  List<PatientModel> _filterList(
    List<PatientModel> list,
    String query,
    PatientFilterCriteria filters,
  ) {
    // Normalize Nepali Devanagari digits (०–९) to ASCII 0–9 for search
    String toAsciiDigits(String s) {
      const dev = ['०', '१', '२', '३', '४', '५', '६', '७', '८', '९'];
      var out = s;
      for (int i = 0; i < 10; i++) {
        out = out.replaceAll(dev[i], '$i');
      }
      return out;
    }

    final q = toAsciiDigits(query.trim()).toLowerCase();
    final qStrippedQr = q.replaceFirst(RegExp(r'(?:\|p[12]|-p[12])$'), '').trim();
    final qDigits = qStrippedQr.replaceAll(RegExp(r'[^0-9]'), '');
    final qWardClean = qStrippedQr
        .replaceFirst(RegExp(r'^ward\s*(?:no\.?\s*)?'), '')
        .replaceFirst(RegExp(r'^0+(?=\d)'), '')
        .trim();

    return list.where((p) {
      // Camp assignment guard for Data Takers
      if (_allowedCampIds != null && !_allowedCampIds!.contains(p.campId)) {
        return false;
      }

      // 1. Search query
      if (q.isNotEmpty) {
        final pMobileDigits = p.mobile.replaceAll(RegExp(r'[^0-9]'), '');
        final pContactDigits = (p.contactMobile ?? '').replaceAll(RegExp(r'[^0-9]'), '');
        final pWardNorm = p.ward.trim().replaceFirst(RegExp(r'^0+(?=\d)'), '');
        final isPureNumericOrTokenQuery =
            qStrippedQr.isNotEmpty &&
            !q.contains('ward') &&
            RegExp(r'^[0-9\-]+$').hasMatch(qStrippedQr);
        final matchesQuery = p.fullName.toLowerCase().contains(q) ||
            (qStrippedQr.isNotEmpty && p.patientId.toLowerCase().contains(qStrippedQr)) ||
            (isPureNumericOrTokenQuery &&
                qDigits.isNotEmpty &&
                p.patientId.replaceAll(RegExp(r'[^0-9]'), '').contains(qDigits)) ||
            p.mobile.contains(q) ||
            (qDigits.length >= 4 && (pMobileDigits.contains(qDigits) || pContactDigits.contains(qDigits))) ||
            p.ward.toLowerCase().contains(q) ||
            (qWardClean.isNotEmpty && pWardNorm.isNotEmpty && pWardNorm == qWardClean && q.contains('ward')) ||
            p.district.toLowerCase().contains(q) ||
            p.province.toLowerCase().contains(q) ||
            p.municipality.toLowerCase().contains(q) ||
            p.campCode.toLowerCase().contains(q) ||
            (p.spouseOrFatherName?.toLowerCase().contains(q) ?? false) ||
            (p.contactPerson?.toLowerCase().contains(q) ?? false) ||
            (p.contactMobile?.toLowerCase().contains(q) ?? false);
        if (!matchesQuery) return false;
      }

      // 2. Demographic & Patient Filters
      // Camp
      if (filters.campId != null && filters.campId != 'all') {
        if (p.campId != filters.campId) return false;
      }

      // Age (never let blank OCR age `0` leak into numeric brackets like `< 20`)
      if (filters.onlyUnspecifiedAge) {
        if (p.age > 0) return false;
      } else if (filters.minAge != null || filters.maxAge != null) {
        if (p.age <= 0) return false;
        if (filters.minAge != null && p.age < filters.minAge!) return false;
        if (filters.maxAge != null && p.age > filters.maxAge!) return false;
      }

      String normalizePlace(String raw) => ClinicalConstants.stripParentheses(raw)
          .trim()
          .toLowerCase()
          .replaceAll(RegExp(r'\s+'), ' ');

      // Province
      if (filters.province != null && filters.province!.isNotEmpty && filters.province != 'all') {
        if (normalizePlace(p.province) != normalizePlace(filters.province!)) return false;
      }

      // District (exact canonical match; prevents substring collisions like 'Rupa' matching 'Rupakot')
      if (filters.district != null &&
          filters.district!.trim().isNotEmpty &&
          filters.district!.trim().toLowerCase() != 'all') {
        if (normalizePlace(p.district) != normalizePlace(filters.district!)) return false;
      }

      // Municipality / Palika (exact canonical match)
      if (filters.municipality != null &&
          filters.municipality!.trim().isNotEmpty &&
          filters.municipality!.trim().toLowerCase() != 'all') {
        if (normalizePlace(p.municipality) != normalizePlace(filters.municipality!)) return false;
      }

      // Marital status (supports 'unspecified' for blank OCR records and canonical aliases)
      if (filters.maritalStatus != null && filters.maritalStatus != 'all') {
        final pMaritalNorm = ClinicalConstants.normalizeMaritalStatus(p.maritalStatus);
        final filterMaritalNorm =
            ClinicalConstants.normalizeMaritalStatus(filters.maritalStatus);
        if (filters.maritalStatus == 'unspecified') {
          if (pMaritalNorm.isNotEmpty) {
            return false;
          }
        } else if (pMaritalNorm != (filterMaritalNorm.isNotEmpty ? filterMaritalNorm : filters.maritalStatus!.trim().toLowerCase())) {
          return false;
        }
      }

      // Disease / Diagnosis (canonical + word-boundary matching + 'unrecorded')
      if (filters.disease != null && filters.disease!.trim().isNotEmpty && filters.disease != 'all') {
        if (filters.disease == 'unrecorded') {
          if (p.diagnoses.any((d) => d.trim().isNotEmpty)) return false;
        } else {
          final matchesDisease = p.diagnoses.any((d) => matchesDiagnosisFilter(d, filters.disease!));
          if (!matchesDisease) return false;
        }
      }

      // Surgery Performed (strictly p.surgeryDone, decoupled from hospital referral)
      if (filters.surgeryDone != null && filters.surgeryDone != 'all') {
        if (filters.surgeryDone == 'yes') {
          if (p.surgeryDone != true) return false;
        } else if (filters.surgeryDone == 'no') {
          if (p.surgeryDone == true) return false;
        }
      }

      // Surgical Referral (normalized to reject 'None'/'N/A' placeholders and match canonical hospitals)
      if (filters.surgicalReferral != null &&
          filters.surgicalReferral!.trim().isNotEmpty &&
          filters.surgicalReferral != 'all') {
        final refFilter = filters.surgicalReferral!.trim();
        final refFilterLower = refFilter.toLowerCase();
        final normalizedRef = ClinicalConstants.normalizeSurgicalReferral(p.surgicalReferral);
        if (refFilterLower == 'any' || refFilterLower == 'yes' || refFilterLower == 'referral') {
          if (normalizedRef == null || normalizedRef.isEmpty) return false;
        } else if (refFilterLower == 'none' || refFilterLower == 'no') {
          if (normalizedRef != null && normalizedRef.isNotEmpty) return false;
        } else if (refFilterLower == 'scheer') {
          if (!ReportingRepository.surgicalReferralMatchesFilter(normalizedRef, 'Scheer Memorial')) return false;
        } else if (refFilterLower == 'model') {
          if (!ReportingRepository.surgicalReferralMatchesFilter(normalizedRef, 'Model Hospital')) return false;
        } else if (refFilterLower == 'government') {
          if (!ReportingRepository.surgicalReferralMatchesFilter(normalizedRef, 'loc government')) return false;
        } else {
          final targetBase = ClinicalConstants.stripParentheses(refFilter);
          final matched = ReportingRepository.surgicalReferralMatchesFilter(
                normalizedRef,
                targetBase.isNotEmpty ? targetBase : refFilter,
              ) ||
              ReportingRepository.surgicalReferralMatchesFilter(normalizedRef, refFilter);
          if (!matched) return false;
        }
      }

      // Surgery Type
      if (filters.surgeryType != null &&
          filters.surgeryType!.trim().isNotEmpty &&
          filters.surgeryType != 'all') {
        if ((p.surgeryType ?? '').trim().toLowerCase() !=
            filters.surgeryType!.trim().toLowerCase()) {
          return false;
        }
      }

      // 3. Clinical & Staging Filters
      // POP Stage (supports 0..4, '2+' significant, '3+' severe, and 'unrecorded')
      if (filters.popStage != null && filters.popStage != 'all') {
        if (filters.popStage == '2+' || filters.popStage == 'significant') {
          if ((p.highestPopStage ?? -1) < 2) return false;
        } else if (filters.popStage == '3+') {
          if ((p.highestPopStage ?? -1) < 3) return false;
        } else if (filters.popStage == 'unrecorded') {
          if (p.highestPopStage != null) return false;
        } else if (p.highestPopStage?.toString() != filters.popStage) {
          return false;
        }
      }

      // Reason for Visit (Page 1 intake reasons — shared ReportingRepository matcher + lookup aliases)
      if (filters.visitReason != null &&
          filters.visitReason!.trim().isNotEmpty &&
          filters.visitReason != 'all') {
        if (filters.visitReason == 'unrecorded') {
          if (p.reasonsForVisit.any((r) => r.trim().isNotEmpty)) return false;
        } else {
          final matchedReason = ReportingRepository.visitReasonMatchesFilter(
            reasonsForVisit: p.reasonsForVisit,
            targetReason: filters.visitReason!,
            lookupAliases: filters.visitReasonAliases,
          );
          if (!matchedReason) return false;
        }
      }

      // Chief Clinical Complaint (Station 1 anamnesis symptoms — shared ReportingRepository matcher + lookup aliases)
      if (filters.chiefComplaint != null &&
          filters.chiefComplaint!.trim().isNotEmpty &&
          filters.chiefComplaint != 'all') {
        if (filters.chiefComplaint == 'unrecorded') {
          if (p.clinicalComplaints.any((c) => c.trim().isNotEmpty)) return false;
        } else {
          final matchedComplaint = ReportingRepository.chiefComplaintListMatchesFilter(
            activeComplaints: p.clinicalComplaints,
            targetComplaint: filters.chiefComplaint!,
            lookupAliases: filters.chiefComplaintAliases,
          );
          if (!matchedComplaint) return false;
        }
      }

      // Clinical Intake
      if (filters.clinicalIntake != null && filters.clinicalIntake != 'all') {
        if (filters.clinicalIntake == 'completed' && !p.hasClinicalVisit) return false;
        if (filters.clinicalIntake == 'pending' && p.hasClinicalVisit) return false;
        if (filters.clinicalIntake == 'followup' && !p.isFollowUp) return false;
      }

      // Consultation / Treatment Level (supports 'unassigned')
      if (filters.treatmentLevel != null &&
          filters.treatmentLevel != 'all' &&
          filters.treatmentLevel!.trim().isNotEmpty) {
        final fLevel = filters.treatmentLevel!.trim();
        if (fLevel == 'unassigned') {
          if (!p.isUnassigned) return false;
        } else if (fLevel == 'counseling' || fLevel == 'council_level') {
          if (!p.isCounseling) return false;
        } else if (fLevel == 'gyno_checkup' || fLevel == 'full_check_up') {
          if (!p.isGynocheckup) return false;
        } else if (p.treatmentLevel != fLevel) {
          return false;
        }
      }

      // 4. Doctor Filter — match strictly by attending/primary doctor or 'unassigned'
      if (filters.doctor != null && filters.doctor != 'all' && filters.doctor!.trim().isNotEmpty) {
        final docFilter = filters.doctor!.trim();
        if (docFilter == 'unassigned') {
          final hasAnyDoc = (p.primaryDoctorName?.trim().isNotEmpty ?? false) ||
              p.attendingDoctorNames.any((d) => d.trim().isNotEmpty);
          if (hasAnyDoc) return false;
        } else {
          final primaryMatch = p.primaryDoctorName != null && DoctorProfile.namesMatch(p.primaryDoctorName!, docFilter);
          final attendingMatch = p.attendingDoctorNames.any((d) => DoctorProfile.namesMatch(d, docFilter));

          if (!primaryMatch && !attendingMatch) return false;
        }
      }

      // 5. Nurse Filter — visit-based only or 'unassigned'
      if (filters.nurse != null && filters.nurse != 'all' && filters.nurse!.trim().isNotEmpty) {
        final nurseFilter = filters.nurse!.trim();
        if (nurseFilter == 'unassigned') {
          final hasAnyNurse = (p.primaryNurseName?.trim().isNotEmpty ?? false) ||
              p.attendingNurseNames.any((n) => n.trim().isNotEmpty);
          if (hasAnyNurse) return false;
        } else {
          final primaryMatch = p.primaryNurseName != null && NurseProfile.namesMatch(p.primaryNurseName!, nurseFilter);
          final attendingMatch = p.attendingNurseNames.any((n) => NurseProfile.namesMatch(n, nurseFilter));

          if (!primaryMatch && !attendingMatch) return false;
        }
      }

      return true;
    }).toList();
  }

  /// Deletes a patient and all associated clinical visits locally and queues deletion for sync.
  Future<bool> deletePatient({
    required PatientModel patient,
    required String userId,
    required String userName,
    required String userRole,
    required String deviceId,
  }) async {
    try {
      await _patientRepository.deletePatient(
        patient.id,
        deletedByUserId: userId,
        deletedByUserName: userName,
        deletedByUserRole: userRole,
        deviceId: deviceId,
      );
      final targetCampId = state.loadedCampId ?? patient.campId;
      await loadPatients(targetCampId, true);
      return true;
    } catch (e) {
      state = state.copyWith(errorMessage: 'Failed to delete patient: $e');
      return false;
    }
  }

  /// Deletes a single clinical visit locally and queues deletion for sync.
  Future<bool> deleteClinicalVisit({
    required String visitId,
    required String campId,
    required String userId,
    required String userName,
    required String userRole,
    required String deviceId,
  }) async {
    try {
      await _patientRepository.deleteClinicalVisit(
        visitId,
        deletedByUserId: userId,
        deletedByUserName: userName,
        deletedByUserRole: userRole,
        deviceId: deviceId,
      );
      final targetCampId = state.loadedCampId ?? campId;
      await loadPatients(targetCampId, true);
      return true;
    } catch (e) {
      state = state.copyWith(errorMessage: 'Failed to delete clinical visit: $e');
      return false;
    }
  }

  /// Records a quick "Nurse Seen" triage encounter without requiring a full 6-station exam.
  Future<bool> markNurseSeen({
    required PatientModel patient,
    required String primaryNurseName,
    List<String> attendingNurseNames = const [],
    String? treatmentLevel,
    String? notes,
    required String userId,
    required String deviceId,
  }) async {
    try {
      await _patientRepository.recordNurseSeenQuickVisit(
        patient: patient,
        nurseName: primaryNurseName,
        attendingNurses: attendingNurseNames.isNotEmpty
            ? attendingNurseNames
            : [primaryNurseName],
        treatmentLevel: treatmentLevel ?? patient.treatmentLevel,
        notes: notes,
        userId: userId,
        deviceId: deviceId,
      );
      final targetCampId = state.loadedCampId ?? patient.campId;
      await loadPatients(targetCampId, true);
      return true;
    } catch (e) {
      state = state.copyWith(errorMessage: 'Failed to record nurse seen: $e');
      return false;
    }
  }
}

final patientListProvider = StateNotifierProvider<PatientListViewModel, PatientListState>((ref) {
  final repo = ref.watch(patientRepositoryProvider);
  return PatientListViewModel(repo);
});
