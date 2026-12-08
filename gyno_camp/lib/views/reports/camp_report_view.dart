import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/constants/clinical_constants.dart';
import '../../core/services/file_download_helper.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/nepali_date_helper.dart';
import '../../models/camp_model.dart';
import '../../models/camp_report_summary_model.dart';
import '../../models/clinical_visit_model.dart';
import '../../models/lookup_item_model.dart';
import '../../models/patient_model.dart';
import '../../models/user_model.dart';
import '../../repositories/reporting_repository.dart';
import '../../viewmodels/auth_viewmodel.dart';
import '../../viewmodels/camp_viewmodel.dart';
import '../../viewmodels/device_security_viewmodel.dart';
import '../../viewmodels/master_lookup_viewmodel.dart';
import '../../viewmodels/reporting_viewmodel.dart';
import '../../viewmodels/patient_list_viewmodel.dart';
import '../../viewmodels/patient_registration_viewmodel.dart';
import '../shared/pop_compartment_stage_pills.dart';

class CampReportView extends ConsumerStatefulWidget {
  final String? initialCampId;

  const CampReportView({super.key, this.initialCampId});

  @override
  ConsumerState<CampReportView> createState() => _CampReportViewState();
}

class _CampReportViewState extends ConsumerState<CampReportView>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  final TextEditingController _patientSearchController = TextEditingController();
  String? _exportingPatientId;

  // ── Filters & Master-Detail Selection ─────────────────────────────────────
  DateTime? _startDate;
  DateTime? _endDate;
  String? _selectedDoctor;
  String? _selectedNurse;
  String? _selectedDiagnosis;
  String? _selectedPopStage;
  String? _selectedTreatment;
  String? _selectedSurgicalReferral;
  bool _pessaryOnly = false;
  String? _selectedVisitReason;
  String? _selectedComplaint;
  String? _selectedTreatmentLevel;
  PatientModel? _selectedPatient;

  // ── Master Lookup Data for Selected Camp ──────────────────────────────────
  List<LookupItemModel> _campDiagnoses = [];
  List<LookupItemModel> _campChiefComplaints = [];
  List<LookupItemModel> _campVisitReasons = [];
  List<LookupItemModel> _campMedicines = [];
  List<LookupItemModel> _campReferralHospitals = [];

  Future<void> _loadCampMasterData(String? campId, [List<String>? allowedCampIds]) async {
    final cleanCampId = (campId == null || campId == 'all' || campId.trim().isEmpty) ? null : campId.trim();
    try {
      final repo = ref.read(lookupRepositoryProvider);
      final tenantId = ref.read(authStateProvider).currentUser?.tenantId;
      final diags = await repo.getItemsByCategory('diagnosis', tenantId: tenantId, campId: cleanCampId, allowedCampIds: allowedCampIds, activeOnly: true);
      final complaints = await repo.getItemsByCategory('chief_complaint', tenantId: tenantId, campId: cleanCampId, allowedCampIds: allowedCampIds, activeOnly: true);
      final reasons = await repo.getItemsByCategory('visit_reason', tenantId: tenantId, campId: cleanCampId, allowedCampIds: allowedCampIds, activeOnly: true);
      final meds = await repo.getItemsByCategory('medicine', tenantId: tenantId, campId: cleanCampId, allowedCampIds: allowedCampIds, activeOnly: true);
      final hosps = await repo.getItemsByCategory('referral_hospital', tenantId: tenantId, campId: cleanCampId, allowedCampIds: allowedCampIds, activeOnly: true);
      if (mounted) {
        setState(() {
          _campDiagnoses = diags;
          _campChiefComplaints = complaints;
          _campVisitReasons = reasons;
          _campMedicines = meds;
          _campReferralHospitals = hosps;
        });
      }
    } catch (e) {
      debugPrint('Error loading master lookup data for camp reports: $e');
    }
  }

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 5, vsync: this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final campState = ref.read(campStateProvider);
      final user = ref.read(authStateProvider).currentUser;
      final isSuperAdmin = user?.role == UserRole.superAdmin || (user?.isSuperAdmin ?? false);
      final visibleCamps = !isSuperAdmin && user != null
          ? campState.camps.where((c) => c.isStaffAssigned(user.id) || user.assignedCampIds.contains(c.id)).toList()
          : campState.camps;
      final visibleCampIds = visibleCamps.isNotEmpty
          ? visibleCamps.map((c) => c.id).toList()
          : (!isSuperAdmin && user != null ? List<String>.from(user.assignedCampIds) : <String>[]);

      // Never allow non-SuperAdmin staff to initialize reports against an unassigned camp
      // (which previously caused KPIs to show 0 while the dropdown fell back to "All My Assigned Camps").
      final requestedCampId = widget.initialCampId;
      final isRequestedAllowed = requestedCampId != null &&
          (requestedCampId == 'all' ||
              isSuperAdmin ||
              user == null ||
              visibleCampIds.contains(requestedCampId));
      final activeCamp = ref.read(userActiveCampProvider) ??
          (visibleCamps.isNotEmpty
              ? visibleCamps.first
              : (isSuperAdmin || user == null ? campState.activeCamp : null));
      final fallbackCampId = activeCamp?.id ??
          (!isSuperAdmin && visibleCampIds.length == 1 ? visibleCampIds.first : null);
      final targetCampId = isRequestedAllowed ? requestedCampId : fallbackCampId;
      final isAll = targetCampId == null || targetCampId == 'all';
      final allowedCampIds = isAll
          ? (!isSuperAdmin && user != null ? visibleCampIds : null)
          : [targetCampId];

      _loadCampMasterData(targetCampId, allowedCampIds);
      ref.read(reportingViewModelProvider.notifier).loadSummary(
        campId: isAll ? null : targetCampId,
        allowedCampIds: allowedCampIds,
        doctorFilter: _selectedDoctor,
        nurseFilter: _selectedNurse,
        diagnosisFilter: _selectedDiagnosis,
        popStageFilter: _selectedPopStage,
        treatmentFilter: _selectedTreatment,
        surgicalReferralFilter: _selectedSurgicalReferral,
        pessaryOnly: _pessaryOnly,
        visitReasonFilter: _selectedVisitReason,
        complaintFilter: _selectedComplaint,
        treatmentLevelFilter: _selectedTreatmentLevel,
      );
      if (targetCampId != null && targetCampId != 'all') {
        ref
            .read(patientListProvider.notifier)
            .loadPatients(targetCampId, false, false, allowedCampIds);
      }
      if (campState.camps.isEmpty) {
        ref.read(campStateProvider.notifier).loadCamps(silent: true);
      }
    });
  }

  @override
  void dispose() {
    _tabController.dispose();
    _patientSearchController.dispose();
    super.dispose();
  }

  void _onCampChanged(String? campId) {
    setState(() {
      _startDate = null;
      _endDate = null;
      _selectedDoctor = null;
      _selectedNurse = null;
      _selectedDiagnosis = null;
      _selectedPopStage = null;
      _selectedTreatment = null;
      _selectedSurgicalReferral = null;
      _pessaryOnly = false;
      _selectedVisitReason = null;
      _selectedComplaint = null;
      _selectedTreatmentLevel = null;
      _selectedPatient = null;
    });
    final campState = ref.read(campStateProvider);
    final user = ref.read(authStateProvider).currentUser;
    final isSuperAdmin = user?.role == UserRole.superAdmin || (user?.isSuperAdmin ?? false);
    final visibleCamps = !isSuperAdmin && user != null
        ? campState.camps.where((c) => c.isStaffAssigned(user.id) || user.assignedCampIds.contains(c.id)).toList()
        : campState.camps;
    final visibleCampIds = visibleCamps.isNotEmpty
        ? visibleCamps.map((c) => c.id).toList()
        : (!isSuperAdmin && user != null ? List<String>.from(user.assignedCampIds) : <String>[]);
    final rawIsAll = campId == null || campId == 'all';
    final safeCampId = (!rawIsAll && !isSuperAdmin && user != null && !visibleCampIds.contains(campId))
        ? (visibleCampIds.length == 1 ? visibleCampIds.first : null)
        : campId;
    final isAll = safeCampId == null || safeCampId == 'all';
    final allowedCampIds = isAll
        ? (!isSuperAdmin && user != null ? visibleCampIds : null)
        : [safeCampId];

    _loadCampMasterData(safeCampId, allowedCampIds);
    ref.read(reportingViewModelProvider.notifier).loadSummary(
      campId: isAll ? null : safeCampId,
      allowedCampIds: allowedCampIds,
      startDate: null,
      endDate: null,
      doctorFilter: null,
      nurseFilter: null,
      diagnosisFilter: null,
      popStageFilter: null,
      treatmentFilter: null,
      visitReasonFilter: null,
      complaintFilter: null,
      treatmentLevelFilter: null,
    );
    // Load patients scoped strictly to allowedCampIds
    ref.read(patientListProvider.notifier).loadPatients(
      isAll ? null : safeCampId,
      false,
      false,
      allowedCampIds,
    );
  }

  void _onRefresh() {
    final reportState = ref.read(reportingViewModelProvider);
    final rawCampId = reportState.selectedCampId;
    final campState = ref.read(campStateProvider);
    final user = ref.read(authStateProvider).currentUser;
    final isSuperAdmin = user?.role == UserRole.superAdmin || (user?.isSuperAdmin ?? false);
    final visibleCamps = !isSuperAdmin && user != null
        ? campState.camps.where((c) => c.isStaffAssigned(user.id) || user.assignedCampIds.contains(c.id)).toList()
        : campState.camps;
    final visibleCampIds = visibleCamps.isNotEmpty
        ? visibleCamps.map((c) => c.id).toList()
        : (!isSuperAdmin && user != null ? List<String>.from(user.assignedCampIds) : <String>[]);
    final rawIsAll = rawCampId == null || rawCampId == 'all';
    final currentCampId = (!rawIsAll && !isSuperAdmin && user != null && !visibleCampIds.contains(rawCampId))
        ? (visibleCampIds.length == 1 ? visibleCampIds.first : null)
        : rawCampId;
    final isAll = currentCampId == null || currentCampId == 'all';
    final allowedCampIds = isAll
        ? (!isSuperAdmin && user != null ? visibleCampIds : null)
        : [currentCampId];

    _loadCampMasterData(currentCampId, allowedCampIds);
    ref.read(reportingViewModelProvider.notifier).loadSummary(
      campId: isAll ? null : currentCampId,
      allowedCampIds: allowedCampIds,
      startDate: _startDate,
      endDate: _endDate,
      doctorFilter: _selectedDoctor,
      nurseFilter: _selectedNurse,
      diagnosisFilter: _selectedDiagnosis,
      popStageFilter: _selectedPopStage,
      treatmentFilter: _selectedTreatment,
      surgicalReferralFilter: _selectedSurgicalReferral,
      pessaryOnly: _pessaryOnly,
      visitReasonFilter: _selectedVisitReason,
      complaintFilter: _selectedComplaint,
      treatmentLevelFilter: _selectedTreatmentLevel,
    );
    ref.read(patientListProvider.notifier).loadPatients(
      isAll ? null : currentCampId,
      false,
      false,
      allowedCampIds,
    );
  }

  String _formatShortBsAdDate(DateTime dt) {
    final bs = NepaliDateHelper.toNepali(dt);
    final bsStr = '${bs.year}-${bs.month.toString().padLeft(2, '0')}-${bs.day.toString().padLeft(2, '0')} BS';
    final adStr = '${dt.day}/${dt.month}/${dt.year}';
    return '$bsStr ($adStr)';
  }

  Future<void> _pickStartDate(BuildContext context) async {
    final firstBound = DateTime(2020);
    final maxBound = _endDate ?? DateTime.now().add(const Duration(days: 365));
    var initial = _startDate ?? DateTime.now().subtract(const Duration(days: 30));
    if (initial.isAfter(maxBound)) initial = maxBound;
    if (initial.isBefore(firstBound)) initial = firstBound;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: firstBound,
      lastDate: maxBound,
      helpText: 'Select Start Date',
    );
    if (picked != null) {
      setState(() {
        _startDate = picked;
        if (_endDate != null && _endDate!.isBefore(picked)) {
          _endDate = picked;
        }
      });
      _onRefresh();
    }
  }

  Future<void> _pickEndDate(BuildContext context) async {
    final firstBound = _startDate ?? DateTime(2020);
    final maxBound = DateTime.now().add(const Duration(days: 365));
    var initial = _endDate ?? DateTime.now();
    if (initial.isBefore(firstBound)) initial = firstBound;
    if (initial.isAfter(maxBound)) initial = maxBound;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: firstBound,
      lastDate: maxBound,
      helpText: 'Select End Date',
    );
    if (picked != null) {
      setState(() => _endDate = picked);
      _onRefresh();
    }
  }

  void _applyDateFilter() => _onRefresh();

  void _clearAllFilters() {
    setState(() {
      _startDate = null;
      _endDate = null;
      _selectedDoctor = null;
      _selectedNurse = null;
      _selectedDiagnosis = null;
      _selectedPopStage = null;
      _selectedTreatment = null;
      _selectedSurgicalReferral = null;
      _pessaryOnly = false;
      _selectedVisitReason = null;
      _selectedComplaint = null;
      _selectedTreatmentLevel = null;
      _selectedPatient = null;
    });
    _onRefresh();
  }

  // ── Dynamic Filter Counts ───────────────────────────────────────────────
  List<ClinicalVisitModel> _latestInitialVisits(CampReportSummaryModel summary) {
    final uuidToCanon = <String, String>{};
    for (final p in summary.patients) {
      final canon = p.patientId.trim().toLowerCase();
      uuidToCanon[canon] = canon;
      if (p.id.trim().isNotEmpty) {
        uuidToCanon[p.id.trim().toLowerCase()] = canon;
      }
    }
    final latest = <String, ClinicalVisitModel>{};
    for (final v in summary.visits) {
      if (v.isFollowUp) continue;
      final rawKey = v.patientId.trim().toLowerCase();
      if (summary.patients.isNotEmpty && !uuidToCanon.containsKey(rawKey)) continue;
      final canon = uuidToCanon[rawKey] ?? rawKey;
      final prev = latest[canon];
      if (prev == null || !v.visitDate.isBefore(prev.visitDate)) {
        latest[canon] = v;
      }
    }
    return latest.values.toList();
  }

  int _getNurseCount(String nurse, CampReportSummaryModel? summary) {
    if (summary == null) return 0;
    final initialVisits = _latestInitialVisits(summary);
    if (initialVisits.isNotEmpty) {
      return initialVisits
          .where((v) =>
              (v.primaryNurseName != null && NurseProfile.namesMatch(v.primaryNurseName!, nurse)) ||
              v.attendingNurseNames.any((n) => NurseProfile.namesMatch(n, nurse)))
          .length;
    }
    return summary.patients
        .where((p) =>
            (p.primaryNurseName != null && NurseProfile.namesMatch(p.primaryNurseName!, nurse)) ||
            p.attendingNurseNames.any((n) => NurseProfile.namesMatch(n, nurse)))
        .map((p) => p.patientId.trim().toLowerCase())
        .toSet()
        .length;
  }

  int _getDoctorCount(String doc, CampReportSummaryModel? summary) {
    if (summary == null) return 0;
    final initialVisits = _latestInitialVisits(summary);
    if (initialVisits.isNotEmpty) {
      return initialVisits
          .where((v) =>
              (v.primaryDoctorName != null && DoctorProfile.namesMatch(v.primaryDoctorName!, doc)) ||
              v.attendingDoctorNames.any((d) => DoctorProfile.namesMatch(d, doc)))
          .length;
    }
    return summary.patients
        .where((p) =>
            (p.primaryDoctorName != null && DoctorProfile.namesMatch(p.primaryDoctorName!, doc)) ||
            p.attendingDoctorNames.any((d) => DoctorProfile.namesMatch(d, doc)))
        .map((p) => p.patientId.trim().toLowerCase())
        .toSet()
        .length;
  }

  int _getDiagnosisCount(String dx, CampReportSummaryModel? summary) {
    if (summary == null) return 0;
    final initialVisits = _latestInitialVisits(summary);
    if (initialVisits.isNotEmpty) {
      return initialVisits
          .where((v) => v.diagnoses.any((d) => ReportingRepository.diagnosisMatchesFilter(d, dx)))
          .length;
    }
    for (final entry in summary.diagnosisCounts.entries) {
      if (ReportingRepository.diagnosisMatchesFilter(entry.key, dx)) {
        return entry.value;
      }
    }
    return 0;
  }

  int _getTreatmentCount(String txKey, CampReportSummaryModel? summary) {
    if (summary == null) return 0;
    final initialVisits = _latestInitialVisits(summary);
    if (txKey == 'surgery_done') {
      final matchedPatients = <String>{};
      for (final v in initialVisits) {
        if (v.surgeryDone == true) {
          final key = v.patientId.trim().toLowerCase();
          if (key.isNotEmpty) matchedPatients.add(key);
        }
      }
      for (final p in summary.patients) {
        if (p.surgeryDone == true) {
          final key = p.patientId.trim().toLowerCase();
          if (key.isNotEmpty) {
            matchedPatients.add(key);
          } else if (p.id.trim().isNotEmpty) {
            matchedPatients.add(p.id.trim().toLowerCase());
          }
        }
      }
      return matchedPatients.length;
    }
    if (initialVisits.isNotEmpty) {
      return initialVisits.where((v) {
        if (txKey == 'pessary') {
          return (v.pessaryType != null && v.pessaryType!.trim().isNotEmpty) ||
              (v.pessarySize != null && v.pessarySize!.trim().isNotEmpty);
        }
        if (txKey == 'surgery') {
          return ClinicalConstants.normalizeSurgicalReferral(v.surgicalReferral) != null;
        }
        if (txKey == 'counseling') {
          return v.counseling.isNotEmpty;
        }
        if (txKey == 'medications') {
          return v.uniqueAllMedications.any(ReportingRepository.isRealMedication);
        }
        if (txKey.startsWith('med:')) {
          final targetMed = ReportingRepository.foldAccents(txKey.substring(4).trim());
          return v.uniqueAllMedications
              .where(ReportingRepository.isRealMedication)
              .any((m) => ReportingRepository.foldAccents(m).contains(targetMed));
        }
        if (txKey.startsWith('hosp:')) {
          final rawTarget = txKey.substring(5).trim();
          return ReportingRepository.surgicalReferralMatchesFilter(v.surgicalReferral, rawTarget);
        }
        return true;
      }).length;
    }
    if (txKey == 'pessary') return summary.totalPessariesInserted;
    if (txKey == 'surgery') return summary.totalSurgicalReferrals;
    if (txKey == 'counseling') return summary.pelvicFloorCounselingCount;
    if (txKey == 'medications') return summary.totalPrescriptionsCount;
    if (txKey.startsWith('med:')) {
      final targetMed = ReportingRepository.foldAccents(txKey.substring(4).trim());
      int total = 0;
      for (final e in summary.medicationDispensedCounts.entries) {
        if (ReportingRepository.foldAccents(e.key).contains(targetMed)) {
          total += e.value;
        }
      }
      return total;
    }
    if (txKey.startsWith('hosp:')) {
      final rawTarget = txKey.substring(5).trim();
      int total = 0;
      for (final e in summary.surgicalReferralCounts.entries) {
        if (ReportingRepository.surgicalReferralMatchesFilter(e.key, rawTarget)) {
          total += e.value;
        }
      }
      return total;
    }
    return 0;
  }

  int _getVisitReasonCount(String reasonKey, CampReportSummaryModel? summary) {
    if (summary == null) return 0;
    final target = reasonKey.toLowerCase().replaceAll('_', ' ').trim();
    final matchingLookup = _campVisitReasons.where((r) =>
        r.code.toLowerCase().replaceAll('_', ' ').trim() == target ||
        r.labelEn.toLowerCase().replaceAll('_', ' ').trim() == target ||
        r.labelNe.toLowerCase().trim() == target);
    final lookupAliases = matchingLookup.isNotEmpty
        ? [
            matchingLookup.first.code.toLowerCase().replaceAll('_', ' ').trim(),
            matchingLookup.first.labelEn.toLowerCase().replaceAll('_', ' ').trim(),
            if (matchingLookup.first.labelNe.trim().isNotEmpty) matchingLookup.first.labelNe.toLowerCase().trim(),
          ].where((a) => a.isNotEmpty).toList()
        : const <String>[];

    return summary.patients
        .where((p) => ReportingRepository.visitReasonMatchesFilter(
              reasonsForVisit: p.reasonsForVisit,
              targetReason: reasonKey,
              lookupAliases: lookupAliases,
            ))
        .length;
  }

  int _getComplaintCount(String compKey, CampReportSummaryModel? summary) {
    if (summary == null) return 0;
    final target = compKey.toLowerCase().replaceAll('_', ' ').trim();
    final matchingLookup = _campChiefComplaints.where((c) =>
        c.code.toLowerCase().replaceAll('_', ' ').trim() == target ||
        c.labelEn.toLowerCase().replaceAll('_', ' ').trim() == target ||
        c.labelNe.toLowerCase().trim() == target);
    final lookupAliases = matchingLookup.isNotEmpty
        ? [
            matchingLookup.first.code.toLowerCase().replaceAll('_', ' ').trim(),
            matchingLookup.first.labelEn.toLowerCase().replaceAll('_', ' ').trim(),
            if (matchingLookup.first.labelNe.trim().isNotEmpty) matchingLookup.first.labelNe.toLowerCase().trim(),
          ].where((a) => a.isNotEmpty).toList()
        : const <String>[];

    final visitMap = <String, ClinicalVisitModel>{};
    for (final v in _latestInitialVisits(summary)) {
      visitMap[v.patientId.trim().toLowerCase()] = v;
    }
    return summary.patients.where((p) {
      final visit = visitMap[p.patientId.trim().toLowerCase()] ??
          (p.id.trim().isNotEmpty ? visitMap[p.id.trim().toLowerCase()] : null);
      return ReportingRepository.chiefComplaintMatchesFilter(
        visit: visit,
        targetComplaint: compKey,
        lookupAliases: lookupAliases,
      );
    }).length;
  }

  void _exportPdf(UserModel? user, String deviceId) {
    ref.read(reportingViewModelProvider.notifier).exportPdf(
      userId: user?.id ?? 'usr-analyst',
      userName: user?.name ?? 'Data Analyst',
      userRole: user?.role.toDbString() ?? 'DATA_ANALYST',
      deviceId: deviceId,
    );
  }

  void _exportExcel(UserModel? user, String deviceId) {
    ref.read(reportingViewModelProvider.notifier).exportExcel(
      userId: user?.id ?? 'usr-analyst',
      userName: user?.name ?? 'Data Analyst',
      userRole: user?.role.toDbString() ?? 'DATA_ANALYST',
      deviceId: deviceId,
    );
  }

  Future<void> _exportIndividualPatientPdf(
    PatientModel patient,
    CampState campState,
    UserModel? user,
    DeviceSecurityState deviceState,
  ) async {
    setState(() => _exportingPatientId = patient.patientId);
    try {
      final repo = ref.read(patientRepositoryProvider);
      final allVisits = await repo.getClinicalVisits(
        patient.patientId,
        patientUuid: patient.id,
      );
      final visit = allVisits.where((v) => !v.isFollowUp).firstOrNull ??
          (allVisits.isNotEmpty ? allVisits.first : null);
      final targetCamp = campState.camps
              .where((c) => c.id == patient.campId)
              .firstOrNull ??
          (patient.campCode.trim().isNotEmpty
              ? campState.camps
                  .where((c) => c.campCode.trim().toLowerCase() == patient.campCode.trim().toLowerCase())
                  .firstOrNull
              : null) ??
          ref.read(userActiveCampProvider) ??
          campState.selectedCamp ??
          campState.activeCamp;

      final saved = await ref.read(reportingViewModelProvider.notifier).exportIndividualPatientPdf(
            patient: patient,
            visit: visit,
            allVisits: allVisits,
            camp: targetCamp,
            organizationName: targetCamp?.organizationName,
            userId: user?.id ?? 'usr-analyst',
            userName: user?.name ?? 'Data Analyst',
            userRole: user?.role.toDbString() ?? 'DATA_ANALYST',
            deviceId: deviceState.device?.deviceId ?? 'dev-field',
          );
      if (mounted && saved != null) {
        final result = DownloadResult.fromSavedPath(
          savedPath: saved,
          filename: ReportFilenameHelper.patientDossier(patient.patientId),
          mimeType: 'application/pdf',
        );
        FileDownloadHelper.showDownloadFeedback(context, result);
      }
    } finally {
      if (mounted) setState(() => _exportingPatientId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    // Re-query summary automatically if camps finish loading after initState ran
    // (cold-start race where campState.camps was empty on first frame).
    ref.listen<CampState>(campStateProvider, (previous, next) {
      if (previous != null && previous.camps.isEmpty && next.camps.isNotEmpty) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _onRefresh();
        });
      }
    });

    final reportState = ref.watch(reportingViewModelProvider);
    final reportVm = ref.read(reportingViewModelProvider.notifier);
    final campState = ref.watch(campStateProvider);
    final authState = ref.watch(authStateProvider);
    final deviceState = ref.watch(deviceSecurityProvider);

    final user = authState.currentUser;
    final deviceId = deviceState.device?.deviceId ?? 'dev-field';

    final isSuperAdmin = user?.role == UserRole.superAdmin || (user?.isSuperAdmin ?? false);
    final rawVisibleCamps = !isSuperAdmin && user != null
        ? campState.camps.where((c) => c.isStaffAssigned(user.id) || user.assignedCampIds.contains(c.id)).toList()
        : campState.camps;
    final uniqueCampsMap = <String, CampModel>{};
    for (final c in rawVisibleCamps) {
      uniqueCampsMap[c.id] = c;
    }
    final visibleCamps = uniqueCampsMap.values.toList();

    final selectedCampObj = reportState.selectedCampId != null
        ? visibleCamps.where((c) => c.id == reportState.selectedCampId).firstOrNull
        : null;
    final relevantCamps = selectedCampObj != null ? [selectedCampObj] : visibleCamps;

    // 1. DYNAMIC DOCTORS: Strictly scoped to the selected camp (or visible camps if All Camps),
    // canonically deduplicated so punctuation/spacing/NMC variants like "Dr. A Sharma" &
    // "Dr. A. Sharma" merge into a single entry.
    final doctorMap = <String, DoctorProfile>{};
    void addDoctorRaw(String raw) {
      final parsed = DoctorProfile.parse(raw);
      if (!parsed.isValid) return;
      final key = parsed.canonicalNameKey;
      if (key.isEmpty) return;
      final existing = doctorMap[key];
      doctorMap[key] = existing == null
          ? parsed
          : DoctorProfile.pickPreferred(existing, parsed);
    }

    for (final camp in relevantCamps) {
      if (camp.showDoctorOnForms) {
        if (camp.doctorNames.isNotEmpty) {
          for (final d in camp.doctorNames) {
            addDoctorRaw(d);
          }
        } else if (camp.doctorName.trim().isNotEmpty) {
          addDoctorRaw(camp.doctorName);
        }
      }
    }
    final docSummary = reportState.unfilteredSummary ?? reportState.summary;
    if (docSummary != null) {
      for (final v in docSummary.visits) {
        if (v.isFollowUp) continue;
        if (v.primaryDoctorName != null && v.primaryDoctorName!.trim().isNotEmpty) {
          addDoctorRaw(v.primaryDoctorName!);
        }
        for (final d in v.attendingDoctorNames) {
          addDoctorRaw(d);
        }
      }
      if (docSummary.visits.where((v) => !v.isFollowUp).isEmpty) {
        for (final p in docSummary.patients) {
          if (p.primaryDoctorName != null && p.primaryDoctorName!.trim().isNotEmpty) {
            addDoctorRaw(p.primaryDoctorName!);
          }
          for (final d in p.attendingDoctorNames) {
            addDoctorRaw(d);
          }
        }
      }
    }

    // Only show doctors who actually have patient data records in this camp scope (or are currently selected)
    final activeDoctors = doctorMap.values
        .map((d) => d.formattedLabel)
        .where((doc) =>
            _getDoctorCount(doc, docSummary) > 0 ||
            (_selectedDoctor != null && DoctorProfile.namesMatch(doc, _selectedDoctor!)))
        .toList();
    final finalDoctors = activeDoctors
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    final matchedSelectedDoctor = (_selectedDoctor != null && !finalDoctors.contains(_selectedDoctor))
        ? finalDoctors.where((d) => DoctorProfile.namesMatch(d, _selectedDoctor!)).firstOrNull
        : _selectedDoctor;
    final allDoctors = finalDoctors.toSet();

    // 1b. DYNAMIC NURSES: Strictly scoped to nurses who actually have patient data records,
    // canonically deduplicated across punctuation/spacing/prefix variants.
    final nurseMap = <String, NurseProfile>{};
    void addNurseRaw(String raw) {
      final parsed = NurseProfile.parse(raw);
      if (!parsed.isValid) return;
      final key = parsed.canonicalNameKey;
      if (key.isEmpty) return;
      final existing = nurseMap[key];
      nurseMap[key] = existing == null
          ? parsed
          : NurseProfile.pickPreferred(existing, parsed);
    }

    for (final camp in relevantCamps) {
      if (camp.showNurseOnForms) {
        for (final n in camp.nurseNames) {
          addNurseRaw(n);
        }
      }
    }
    if (docSummary != null) {
      for (final v in docSummary.visits) {
        if (v.isFollowUp) continue;
        if (v.primaryNurseName != null && v.primaryNurseName!.trim().isNotEmpty) {
          addNurseRaw(v.primaryNurseName!);
        }
        for (final n in v.attendingNurseNames) {
          addNurseRaw(n);
        }
      }
      if (docSummary.visits.where((v) => !v.isFollowUp).isEmpty) {
        for (final p in docSummary.patients) {
          if (p.primaryNurseName != null && p.primaryNurseName!.trim().isNotEmpty) {
            addNurseRaw(p.primaryNurseName!);
          }
          for (final n in p.attendingNurseNames) {
            addNurseRaw(n);
          }
        }
      }
    }

    final activeNurses = nurseMap.values
        .map((n) => n.formattedLabel)
        .where((nurse) =>
            _getNurseCount(nurse, docSummary) > 0 ||
            (_selectedNurse != null && NurseProfile.namesMatch(nurse, _selectedNurse!)))
        .toList();
    final finalNurses = activeNurses
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    final matchedSelectedNurse = (_selectedNurse != null && !finalNurses.contains(_selectedNurse))
        ? finalNurses.where((n) => NurseProfile.namesMatch(n, _selectedNurse!)).firstOrNull
        : _selectedNurse;
    final allNurses = finalNurses.toSet();

    // 2. DYNAMIC DIAGNOSES: Master Data + Clinical Records (case-insensitively deduplicated, >0 patients in camp scope)
    final dynamicDiagnosesMap = <String, String>{};
    for (final m in _campDiagnoses) {
      final clean = m.labelEn.trim();
      if (clean.isNotEmpty) {
        dynamicDiagnosesMap.putIfAbsent(clean.toLowerCase(), () => clean);
      }
    }
    if (docSummary != null) {
      for (final d in docSummary.diagnosisCounts.keys) {
        final clean = d.trim();
        if (clean.isNotEmpty) {
          dynamicDiagnosesMap.putIfAbsent(clean.toLowerCase(), () => clean);
        }
      }
      for (final v in docSummary.visits) {
        if (v.isFollowUp) continue;
        for (final d in v.diagnoses) {
          final clean = d.trim();
          if (clean.isNotEmpty) {
            dynamicDiagnosesMap.putIfAbsent(clean.toLowerCase(), () => clean);
          }
        }
      }
    }
    if (_selectedDiagnosis != null && _selectedDiagnosis!.trim().isNotEmpty) {
      final clean = _selectedDiagnosis!.trim();
      dynamicDiagnosesMap.putIfAbsent(clean.toLowerCase(), () => clean);
    }
    final sortedDiagnoses = dynamicDiagnosesMap.values
        .where((dx) => _getDiagnosisCount(dx, docSummary) > 0 || _selectedDiagnosis == dx)
        .toList()
      ..sort((a, b) {
        final countA = _getDiagnosisCount(a, docSummary);
        final countB = _getDiagnosisCount(b, docSummary);
        if (countA != countB) return countB.compareTo(countA);
        return a.toLowerCase().compareTo(b.toLowerCase());
      });

    // 3. DYNAMIC MEDICATIONS (Medication-only parity with Dashboard commit bb234e2c)
    final dynamicTreatments = <Map<String, String>>[
      {'key': 'medications', 'label': 'Any Medication Prescribed (औषधी दिइएको)'},
    ];
    final seenMedFoldedKeys = <String>{};
    for (final med in _campMedicines) {
      final clean = med.labelEn.trim();
      if (clean.isEmpty || !ReportingRepository.isRealMedication(clean)) continue;
      final key = 'med:${clean.toLowerCase()}';
      final folded = ReportingRepository.foldAccents(clean);
      final isSelected = _selectedTreatment != null &&
          _selectedTreatment!.startsWith('med:') &&
          ReportingRepository.foldAccents(_selectedTreatment!.substring(4).trim()) == folded;
      if ((_getTreatmentCount(key, docSummary) > 0 || isSelected) &&
          seenMedFoldedKeys.add(folded)) {
        dynamicTreatments.add({
          'key': key,
          'label': med.bilingualLabel,
        });
      }
    }
    if (docSummary != null) {
      for (final medName in docSummary.medicationDispensedCounts.keys) {
        final clean = medName.trim();
        if (clean.isEmpty || !ReportingRepository.isRealMedication(clean)) continue;
        final folded = ReportingRepository.foldAccents(clean);
        final key = 'med:${clean.toLowerCase()}';
        if (seenMedFoldedKeys.add(folded)) {
          dynamicTreatments.add({
            'key': key,
            'label': clean,
          });
        }
      }
    }

    // 3b. DYNAMIC SURGICAL REFERRAL OPTIONS (parity with Dashboard commit bb234e2c)
    final dynamicSurgicalReferrals = <Map<String, String>>[
      {'key': 'any', 'label': 'Referred for Surgery (सिफारिस)'},
      {'key': 'scheer', 'label': 'Scheer Memorial Hospital'},
      {'key': 'model', 'label': 'Model Hospital'},
      {'key': 'government', 'label': 'Local Government'},
    ];
    final seenHospNormKeys = <String>{
      'scheer memorial',
      'scheer memorial hospital',
      'model hospital',
      'loc government',
      'local government',
    };
    bool isBuiltInHospital(String normalized) {
      return ReportingRepository.surgicalReferralMatchesFilter(normalized, 'Scheer Memorial') ||
          ReportingRepository.surgicalReferralMatchesFilter(normalized, 'Model Hospital') ||
          ReportingRepository.surgicalReferralMatchesFilter(normalized, 'loc government');
    }

    for (final hosp in _campReferralHospitals) {
      final normalized = ClinicalConstants.normalizeSurgicalReferral(hosp.labelEn);
      if (normalized == null || normalized.isEmpty || isBuiltInHospital(normalized)) continue;
      final normKey = normalized.toLowerCase();
      final key = 'hosp:$normKey';
      final isSelected = _selectedSurgicalReferral != null &&
          _selectedSurgicalReferral!.startsWith('hosp:') &&
          ReportingRepository.surgicalReferralMatchesFilter(
            normalized,
            _selectedSurgicalReferral!.substring(5).trim(),
          );
      if ((_getTreatmentCount(key, docSummary) > 0 || isSelected) &&
          seenHospNormKeys.add(normKey)) {
        dynamicSurgicalReferrals.add({
          'key': key,
          'label': hosp.bilingualLabel,
        });
      }
    }
    if (docSummary != null) {
      for (final hospName in docSummary.surgicalReferralCounts.keys) {
        final normalized = ClinicalConstants.normalizeSurgicalReferral(hospName);
        if (normalized == null || normalized.isEmpty || isBuiltInHospital(normalized)) continue;
        final normKey = normalized.toLowerCase();
        final key = 'hosp:$normKey';
        if (seenHospNormKeys.add(normKey)) {
          dynamicSurgicalReferrals.add({
            'key': key,
            'label': normalized,
          });
        }
      }
    }
    if (_getTreatmentCount('surgery_done', docSummary) > 0 ||
        _selectedSurgicalReferral == 'surgery_done') {
      dynamicSurgicalReferrals.add({
        'key': 'surgery_done',
        'label': 'Surgery History / Done (शल्यक्रिया भएको)',
      });
    }
    dynamicSurgicalReferrals.add({
      'key': 'none',
      'label': 'No Referral (सिफारिस नभएको)',
    });
    final pessaryFittedCount = _getTreatmentCount('pessary', docSummary);

    String canonicalReasonOrComplaintKey(String raw) {
      final k = raw.trim().toLowerCase().replaceAll('_', ' ');
      if (k.contains('prolapse') || k.contains('hanging') || k.contains('खस्ने') || k.contains('खसेको')) return 'prolapse';
      if (k.contains('discharge') || k.contains('itching') || k.contains('स्राव') || k.contains('चिलाउने') || k.contains('सेतो')) return 'discharge';
      if (k.contains('urine') || k.contains('micturition') || k.contains('dysuria') || k.contains('पिसाब') || k.contains('incontinence')) return 'urine';
      if (k.contains('stool') || k.contains('bowel') || k.contains('constipation') || k.contains('दिसा')) return 'stool';
      final hasAbdomen = k.contains('abdomen') || k.contains('abdominal') || k.contains('तल्लो पेट');
      final hasBack = k.contains('back') || k.contains('backache') || k.contains('कम्मर') || k.contains('ढाड');
      if (hasAbdomen && !hasBack) return 'lower_abdomen_pain';
      if (hasBack && !hasAbdomen) return 'lower_back_pain';
      if (k.contains('pain') || k.contains('दुखाई') || k.contains('दुख्ने') || (hasAbdomen && hasBack)) return 'pain';
      if (k.contains('menstrual') || k.contains('महिनावारी') || k.contains('bleeding')) return 'menstrual';
      if (k.contains('infertility') || k.contains('बाँझोपन') || k.contains('निःसन्तान') || k.contains('निसन्तान')) return 'infertility';
      if (k.contains('oncology') || k.contains('cancer') || k.contains('क्यान्सर')) return 'oncology';
      if (k.contains('checkup') || k.contains('routine') || k.contains('जाँच')) return 'checkup';
      return k.replaceAll(RegExp(r'\s+'), ' ');
    }

    // Helper that enforces unique dropdown values (key), semantic categories, and display labels
    // so DropdownButton<String?> can never receive duplicate item values.
    void addUniqueOption({
      required List<Map<String, String>> target,
      required Set<String> seenKeys,
      required Set<String> seenSemanticKeys,
      required Set<String> seenLabels,
      required String key,
      required String label,
      required String semanticSource,
    }) {
      final cleanKey = key.trim().toLowerCase();
      final cleanLabel = label.trim();
      final labelLower = cleanLabel.toLowerCase();
      if (cleanKey.isEmpty || cleanLabel.isEmpty) return;
      final semKey = canonicalReasonOrComplaintKey(semanticSource);
      if (seenKeys.contains(cleanKey) ||
          seenSemanticKeys.contains(semKey) ||
          seenLabels.contains(labelLower)) {
        return;
      }
      seenKeys.add(cleanKey);
      seenSemanticKeys.add(semKey);
      seenLabels.add(labelLower);
      target.add({'key': cleanKey, 'label': cleanLabel});
    }

    // 4. DYNAMIC VISIT REASONS: Master Data + Actual Patient Records + Standard Categories (deduplicated)
    final candidateVisitReasons = <Map<String, String>>[];
    final seenReasonKeys = <String>{};
    final seenReasonSemanticKeys = <String>{};
    final seenReasonLabels = <String>{};
    for (final reason in _campVisitReasons.where((r) => r.isActive)) {
      final key = (reason.code.isNotEmpty ? reason.code : reason.labelEn).trim().toLowerCase();
      addUniqueOption(
        target: candidateVisitReasons,
        seenKeys: seenReasonKeys,
        seenSemanticKeys: seenReasonSemanticKeys,
        seenLabels: seenReasonLabels,
        key: key,
        label: reason.bilingualLabel,
        semanticSource: '${reason.code} ${reason.labelEn} ${reason.labelNe}',
      );
    }
    const standardVisitReasons = <Map<String, String>>[
      {'key': 'prolapse', 'label': 'Pelvic Organ Prolapse (आङ खस्ने)'},
      {'key': 'discharge', 'label': 'Discharge / Itching (स्राव/चिलाउने)'},
      {'key': 'urine', 'label': 'Urinary Difficulties (पिसाब समस्या)'},
      {'key': 'stool', 'label': 'Bowel / Constipation (दिसा समस्या)'},
      {'key': 'pain', 'label': 'Lower Abdominal / Back Pain (तल्लो पेट / कम्मर दुखाई)'},
      {'key': 'menstrual', 'label': 'Menstrual Disorder (महिनावारी)'},
      {'key': 'infertility', 'label': 'Infertility Screening (बाँझोपन)'},
      {'key': 'checkup', 'label': 'Routine Checkup (नियमित जाँच)'},
    ];
    for (final std in standardVisitReasons) {
      addUniqueOption(
        target: candidateVisitReasons,
        seenKeys: seenReasonKeys,
        seenSemanticKeys: seenReasonSemanticKeys,
        seenLabels: seenReasonLabels,
        key: std['key']!,
        label: std['label']!,
        semanticSource: '${std['key']} ${std['label']}',
      );
    }
    if (docSummary != null) {
      for (final p in docSummary.patients) {
        for (final r in p.reasonsForVisit) {
          final clean = r.trim();
          addUniqueOption(
            target: candidateVisitReasons,
            seenKeys: seenReasonKeys,
            seenSemanticKeys: seenReasonSemanticKeys,
            seenLabels: seenReasonLabels,
            key: clean.toLowerCase(),
            label: clean,
            semanticSource: clean,
          );
        }
      }
    }
    final dynamicVisitReasons = candidateVisitReasons
        .where((r) => _getVisitReasonCount(r['key']!, docSummary) > 0 || _selectedVisitReason == r['key'])
        .toList()
      ..sort((a, b) {
        final countA = _getVisitReasonCount(a['key']!, docSummary);
        final countB = _getVisitReasonCount(b['key']!, docSummary);
        if (countA != countB) return countB.compareTo(countA);
        return 0;
      });

    // 5. DYNAMIC CHIEF COMPLAINTS: Master Data + Actual Clinical Visits + Standard Categories (deduplicated)
    final candidateComplaints = <Map<String, String>>[];
    final seenCompKeys = <String>{};
    final seenCompSemanticKeys = <String>{};
    final seenCompLabels = <String>{};
    for (final comp in _campChiefComplaints.where((c) => c.isActive)) {
      final key = (comp.code.isNotEmpty ? comp.code : comp.labelEn).trim().toLowerCase();
      addUniqueOption(
        target: candidateComplaints,
        seenKeys: seenCompKeys,
        seenSemanticKeys: seenCompSemanticKeys,
        seenLabels: seenCompLabels,
        key: key,
        label: comp.bilingualLabel,
        semanticSource: '${comp.code} ${comp.labelEn} ${comp.labelNe}',
      );
    }
    const standardComplaints = <Map<String, String>>[
      {'key': 'prolapse', 'label': 'Pelvic Organ Prolapse (आङ खस्ने)'},
      {'key': 'discharge', 'label': 'Discharge / Itching (स्राव/चिलाउने)'},
      {'key': 'urine', 'label': 'Urinary Difficulties (पिसाब समस्या)'},
      {'key': 'stool', 'label': 'Bowel / Constipation (दिसा समस्या)'},
      {'key': 'lower_abdomen_pain', 'label': 'Lower Abdominal Pain (तल्लो पेट दुखाई)'},
      {'key': 'lower_back_pain', 'label': 'Lower Back Pain (कम्मर दुख्ने)'},
      {'key': 'menstrual', 'label': 'Menstrual Disorder (महिनावारी)'},
      {'key': 'infertility', 'label': 'Infertility Screening (बाँझोपन)'},
      {'key': 'checkup', 'label': 'Routine Checkup (नियमित जाँच)'},
    ];
    for (final std in standardComplaints) {
      addUniqueOption(
        target: candidateComplaints,
        seenKeys: seenCompKeys,
        seenSemanticKeys: seenCompSemanticKeys,
        seenLabels: seenCompLabels,
        key: std['key']!,
        label: std['label']!,
        semanticSource: '${std['key']} ${std['label']}',
      );
    }
    if (docSummary != null) {
      for (final v in docSummary.visits) {
        if (v.isFollowUp) continue;
        final cList = ReportingRepository.extractActiveVisitComplaints(v);
        for (final c in cList) {
          final displayLabel = ReportingRepository.canonicalStation1ComplaintLabels[c] ??
              ReportingRepository.canonicalStation1ComplaintLabels[c.replaceAll('_', ' ')] ??
              c;
          addUniqueOption(
            target: candidateComplaints,
            seenKeys: seenCompKeys,
            seenSemanticKeys: seenCompSemanticKeys,
            seenLabels: seenCompLabels,
            key: c.toLowerCase(),
            label: displayLabel,
            semanticSource: '$c $displayLabel',
          );
        }
      }
    }
    final dynamicComplaints = candidateComplaints
        .where((c) => _getComplaintCount(c['key']!, docSummary) > 0 || _selectedComplaint == c['key'])
        .toList()
      ..sort((a, b) {
        final countA = _getComplaintCount(a['key']!, docSummary);
        final countB = _getComplaintCount(b['key']!, docSummary);
        if (countA != countB) return countB.compareTo(countA);
        return 0;
      });

    // Reconcile any stale filter selections cleanly AFTER build instead of mutating state inside build().
    if (docSummary != null && !reportState.isLoading) {
      final staleDoc = _selectedDoctor != matchedSelectedDoctor;
      final staleNurse = _selectedNurse != matchedSelectedNurse;
      final staleDiag = _selectedDiagnosis != null && !sortedDiagnoses.contains(_selectedDiagnosis);
      final staleTx = _selectedTreatment != null && !dynamicTreatments.any((t) => t['key'] == _selectedTreatment);
      final staleSurg = _selectedSurgicalReferral != null && !dynamicSurgicalReferrals.any((s) => s['key'] == _selectedSurgicalReferral);
      final staleReason = _selectedVisitReason != null && !dynamicVisitReasons.any((r) => r['key'] == _selectedVisitReason);
      final staleComp = _selectedComplaint != null && !dynamicComplaints.any((c) => c['key'] == _selectedComplaint);
      if (staleDoc || staleNurse || staleDiag || staleTx || staleSurg || staleReason || staleComp) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          setState(() {
            if (staleDoc) _selectedDoctor = matchedSelectedDoctor;
            if (staleNurse) _selectedNurse = matchedSelectedNurse;
            if (staleDiag) _selectedDiagnosis = null;
            if (staleTx) _selectedTreatment = null;
            if (staleSurg) _selectedSurgicalReferral = null;
            if (staleReason) _selectedVisitReason = null;
            if (staleComp) _selectedComplaint = null;
          });
          if (staleDiag || staleTx || staleSurg || staleReason || staleComp || (staleDoc && matchedSelectedDoctor == null) || (staleNurse && matchedSelectedNurse == null)) {
            _onRefresh();
          }
        });
      }
    }

    final allCampsLabel = isSuperAdmin
        ? 'All Camp Records (समग्र क्याम्प)'
        : 'All My Assigned Camps (${visibleCamps.length})';

    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 68,
        elevation: 0,
        backgroundColor: Colors.transparent,
        flexibleSpace: AppTheme.brandAppBarFlexibleSpace,
        bottom: AppTheme.brandAppBarBottomLine,
        iconTheme: const IconThemeData(color: Color(0xFF1E0A38)),
        title: const Text(
          'Camp Clinical Reports',
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: Color(0xFF1E0A38),
            fontWeight: FontWeight.w800,
            fontSize: 18,
            letterSpacing: -0.3,
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'Refresh Analytics',
            icon: const Icon(Icons.refresh),
            onPressed: _onRefresh,
          ),
        ],
      ),
      body: (reportState.isLoading && reportState.summary == null)
          ? const Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  CircularProgressIndicator(color: AppTheme.primaryTeal),
                  SizedBox(height: 16),
                  Text(
                    'Aggregating clinical camp records...',
                    style: TextStyle(fontWeight: FontWeight.w500),
                  ),
                ],
              ),
            )
          : Stack(
              children: [
                LayoutBuilder(
                  builder: (context, constraints) {
                    final isDesktop = constraints.maxWidth >= 960;

                    if (isDesktop) {
                      return _buildDesktopLayout(
                        reportState: reportState,
                        reportVm: reportVm,
                        campState: campState,
                        user: user,
                        deviceId: deviceId,
                        deviceState: deviceState,
                        allDoctors: allDoctors,
                        allNurses: allNurses,
                        sortedDiagnoses: sortedDiagnoses,
                        dynamicTreatments: dynamicTreatments,
                        dynamicSurgicalReferrals: dynamicSurgicalReferrals,
                        pessaryFittedCount: pessaryFittedCount,
                        dynamicVisitReasons: dynamicVisitReasons,
                        dynamicComplaints: dynamicComplaints,
                        visibleCamps: visibleCamps,
                        allCampsLabel: allCampsLabel,
                      );
                    }

                    return _buildMobileStackedLayout(
                      reportState: reportState,
                      reportVm: reportVm,
                      campState: campState,
                      user: user,
                      deviceId: deviceId,
                      deviceState: deviceState,
                      allDoctors: allDoctors,
                      allNurses: allNurses,
                      sortedDiagnoses: sortedDiagnoses,
                      dynamicTreatments: dynamicTreatments,
                      dynamicSurgicalReferrals: dynamicSurgicalReferrals,
                      pessaryFittedCount: pessaryFittedCount,
                      dynamicVisitReasons: dynamicVisitReasons,
                      dynamicComplaints: dynamicComplaints,
                      visibleCamps: visibleCamps,
                      allCampsLabel: allCampsLabel,
                    );
                  },
                ),
              ],
            ),
    );
  }

  Widget _buildDesktopLayout({
    required ReportingState reportState,
    required ReportingViewModel reportVm,
    required CampState campState,
    required UserModel? user,
    required String deviceId,
    required DeviceSecurityState deviceState,
    required Set<String> allDoctors,
    required Set<String> allNurses,
    required List<String> sortedDiagnoses,
    required List<Map<String, String>> dynamicTreatments,
    required List<Map<String, String>> dynamicSurgicalReferrals,
    required int pessaryFittedCount,
    required List<Map<String, String>> dynamicVisitReasons,
    required List<Map<String, String>> dynamicComplaints,
    required List<CampModel> visibleCamps,
    required String allCampsLabel,
  }) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (reportState.isLoading)
            const Padding(
              padding: EdgeInsets.only(bottom: 12),
              child: ClipRRect(
                borderRadius: BorderRadius.all(Radius.circular(4)),
                child: LinearProgressIndicator(
                  color: AppTheme.primaryTeal,
                  backgroundColor: AppTheme.primaryLight,
                  minHeight: 4,
                ),
              ),
            ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // ── Left Sidebar: Dropdowns & Export Action Controls ──────────
              SizedBox(
                width: 320,
                child: _buildFilterSidebarCard(
                  reportState: reportState,
                  campState: campState,
                  user: user,
                  deviceId: deviceId,
                  allDoctors: allDoctors,
                  allNurses: allNurses,
                  sortedDiagnoses: sortedDiagnoses,
                  dynamicTreatments: dynamicTreatments,
                  dynamicSurgicalReferrals: dynamicSurgicalReferrals,
                  pessaryFittedCount: pessaryFittedCount,
                  dynamicVisitReasons: dynamicVisitReasons,
                  dynamicComplaints: dynamicComplaints,
                  visibleCamps: visibleCamps,
                  allCampsLabel: allCampsLabel,
                ),
              ),
              const SizedBox(width: 16),
              // ── Right Workspace (Expanded): KPIs + Tabs + Patient Master-Detail ──
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _buildFeedbackBanner(reportState, reportVm),
                    if (reportState.summary != null) ...[
                      _buildExecutiveKpis(reportState.summary!),
                      const SizedBox(height: 12),
                      _buildActiveFiltersBar(reportState),
                      const SizedBox(height: 4),
                      _buildTabbedAnalysisCard(
                        reportState: reportState,
                        campState: campState,
                        user: user,
                        deviceState: deviceState,
                        isDesktop: true,
                      ),
                    ] else ...[
                      const Padding(
                        padding: EdgeInsets.all(32.0),
                        child: Center(
                          child: Text(
                            'No patient records found for the selected camp.',
                            style: TextStyle(color: AppTheme.textSecondaryLight),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildMobileStackedLayout({
    required ReportingState reportState,
    required ReportingViewModel reportVm,
    required CampState campState,
    required UserModel? user,
    required String deviceId,
    required DeviceSecurityState deviceState,
    required Set<String> allDoctors,
    required Set<String> allNurses,
    required List<String> sortedDiagnoses,
    required List<Map<String, String>> dynamicTreatments,
    required List<Map<String, String>> dynamicSurgicalReferrals,
    required int pessaryFittedCount,
    required List<Map<String, String>> dynamicVisitReasons,
    required List<Map<String, String>> dynamicComplaints,
    required List<CampModel> visibleCamps,
    required String allCampsLabel,
  }) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (reportState.isLoading)
            const Padding(
              padding: EdgeInsets.only(bottom: 12),
              child: ClipRRect(
                borderRadius: BorderRadius.all(Radius.circular(4)),
                child: LinearProgressIndicator(
                  color: AppTheme.primaryTeal,
                  backgroundColor: AppTheme.primaryLight,
                  minHeight: 4,
                ),
              ),
            ),
          _buildCampSelectorAndExportBar(
            reportState: reportState,
            campState: campState,
            user: user,
            deviceId: deviceId,
            visibleCamps: visibleCamps,
            allCampsLabel: allCampsLabel,
          ),
          _buildFeedbackBanner(reportState, reportVm),
          const SizedBox(height: 12),
          _buildMobileFilterBar(
            reportState: reportState,
            allDoctors: allDoctors,
            allNurses: allNurses,
            sortedDiagnoses: sortedDiagnoses,
            dynamicTreatments: dynamicTreatments,
            dynamicSurgicalReferrals: dynamicSurgicalReferrals,
            pessaryFittedCount: pessaryFittedCount,
            dynamicVisitReasons: dynamicVisitReasons,
            dynamicComplaints: dynamicComplaints,
          ),
          const SizedBox(height: 16),
          if (reportState.summary != null) ...[
            _buildExecutiveKpis(reportState.summary!),
            const SizedBox(height: 12),
            _buildActiveFiltersBar(reportState),
            const SizedBox(height: 4),
            _buildTabbedAnalysisCard(
              reportState: reportState,
              campState: campState,
              user: user,
              deviceState: deviceState,
              isDesktop: false,
            ),
          ] else ...[
            const Padding(
              padding: EdgeInsets.all(32.0),
              child: Center(
                child: Text(
                  'No patient records found for the selected camp.',
                  style: TextStyle(color: AppTheme.textSecondaryLight),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildFeedbackBanner(ReportingState reportState, ReportingViewModel reportVm) {
    if (reportState.successMessage != null) {
      return Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AppTheme.successGreen.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: AppTheme.successGreen),
        ),
        child: Row(
          children: [
            const Icon(Icons.check_circle, color: AppTheme.successGreen),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    reportState.successMessage!,
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      color: AppTheme.successGreen,
                      fontSize: 13,
                    ),
                  ),
                  if (reportState.lastExportPath != null) ...[
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          kIsWeb ? 'Saved to browser Downloads folder' : 'Saved to ${reportState.lastExportPath}',
                          style: const TextStyle(fontSize: 11, color: AppTheme.textSecondaryLight),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        if (!kIsWeb && reportState.lastExportPath!.isNotEmpty) ...[
                          TextButton.icon(
                            style: TextButton.styleFrom(
                              foregroundColor: AppTheme.primaryTeal,
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            icon: const Icon(Icons.open_in_new_rounded, size: 14),
                            label: const Text('Review', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                            onPressed: () => FileDownloadHelper.openFile(reportState.lastExportPath!),
                          ),
                          IconButton(
                            icon: const Icon(Icons.share_rounded, size: 16, color: AppTheme.primaryTeal),
                            tooltip: 'Share / Print',
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(),
                            onPressed: () => FileDownloadHelper.shareFile(reportState.lastExportPath!),
                          ),
                        ],
                      ],
                    ),
                  ],
                ],
              ),
            ),
            IconButton(
              icon: const Icon(Icons.close, size: 16),
              onPressed: () => reportVm.clearFeedback(),
            ),
          ],
        ),
      );
    }
    if (reportState.errorMessage != null) {
      return Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AppTheme.dangerRose.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: AppTheme.dangerRose),
        ),
        child: Row(
          children: [
            const Icon(Icons.error_outline, color: AppTheme.dangerRose),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                reportState.errorMessage!,
                style: const TextStyle(color: AppTheme.dangerRose, fontSize: 13),
              ),
            ),
            IconButton(
              icon: const Icon(Icons.close, size: 16),
              onPressed: () => reportVm.clearFeedback(),
            ),
          ],
        ),
      );
    }
    return const SizedBox.shrink();
  }

  Widget _buildActiveFiltersBar(ReportingState reportState) {
    final activeFilters = <Widget>[];

    if (_startDate != null || _endDate != null) {
      final dateText = (_startDate != null && _endDate != null)
          ? '${_formatShortBsAdDate(_startDate!)} - ${_formatShortBsAdDate(_endDate!)}'
          : (_startDate != null ? 'From ${_formatShortBsAdDate(_startDate!)}' : 'To ${_formatShortBsAdDate(_endDate!)}');
      activeFilters.add(_buildFilterChip(
        label: 'Date: $dateText',
        icon: Icons.calendar_today_outlined,
        onDeleted: () {
          setState(() {
            _startDate = null;
            _endDate = null;
          });
          _onRefresh();
        },
      ));
    }

    if (_selectedDoctor != null) {
      activeFilters.add(_buildFilterChip(
        label: DoctorProfile.parse(_selectedDoctor!).formattedLabel,
        icon: Icons.medical_services_outlined,
        onDeleted: () {
          setState(() => _selectedDoctor = null);
          _onRefresh();
        },
      ));
    }

    if (_selectedNurse != null) {
      activeFilters.add(_buildFilterChip(
        label: 'Nurse: $_selectedNurse',
        icon: Icons.person_pin_circle_outlined,
        onDeleted: () {
          setState(() => _selectedNurse = null);
          _onRefresh();
        },
      ));
    }

    if (_selectedDiagnosis != null) {
      activeFilters.add(_buildFilterChip(
        label: _selectedDiagnosis!,
        icon: Icons.healing,
        onDeleted: () {
          setState(() => _selectedDiagnosis = null);
          _onRefresh();
        },
      ));
    }

    if (_selectedPopStage != null) {
      final stageLabel = _selectedPopStage == 'unrecorded'
          ? 'POP: Not Recorded'
          : (_selectedPopStage == '0'
              ? 'POP: Stage 0'
              : (_selectedPopStage == '1'
                  ? 'POP: Stage 1'
                  : (_selectedPopStage == '2'
                      ? 'POP: Stage 2'
                      : (_selectedPopStage == '3'
                          ? 'POP: Stage 3'
                          : (_selectedPopStage == '4'
                              ? 'POP: Stage 4'
                              : (_selectedPopStage == '2+' ? 'POP: Stage >= 2' : 'POP: Stage 3-4'))))));
      activeFilters.add(_buildFilterChip(
        label: stageLabel,
        icon: Icons.straighten_outlined,
        onDeleted: () {
          setState(() => _selectedPopStage = null);
          _onRefresh();
        },
      ));
    }

    if (_selectedTreatment != null) {
      String txLabel = _selectedTreatment == 'medications'
          ? 'Any Medication Prescribed'
          : _selectedTreatment!;
      if (_selectedTreatment!.startsWith('med:')) {
        final medName = _selectedTreatment!.substring(4);
        final found = _campMedicines
            .where((m) => ReportingRepository.foldAccents(m.labelEn) == ReportingRepository.foldAccents(medName))
            .firstOrNull;
        txLabel = found?.labelEn ?? medName;
      }
      activeFilters.add(_buildFilterChip(
        label: txLabel,
        icon: Icons.medication_liquid_rounded,
        onDeleted: () {
          setState(() => _selectedTreatment = null);
          _onRefresh();
        },
      ));
    }

    if (_selectedSurgicalReferral != null) {
      const surgMap = {
        'any': 'Referred for Surgery',
        'scheer': 'Scheer Memorial Hospital',
        'model': 'Model Hospital',
        'government': 'Local Government',
        'surgery_done': 'Surgery History / Done',
        'none': 'No Referral',
      };
      String surgLabel = surgMap[_selectedSurgicalReferral] ?? _selectedSurgicalReferral!;
      if (_selectedSurgicalReferral!.startsWith('hosp:')) {
        final hospName = _selectedSurgicalReferral!.substring(5);
        final found = _campReferralHospitals
            .where((h) => ReportingRepository.surgicalReferralMatchesFilter(h.labelEn, hospName))
            .firstOrNull;
        surgLabel = found?.labelEn ?? ClinicalConstants.normalizeSurgicalReferral(hospName) ?? hospName;
      }
      activeFilters.add(_buildFilterChip(
        label: surgLabel,
        icon: Icons.local_hospital_outlined,
        onDeleted: () {
          setState(() => _selectedSurgicalReferral = null);
          _onRefresh();
        },
      ));
    }

    if (_pessaryOnly) {
      activeFilters.add(_buildFilterChip(
        label: 'Pessary Fitted',
        icon: Icons.donut_large_rounded,
        onDeleted: () {
          setState(() => _pessaryOnly = false);
          _onRefresh();
        },
      ));
    }

    if (_selectedVisitReason != null) {
      final reasonMap = {
        'prolapse': 'Prolapse / Mass',
        'discharge': 'Discharge / Itching',
        'urine': 'Urinary Problem',
        'stool': 'Bowel Problem',
        'pain': 'Lower Abdominal Pain',
        'menstrual': 'Menstrual Problem',
        'infertility': 'Infertility',
        'checkup': 'Routine Checkup',
      };
      String reasonLabel = reasonMap[_selectedVisitReason] ?? _selectedVisitReason!;
      final found = _campVisitReasons.where((r) =>
          r.code.toLowerCase() == _selectedVisitReason!.toLowerCase() ||
          r.labelEn.toLowerCase() == _selectedVisitReason!.toLowerCase()).firstOrNull;
      if (found != null) {
        reasonLabel = found.labelEn;
      }
      activeFilters.add(_buildFilterChip(
        label: 'Reason: $reasonLabel',
        icon: Icons.how_to_reg_outlined,
        onDeleted: () {
          setState(() => _selectedVisitReason = null);
          _onRefresh();
        },
      ));
    }

    if (_selectedComplaint != null) {
      final compMap = {
        'prolapse': 'Mass / Prolapse',
        'discharge': 'Discharge / Itching',
        'urine': 'Urinary Problem',
        'stool': 'Bowel Problem',
        'lower_abdomen_pain': 'Lower Abdominal Pain',
        'lower_back_pain': 'Lower Back Pain',
        'pain': 'Pelvic Pain',
        'menstrual': 'Menstrual Problem',
        'infertility': 'Infertility',
        'checkup': 'Routine Checkup',
      };
      String compLabel = compMap[_selectedComplaint] ?? _selectedComplaint!;
      final found = _campChiefComplaints.where((c) =>
          c.code.toLowerCase() == _selectedComplaint!.toLowerCase() ||
          c.labelEn.toLowerCase() == _selectedComplaint!.toLowerCase()).firstOrNull;
      if (found != null) {
        compLabel = found.labelEn;
      }
      activeFilters.add(_buildFilterChip(
        label: 'Complaint: $compLabel',
        icon: Icons.report_problem_outlined,
        onDeleted: () {
          setState(() => _selectedComplaint = null);
          _onRefresh();
        },
      ));
    }

    if (_selectedTreatmentLevel != null) {
      final tLabel = (_selectedTreatmentLevel == 'counseling' || _selectedTreatmentLevel == 'council_level')
          ? 'Consultation: Counseling (काउन्सिलिङ)'
          : ((_selectedTreatmentLevel == 'gyno_checkup' || _selectedTreatmentLevel == 'full_check_up')
              ? 'Consultation: Gynocheckup (गाइनो जाँच)'
              : 'Consultation: Unassigned');
      activeFilters.add(_buildFilterChip(
        label: tLabel,
        icon: Icons.layers_outlined,
        onDeleted: () {
          setState(() => _selectedTreatmentLevel = null);
          _onRefresh();
        },
      ));
    }

    if (activeFilters.isEmpty) return const SizedBox.shrink();

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: AppTheme.primaryTeal.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppTheme.primaryTeal.withValues(alpha: 0.2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              const Icon(Icons.filter_alt, size: 16, color: AppTheme.primaryTeal),
              const SizedBox(width: 8),
              Text(
                'Active Filters (${activeFilters.length}):',
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppTheme.primaryDark),
              ),
              const Spacer(),
              TextButton(
                onPressed: _clearAllFilters,
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  foregroundColor: AppTheme.dangerRose,
                ),
                child: const Text('Clear All', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: activeFilters,
          ),
        ],
      ),
    );
  }

  Widget _buildFilterChip({
    required String label,
    IconData? icon,
    required VoidCallback onDeleted,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppTheme.primaryTeal.withValues(alpha: 0.4)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 12, color: AppTheme.primaryTeal),
            const SizedBox(width: 4),
          ],
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 220),
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: AppTheme.primaryDark),
            ),
          ),
          const SizedBox(width: 4),
          InkWell(
            onTap: onDeleted,
            borderRadius: BorderRadius.circular(10),
            child: const Icon(Icons.close, size: 12, color: Colors.grey),
          ),
        ],
      ),
    );
  }

  Widget _buildFilterSidebarCard({
    required ReportingState reportState,
    required CampState campState,
    required UserModel? user,
    required String deviceId,
    required Set<String> allDoctors,
    required Set<String> allNurses,
    required List<String> sortedDiagnoses,
    required List<Map<String, String>> dynamicTreatments,
    required List<Map<String, String>> dynamicSurgicalReferrals,
    required int pessaryFittedCount,
    required List<Map<String, String>> dynamicVisitReasons,
    required List<Map<String, String>> dynamicComplaints,
    required List<CampModel> visibleCamps,
    required String allCampsLabel,
  }) {
    final activeFiltersCount = (_startDate != null ? 1 : 0) +
        (_endDate != null ? 1 : 0) +
        (_selectedDoctor != null ? 1 : 0) +
        (_selectedNurse != null ? 1 : 0) +
        (_selectedDiagnosis != null ? 1 : 0) +
        (_selectedPopStage != null ? 1 : 0) +
        (_selectedVisitReason != null ? 1 : 0) +
        (_selectedTreatment != null ? 1 : 0) +
        (_selectedSurgicalReferral != null ? 1 : 0) +
        (_pessaryOnly ? 1 : 0) +
        (_selectedComplaint != null ? 1 : 0) +
        (_selectedTreatmentLevel != null ? 1 : 0);
    final hasActiveFilter = activeFiltersCount > 0;

    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(Icons.tune_rounded, color: AppTheme.primaryTeal, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Row(
                    children: [
                      const Flexible(
                        child: Text(
                          'Filters & Export',
                          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: AppTheme.primaryDark),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (hasActiveFilter) ...[
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                          decoration: BoxDecoration(
                            color: AppTheme.primaryTeal,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            '$activeFiltersCount',
                            style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (hasActiveFilter)
                  TextButton.icon(
                    onPressed: _clearAllFilters,
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      foregroundColor: AppTheme.dangerRose,
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    ),
                    icon: const Icon(Icons.clear_all, size: 14),
                    label: const Text('Reset', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                  ),
              ],
            ),
            const Divider(height: 20),

            // 1. Target Camp Dropdown
            const Row(
              children: [
                Icon(Icons.location_on_outlined, color: AppTheme.primaryTeal, size: 16),
                SizedBox(width: 6),
                Expanded(
                  child: Text('Select Camp Target:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13), overflow: TextOverflow.ellipsis),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
              decoration: BoxDecoration(
                border: Border.all(color: AppTheme.borderLight),
                borderRadius: BorderRadius.circular(8),
              ),
              child: DropdownButtonHideUnderline(
                child: DropdownButton<String?>(
                  isExpanded: true,
                  value: visibleCamps.any((c) => c.id == reportState.selectedCampId) ? reportState.selectedCampId : null,
                  hint: Text(allCampsLabel, style: const TextStyle(fontSize: 12)),
                  items: [
                    DropdownMenuItem<String?>(
                      value: null,
                      child: Text(allCampsLabel, style: const TextStyle(fontSize: 12), overflow: TextOverflow.ellipsis),
                    ),
                    ...visibleCamps.map(
                      (c) => DropdownMenuItem<String?>(
                        value: c.id,
                        child: Text('${c.campCode} - ${c.name}', style: const TextStyle(fontSize: 12), overflow: TextOverflow.ellipsis),
                      ),
                    ),
                  ],
                  onChanged: _onCampChanged,
                ),
              ),
            ),
            const SizedBox(height: 14),

            // 2. Date Range Filter
            const Row(
              children: [
                Icon(Icons.date_range_outlined, color: AppTheme.primaryTeal, size: 16),
                SizedBox(width: 6),
                Expanded(
                  child: Text('Date Range Filter:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13), overflow: TextOverflow.ellipsis),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: GestureDetector(
                    onTap: () => _pickStartDate(context),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: _startDate != null ? AppTheme.primaryTeal : const Color(0xFFCBD5E1)),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.calendar_today_outlined, size: 12, color: AppTheme.primaryTeal),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              _startDate != null ? _formatShortBsAdDate(_startDate!) : 'From date',
                              style: TextStyle(
                                fontSize: 11,
                                color: _startDate != null ? AppTheme.primaryDark : Colors.grey,
                                fontWeight: _startDate != null ? FontWeight.w600 : FontWeight.normal,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 4),
                  child: Text('→', style: TextStyle(color: AppTheme.primaryTeal, fontWeight: FontWeight.bold)),
                ),
                Expanded(
                  child: GestureDetector(
                    onTap: () => _pickEndDate(context),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: _endDate != null ? AppTheme.primaryTeal : const Color(0xFFCBD5E1)),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.calendar_today_outlined, size: 12, color: AppTheme.primaryTeal),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              _endDate != null ? _formatShortBsAdDate(_endDate!) : 'To date',
                              style: TextStyle(
                                fontSize: 11,
                                color: _endDate != null ? AppTheme.primaryDark : Colors.grey,
                                fontWeight: _endDate != null ? FontWeight.w600 : FontWeight.normal,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
            if (_startDate != null || _endDate != null) ...[
              const SizedBox(height: 6),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _applyDateFilter,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppTheme.primaryTeal,
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(vertical: 4),
                  ),
                  icon: const Icon(Icons.filter_alt_outlined, size: 13),
                  label: const Text('Apply Date Filter', style: TextStyle(fontSize: 11)),
                ),
              ),
            ],
            const SizedBox(height: 14),

            // 3. Attending Doctor Filter (with dynamic count)
            const Row(
              children: [
                Icon(Icons.medical_services_outlined, color: AppTheme.primaryTeal, size: 16),
                SizedBox(width: 6),
                Expanded(
                  child: Text('Doctor Filter (Dynamic):', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13), overflow: TextOverflow.ellipsis),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: _selectedDoctor != null ? AppTheme.primaryTeal : const Color(0xFFCBD5E1)),
              ),
              child: DropdownButtonHideUnderline(
                child: DropdownButton<String?>(
                  value: allDoctors.contains(_selectedDoctor) ? _selectedDoctor : null,
                  isDense: true,
                  isExpanded: true,
                  hint: const Text('All Doctors', style: TextStyle(fontSize: 12, color: Colors.grey)),
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text(
                        'All Doctors',
                        style: TextStyle(fontSize: 12),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    ...allDoctors.map((doc) {
                      return DropdownMenuItem<String?>(
                        value: doc,
                        child: Text(
                          DoctorProfile.parse(doc).formattedLabel,
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                          overflow: TextOverflow.ellipsis,
                        ),
                      );
                    }),
                  ],
                  onChanged: (val) {
                    setState(() => _selectedDoctor = val);
                    _onRefresh();
                  },
                ),
              ),
            ),
            const SizedBox(height: 14),

            // 3b. Dynamic Nurse Filter (with dynamic count)
            const Row(
              children: [
                Icon(Icons.person_pin_circle_outlined, color: Color(0xFFDB2777), size: 16),
                SizedBox(width: 6),
                Expanded(
                  child: Text('Attending Nurse Filter:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13), overflow: TextOverflow.ellipsis),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: _selectedNurse != null ? const Color(0xFFDB2777) : const Color(0xFFCBD5E1)),
              ),
              child: DropdownButtonHideUnderline(
                child: DropdownButton<String?>(
                  value: allNurses.contains(_selectedNurse) ? _selectedNurse : null,
                  isDense: true,
                  isExpanded: true,
                  hint: const Text('All Nurses', style: TextStyle(fontSize: 12, color: Colors.grey)),
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text(
                        'All Nurses',
                        style: TextStyle(fontSize: 12),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    ...allNurses.map((nurse) {
                      return DropdownMenuItem<String?>(
                        value: nurse,
                        child: Text(
                          nurse,
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                          overflow: TextOverflow.ellipsis,
                        ),
                      );
                    }),
                  ],
                  onChanged: (val) {
                    setState(() => _selectedNurse = val);
                    _onRefresh();
                  },
                ),
              ),
            ),
            const SizedBox(height: 14),

            // 4. Dynamic Diagnosis Filter (with dynamic count)
            const Row(
              children: [
                Icon(Icons.healing, color: AppTheme.primaryTeal, size: 16),
                SizedBox(width: 6),
                Expanded(
                  child: Text('Diagnosis Filter (Dynamic):', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13), overflow: TextOverflow.ellipsis),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: _selectedDiagnosis != null ? AppTheme.primaryTeal : const Color(0xFFCBD5E1)),
              ),
              child: DropdownButtonHideUnderline(
                child: DropdownButton<String?>(
                  value: sortedDiagnoses.contains(_selectedDiagnosis) ? _selectedDiagnosis : null,
                  isDense: true,
                  isExpanded: true,
                  hint: const Text('All Diagnoses', style: TextStyle(fontSize: 12, color: Colors.grey)),
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text(
                        'All Diagnoses',
                        style: TextStyle(fontSize: 12),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    ...sortedDiagnoses.map((dx) {
                      return DropdownMenuItem<String?>(
                        value: dx,
                        child: Text(dx, style: const TextStyle(fontSize: 12), overflow: TextOverflow.ellipsis),
                      );
                    }),
                  ],
                  onChanged: (val) {
                    setState(() => _selectedDiagnosis = val);
                    _onRefresh();
                  },
                ),
              ),
            ),
            const SizedBox(height: 14),

            // 5. POP Staging Filter (with dynamic count)
            const Row(
              children: [
                Icon(Icons.straighten_outlined, color: AppTheme.primaryTeal, size: 16),
                SizedBox(width: 6),
                Expanded(
                  child: Text('POP Prolapse Stage (Highest):', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13), overflow: TextOverflow.ellipsis),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: _selectedPopStage != null ? AppTheme.primaryTeal : const Color(0xFFCBD5E1)),
              ),
              child: DropdownButtonHideUnderline(
                child: DropdownButton<String?>(
                  value: _selectedPopStage,
                  isDense: true,
                  isExpanded: true,
                  hint: const Text('All POP Stages (Highest)', style: TextStyle(fontSize: 12, color: Colors.grey)),
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text('All POP Stages (Highest)', style: TextStyle(fontSize: 12), overflow: TextOverflow.ellipsis),
                    ),
                    ...[
                      {'key': '0', 'label': 'Stage 0 (Normal / No Prolapse)'},
                      {'key': '1', 'label': 'Stage 1 (Mild Prolapse)'},
                      {'key': '2', 'label': 'Stage 2 (Moderate Prolapse)'},
                      {'key': '3', 'label': 'Stage 3 (Severe Prolapse)'},
                      {'key': '4', 'label': 'Stage 4 (Complete Procidentia)'},
                      {'key': '2+', 'label': 'Stage >= 2 (Significant Prolapse)'},
                      {'key': '3+', 'label': 'Stage 3-4 (Severe / Procidentia)'},
                      {'key': 'unrecorded', 'label': 'Not Recorded / Blank POP'},
                    ].map((item) {
                      return DropdownMenuItem<String?>(
                        value: item['key'],
                        child: Text(item['label']!, style: const TextStyle(fontSize: 12), overflow: TextOverflow.ellipsis),
                      );
                    }),
                  ],
                  onChanged: (val) {
                    setState(() => _selectedPopStage = val);
                    _onRefresh();
                  },
                ),
              ),
            ),
            const SizedBox(height: 14),

            // 6. Reason for Visit Filter (Dynamic with live count)
            const Row(
              children: [
                Icon(Icons.how_to_reg_outlined, color: AppTheme.primaryTeal, size: 16),
                SizedBox(width: 6),
                Expanded(
                  child: Text('Reason for Visit (Dynamic):', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13), overflow: TextOverflow.ellipsis),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: _selectedVisitReason != null ? AppTheme.primaryTeal : const Color(0xFFCBD5E1)),
              ),
              child: DropdownButtonHideUnderline(
                child: DropdownButton<String?>(
                  value: dynamicVisitReasons.any((r) => r['key'] == _selectedVisitReason) ? _selectedVisitReason : null,
                  isDense: true,
                  isExpanded: true,
                  hint: const Text('All Visit Reasons', style: TextStyle(fontSize: 12, color: Colors.grey)),
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text('All Visit Reasons', style: TextStyle(fontSize: 12), overflow: TextOverflow.ellipsis),
                    ),
                    ...dynamicVisitReasons.map((item) {
                      return DropdownMenuItem<String?>(
                        value: item['key'],
                        child: Text(item['label']!, style: const TextStyle(fontSize: 12), overflow: TextOverflow.ellipsis),
                      );
                    }),
                  ],
                  onChanged: (val) {
                    setState(() => _selectedVisitReason = val);
                    _onRefresh();
                  },
                ),
              ),
            ),
            const SizedBox(height: 14),

            // 7. Medication Filter (Medication-only parity with Dashboard commit bb234e2c)
            const Row(
              children: [
                Icon(Icons.medication_liquid_rounded, color: AppTheme.primaryTeal, size: 16),
                SizedBox(width: 6),
                Expanded(
                  child: Text('Medication (औषधी):', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13), overflow: TextOverflow.ellipsis),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: _selectedTreatment != null ? AppTheme.primaryTeal : const Color(0xFFCBD5E1)),
              ),
              child: DropdownButtonHideUnderline(
                child: DropdownButton<String?>(
                  key: const ValueKey('camp_report_medication_dropdown'),
                  value: dynamicTreatments.any((t) => t['key'] == _selectedTreatment) ? _selectedTreatment : null,
                  isDense: true,
                  isExpanded: true,
                  hint: const Text('All Medications (सबै औषधी)', style: TextStyle(fontSize: 12, color: Colors.grey)),
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text('All Medications (सबै औषधी)', style: TextStyle(fontSize: 12), overflow: TextOverflow.ellipsis),
                    ),
                    ...dynamicTreatments.map((item) {
                      return DropdownMenuItem<String?>(
                        value: item['key'],
                        child: Text(item['label']!, style: const TextStyle(fontSize: 12), overflow: TextOverflow.ellipsis),
                      );
                    }),
                  ],
                  onChanged: (val) {
                    setState(() => _selectedTreatment = val);
                    _onRefresh();
                  },
                ),
              ),
            ),
            const SizedBox(height: 14),

            // 7b. Surgical Referral Filter (dedicated dropdown, parity with Dashboard bb234e2c)
            const Row(
              children: [
                Icon(Icons.local_hospital_outlined, color: AppTheme.primaryTeal, size: 16),
                SizedBox(width: 6),
                Expanded(
                  child: Text('Surgical Referral (शल्यक्रिया प्रेषण):', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13), overflow: TextOverflow.ellipsis),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: _selectedSurgicalReferral != null ? AppTheme.primaryTeal : const Color(0xFFCBD5E1)),
              ),
              child: DropdownButtonHideUnderline(
                child: DropdownButton<String?>(
                  key: const ValueKey('camp_report_surgery_dropdown'),
                  value: dynamicSurgicalReferrals.any((s) => s['key'] == _selectedSurgicalReferral)
                      ? _selectedSurgicalReferral
                      : null,
                  isDense: true,
                  isExpanded: true,
                  hint: const Text('All / Any (सबै)', style: TextStyle(fontSize: 12, color: Colors.grey)),
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text('All / Any (सबै)', style: TextStyle(fontSize: 12), overflow: TextOverflow.ellipsis),
                    ),
                    ...dynamicSurgicalReferrals.map((item) {
                      return DropdownMenuItem<String?>(
                        value: item['key'],
                        child: Text(item['label']!, style: const TextStyle(fontSize: 12), overflow: TextOverflow.ellipsis),
                      );
                    }),
                  ],
                  onChanged: (val) {
                    setState(() => _selectedSurgicalReferral = val);
                    _onRefresh();
                  },
                ),
              ),
            ),
            const SizedBox(height: 10),

            // 7c. Pessary Fitted Quick FilterChip (parity with Dashboard bb234e2c)
            Align(
              alignment: Alignment.centerLeft,
              child: FilterChip(
                key: const ValueKey('camp_report_pessary_chip'),
                avatar: Icon(
                  Icons.donut_large_rounded,
                  size: 15,
                  color: _pessaryOnly ? AppTheme.primaryTeal : AppTheme.textSecondaryLight,
                ),
                label: Text(
                  'Pessary Fitted (रिङ पेसरी) ($pessaryFittedCount)',
                  style: const TextStyle(fontSize: 11.5),
                ),
                selected: _pessaryOnly,
                selectedColor: AppTheme.primaryTeal.withValues(alpha: 0.14),
                checkmarkColor: AppTheme.primaryTeal,
                side: BorderSide(
                  color: _pessaryOnly ? AppTheme.primaryTeal : const Color(0xFFCBD5E1),
                ),
                visualDensity: VisualDensity.compact,
                onSelected: (val) {
                  setState(() => _pessaryOnly = val);
                  _onRefresh();
                },
              ),
            ),
            const SizedBox(height: 14),

            // 7. Chief Complaints Filter (with dynamic count)
            const Row(
              children: [
                Icon(Icons.report_problem_outlined, color: AppTheme.primaryTeal, size: 16),
                SizedBox(width: 6),
                Expanded(
                  child: Text('Chief Complaint (Dynamic):', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13), overflow: TextOverflow.ellipsis),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: _selectedComplaint != null ? AppTheme.primaryTeal : const Color(0xFFCBD5E1)),
              ),
              child: DropdownButtonHideUnderline(
                child: DropdownButton<String?>(
                  value: dynamicComplaints.any((c) => c['key'] == _selectedComplaint) ? _selectedComplaint : null,
                  isDense: true,
                  isExpanded: true,
                  hint: const Text('All Complaints', style: TextStyle(fontSize: 12, color: Colors.grey)),
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text('All Complaints', style: TextStyle(fontSize: 12), overflow: TextOverflow.ellipsis),
                    ),
                    ...dynamicComplaints.map((item) {
                      return DropdownMenuItem<String?>(
                        value: item['key'],
                        child: Text(item['label']!, style: const TextStyle(fontSize: 12), overflow: TextOverflow.ellipsis),
                      );
                    }),
                  ],
                  onChanged: (val) {
                    setState(() => _selectedComplaint = val);
                    _onRefresh();
                  },
                ),
              ),
            ),
            const SizedBox(height: 14),

            // 7b. Consultation Filter (परामर्श)
            const Row(
              children: [
                Icon(Icons.medical_information_outlined, color: AppTheme.primaryTeal, size: 16),
                SizedBox(width: 6),
                Expanded(
                  child: Text('Consultation (परामर्श):', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13), overflow: TextOverflow.ellipsis),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: _selectedTreatmentLevel != null ? AppTheme.primaryTeal : const Color(0xFFCBD5E1)),
              ),
              child: DropdownButtonHideUnderline(
                child: DropdownButton<String?>(
                  value: (_selectedTreatmentLevel == 'council_level' || _selectedTreatmentLevel == 'counseling')
                      ? 'counseling'
                      : ((_selectedTreatmentLevel == 'full_check_up' || _selectedTreatmentLevel == 'gyno_checkup')
                          ? 'gyno_checkup'
                          : _selectedTreatmentLevel),
                  isDense: true,
                  isExpanded: true,
                  hint: const Text('All Consultations', style: TextStyle(fontSize: 12, color: Colors.grey)),
                  items: const [
                    DropdownMenuItem<String?>(
                      value: null,
                      child: Text('All Consultations (सबै परामर्श)', style: TextStyle(fontSize: 12), overflow: TextOverflow.ellipsis),
                    ),
                    DropdownMenuItem<String?>(
                      value: 'counseling',
                      child: Text('Counseling (काउन्सिलिङ)', style: TextStyle(fontSize: 12), overflow: TextOverflow.ellipsis),
                    ),
                    DropdownMenuItem<String?>(
                      value: 'gyno_checkup',
                      child: Text('Gynocheckup (गाइनो जाँच)', style: TextStyle(fontSize: 12), overflow: TextOverflow.ellipsis),
                    ),
                    DropdownMenuItem<String?>(
                      value: 'none',
                      child: Text('Unassigned / Routine (तोकिएको छैन)', style: TextStyle(fontSize: 12), overflow: TextOverflow.ellipsis),
                    ),
                  ],
                  onChanged: (val) {
                    setState(() => _selectedTreatmentLevel = val);
                    _onRefresh();
                  },
                ),
              ),
            ),

            const Divider(height: 28),

            // 8. Export Action Buttons
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.primaryTeal,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 12),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
              ),
              icon: reportState.isExportingPdf
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                    )
                  : const Icon(Icons.picture_as_pdf, size: 18),
              label: Text(
                reportState.isExportingPdf ? 'Generating PDF...' : 'Export PDF (पिडिएफ)',
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
                overflow: TextOverflow.ellipsis,
              ),
              onPressed: reportState.isExportingPdf || reportState.isExportingExcel
                  ? null
                  : () => _exportPdf(user, deviceId),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 12),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
              ),
              icon: reportState.isExportingExcel
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.table_view, color: AppTheme.successGreen, size: 18),
              label: Text(
                reportState.isExportingExcel ? 'Generating Excel...' : 'Export Excel (एक्सेल)',
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
                overflow: TextOverflow.ellipsis,
              ),
              onPressed: reportState.isExportingPdf || reportState.isExportingExcel
                  ? null
                  : () => _exportExcel(user, deviceId),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMobileFilterBar({
    required ReportingState reportState,
    required Set<String> allDoctors,
    required Set<String> allNurses,
    required List<String> sortedDiagnoses,
    required List<Map<String, String>> dynamicTreatments,
    required List<Map<String, String>> dynamicSurgicalReferrals,
    required int pessaryFittedCount,
    required List<Map<String, String>> dynamicVisitReasons,
    required List<Map<String, String>> dynamicComplaints,
  }) {
    final activeFiltersCount = (_startDate != null ? 1 : 0) +
        (_endDate != null ? 1 : 0) +
        (_selectedDoctor != null ? 1 : 0) +
        (_selectedNurse != null ? 1 : 0) +
        (_selectedDiagnosis != null ? 1 : 0) +
        (_selectedPopStage != null ? 1 : 0) +
        (_selectedVisitReason != null ? 1 : 0) +
        (_selectedTreatment != null ? 1 : 0) +
        (_selectedSurgicalReferral != null ? 1 : 0) +
        (_pessaryOnly ? 1 : 0) +
        (_selectedComplaint != null ? 1 : 0) +
        (_selectedTreatmentLevel != null ? 1 : 0);
    final hasActiveFilter = activeFiltersCount > 0;

    return Card(
      elevation: 0,
      color: AppTheme.brandPurpleLight,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: const BorderSide(color: AppTheme.brandPurpleBorder),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Wrap(
          alignment: WrapAlignment.start,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 6,
          children: [
            const Icon(Icons.date_range_outlined, size: 16, color: AppTheme.primaryTeal),
            const Text('Date Range Filter:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5, color: AppTheme.primaryDark)),
            GestureDetector(
              onTap: () => _pickStartDate(context),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: _startDate != null ? AppTheme.primaryTeal : const Color(0xFFCBD5E1)),
                ),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.calendar_today_outlined, size: 13, color: AppTheme.primaryTeal),
                  const SizedBox(width: 5),
                  Text(
                    _startDate != null ? _formatShortBsAdDate(_startDate!) : 'From date',
                    style: TextStyle(
                      fontSize: 12,
                      color: _startDate != null ? AppTheme.primaryDark : Colors.grey,
                      fontWeight: _startDate != null ? FontWeight.w600 : FontWeight.normal,
                    ),
                  ),
                ]),
              ),
            ),
            const Text('→', style: TextStyle(color: AppTheme.primaryTeal, fontWeight: FontWeight.bold)),
            GestureDetector(
              onTap: () => _pickEndDate(context),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: _endDate != null ? AppTheme.primaryTeal : const Color(0xFFCBD5E1)),
                ),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.calendar_today_outlined, size: 13, color: AppTheme.primaryTeal),
                  const SizedBox(width: 5),
                  Text(
                    _endDate != null ? _formatShortBsAdDate(_endDate!) : 'To date',
                    style: TextStyle(
                      fontSize: 12,
                      color: _endDate != null ? AppTheme.primaryDark : Colors.grey,
                      fontWeight: _endDate != null ? FontWeight.w600 : FontWeight.normal,
                    ),
                  ),
                ]),
              ),
            ),
            FilledButton.icon(
              onPressed: (_startDate != null || _endDate != null) ? _applyDateFilter : null,
              style: FilledButton.styleFrom(
                backgroundColor: AppTheme.primaryTeal,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                visualDensity: VisualDensity.compact,
              ),
              icon: const Icon(Icons.filter_alt_outlined, size: 14),
              label: const Text('Apply', style: TextStyle(fontSize: 12)),
            ),
            // Doctor Dropdown
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              constraints: const BoxConstraints(maxWidth: 175),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: _selectedDoctor != null ? AppTheme.primaryTeal : const Color(0xFFCBD5E1)),
              ),
              child: DropdownButtonHideUnderline(
                child: DropdownButton<String?>(
                  value: allDoctors.contains(_selectedDoctor) ? _selectedDoctor : null,
                  isDense: true,
                  isExpanded: true,
                  hint: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.medical_services_outlined, size: 13, color: AppTheme.primaryTeal),
                      SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          'All Doctors',
                          style: TextStyle(fontSize: 12, color: Colors.grey),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text(
                        'All Doctors',
                        style: TextStyle(fontSize: 12),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    ...allDoctors.map((doc) {
                      return DropdownMenuItem<String?>(
                        value: doc,
                        child: Text(DoctorProfile.parse(doc).formattedLabel, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600), overflow: TextOverflow.ellipsis),
                      );
                    }),
                  ],
                  onChanged: (val) {
                    setState(() => _selectedDoctor = val);
                    _onRefresh();
                  },
                ),
              ),
            ),
            // Nurse Dropdown
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              constraints: const BoxConstraints(maxWidth: 175),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: _selectedNurse != null ? const Color(0xFFDB2777) : const Color(0xFFCBD5E1)),
              ),
              child: DropdownButtonHideUnderline(
                child: DropdownButton<String?>(
                  value: allNurses.contains(_selectedNurse) ? _selectedNurse : null,
                  isDense: true,
                  isExpanded: true,
                  hint: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.person_pin_circle_outlined, size: 13, color: Color(0xFFDB2777)),
                      SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          'All Nurses',
                          style: TextStyle(fontSize: 12, color: Colors.grey),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text(
                        'All Nurses',
                        style: TextStyle(fontSize: 12),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    ...allNurses.map((nurse) {
                      return DropdownMenuItem<String?>(
                        value: nurse,
                        child: Text(nurse, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600), overflow: TextOverflow.ellipsis),
                      );
                    }),
                  ],
                  onChanged: (val) {
                    setState(() => _selectedNurse = val);
                    _onRefresh();
                  },
                ),
              ),
            ),
            // Diagnosis Dropdown
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              constraints: const BoxConstraints(maxWidth: 175),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: _selectedDiagnosis != null ? AppTheme.primaryTeal : const Color(0xFFCBD5E1)),
              ),
              child: DropdownButtonHideUnderline(
                child: DropdownButton<String?>(
                  value: sortedDiagnoses.contains(_selectedDiagnosis) ? _selectedDiagnosis : null,
                  isDense: true,
                  isExpanded: true,
                  hint: const Text('All Diagnoses', style: TextStyle(fontSize: 12, color: Colors.grey)),
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text(
                        'All Diagnoses',
                        style: TextStyle(fontSize: 12),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    ...sortedDiagnoses.map((dx) {
                      return DropdownMenuItem<String?>(
                        value: dx,
                        child: Text(dx, style: const TextStyle(fontSize: 12), overflow: TextOverflow.ellipsis),
                      );
                    }),
                  ],
                  onChanged: (val) {
                    setState(() => _selectedDiagnosis = val);
                    _onRefresh();
                  },
                ),
              ),
            ),
            // POP Stage Dropdown
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              constraints: const BoxConstraints(maxWidth: 175),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: _selectedPopStage != null ? AppTheme.primaryTeal : const Color(0xFFCBD5E1)),
              ),
              child: DropdownButtonHideUnderline(
                child: DropdownButton<String?>(
                  value: ['0', '1', '2', '3', '4', '2+', '3+', 'unrecorded'].contains(_selectedPopStage) ? _selectedPopStage : null,
                  isDense: true,
                  isExpanded: true,
                  hint: const Text('All POP Stages (Highest)', style: TextStyle(fontSize: 12, color: Colors.grey)),
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text(
                        'All POP Stages (Highest)',
                        style: TextStyle(fontSize: 12),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    ...[
                      {'key': '0', 'label': 'Stage 0'},
                      {'key': '1', 'label': 'Stage 1'},
                      {'key': '2', 'label': 'Stage 2'},
                      {'key': '3', 'label': 'Stage 3'},
                      {'key': '4', 'label': 'Stage 4'},
                      {'key': '2+', 'label': 'Stage >= 2'},
                      {'key': '3+', 'label': 'Stage 3-4'},
                      {'key': 'unrecorded', 'label': 'Not Recorded'},
                    ].map((item) {
                      return DropdownMenuItem<String?>(
                        value: item['key'],
                        child: Text(item['label']!, style: const TextStyle(fontSize: 12), overflow: TextOverflow.ellipsis),
                      );
                    }),
                  ],
                  onChanged: (val) {
                    setState(() => _selectedPopStage = val);
                    _onRefresh();
                  },
                ),
              ),
            ),
            // Medication Dropdown (Medication-only parity with Dashboard bb234e2c)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              constraints: const BoxConstraints(maxWidth: 185),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: _selectedTreatment != null ? AppTheme.primaryTeal : const Color(0xFFCBD5E1)),
              ),
              child: DropdownButtonHideUnderline(
                child: DropdownButton<String?>(
                  key: const ValueKey('camp_report_medication_dropdown_mobile'),
                  value: dynamicTreatments.any((t) => t['key'] == _selectedTreatment) ? _selectedTreatment : null,
                  isDense: true,
                  isExpanded: true,
                  hint: const Text('All Medications (सबै औषधी)', style: TextStyle(fontSize: 12, color: Colors.grey)),
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text(
                        'All Medications (सबै औषधी)',
                        style: TextStyle(fontSize: 12),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    ...dynamicTreatments.map((item) {
                      return DropdownMenuItem<String?>(
                        value: item['key'],
                        child: Text(item['label']!, style: const TextStyle(fontSize: 12), overflow: TextOverflow.ellipsis),
                      );
                    }),
                  ],
                  onChanged: (val) {
                    setState(() => _selectedTreatment = val);
                    _onRefresh();
                  },
                ),
              ),
            ),
            // Surgical Referral Dropdown (parity with Dashboard bb234e2c)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              constraints: const BoxConstraints(maxWidth: 185),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: _selectedSurgicalReferral != null ? AppTheme.primaryTeal : const Color(0xFFCBD5E1)),
              ),
              child: DropdownButtonHideUnderline(
                child: DropdownButton<String?>(
                  key: const ValueKey('camp_report_surgery_dropdown_mobile'),
                  value: dynamicSurgicalReferrals.any((s) => s['key'] == _selectedSurgicalReferral)
                      ? _selectedSurgicalReferral
                      : null,
                  isDense: true,
                  isExpanded: true,
                  hint: const Text('Surgical Referral', style: TextStyle(fontSize: 12, color: Colors.grey)),
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text(
                        'All Surgical Referrals',
                        style: TextStyle(fontSize: 12),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    ...dynamicSurgicalReferrals.map((item) {
                      return DropdownMenuItem<String?>(
                        value: item['key'],
                        child: Text(item['label']!, style: const TextStyle(fontSize: 12), overflow: TextOverflow.ellipsis),
                      );
                    }),
                  ],
                  onChanged: (val) {
                    setState(() => _selectedSurgicalReferral = val);
                    _onRefresh();
                  },
                ),
              ),
            ),
            // Pessary Fitted Quick FilterChip (parity with Dashboard bb234e2c)
            FilterChip(
              key: const ValueKey('camp_report_pessary_chip_mobile'),
              avatar: Icon(
                Icons.donut_large_rounded,
                size: 14,
                color: _pessaryOnly ? AppTheme.primaryTeal : AppTheme.textSecondaryLight,
              ),
              label: Text(
                'Pessary Fitted (रिङ पेसरी) ($pessaryFittedCount)',
                style: const TextStyle(fontSize: 11.5),
              ),
              selected: _pessaryOnly,
              selectedColor: AppTheme.primaryTeal.withValues(alpha: 0.14),
              checkmarkColor: AppTheme.primaryTeal,
              side: BorderSide(
                color: _pessaryOnly ? AppTheme.primaryTeal : const Color(0xFFCBD5E1),
              ),
              visualDensity: VisualDensity.compact,
              onSelected: (val) {
                setState(() => _pessaryOnly = val);
                _onRefresh();
              },
            ),
            // Reason for Visit Dropdown
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              constraints: const BoxConstraints(maxWidth: 175),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: _selectedVisitReason != null ? AppTheme.primaryTeal : const Color(0xFFCBD5E1)),
              ),
              child: DropdownButtonHideUnderline(
                child: DropdownButton<String?>(
                  value: dynamicVisitReasons.any((r) => r['key'] == _selectedVisitReason) ? _selectedVisitReason : null,
                  isDense: true,
                  isExpanded: true,
                  hint: const Text('All Visit Reasons', style: TextStyle(fontSize: 12, color: Colors.grey)),
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text(
                        'All Visit Reasons',
                        style: TextStyle(fontSize: 12),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    ...dynamicVisitReasons.map((item) {
                      return DropdownMenuItem<String?>(
                        value: item['key'],
                        child: Text(item['label']!, style: const TextStyle(fontSize: 12), overflow: TextOverflow.ellipsis),
                      );
                    }),
                  ],
                  onChanged: (val) {
                    setState(() => _selectedVisitReason = val);
                    _onRefresh();
                  },
                ),
              ),
            ),
            // Chief Complaint Dropdown
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              constraints: const BoxConstraints(maxWidth: 175),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: _selectedComplaint != null ? AppTheme.primaryTeal : const Color(0xFFCBD5E1)),
              ),
              child: DropdownButtonHideUnderline(
                child: DropdownButton<String?>(
                  value: dynamicComplaints.any((c) => c['key'] == _selectedComplaint) ? _selectedComplaint : null,
                  isDense: true,
                  isExpanded: true,
                  hint: const Text('All Complaints', style: TextStyle(fontSize: 12, color: Colors.grey)),
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text(
                        'All Complaints',
                        style: TextStyle(fontSize: 12),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    ...dynamicComplaints.map((item) {
                      return DropdownMenuItem<String?>(
                        value: item['key'],
                        child: Text(item['label']!, style: const TextStyle(fontSize: 12), overflow: TextOverflow.ellipsis),
                      );
                    }),
                  ],
                  onChanged: (val) {
                    setState(() => _selectedComplaint = val);
                    _onRefresh();
                  },
                ),
              ),
            ),
            // Level of Treatment Dropdown
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              constraints: const BoxConstraints(maxWidth: 185),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: _selectedTreatmentLevel != null ? AppTheme.primaryTeal : const Color(0xFFCBD5E1)),
              ),
              child: DropdownButtonHideUnderline(
                child: DropdownButton<String?>(
                  value: (_selectedTreatmentLevel == 'council_level' || _selectedTreatmentLevel == 'counseling')
                      ? 'counseling'
                      : ((_selectedTreatmentLevel == 'full_check_up' || _selectedTreatmentLevel == 'gyno_checkup')
                          ? 'gyno_checkup'
                          : _selectedTreatmentLevel),
                  isDense: true,
                  isExpanded: true,
                  hint: const Text('All Consultations', style: TextStyle(fontSize: 12, color: Colors.grey)),
                  items: const [
                    DropdownMenuItem<String?>(
                      value: null,
                      child: Text(
                        'All Consultations',
                        style: TextStyle(fontSize: 12),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    DropdownMenuItem<String?>(
                      value: 'counseling',
                      child: Text(
                        'Counseling',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    DropdownMenuItem<String?>(
                      value: 'gyno_checkup',
                      child: Text(
                        'Gynocheckup',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    DropdownMenuItem<String?>(
                      value: 'none',
                      child: Text(
                        'Unassigned',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                  onChanged: (val) {
                    setState(() => _selectedTreatmentLevel = val);
                    _onRefresh();
                  },
                ),
              ),
            ),
            if (hasActiveFilter)
              TextButton.icon(
                onPressed: _clearAllFilters,
                style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                icon: const Icon(Icons.close, size: 13),
                label: const Text('Clear All', style: TextStyle(fontSize: 12)),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildTabbedAnalysisCard({
    required ReportingState reportState,
    required CampState campState,
    required UserModel? user,
    required DeviceSecurityState deviceState,
    required bool isDesktop,
  }) {
    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isCompact = constraints.maxWidth < 600;
          final tabHeight = isCompact ? 460.0 : (isDesktop ? 680.0 : 540.0);

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                decoration: BoxDecoration(
                  color: Theme.of(context).cardColor,
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(12)),
                  border: Border(bottom: BorderSide(color: Colors.grey.withValues(alpha: 0.2))),
                ),
                child: TabBar(
                  controller: _tabController,
                  isScrollable: isCompact,
                  tabAlignment: isCompact ? TabAlignment.start : TabAlignment.fill,
                  labelColor: AppTheme.primaryTeal,
                  unselectedLabelColor: AppTheme.textSecondaryLight,
                  indicatorColor: AppTheme.primaryTeal,
                  indicatorWeight: 3,
                  tabs: const [
                    Tab(icon: Icon(Icons.people), text: 'Demographics'),
                    Tab(icon: Icon(Icons.healing), text: 'POP Staging'),
                    Tab(icon: Icon(Icons.medication), text: 'Diagnoses'),
                    Tab(icon: Icon(Icons.local_hospital), text: 'Treatment'),
                    Tab(icon: Icon(Icons.folder_shared_rounded), text: 'Patient Records'),
                  ],
                ),
              ),
              SizedBox(
                height: tabHeight,
                child: TabBarView(
                  controller: _tabController,
                  children: [
                    _buildDemographicsTab(reportState.summary!),
                    _buildPopStagingTab(reportState.summary!),
                    _buildDiagnosesTab(reportState.summary!),
                    _buildTreatmentTab(reportState.summary!),
                    _buildPatientRecordsTab(
                      reportState.selectedCampId,
                      summary: reportState.summary,
                      campState: campState,
                      user: user,
                      deviceState: deviceState,
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildCampSelectorAndExportBar({
    required ReportingState reportState,
    required CampState campState,
    required UserModel? user,
    required String deviceId,
    required List<CampModel> visibleCamps,
    required String allCampsLabel,
  }) {
    final uniqueCampsMap = <String, CampModel>{};
    for (final c in visibleCamps) {
      uniqueCampsMap[c.id] = c;
    }
    final effectiveCamps = uniqueCampsMap.values.toList();
    final effectiveSelectedCampId = effectiveCamps.any((c) => c.id == reportState.selectedCampId)
        ? reportState.selectedCampId
        : null;

    Widget buildCampDropdown({double fontSize = 13}) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
        decoration: BoxDecoration(
          border: Border.all(color: AppTheme.borderLight),
          borderRadius: BorderRadius.circular(8),
        ),
        child: DropdownButtonHideUnderline(
          child: DropdownButton<String?>(
            isExpanded: true,
            value: effectiveSelectedCampId,
            hint: Text(allCampsLabel, style: TextStyle(fontSize: fontSize)),
            items: [
              DropdownMenuItem<String?>(
                value: null,
                child: Text(allCampsLabel, style: TextStyle(fontSize: fontSize), overflow: TextOverflow.ellipsis),
              ),
              ...effectiveCamps.map(
                (c) => DropdownMenuItem<String?>(
                  value: c.id,
                  child: Text('${c.campCode} - ${c.name}', style: TextStyle(fontSize: fontSize), overflow: TextOverflow.ellipsis),
                ),
              ),
            ],
            onChanged: _onCampChanged,
          ),
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final isCompact = constraints.maxWidth < 640;

        return Card(
          elevation: 2,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          child: Padding(
            padding: const EdgeInsets.all(16.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Target Camp Selection
                if (isCompact) ...[
                  const Row(
                    children: [
                      Icon(Icons.location_on_outlined, color: AppTheme.primaryTeal, size: 20),
                      SizedBox(width: 8),
                      Text(
                        'Select Camp Target:',
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  buildCampDropdown(fontSize: 12),
                ] else ...[
                  Row(
                    children: [
                      const Icon(Icons.location_on_outlined, color: AppTheme.primaryTeal),
                      const SizedBox(width: 8),
                      const Text(
                        'Select Camp Target:',
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: buildCampDropdown(fontSize: 13),
                      ),
                    ],
                  ),
                ],
                const Divider(height: 24),
                // Export Action Buttons
                if (isCompact) ...[
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppTheme.primaryTeal,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                        ),
                        icon: reportState.isExportingPdf
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                              )
                            : const Icon(Icons.picture_as_pdf),
                        label: Text(
                          reportState.isExportingPdf ? 'Generating PDF...' : 'Export PDF (पिडिएफ)',
                          overflow: TextOverflow.ellipsis,
                        ),
                        onPressed: reportState.isExportingPdf || reportState.isExportingExcel
                            ? null
                            : () => _exportPdf(user, deviceId),
                      ),
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                        ),
                        icon: reportState.isExportingExcel
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.table_view, color: AppTheme.successGreen),
                        label: Text(
                          reportState.isExportingExcel ? 'Generating Excel...' : 'Export Excel (एक्सेल)',
                          overflow: TextOverflow.ellipsis,
                        ),
                        onPressed: reportState.isExportingPdf || reportState.isExportingExcel
                            ? null
                            : () => _exportExcel(user, deviceId),
                      ),
                    ],
                  ),
                ] else ...[
                  Row(
                    children: [
                      Expanded(
                        child: ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppTheme.primaryTeal,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                          ),
                          icon: reportState.isExportingPdf
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                                )
                              : const Icon(Icons.picture_as_pdf),
                          label: Text(
                            reportState.isExportingPdf ? 'Generating PDF...' : 'Export PDF (पिडिएफ)',
                            overflow: TextOverflow.ellipsis,
                          ),
                          onPressed: reportState.isExportingPdf || reportState.isExportingExcel
                              ? null
                              : () => _exportPdf(user, deviceId),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                          ),
                          icon: reportState.isExportingExcel
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(strokeWidth: 2),
                                )
                              : const Icon(Icons.table_view, color: AppTheme.successGreen),
                          label: Text(
                            reportState.isExportingExcel ? 'Generating Excel...' : 'Export Excel (एक्सेल)',
                            overflow: TextOverflow.ellipsis,
                          ),
                          onPressed: reportState.isExportingPdf || reportState.isExportingExcel
                              ? null
                              : () => _exportExcel(user, deviceId),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildExecutiveKpis(CampReportSummaryModel summary) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isMobile = constraints.maxWidth < 600;

        if (isMobile) {
          return Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: _buildMetricTile(
                      title: 'Registered',
                      value: '${summary.totalPatientsRegistered}',
                      subtitle: 'Total Patients',
                      color: AppTheme.primaryTeal,
                      icon: Icons.people_outline,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _buildMetricTile(
                      title: 'Examined',
                      value: '${summary.totalVisitsRecorded}',
                      subtitle: 'Yellow Forms',
                      color: AppTheme.accentCyan,
                      icon: Icons.assignment_outlined,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: _buildMetricTile(
                      title: 'POP Stage >= 2',
                      value: '${summary.significantPopPercentage}%',
                      subtitle: '${summary.significantPopCount} Significant',
                      color: AppTheme.warningAmber,
                      icon: Icons.warning_amber_rounded,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _buildMetricTile(
                      title: 'Referrals',
                      value: '${summary.totalSurgicalReferrals}',
                      subtitle: 'Surgical Cases',
                      color: AppTheme.dangerRose,
                      icon: Icons.local_hospital_outlined,
                    ),
                  ),
                ],
              ),
            ],
          );
        }

        return Row(
          children: [
            Expanded(
              child: _buildMetricTile(
                title: 'Registered',
                value: '${summary.totalPatientsRegistered}',
                subtitle: 'Total Patients',
                color: AppTheme.primaryTeal,
                icon: Icons.people_outline,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _buildMetricTile(
                title: 'Examined',
                value: '${summary.totalVisitsRecorded}',
                subtitle: 'Yellow Forms',
                color: AppTheme.accentCyan,
                icon: Icons.assignment_outlined,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _buildMetricTile(
                title: 'POP Stage >= 2',
                value: '${summary.significantPopPercentage}%',
                subtitle: '${summary.significantPopCount} Significant',
                color: AppTheme.warningAmber,
                icon: Icons.warning_amber_rounded,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _buildMetricTile(
                title: 'Referrals',
                value: '${summary.totalSurgicalReferrals}',
                subtitle: 'Surgical Cases',
                color: AppTheme.dangerRose,
                icon: Icons.local_hospital_outlined,
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildMetricTile({
    required String title,
    required String value,
    required String subtitle,
    required Color color,
    IconData? icon,
  }) {
    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: color.withValues(alpha: 0.35)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 18, color: color),
              const SizedBox(height: 4),
            ],
            Text(
              value,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: color,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 2),
            Text(
              title,
              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 11),
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            Text(
              subtitle,
              style: const TextStyle(fontSize: 9.5, color: AppTheme.textSecondaryLight),
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDemographicsTab(CampReportSummaryModel summary) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text(
          'Age Group Distribution',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
        ),
        const SizedBox(height: 8),
        ...summary.ageGroups.entries.map((e) {
          final pct = summary.totalPatientsRegistered > 0
              ? (e.value / summary.totalPatientsRegistered)
              : 0.0;
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        'Age ${e.key}: ${e.value} patients',
                        style: const TextStyle(fontSize: 13),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text('${(pct * 100).toStringAsFixed(1)}%', style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12)),
                  ],
                ),
                const SizedBox(height: 4),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: pct,
                    backgroundColor: AppTheme.borderLight,
                    color: AppTheme.primaryTeal,
                    minHeight: 6,
                  ),
                ),
              ],
            ),
          );
        }),
        const Divider(height: 24),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Expanded(
              child: Text(
                'District-wise Breakdown (जिल्लागत विवरण)',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (summary.districtCounts.isNotEmpty) ...[
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: AppTheme.primaryLight,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  '${summary.districtCounts.length} Districts',
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: AppTheme.primaryTeal,
                  ),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 8),
        if (summary.districtCounts.isEmpty)
          const Text(
            'No district distribution data available.',
            style: TextStyle(fontSize: 12, color: AppTheme.textSecondaryLight),
          )
        else ...[
          ...(() {
            final sortedEntries = summary.districtCounts.entries.toList()
              ..sort((a, b) => b.value.compareTo(a.value));
            return sortedEntries.map((e) {
              final pct = summary.totalPatientsRegistered > 0
                  ? (e.value / summary.totalPatientsRegistered)
                  : 0.0;
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Row(
                            children: [
                              const Icon(Icons.location_on, size: 14, color: AppTheme.accentCyan),
                              const SizedBox(width: 4),
                              Flexible(
                                child: Text(
                                  e.key,
                                  style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Text(
                                '(${e.value} patients)',
                                style: const TextStyle(fontSize: 12, color: AppTheme.textSecondaryLight),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '${(pct * 100).toStringAsFixed(1)}%',
                          style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: pct,
                        backgroundColor: AppTheme.borderLight,
                        color: AppTheme.accentCyan,
                        minHeight: 6,
                      ),
                    ),
                  ],
                ),
              );
            });
          })(),
        ],
        const Divider(height: 24),
        const Text(
          'Marital Status Distribution',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: summary.maritalStatusCounts.entries.map((e) {
            return Chip(
              label: Text('${e.key.toUpperCase()}: ${e.value}'),
              backgroundColor: AppTheme.primaryLight,
              padding: const EdgeInsets.symmetric(horizontal: 4),
            );
          }).toList(),
        ),
        const Divider(height: 24),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Expanded(
              child: Text(
                'Consultation Breakdown (परामर्श विवरण)',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: const Color(0xFF7C3AED).withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Text(
                'Protocols',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF7C3AED),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        ...[
          {
            'label': 'Counseling (काउन्सिलिङ)',
            'count': summary.councilLevelCount,
            'color': const Color(0xFF7C3AED),
          },
          {
            'label': 'Gynocheckup (गाइनो जाँच)',
            'count': summary.fullCheckUpCount,
            'color': AppTheme.primaryTeal,
          },
          {
            'label': 'Unassigned / Routine (तोकिएको छैन)',
            'count': summary.unassignedTreatmentLevelCount,
            'color': Colors.blueGrey,
          },
        ].map((item) {
          final count = item['count'] as int;
          final color = item['color'] as Color;
          final label = item['label'] as String;
          final pct = summary.totalPatientsRegistered > 0
              ? (count / summary.totalPatientsRegistered)
              : 0.0;
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        '$label: $count patients',
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text('${(pct * 100).toStringAsFixed(1)}%', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: color)),
                  ],
                ),
                const SizedBox(height: 4),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: pct,
                    backgroundColor: AppTheme.borderLight,
                    color: color,
                    minHeight: 6,
                  ),
                ),
              ],
            ),
          );
        }),
      ],
    );
  }

  Widget _buildPopStagingTab(CampReportSummaryModel summary) {
    final stagedPopCount = summary.highestPopStages.values.fold<int>(0, (sum, c) => sum + c);
    final popDenominator = stagedPopCount > 0 ? stagedPopCount : summary.totalVisitsRecorded;
    final unrecordedPopCount = summary.totalVisitsRecorded > stagedPopCount
        ? summary.totalVisitsRecorded - stagedPopCount
        : 0;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: AppTheme.warningAmber.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: AppTheme.warningAmber.withValues(alpha: 0.3)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.info_outline, color: Colors.brown, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Clinically Significant Prolapse (Stage >= 2): ${summary.significantPopCount} of $popDenominator patients (${summary.significantPopPercentage}%)',
                      style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.brown, fontSize: 13),
                    ),
                    if (unrecordedPopCount > 0) ...[
                      const SizedBox(height: 3),
                      Text(
                        'POP Stage Not Recorded / Blank: $unrecordedPopCount visit${unrecordedPopCount == 1 ? "" : "s"}',
                        style: const TextStyle(fontSize: 11.5, color: Colors.brown),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        const Text(
          'Highest POP Stage (पाठेघर खस्ने अवस्था - Station 4)',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
        ),
        const SizedBox(height: 8),
        ...summary.highestPopStages.entries.map((e) {
          final label = e.key == 0 ? 'Stage 0 (Normal / No Prolapse)' : 'Stage ${e.key}';
          final pct = popDenominator > 0 ? (e.value / popDenominator) : 0.0;
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: [
                Expanded(
                  flex: 3,
                  child: Text(
                    label,
                    style: const TextStyle(fontSize: 12),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Expanded(
                  flex: 4,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: pct,
                      backgroundColor: AppTheme.borderLight,
                      color: e.key >= 2 ? AppTheme.warningAmber : AppTheme.successGreen,
                      minHeight: 6,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '${e.value}',
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                ),
              ],
            ),
          );
        }),
        const Divider(height: 24),
        const Text(
          'Compartment Prolapse Breakdown (Station 2)',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
        ),
        const SizedBox(height: 10),
        _buildCompartmentTile(
          label: 'Anterior (Cystocele)',
          count: (summary.anteriorStages[1] ?? 0) +
              (summary.anteriorStages[2] ?? 0) +
              (summary.anteriorStages[3] ?? 0),
          totalVisits: summary.totalVisitsRecorded,
          stageCounts: summary.anteriorStages,
          maxStage: 3,
          color: AppTheme.accentCyan,
          icon: Icons.vertical_align_top,
        ),
        const SizedBox(height: 6),
        _buildCompartmentTile(
          label: 'Apical (Uterine / Apex)',
          count: (summary.middleStages[1] ?? 0) +
              (summary.middleStages[2] ?? 0) +
              (summary.middleStages[3] ?? 0) +
              (summary.middleStages[4] ?? 0),
          totalVisits: summary.totalVisitsRecorded,
          stageCounts: summary.middleStages,
          maxStage: 4,
          color: AppTheme.warningAmber,
          icon: Icons.vertical_align_center,
        ),
        const SizedBox(height: 6),
        _buildCompartmentTile(
          label: 'Posterior (Rectocele)',
          count: (summary.posteriorStages[1] ?? 0) +
              (summary.posteriorStages[2] ?? 0) +
              (summary.posteriorStages[3] ?? 0),
          totalVisits: summary.totalVisitsRecorded,
          stageCounts: summary.posteriorStages,
          maxStage: 3,
          color: AppTheme.primaryTeal,
          icon: Icons.vertical_align_bottom,
        ),
      ],
    );
  }

  Widget _buildCompartmentTile({
    required String label,
    required int count,
    required int totalVisits,
    required Map<int, int> stageCounts,
    required int maxStage,
    required Color color,
    required IconData icon,
  }) {
    final pct = totalVisits > 0 ? (count / totalVisits * 100).toStringAsFixed(1) : '0.0';
    final countText = count == 1 ? '1 case' : '$count cases';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 16, color: color),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  label,
                  style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  '$countText ($pct%)',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11, color: color),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          PopCompartmentStagePills(
            stageCounts: stageCounts,
            maxStage: maxStage,
            spacing: 6,
          ),
        ],
      ),
    );
  }

  Widget _buildDiagnosesTab(CampReportSummaryModel summary) {
    return summary.diagnosisCounts.isEmpty
        ? const Center(child: Text('No diagnoses recorded yet.'))
        : ListView(
            padding: const EdgeInsets.all(16),
            children: [
              const Text(
                'Ranked Pathologies Identified',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
              ),
              const SizedBox(height: 8),
              ...summary.diagnosisCounts.entries.map((e) {
                final pct = summary.totalVisitsRecorded > 0
                    ? ((e.value / summary.totalVisitsRecorded) * 100).toStringAsFixed(1)
                    : '0.0';
                return ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: CircleAvatar(
                    radius: 12,
                    backgroundColor: AppTheme.primaryLight,
                    child: Text(
                      '${e.value}',
                      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
                    ),
                  ),
                  title: Text(
                    e.key,
                    style: const TextStyle(fontWeight: FontWeight.w500),
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: Text(
                    '$pct%',
                    style: const TextStyle(color: AppTheme.textSecondaryLight),
                  ),
                );
              }),
            ],
          );
  }

  Widget _buildTreatmentTab(CampReportSummaryModel summary) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text(
          'Interventions & Referrals',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
        ),
        const SizedBox(height: 6),
        Text('• Pessaries Fitted: ${summary.totalPessariesInserted} patients'),
        if (summary.pessaryCounts.isNotEmpty)
          ...summary.pessaryCounts.entries.map((e) => Padding(
                padding: const EdgeInsets.only(left: 16, top: 2),
                child: Text('- ${e.key}: ${e.value}', style: const TextStyle(fontSize: 12)),
              )),
        const SizedBox(height: 4),
        Text('• Specific Counseling: ${summary.pelvicFloorCounselingCount} counseled'),
        const SizedBox(height: 4),
        Text('• Surgical Referrals: ${summary.totalSurgicalReferrals} patients'),
        if (summary.surgicalReferralCounts.isNotEmpty)
          ...summary.surgicalReferralCounts.entries.map((e) => Padding(
                padding: const EdgeInsets.only(left: 16, top: 2),
                child: Text('- ${e.key}: ${e.value}', style: const TextStyle(fontSize: 12)),
              )),
        const Divider(height: 24),
        const Text(
          'Prescribed Medications Dispensed (Prescription Counts)',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
        ),
        const SizedBox(height: 2),
        const Text(
          'Total patients / prescriptions issued per medication during this camp:',
          style: TextStyle(fontSize: 11.5, color: AppTheme.textSecondaryLight),
        ),
        const SizedBox(height: 8),
        if (summary.medicationDispensedCounts.isEmpty)
          const Text('No medications dispensed', style: TextStyle(color: AppTheme.textSecondaryLight))
        else
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: summary.medicationDispensedCounts.entries.map((e) {
              final patientUnit = e.value == 1 ? 'patient' : 'patients';
              return Chip(
                avatar: CircleAvatar(
                  backgroundColor: AppTheme.primaryTeal,
                  radius: 9,
                  child: Text(
                    '${e.value}',
                    style: const TextStyle(fontSize: 9.5, color: Colors.white, fontWeight: FontWeight.bold),
                  ),
                ),
                label: Text('${e.key} (${e.value} $patientUnit)'),
                backgroundColor: AppTheme.accentCyan.withValues(alpha: 0.12),
              );
            }).toList(),
          ),
      ],
    );
  }

  Widget _buildPatientRecordsTab(
    String? campId, {
    CampReportSummaryModel? summary,
    required CampState campState,
    required UserModel? user,
    required DeviceSecurityState deviceState,
  }) {
    final patientState = ref.watch(patientListProvider);

    final isSuperAdmin = user?.role == UserRole.superAdmin || (user?.isSuperAdmin ?? false);
    final allowedCampIdSet = !isSuperAdmin && user != null
        ? {
            ...campState.camps
                .where((c) => c.isStaffAssigned(user.id) || user.assignedCampIds.contains(c.id))
                .map((c) => c.id),
            ...user.assignedCampIds,
          }
        : null;
    final allowedCampIdList = allowedCampIdSet?.toList();

    final effectiveCampId = campId;
    if (effectiveCampId != null &&
        (!patientState.hasLoaded || patientState.loadedCampId != effectiveCampId) &&
        !patientState.isLoading) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        ref.read(patientListProvider.notifier).loadPatients(
          effectiveCampId,
          false,
          false,
          allowedCampIdList,
        );
      });
    } else if (effectiveCampId == null &&
        (!patientState.hasLoaded || patientState.loadedCampId != null) &&
        !patientState.isLoading) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        ref.read(patientListProvider.notifier).loadPatients(
          null,
          false,
          false,
          allowedCampIdList,
        );
      });
    }

    final scopedFallbackPatients = patientState.patients.where((p) {
      if (effectiveCampId != null && effectiveCampId.isNotEmpty) {
        return p.campId == effectiveCampId;
      }
      if (allowedCampIdSet != null) {
        return allowedCampIdSet.contains(p.campId);
      }
      return true;
    }).toList();

    final hasActiveFilter = _startDate != null ||
        _endDate != null ||
        _selectedDoctor != null ||
        _selectedNurse != null ||
        _selectedDiagnosis != null ||
        _selectedPopStage != null ||
        _selectedTreatment != null ||
        _selectedSurgicalReferral != null ||
        _pessaryOnly ||
        _selectedVisitReason != null ||
        _selectedComplaint != null ||
        _selectedTreatmentLevel != null;

    // Treat summary.patients as authoritative whenever filters are active, the camp genuinely
    // has 0 registered patients, or summary.patients is populated; fall back only when a
    // synthetic summary reports totalPatientsRegistered > 0 without hydrating the patients list.
    final sourcePatients = (summary != null &&
            (summary.patients.isNotEmpty ||
                hasActiveFilter ||
                summary.totalPatientsRegistered == 0))
        ? summary.patients
        : scopedFallbackPatients;

    final query = _patientSearchController.text.trim().toLowerCase();
    final patients = sourcePatients.where((p) {
      if (query.isEmpty) return true;
      return p.fullName.toLowerCase().contains(query) ||
          p.patientId.toLowerCase().contains(query) ||
          p.mobile.contains(query) ||
          p.ward.toLowerCase().contains(query) ||
          p.district.toLowerCase().contains(query) ||
          p.province.toLowerCase().contains(query) ||
          p.municipality.toLowerCase().contains(query) ||
          p.campCode.toLowerCase().contains(query) ||
          (p.spouseOrFatherName?.toLowerCase().contains(query) ?? false) ||
          (p.contactPerson?.toLowerCase().contains(query) ?? false) ||
          (p.contactMobile?.toLowerCase().contains(query) ?? false);
    }).toList();

    final visitByPatientId = <String, ClinicalVisitModel>{};
    if (summary != null) {
      for (final v in summary.visits) {
        if (v.isFollowUp) continue;
        visitByPatientId[v.patientId] = v;
        visitByPatientId[v.patientId.trim().toLowerCase()] = v;
      }
    }
    final unfilt = ref.watch(reportingViewModelProvider).unfilteredSummary;
    if (unfilt != null) {
      for (final v in unfilt.visits) {
        if (v.isFollowUp) continue;
        visitByPatientId.putIfAbsent(v.patientId, () => v);
        visitByPatientId.putIfAbsent(v.patientId.trim().toLowerCase(), () => v);
      }
    }
    ClinicalVisitModel? resolveInitialVisit(PatientModel p) {
      return visitByPatientId[p.patientId] ??
          visitByPatientId[p.patientId.trim().toLowerCase()] ??
          (p.id.trim().isNotEmpty ? visitByPatientId[p.id.trim().toLowerCase()] : null);
    }
    final campById = {for (final c in campState.camps) c.id: c};

    return LayoutBuilder(
      builder: (context, constraints) {
        final isMasterDetail = constraints.maxWidth >= 650;

        if (isMasterDetail) {
          final currentSelected = (_selectedPatient != null &&
                  patients.any((p) => p.patientId == _selectedPatient!.patientId))
              ? _selectedPatient
              : (patients.isNotEmpty ? patients.first : null);

          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // ── Master Pane: Patient List (Left) ──
              SizedBox(
                width: constraints.maxWidth > 900 ? 350 : 300,
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          TextField(
                            controller: _patientSearchController,
                            decoration: InputDecoration(
                              hintText: 'Search patients in this camp by name, ID, ward, phone...',
                              prefixIcon: const Icon(Icons.search, size: 18),
                              suffixIcon: _patientSearchController.text.isNotEmpty
                                  ? IconButton(
                                      icon: const Icon(Icons.clear, size: 16),
                                      onPressed: () => setState(() => _patientSearchController.clear()),
                                    )
                                  : null,
                              isDense: true,
                              contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                            ),
                            onChanged: (_) => setState(() {}),
                          ),
                          const SizedBox(height: 6),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                'Showing ${patients.length} patient${patients.length == 1 ? '' : 's'}',
                                style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: AppTheme.primaryDark),
                              ),
                              if (hasActiveFilter)
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                                  decoration: BoxDecoration(
                                    color: AppTheme.dangerRose.withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: const Text(
                                    'Filtered',
                                    style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: AppTheme.dangerRose),
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    if (patientState.isLoading && patientState.patients.isNotEmpty)
                      const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 12),
                        child: LinearProgressIndicator(
                          color: AppTheme.primaryTeal,
                          backgroundColor: AppTheme.primaryLight,
                          minHeight: 2,
                        ),
                      ),
                    Expanded(
                      child: (patientState.isLoading && sourcePatients.isEmpty)
                          ? const Center(
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  CircularProgressIndicator(color: AppTheme.primaryTeal),
                                  SizedBox(height: 12),
                                  Text(
                                    'Loading patient records...',
                                    style: TextStyle(color: AppTheme.textSecondaryLight, fontSize: 13),
                                  ),
                                ],
                              ),
                            )
                          : patients.isEmpty
                              ? Center(
                                  child: Padding(
                                    padding: const EdgeInsets.all(20.0),
                                    child: Column(
                                      mainAxisAlignment: MainAxisAlignment.center,
                                      children: [
                                        const Icon(Icons.person_search_outlined, size: 40, color: Colors.grey),
                                        const SizedBox(height: 8),
                                        Text(
                                          _patientSearchController.text.isNotEmpty
                                              ? 'No matching patients found for "${_patientSearchController.text.trim()}".'
                                              : (hasActiveFilter ? 'No patients match the active filters.' : 'No patient records found in this camp.'),
                                          textAlign: TextAlign.center,
                                          style: const TextStyle(color: AppTheme.textSecondaryLight, fontSize: 12.5),
                                        ),
                                        if (hasActiveFilter) ...[
                                          const SizedBox(height: 8),
                                          TextButton.icon(
                                            onPressed: _clearAllFilters,
                                            icon: const Icon(Icons.clear_all, size: 14),
                                            label: const Text('Reset All Filters', style: TextStyle(fontSize: 11.5)),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                )
                              : ListView.builder(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                  itemCount: patients.length,
                                  itemBuilder: (context, index) {
                                    final patient = patients[index];
                                    final isSelected = currentSelected?.patientId == patient.patientId;
                                    final isExporting = _exportingPatientId == patient.patientId;

                                    return _buildPatientCardItem(
                                      patient: patient,
                                      visit: resolveInitialVisit(patient),
                                      camp: campById[patient.campId],
                                      isSelected: isSelected,
                                      isExporting: isExporting,
                                      onTap: () => setState(() => _selectedPatient = patient),
                                      onExportPdf: () => _exportIndividualPatientPdf(
                                        patient,
                                        campState,
                                        user,
                                        deviceState,
                                      ),
                                    );
                                  },
                                ),
                    ),
                  ],
                ),
              ),
              const VerticalDivider(width: 1, thickness: 1),
              // ── Detail Pane: Patient Clinical Dossier (Right) ──
              Expanded(
                child: currentSelected != null
                    ? _buildPatientDetailPane(
                        patient: currentSelected,
                        summary: summary,
                        campState: campState,
                        user: user,
                        deviceState: deviceState,
                      )
                    : const Center(
                        child: Text(
                          'Select a patient on the left to view clinical details.',
                          style: TextStyle(color: AppTheme.textSecondaryLight),
                        ),
                      ),
              ),
            ],
          );
        }

        // ── Mobile / Narrow Layout (< 650) ──
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: _patientSearchController,
                    decoration: InputDecoration(
                      hintText: 'Search patients in this camp by name, ID, ward, phone...',
                      prefixIcon: const Icon(Icons.search, size: 18),
                      suffixIcon: _patientSearchController.text.isNotEmpty
                          ? IconButton(
                              icon: const Icon(Icons.clear, size: 16),
                              onPressed: () => setState(() => _patientSearchController.clear()),
                            )
                          : null,
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Showing ${patients.length} patient${patients.length == 1 ? '' : 's'}',
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppTheme.primaryDark),
                      ),
                      if (hasActiveFilter)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: AppTheme.dangerRose.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: const Text(
                            'Filtered',
                            style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, color: AppTheme.dangerRose),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            if (patientState.isLoading && patientState.patients.isNotEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 16),
                child: LinearProgressIndicator(
                  color: AppTheme.primaryTeal,
                  backgroundColor: AppTheme.primaryLight,
                  minHeight: 2,
                ),
              ),
            Expanded(
              child: (patientState.isLoading && sourcePatients.isEmpty)
                  ? const Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          CircularProgressIndicator(color: AppTheme.primaryTeal),
                          SizedBox(height: 12),
                          Text(
                            'Loading patient records...',
                            style: TextStyle(color: AppTheme.textSecondaryLight, fontSize: 13),
                          ),
                        ],
                      ),
                    )
                  : patients.isEmpty
                      ? Center(
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.all(20.0),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                const Icon(Icons.person_search_outlined, size: 40, color: Colors.grey),
                                const SizedBox(height: 8),
                                Text(
                                  _patientSearchController.text.isNotEmpty
                                      ? 'No matching patients found for "${_patientSearchController.text.trim()}".'
                                      : (hasActiveFilter ? 'No patients match the active filters.' : 'No patient records found in this camp.'),
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(color: AppTheme.textSecondaryLight, fontSize: 13),
                                ),
                                if (hasActiveFilter) ...[
                                  const SizedBox(height: 8),
                                  TextButton.icon(
                                    onPressed: _clearAllFilters,
                                    icon: const Icon(Icons.clear_all, size: 14),
                                    label: const Text('Reset All Filters', style: TextStyle(fontSize: 12)),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        )
                      : ListView.builder(
                          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                          itemCount: patients.length,
                          itemBuilder: (context, index) {
                            final patient = patients[index];
                            final isExporting = _exportingPatientId == patient.patientId;

                            return _buildPatientCardItem(
                              patient: patient,
                              visit: resolveInitialVisit(patient),
                              camp: campById[patient.campId],
                              isSelected: false,
                              isExporting: isExporting,
                              onTap: () {
                                _showPatientDetailModal(
                                  context: context,
                                  patient: patient,
                                  summary: summary,
                                  campState: campState,
                                  user: user,
                                  deviceState: deviceState,
                                );
                              },
                              onExportPdf: () => _exportIndividualPatientPdf(
                                patient,
                                campState,
                                user,
                                deviceState,
                              ),
                              onViewClinical: () {
                                _showPatientDetailModal(
                                  context: context,
                                  patient: patient,
                                  summary: summary,
                                  campState: campState,
                                  user: user,
                                  deviceState: deviceState,
                                );
                              },
                            );
                          },
                        ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildPatientCardItem({
    required PatientModel patient,
    required ClinicalVisitModel? visit,
    required CampModel? camp,
    required bool isSelected,
    required bool isExporting,
    required VoidCallback onTap,
    required VoidCallback onExportPdf,
    VoidCallback? onViewClinical,
  }) {
    final campCode = camp?.campCode ??
        (patient.campCode.isNotEmpty
            ? patient.campCode
            : (patient.patientId.split('-').length >= 2 ? patient.patientId.split('-')[1] : ''));

    final docName = visit?.primaryDoctorName != null && visit!.primaryDoctorName!.trim().isNotEmpty
        ? visit.primaryDoctorName!.trim()
        : (visit?.attendingDoctorNames.any((d) => d.trim().isNotEmpty) == true
            ? visit!.attendingDoctorNames.firstWhere((d) => d.trim().isNotEmpty)
            : (patient.primaryDoctorName != null && patient.primaryDoctorName!.trim().isNotEmpty
                ? patient.primaryDoctorName!.trim()
                : null));

    final effectiveLevel = (visit?.treatmentLevel?.trim().isNotEmpty == true)
        ? visit!.treatmentLevel!.trim()
        : (patient.treatmentLevel?.trim() ?? '');

    return Container(
      margin: const EdgeInsets.symmetric(vertical: 4),
      decoration: BoxDecoration(
        color: isSelected ? AppTheme.primaryTeal.withValues(alpha: 0.08) : Theme.of(context).cardColor,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: isSelected ? AppTheme.primaryTeal : AppTheme.borderLight,
          width: isSelected ? 1.8 : 1.0,
        ),
        boxShadow: isSelected
            ? [BoxShadow(color: AppTheme.primaryTeal.withValues(alpha: 0.12), blurRadius: 4, offset: const Offset(0, 2))]
            : null,
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(10.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Row 1: Avatar, Name, ID badge
              Row(
                children: [
                  CircleAvatar(
                    radius: 15,
                    backgroundColor: isSelected ? AppTheme.primaryTeal : AppTheme.primaryTeal.withValues(alpha: 0.15),
                    child: Text(
                      patient.firstName.isNotEmpty ? patient.firstName[0].toUpperCase() : 'P',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: isSelected ? Colors.white : AppTheme.primaryTeal,
                        fontSize: 12,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      patient.fullName,
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
                        color: isSelected ? AppTheme.primaryTeal : null,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                    decoration: BoxDecoration(
                      color: Colors.grey.shade200,
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      patient.patientId,
                      style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.bold, color: Colors.black87),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),

              // Row 2: Camp Pill & Doctor Pill
              Row(
                children: [
                  if (campCode.isNotEmpty)
                    Container(
                      margin: const EdgeInsets.only(right: 6),
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: const Color(0xFFE0F2FE),
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(color: const Color(0xFFBAE6FD)),
                      ),
                      child: Text(
                        'Camp $campCode',
                        style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.w600, color: Color(0xFF0369A1)),
                      ),
                    ),
                  if (docName != null)
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: AppTheme.brandPurpleLight,
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(color: AppTheme.brandPurpleBorder),
                        ),
                        child: Text(
                          '🩺 ${DoctorProfile.parse(docName).formattedLabel}',
                          style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.w600, color: AppTheme.brandPurple),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 5),

              // Row 3: Demographics
              Text(
                'Age: ${patient.age > 0 ? "${patient.age}y" : "N/A"} • Ward: ${patient.ward.isNotEmpty ? patient.ward : "-"} • 📞 ${patient.mobile.isNotEmpty ? patient.mobile : "N/A"}',
                style: const TextStyle(fontSize: 10.5, color: AppTheme.textSecondaryLight),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 5),

              // Row 4: Clinical Status Pills & Treatment Level
              Wrap(
                spacing: 4,
                runSpacing: 3,
                children: [
                  if (effectiveLevel == 'council_level' || effectiveLevel == 'counseling')
                    _buildSmallStatusChip('Counseling (काउन्सिलिङ)', const Color(0xFF7C3AED), const Color(0xFFF5F3FF)),
                  if (effectiveLevel == 'full_check_up' || effectiveLevel == 'gyno_checkup')
                    _buildSmallStatusChip('Gynocheckup (गाइनो जाँच)', AppTheme.primaryTeal, const Color(0xFFE6FFFA)),
                  if (visit != null) ...[
                    if (visit.highestPopStage != null)
                      _buildPopStageChip(visit.highestPopStage!),
                    if ((visit.pessaryType != null && visit.pessaryType!.trim().isNotEmpty) ||
                        (visit.pessarySize != null && visit.pessarySize!.trim().isNotEmpty))
                      _buildSmallStatusChip('💍 Pessary', AppTheme.brandPurple, AppTheme.brandPurpleLight),
                    if (ClinicalConstants.normalizeSurgicalReferral(visit.surgicalReferral) != null)
                      _buildSmallStatusChip('🏥 Surgery Ref', const Color(0xFF7C3AED), const Color(0xFFEDE9FE)),
                    if (visit.diagnoses.isNotEmpty)
                      _buildSmallStatusChip(visit.diagnoses.first, const Color(0xFF2563EB), const Color(0xFFDBEAFE)),
                  ],
                ],
              ),
              const SizedBox(height: 6),

              // Row 5: Action Buttons
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppTheme.primaryTeal,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                        visualDensity: VisualDensity.compact,
                      ),
                      icon: isExporting
                          ? const SizedBox(
                              width: 12,
                              height: 12,
                              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                            )
                          : const Icon(Icons.picture_as_pdf, size: 12),
                      label: Text(
                        isExporting ? 'Exporting...' : 'PDF Dossier',
                        style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold),
                        overflow: TextOverflow.ellipsis,
                      ),
                      onPressed: isExporting ? null : onExportPdf,
                    ),
                  ),
                  if (onViewClinical != null) ...[
                    const SizedBox(width: 6),
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                          visualDensity: VisualDensity.compact,
                        ),
                        icon: const Icon(Icons.medical_information_outlined, size: 12, color: AppTheme.primaryTeal),
                        label: const Text(
                          'Clinical View',
                          style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold),
                          overflow: TextOverflow.ellipsis,
                        ),
                        onPressed: onViewClinical,
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPopStageChip(int stage) {
    final Color textColor;
    final Color bgColor;
    final String label;

    if (stage == 0) {
      label = 'POP Stage 0 (Normal)';
      textColor = const Color(0xFF047857);
      bgColor = const Color(0xFFD1FAE5);
    } else if (stage == 1) {
      label = 'POP Stage 1';
      textColor = const Color(0xFF0369A1);
      bgColor = const Color(0xFFE0F2FE);
    } else if (stage == 2) {
      label = 'POP Stage 2';
      textColor = const Color(0xFFB45309);
      bgColor = const Color(0xFFFEF3C7);
    } else {
      label = 'POP Stage $stage';
      textColor = const Color(0xFFB91C1C);
      bgColor = const Color(0xFFFEE2E2);
    }

    return _buildSmallStatusChip(label, textColor, bgColor);
  }

  Widget _buildSmallStatusChip(String label, Color textColor, Color bgColor) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        label,
        style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w600, color: textColor),
      ),
    );
  }

  Widget _buildPatientDetailPane({
    required PatientModel patient,
    required CampReportSummaryModel? summary,
    required CampState campState,
    required UserModel? user,
    required DeviceSecurityState deviceState,
  }) {
    ClinicalVisitModel? visit;
    if (summary != null) {
      final pKey = patient.patientId.trim().toLowerCase();
      final pUuid = patient.id.trim().toLowerCase();
      for (final v in summary.visits) {
        if (v.isFollowUp) continue;
        final vKey = v.patientId.trim().toLowerCase();
        if (vKey == pKey || (pUuid.isNotEmpty && vKey == pUuid)) {
          if (visit == null || !v.visitDate.isBefore(visit.visitDate)) {
            visit = v;
          }
        }
      }
    }

    final isExporting = _exportingPatientId == patient.patientId;

    return LayoutBuilder(
      builder: (context, constraints) {
        final isCompact = constraints.maxWidth < 600;

        return SingleChildScrollView(
          padding: const EdgeInsets.all(16.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // ── Patient Dossier Header ──
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [AppTheme.primaryTeal.withValues(alpha: 0.12), AppTheme.accentCyan.withValues(alpha: 0.05)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppTheme.primaryTeal.withValues(alpha: 0.3)),
                ),
                child: isCompact
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              CircleAvatar(
                                radius: 22,
                                backgroundColor: AppTheme.primaryTeal,
                                child: Text(
                                  patient.firstName.isNotEmpty ? patient.firstName[0].toUpperCase() : 'P',
                                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.white),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Flexible(
                                          child: Text(
                                            patient.fullName,
                                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: AppTheme.primaryDark),
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                          decoration: BoxDecoration(
                                            color: AppTheme.primaryTeal,
                                            borderRadius: BorderRadius.circular(4),
                                          ),
                                          child: Text(
                                            patient.patientId,
                                            style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 4),
                                    Builder(builder: (context) {
                                      final campObj = campState.camps.where((c) => c.id == patient.campId).firstOrNull;
                                      final campText = campObj != null ? '${campObj.name} (${campObj.campCode})' : 'Camp ID: ${patient.campId}';
                                      return Text(
                                        '🎪 $campText',
                                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppTheme.primaryTeal),
                                      );
                                    }),
                                    Text(
                                      'Age: ${patient.age > 0 ? "${patient.age}y" : "N/A"} • Marital: ${patient.maritalStatus.isNotEmpty ? patient.maritalStatus : "N/A"} • Parity: ${visit?.deliveries ?? "N/A"} • Ward: ${patient.ward}',
                                      style: const TextStyle(fontSize: 12, color: AppTheme.textSecondaryLight),
                                    ),
                                    Text(
                                      'Mobile: ${patient.mobile.isNotEmpty ? patient.mobile : "N/A"} • District: ${patient.district.isNotEmpty ? patient.district : "N/A"}',
                                      style: const TextStyle(fontSize: 12, color: AppTheme.textSecondaryLight),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppTheme.primaryTeal,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                            ),
                            icon: isExporting
                                ? const SizedBox(
                                    width: 14,
                                    height: 14,
                                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                                  )
                                : const Icon(Icons.picture_as_pdf, size: 16),
                            label: Text(
                              isExporting ? 'Exporting...' : 'Export PDF Dossier (पिडिएफ)',
                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                            ),
                            onPressed: isExporting
                                ? null
                                : () => _exportIndividualPatientPdf(
                                      patient,
                                      campState,
                                      user,
                                      deviceState,
                                    ),
                          ),
                        ],
                      )
                    : Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          CircleAvatar(
                            radius: 22,
                            backgroundColor: AppTheme.primaryTeal,
                            child: Text(
                              patient.firstName.isNotEmpty ? patient.firstName[0].toUpperCase() : 'P',
                              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.white),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Flexible(
                                      child: Text(
                                        patient.fullName,
                                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: AppTheme.primaryDark),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: AppTheme.primaryTeal,
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                      child: Text(
                                        patient.patientId,
                                        style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                Builder(builder: (context) {
                                  final campObj = campState.camps.where((c) => c.id == patient.campId).firstOrNull;
                                  final campText = campObj != null ? '${campObj.name} (${campObj.campCode})' : 'Camp ID: ${patient.campId}';
                                  return Text(
                                    '🎪 $campText',
                                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppTheme.primaryTeal),
                                  );
                                }),
                                Text(
                                  'Age: ${patient.age > 0 ? "${patient.age}y" : "N/A"} • Marital: ${patient.maritalStatus.isNotEmpty ? patient.maritalStatus : "N/A"} • Parity: ${visit?.deliveries ?? "N/A"} • Ward: ${patient.ward}',
                                  style: const TextStyle(fontSize: 12, color: AppTheme.textSecondaryLight),
                                ),
                                Text(
                                  'Mobile: ${patient.mobile.isNotEmpty ? patient.mobile : "N/A"} • District: ${patient.district.isNotEmpty ? patient.district : "N/A"}',
                                  style: const TextStyle(fontSize: 12, color: AppTheme.textSecondaryLight),
                                ),
                              ],
                            ),
                          ),
                          ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppTheme.primaryTeal,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                            ),
                            icon: isExporting
                                ? const SizedBox(
                                    width: 14,
                                    height: 14,
                                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                                  )
                                : const Icon(Icons.picture_as_pdf, size: 16),
                            label: Text(
                              isExporting ? 'Exporting...' : 'PDF Dossier',
                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                            ),
                            onPressed: isExporting
                                ? null
                                : () => _exportIndividualPatientPdf(
                                      patient,
                                      campState,
                                      user,
                                      deviceState,
                                    ),
                          ),
                        ],
                      ),
              ),
              const SizedBox(height: 14),

              if (visit != null) ...[
                // ── Vitals & Triage Metrics ──
                const Text(
                  'Clinical Vitals & Measurements',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5, color: AppTheme.primaryDark),
                ),
                const SizedBox(height: 8),
                if (isCompact) ...[
                  Row(
                    children: [
                      Expanded(
                        child: _buildVitalTile(
                          'Blood Pressure',
                          (visit.systolicBp != null || visit.diastolicBp != null)
                              ? '${visit.systolicBp ?? "—"}/${visit.diastolicBp ?? "—"}'
                              : 'N/A',
                          'mmHg',
                          isAlert: (visit.systolicBp != null && visit.systolicBp! >= 140) ||
                              (visit.diastolicBp != null && visit.diastolicBp! >= 90),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _buildVitalTile(
                          'Pulse Rate',
                          visit.pulse != null ? '${visit.pulse}' : 'N/A',
                          'bpm',
                          isAlert: visit.pulse != null && (visit.pulse! > 100 || visit.pulse! < 50),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: _buildVitalTile(
                          'Oxygen (SpO2)',
                          visit.spo2 != null ? '${visit.spo2}' : 'N/A',
                          '%',
                          isAlert: visit.spo2 != null && visit.spo2! < 94,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _buildVitalTile(
                          'Blood Glucose',
                          visit.glucose != null ? '${visit.glucose}' : 'N/A',
                          'mg/dL',
                          isAlert: visit.glucose != null &&
                              visit.glucose! >=
                                  ClinicalConstants.hyperglycemiaScreeningThreshold,
                        ),
                      ),
                    ],
                  ),
                ] else ...[
                  Row(
                    children: [
                      Expanded(
                        child: _buildVitalTile(
                          'Blood Pressure',
                          (visit.systolicBp != null || visit.diastolicBp != null)
                              ? '${visit.systolicBp ?? "—"}/${visit.diastolicBp ?? "—"}'
                              : 'N/A',
                          'mmHg',
                          isAlert: (visit.systolicBp != null && visit.systolicBp! >= 140) ||
                              (visit.diastolicBp != null && visit.diastolicBp! >= 90),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _buildVitalTile(
                          'Pulse Rate',
                          visit.pulse != null ? '${visit.pulse}' : 'N/A',
                          'bpm',
                          isAlert: visit.pulse != null && (visit.pulse! > 100 || visit.pulse! < 50),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _buildVitalTile(
                          'Oxygen (SpO2)',
                          visit.spo2 != null ? '${visit.spo2}' : 'N/A',
                          '%',
                          isAlert: visit.spo2 != null && visit.spo2! < 94,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _buildVitalTile(
                          'Blood Glucose',
                          visit.glucose != null ? '${visit.glucose}' : 'N/A',
                          'mg/dL',
                          isAlert: visit.glucose != null &&
                              visit.glucose! >=
                                  ClinicalConstants.hyperglycemiaScreeningThreshold,
                        ),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 14),

                // ── POP Staging Dossier ──
                Card(
                  elevation: 0,
                  color: const Color(0xFFF8FAFC),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                    side: const BorderSide(color: Color(0xFFE2E8F0)),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.healing, color: AppTheme.primaryTeal, size: 16),
                            const SizedBox(width: 6),
                            const Expanded(
                              child: Text(
                                'Pelvic Organ Prolapse (POP) Staging',
                                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                              ),
                            ),
                            const SizedBox(width: 8),
                            _buildPopStageBadge(visit.highestPopStage),
                          ],
                        ),
                        const Divider(height: 16),
                        if (isCompact) ...[
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceAround,
                            children: [
                              Expanded(child: _buildCompartmentStage('Anterior Wall', visit.popAnteriorStage)),
                              Expanded(child: _buildCompartmentStage('Apical / Cervix', visit.popMiddleStage)),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceAround,
                            children: [
                              Expanded(child: _buildCompartmentStage('Posterior Wall', visit.popPosteriorStage)),
                              Expanded(child: _buildCompartmentStage('Pelvic Floor Muscle', visit.pelvicFloorTone)),
                            ],
                          ),
                        ] else ...[
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceAround,
                            children: [
                              _buildCompartmentStage('Anterior Wall', visit.popAnteriorStage),
                              _buildCompartmentStage('Apical / Cervix', visit.popMiddleStage),
                              _buildCompartmentStage('Posterior Wall', visit.popPosteriorStage),
                              _buildCompartmentStage('Pelvic Floor Muscle', visit.pelvicFloorTone),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 14),

                // ── Diagnoses & Interventions ──
                if (isCompact) ...[
                  _buildDiagnosesCard(visit),
                  const SizedBox(height: 12),
                  _buildTreatmentPlanCard(visit),
                ] else ...[
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: _buildDiagnosesCard(visit)),
                      const SizedBox(width: 12),
                      Expanded(child: _buildTreatmentPlanCard(visit)),
                    ],
                  ),
                ],
                const SizedBox(height: 12),

                // Attending Doctor Footer
                if ((visit.primaryDoctorName != null && visit.primaryDoctorName!.trim().isNotEmpty) ||
                    visit.attendingDoctorNames.any((d) => d.trim().isNotEmpty))
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: Colors.grey.shade100,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.verified_user_outlined, size: 15, color: AppTheme.primaryTeal),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            'Attending Clinician: ${(visit.attendingDoctorNames.where((d) => d.trim().isNotEmpty).length > 1) ? visit.attendingDoctorNames.where((d) => d.trim().isNotEmpty).join(", ") : ((visit.primaryDoctorName != null && visit.primaryDoctorName!.trim().isNotEmpty) ? visit.primaryDoctorName! : visit.attendingDoctorNames.where((d) => d.trim().isNotEmpty).join(", "))}',
                            style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w500),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),

                // Attending Nurse Footer
                if ((visit.primaryNurseName != null && visit.primaryNurseName!.trim().isNotEmpty) ||
                    visit.attendingNurseNames.any((n) => n.trim().isNotEmpty)) ...[
                  const SizedBox(height: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFDF2F8),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: const Color(0xFFFBCFE8)),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.person_pin_circle_outlined, size: 15, color: Color(0xFFDB2777)),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            'Attending Nurse: ${(visit.attendingNurseNames.where((n) => n.trim().isNotEmpty).length > 1) ? visit.attendingNurseNames.where((n) => n.trim().isNotEmpty).join(", ") : ((visit.primaryNurseName != null && visit.primaryNurseName!.trim().isNotEmpty) ? visit.primaryNurseName! : visit.attendingNurseNames.where((n) => n.trim().isNotEmpty).join(", "))}',
                            style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: Color(0xFF9D174D)),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ] else ...[
                Container(
                  padding: const EdgeInsets.all(24),
                  decoration: BoxDecoration(
                    color: Colors.grey.shade50,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Colors.grey.shade300),
                  ),
                  child: const Column(
                    children: [
                      Icon(Icons.pending_actions_outlined, size: 36, color: Colors.grey),
                      SizedBox(height: 8),
                      Text(
                        'Camp Registration Completed • Examination Pending',
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Colors.black87),
                      ),
                      SizedBox(height: 4),
                      Text(
                        'No clinical examination visit recorded yet for this patient in the selected camp session.',
                        style: TextStyle(fontSize: 11.5, color: AppTheme.textSecondaryLight),
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _buildDiagnosesCard(ClinicalVisitModel visit) {
    return Card(
      elevation: 0,
      color: const Color(0xFFF0FDF4),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: const BorderSide(color: Color(0xFFBBF7D0)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(Icons.medication_outlined, size: 16, color: AppTheme.successGreen),
                SizedBox(width: 6),
                Text('Diagnoses (रोग निदान)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
              ],
            ),
            const SizedBox(height: 8),
            if (visit.diagnoses.isEmpty)
              const Text('No diagnoses specified', style: TextStyle(fontSize: 12, color: Colors.grey))
            else
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: visit.diagnoses.map((d) {
                  return Chip(
                    label: Text(d, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600)),
                    backgroundColor: Colors.white,
                    side: const BorderSide(color: Color(0xFF86EFAC)),
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    visualDensity: VisualDensity.compact,
                  );
                }).toList(),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildTreatmentPlanCard(ClinicalVisitModel visit) {
    return Card(
      elevation: 0,
      color: const Color(0xFFEFF6FF),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: const BorderSide(color: Color(0xFFBFDBFE)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(Icons.local_hospital_outlined, size: 16, color: Color(0xFF2563EB)),
                SizedBox(width: 6),
                Text('Treatment Plan (उपचार)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
              ],
            ),
            const SizedBox(height: 8),
            if ((visit.pessaryType != null && visit.pessaryType!.trim().isNotEmpty) ||
                (visit.pessarySize != null && visit.pessarySize!.trim().isNotEmpty))
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  '• Ring Pessary: ${(visit.pessaryType != null && visit.pessaryType!.trim().isNotEmpty) ? visit.pessaryType!.trim() : "Ring"}'
                  '${(visit.pessarySize != null && visit.pessarySize!.trim().isNotEmpty) ? " (Size: ${visit.formattedPessarySize})" : ""}',
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                ),
              ),
            if (ClinicalConstants.normalizeSurgicalReferral(visit.surgicalReferral) != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  '• Surgical Referral: ${ClinicalConstants.normalizeSurgicalReferral(visit.surgicalReferral)}',
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppTheme.dangerRose),
                ),
              ),
            if (visit.uniqueAllMedications.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  '• Medications: ${visit.uniqueAllMedications.join(", ")}',
                  style: const TextStyle(fontSize: 12),
                ),
              ),
            if (visit.counseling.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  '• Counseling: ${visit.counseling.join(", ")}',
                  style: const TextStyle(fontSize: 12),
                ),
              ),
            if ((visit.pessaryType == null || visit.pessaryType!.trim().isEmpty) &&
                (visit.pessarySize == null || visit.pessarySize!.trim().isEmpty) &&
                ClinicalConstants.normalizeSurgicalReferral(visit.surgicalReferral) == null &&
                visit.uniqueAllMedications.isEmpty &&
                visit.counseling.isEmpty)
              const Text('No specific intervention recorded', style: TextStyle(fontSize: 12, color: Colors.grey)),
          ],
        ),
      ),
    );
  }

  Widget _buildVitalTile(String label, String value, String unit, {bool isAlert = false}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: isAlert ? AppTheme.dangerRose.withValues(alpha: 0.08) : Colors.white,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: isAlert ? AppTheme.dangerRose : const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(fontSize: 10, color: AppTheme.textSecondaryLight), overflow: TextOverflow.ellipsis),
          const SizedBox(height: 3),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                value,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.bold,
                  color: isAlert ? AppTheme.dangerRose : AppTheme.primaryDark,
                ),
              ),
              const SizedBox(width: 3),
              Text(unit, style: const TextStyle(fontSize: 9.5, color: Colors.grey)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildPopStageBadge(int? stage) {
    if (stage == null) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: const Color(0xFFF1F5F9),
          borderRadius: BorderRadius.circular(12),
        ),
        child: const Text(
          'Not Recorded',
          style: TextStyle(
            color: Color(0xFF64748B),
            fontWeight: FontWeight.bold,
            fontSize: 11,
          ),
        ),
      );
    }
    Color bg = const Color(0xFFDCFCE7);
    Color fg = const Color(0xFF166534);
    if (stage == 1) {
      bg = const Color(0xFFE0F2FE);
      fg = const Color(0xFF0369A1);
    } else if (stage == 2) {
      bg = const Color(0xFFFEF3C7);
      fg = const Color(0xFFB45309);
    } else if (stage >= 3) {
      bg = const Color(0xFFFEE2E2);
      fg = const Color(0xFFB91C1C);
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(12)),
      child: Text(
        'Stage $stage',
        style: TextStyle(color: fg, fontWeight: FontWeight.bold, fontSize: 11),
      ),
    );
  }

  Widget _buildCompartmentStage(String label, dynamic stage) {
    return Column(
      children: [
        Text(label, style: const TextStyle(fontSize: 10.5, color: AppTheme.textSecondaryLight)),
        const SizedBox(height: 2),
        Text(
          stage == null ? 'N/A' : (stage is int ? 'Stage $stage' : '$stage'),
          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
        ),
      ],
    );
  }

  void _showPatientDetailModal({
    required BuildContext context,
    required PatientModel patient,
    required CampReportSummaryModel? summary,
    required CampState campState,
    required UserModel? user,
    required DeviceSecurityState deviceState,
  }) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) {
        return DraggableScrollableSheet(
          initialChildSize: 0.85,
          minChildSize: 0.5,
          maxChildSize: 0.95,
          expand: false,
          builder: (_, scrollController) {
            return Column(
              children: [
                Container(
                  width: 40,
                  height: 4,
                  margin: const EdgeInsets.symmetric(vertical: 8),
                  decoration: BoxDecoration(
                    color: Colors.grey.shade300,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                Expanded(
                  child: _buildPatientDetailPane(
                    patient: patient,
                    summary: summary,
                    campState: campState,
                    user: user,
                    deviceState: deviceState,
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}
