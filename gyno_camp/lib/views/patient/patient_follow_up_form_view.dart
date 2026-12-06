import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/clinical_constants.dart';
import '../../core/services/file_download_helper.dart';
import '../../core/services/nepali_localization_service.dart';
import '../../core/services/pdf_report_service.dart';
import '../../core/services/session_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../models/camp_model.dart';
import '../../models/clinical_visit_model.dart';
import '../../models/lookup_item_model.dart';
import '../../models/patient_model.dart';
import '../../models/user_model.dart';

import '../../viewmodels/auth_viewmodel.dart';
import '../../viewmodels/camp_viewmodel.dart';
import '../../viewmodels/device_security_viewmodel.dart';
import '../../viewmodels/master_lookup_viewmodel.dart';
import '../../viewmodels/patient_registration_viewmodel.dart';
import '../../viewmodels/sync_viewmodel.dart';

class PatientFollowUpFormView extends ConsumerStatefulWidget {
  final PatientModel patient;
  final CampModel? camp;
  final ClinicalVisitModel? initialFollowUpVisit;

  const PatientFollowUpFormView({
    super.key,
    required this.patient,
    this.camp,
    this.initialFollowUpVisit,
  });

  @override
  ConsumerState<PatientFollowUpFormView> createState() =>
      _PatientFollowUpFormViewState();
}

class _PatientFollowUpFormViewState
    extends ConsumerState<PatientFollowUpFormView> {
  final _formKey = GlobalKey<FormState>();

  // Prior visits history
  bool _isLoadingHistory = true;
  List<ClinicalVisitModel> _pastVisits = [];
  final Set<int> _dlSlipIdx = {};

  // Form Fields
  final TextEditingController _newIssuesController = TextEditingController();
  final TextEditingController _followUpNotesController =
      TextEditingController();
  final TextEditingController _systolicController = TextEditingController();
  final TextEditingController _diastolicController = TextEditingController();
  final TextEditingController _pulseController = TextEditingController();
  final TextEditingController _spo2Controller = TextEditingController();
  final TextEditingController _glucoseController = TextEditingController();
  final TextEditingController _ecgNotesController = TextEditingController();

  // Active / New Clinical Complaints
  final Set<String> _selectedComplaints = {};

  // POP Staging & Pelvic Floor
  int? _anteriorStage;
  int? _middleStage;
  int? _posteriorStage;
  bool? _uterusInside;
  String? _pelvicFloorTone;

  // Screening Labs (Station 3)
  String? _urineTest;
  String? _pregnancyTest;

  // Diagnoses (Station 5)
  final Set<String> _selectedDiagnoses = {};

  // Surgery & Referral (Station 5 & 6)
  bool _surgeryDone = false;
  String? _selectedSurgeryType;
  String? _surgicalReferral;

  // Treatment / Follow-Up Outtake (Station 5 & 6)
  final Set<String> _selectedMedications = {};
  final Set<String> _selectedCounseling = {};
  final Set<String> _selectedDoctors = {};
  final Set<String> _selectedNurses = {};
  String? _pessaryType;
  String? _pessarySize;
  String? _followUpDestination;
  bool _followUpNeeded = true;
  bool _isSaving = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    if (widget.patient.campId.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        ref
            .read(masterLookupProvider.notifier)
            .setCampScope(widget.patient.campId);
      });
    }
    if (widget.initialFollowUpVisit != null) {
      _populateFromFollowUpVisit(widget.initialFollowUpVisit!);
    }
    _loadPatientHistory();
  }

  void _populateFromFollowUpVisit(ClinicalVisitModel visit) {
    final rawReasons = visit.anamnesisComplaints['reasons'];
    if (rawReasons is List) {
      for (final r in rawReasons) {
        if (r != null && r.toString().trim().isNotEmpty) {
          _selectedComplaints.add(r.toString());
        }
      }
    }
    final newIssues =
        (visit.anamnesisComplaints['new_issues'] as String?) ??
        visit.followUpNotes ??
        '';
    if (newIssues.trim().isNotEmpty) {
      _newIssuesController.text = newIssues.trim();
    }
    if (visit.outtakeNotes != null && visit.outtakeNotes!.trim().isNotEmpty) {
      _followUpNotesController.text = visit.outtakeNotes!.trim();
    }
    _selectedDiagnoses.addAll(visit.diagnoses);
    _selectedMedications.addAll(visit.medications);
    _selectedCounseling.addAll(visit.counseling);
    _anteriorStage = visit.popAnteriorStage;
    _middleStage = visit.popMiddleStage;
    _posteriorStage = visit.popPosteriorStage;
    _uterusInside = visit.uterusInside;
    _pelvicFloorTone = visit.pelvicFloorTone;
    _surgeryDone = visit.surgeryDone;
    _selectedSurgeryType = visit.surgeryType;
    _surgicalReferral = visit.surgicalReferral;
    _urineTest = visit.urineTest;
    _pregnancyTest = visit.pregnancyTest;
    _pessaryType = visit.pessaryType;
    _pessarySize = visit.pessarySize;
    _followUpDestination = visit.followUpDestination;
    _followUpNeeded = visit.followUpNeeded;
    if (visit.systolicBp != null) {
      _systolicController.text = visit.systolicBp.toString();
    }
    if (visit.diastolicBp != null) {
      _diastolicController.text = visit.diastolicBp.toString();
    }
    if (visit.pulse != null) {
      _pulseController.text = visit.pulse.toString();
    }
    if (visit.spo2 != null) {
      _spo2Controller.text = visit.spo2.toString();
    }
    if (visit.glucose != null) {
      _glucoseController.text = visit.glucose.toString();
    }
    if (visit.ecgNotes != null && visit.ecgNotes!.isNotEmpty) {
      _ecgNotesController.text = visit.ecgNotes!;
    }
    if (visit.attendingDoctorNames.isNotEmpty) {
      _selectedDoctors.addAll(visit.attendingDoctorNames);
    } else if (visit.primaryDoctorName != null &&
        visit.primaryDoctorName!.trim().isNotEmpty) {
      _selectedDoctors.add(visit.primaryDoctorName!.trim());
    }
    if (visit.attendingNurseNames.isNotEmpty) {
      _selectedNurses.addAll(visit.attendingNurseNames);
    } else if (visit.primaryNurseName != null &&
        visit.primaryNurseName!.trim().isNotEmpty) {
      _selectedNurses.add(visit.primaryNurseName!.trim());
    }
  }

  @override
  void dispose() {
    _newIssuesController.dispose();
    _followUpNotesController.dispose();
    _systolicController.dispose();
    _diastolicController.dispose();
    _pulseController.dispose();
    _spo2Controller.dispose();
    _glucoseController.dispose();
    _ecgNotesController.dispose();
    super.dispose();
  }

  Future<void> _loadPatientHistory() async {
    setState(() => _isLoadingHistory = true);
    try {
      final repo = ref.read(patientRepositoryProvider);
      final visits = await repo.getClinicalVisits(
        widget.patient.patientId,
        patientUuid: widget.patient.id,
      );
      visits.sort((a, b) => b.visitDate.compareTo(a.visitDate));
      if (mounted) {
        setState(() {
          _pastVisits = visits;
          _isLoadingHistory = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoadingHistory = false);
      }
    }
  }

  int? get _calculatedHighestPopStage =>
      ClinicalVisitModel.computeHighestPopStageOrNull(
        _anteriorStage,
        _middleStage,
        _posteriorStage,
      );

  Future<void> _dlSlip(ClinicalVisitModel v, int i) async {
    setState(() => _dlSlipIdx.add(i));
    try {
      final bytes = await PdfReportService().generateFollowUpEncounterSlipPdf(
        patient: widget.patient,
        visit: v,
        camp: widget.camp,
      );
      final filename = ReportFilenameHelper.encounterSlip(
        widget.patient.patientId,
        v.visitDate,
      );
      final result = await FileDownloadHelper.saveAndDownloadFile(
        bytes: bytes,
        filename: filename,
        mimeType: 'application/pdf',
        autoOpen: true,
      );
      if (mounted) {
        FileDownloadHelper.showDownloadFeedback(
          context,
          result,
          forceForegroundModal: true,
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error generating slip: $e'),
            backgroundColor: AppTheme.dangerRose,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _dlSlipIdx.remove(i));
    }
  }

  Future<void> _submitFollowUp() async {
    if (!_formKey.currentState!.validate()) {
      return;
    }

    setState(() {
      _isSaving = true;
      _errorMessage = null;
    });

    final auth = ref.read(authStateProvider).currentUser;
    final deviceState = ref.read(deviceSecurityProvider);
    final deviceId = deviceState.device?.deviceId ??
        SessionService.current?.getEffectiveDeviceId() ??
        deviceState.hardwareFingerprint;
    final repo = ref.read(patientRepositoryProvider);

    final complaintsMap = <String, dynamic>{
      'reasons': _selectedComplaints.toList(),
      'new_issues': _newIssuesController.text.trim().toUpperCase(),
    };

    final editingVisit = widget.initialFollowUpVisit;
    final newVisit = ClinicalVisitModel(
      id: editingVisit?.id ?? '', // Assigned UUID by repository when empty
      tenantId: editingVisit?.tenantId ?? widget.patient.tenantId,
      patientId: widget.patient.patientId,
      campId: editingVisit?.campId ?? widget.camp?.id ?? widget.patient.campId,
      visitDate: editingVisit?.visitDate ?? DateTime.now(),
      anamnesisDate: editingVisit?.anamnesisDate,
      examDate: editingVisit?.examDate,
      labTestDate: editingVisit?.labTestDate,
      conclusionDate: editingVisit?.conclusionDate,
      treatmentDate: editingVisit?.treatmentDate,
      outtakeDate: editingVisit?.outtakeDate,
      deliveries: editingVisit?.deliveries,
      livingChildren: editingVisit?.livingChildren,
      abortions: editingVisit?.abortions,
      uterusInside: _uterusInside,
      vulvaRemarks: editingVisit?.vulvaRemarks,
      vaginaRemarks: editingVisit?.vaginaRemarks,
      cervixRemarks: editingVisit?.cervixRemarks,
      uterusRemarks: editingVisit?.uterusRemarks,
      pelvicFloorTone: _pelvicFloorTone,
      anamnesisComplaints: complaintsMap,
      popAnteriorStage: _anteriorStage,
      popMiddleStage: _middleStage,
      popPosteriorStage: _posteriorStage,
      highestPopStage: _calculatedHighestPopStage ??
          ((editingVisit != null &&
                  editingVisit.popAnteriorStage == null &&
                  editingVisit.popMiddleStage == null &&
                  editingVisit.popPosteriorStage == null)
              ? editingVisit.highestPopStage
              : null),
      systolicBp: int.tryParse(_systolicController.text.trim()),
      diastolicBp: int.tryParse(_diastolicController.text.trim()),
      pulse: int.tryParse(_pulseController.text.trim()),
      spo2: int.tryParse(_spo2Controller.text.trim()),
      glucose: int.tryParse(_glucoseController.text.trim()),
      urineTest: _urineTest,
      pregnancyTest: _pregnancyTest,
      ecgNotes: _ecgNotesController.text.trim().isNotEmpty
          ? _ecgNotesController.text.trim().toUpperCase()
          : null,
      diagnoses: _selectedDiagnoses.toList(),
      counseling: _selectedCounseling.toList(),
      medications: _selectedMedications.toList(),
      customMedication: editingVisit?.customMedication,
      pessaryType: _pessaryType,
      pessarySize: _pessarySize,
      treatmentLevel: editingVisit?.treatmentLevel,
      surgicalReferral: _surgicalReferral,
      followUpNeeded: _followUpNeeded,
      followUpDestination: _followUpDestination,
      outtakeNotes: _followUpNotesController.text.trim().toUpperCase(),
      isFollowUp: true,
      followUpNotes: _newIssuesController.text.trim().toUpperCase(),
      surgeryDone: _surgeryDone,
      surgeryType: _surgeryDone ? _selectedSurgeryType : null,
      attendingDoctorNames: _selectedDoctors.toList(),
      primaryDoctorName: _selectedDoctors.isNotEmpty
          ? _selectedDoctors.first
          : null,
      attendingNurseNames: _selectedNurses.toList(),
      primaryNurseName: _selectedNurses.isNotEmpty
          ? _selectedNurses.first
          : null,
      createdAt: editingVisit?.createdAt ?? DateTime.now(),
      createdByUserId: auth?.id ?? 'usr-staff',
    );

    try {
      await repo.saveClinicalVisit(
        newVisit,
        createdByUserId: auth?.id ?? 'usr-staff',
        deviceId: deviceId,
      );

      if (mounted) {
        ref.read(syncStateProvider.notifier).refreshPendingCounts();
        ref.read(syncStateProvider.notifier).syncNow(
          deviceId: deviceId,
          userId: auth?.id ?? 'usr-staff',
        );
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Follow-up visit record saved — syncing…'),
            backgroundColor: AppTheme.successGreen,
            behavior: SnackBarBehavior.floating,
          ),
        );
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isSaving = false;
          _errorMessage = 'Failed to save follow-up record: $e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final campState = ref.watch(campStateProvider);
    final user = ref.watch(authStateProvider).currentUser;
    final currentCamp =
        widget.camp ??
        campState.camps.cast<CampModel?>().firstWhere(
          (c) => c?.id == widget.patient.campId,
          orElse: () => null,
        );
    final isSuperAdmin = user?.role == UserRole.superAdmin;
    final bool isLockedCamp =
        (currentCamp?.status.isLocked ?? false) && !isSuperAdmin;
    final bool isCampClosed =
        currentCamp?.status.isLocked ?? false; // for banner only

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
              widget.initialFollowUpVisit != null
                  ? 'Edit Follow-Up Visit Assessment'
                  : 'Follow-Up Visit Assessment',
              style: const TextStyle(
                color: Color(0xFF1E0A38),
                fontSize: 17.5,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.3,
              ),
            ),
            Text(
              '${widget.patient.fullName} (${widget.patient.patientId})',
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w500,
                color: Color(0xFF64748B),
              ),
            ),
          ],
        ),
      ),
      body: Form(
        key: _formKey,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // CAMP LOCKED / READ-ONLY BANNER
              if (isCampClosed) ...[
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  decoration: BoxDecoration(
                    color: isSuperAdmin
                        ? const Color(0xFFFFFBEB)
                        : AppTheme.dangerRose.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: isSuperAdmin
                          ? const Color(0xFFF59E0B)
                          : AppTheme.dangerRose,
                      width: 1.5,
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        isSuperAdmin
                            ? Icons.lock_open_rounded
                            : Icons.lock_rounded,
                        color: isSuperAdmin
                            ? const Color(0xFFD97706)
                            : AppTheme.dangerRose,
                        size: 22,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              isSuperAdmin
                                  ? 'SUPER ADMIN OVERRIDE — CAMP CLOSED'
                                  : 'CAMP CLOSED & LOCKED — RECORD IS READ-ONLY',
                              style: TextStyle(
                                color: isSuperAdmin
                                    ? const Color(0xFFD97706)
                                    : AppTheme.dangerRose,
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                                letterSpacing: 0.5,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              isSuperAdmin
                                  ? 'This camp is closed. You are logged in as Super Admin — follow-up records can still be submitted.'
                                  : 'This camp has concluded and is closed. New follow-up submissions or edits are disabled.',
                              style: TextStyle(
                                color: isSuperAdmin
                                    ? const Color(0xFF92400E)
                                    : const Color(0xFF991B1B),
                                fontSize: 11.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
              ],

              // 1. Mandatory Instruction Banner (Block Letters)
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: AppTheme.primaryLight,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: AppTheme.primaryTeal.withValues(alpha: 0.4),
                  ),
                ),
                child: const Row(
                  children: [
                    Icon(
                      Icons.info_outline,
                      color: AppTheme.primaryDark,
                      size: 20,
                    ),
                    SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'INSTRUCTION: PLEASE FILL IN BLOCK LETTERS (सफा ठूला अक्षरमा भर्नुहोस्)',
                        style: TextStyle(
                          color: AppTheme.primaryDark,
                          fontWeight: FontWeight.bold,
                          fontSize: 12.5,
                          letterSpacing: 0.4,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),

              // 2. Patient Summary Card
              _buildPatientHeaderCard(),
              const SizedBox(height: 14),

              // 3. Chronological Visit History Timeline
              _buildVisitHistoryCard(),
              const SizedBox(height: 14),

              // Error feedback if any
              if (_errorMessage != null) ...[
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppTheme.dangerRose.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: AppTheme.dangerRose),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.error_outline,
                        color: AppTheme.dangerRose,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _errorMessage!,
                          style: const TextStyle(
                            color: AppTheme.dangerRose,
                            fontSize: 13,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
              ],

              // 4. Section: New Clinical Complaints & Observations
              _buildComplaintsSection(),
              const SizedBox(height: 14),

              // 5. Section: Physical Vitals Check
              _buildVitalsSection(),
              const SizedBox(height: 14),

              // 6. Section: POP Re-Staging
              _buildPopStagingSection(),
              const SizedBox(height: 14),

              // 7. Section: Updated Diagnoses & Surgical Interventions
              _buildDiagnosesAndSurgerySection(),
              const SizedBox(height: 14),

              // 8. Section: Management & Outtake Notes
              _buildManagementSection(),
              const SizedBox(height: 24),

              // Save Button
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppTheme.primaryTeal,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                icon: _isSaving
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          color: Colors.white,
                          strokeWidth: 2,
                        ),
                      )
                    : const Icon(Icons.save_rounded),
                label: Text(
                  _isSaving
                      ? 'Saving Record...'
                      : (isLockedCamp
                            ? 'Camp Locked (Closed) — Edits Disabled'
                            : (widget.initialFollowUpVisit != null
                                  ? 'Update Follow-Up Record (फलो-अप अद्यावधिक गर्नुहोस्)'
                                  : 'Save Follow-Up Record (फलो-अप सुरक्षित गर्नुहोस्)')),
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                onPressed: (_isSaving || isLockedCamp) ? null : _submitFollowUp,
              ),
              const SizedBox(height: 32),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPatientHeaderCard() {
    return Card(
      elevation: 1,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: Color(0xFFE2E8F0)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 22,
                  backgroundColor: AppTheme.primaryTeal.withValues(alpha: 0.12),
                  child: Text(
                    widget.patient.firstName.isNotEmpty
                        ? widget.patient.firstName[0].toUpperCase()
                        : 'P',
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: AppTheme.primaryTeal,
                    ),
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
                              widget.patient.fullName,
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: AppTheme.primaryLight,
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              widget.patient.patientId,
                              style: const TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.bold,
                                color: AppTheme.primaryDark,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Age: ${widget.patient.age > 0 ? '${widget.patient.age}y' : '—'} • Ward: ${widget.patient.ward.trim().isNotEmpty ? widget.patient.ward : '—'} • ${[widget.patient.district, widget.patient.province].where((s) => s.trim().isNotEmpty).join(', ')}',
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppTheme.textSecondaryLight,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (widget.patient.reasonsForVisit.isNotEmpty) ...[
              const SizedBox(height: 10),
              const Divider(height: 1),
              const SizedBox(height: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      Icon(
                        Icons.assignment_outlined,
                        size: 15,
                        color: AppTheme.primaryTeal,
                      ),
                      SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          'Initial Intake Reasons (प्रारम्भिक समस्या):',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.bold,
                            color: AppTheme.primaryDark,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 5,
                    runSpacing: 5,
                    children: widget.patient.reasonsForVisit
                        .map(
                          (r) => Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: AppTheme.primaryTeal.withValues(
                                alpha: 0.1,
                              ),
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(
                                color: AppTheme.primaryTeal.withValues(
                                  alpha: 0.3,
                                ),
                              ),
                            ),
                            child: Text(
                              r,
                              style: const TextStyle(
                                fontSize: 11,
                                color: AppTheme.primaryDark,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        )
                        .toList(),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildVisitHistoryCard() {
    return Card(
      elevation: 1,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: ExpansionTile(
        initiallyExpanded: _pastVisits.isNotEmpty,
        leading: const Icon(Icons.history_rounded, color: AppTheme.primaryTeal),
        title: Row(
          children: [
            const Flexible(
              child: Text(
                'Chronological Visit History (विगतका जाँच विवरण)',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                overflow: TextOverflow.ellipsis,
                maxLines: 2,
              ),
            ),
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: AppTheme.primaryLight,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                '${_pastVisits.length} visits',
                style: const TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.bold,
                  color: AppTheme.primaryTeal,
                ),
              ),
            ),
          ],
        ),
        subtitle: const Text(
          'Stations 2–6 details matching Yellow Form & Downloadable PDF Slip',
          style: TextStyle(fontSize: 11),
        ),
        children: [
          if (_isLoadingHistory)
            const Padding(
              padding: EdgeInsets.all(16.0),
              child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
            )
          else if (_pastVisits.isEmpty)
            const Padding(
              padding: EdgeInsets.all(16.0),
              child: Text(
                'No previous clinical visits found. This will be recorded as the initial follow-up.',
                style: TextStyle(
                  fontSize: 12.5,
                  color: AppTheme.textSecondaryLight,
                ),
              ),
            )
          else
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
              itemCount: _pastVisits.length,
              separatorBuilder: (_, _) => const SizedBox(height: 12),
              itemBuilder: (context, index) {
                final visit = _pastVisits[index];
                return _buildPastVisitEncounterCard(visit, index + 1);
              },
            ),
        ],
      ),
    );
  }

  Widget _buildPastVisitEncounterCard(ClinicalVisitModel v, int index) {
    final isF = v.isFollowUp;
    final isDl = _dlSlipIdx.contains(index);
    final ac = isF ? AppTheme.brandMagenta : AppTheme.brandPurple;
    final bg = isF ? const Color(0xFFFDF2F8) : AppTheme.brandPurpleLight;

    // BP classification matching PDF slip (only classified when measured)
    String? bpStatus;
    Color bpColor = AppTheme.successGreen;
    if (v.systolicBp != null && v.diastolicBp != null) {
      final s = v.systolicBp!;
      final d = v.diastolicBp!;
      if (s >= 160 || d >= 100) {
        bpStatus = 'HTN 2 (Critical)';
        bpColor = AppTheme.dangerRose;
      } else if (s >= 140 || d >= 90) {
        bpStatus = 'HTN 1 (Elevated)';
        bpColor = Colors.orange.shade800;
      } else if (s >= 120) {
        bpStatus = 'Pre-HTN';
        bpColor = Colors.amber.shade800;
      } else {
        bpStatus = 'Normal';
        bpColor = AppTheme.successGreen;
      }
    }

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: ac.withValues(alpha: 0.3), width: 1.2),
        boxShadow: const [
          BoxShadow(
            color: Color(0x06000000),
            blurRadius: 6,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header Row
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(11),
              ),
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: ac.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Icon(
                    isF
                        ? Icons.replay_circle_filled_rounded
                        : Icons.local_hospital_rounded,
                    size: 16,
                    color: ac,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isF
                            ? 'Follow-Up Visit #$index'
                            : 'Initial Assessment (प्राथमिक जाँच)',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.bold,
                          color: ac,
                        ),
                      ),
                      Text(
                        NepaliLocalizationService.formatDualCalendarDate(v.visitDate),
                        style: const TextStyle(
                          fontSize: 10.5,
                          color: Color(0xFF64748B),
                        ),
                      ),
                    ],
                  ),
                ),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: ac,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(6),
                    ),
                    elevation: 0,
                  ),
                  icon: isDl
                      ? const SizedBox(
                          width: 12,
                          height: 12,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.download_rounded, size: 13),
                  label: Text(
                    isDl ? '...' : 'Slip (PDF)',
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  onPressed: isDl ? null : () => _dlSlip(v, index),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // 1. Obstetric History & Pelvic Floor Exam (Station 2)
                if (v.deliveries != null ||
                    v.livingChildren != null ||
                    v.abortions != null ||
                    v.vulvaRemarks != null ||
                    v.cervixRemarks != null ||
                    v.vaginaRemarks != null ||
                    v.uterusRemarks != null ||
                    v.pelvicFloorTone != null ||
                    v.uterusInside != null) ...[
                  Container(
                    width: double.infinity,
                    margin: const EdgeInsets.only(bottom: 6),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Obstetric & Pelvic Floor Exam (प्रसूति तथा श्रोणी जाँच):',
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF475569),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            if (v.deliveries != null ||
                                v.livingChildren != null ||
                                v.abortions != null) ...[
                              _obsBadge(
                                'Deliveries (P)',
                                v.deliveries?.toString() ?? '?',
                                AppTheme.brandPurpleLight,
                                AppTheme.brandPurple,
                              ),
                              _obsBadge(
                                'Living (L)',
                                v.livingChildren?.toString() ?? '?',
                                const Color(0xFFF0FFF4),
                                const Color(0xFF16A34A),
                              ),
                              _obsBadge(
                                'Losses (A)',
                                v.abortions?.toString() ?? '?',
                                const Color(0xFFFFF7ED),
                                const Color(0xFFEA580C),
                              ),
                            ],
                            if (v.pelvicFloorTone != null && v.pelvicFloorTone!.trim().isNotEmpty)
                              _tb(
                                'Pelvic Floor: ${v.pelvicFloorTone!.toUpperCase()}',
                                AppTheme.primaryTeal,
                              ),
                            if (v.uterusInside != null)
                              _tb(
                                v.uterusInside!
                                    ? 'Uterus Inside: Yes'
                                    : 'Uterus Inside: No',
                                v.uterusInside!
                                    ? AppTheme.successGreen
                                    : AppTheme.dangerRose,
                              ),
                            if (v.vulvaRemarks?.isNotEmpty == true)
                              _tb(
                                'Vulva: ${v.vulvaRemarks}',
                                const Color(0xFF64748B),
                              ),
                            if (v.vaginaRemarks?.isNotEmpty == true)
                              _tb(
                                'Vagina: ${v.vaginaRemarks}',
                                const Color(0xFF64748B),
                              ),
                            if (v.cervixRemarks?.isNotEmpty == true)
                              _tb(
                                'Cervix: ${v.cervixRemarks}',
                                const Color(0xFF64748B),
                              ),
                            if (v.uterusRemarks?.isNotEmpty == true)
                              _tb(
                                'Uterus: ${v.uterusRemarks}',
                                const Color(0xFF64748B),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],

                // 2. Vitals & Screening Labs (Station 3)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Flexible(
                            child: Text(
                              'Clinical Vitals & Screening Labs (स्वास्थ्य सूचक):',
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.bold,
                                color: Color(0xFF475569),
                              ),
                              overflow: TextOverflow.ellipsis,
                              maxLines: 2,
                            ),
                          ),
                          if (bpStatus != null) ...[
                            const SizedBox(width: 4),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 5,
                                vertical: 1,
                              ),
                              decoration: BoxDecoration(
                                color: bpColor.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(4),
                                border: Border.all(
                                  color: bpColor.withValues(alpha: 0.3),
                                ),
                              ),
                              child: Text(
                                'BP: $bpStatus',
                                style: TextStyle(
                                  fontSize: 9,
                                  fontWeight: FontWeight.bold,
                                  color: bpColor,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 4),
                      Wrap(
                        spacing: 10,
                        runSpacing: 3,
                        children: [
                          _vc(
                            'BP',
                            '${v.systolicBp ?? "-"}/${v.diastolicBp ?? "-"} mmHg',
                          ),
                          if (v.pulse != null) _vc('Pulse', '${v.pulse} bpm'),
                          if (v.spo2 != null) _vc('SpO2', '${v.spo2}%'),
                          if (v.glucose != null)
                            _vc('Glucose', '${v.glucose} mg/dL'),
                          if (v.urineTest?.isNotEmpty == true)
                            _vc('Urine', v.urineTest!.toUpperCase()),
                          if (v.pregnancyTest?.isNotEmpty == true)
                            _vc('UPT', v.pregnancyTest!.toUpperCase()),
                          if (v.ecgNotes?.isNotEmpty == true)
                            _vc('ECG', v.ecgNotes!),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 6),

                // 3. POP Staging (Station 2 & 4)
                Wrap(
                  spacing: 4,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    const Text(
                      'POP Staging: ',
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF475569),
                      ),
                    ),
                    if (v.popAnteriorStage == null &&
                        v.popMiddleStage == null &&
                        v.popPosteriorStage == null &&
                        v.highestPopStage == null) ...[
                      _pb('', 'Not Recorded', isNormal: false),
                    ] else if (v.popAnteriorStage == null &&
                        v.popMiddleStage == null &&
                        v.popPosteriorStage == null &&
                        v.highestPopStage != null) ...[
                      _pb(
                        'Highest POP',
                        'St ${v.highestPopStage}',
                        ip: v.highestPopStage == 2,
                        ic: v.highestPopStage! >= 3,
                        isNormal: v.highestPopStage == 0,
                      ),
                    ] else if (v.popAnteriorStage == 0 &&
                        v.popMiddleStage == 0 &&
                        v.popPosteriorStage == 0) ...[
                      _pb('', 'Normal (No Prolapse)', isNormal: true),
                      _pb('Ant', 'St 0', isNormal: true),
                      _pb('Mid', 'St 0', isNormal: true),
                      _pb('Post', 'St 0', isNormal: true),
                    ] else ...[
                      _pb(
                        'Ant',
                        v.popAnteriorStage != null ? 'St ${v.popAnteriorStage}' : '—',
                        ip: v.popAnteriorStage == 2,
                        ic: (v.popAnteriorStage ?? 0) >= 3,
                        isNormal: v.popAnteriorStage == 0,
                      ),
                      _pb(
                        'Mid',
                        v.popMiddleStage != null ? 'St ${v.popMiddleStage}' : '—',
                        ip: v.popMiddleStage == 2,
                        ic: (v.popMiddleStage ?? 0) >= 3,
                        isNormal: v.popMiddleStage == 0,
                      ),
                      _pb(
                        'Post',
                        v.popPosteriorStage != null ? 'St ${v.popPosteriorStage}' : '—',
                        ip: v.popPosteriorStage == 2,
                        ic: (v.popPosteriorStage ?? 0) >= 3,
                        isNormal: v.popPosteriorStage == 0,
                      ),
                    ],
                  ],
                ),

                // 4. Diagnoses & Treatments (Station 5)
                if (v.diagnoses.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Diagnoses: ',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF475569),
                        ),
                      ),
                      Expanded(
                        child: Wrap(
                          spacing: 4,
                          runSpacing: 4,
                          children: v.diagnoses
                              .map(
                                (d) => Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 5,
                                    vertical: 1.5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppTheme.primaryLight.withValues(
                                      alpha: 0.5,
                                    ),
                                    borderRadius: BorderRadius.circular(4),
                                    border: Border.all(
                                      color: AppTheme.primaryTeal.withValues(
                                        alpha: 0.3,
                                      ),
                                    ),
                                  ),
                                  child: Text(
                                    d,
                                    style: const TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w600,
                                      color: AppTheme.primaryDark,
                                    ),
                                  ),
                                ),
                              )
                              .toList(),
                        ),
                      ),
                    ],
                  ),
                ],

                // Prescriptions & Treatments (Station 5)
                if (v.uniqueAllMedications.isNotEmpty) ...[
                  const SizedBox(height: 5),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Prescriptions: ',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF475569),
                        ),
                      ),
                      Expanded(
                        child: Wrap(
                          spacing: 4,
                          runSpacing: 4,
                          children: [
                            ...v.deduplicatedFormularyMedications.map(
                              (m) => Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 5,
                                  vertical: 1.5,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFF0F9FF),
                                  borderRadius: BorderRadius.circular(4),
                                  border: Border.all(
                                    color: const Color(0xFF0891B2)
                                        .withValues(alpha: 0.3),
                                  ),
                                ),
                                child: Text(
                                  m,
                                  style: const TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w600,
                                    color: Color(0xFF0C4A6E),
                                  ),
                                ),
                              ),
                            ),
                            if (v.normalizedCustomMedication != null)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 5,
                                  vertical: 1.5,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFFFBEB),
                                  borderRadius: BorderRadius.circular(4),
                                  border: Border.all(
                                    color: const Color(0xFFF59E0B)
                                        .withValues(alpha: 0.4),
                                  ),
                                ),
                                child: Text(
                                  'Other Medication: ${v.normalizedCustomMedication}',
                                  style: const TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w600,
                                    color: Color(0xFF92400E),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],

                // Interventions: Pessary, Surgery, Referral, Counseling
                if (v.pessarySize?.isNotEmpty == true ||
                    v.surgeryDone ||
                    v.surgicalReferral?.isNotEmpty == true ||
                    v.counseling.isNotEmpty) ...[
                  const SizedBox(height: 5),
                  Wrap(
                    spacing: 5,
                    runSpacing: 4,
                    children: [
                      if (v.pessarySize?.isNotEmpty == true)
                        _tb(
                          'Pessary: ${v.pessaryType ?? "Ring"} Sz ${v.formattedPessarySize}',
                          AppTheme.primaryTeal,
                        ),
                      if (v.surgeryDone)
                        _tb(
                          'Surgery: ${v.surgeryType ?? "Done"}',
                          AppTheme.successGreen,
                        ),
                      if (v.surgicalReferral?.isNotEmpty == true)
                        _tb(
                          'Referral: ${v.surgicalReferral}',
                          AppTheme.dangerRose,
                        ),
                      if (v.counseling.isNotEmpty)
                        _tb(
                          'Counseling: ${v.counseling.join(", ")}',
                          const Color(0xFF0284C7),
                        ),
                    ],
                  ),
                ],

                // 5. Continuity of Care & Outtake (Station 6)
                if (v.followUpNeeded ||
                    v.followUpDestination?.isNotEmpty == true ||
                    v.followUpNotes?.isNotEmpty == true ||
                    v.outtakeNotes?.isNotEmpty == true) ...[
                  const SizedBox(height: 6),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(7),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF1F5F9),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                              v.followUpNeeded
                                  ? 'Follow-Up: YES'
                                  : 'Follow-Up: Routine',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                                color: v.followUpNeeded
                                    ? AppTheme.dangerRose
                                    : const Color(0xFF475569),
                              ),
                            ),
                            if (v.followUpDestination?.isNotEmpty == true) ...[
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  '• Center: ${v.followUpDestination}',
                                  style: const TextStyle(
                                    fontSize: 10,
                                    color: Color(0xFF334155),
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ],
                        ),
                        if (v.followUpNotes?.isNotEmpty == true) ...[
                          const SizedBox(height: 3),
                          Text(
                            'Clinical / Follow-up Notes: ${v.followUpNotes}',
                            style: const TextStyle(
                              fontSize: 10.5,
                              fontStyle: FontStyle.italic,
                              color: Color(0xFF334155),
                            ),
                          ),
                        ],
                        if (v.outtakeNotes?.isNotEmpty == true &&
                            v.outtakeNotes != v.followUpNotes) ...[
                          const SizedBox(height: 3),
                          Text(
                            'Outtake Notes: ${v.outtakeNotes}',
                            style: const TextStyle(
                              fontSize: 10.5,
                              fontStyle: FontStyle.italic,
                              color: Color(0xFF334155),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _obsBadge(String label, String val, Color bg, Color fg) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2.5),
    decoration: BoxDecoration(
      color: bg,
      borderRadius: BorderRadius.circular(4),
      border: Border.all(color: fg.withValues(alpha: 0.3)),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 9.5,
            fontWeight: FontWeight.w600,
            color: fg.withValues(alpha: 0.85),
          ),
        ),
        const SizedBox(width: 3.5),
        Text(
          val,
          style: TextStyle(
            fontSize: 10.5,
            fontWeight: FontWeight.bold,
            color: fg,
          ),
        ),
      ],
    ),
  );

  Widget _tb(String text, Color color) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.1),
      borderRadius: BorderRadius.circular(4),
      border: Border.all(color: color.withValues(alpha: 0.3)),
    ),
    child: Text(
      text,
      style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: color),
    ),
  );

  Widget _vc(String label, String val) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(
        '$label: ',
        style: const TextStyle(fontSize: 10.5, color: Color(0xFF64748B)),
      ),
      Text(
        val,
        style: const TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w600,
          color: Color(0xFF0F172A),
        ),
      ),
    ],
  );

  Widget _pb(
    String label,
    String val, {
    bool ip = false,
    bool ic = false,
    bool isNormal = false,
  }) {
    final c = ic
        ? AppTheme.dangerRose
        : (isNormal
              ? const Color(0xFF16A34A)
              : (ip ? const Color(0xFFD97706) : const Color(0xFF475569)));
    final bg = isNormal
        ? const Color(0xFFF0FDF4)
        : (ip ? const Color(0xFFFEF3C7) : c.withValues(alpha: 0.1));
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(
          color: isNormal ? const Color(0xFF86EFAC) : c.withValues(alpha: 0.3),
        ),
      ),
      child: Text(
        label.isEmpty ? val : '$label: $val',
        style: TextStyle(
          fontSize: 9.5,
          fontWeight: (ip || ic || isNormal)
              ? FontWeight.bold
              : FontWeight.w600,
          color: c,
        ),
      ),
    );
  }

  Widget _buildComplaintsSection() {
    const complaintsList = [
      {
        'key': 'something hanging out',
        'label': 'Something hanging out (आङ खस्ने)',
      },
      {
        'key': 'discharge and or itching',
        'label': 'Discharge / Itching (स्राव / चिलाउने)',
      },
      {
        'key': 'problems passing urine',
        'label': 'Urinary complaint (पिसाब सम्बन्धी)',
      },
      {
        'key': 'problems passing stool',
        'label': 'Stool complaint (दिसा सम्बन्धी)',
      },
      {
        'key': 'menstrual problem',
        'label': 'Menstrual issue (महिनावारी समस्या)',
      },
      {'key': 'infertility', 'label': 'Infertility (निःसन्तान)'},
      {'key': 'pain', 'label': 'Pelvic / abdominal pain (तल्लो पेट दुखाइ)'},
      {'key': 'checkup', 'label': 'Routine follow-up checkup (नियमित जाँच)'},
    ];

    return Card(
      elevation: 1,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '1. Follow-Up Complaints & New Issues (फलो-अप समस्याहरू)',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
            ),
            const SizedBox(height: 4),
            const Text(
              'Select any ongoing symptoms or newly emerged clinical issues',
              style: TextStyle(
                fontSize: 11,
                color: AppTheme.textSecondaryLight,
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: complaintsList.map((c) {
                final isSelected = _selectedComplaints.contains(c['key']);
                return FilterChip(
                  label: Text(c['label']!),
                  selected: isSelected,
                  selectedColor: AppTheme.primaryLight,
                  checkmarkColor: AppTheme.primaryTeal,
                  onSelected: (val) {
                    setState(() {
                      if (val) {
                        _selectedComplaints.add(c['key']!);
                      } else {
                        _selectedComplaints.remove(c['key']);
                      }
                    });
                  },
                );
              }).toList(),
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _newIssuesController,
              textCapitalization: TextCapitalization.characters,
              inputFormatters: [const UpperCaseTextFormatter()],
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'NEW ISSUES / OBSERVATIONS (नयाँ देखिएका समस्या तथा कैफियत) [BLOCK LETTERS]',
                hintText:
                    'e.g. RING PESSARY DISPLACEMENT, PERSISTENT DISCHARGE',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildVitalsSection() {
    return Card(
      elevation: 1,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '2. Physical Vitals Check & Screening Labs (शारीरिक जाँच तथा ल्याब)',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    controller: _systolicController,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: const InputDecoration(
                      labelText: 'Systolic BP',
                      suffixText: 'mmHg',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextFormField(
                    controller: _diastolicController,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: const InputDecoration(
                      labelText: 'Diastolic BP',
                      suffixText: 'mmHg',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            LayoutBuilder(
              builder: (context, constraints) {
                final isCompact = constraints.maxWidth < 520;

                final pulseField = TextFormField(
                  controller: _pulseController,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(
                    labelText: 'Pulse Rate',
                    suffixText: 'bpm',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                );

                final spo2Field = TextFormField(
                  controller: _spo2Controller,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(
                    labelText: 'SpO2',
                    suffixText: '%',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                );

                final glucoseField = TextFormField(
                  controller: _glucoseController,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(
                    labelText: 'Blood Glucose',
                    suffixText: 'mg/dL',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                );

                if (isCompact) {
                  return Column(
                    children: [
                      Row(
                        children: [
                          Expanded(child: pulseField),
                          const SizedBox(width: 8),
                          Expanded(child: spo2Field),
                        ],
                      ),
                      const SizedBox(height: 10),
                      glucoseField,
                    ],
                  );
                }

                return Row(
                  children: [
                    Expanded(child: pulseField),
                    const SizedBox(width: 8),
                    Expanded(child: spo2Field),
                    const SizedBox(width: 8),
                    Expanded(child: glucoseField),
                  ],
                );
              },
            ),
            const SizedBox(height: 14),
            const Divider(height: 1),
            const SizedBox(height: 12),
            const Text(
              'Screening Labs & Diagnostic Findings (स्टेसन ३: प्रयोगशाला जाँच):',
              style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12.5),
            ),
            const SizedBox(height: 8),
            Builder(
              builder: (context) {
                String? safeUrineTest;
                final rawUrine = (_urineTest ?? '').trim().toLowerCase();
                if (rawUrine == 'normal' ||
                    rawUrine == 'neg' ||
                    rawUrine == 'negative') {
                  safeUrineTest = 'normal';
                } else if (rawUrine == 'pos' ||
                    rawUrine == 'positive' ||
                    rawUrine.contains('pos') ||
                    rawUrine.contains('+')) {
                  safeUrineTest = 'pos';
                }

                String? safePregTest;
                final rawPreg = (_pregnancyTest ?? '').trim().toLowerCase();
                if (rawPreg == 'neg' || rawPreg == 'negative') {
                  safePregTest = 'neg';
                } else if (rawPreg == 'pos' || rawPreg == 'positive') {
                  safePregTest = 'pos';
                } else if (rawPreg == 'not_done' || rawPreg == 'not done') {
                  safePregTest = 'not_done';
                }

                final urineDropdown = DropdownButtonFormField<String>(
                  key: ValueKey('urine_test_$safeUrineTest'),
                  initialValue: safeUrineTest,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Urine Test (पिसाब जाँच)',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: const [
                    DropdownMenuItem(value: null, child: Text('Not Done')),
                    DropdownMenuItem(
                      value: 'normal',
                      child: Text('Normal / Negative (-)'),
                    ),
                    DropdownMenuItem(
                      value: 'pos',
                      child: Text('Positive (+)'),
                    ),
                  ],
                  onChanged: (val) => setState(() => _urineTest = val),
                );
                final pregDropdown = DropdownButtonFormField<String>(
                  key: ValueKey('preg_test_$safePregTest'),
                  initialValue: safePregTest,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Pregnancy Test / UPT',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: const [
                    DropdownMenuItem(value: null, child: Text('Not Indicated')),
                    DropdownMenuItem(value: 'neg', child: Text('Negative (-)')),
                    DropdownMenuItem(value: 'pos', child: Text('Positive (+)')),
                    DropdownMenuItem(value: 'not_done', child: Text('Not Done (नगरिएको)')),
                  ],
                  onChanged: (val) => setState(() => _pregnancyTest = val),
                );

                return LayoutBuilder(
                  builder: (context, testConstraints) {
                    final isNarrowTests = testConstraints.maxWidth < 450;
                    if (isNarrowTests) {
                      return Column(
                        children: [
                          urineDropdown,
                          const SizedBox(height: 10),
                          pregDropdown,
                        ],
                      );
                    }
                    return Row(
                      children: [
                        Expanded(child: urineDropdown),
                        const SizedBox(width: 8),
                        Expanded(child: pregDropdown),
                      ],
                    );
                  },
                );
              },
            ),
            const SizedBox(height: 10),
            TextFormField(
              controller: _ecgNotesController,
              textCapitalization: TextCapitalization.characters,
              inputFormatters: [const UpperCaseTextFormatter()],
              decoration: const InputDecoration(
                labelText: 'ECG Findings / Notes [BLOCK LETTERS]',
                hintText: 'e.g. NORMAL SINUS RHYTHM, SINUS BRADYCARDIA',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPopStagingSection() {
    return Card(
      elevation: 1,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Expanded(
                  child: Text(
                    '3. Pelvic Floor & POP Re-Staging (श्रोणी जाँच तथा आङ खस्ने स्टेज)',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: (_calculatedHighestPopStage ?? 0) >= 2
                        ? AppTheme.warningAmber.withValues(alpha: 0.15)
                        : (_calculatedHighestPopStage != null
                            ? AppTheme.primaryLight
                            : const Color(0xFFF1F5F9)),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: (_calculatedHighestPopStage ?? 0) >= 2
                          ? AppTheme.warningAmber
                          : (_calculatedHighestPopStage != null
                              ? AppTheme.primaryTeal
                              : const Color(0xFFCBD5E1)),
                    ),
                  ),
                  child: Text(
                    _calculatedHighestPopStage != null
                        ? 'Overall: Stage $_calculatedHighestPopStage'
                        : 'Overall: Not Recorded',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 12,
                      color: (_calculatedHighestPopStage ?? 0) >= 2
                          ? Colors.brown
                          : (_calculatedHighestPopStage != null
                              ? AppTheme.primaryDark
                              : const Color(0xFF64748B)),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            // Uterus Inside (Yellow Form Station 2: yes / no)
            const Text(
              'Uterus Inside (पाठेघर भित्रै छ?):',
              style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12.5),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                {'val': true, 'label': 'Yes'},
                {'val': false, 'label': 'No'},
              ].map((opt) {
                final val = opt['val'] as bool;
                final isSelected = _uterusInside == val;
                return ChoiceChip(
                  showCheckmark: false,
                  label: Text(opt['label'] as String),
                  selected: isSelected,
                  selectedColor: AppTheme.primaryTeal,
                  labelStyle: TextStyle(
                    color: isSelected ? Colors.white : Colors.black87,
                    fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                    fontSize: 11.5,
                  ),
                  onSelected: (sel) =>
                      setState(() => _uterusInside = sel ? val : null),
                );
              }).toList(),
            ),
            const SizedBox(height: 12),
            // Pelvic Floor Muscle
            const Text(
              'Pelvic Floor Muscle (पेल्भिक मांसपेशी):',
              style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12.5),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children:
                  [
                    {'key': 'normal', 'label': 'Normal (सामान्य)'},
                    {'key': 'weak', 'label': 'Weak (कमजोर)'},
                    {
                      'key': 'hypertonic',
                      'label': 'Hypertonic (कडा / तनावग्रस्त)',
                    },
                  ].map((t) {
                    final activeTones = (_pelvicFloorTone ?? '')
                        .toLowerCase()
                        .split(RegExp(r'[,/;+&]+'))
                        .map((s) => s.trim())
                        .where((s) => s.isNotEmpty)
                        .toSet();
                    final key = t['key']!;
                    final isSelected = activeTones.contains(key);
                    return ChoiceChip(
                      showCheckmark: false,
                      label: Text(t['label']!),
                      selected: isSelected,
                      selectedColor: AppTheme.primaryTeal,
                      labelStyle: TextStyle(
                        color: isSelected ? Colors.white : Colors.black87,
                        fontWeight: isSelected
                            ? FontWeight.bold
                            : FontWeight.w500,
                        fontSize: 11.5,
                      ),
                      onSelected: (sel) => setState(() {
                        final next = Set<String>.from(activeTones);
                        if (key == 'normal') {
                          next.clear();
                          if (sel) next.add('normal');
                        } else {
                          next.remove('normal');
                          if (sel) {
                            next.add(key);
                          } else {
                            next.remove(key);
                          }
                        }
                        final ordered = ['normal', 'weak', 'hypertonic']
                            .where(next.contains)
                            .join(', ');
                        _pelvicFloorTone = ordered.isEmpty ? null : ordered;
                      }),
                    );
                  }).toList(),
            ),
            const SizedBox(height: 14),
            Material(
              color: const Color(0xFFF8FAFC),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
                side: const BorderSide(color: Color(0xFFE2E8F0)),
              ),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Row(
                      children: [
                        Icon(
                          Icons.straighten_rounded,
                          size: 15,
                          color: AppTheme.primaryTeal,
                        ),
                        SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            'POP Compartment Staging (अङ्ग खस्ने स्टेज मूल्याङ्कन)',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 12.5,
                              color: Color(0xFF1E293B),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    _buildStageSelector(
                      'Anterior Compartment (Cystocele)',
                      _anteriorStage,
                      [0, 1, 2, 3],
                      (val) {
                        setState(() => _anteriorStage = val);
                      },
                    ),
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 4),
                      child: Divider(height: 1, color: Color(0xFFE2E8F0)),
                    ),
                    _buildStageSelector(
                      'Apical Compartment (Uterine/Apex)',
                      _middleStage,
                      [0, 1, 2, 3, 4],
                      (val) {
                        setState(() => _middleStage = val);
                      },
                    ),
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 4),
                      child: Divider(height: 1, color: Color(0xFFE2E8F0)),
                    ),
                    _buildStageSelector(
                      'Posterior Compartment (Rectocele)',
                      _posteriorStage,
                      [0, 1, 2, 3],
                      (val) {
                        setState(() => _posteriorStage = val);
                      },
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStageSelector(
    String title,
    int? current,
    List<int> allowed,
    ValueChanged<int?> onSelect,
  ) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final bool isCompact = constraints.maxWidth < 460;

        Widget buildChip(int stage) {
          final isSelected = current == stage;
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2.5),
            child: SizedBox(
              width: 48,
              height: 32,
              child: ChoiceChip(
                showCheckmark: false,
                visualDensity: VisualDensity.compact,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                label: Center(
                  child: Text(
                    'S$stage',
                    style: TextStyle(
                      color: isSelected
                          ? Colors.white
                          : const Color(0xFF334155),
                      fontWeight: isSelected
                          ? FontWeight.bold
                          : FontWeight.w600,
                      fontSize: 12,
                    ),
                  ),
                ),
                selected: isSelected,
                selectedColor: AppTheme.primaryTeal,
                backgroundColor: const Color(0xFFF1F5F9),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(6),
                  side: BorderSide(
                    color: isSelected
                        ? AppTheme.primaryTeal
                        : const Color(0xFFCBD5E1),
                    width: isSelected ? 1.5 : 1,
                  ),
                ),
                padding: EdgeInsets.zero,
                labelPadding: EdgeInsets.zero,
                onSelected: (sel) => onSelect(sel ? stage : null),
              ),
            ),
          );
        }

        if (isCompact) {
          final compactChips = Row(
            mainAxisSize: MainAxisSize.min,
            children: allowed.map((stage) => buildChip(stage)).toList(),
          );

          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF1E293B),
                ),
              ),
              const SizedBox(height: 6),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: compactChips,
              ),
            ],
          );
        }

        // Wide layout: exactly 5 slots so S0..S4 are in identical column positions
        final alignedChips = Row(
          mainAxisSize: MainAxisSize.min,
          children: List.generate(5, (index) {
            final stage = index;
            final isAllowed = allowed.contains(stage);
            if (!isAllowed) {
              return const Padding(
                padding: EdgeInsets.symmetric(horizontal: 2.5),
                child: SizedBox(width: 48, height: 32),
              );
            }
            return buildChip(stage);
          }),
        );

        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF1E293B),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              alignedChips,
            ],
          ),
        );
      },
    );
  }

  Widget _buildDiagnosesAndSurgerySection() {
    final lookupState = ref.watch(masterLookupProvider);
    final activeDiagItems = lookupState.activeDiagnoses;
    final List<String> diagnosesList = activeDiagItems.isNotEmpty
        ? activeDiagItems.map((d) => d.labelEn).toList()
        : ClinicalConstants.defaultDiagnoses;

    String getDiagnosisDisplayLabel(String diag) {
      final masterItem = activeDiagItems.cast<LookupItemModel?>().firstWhere(
        (d) => d != null && d.labelEn.toLowerCase() == diag.toLowerCase(),
        orElse: () => null,
      );
      final labelNe =
          (masterItem != null &&
              masterItem.labelNe.isNotEmpty &&
              masterItem.labelNe.toLowerCase() !=
                  masterItem.labelEn.toLowerCase())
          ? masterItem.labelNe
          : NepaliLocalizationService.translate(diag);
      return (labelNe.isNotEmpty && labelNe.toLowerCase() != diag.toLowerCase())
          ? '$labelNe ($diag)'
          : diag;
    }

    return Card(
      elevation: 1,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '4. Diagnoses & Surgical Evaluation (${_selectedDiagnoses.length} selected)',
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: diagnosesList.map((d) {
                final isSelected = _selectedDiagnoses.any(
                  (x) => x.toLowerCase().trim() == d.toLowerCase().trim(),
                );
                return FilterChip(
                  visualDensity: VisualDensity.compact,
                  label: Text(
                    getDiagnosisDisplayLabel(d),
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: isSelected
                          ? FontWeight.bold
                          : FontWeight.normal,
                    ),
                  ),
                  selected: isSelected,
                  selectedColor: AppTheme.primaryLight,
                  checkmarkColor: AppTheme.primaryTeal,
                  onSelected: (val) {
                    setState(() {
                      if (val) {
                        _selectedDiagnoses.add(d);
                      } else {
                        _selectedDiagnoses.removeWhere(
                          (x) =>
                              x.toLowerCase().trim() == d.toLowerCase().trim(),
                        );
                      }
                    });
                  },
                );
              }).toList(),
            ),
            const SizedBox(height: 16),
            Material(
              color: const Color(0xFFF8FAFC),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
                side: const BorderSide(color: Color(0xFFE2E8F0)),
              ),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(6),
                          decoration: BoxDecoration(
                            color: AppTheme.primaryTeal.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: const Icon(
                            Icons.medical_services_rounded,
                            size: 16,
                            color: AppTheme.primaryTeal,
                          ),
                        ),
                        const SizedBox(width: 8),
                        const Expanded(
                          child: Text(
                            'Surgical Evaluation & Intervention (शल्यक्रिया मूल्याङ्कन)',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 13,
                              color: Color(0xFF1E293B),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text(
                        'Surgery Performed (शल्यक्रिया भएको हो?)',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                        ),
                      ),
                      subtitle: const Text(
                        'Indicate if surgical intervention was performed prior to or during follow-up',
                        style: TextStyle(
                          fontSize: 11,
                          color: Color(0xFF64748B),
                        ),
                      ),
                      value: _surgeryDone,
                      activeThumbColor: AppTheme.primaryTeal,
                      onChanged: (val) {
                        setState(() {
                          _surgeryDone = val;
                          if (!_surgeryDone) _selectedSurgeryType = null;
                        });
                      },
                    ),
                    if (_surgeryDone) ...[
                      const SizedBox(height: 10),
                      const Text(
                        'Surgical Route / Procedure Type (शल्यक्रियाको प्रकार):',
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 12,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children:
                            [
                              'Open surgery',
                              'Laparoscopy',
                              'Vaginal route',
                            ].map((type) {
                              final isSelected = _selectedSurgeryType == type;
                              return ChoiceChip(
                                showCheckmark: false,
                                label: Text(type),
                                selected: isSelected,
                                selectedColor: AppTheme.primaryTeal.withValues(
                                  alpha: 0.2,
                                ),
                                labelStyle: TextStyle(
                                  color: isSelected
                                      ? AppTheme.primaryTeal
                                      : const Color(0xFF334155),
                                  fontWeight: isSelected
                                      ? FontWeight.bold
                                      : FontWeight.w500,
                                  fontSize: 11.5,
                                ),
                                onSelected: (selected) {
                                  setState(() {
                                    _selectedSurgeryType = selected
                                        ? type
                                        : null;
                                  });
                                },
                              );
                            }).toList(),
                      ),
                      const SizedBox(height: 18),
                    ] else ...[
                      const SizedBox(height: 8),
                    ],
                    Builder(
                      builder: (context) {
                        final lookupState = ref.watch(masterLookupProvider);
                        final Set<String> referralHospitalsSet = {};
                        for (final h in lookupState.activeReferralHospitals) {
                          final name = h.labelEn.trim();
                          final low = name.toLowerCase();
                          if (name.isNotEmpty &&
                              !RegExp(r'^\(.*\)$').hasMatch(name) &&
                              name != 'Health Post' &&
                              name != 'GynaeSupport Nurse' &&
                              !low.contains('scheer') &&
                              !low.contains('model')) {
                            referralHospitalsSet.add(name);
                          }
                        }
                        // If no active referral hospitals configured for the camp, fallback to defaults
                        if (referralHospitalsSet.isEmpty) {
                          for (final h in ClinicalConstants.referralHospitals) {
                            final name = h.trim();
                            final low = name.toLowerCase();
                            if (name.isNotEmpty &&
                                !RegExp(r'^\(.*\)$').hasMatch(name) &&
                                !low.contains('scheer') &&
                                !low.contains('model')) {
                              referralHospitalsSet.add(name);
                            }
                          }
                        }
                        if (_surgicalReferral != null &&
                            _surgicalReferral!.trim().isNotEmpty &&
                            !RegExp(r'^\(.*\)$').hasMatch(_surgicalReferral!.trim()) &&
                            !_surgicalReferral!.toLowerCase().contains('scheer') &&
                            !_surgicalReferral!.toLowerCase().contains('model')) {
                          referralHospitalsSet.add(_surgicalReferral!.trim());
                        }

                        final referralHospitalsList =
                            referralHospitalsSet.toList()..sort(
                              (a, b) =>
                                  a.toLowerCase().compareTo(b.toLowerCase()),
                            );

                        final safeSurgicalReferral =
                            (_surgicalReferral != null &&
                                referralHospitalsSet.contains(
                                  _surgicalReferral!.trim(),
                                ) &&
                                !_surgicalReferral!.toLowerCase().contains(
                                  'scheer',
                                ) &&
                                !_surgicalReferral!.toLowerCase().contains(
                                  'model',
                                ))
                            ? _surgicalReferral!.trim()
                            : null;

                        return DropdownButtonFormField<String>(
                          key: ValueKey(
                            'surgical_referral_$safeSurgicalReferral',
                          ),
                          initialValue: safeSurgicalReferral,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Surgical Referral Center (शल्यक्रिया सिफारिस अस्पताल)',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                          items: [
                            const DropdownMenuItem(
                              value: null,
                              child: Text('No Surgical Referral'),
                            ),
                            ...referralHospitalsList.map(
                              (h) => DropdownMenuItem(value: h, child: Text(h)),
                            ),
                          ],
                          onChanged: (val) =>
                              setState(() => _surgicalReferral = val),
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildManagementSection() {
    final lookupState = ref.watch(masterLookupProvider);
    final activeMedItems = lookupState.activeMedicines;
    final List<String> medicinesList = activeMedItems.isNotEmpty
        ? activeMedItems.map((m) => m.labelEn).toList()
        : ClinicalConstants.defaultMedications;

    String getMedicationDisplayLabel(String med) {
      final masterItem = activeMedItems.cast<LookupItemModel?>().firstWhere(
        (m) => m != null && m.labelEn.toLowerCase() == med.toLowerCase(),
        orElse: () => null,
      );
      final labelNe =
          (masterItem != null &&
              masterItem.labelNe.isNotEmpty &&
              masterItem.labelNe.toLowerCase() !=
                  masterItem.labelEn.toLowerCase())
          ? masterItem.labelNe
          : '';
      return labelNe.isNotEmpty ? '$med ($labelNe)' : med;
    }

    return Card(
      elevation: 1,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '5. Prescription & Follow-up Destination (${_selectedMedications.length} selected)',
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: medicinesList.map((med) {
                final isSelected = _selectedMedications.any(
                  (x) => x.toLowerCase().trim() == med.toLowerCase().trim(),
                );
                return FilterChip(
                  visualDensity: VisualDensity.compact,
                  label: Text(
                    getMedicationDisplayLabel(med),
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: isSelected
                          ? FontWeight.bold
                          : FontWeight.normal,
                    ),
                  ),
                  selected: isSelected,
                  selectedColor: AppTheme.primaryTeal.withValues(alpha: 0.2),
                  onSelected: (selected) {
                    setState(() {
                      if (selected) {
                        _selectedMedications.add(med);
                      } else {
                        _selectedMedications.removeWhere(
                          (x) =>
                              x.toLowerCase().trim() ==
                              med.toLowerCase().trim(),
                        );
                      }
                    });
                  },
                );
              }).toList(),
            ),
            const SizedBox(height: 14),
            const Divider(height: 1),
            const SizedBox(height: 12),
            const Text(
              'Specialized Counseling (परामर्श सेवा):',
              style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12.5),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children:
                  [
                    'weak pelvic floor',
                    'POP',
                    'stress incontinence',
                    'urge incontinence',
                    'abdominal pain',
                    'pelvic floor exercises',
                    'pessary care & hygiene',
                  ].map((c) {
                    final isSelected = _selectedCounseling.contains(c);
                    return FilterChip(
                      visualDensity: VisualDensity.compact,
                      label: Text(
                        c,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: isSelected
                              ? FontWeight.bold
                              : FontWeight.normal,
                        ),
                      ),
                      selected: isSelected,
                      selectedColor: AppTheme.primaryLight,
                      checkmarkColor: AppTheme.primaryTeal,
                      onSelected: (val) {
                        setState(() {
                          if (val) {
                            _selectedCounseling.add(c);
                          } else {
                            _selectedCounseling.remove(c);
                          }
                        });
                      },
                    );
                  }).toList(),
            ),
            const SizedBox(height: 14),
            const Text(
              'Pessary Fitting & Continuity of Care (पेसरी तथा निरन्तर हेरचाह):',
              style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12.5),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Builder(
                    builder: (context) {
                      final Set<String> pessaryTypesSet = {
                        'ring',
                        'ring with support',
                        'ring with knob',
                      };
                      if (_pessaryType != null &&
                          _pessaryType!.trim().isNotEmpty) {
                        pessaryTypesSet.add(_pessaryType!.trim());
                      }
                      final safePessaryType =
                          (_pessaryType != null &&
                              pessaryTypesSet.contains(_pessaryType!.trim()))
                          ? _pessaryType!.trim()
                          : null;

                      return DropdownButtonFormField<String>(
                        key: ValueKey('pessary_type_$safePessaryType'),
                        initialValue: safePessaryType,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Pessary Fitted / Type',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        items: [
                          const DropdownMenuItem(
                            value: null,
                            child: Text('None'),
                          ),
                          ...pessaryTypesSet.map(
                            (p) => DropdownMenuItem(value: p, child: Text(p)),
                          ),
                        ],
                        onChanged: (val) => setState(() => _pessaryType = val),
                      );
                    },
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextFormField(
                    initialValue: _pessarySize,
                    decoration: const InputDecoration(
                      labelText: 'Pessary Size (साइज mm)',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    onChanged: (val) =>
                        setState(() => _pessarySize = val.isEmpty ? null : val),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text(
                'Further Follow-Up Needed? (थप फलो-अप आवश्यक छ?)',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5),
              ),
              subtitle: const Text(
                'Check if patient requires ongoing review or scheduled clinic revisit',
                style: TextStyle(fontSize: 11),
              ),
              value: _followUpNeeded,
              activeThumbColor: AppTheme.primaryTeal,
              onChanged: (val) => setState(() {
                _followUpNeeded = val;
                if (!val) _followUpDestination = null;
              }),
            ),
            Builder(
              builder: (context) {
                bool isValidHospitalOption(String raw) {
                  final name = raw.trim();
                  if (name.isEmpty) return false;
                  if (RegExp(r'^\(.*\)$').hasMatch(name)) return false;
                  final low = name.toLowerCase();
                  if (low == 'health post' ||
                      low == 'local health post' ||
                      low == 'gynaesupport nurse' ||
                      low == 'no follow up needed' ||
                      low.contains('scheer') ||
                      low.contains('model')) {
                    return false;
                  }
                  return true;
                }

                final Set<String> hospitalDestSet = {};
                for (final h in lookupState.activeReferralHospitals) {
                  if (isValidHospitalOption(h.labelEn)) {
                    hospitalDestSet.add(h.labelEn.trim());
                  }
                }
                if (hospitalDestSet.isEmpty) {
                  for (final h in ClinicalConstants.referralHospitals) {
                    if (isValidHospitalOption(h)) {
                      hospitalDestSet.add(h.trim());
                    }
                  }
                }
                if (_followUpDestination != null &&
                    isValidHospitalOption(_followUpDestination!)) {
                  hospitalDestSet.add(_followUpDestination!.trim());
                }

                final hospitalDestList = hospitalDestSet.toList()
                  ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));

                final allAllowedDests = <String>{
                  'Health Post',
                  'GynaeSupport Nurse',
                  ...hospitalDestList,
                };

                final normalizedCurDest =
                    _followUpDestination?.trim().toLowerCase() ==
                            'local health post'
                        ? 'Health Post'
                        : _followUpDestination?.trim();

                final safeFollowUpDest =
                    (normalizedCurDest != null &&
                        allAllowedDests.contains(normalizedCurDest))
                    ? normalizedCurDest
                    : null;

                return DropdownButtonFormField<String>(
                  key: ValueKey('follow_up_destination_$safeFollowUpDest'),
                  initialValue: safeFollowUpDest,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Follow-Up Destination / Hospital',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: [
                    const DropdownMenuItem(
                      value: null,
                      child: Text('None / Not Specified'),
                    ),
                    const DropdownMenuItem(
                      value: 'Health Post',
                      child: Text('Health Post (स्वास्थ्य चौकी)'),
                    ),
                    const DropdownMenuItem(
                      value: 'GynaeSupport Nurse',
                      child: Text('GynaeSupport Nurse (गाइने नर्स)'),
                    ),
                    ...hospitalDestList.map(
                      (h) => DropdownMenuItem(value: h, child: Text(h)),
                    ),
                  ],
                  onChanged: (val) => setState(() {
                    _followUpDestination = val;
                    if (val != null) _followUpNeeded = true;
                  }),
                );
              },
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _followUpNotesController,
              textCapitalization: TextCapitalization.characters,
              inputFormatters: [const UpperCaseTextFormatter()],
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'FINAL FOLLOW-UP NOTES / COUNSELING [BLOCK LETTERS]',
                hintText: 'e.g. RING PESSARY CLEANED AND REINSERTED, PATIENT ADVISED REGULAR HYGIENE',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
            Builder(
              builder: (context) {
                final campState = ref.watch(campStateProvider);
                final cCamp =
                    widget.camp ??
                    campState.camps.cast<CampModel?>().firstWhere(
                      (c) => c?.id == widget.patient.campId,
                      orElse: () => null,
                    );
                if (!(cCamp?.showDoctorOnForms ?? false)) {
                  return const SizedBox.shrink();
                }
                final doctors = cCamp?.doctorNames.isNotEmpty == true
                    ? cCamp!.doctorNames
                    : (cCamp?.doctorName.isNotEmpty == true
                          ? [cCamp!.doctorName]
                          : <String>[]);

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SizedBox(height: 14),
                    const Divider(height: 1),
                    const SizedBox(height: 12),
                    const Text(
                      'Attending / Examining Doctor(s) (जाँच गर्ने चिकित्सकहरू):',
                      style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12.5),
                    ),
                    const SizedBox(height: 6),
                    if (doctors.isEmpty)
                      const Text(
                        'No specific doctors assigned to this camp. Default staff record will be logged.',
                        style: TextStyle(
                          fontSize: 11,
                          fontStyle: FontStyle.italic,
                          color: Colors.blueGrey,
                        ),
                      )
                    else
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: doctors.map((doc) {
                          final isSelected = _selectedDoctors.contains(doc);
                          return FilterChip(
                            avatar: CircleAvatar(
                              radius: 10,
                              backgroundColor: isSelected
                                  ? Colors.white
                                  : AppTheme.primaryTeal.withValues(alpha: 0.2),
                              child: Icon(
                                Icons.person,
                                size: 12,
                                color: isSelected
                                    ? AppTheme.primaryTeal
                                    : Colors.blueGrey,
                              ),
                            ),
                            label: Text(
                              doc,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: isSelected
                                    ? FontWeight.bold
                                    : FontWeight.normal,
                              ),
                            ),
                            selected: isSelected,
                            selectedColor: AppTheme.primaryTeal.withValues(
                              alpha: 0.2,
                            ),
                            checkmarkColor: AppTheme.primaryTeal,
                            onSelected: (selected) {
                              setState(() {
                                if (selected) {
                                  _selectedDoctors.add(doc);
                                } else {
                                  _selectedDoctors.remove(doc);
                                }
                              });
                            },
                          );
                        }).toList(),
                      ),
                  ],
                );
              },
            ),
            Builder(
              builder: (context) {
                final campState = ref.watch(campStateProvider);
                final cCamp =
                    widget.camp ??
                    campState.camps.cast<CampModel?>().firstWhere(
                      (c) => c?.id == widget.patient.campId,
                      orElse: () => null,
                    );
                if (!(cCamp?.showNurseOnForms ?? false)) {
                  return const SizedBox.shrink();
                }
                final nurses = cCamp?.nurseProfiles ?? <NurseProfile>[];

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SizedBox(height: 14),
                    const Divider(height: 1),
                    const SizedBox(height: 12),
                    const Text(
                      'Attending / Assisting Nurse(s) (सेवा दिने नर्सहरू):',
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 12.5,
                        color: Color(0xFF81005D),
                      ),
                    ),
                    const SizedBox(height: 6),
                    if (nurses.isEmpty)
                      const Text(
                        'No specific nurses assigned to this camp in camp settings.',
                        style: TextStyle(
                          fontSize: 11,
                          fontStyle: FontStyle.italic,
                          color: Colors.blueGrey,
                        ),
                      )
                    else
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: nurses.map((nurse) {
                          final nurseKey = nurse.displayName;
                          final isSelected =
                              _selectedNurses.contains(nurseKey) ||
                              _selectedNurses.any(
                                (n) =>
                                    n.toLowerCase().trim() ==
                                    nurse.name.toLowerCase().trim(),
                              );
                          return FilterChip(
                            avatar: CircleAvatar(
                              radius: 10,
                              backgroundColor: isSelected
                                  ? Colors.white
                                  : const Color(0xFF81005D).withValues(alpha: 0.15),
                              child: Icon(
                                Icons.badge_outlined,
                                size: 12,
                                color: isSelected
                                    ? const Color(0xFF81005D)
                                    : Colors.pink.shade700,
                              ),
                            ),
                            label: Text(
                              nurse.formattedLabel,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: isSelected
                                    ? FontWeight.bold
                                    : FontWeight.normal,
                              ),
                            ),
                            selected: isSelected,
                            selectedColor: const Color(0xFFFCE7F3),
                            checkmarkColor: const Color(0xFF81005D),
                            onSelected: (selected) {
                              setState(() {
                                if (selected) {
                                  _selectedNurses.add(nurseKey);
                                } else {
                                  _selectedNurses.remove(nurseKey);
                                  _selectedNurses.removeWhere(
                                    (n) =>
                                        n.toLowerCase().trim() ==
                                        nurse.name.toLowerCase().trim(),
                                  );
                                }
                              });
                            },
                          );
                        }).toList(),
                      ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
