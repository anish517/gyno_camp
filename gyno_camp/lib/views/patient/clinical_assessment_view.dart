import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/constants/clinical_constants.dart';
import '../../core/services/file_download_helper.dart';
import '../../core/services/clinical_validation_service.dart';
import '../../core/services/nepali_localization_service.dart';
import '../../core/services/session_service.dart';
import '../../core/theme/app_theme.dart';
import '../../models/clinical_visit_model.dart';
import '../../models/patient_model.dart';
import '../../models/user_model.dart';
import '../../viewmodels/auth_viewmodel.dart';
import '../../viewmodels/camp_viewmodel.dart';
import '../../models/camp_model.dart';
import '../../models/lookup_item_model.dart';
import '../../viewmodels/clinical_assessment_viewmodel.dart';
import '../../viewmodels/device_security_viewmodel.dart';
import '../../viewmodels/master_lookup_viewmodel.dart';
import '../../viewmodels/reporting_viewmodel.dart';
import '../../viewmodels/sync_viewmodel.dart';

class ClinicalAssessmentView extends ConsumerStatefulWidget {
  final PatientModel patient;
  final ClinicalVisitModel? initialVisit;

  const ClinicalAssessmentView({
    super.key,
    required this.patient,
    this.initialVisit,
  });

  @override
  ConsumerState<ClinicalAssessmentView> createState() => _ClinicalAssessmentViewState();
}

class _ClinicalAssessmentViewState extends ConsumerState<ClinicalAssessmentView> {
  // Controllers
  final _deliveriesController = TextEditingController();
  final _livingChildrenController = TextEditingController();
  final _abortionsController = TextEditingController();

  final _systolicController = TextEditingController();
  final _diastolicController = TextEditingController();
  final _pulseController = TextEditingController();
  final _spo2Controller = TextEditingController();
  final _glucoseController = TextEditingController();
  final _ecgController = TextEditingController();

  final _vulvaRemarksController = TextEditingController();
  final _vaginaRemarksController = TextEditingController();
  final _cervixRemarksController = TextEditingController();
  final _uterusRemarksController = TextEditingController();
  final _pessarySizeController = TextEditingController();
  final _customMedController = TextEditingController();
  final _outtakeNotesController = TextEditingController();
  final _customFollowUpHospitalController = TextEditingController();
  final Map<String, TextEditingController> _complaintRemarksControllers = {};
  final Set<String> _expandedComplaints = {};
  final Set<String> _collapsedComplaints = {};

  TextEditingController _getRemarksController(String key, String initialText) {
    if (!_complaintRemarksControllers.containsKey(key)) {
      _complaintRemarksControllers[key] = TextEditingController(text: initialText);
    } else if (initialText.isNotEmpty && _complaintRemarksControllers[key]!.text.isEmpty) {
      _complaintRemarksControllers[key]!.text = initialText;
    }
    return _complaintRemarksControllers[key]!;
  }

  bool _isDurationMatch(String d, String? sel) {
    if (sel == null || sel.trim().isEmpty) return false;
    final dNorm = d.toLowerCase().replaceAll(RegExp(r'\s+'), '');
    final sNorm = sel.toLowerCase().replaceAll(RegExp(r'\s+'), '');
    if (dNorm == sNorm) return true;
    if (dNorm.contains('1month') && (sNorm.contains('1m') || sNorm.contains('1month'))) return true;
    if (dNorm.contains('<1year') && (sNorm.contains('<1y') || sNorm.contains('<1year'))) return true;
    if (dNorm.contains('>1year') && (sNorm.contains('>1y') || sNorm.contains('>1year'))) return true;
    if (dNorm.contains('>5year') && (sNorm.contains('>5y') || sNorm.contains('>5year'))) return true;
    if (dNorm.contains('>10year') && (sNorm.contains('>10y') || sNorm.contains('>10year'))) return true;
    return false;
  }

  List<String> _complaintAliasesFor(String complaintKey) {
    final lowerKey = complaintKey.toLowerCase().trim();
    final withSpaces = lowerKey.replaceAll(RegExp(r'[_\-]+'), ' ').trim();
    final withUnderscores = lowerKey.replaceAll(RegExp(r'[\s\-]+'), '_').trim();
    final aliases = <String>{complaintKey, lowerKey, withSpaces, withUnderscores};
    if (lowerKey.contains('prolapse') || lowerKey.contains('hanging') || lowerKey.contains('पाठेघर') || lowerKey.contains('mass')) {
      aliases.addAll(['prolapse', 'something hanging out', 'something_hanging_out']);
    } else if (lowerKey.contains('discharge') || lowerKey.contains('itching') || lowerKey.contains('स्राव') || lowerKey.contains('चिलाउने')) {
      aliases.addAll(['discharge', 'discharge and or itching', 'discharge_and_or_itching', 'discharge / itching', 'discharge___itching', 'discharge_itching']);
    } else if (lowerKey.contains('urine') || lowerKey.contains('पिसाब') || lowerKey.contains('micturition')) {
      aliases.addAll(['urine', 'problems passing urine', 'problems_passing_urine']);
    } else if (lowerKey.contains('stool') || lowerKey.contains('दिसा') || lowerKey.contains('bowel')) {
      aliases.addAll(['stool', 'problems passing stool', 'problems_passing_stool']);
    } else if (lowerKey.contains('menstrual') || lowerKey.contains('महिनावारी')) {
      aliases.addAll(['menstrual', 'menstrual problem', 'menstrual_problem']);
    } else if (lowerKey.contains('infertility') || lowerKey.contains('बाँझोपन') || lowerKey.contains('निःसन्तान')) {
      aliases.addAll(['infertility']);
    } else if (lowerKey.contains('abdomen') || lowerKey.contains('तल्लो पेट')) {
      aliases.addAll(['lower_abdomen_pain', 'lower abdomen pain', 'pain']);
    } else if (lowerKey.contains('back') || lowerKey.contains('ढाड') || lowerKey.contains('कम्मर')) {
      aliases.addAll(['lower_back_pain', 'lower back pain', 'pain']);
    } else if (lowerKey == 'pain' || lowerKey.contains('दुख्ने')) {
      aliases.addAll(['pain', 'lower_abdomen_pain', 'lower_back_pain']);
    } else if (lowerKey.contains('checkup') || lowerKey.contains('जाँच')) {
      aliases.addAll(['checkup']);
    }
    return aliases.where((a) => a.isNotEmpty).toList();
  }

  List<String> _clinicalComplaintsList(Map<String, dynamic> complaints) {
    final raw = complaints['clinicalComplaints'] ?? complaints['clinical_complaints'];
    if (raw is! List) return const [];
    return raw.map((e) => e?.toString().trim() ?? '').where((e) => e.isNotEmpty).toList();
  }

  bool _isInClinicalComplaintsList(Map<String, dynamic> complaints, String complaintKey) {
    final list = _clinicalComplaintsList(complaints);
    if (list.isEmpty) return false;
    final aliases = _complaintAliasesFor(complaintKey).map((a) => a.toLowerCase()).toSet();
    final keyClean = complaintKey.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
    for (final entry in list) {
      final low = entry.toLowerCase();
      if (aliases.contains(low)) return true;
      final clean = low.replaceAll(RegExp(r'[^a-z0-9]'), '');
      if (keyClean.isNotEmpty && clean.isNotEmpty && (clean == keyClean || clean.contains(keyClean) || keyClean.contains(clean))) {
        return true;
      }
    }
    return false;
  }

  Map<String, dynamic> _resolveComplaintData(Map<String, dynamic> complaints, String complaintKey) {
    if (complaints.isEmpty) return const {};
    final lowerKey = complaintKey.toLowerCase().trim();
    for (final a in _complaintAliasesFor(complaintKey)) {
      if (complaints[a] is Map && (complaints[a] as Map).isNotEmpty) {
        return Map<String, dynamic>.from(complaints[a] as Map);
      }
    }

    for (final entry in complaints.entries) {
      if (entry.value is! Map || (entry.value as Map).isEmpty) continue;
      final k = entry.key.toLowerCase().trim();
      final kClean = k.replaceAll(RegExp(r'[^a-z0-9]'), '');
      final keyClean = lowerKey.replaceAll(RegExp(r'[^a-z0-9]'), '');
      if (kClean.isNotEmpty && keyClean.isNotEmpty && (kClean.contains(keyClean) || keyClean.contains(kClean))) {
        return Map<String, dynamic>.from(entry.value as Map);
      }
    }
    return const {};
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (widget.patient.campId.isNotEmpty) {
        ref.read(masterLookupProvider.notifier).setCampScope(widget.patient.campId);
      }
      final existing = await ref.read(clinicalAssessmentProvider.notifier).loadPatientAssessment(
        widget.patient.patientId,
        patientUuid: widget.patient.id,
        initialVisit: widget.initialVisit,
      );
      if (mounted) {
        if (existing != null) {
          _populateControllers(existing);
        } else {
          _clearControllers();
        }
      }
    });
  }

  void _clearControllers() {
    _deliveriesController.clear();
    _livingChildrenController.clear();
    _abortionsController.clear();
    _systolicController.clear();
    _diastolicController.clear();
    _pulseController.clear();
    _spo2Controller.clear();
    _glucoseController.clear();
    _ecgController.clear();
    _vulvaRemarksController.clear();
    _vaginaRemarksController.clear();
    _cervixRemarksController.clear();
    _uterusRemarksController.clear();
    _pessarySizeController.clear();
    _customMedController.clear();
    _outtakeNotesController.clear();
    _customFollowUpHospitalController.clear();
    for (final c in _complaintRemarksControllers.values) {
      c.clear();
    }
    setState(() {});
  }

  void _populateControllers(ClinicalVisitModel visit) {
    _deliveriesController.text = visit.deliveries?.toString() ?? '';
    _livingChildrenController.text = visit.livingChildren?.toString() ?? '';
    _abortionsController.text = visit.abortions?.toString() ?? '';
    _systolicController.text = (visit.systolicBp != null && visit.systolicBp! > 0) ? visit.systolicBp.toString() : '';
    _diastolicController.text = (visit.diastolicBp != null && visit.diastolicBp! > 0) ? visit.diastolicBp.toString() : '';
    _pulseController.text = (visit.pulse != null && visit.pulse! > 0) ? visit.pulse.toString() : '';
    _spo2Controller.text = (visit.spo2 != null && visit.spo2! > 0) ? visit.spo2.toString() : '';
    _glucoseController.text = (visit.glucose != null && visit.glucose! > 0) ? visit.glucose.toString() : '';
    _ecgController.text = visit.ecgNotes ?? '';
    _vulvaRemarksController.text = visit.vulvaRemarks ?? '';
    _vaginaRemarksController.text = visit.vaginaRemarks ?? '';
    _cervixRemarksController.text = visit.cervixRemarks ?? '';
    _uterusRemarksController.text = visit.uterusRemarks ?? '';
    _pessarySizeController.text = visit.pessarySize ?? '';
    _customMedController.text = visit.customMedication ?? '';
    _outtakeNotesController.text = visit.outtakeNotes ?? '';
    _customFollowUpHospitalController.clear();
    final partnerHospitalsLower = ref.read(masterLookupProvider).activeReferralHospitals
        .map((h) => h.labelEn.trim().toLowerCase())
        .where((h) => h.isNotEmpty && h != 'health post' && h != 'gynaesupport nurse' && h != 'other')
        .toSet();
    final rawDest = visit.followUpDestination?.trim() ?? '';
    final cleanDest = ClinicalConstants.stripParentheses(rawDest).trim().toLowerCase();
    final isNoFollowUp = cleanDest.isEmpty ||
        cleanDest == 'none' ||
        cleanDest == 'n/a' ||
        cleanDest == 'nil' ||
        cleanDest.contains('no follow');
    final isSpecialChip = cleanDest == 'health post' ||
        cleanDest == 'local health post' ||
        cleanDest == 'gynaesupport nurse' ||
        cleanDest == 'gynaesupport';
    if (!isNoFollowUp &&
        !isSpecialChip &&
        !partnerHospitalsLower.contains(rawDest.toLowerCase()) &&
        !partnerHospitalsLower.contains(cleanDest)) {
      _customFollowUpHospitalController.text = rawDest;
    }
    for (final c in _complaintRemarksControllers.values) {
      c.clear();
    }
    final existingComplaints = visit.anamnesisComplaints;
    for (final entry in existingComplaints.entries) {
      if (entry.value is Map) {
        final rem = entry.value['remarks'] as String?;
        if (rem != null && rem.isNotEmpty) {
          _getRemarksController(entry.key, rem).text = rem;
          final lk = entry.key.toLowerCase().trim();
          final withSpaces = lk.replaceAll(RegExp(r'[_\-]+'), ' ').trim();
          final withUnderscores = lk.replaceAll(RegExp(r'[\s\-]+'), '_').trim();
          _getRemarksController(lk, rem).text = rem;
          _getRemarksController(withSpaces, rem).text = rem;
          _getRemarksController(withUnderscores, rem).text = rem;
        }
      }
    }
    setState(() {});
  }

  @override
  void dispose() {
    _deliveriesController.dispose();
    _livingChildrenController.dispose();
    _abortionsController.dispose();
    _systolicController.dispose();
    _diastolicController.dispose();
    _pulseController.dispose();
    _spo2Controller.dispose();
    _glucoseController.dispose();
    _ecgController.dispose();
    _vulvaRemarksController.dispose();
    _vaginaRemarksController.dispose();
    _cervixRemarksController.dispose();
    _uterusRemarksController.dispose();
    _pessarySizeController.dispose();
    _customMedController.dispose();
    _outtakeNotesController.dispose();
    _customFollowUpHospitalController.dispose();
    for (final c in _complaintRemarksControllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(clinicalAssessmentProvider);
    final vm = ref.read(clinicalAssessmentProvider.notifier);
    final user = ref.watch(authStateProvider).currentUser;
    final device = ref.watch(deviceSecurityProvider).device;
    final campState = ref.watch(campStateProvider);

    // CAMP LOCK CHECK
    CampModel? patientCamp;
    try {
      patientCamp = campState.camps.firstWhere((c) => c.id == widget.patient.campId);
    } catch (_) {}
    final isLockedCamp = patientCamp != null && patientCamp.status.isLocked;
    final isSuperAdmin = user?.role == UserRole.superAdmin;
    final isEffectivelyLocked = isLockedCamp && !isSuperAdmin;

    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 68,
        elevation: 0,
        backgroundColor: Colors.transparent,
        flexibleSpace: AppTheme.brandAppBarFlexibleSpace,
        bottom: AppTheme.brandAppBarBottomLine,
        iconTheme: const IconThemeData(color: Color(0xFF1E0A38)),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Clinical Intake • ${widget.patient.fullName}',
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Color(0xFF1E0A38),
                fontWeight: FontWeight.w800,
                fontSize: 17.5,
                letterSpacing: -0.3,
              ),
            ),
            Text(
              'ID: ${widget.patient.patientId} • Age: ${widget.patient.age > 0 ? '${widget.patient.age}y' : '—'} • Ward: ${widget.patient.ward.trim().isNotEmpty ? widget.patient.ward : '—'}',
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w500,
                color: Color(0xFF64748B),
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.picture_as_pdf_rounded),
            tooltip: 'Download Patient Clinical Summary (PDF)',
            onPressed: () async {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text('Generating clinical summary PDF for ${widget.patient.fullName}...'),
                  duration: const Duration(seconds: 1),
                ),
              );

              final campState = ref.read(campStateProvider);
              final activeCamp = campState.camps
                      .where((c) => c.id == widget.patient.campId)
                      .firstOrNull ??
                  ref.read(userActiveCampProvider) ??
                  campState.activeCamp;
              final complaintsMap = Map<String, dynamic>.from(state.complaints);
              if (complaintsMap.isEmpty && state.savedVisit?.anamnesisComplaints != null) {
                complaintsMap.addAll(state.savedVisit!.anamnesisComplaints);
              }
              final activeKeys = <String>{};
              for (final entry in complaintsMap.entries) {
                if (entry.key == 'clinicalComplaints' || entry.key == 'complaintsDuration') continue;
                if (entry.value is Map) {
                  final m = entry.value as Map;
                  if (m['active'] == true ||
                      m['present'] == true ||
                      ((m['duration'] as String?)?.isNotEmpty == true) ||
                      ((m['subOption'] as String?)?.isNotEmpty == true) ||
                      (m['options'] is List && (m['options'] as List).isNotEmpty) ||
                      ((m['remarks'] as String?)?.isNotEmpty == true)) {
                    final k = entry.key.toLowerCase().replaceAll(RegExp(r'[_\-\s]+'), ' ').trim();
                    if (k.contains('prolapse') || k.contains('hanging')) {
                      activeKeys.add('prolapse');
                    } else if (k.contains('discharge') || k.contains('itching')) {
                      activeKeys.add('discharge');
                    } else if (k.contains('urine')) {
                      activeKeys.add('urine');
                    } else if (k.contains('stool')) {
                      activeKeys.add('stool');
                    } else if (k.contains('menstrual')) {
                      activeKeys.add('menstrual');
                    } else if (k.contains('infertility')) {
                      activeKeys.add('infertility');
                    } else if (k.contains('abdomen')) {
                      activeKeys.add('lower_abdomen_pain');
                    } else if (k.contains('back')) {
                      activeKeys.add('lower_back_pain');
                    } else if (k.contains('checkup')) {
                      activeKeys.add('checkup');
                    } else {
                      activeKeys.add(entry.key);
                    }
                  }
                }
              }
              if (activeKeys.isNotEmpty) {
                complaintsMap['clinicalComplaints'] = activeKeys.toList();
              }

              final currentVisit = ClinicalVisitModel(
                id: state.existingVisitId ?? state.savedVisit?.id ?? 'visit-draft',
                patientId: widget.patient.patientId,
                campId: widget.patient.campId,
                visitDate: state.visitDate ?? state.savedVisit?.visitDate ?? DateTime.now(),
                anamnesisDate: state.anamnesisDate ?? state.savedVisit?.anamnesisDate,
                examDate: state.examDate ?? state.savedVisit?.examDate,
                labTestDate: state.labTestDate ?? state.savedVisit?.labTestDate,
                conclusionDate: state.conclusionDate ?? state.savedVisit?.conclusionDate,
                treatmentDate: state.treatmentDate ?? state.savedVisit?.treatmentDate,
                outtakeDate: state.outtakeDate ?? state.savedVisit?.outtakeDate,
                deliveries: state.deliveries ?? state.savedVisit?.deliveries,
                livingChildren: state.livingChildren ?? state.savedVisit?.livingChildren,
                abortions: state.abortions ?? state.savedVisit?.abortions,
                anamnesisComplaints: complaintsMap,
                uterusInside: state.uterusInside,
                vulvaRemarks: state.vulvaRemarks ?? state.savedVisit?.vulvaRemarks,
                vaginaRemarks: state.vaginaRemarks ?? state.savedVisit?.vaginaRemarks,
                cervixRemarks: state.cervixRemarks ?? state.savedVisit?.cervixRemarks,
                uterusRemarks: state.uterusRemarks ?? state.savedVisit?.uterusRemarks,
                pelvicFloorTone: state.pelvicFloorTone,
                popAnteriorStage: state.popAnteriorStage,
                popMiddleStage: state.popMiddleStage,
                popPosteriorStage: state.popPosteriorStage,
                highestPopStage: state.highestPopStage,
                urineTest: state.urineTest ?? state.savedVisit?.urineTest,
                pregnancyTest: state.pregnancyTest ?? state.savedVisit?.pregnancyTest,
                systolicBp: state.systolicBp ?? state.savedVisit?.systolicBp,
                diastolicBp: state.diastolicBp ?? state.savedVisit?.diastolicBp,
                pulse: state.pulse ?? state.savedVisit?.pulse,
                spo2: state.spo2 ?? state.savedVisit?.spo2,
                glucose: state.glucose ?? state.savedVisit?.glucose,
                ecgNotes: state.ecgNotes ?? state.savedVisit?.ecgNotes,
                diagnoses: state.selectedDiagnoses.isNotEmpty
                    ? state.selectedDiagnoses
                    : (state.savedVisit?.diagnoses ?? const []),
                medications: state.selectedMedications.isNotEmpty
                    ? state.selectedMedications
                    : (state.savedVisit?.medications ?? const []),
                customMedication: state.customMedication ?? state.savedVisit?.customMedication,
                pessaryType: state.pessaryType ?? state.savedVisit?.pessaryType,
                pessarySize: state.pessarySize ?? state.savedVisit?.pessarySize,
                surgicalReferral: state.surgicalReferral ?? state.savedVisit?.surgicalReferral,
                treatmentLevel: state.treatmentLevel ?? state.savedVisit?.treatmentLevel,
                counseling: state.selectedCounseling.isNotEmpty
                    ? state.selectedCounseling
                    : (state.savedVisit?.counseling ?? const []),
                followUpNeeded: state.followUpNeeded,
                followUpDestination: state.followUpDestination ?? state.savedVisit?.followUpDestination,
                outtakeNotes: state.outtakeNotes ?? state.savedVisit?.outtakeNotes,
                isFollowUp: state.isFollowUp,
                followUpNotes: state.followUpNotes ?? state.savedVisit?.followUpNotes,
                surgeryDone: state.surgeryDone,
                surgeryType: state.surgeryDone ? (state.surgeryType ?? state.savedVisit?.surgeryType) : null,
                attendingDoctorNames: state.attendingDoctorNames.isNotEmpty
                    ? state.attendingDoctorNames
                    : (state.savedVisit?.attendingDoctorNames ?? const []),
                primaryDoctorName: state.primaryDoctorName ?? state.savedVisit?.primaryDoctorName,
                attendingNurseNames: state.attendingNurseNames.isNotEmpty
                    ? state.attendingNurseNames
                    : (state.savedVisit?.attendingNurseNames ?? const []),
                primaryNurseName: state.primaryNurseName ?? state.savedVisit?.primaryNurseName,
                createdByUserId: user?.id ?? state.savedVisit?.createdByUserId ?? 'usr-doc',
                tenantId: user?.tenantId ?? state.savedVisit?.tenantId ?? 'tenant_default',
                isSynced: state.savedVisit?.isSynced ?? false,
                createdAt: state.savedVisit?.createdAt ?? DateTime.now(),
              );

              final saved = await ref.read(reportingViewModelProvider.notifier).exportIndividualPatientPdf(
                patient: widget.patient,
                visit: currentVisit,
                camp: activeCamp,
                organizationName: activeCamp?.organizationName,
                userId: user?.id ?? 'usr-doc',
                userName: user?.name ?? 'Medical Officer',
                userRole: user?.role.toDbString() ?? 'SUPER_ADMIN',
                deviceId: device?.deviceId ?? 'dev-field',
              );

              if (context.mounted && saved != null) {
                final result = DownloadResult.fromSavedPath(
                  savedPath: saved,
                  filename: ReportFilenameHelper.patientDossier(widget.patient.patientId),
                  mimeType: 'application/pdf',
                );
                FileDownloadHelper.showDownloadFeedback(context, result);
              }
            },
          ),
        ],
      ),
      body: Column(
        children: [
          // Station Indicator Stepper Header
          Container(
            color: Colors.white,
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 8),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _buildStepTab(0, '1. Anamnesis', Icons.history_edu, state.currentStationIndex),
                  _buildStepTab(1, '2. Exam & POP', Icons.accessibility_new, state.currentStationIndex),
                  _buildStepTab(2, '3. Vitals & Lab', Icons.monitor_heart, state.currentStationIndex),
                  _buildStepTab(3, '4. Diagnoses', Icons.checklist, state.currentStationIndex),
                  _buildStepTab(4, '5. Treatment', Icons.medication, state.currentStationIndex),
                  _buildStepTab(5, '6. Outtake', Icons.assignment_turned_in, state.currentStationIndex),
                ],
              ),
            ),
          ),
          const Divider(height: 1),

          // CAMP LOCKED BANNER
          if (isLockedCamp)
            Builder(builder: (context) {
              final lockedCamp = patientCamp!;
              return Container(
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                color: isSuperAdmin ? const Color(0xFFFFFBEB) : const Color(0xFFFEF2F2),
                child: Row(
                  children: [
                    Icon(
                      isSuperAdmin ? Icons.lock_open_rounded : Icons.lock_rounded,
                      color: isSuperAdmin ? const Color(0xFFD97706) : const Color(0xFFDC2626),
                      size: 18,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        isSuperAdmin
                            ? 'Super Admin Override — Camp "${lockedCamp.name}" is ${lockedCamp.status.displayNameEn}. You may save clinical changes.'
                            : 'Camp Closed — Read-Only View. Camp "${lockedCamp.name}" (${lockedCamp.campCode}) is ${lockedCamp.status.displayNameEn}. Clinical data cannot be edited.',
                        style: TextStyle(
                          fontSize: 12,
                          color: isSuperAdmin ? const Color(0xFF92400E) : const Color(0xFF991B1B),
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
              );
            }),

          // Main Station Form Area
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(18.0),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 960),
                  child: _buildStationContent(state, vm),
                ),
              ),
            ),
          ),

          // Bottom Station Navigation Toolbar
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white,
              border: Border(top: BorderSide(color: AppTheme.borderLight)),
            ),
            child: LayoutBuilder(
              builder: (context, toolbarConstraints) {
                final isCompact = toolbarConstraints.maxWidth < 420;
                return Row(
                  children: [
                    if (state.currentStationIndex > 0) ...[
                      OutlinedButton.icon(
                        icon: const Icon(Icons.arrow_back, size: 18),
                        label: Text(isCompact ? 'Back' : 'Previous'),
                        onPressed: () => vm.previousStation(),
                      ),
                      const SizedBox(width: 8),
                    ],
                    const Spacer(),
                    if (state.currentStationIndex < 5)
                      ElevatedButton.icon(
                        icon: const Icon(Icons.arrow_forward, size: 18),
                        label: Text(isCompact ? 'Next' : 'Next Station'),
                        onPressed: () => vm.nextStation(),
                      )
                    else
                      Flexible(
                        child: ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppTheme.successGreen,
                            padding: EdgeInsets.symmetric(
                              horizontal: isCompact ? 10 : 16,
                              vertical: 12,
                            ),
                          ),
                          icon: state.isSaving
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                                )
                              : const Icon(Icons.check_circle_outline, size: 18),
                          label: Text(
                            isCompact ? 'Save Record' : 'Complete & Save Record',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          onPressed: state.isSaving || isEffectivelyLocked
                            ? null
                            : () async {
                                final scaffoldMessenger = ScaffoldMessenger.of(context);
                                final navigator = Navigator.of(context);
                                final effectiveDeviceId = device?.deviceId ??
                                    SessionService.current?.getEffectiveDeviceId() ??
                                    'dev-local';

                                final saved = await vm.submitAssessment(
                                  patientId: widget.patient.patientId,
                                  campId: widget.patient.campId,
                                  staffUserId: user?.id ?? 'usr-doc',
                                  deviceId: effectiveDeviceId,
                                );

                                if (!mounted) return;

                                if (saved != null) {
                                  // Refresh sync badge and trigger immediate sync so clinical data reaches other devices
                                  ref.read(syncStateProvider.notifier).refreshPendingCounts();
                                  ref.read(syncStateProvider.notifier).syncNow(
                                    deviceId: effectiveDeviceId,
                                    userId: user?.id ?? 'usr-doc',
                                  );

                                  scaffoldMessenger.clearSnackBars();
                                  scaffoldMessenger.showSnackBar(
                                    const SnackBar(
                                      content: Text('Clinical Assessment saved — syncing to server…'),
                                      backgroundColor: AppTheme.successGreen,
                                    ),
                                  );
                                  navigator.pop(true);
                                } else {
                                  scaffoldMessenger.clearSnackBars();
                                  scaffoldMessenger.showSnackBar(
                                    SnackBar(
                                      content: Row(
                                        children: [
                                          const Icon(Icons.error_outline, color: Colors.white, size: 20),
                                          const SizedBox(width: 10),
                                          Expanded(
                                            child: Text(
                                              ref.read(clinicalAssessmentProvider).errorMessage ?? 'Failed to save clinical assessment. Please check required fields.',
                                              style: const TextStyle(fontWeight: FontWeight.bold),
                                            ),
                                          ),
                                        ],
                                      ),
                                      backgroundColor: Colors.red[700],
                                      behavior: SnackBarBehavior.floating,
                                      duration: const Duration(seconds: 5),
                                    ),
                                  );
                                }
                              },
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _pickStationDate({
    required String title,
    int? stationIndex,
    DateTime? initialDate,
  }) async {
    final current = initialDate ??
        ref.read(clinicalAssessmentProvider).visitDate ??
        ref.read(clinicalAssessmentProvider).savedVisit?.visitDate ??
        DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: current,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 365)),
      helpText: title,
    );
    if (picked != null && mounted) {
      if (stationIndex != null) {
        ref.read(clinicalAssessmentProvider.notifier).setStationDate(stationIndex, picked);
      } else {
        ref.read(clinicalAssessmentProvider.notifier).setVisitDate(picked);
      }
      setState(() {});
    }
  }

  Widget _buildStationDateChip({
    required String label,
    required DateTime date,
    int? stationIndex,
  }) {
    final bsFormatted = NepaliLocalizationService.formatBsDateOnly(date);
    final dual = NepaliLocalizationService.formatDualCalendarDate(date);
    return InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: () => _pickStationDate(
        title: 'Select $label (मिति परिवर्तन)',
        stationIndex: stationIndex,
        initialDate: date,
      ),
      child: Tooltip(
        message: 'Tap to change date: $dual',
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: const Color(0xFFF1F5F9),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: const Color(0xFFCBD5E1), width: 0.8),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.calendar_month_rounded, size: 13, color: AppTheme.primaryTeal),
              const SizedBox(width: 5),
              Text(
                '$label: $bsFormatted',
                style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF1E293B)),
              ),
              const SizedBox(width: 4),
              const Icon(Icons.edit_outlined, size: 12, color: AppTheme.primaryTeal),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildStationHeader({
    required IconData icon,
    required String title,
    required String dateLabel,
    required DateTime date,
    required int stationIndex,
    double titleFontSize = 14.5,
  }) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isNarrow = constraints.maxWidth < 560;
        final titleRow = Row(
          children: [
            Icon(icon, color: AppTheme.primaryTeal, size: 20),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                title,
                style: TextStyle(
                  fontSize: titleFontSize,
                  fontWeight: FontWeight.bold,
                  color: const Color(0xFF1E293B),
                ),
              ),
            ),
          ],
        );

        final dateChip = _buildStationDateChip(
          label: dateLabel,
          date: date,
          stationIndex: stationIndex,
        );

        if (isNarrow) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              titleRow,
              const SizedBox(height: 8),
              dateChip,
            ],
          );
        }

        return Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(child: titleRow),
            const SizedBox(width: 12),
            dateChip,
          ],
        );
      },
    );
  }

  Widget _buildStepTab(int index, String label, IconData icon, int currentIndex) {
    final isSelected = index == currentIndex;
    return InkWell(
      onTap: () => ref.read(clinicalAssessmentProvider.notifier).setStation(index),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        margin: const EdgeInsets.symmetric(horizontal: 4),
        decoration: BoxDecoration(
          color: isSelected ? AppTheme.primaryTeal : Colors.transparent,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isSelected ? AppTheme.primaryTeal : Colors.grey.shade300,
          ),
        ),
        child: Row(
          children: [
            Icon(icon, size: 16, color: isSelected ? Colors.white : Colors.grey.shade700),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                color: isSelected ? Colors.white : AppTheme.textPrimaryLight,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStationContent(ClinicalAssessmentState state, ClinicalAssessmentViewModel vm) {
    switch (state.currentStationIndex) {
      case 0:
        return _buildStation1Anamnesis(state, vm);
      case 1:
        return _buildStation2ExamAndPOP(state, vm);
      case 2:
        return _buildStation3VitalsAndLab(state, vm);
      case 3:
        return _buildStation4Diagnoses(state, vm);
      case 4:
        return _buildStation5Treatment(state, vm);
      case 5:
      default:
        return _buildStation6Outtake(state, vm);
    }
  }

  // --- 1. Anamnesis / Obstetric History ---
  Widget _buildStation1Anamnesis(ClinicalAssessmentState state, ClinicalAssessmentViewModel vm) {
    final patientReasons = widget.patient.reasonsForVisit.map((r) => r.toLowerCase()).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Card(
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: const BorderSide(color: Color(0xFFE2E8F0)),
          ),
          child: Padding(
            padding: const EdgeInsets.all(18.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildStationHeader(
                  icon: Icons.child_care_rounded,
                  title: 'Obstetric History (सुत्केरी तथा गर्भ विवरण)',
                  dateLabel: 'Anamnesis Date',
                  date: state.anamnesisDate ??
                      state.savedVisit?.anamnesisDate ??
                      widget.patient.intakeDate,
                  stationIndex: 0,
                  titleFontSize: 15,
                ),
                const SizedBox(height: 14),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final isMobile = constraints.maxWidth < 580;
                    if (isMobile) {
                      return Column(
                        children: [
                          TextField(
                            controller: _deliveriesController,
                            keyboardType: TextInputType.number,
                            textInputAction: TextInputAction.next,
                            decoration: const InputDecoration(
                              labelText: 'Deliveries (सुत्केरी संख्या)',
                              hintText: '0–20',
                              prefixIcon: Icon(Icons.pregnant_woman_rounded),
                            ),
                            onChanged: (val) => vm.setObstetricHistory(
                              deliveries: int.tryParse(val.trim()),
                              clearDeliveries: val.trim().isEmpty,
                            ),
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            controller: _livingChildrenController,
                            keyboardType: TextInputType.number,
                            textInputAction: TextInputAction.next,
                            decoration: const InputDecoration(
                              labelText: 'Living Children (जीवित बच्चा)',
                              hintText: 'Count',
                              prefixIcon: Icon(Icons.family_restroom_rounded),
                            ),
                            onChanged: (val) => vm.setObstetricHistory(
                              livingChildren: int.tryParse(val.trim()),
                              clearLivingChildren: val.trim().isEmpty,
                            ),
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            controller: _abortionsController,
                            keyboardType: TextInputType.number,
                            textInputAction: TextInputAction.next,
                            decoration: const InputDecoration(
                              labelText: 'Abortions (गर्भपतन)',
                              hintText: 'Count',
                              prefixIcon: Icon(Icons.remove_circle_outline_rounded),
                            ),
                            onChanged: (val) => vm.setObstetricHistory(
                              abortions: int.tryParse(val.trim()),
                              clearAbortions: val.trim().isEmpty,
                            ),
                          ),
                        ],
                      );
                    }
                    return Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _deliveriesController,
                            keyboardType: TextInputType.number,
                            textInputAction: TextInputAction.next,
                            decoration: const InputDecoration(
                              labelText: 'Deliveries (सुत्केरी संख्या)',
                              hintText: '0–20',
                              prefixIcon: Icon(Icons.pregnant_woman_rounded),
                            ),
                            onChanged: (val) => vm.setObstetricHistory(
                              deliveries: int.tryParse(val.trim()),
                              clearDeliveries: val.trim().isEmpty,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextField(
                            controller: _livingChildrenController,
                            keyboardType: TextInputType.number,
                            textInputAction: TextInputAction.next,
                            decoration: const InputDecoration(
                              labelText: 'Living Children (जीवित बच्चा)',
                              hintText: 'Count',
                              prefixIcon: Icon(Icons.family_restroom_rounded),
                            ),
                            onChanged: (val) => vm.setObstetricHistory(
                              livingChildren: int.tryParse(val.trim()),
                              clearLivingChildren: val.trim().isEmpty,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextField(
                            controller: _abortionsController,
                            keyboardType: TextInputType.number,
                            textInputAction: TextInputAction.next,
                            decoration: const InputDecoration(
                              labelText: 'Abortions (गर्भपतन)',
                              hintText: 'Count',
                              prefixIcon: Icon(Icons.remove_circle_outline_rounded),
                            ),
                            onChanged: (val) => vm.setObstetricHistory(
                              abortions: int.tryParse(val.trim()),
                              clearAbortions: val.trim().isEmpty,
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
                if (state.obstetricValidation.isError || state.obstetricValidation.isWarning)
                  Padding(
                    padding: const EdgeInsets.only(top: 8.0),
                    child: Row(
                      children: [
                        Icon(
                          state.obstetricValidation.isError ? Icons.error_outline : Icons.info_outline,
                          size: 14,
                          color: state.obstetricValidation.isError ? AppTheme.dangerRose : const Color(0xFFD97706),
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            state.obstetricValidation.messageEn!,
                            style: TextStyle(
                              color: state.obstetricValidation.isError ? AppTheme.dangerRose : const Color(0xFFD97706),
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 18),

        const Row(
          children: [
            Icon(Icons.medical_services_outlined, color: AppTheme.primaryTeal, size: 20),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                'Chief Complaints Details (Dynamic Master Data & Standard Symptoms)',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: Color(0xFF1E293B)),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        const Text(
          'Dynamic complaints from Clinical Master Data. Tap any duration or symptom option to record findings:',
          style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
        ),
        const SizedBox(height: 12),

        ...() {
          final lookupState = ref.watch(masterLookupProvider);
          final activeMasterComplaints = lookupState.activeChiefComplaints;

          // Standard baseline Yellow Form complaints (9 Canonical Complaints)
          final standardComplaints = [
            {
              'key': 'prolapse',
              'title': 'Something hanging out (पाठेघर खस्ने समस्या)',
              'subCategory': 'Pelvic Floor & Prolapse',
              'hasDuration': true,
              'options': ['pessary', 'surgery'],
              'matches': (List<String> r) => r.any((x) => x.contains('hanging') || x.contains('prolapse') || x.contains('पाठेघर')),
            },
            {
              'key': 'discharge',
              'title': 'Discharge / Itching (पानी बग्ने / चिलाउने)',
              'subCategory': 'Infections & Discharge',
              'hasDuration': true,
              'options': ['white', 'yellow', 'green', 'grey', 'smelly'],
              'matches': (List<String> r) => r.any((x) => x.contains('discharge') || x.contains('itching') || x.contains('स्राव') || x.contains('चिलाउने')),
            },
            {
              'key': 'urine',
              'title': 'Problems passing urine (पिसाब सम्बन्धी समस्या)',
              'subCategory': 'Urinary Symptoms',
              'hasDuration': true,
              'options': ['stress', 'urge', 'continuous flow'],
              'matches': (List<String> r) => r.any((x) => x.contains('urine') || x.contains('पिसाब')),
            },
            {
              'key': 'stool',
              'title': 'Problems passing stool (दिसा सम्बन्धी समस्या)',
              'subCategory': 'Pelvic Floor & Prolapse',
              'hasDuration': true,
              'options': <String>[],
              'matches': (List<String> r) => r.any((x) => x.contains('stool') || x.contains('दिसा')),
            },
            {
              'key': 'menstrual',
              'title': 'Menstrual problem (महिनावारी समस्या)',
              'subCategory': 'Reproductive & Sexual',
              'hasDuration': false,
              'options': ['dysmenorrhoea', 'metrorrhagia', 'menorrhagia', 'postmenopausal bleeding'],
              'matches': (List<String> r) => r.any((x) => x.contains('menstrual') || x.contains('महिनावारी')),
            },
            {
              'key': 'infertility',
              'title': 'Infertility / Conception Difficulty (निःसन्तान समस्या)',
              'subCategory': 'Reproductive & Sexual',
              'hasDuration': true,
              'options': <String>[],
              'matches': (List<String> r) => r.any((x) => x.contains('infertility') || x.contains('बाँझोपन')),
            },
            {
              'key': 'lower_abdomen_pain',
              'title': 'Lower abdomen pain (तल्लो पेट दुख्ने)',
              'subCategory': 'Pelvic & Abdominal',
              'hasDuration': true,
              'options': <String>[],
              'matches': (List<String> r) => r.any((x) => x == 'pain' || x.contains('दुख्ने') || ((x.contains('abdomen') || x.contains('तल्लो पेट')) && x.contains('pain'))),
            },
            {
              'key': 'lower_back_pain',
              'title': 'Lower back pain (कम्मर / ढाड दुख्ने)',
              'subCategory': 'Musculoskeletal & General',
              'hasDuration': true,
              'options': <String>[],
              'matches': (List<String> r) => r.any((x) => x == 'pain' || x.contains('दुख्ने') || ((x.contains('back') || x.contains('ढाड') || x.contains('कम्मर')) && x.contains('pain'))),
            },
            {
              'key': 'checkup',
              'title': 'Checkup (सामान्य जाँच)',
              'subCategory': 'General / Other',
              'hasDuration': false,
              'options': ClinicalConstants.checkupSubOptions,
              'matches': (List<String> r) => r.any((x) => x.contains('checkup') || x.contains('जाँच')),
            },
          ];

          final List<Map<String, dynamic>> resolvedComplaints = [];

          if (activeMasterComplaints.isNotEmpty) {
            for (final masterItem in activeMasterComplaints) {
              final code = masterItem.code.toLowerCase().trim();

              final stdMatch = standardComplaints.cast<Map<String, dynamic>?>().firstWhere(
                (s) => s != null && (s['key'] == code ||
                       masterItem.labelEn.toLowerCase().contains(s['key'] as String) ||
                       (s['title'] as String).toLowerCase().contains(masterItem.labelEn.toLowerCase())),
                orElse: () => null,
              );

              final title = masterItem.labelNe.isNotEmpty
                  ? '${masterItem.labelEn} (${masterItem.labelNe})'
                  : masterItem.labelEn;

              final matchesFn = stdMatch?['matches'] as bool Function(List<String>)?;
              final bool isIntakeReason = (matchesFn != null && matchesFn(patientReasons)) ||
                  patientReasons.any((r) {
                    final rClean = r.replaceAll(RegExp(r'[^a-z0-9]'), '');
                    final codeClean = code.replaceAll(RegExp(r'[^a-z0-9]'), '');
                    final labelClean = masterItem.labelEn.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
                    return (codeClean.isNotEmpty && rClean.contains(codeClean)) ||
                           (labelClean.isNotEmpty && (rClean.contains(labelClean) || labelClean.contains(rClean))) ||
                           (masterItem.labelNe.isNotEmpty && r.contains(masterItem.labelNe.toLowerCase()));
                  });

              resolvedComplaints.add({
                'key': code,
                'title': title,
                'subCategory': masterItem.subCategory ?? stdMatch?['subCategory'],
                'hasDuration': stdMatch?['hasDuration'] ?? true,
                'options': stdMatch?['options'] ?? <String>[],
                'isIntakeReason': isIntakeReason,
              });
            }
          } else {
            for (final std in standardComplaints) {
              final matchesFn = std['matches'] as bool Function(List<String>);
              resolvedComplaints.add({
                'key': std['key'] as String,
                'title': std['title'] as String,
                'subCategory': std['subCategory'] as String?,
                'hasDuration': std['hasDuration'] as bool,
                'options': std['options'] as List<String>,
                'isIntakeReason': matchesFn(patientReasons),
              });
            }
          }

          return resolvedComplaints.map((comp) {
            return _buildComplaintCard(
              state: state,
              vm: vm,
              complaintKey: comp['key'] as String,
              title: comp['title'] as String,
              hasDuration: comp['hasDuration'] as bool,
              options: comp['options'] as List<String>,
              isIntakeReason: comp['isIntakeReason'] as bool,
            );
          }).toList();
        }(),
      ],
    );
  }

  Widget _buildComplaintCard({
    required ClinicalAssessmentState state,
    required ClinicalAssessmentViewModel vm,
    required String complaintKey,
    required String title,
    required bool hasDuration,
    required List<String> options,
    bool isIntakeReason = false,
  }) {
    final complaintData = _resolveComplaintData(state.complaints, complaintKey);
    final inClinicalList = _isInClinicalComplaintsList(state.complaints, complaintKey);
    final clinicalList = _clinicalComplaintsList(state.complaints);
    final rawPerItemDur = (complaintData['duration'] as String?)?.trim();
    final hasOwnDur = rawPerItemDur != null && rawPerItemDur.isNotEmpty;
    final isCardExplicitlyPresent =
        (complaintData['active'] == true) || (complaintData['present'] == true) || inClinicalList;
    final globalDur = (state.complaints['complaintsDuration'] as String?)?.trim();
    // Never fall back to global complaintsDuration on inactive cards or multi-complaint scans.
    final selectedDuration = hasOwnDur
        ? rawPerItemDur
        : (isCardExplicitlyPresent && clinicalList.length <= 1 && globalDur != null && globalDur.isNotEmpty
            ? globalDur
            : null);
    final rawOptions = complaintData['options'] ??
        complaintData['subOptions'] ??
        complaintData['subOption'];
    final List<String> selectedOptions = [];
    if (rawOptions is List) {
      for (final o in rawOptions) {
        final s = o?.toString().trim().toLowerCase();
        if (s != null && s.isNotEmpty && !selectedOptions.contains(s)) selectedOptions.add(s);
      }
    } else if (rawOptions is String && rawOptions.trim().isNotEmpty) {
      for (final p in rawOptions.split(',')) {
        final s = p.trim().toLowerCase();
        if (s.isNotEmpty && !selectedOptions.contains(s)) selectedOptions.add(s);
      }
    }
    final currentRemarks = (complaintData['remarks'] as String?)?.trim() ?? '';
    final remarksController = _getRemarksController(complaintKey, currentRemarks);

    final hasActiveSelections = (complaintData['active'] == true) ||
        (complaintData['present'] == true) ||
        inClinicalList ||
        hasOwnDur ||
        selectedOptions.isNotEmpty ||
        currentRemarks.isNotEmpty;

    // Keep Section B ("Reported in Intake") purely informational — never auto-check Station 1!
    final isSelected = _collapsedComplaints.contains(complaintKey)
        ? false
        : (hasActiveSelections || _expandedComplaints.contains(complaintKey));

    // Yellow Form canonical duration options
    final durationOptions = complaintKey.toLowerCase().contains('infertility')
        ? ClinicalConstants.infertilityDurations
        : ClinicalConstants.anamnesisDurations;
    final allDurations = [
      ...durationOptions,
      if (selectedDuration != null &&
          selectedDuration.isNotEmpty &&
          !durationOptions.any((d) => _isDurationMatch(d, selectedDuration)))
        selectedDuration,
    ];

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: isSelected ? AppTheme.primaryLight.withValues(alpha: 0.15) : Colors.grey.shade50,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: BorderSide(
            color: isSelected ? AppTheme.primaryTeal.withValues(alpha: 0.5) : Colors.grey.shade300,
            width: isSelected ? 1.5 : 1.0,
          ),
        ),
        child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CheckboxListTile(
            dense: true,
            contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 0),
            title: Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                      color: isSelected ? AppTheme.primaryDark : const Color(0xFF334155),
                    ),
                  ),
                ),
                if (isIntakeReason) ...[
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(
                      color: AppTheme.primaryTeal.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: AppTheme.primaryTeal.withValues(alpha: 0.3)),
                    ),
                    child: const Text(
                      'Reported in Intake',
                      style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: AppTheme.primaryTeal),
                    ),
                  ),
                ],
              ],
            ),
            value: isSelected,
            activeColor: AppTheme.primaryTeal,
            onChanged: (val) {
              setState(() {
                if (val == true) {
                  _collapsedComplaints.remove(complaintKey);
                  _expandedComplaints.add(complaintKey);
                  final defDuration = (selectedDuration != null && selectedDuration.isNotEmpty)
                      ? selectedDuration
                      : (allDurations.isNotEmpty ? allDurations.first : '< 1 year');
                  if (hasDuration && (selectedDuration == null || selectedDuration.isEmpty)) {
                    vm.setComplaintDuration(complaintKey, defDuration);
                  }
                  vm.updateComplaint(complaintKey, {
                    ...complaintData,
                    'active': true,
                    'present': true,
                    if (hasDuration) 'duration': defDuration,
                  });
                } else {
                  _expandedComplaints.remove(complaintKey);
                  _collapsedComplaints.add(complaintKey);
                  vm.updateComplaint(complaintKey, {});
                  remarksController.clear();
                }
              });
            },
          ),
          if (isSelected) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Divider(height: 10),
                  if (hasDuration) ...[
                    const Text(
                      'Duration since onset (सुरु भएको अवधि):',
                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Color(0xFF64748B)),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: allDurations.map((d) {
                        final isDurSelected = _isDurationMatch(d, selectedDuration);
                        return ChoiceChip(
                          visualDensity: VisualDensity.compact,
                          label: Text(
                            d,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: isDurSelected ? FontWeight.bold : FontWeight.normal,
                            ),
                          ),
                          selected: isDurSelected,
                          selectedColor: AppTheme.primaryTeal.withValues(alpha: 0.2),
                          labelStyle: TextStyle(
                            color: isDurSelected ? AppTheme.primaryTeal : const Color(0xFF334155),
                          ),
                          onSelected: (val) {
                            vm.setComplaintDuration(complaintKey, isDurSelected ? '' : d);
                          },
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 8),
                  ],
                  () {
                    final normalizedSelected = <String>[];
                    for (final s in selectedOptions) {
                      final norm = ClinicalConstants.normalizeComplaintSubOption(s).toLowerCase().trim();
                      if (norm.isNotEmpty && !normalizedSelected.contains(norm)) {
                        normalizedSelected.add(norm);
                      }
                    }
                    final effectiveOptions = <String>[
                      ...options,
                      // Preserve any legacy saved subtype only on historical records that already contain it
                      for (final s in normalizedSelected)
                        if (!options.any((o) {
                          final normO = ClinicalConstants.normalizeComplaintSubOption(o).toLowerCase().trim();
                          return normO == s || normO.contains(s) || s.contains(normO);
                        }))
                          s,
                    ];
                    if (effectiveOptions.isEmpty) return const SizedBox.shrink();
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Clinical Presentation / Subtypes:',
                          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Color(0xFF64748B)),
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: effectiveOptions.map((opt) {
                            final normOpt = ClinicalConstants.normalizeComplaintSubOption(opt).toLowerCase().trim();
                            final isChecked = normalizedSelected.any((normSel) {
                              return normSel == normOpt ||
                                  normOpt.contains(normSel) ||
                                  normSel.contains(normOpt);
                            });
                            return FilterChip(
                              visualDensity: VisualDensity.compact,
                              label: Text(
                                NepaliLocalizationService.formatBilingualLabel(opt),
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: isChecked ? FontWeight.bold : FontWeight.normal,
                                ),
                              ),
                              selected: isChecked,
                              selectedColor: AppTheme.primaryTeal.withValues(alpha: 0.2),
                              checkmarkColor: AppTheme.primaryTeal,
                              labelStyle: TextStyle(
                                color: isChecked ? AppTheme.primaryTeal : const Color(0xFF334155),
                              ),
                              onSelected: (val) {
                                vm.toggleComplaintOption(complaintKey, opt);
                              },
                            );
                          }).toList(),
                        ),
                        const SizedBox(height: 8),
                      ],
                    );
                  }(),
                  const SizedBox(height: 4),
                  TextField(
                    controller: remarksController,
                    decoration: InputDecoration(
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      labelText: 'Clinical Remarks / टिप्पणी ($title)',
                      hintText: 'Enter clinical remarks, details or severity...',
                      prefixIcon: const Icon(Icons.edit_note_rounded, size: 20),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                        borderSide: const BorderSide(color: Color(0xFFCBD5E1)),
                      ),
                    ),
                    onChanged: (val) {
                      vm.setComplaintRemarks(complaintKey, val);
                    },
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
      ),
    );
  }

  // --- 2. Physical Examination & POP Staging ---
  Widget _buildStation2ExamAndPOP(ClinicalAssessmentState state, ClinicalAssessmentViewModel vm) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Top status card: Uterus Inside & Pelvic Floor Muscle Tone
        Card(
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: const BorderSide(color: Color(0xFFE2E8F0)),
          ),
          child: Padding(
            padding: const EdgeInsets.all(16.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildStationHeader(
                  icon: Icons.health_and_safety_outlined,
                  title: 'Uterus Position & Pelvic Muscle Tone (पाठेघरको स्थिति तथा मांसपेशी तनाव)',
                  dateLabel: 'Exam Date',
                  date: state.examDate ??
                      state.savedVisit?.examDate ??
                      state.visitDate ??
                      widget.patient.intakeDate,
                  stationIndex: 1,
                  titleFontSize: 14,
                ),
                const SizedBox(height: 12),
                const Text('Uterus Inside (पाठेघर भित्रै छ?):', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF475569))),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 10,
                  children: [
                    ChoiceChip(
                      label: const Text('Yes'),
                      selected: state.uterusInside == true,
                      selectedColor: AppTheme.primaryTeal.withValues(alpha: 0.18),
                      labelStyle: TextStyle(
                        color: state.uterusInside == true ? AppTheme.primaryTeal : const Color(0xFF334155),
                        fontWeight: state.uterusInside == true ? FontWeight.bold : FontWeight.normal,
                      ),
                      onSelected: (sel) => vm.updateExam(
                        uterusInside: sel ? true : null,
                        clearUterusInside: !sel,
                      ),
                    ),
                    ChoiceChip(
                      label: const Text('No'),
                      selected: state.uterusInside == false,
                      selectedColor: Colors.red.shade100,
                      labelStyle: TextStyle(
                        color: state.uterusInside == false ? Colors.red.shade900 : const Color(0xFF334155),
                        fontWeight: state.uterusInside == false ? FontWeight.bold : FontWeight.normal,
                      ),
                      onSelected: (sel) => vm.updateExam(
                        uterusInside: sel ? false : null,
                        clearUterusInside: !sel,
                      ),
                    ),
                  ],
                ),
                const Divider(height: 24),
                const Text('Pelvic Floor Muscle (पेल्भिक मांसपेशी तनाव):', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF475569))),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: ['normal', 'weak', 'hypertonic'].map((tone) {
                    final activeTones = (state.pelvicFloorTone ?? '')
                        .toLowerCase()
                        .split(RegExp(r'[,/;+&]+'))
                        .map((s) => s.trim())
                        .where((s) => s.isNotEmpty)
                        .toSet();
                    final isSelected = activeTones.contains(tone);
                    return ChoiceChip(
                      label: Text(NepaliLocalizationService.formatBilingualLabel(tone), style: const TextStyle(fontSize: 12)),
                      selected: isSelected,
                      selectedColor: AppTheme.primaryTeal.withValues(alpha: 0.18),
                      labelStyle: TextStyle(
                        color: isSelected ? AppTheme.primaryTeal : const Color(0xFF334155),
                        fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                      ),
                      onSelected: (sel) {
                        final next = Set<String>.from(activeTones);
                        if (tone == 'normal') {
                          next.clear();
                          if (sel) next.add('normal');
                        } else {
                          next.remove('normal');
                          if (sel) {
                            next.add(tone);
                          } else {
                            next.remove(tone);
                          }
                        }
                        final ordered = ['normal', 'weak', 'hypertonic']
                            .where(next.contains)
                            .join(', ');
                        vm.updateExam(
                          pelvicFloorTone: ordered.isEmpty ? null : ordered,
                          clearPelvicFloorTone: ordered.isEmpty,
                        );
                      },
                    );
                  }).toList(),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),

        // Anatomical Physical Examination: Vulva, Vagina, Cervix, Uterus
        Card(
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: const BorderSide(color: Color(0xFFE2E8F0)),
          ),
          child: Padding(
            padding: const EdgeInsets.all(16.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(Icons.visibility_outlined, color: AppTheme.primaryTeal, size: 20),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Physical Examination (अङ्गगत शारीरिक जाँच — Yellow Form Page 2)',
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14.5, color: Color(0xFF1E293B)),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),

                // 1. Vulva Examination
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    const Expanded(
                      child: Text('1. Vulva Examination (बाह्य अङ्ग / भल्भा):', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5, color: Color(0xFF334155))),
                    ),
                    const SizedBox(width: 8),
                    ChoiceChip(
                      visualDensity: VisualDensity.compact,
                      label: const Text('Normal (सामान्य)', style: TextStyle(fontSize: 11)),
                      selected: _vulvaRemarksController.text.trim().toLowerCase() == 'normal',
                      selectedColor: AppTheme.primaryTeal.withValues(alpha: 0.2),
                      onSelected: (sel) {
                        setState(() {
                          _vulvaRemarksController.text = sel ? 'Normal' : '';
                          vm.updateExam(vulvaRemarks: _vulvaRemarksController.text);
                        });
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                TextField(
                  controller: _vulvaRemarksController,
                  decoration: const InputDecoration(
                    labelText: 'Vulva Remarks (सामान्य नभएमा कैफियत)',
                    hintText: 'Redness, vesicle, ulcer, lesion, atrophic changes...',
                    prefixIcon: Icon(Icons.edit_note_rounded),
                  ),
                  onChanged: (val) {
                    setState(() {});
                    vm.updateExam(vulvaRemarks: val);
                  },
                ),
                const Divider(height: 24),

                // 2. Vagina Examination
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    const Expanded(
                      child: Text('2. Vagina Examination (योनीको अवस्था):', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5, color: Color(0xFF334155))),
                    ),
                    const SizedBox(width: 8),
                    ChoiceChip(
                      visualDensity: VisualDensity.compact,
                      label: const Text('Normal (सामान्य)', style: TextStyle(fontSize: 11)),
                      selected: _vaginaRemarksController.text.trim().toLowerCase() == 'normal',
                      selectedColor: AppTheme.primaryTeal.withValues(alpha: 0.2),
                      onSelected: (sel) {
                        setState(() {
                          _vaginaRemarksController.text = sel ? 'Normal' : '';
                          vm.updateExam(vaginaRemarks: _vaginaRemarksController.text);
                        });
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                TextField(
                  controller: _vaginaRemarksController,
                  decoration: const InputDecoration(
                    labelText: 'Vagina Remarks (सामान्य नभएमा कैफियत)',
                    hintText: 'Discharge, cystocele, rectocele, atrophic mucosa...',
                    prefixIcon: Icon(Icons.edit_note_rounded),
                  ),
                  onChanged: (val) {
                    setState(() {});
                    vm.updateExam(vaginaRemarks: val);
                  },
                ),
                const Divider(height: 24),

                // 3. Cervix Examination
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    const Expanded(
                      child: Text('3. Cervix Appearance (पाठेघरको मुखको अवस्था):', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5, color: Color(0xFF334155))),
                    ),
                    const SizedBox(width: 8),
                    ChoiceChip(
                      visualDensity: VisualDensity.compact,
                      label: const Text('Normal / Smooth (सामान्य)', style: TextStyle(fontSize: 11)),
                      selected: _cervixRemarksController.text.trim().toLowerCase() == 'normal' || _cervixRemarksController.text.trim().toLowerCase() == 'normal / smooth',
                      selectedColor: AppTheme.primaryTeal.withValues(alpha: 0.2),
                      onSelected: (sel) {
                        setState(() {
                          _cervixRemarksController.text = sel ? 'Normal / Smooth' : '';
                          vm.updateExam(cervixRemarks: _cervixRemarksController.text);
                        });
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                TextField(
                  controller: _cervixRemarksController,
                  decoration: const InputDecoration(
                    labelText: 'Cervix Remarks (सामान्य नभएमा कैफियत)',
                    hintText: 'Erosion, polyp, bleeding on touch, hypertrophy...',
                    prefixIcon: Icon(Icons.edit_note_rounded),
                  ),
                  onChanged: (val) {
                    setState(() {});
                    vm.updateExam(cervixRemarks: val);
                  },
                ),
                const Divider(height: 24),

                // 4. Uterus Examination
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    const Expanded(
                      child: Text('4. Uterus Examination (पाठेघरको अवस्था):', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5, color: Color(0xFF334155))),
                    ),
                    const SizedBox(width: 8),
                    ChoiceChip(
                      visualDensity: VisualDensity.compact,
                      label: const Text('Normal (सामान्य)', style: TextStyle(fontSize: 11)),
                      selected: _uterusRemarksController.text.trim().toLowerCase() == 'normal' || _uterusRemarksController.text.trim().toLowerCase() == 'normal size',
                      selectedColor: AppTheme.primaryTeal.withValues(alpha: 0.2),
                      onSelected: (sel) {
                        setState(() {
                          _uterusRemarksController.text = sel ? 'Normal' : '';
                          vm.updateExam(uterusRemarks: _uterusRemarksController.text);
                        });
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                TextField(
                  controller: _uterusRemarksController,
                  decoration: const InputDecoration(
                    labelText: 'Uterus Remarks (पाठेघर सम्बन्धी कैफियत)',
                    hintText: 'Bulky, tender, fibroid, restricted, retroverted...',
                    prefixIcon: Icon(Icons.edit_note_rounded),
                  ),
                  onChanged: (val) {
                    setState(() {});
                    vm.updateExam(uterusRemarks: val);
                  },
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 20),

        // POP STAGING BOX
        Card(
          color: AppTheme.primaryLight.withValues(alpha: 0.3),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: const BorderSide(color: AppTheme.primaryTeal),
          ),
          child: Padding(
            padding: const EdgeInsets.all(16.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    const Text(
                      'POP STAGING (Pelvic Organ Prolapse)',
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: AppTheme.primaryDark),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: state.highestPopStage != null
                            ? AppTheme.primaryTeal
                            : const Color(0xFF64748B),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        state.highestPopStage != null
                            ? 'Highest POP: Stage ${state.highestPopStage}'
                            : 'Highest POP: Not Recorded',
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 12),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),

                // Anterior Wall (Stage 0 - 3)
                _buildPopStageSelector(
                  title: 'POP Anterior Wall (अगाडिको भित्ता):',
                  maxStage: 3,
                  currentStage: state.popAnteriorStage,
                  onSelect: (stg) => vm.setPopStages(anterior: stg, clearAnterior: stg == null),
                ),
                const SizedBox(height: 10),

                // Middle Part (Stage 0 - 4)
                _buildPopStageSelector(
                  title: 'POP Middle Part (बीचको भाग - Uterine):',
                  maxStage: 4,
                  currentStage: state.popMiddleStage,
                  onSelect: (stg) => vm.setPopStages(middle: stg, clearMiddle: stg == null),
                ),
                const SizedBox(height: 10),

                // Posterior Wall (Stage 0 - 3)
                _buildPopStageSelector(
                  title: 'POP Posterior Wall (पछाडिको भित्ता):',
                  maxStage: 3,
                  currentStage: state.popPosteriorStage,
                  onSelect: (stg) => vm.setPopStages(posterior: stg, clearPosterior: stg == null),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildPopStageSelector({
    required String title,
    required int maxStage,
    required int? currentStage,
    required ValueChanged<int?> onSelect,
  }) {
    final effectiveMax = (currentStage != null && currentStage > maxStage) ? currentStage : maxStage;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
        const SizedBox(height: 4),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: List.generate(effectiveMax + 1, (index) {
            final isSelected = currentStage == index;
            return ChoiceChip(
              visualDensity: VisualDensity.compact,
              label: Text('Stage $index', style: const TextStyle(fontSize: 11)),
              selected: isSelected,
              selectedColor: AppTheme.primaryTeal.withValues(alpha: 0.2),
              labelStyle: TextStyle(
                color: isSelected ? AppTheme.primaryTeal : const Color(0xFF334155),
                fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
              ),
              onSelected: (sel) => onSelect(sel ? index : null),
            );
          }),
        ),
      ],
    );
  }

  // --- 3. Lab Tests & Numeric Vitals (Live Validation) ---
  Widget _buildStation3VitalsAndLab(ClinicalAssessmentState state, ClinicalAssessmentViewModel vm) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isMobile = constraints.maxWidth < 560;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Card(
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: const BorderSide(color: Color(0xFFE2E8F0)),
              ),
              child: Padding(
                padding: const EdgeInsets.all(16.0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildStationHeader(
                      icon: Icons.biotech_outlined,
                      title: 'Rapid Point-of-Care Tests (प्रयोगशाला जाँच)',
                      dateLabel: 'Lab Test Date',
                      date: state.labTestDate ??
                          state.savedVisit?.labTestDate ??
                          state.visitDate ??
                          widget.patient.intakeDate,
                      stationIndex: 2,
                      titleFontSize: 15,
                    ),
                    const SizedBox(height: 12),
                    const Text('Urine Test (पिसाब जाँच):', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 6),
                    Builder(
                      builder: (context) {
                        final currentUrine = (state.urineTest ?? '').trim().toLowerCase();
                        final isNormal = currentUrine == 'normal' || currentUrine == 'neg' || currentUrine == 'negative';
                        final isPos = !isNormal &&
                            currentUrine.isNotEmpty &&
                            (currentUrine.contains('pos') ||
                                currentUrine.contains('+') ||
                                currentUrine.contains('protein') ||
                                currentUrine.contains('glucose') ||
                                currentUrine.contains('blood') ||
                                currentUrine.contains('leuk') ||
                                currentUrine.contains('nitrite') ||
                                currentUrine.contains('abnormal'));
                        final isOtherUrine = currentUrine.isNotEmpty && !isNormal && !isPos;

                        return Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            ChoiceChip(
                              label: const Text('Normal (सामान्य)'),
                              selected: isNormal,
                              selectedColor: AppTheme.primaryTeal.withValues(alpha: 0.2),
                              labelStyle: TextStyle(
                                color: isNormal ? AppTheme.primaryTeal : const Color(0xFF334155),
                                fontWeight: isNormal ? FontWeight.bold : FontWeight.normal,
                                fontSize: 11.5,
                              ),
                              onSelected: (sel) => vm.setVitals(
                                urineTest: sel ? 'normal' : null,
                                clearUrineTest: !sel,
                              ),
                            ),
                            ChoiceChip(
                              label: Text(
                                isPos && currentUrine != 'pos' && currentUrine != 'positive'
                                    ? 'Positive: ${state.urineTest!.trim()}'
                                    : 'Positive (पोजिटिभ)',
                              ),
                              selected: isPos,
                              selectedColor: Colors.purple.shade100,
                              labelStyle: TextStyle(
                                color: isPos ? Colors.purple.shade900 : const Color(0xFF334155),
                                fontWeight: isPos ? FontWeight.bold : FontWeight.normal,
                                fontSize: 11.5,
                              ),
                              onSelected: (sel) => vm.setVitals(
                                urineTest: sel ? 'pos' : null,
                                clearUrineTest: !sel,
                              ),
                            ),
                            if (isOtherUrine)
                              InputChip(
                                label: Text(state.urineTest!.trim(), style: const TextStyle(fontSize: 11.5)),
                                selected: true,
                                onDeleted: () => vm.setVitals(urineTest: null, clearUrineTest: true),
                              ),
                          ],
                        );
                      },
                    ),
                    const Divider(height: 24),
                    const Text('Pregnancy Test (UPT) (गर्भावस्था जाँच):', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        {'val': 'neg', 'label': 'Negative (नेगेटिभ)'},
                        {'val': 'pos', 'label': 'Positive (पोजिटिभ)'},
                        {'val': 'not_done', 'label': 'Not Done (जाँच नगरिएको)'},
                      ].map((item) {
                        final rawPreg = (state.pregnancyTest ?? '').toLowerCase().trim();
                        final isSelected = rawPreg.isNotEmpty &&
                            (rawPreg == item['val'] ||
                                (item['val'] == 'neg' && (rawPreg == 'negative' || rawPreg.startsWith('neg'))) ||
                                (item['val'] == 'pos' && (rawPreg == 'positive' || rawPreg.startsWith('pos'))) ||
                                (item['val'] == 'not_done' && (rawPreg == 'not_done' || rawPreg.contains('not done') || rawPreg == 'n/a')));
                        return ChoiceChip(
                          label: Text(item['label']!),
                          selected: isSelected,
                          selectedColor: AppTheme.primaryTeal.withValues(alpha: 0.2),
                          labelStyle: TextStyle(
                            color: isSelected ? AppTheme.primaryTeal : const Color(0xFF334155),
                            fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                            fontSize: 11.5,
                          ),
                          onSelected: (sel) => vm.setVitals(
                            pregnancyTest: sel ? item['val'] : null,
                            clearPregnancyTest: !sel,
                          ),
                        );
                      }).toList(),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 20),

            const Text('Numeric Vital Signs (महत्वपूर्ण शारीरिक सूचकहरू)', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            const SizedBox(height: 4),
            const Text('Real-time validation checks for typos and abnormal health thresholds:', style: TextStyle(fontSize: 12, color: Colors.grey)),
            const SizedBox(height: 12),

            // Blood Pressure (Systolic / Diastolic)
            if (isMobile) ...[
              TextField(
                controller: _systolicController,
                keyboardType: TextInputType.number,
                textInputAction: TextInputAction.next,
                decoration: InputDecoration(
                  labelText: 'Systolic BP (सिस्टोलिक)',
                  hintText: '—',
                  suffixText: 'mmHg',
                  prefixIcon: _getValidationIcon(state.systolicValidation, hasValue: state.systolicBp != null),
                ),
                onChanged: (val) => vm.setVitals(
                  systolic: int.tryParse(val.trim()),
                  clearSystolic: val.trim().isEmpty,
                ),
              ),
              _buildValidationMessage(state.systolicValidation),
              const SizedBox(height: 12),
              TextField(
                controller: _diastolicController,
                keyboardType: TextInputType.number,
                textInputAction: TextInputAction.next,
                decoration: InputDecoration(
                  labelText: 'Diastolic BP (डायस्टोलिक)',
                  hintText: '—',
                  suffixText: 'mmHg',
                  prefixIcon: _getValidationIcon(state.diastolicValidation, hasValue: state.diastolicBp != null),
                ),
                onChanged: (val) => vm.setVitals(
                  diastolic: int.tryParse(val.trim()),
                  clearDiastolic: val.trim().isEmpty,
                ),
              ),
              _buildValidationMessage(state.diastolicValidation),
            ] else ...[
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _systolicController,
                      keyboardType: TextInputType.number,
                      textInputAction: TextInputAction.next,
                      decoration: InputDecoration(
                        labelText: 'Systolic BP (सिस्टोलिक)',
                        hintText: '—',
                        suffixText: 'mmHg',
                        prefixIcon: _getValidationIcon(state.systolicValidation, hasValue: state.systolicBp != null),
                      ),
                      onChanged: (val) => vm.setVitals(
                        systolic: int.tryParse(val.trim()),
                        clearSystolic: val.trim().isEmpty,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: _diastolicController,
                      keyboardType: TextInputType.number,
                      textInputAction: TextInputAction.next,
                      decoration: InputDecoration(
                        labelText: 'Diastolic BP (डायस्टोलिक)',
                        hintText: '—',
                        suffixText: 'mmHg',
                        prefixIcon: _getValidationIcon(state.diastolicValidation, hasValue: state.diastolicBp != null),
                      ),
                      onChanged: (val) => vm.setVitals(
                        diastolic: int.tryParse(val.trim()),
                        clearDiastolic: val.trim().isEmpty,
                      ),
                    ),
                  ),
                ],
              ),
              _buildValidationMessage(state.systolicValidation),
              _buildValidationMessage(state.diastolicValidation),
            ],
            const SizedBox(height: 12),

            // Pulse and Oxygen Saturation
            if (isMobile) ...[
              TextField(
                controller: _pulseController,
                keyboardType: TextInputType.number,
                textInputAction: TextInputAction.next,
                decoration: InputDecoration(
                  labelText: 'Pulse (नाडी गति)',
                  hintText: '—',
                  suffixText: 'bpm',
                  prefixIcon: _getValidationIcon(state.pulseValidation, hasValue: state.pulse != null),
                ),
                onChanged: (val) => vm.setVitals(
                  pulse: int.tryParse(val.trim()),
                  clearPulse: val.trim().isEmpty,
                ),
              ),
              _buildValidationMessage(state.pulseValidation),
              const SizedBox(height: 12),
              TextField(
                controller: _spo2Controller,
                keyboardType: TextInputType.number,
                textInputAction: TextInputAction.next,
                decoration: InputDecoration(
                  labelText: 'SpO2 (अक्सिजन)',
                  hintText: '—',
                  suffixText: '%',
                  prefixIcon: _getValidationIcon(state.spo2Validation, hasValue: state.spo2 != null),
                ),
                onChanged: (val) => vm.setVitals(
                  spo2: int.tryParse(val.trim()),
                  clearSpo2: val.trim().isEmpty,
                ),
              ),
              _buildValidationMessage(state.spo2Validation),
            ] else ...[
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _pulseController,
                      keyboardType: TextInputType.number,
                      textInputAction: TextInputAction.next,
                      decoration: InputDecoration(
                        labelText: 'Pulse (नाडी गति)',
                        hintText: '—',
                        suffixText: 'bpm',
                        prefixIcon: _getValidationIcon(state.pulseValidation, hasValue: state.pulse != null),
                      ),
                      onChanged: (val) => vm.setVitals(
                        pulse: int.tryParse(val.trim()),
                        clearPulse: val.trim().isEmpty,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: _spo2Controller,
                      keyboardType: TextInputType.number,
                      textInputAction: TextInputAction.next,
                      decoration: InputDecoration(
                        labelText: 'SpO2 (अक्सिजन)',
                        hintText: '—',
                        suffixText: '%',
                        prefixIcon: _getValidationIcon(state.spo2Validation, hasValue: state.spo2 != null),
                      ),
                      onChanged: (val) => vm.setVitals(
                        spo2: int.tryParse(val.trim()),
                        clearSpo2: val.trim().isEmpty,
                      ),
                    ),
                  ),
                ],
              ),
              _buildValidationMessage(state.pulseValidation),
              _buildValidationMessage(state.spo2Validation),
            ],
            const SizedBox(height: 12),

            // Blood Glucose
            TextField(
              controller: _glucoseController,
              keyboardType: TextInputType.number,
              textInputAction: TextInputAction.next,
              decoration: InputDecoration(
                labelText: 'Blood Glucose (रक्त ग्लुकोज)',
                hintText: '—',
                suffixText: 'mg/dL',
                prefixIcon: _getValidationIcon(state.glucoseValidation, hasValue: state.glucose != null),
              ),
              onChanged: (val) => vm.setVitals(
                glucose: int.tryParse(val.trim()),
                clearGlucose: val.trim().isEmpty,
              ),
            ),
            _buildValidationMessage(state.glucoseValidation),
            const SizedBox(height: 16),

            // ECG Examination (Yellow Form Station 3)
            Card(
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: const BorderSide(color: Color(0xFFCBD5E1)),
              ),
              child: Padding(
                padding: const EdgeInsets.all(16.0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.monitor_heart_outlined, color: AppTheme.primaryTeal, size: 20),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'ECG Examination (ईसीजी जाँच)',
                            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: Color(0xFF1E293B)),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Record resting 12-lead ECG findings if indicated:',
                      style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        {'val': 'Normal Sinus', 'label': 'Normal Sinus (सामान्य)'},
                        {'val': 'Abnormal', 'label': 'Abnormal (असामान्य)'},
                        {'val': 'Not Done', 'label': 'Not Done (जाँच नगरिएको)'},
                      ].map((item) {
                        final tag = item['val']!;
                        final ecgLower = _ecgController.text.trim().toLowerCase();
                        final isAbnormal = ecgLower.contains('abnormal');
                        final isNotDone = ecgLower.contains('not done') || ecgLower == 'not_done';
                        final isSelected =
                            (tag == 'Normal Sinus' && !isAbnormal && !isNotDone && (ecgLower == 'normal sinus' || ecgLower.contains('normal') || ecgLower.contains('sinus'))) ||
                            (tag == 'Abnormal' && isAbnormal) ||
                            (tag == 'Not Done' && isNotDone);
                        return ChoiceChip(
                          label: Text(item['label']!, style: const TextStyle(fontSize: 11.5)),
                          selected: isSelected,
                          selectedColor: AppTheme.primaryTeal.withValues(alpha: 0.2),
                          labelStyle: TextStyle(
                            color: isSelected ? AppTheme.primaryTeal : const Color(0xFF334155),
                            fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                          ),
                          onSelected: (sel) {
                            setState(() {
                              if (sel) {
                                _ecgController.text = tag;
                              } else {
                                _ecgController.clear();
                              }
                              final trimmed = _ecgController.text.trim();
                              vm.setVitals(
                                ecgNotes: trimmed.isNotEmpty ? trimmed : null,
                                clearEcgNotes: trimmed.isEmpty,
                              );
                            });
                          },
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _ecgController,
                      textInputAction: TextInputAction.done,
                      decoration: InputDecoration(
                        labelText: 'ECG Findings / Notes (ईसीजी विवरण / कैफियत)',
                        hintText: _ecgController.text.toLowerCase().contains('normal sinus')
                            ? 'Rate 76 bpm, regular rhythm, normal axis...'
                            : _ecgController.text.toLowerCase().contains('abnormal')
                                ? 'ST depression, T-wave inversion, arrhythmia...'
                                : _ecgController.text.toLowerCase().contains('not done')
                                    ? 'Reason not done or additional notes...'
                                    : 'Select status above, then add details...',
                        prefixIcon: const Icon(Icons.edit_note_rounded),
                      ),
                      onChanged: (val) {
                        final trimmed = val.trim();
                        vm.setVitals(
                          ecgNotes: trimmed.isNotEmpty ? trimmed : null,
                          clearEcgNotes: trimmed.isEmpty,
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _getValidationIcon(ValidationResult result, {bool hasValue = true}) {
    if (result.isError) return const Icon(Icons.cancel, color: AppTheme.dangerRose);
    if (result.isWarning) return const Icon(Icons.warning, color: AppTheme.warningAmber);
    if (!hasValue) return const Icon(Icons.radio_button_unchecked, color: Color(0xFF94A3B8), size: 20);
    return const Icon(Icons.check_circle, color: AppTheme.successGreen);
  }

  Widget _buildValidationMessage(ValidationResult result) {
    if (result.isNormal || result.messageEn == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 4.0, left: 4.0),
      child: Text(
        '${result.messageEn!} (${result.messageNe ?? ""})',
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: result.isError ? AppTheme.dangerRose : AppTheme.warningAmber,
        ),
      ),
    );
  }

  // --- 4. Diagnoses (Dynamic Camp Master Data & Standard Options) ---
  Widget _buildStation4Diagnoses(ClinicalAssessmentState state, ClinicalAssessmentViewModel vm) {
    final lookupState = ref.watch(masterLookupProvider);
    final diagnosesList = lookupState.activeDiagnoses.isNotEmpty
        ? lookupState.activeDiagnoses.map((d) => d.labelEn).toList()
        : ClinicalConstants.defaultDiagnoses;


    String getDiagnosisDisplayLabel(String diag) {
      final masterItem = lookupState.activeDiagnoses.cast<LookupItemModel?>().firstWhere(
        (d) => d != null && d.labelEn.toLowerCase() == diag.toLowerCase(),
        orElse: () => null,
      );
      final labelNe = (masterItem != null && masterItem.labelNe.isNotEmpty && masterItem.labelNe.toLowerCase() != masterItem.labelEn.toLowerCase())
          ? masterItem.labelNe
          : NepaliLocalizationService.translate(diag);
      return (labelNe.isNotEmpty && labelNe.toLowerCase() != diag.toLowerCase())
          ? '$labelNe ($diag)'
          : diag;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildStationHeader(
          icon: Icons.assignment_outlined,
          title: 'Clinical Diagnoses (${state.selectedDiagnoses.length} selected)',
          dateLabel: 'Conclusion Date',
          date: state.conclusionDate ??
              state.savedVisit?.conclusionDate ??
              state.visitDate ??
              widget.patient.intakeDate,
          stationIndex: 3,
          titleFontSize: 16,
        ),
        const SizedBox(height: 10),
        // Highest POP Stage (Station 4 Top Line on Yellow Form)
        Card(
          color: AppTheme.primaryLight.withValues(alpha: 0.25),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: const BorderSide(color: AppTheme.primaryTeal),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.stars_rounded, color: AppTheme.primaryTeal, size: 20),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Highest POP Stage (अधिकतम स्टेज): ${state.highestPopStage != null ? "Stage ${state.highestPopStage}" : "Not Recorded"}',
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: AppTheme.primaryDark),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: List.generate(5, (stg) {
                    final isSel = state.highestPopStage == stg;
                    return ChoiceChip(
                      visualDensity: VisualDensity.compact,
                      label: Text('Stage $stg', style: const TextStyle(fontSize: 11)),
                      selected: isSel,
                      selectedColor: AppTheme.primaryTeal,
                      labelStyle: TextStyle(
                        color: isSel ? Colors.white : const Color(0xFF334155),
                        fontWeight: isSel ? FontWeight.bold : FontWeight.normal,
                      ),
                      onSelected: (sel) => vm.setPopStages(
                        highest: sel ? stg : null,
                        clearHighest: !sel,
                      ),
                    );
                  }),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        const Text('Select all confirmed conditions from the Yellow Form standard list:', style: TextStyle(fontSize: 12, color: Colors.grey)),
        const SizedBox(height: 12),

        () {
          final allDiagnoses = List<String>.from(diagnosesList);
          final lowerSet = allDiagnoses.map((d) => d.trim().toLowerCase()).toSet();
          for (final sel in state.selectedDiagnoses) {
            final clean = sel.trim();
            if (clean.isNotEmpty && lowerSet.add(clean.toLowerCase())) {
              allDiagnoses.add(clean);
            }
          }
          return Wrap(
            spacing: 8,
            runSpacing: 6,
            children: allDiagnoses.map((diag) {
              final isSelected = state.selectedDiagnoses.any((d) => d.toLowerCase().trim() == diag.toLowerCase().trim());
              return FilterChip(
                label: Text(
                  getDiagnosisDisplayLabel(diag),
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                  ),
                ),
                selected: isSelected,
                selectedColor: AppTheme.primaryLight,
                checkmarkColor: AppTheme.primaryTeal,
                onSelected: (_) => vm.toggleDiagnosis(diag),
              );
            }).toList(),
          );
        }(),
      ],
    );
  }

  // --- 5. Treatment & Prescriptions ---
  Widget _buildStation5Treatment(ClinicalAssessmentState state, ClinicalAssessmentViewModel vm) {
    final lookupState = ref.watch(masterLookupProvider);
    final medicinesList = lookupState.activeMedicines.isNotEmpty
        ? lookupState.activeMedicines.map((m) => m.labelEn).toList()
        : ClinicalConstants.defaultMedications;
    final Set<String> hospitalsSet = {};
    if (lookupState.activeReferralHospitals.isNotEmpty) {
      for (final h in lookupState.activeReferralHospitals) {
        if (h.labelEn.trim().isNotEmpty) hospitalsSet.add(h.labelEn.trim());
      }
    } else {
      for (final h in ClinicalConstants.referralHospitals) {
        if (h.trim().isNotEmpty) hospitalsSet.add(h.trim());
      }
    }
    if (state.surgicalReferral != null && state.surgicalReferral!.trim().isNotEmpty) {
      hospitalsSet.add(state.surgicalReferral!.trim());
    }
    final hospitalsList = hospitalsSet.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildStationHeader(
          icon: Icons.psychology_outlined,
          title: 'Specialized Counseling (परामर्श)',
          dateLabel: 'Treatment Date',
          date: state.treatmentDate ??
              state.savedVisit?.treatmentDate ??
              state.visitDate ??
              widget.patient.intakeDate,
          stationIndex: 4,
          titleFontSize: 15,
        ),
        const SizedBox(height: 8),
        () {
          final counselingOptions = <String>[
            'weak pelvic floor',
            'POP',
            'stress incontinence',
            'urge incontinence',
            'abdominal pain',
          ];
          final lowerSet = counselingOptions.map((c) => c.toLowerCase()).toSet();
          for (final sel in state.selectedCounseling) {
            final clean = sel.trim();
            if (clean.isNotEmpty && lowerSet.add(clean.toLowerCase())) {
              counselingOptions.add(clean);
            }
          }
          return Wrap(
            spacing: 6,
            runSpacing: 6,
            children: counselingOptions.map((c) {
              final isSelected = state.selectedCounseling.any((x) => x.trim().toLowerCase() == c.toLowerCase());
              return FilterChip(
                visualDensity: VisualDensity.compact,
                label: Text(c, style: const TextStyle(fontSize: 11)),
                selected: isSelected,
                onSelected: (_) => vm.toggleCounseling(c),
              );
            }).toList(),
          );
        }(),
        const SizedBox(height: 18),

        const Text('Ring Pessary Fitting (रिङ पेसरी)', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        LayoutBuilder(
          builder: (context, constraints) {
            final isMobile = constraints.maxWidth < 500;
            final pessaryOptions = <String>['ring', 'ring with support', 'ring with knob'];
            final rawPessary = state.pessaryType?.trim();
            String? selectedPessaryType;
            if (rawPessary != null && rawPessary.isNotEmpty) {
              final matched = pessaryOptions.where((o) => o.toLowerCase() == rawPessary.toLowerCase()).firstOrNull;
              if (matched != null) {
                selectedPessaryType = matched;
              } else {
                pessaryOptions.add(rawPessary);
                selectedPessaryType = rawPessary;
              }
            }
            final pessaryDropdown = DropdownButtonFormField<String?>(
              key: ValueKey('pessary_type_$selectedPessaryType'),
              isExpanded: true,
              initialValue: selectedPessaryType,
              decoration: const InputDecoration(labelText: 'Pessary Type'),
              items: [
                if (selectedPessaryType != null)
                  const DropdownMenuItem<String?>(
                    value: null,
                    child: Text(
                      'None / Clear (खाली राख्नुहोस्)',
                      style: TextStyle(fontSize: 12, color: Color(0xFF64748B), fontStyle: FontStyle.italic),
                    ),
                  ),
                ...pessaryOptions.map((t) {
                  return DropdownMenuItem<String?>(value: t, child: Text(t, style: const TextStyle(fontSize: 12)));
                }),
              ],
              onChanged: (val) => vm.setPessary(type: val, clearType: val == null),
            );
            final pessarySizeField = TextField(
              controller: _pessarySizeController,
              decoration: const InputDecoration(labelText: 'Size (साइज mm)'),
              onChanged: (val) => vm.setPessary(
                size: val.trim().isEmpty ? null : val,
                clearSize: val.trim().isEmpty,
              ),
            );
            if (isMobile) {
              return Column(
                children: [
                  pessaryDropdown,
                  const SizedBox(height: 12),
                  pessarySizeField,
                ],
              );
            }
            return Row(
              children: [
                Expanded(flex: 3, child: pessaryDropdown),
                const SizedBox(width: 12),
                Expanded(flex: 2, child: pessarySizeField),
              ],
            );
          },
        ),
        const SizedBox(height: 18),

        const Text('Referral for Surgery (शल्यक्रिया सिफारिस)', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        Builder(
          builder: (context) {
            final selectedReferral = (state.surgicalReferral != null &&
                    hospitalsList.contains(state.surgicalReferral!.trim()))
                ? state.surgicalReferral!.trim()
                : null;
            return DropdownButtonFormField<String?>(
              key: ValueKey('surgical_referral_$selectedReferral'),
              isExpanded: true,
              initialValue: selectedReferral,
              decoration: InputDecoration(
                labelText: 'Surgical Referral Hospital (शल्यक्रिया सिफारिस अस्पताल)',
                hintText: hospitalsList.isEmpty ? 'No partner hospitals configured' : 'Select referral hospital',
              ),
              items: [
                if (selectedReferral != null)
                  const DropdownMenuItem<String?>(
                    value: null,
                    child: Text(
                      'None / Clear Referral (कुनै सिफारिस छैन)',
                      style: TextStyle(color: Color(0xFF64748B), fontStyle: FontStyle.italic),
                    ),
                  ),
                ...hospitalsList.map((h) {
                  return DropdownMenuItem<String?>(value: h, child: Text(h));
                }),
              ],
              onChanged: hospitalsList.isEmpty ? null : (val) => vm.setSurgicalReferral(val),
            );
          },
        ),
        const SizedBox(height: 18),

        const Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Text(
                'Medications Prescribed (औषधि वितरण)',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),

        () {
          String getMedicationDisplayLabel(String med) {
            final masterItem = lookupState.activeMedicines.cast<LookupItemModel?>().firstWhere(
              (m) => m != null && m.labelEn.toLowerCase() == med.toLowerCase(),
              orElse: () => null,
            );
            final labelNe = (masterItem != null && masterItem.labelNe.isNotEmpty && masterItem.labelNe.toLowerCase() != masterItem.labelEn.toLowerCase())
                ? masterItem.labelNe
                : '';
            return labelNe.isNotEmpty ? '$med ($labelNe)' : med;
          }

          final allMedicines = List<String>.from(medicinesList);
          final lowerMeds = allMedicines.map((m) => m.trim().toLowerCase()).toSet();
          for (final sel in state.selectedMedications) {
            final clean = sel.trim();
            if (clean.isNotEmpty && lowerMeds.add(clean.toLowerCase())) {
              allMedicines.add(clean);
            }
          }

          return Wrap(
            spacing: 6,
            runSpacing: 6,
            children: allMedicines.map((m) {
              final isSelected = state.selectedMedications.any((x) => x.toLowerCase().trim() == m.toLowerCase().trim());
              return FilterChip(
                visualDensity: VisualDensity.compact,
                label: Text(getMedicationDisplayLabel(m), style: const TextStyle(fontSize: 11)),
                selected: isSelected,
                onSelected: (_) => vm.toggleMedication(m),
              );
            }).toList(),
          );
        }(),
        const SizedBox(height: 8),
        TextField(
          controller: _customMedController,
          decoration: const InputDecoration(labelText: 'Other Medicines (अन्य औषधिहरू)'),
          onChanged: (val) => vm.setCustomMedication(val),
        ),
      ],
    );
  }

  // --- 6. Outtake & Follow-up ---
  Widget _buildStation6Outtake(ClinicalAssessmentState state, ClinicalAssessmentViewModel vm) {
    final lookupState = ref.watch(masterLookupProvider);
    final seenPartnerLower = <String>{};
    final partnerHospitals = <String>[];
    for (final h in lookupState.activeReferralHospitals) {
      final label = h.labelEn.trim();
      final lower = label.toLowerCase();
      if (label.isEmpty ||
          lower == 'health post' ||
          lower == 'gynaesupport nurse' ||
          lower == 'other' ||
          lower.contains('scheer') ||
          lower.contains('model')) {
        continue;
      }
      if (seenPartnerLower.add(lower)) {
        partnerHospitals.add(label);
      }
    }

    final currentDest = state.followUpDestination?.trim();
    final cleanDestLower =
        ClinicalConstants.stripParentheses(currentDest ?? '').trim().toLowerCase();
    final bool isNoFollowUpLiteral = cleanDestLower.isEmpty ||
        cleanDestLower == 'none' ||
        cleanDestLower == 'n/a' ||
        cleanDestLower == 'nil' ||
        cleanDestLower.contains('no follow');
    final bool isHealthPost =
        cleanDestLower == 'health post' || cleanDestLower == 'local health post';
    final bool isGynaeNurse =
        cleanDestLower == 'gynaesupport nurse' || cleanDestLower == 'gynaesupport';
    final String? matchedPartner = isNoFollowUpLiteral || isHealthPost || isGynaeNurse
        ? null
        : partnerHospitals
            .where((h) =>
                h.toLowerCase() == (currentDest ?? '').toLowerCase() ||
                h.toLowerCase() == cleanDestLower)
            .firstOrNull;
    final bool isKnownHospital = matchedPartner != null;
    final bool isCustom = !isNoFollowUpLiteral &&
        !isHealthPost &&
        !isGynaeNurse &&
        !isKnownHospital;

    final String? dropdownValue = (isHealthPost || isGynaeNurse || isNoFollowUpLiteral)
        ? null
        : (isKnownHospital ? matchedPartner : (isCustom ? 'Other' : null));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildStationHeader(
          icon: Icons.event_available_outlined,
          title: 'Follow-Up Plan (पुनः जाँच योजना)',
          dateLabel: 'Outtake Date',
          date: state.outtakeDate ??
              state.savedVisit?.outtakeDate ??
              state.visitDate ??
              widget.patient.intakeDate,
          stationIndex: 5,
          titleFontSize: 16,
        ),
        const SizedBox(height: 12),
        Card(
          child: RadioGroup<bool>(
            groupValue: state.followUpNeeded,
            onChanged: (val) {
              if (val != null) {
                final defaultDest = partnerHospitals.isNotEmpty ? partnerHospitals.first : 'Health Post';
                final keepCurrent = val && !isNoFollowUpLiteral && currentDest != null && currentDest.isNotEmpty;
                final effectiveDest = val ? (keepCurrent ? currentDest : defaultDest) : null;
                vm.setOuttake(followUpNeeded: val, destination: effectiveDest, clearDestination: !val);
              }
            },
            child: Column(
              children: [
                const RadioListTile<bool>(
                  title: Text('Follow-up Needed (थप जाँच आवश्यक)'),
                  value: true,
                ),
                if (state.followUpNeeded) ...[
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 8.0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Primary Follow-Up Care Destination (प्रमुख अनुगमन गन्तव्य — Yellow Form):',
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF475569)),
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 8,
                          children: [
                            ChoiceChip(
                              avatar: const Icon(Icons.local_hospital_rounded, size: 15),
                              label: const Text('Health Post (स्वास्थ्य चौकी)'),
                              selected: isHealthPost,
                              selectedColor: AppTheme.primaryTeal.withValues(alpha: 0.2),
                              labelStyle: TextStyle(
                                color: isHealthPost ? AppTheme.primaryTeal : const Color(0xFF334155),
                                fontWeight: isHealthPost ? FontWeight.bold : FontWeight.normal,
                              ),
                              onSelected: (sel) {
                                if (sel) {
                                  _customFollowUpHospitalController.clear();
                                  vm.setOuttake(destination: 'Health Post');
                                }
                              },
                            ),
                            ChoiceChip(
                              avatar: const Icon(Icons.support_agent_rounded, size: 15),
                              label: const Text('GynaeSupport Nurse (गाइने नर्स)'),
                              selected: isGynaeNurse,
                              selectedColor: AppTheme.primaryTeal.withValues(alpha: 0.2),
                              labelStyle: TextStyle(
                                color: isGynaeNurse ? AppTheme.primaryTeal : const Color(0xFF334155),
                                fontWeight: isGynaeNurse ? FontWeight.bold : FontWeight.normal,
                              ),
                              onSelected: (sel) {
                                if (sel) {
                                  _customFollowUpHospitalController.clear();
                                  vm.setOuttake(destination: 'GynaeSupport Nurse');
                                }
                              },
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        const Text(
                          'Or Select Referral Hospital / Center (वा रिफरल अस्पताल):',
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF475569)),
                        ),
                        const SizedBox(height: 6),
                        DropdownButtonFormField<String?>(
                          key: ValueKey('followup_dest_$dropdownValue'),
                          isExpanded: true,
                          initialValue: dropdownValue,
                          hint: const Text('Select referral hospital (optional)'),
                          decoration: const InputDecoration(
                            labelText: 'Follow-up Destination / Hospital (पुनः जाँच गराउने अस्पताल)',
                          ),
                          items: [
                            if (partnerHospitals.isNotEmpty) ...[
                              for (final h in partnerHospitals)
                                DropdownMenuItem<String?>(
                                  value: h,
                                  child: Text('Hospital: $h (अस्पताल)'),
                                ),
                            ],
                            const DropdownMenuItem<String?>(
                              value: 'Other',
                              child: Text('Other / Custom Hospital (अन्य / म्यानुअल अस्पताल)'),
                            ),
                          ],
                          onChanged: (val) {
                            if (val == null) return;
                            if (val == 'Other') {
                              final manual = _customFollowUpHospitalController.text.trim();
                              vm.setOuttake(destination: manual.isNotEmpty ? manual : 'Other');
                            } else {
                              _customFollowUpHospitalController.clear();
                              vm.setOuttake(destination: val);
                            }
                          },
                        ),
                        if (dropdownValue == 'Other' || isCustom) ...[
                          const SizedBox(height: 12),
                          TextField(
                            controller: _customFollowUpHospitalController,
                            decoration: const InputDecoration(
                              labelText: 'Manual Hospital / Center Name (अस्पताल वा संस्थाको नाम)',
                              hintText: 'Enter name of hospital, clinic, or health post...',
                              prefixIcon: Icon(Icons.local_hospital_outlined),
                            ),
                            onChanged: (val) {
                              vm.setOuttake(destination: val.trim().isNotEmpty ? val.trim() : 'Other');
                            },
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
                const Divider(height: 1),
                const RadioListTile<bool>(
                  title: Text('No Follow-up Needed (थप जाँच आवश्यक छैन)'),
                  value: false,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 20),

        const Text('Clinical Notes / Referral Summary (अन्तिम टिप्पणी)', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        TextField(
          controller: _outtakeNotesController,
          maxLines: 4,
          decoration: const InputDecoration(
            hintText: 'Enter clinical impressions, patient instructions, or surgical notes...',
          ),
          onChanged: (val) => vm.setOuttake(notes: val),
        ),
        Builder(
          builder: (context) {
            final campState = ref.watch(campStateProvider);
            CampModel? pCamp;
            try {
              pCamp = campState.camps.firstWhere((c) => c.id == widget.patient.campId);
            } catch (_) {}
            if (!(pCamp?.showDoctorOnForms ?? false)) {
              return const SizedBox.shrink();
            }
            final doctors = pCamp?.doctorNames.isNotEmpty == true
                ? pCamp!.doctorNames
                : (pCamp?.doctorName.isNotEmpty == true ? [pCamp!.doctorName] : <String>[]);
            final nonRosterDoctors = state.attendingDoctorNames
                .where((d) => !doctors.any((rd) => DoctorProfile.namesMatch(d, rd)))
                .toList();

            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 20),
                const Text('Attending / Examining Doctor(s) (जाँच गर्ने चिकित्सकहरू)', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                if (doctors.isEmpty && nonRosterDoctors.isEmpty)
                  const Text(
                    'No doctors assigned to this camp in camp settings.',
                    style: TextStyle(fontSize: 12, fontStyle: FontStyle.italic, color: Colors.blueGrey),
                  )
                else
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      ...doctors.map((doc) {
                        final isSelected = state.attendingDoctorNames.any((d) =>
                            d.trim().toLowerCase() == doc.trim().toLowerCase() ||
                            DoctorProfile.namesMatch(d, doc));
                        return FilterChip(
                          avatar: CircleAvatar(
                            radius: 12,
                            backgroundColor: isSelected ? Colors.white : AppTheme.primaryTeal.withValues(alpha: 0.2),
                            child: Icon(Icons.person, size: 14, color: isSelected ? AppTheme.primaryTeal : Colors.blueGrey),
                          ),
                          label: Text(doc, style: TextStyle(fontSize: 13, fontWeight: isSelected ? FontWeight.bold : FontWeight.normal)),
                          selected: isSelected,
                          selectedColor: AppTheme.primaryTeal.withValues(alpha: 0.2),
                          checkmarkColor: AppTheme.primaryTeal,
                          onSelected: (_) => vm.toggleAttendingDoctor(doc),
                        );
                      }),
                      ...nonRosterDoctors.map((doc) => InputChip(
                            avatar: const CircleAvatar(
                              radius: 12,
                              backgroundColor: Colors.white,
                              child: Icon(Icons.person, size: 14, color: AppTheme.primaryTeal),
                            ),
                            label: Text(doc, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
                            selected: true,
                            selectedColor: AppTheme.primaryTeal.withValues(alpha: 0.2),
                            onDeleted: () => vm.toggleAttendingDoctor(doc),
                          )),
                    ],
                  ),
              ],
            );
          },
        ),
        Builder(
          builder: (context) {
            final campState = ref.watch(campStateProvider);
            CampModel? pCamp;
            try {
              pCamp = campState.camps.firstWhere((c) => c.id == widget.patient.campId);
            } catch (_) {}
            if (!(pCamp?.showNurseOnForms ?? false)) {
              return const SizedBox.shrink();
            }
            final nurses = pCamp?.nurseProfiles ?? <NurseProfile>[];
            final nonRosterNurses = state.attendingNurseNames
                .where((n) => !nurses.any((rn) => NurseProfile.namesMatch(n, rn.toStorageString())))
                .toList();

            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 18),
                const Text('Attending / Assisting Nurse(s) (सेवा दिने नर्सहरू)', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: Color(0xFF81005D))),
                const SizedBox(height: 8),
                if (nurses.isEmpty && nonRosterNurses.isEmpty)
                  const Text(
                    'No nurses assigned to this camp in camp settings.',
                    style: TextStyle(fontSize: 12, fontStyle: FontStyle.italic, color: Colors.blueGrey),
                  )
                else
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      ...nurses.map((nurse) {
                        final storageValue = nurse.toStorageString();
                        final isSelected = state.attendingNurseNames.any((n) =>
                            n.trim().toLowerCase() == storageValue.trim().toLowerCase() ||
                            NurseProfile.namesMatch(n, storageValue));
                        return FilterChip(
                          avatar: CircleAvatar(
                            radius: 12,
                            backgroundColor: isSelected ? Colors.white : const Color(0xFF81005D).withValues(alpha: 0.15),
                            child: Icon(Icons.badge_outlined, size: 14, color: isSelected ? const Color(0xFF81005D) : Colors.pink.shade700),
                          ),
                          label: Text(nurse.formattedLabel, style: TextStyle(fontSize: 13, fontWeight: isSelected ? FontWeight.bold : FontWeight.normal)),
                          selected: isSelected,
                          selectedColor: const Color(0xFFFCE7F3),
                          checkmarkColor: const Color(0xFF81005D),
                          onSelected: (_) => vm.toggleAttendingNurse(storageValue),
                        );
                      }),
                      ...nonRosterNurses.map((nurseName) => InputChip(
                            avatar: const CircleAvatar(
                              radius: 12,
                              backgroundColor: Colors.white,
                              child: Icon(Icons.badge_outlined, size: 14, color: Color(0xFF81005D)),
                            ),
                            label: Text(nurseName, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
                            selected: true,
                            selectedColor: const Color(0xFFFCE7F3),
                            onDeleted: () => vm.toggleAttendingNurse(nurseName),
                          )),
                    ],
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}
