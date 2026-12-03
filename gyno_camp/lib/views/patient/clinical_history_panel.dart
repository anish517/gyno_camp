import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';
import '../../core/constants/clinical_constants.dart';
import '../../core/services/file_download_helper.dart';
import '../../core/services/nepali_localization_service.dart';
import '../../core/services/pdf_report_service.dart';
import '../../core/services/session_service.dart';
import '../../core/theme/app_theme.dart';
import '../../models/camp_model.dart';
import '../../models/clinical_visit_model.dart';
import '../../models/ocr_scan_result_model.dart';
import '../../models/patient_model.dart';
import '../../repositories/ocr_repository.dart';
import '../../repositories/patient_repository.dart';
import '../../viewmodels/ocr_scan_viewmodel.dart';
import '../../viewmodels/sync_viewmodel.dart';
import '../scanner/form_scan_view.dart';
import 'clinical_assessment_view.dart';
import 'patient_follow_up_form_view.dart';
import 'patient_registration_view.dart';

class ClinicalHistoryPanel extends ConsumerStatefulWidget {
  final PatientModel patient;
  final CampModel? camp;
  final String orgName;
  final IPatientRepository repo;
  final IOcrRepository? ocrRepo;
  final VoidCallback? onDataModified;

  const ClinicalHistoryPanel({
    super.key,
    required this.patient,
    required this.camp,
    required this.orgName,
    required this.repo,
    this.ocrRepo,
    this.onDataModified,
  });

  @override
  ConsumerState<ClinicalHistoryPanel> createState() => _ClinicalHistoryPanelState();
}

class _ClinicalHistoryPanelState extends ConsumerState<ClinicalHistoryPanel> {
  late Future<List<ClinicalVisitModel>> _visitsFuture;
  List<ClinicalVisitModel>? _cachedVisits;
  late Future<List<OfflineScanQueueItem>> _scanPhotosFuture;
  ProviderSubscription<List<OfflineScanQueueItem>>? _ocrQueueSub;
  ProviderSubscription<int>? _syncSub;
  bool _depsInitialized = false;
  late PatientModel _patient;
  late IOcrRepository _ocrRepo;
  bool _dlDossier = false;
  final Set<String> _downloadingSlipIds = {};
  int _mobileTabIndex = 1; // 0 = Profile & Obstetric Overview, 1 = Clinical Timeline & Encounters
  bool _isReloading = false;

  Future<void> _downloadFollowUpEncounterSlip(ClinicalVisitModel visit) async {
    if (_downloadingSlipIds.contains(visit.id)) return;
    setState(() => _downloadingSlipIds.add(visit.id));
    try {
      final bytes = await PdfReportService().generateFollowUpEncounterSlipPdf(
        patient: _patient,
        visit: visit,
        camp: widget.camp,
        organizationName: widget.orgName,
      );
      final filename = ReportFilenameHelper.encounterSlip(_patient.patientId, visit.visitDate);
      final result = await FileDownloadHelper.saveAndDownloadFile(
        bytes: bytes,
        filename: filename,
        mimeType: 'application/pdf',
        autoOpen: true,
      );
      if (mounted) {
        FileDownloadHelper.showDownloadFeedback(context, result, forceForegroundModal: true);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error generating follow-up slip: $e'), backgroundColor: AppTheme.dangerRose),
        );
      }
    } finally {
      if (mounted) setState(() => _downloadingSlipIds.remove(visit.id));
    }
  }

  IOcrRepository _resolveOcrRepo() {
    if (widget.ocrRepo != null) return widget.ocrRepo!;
    try {
      return ProviderScope.containerOf(context, listen: false).read(ocrRepositoryProvider);
    } catch (_) {
      return OcrRepository();
    }
  }

  Future<List<ClinicalVisitModel>> _fetchAndCacheVisits([PatientModel? pat]) async {
    final target = pat ?? _patient;
    final list = await widget.repo.getClinicalVisits(
      target.patientId,
      patientUuid: target.id,
    );
    _cachedVisits = list;
    return list;
  }

  String _patientContentSignature(PatientModel p) {
    final map = Map<String, dynamic>.from(p.toMap())
      ..remove('synced_at')
      ..remove('is_synced');
    return jsonEncode(map);
  }

  String _visitsContentSignature(List<ClinicalVisitModel> visits) {
    final list = visits.map((v) {
      final map = Map<String, dynamic>.from(v.toMap())..remove('is_synced');
      return map;
    }).toList();
    return jsonEncode(list);
  }

  @override
  void initState() {
    super.initState();
    _patient = widget.patient;
    _ocrRepo = widget.ocrRepo ?? OcrRepository();
    _visitsFuture = _fetchAndCacheVisits(_patient);
    _scanPhotosFuture = _ocrRepo.getScanPhotoArchiveForPatient(
      patientUuid: _patient.id,
      patientId: _patient.patientId,
      campId: _patient.campId,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_depsInitialized) {
      _depsInitialized = true;
      final resolvedRepo = _resolveOcrRepo();
      if (!identical(resolvedRepo, _ocrRepo)) {
        _ocrRepo = resolvedRepo;
        _scanPhotosFuture = _ocrRepo.getScanPhotoArchiveForPatient(
          patientUuid: _patient.id,
          patientId: _patient.patientId,
          campId: _patient.campId,
        );
      }
      try {
        final container = ProviderScope.containerOf(context, listen: false);
        _ocrQueueSub = container.listen<List<OfflineScanQueueItem>>(
          ocrScanProvider.select((s) => s.offlineQueue),
          (_, _) {
            if (mounted) _refreshScanPhotos();
          },
        );
        _syncSub = container.listen<int>(
          syncStateProvider.select((s) => s.dataRevision),
          (prev, next) {
            if (prev != next && mounted) {
              _reloadPatientAndVisits();
            }
          },
        );
      } catch (_) {
        // Standalone test mount without ProviderScope
      }
    }
  }

  @override
  void dispose() {
    _ocrQueueSub?.close();
    _syncSub?.close();
    super.dispose();
  }

  Future<void> _reloadPatientAndVisits({bool force = false}) async {
    if (_isReloading || !mounted) return;
    _isReloading = true;
    try {
      PatientModel? latestPatient;
      try {
        latestPatient = await widget.repo.getPatientByPatientId(_patient.id);
        latestPatient ??= await widget.repo.getPatientByPatientId(_patient.patientId);
      } catch (_) {
        // Standalone test stubs may not implement getPatientByPatientId
      }
      final effectivePatient = latestPatient ?? _patient;
      final latestVisits = await widget.repo.getClinicalVisits(
        effectivePatient.patientId,
        patientUuid: effectivePatient.id,
      );
      if (!mounted) return;

      final patientChanged = latestPatient != null &&
          _patientContentSignature(latestPatient) != _patientContentSignature(_patient);
      final visitsChanged = _cachedVisits == null ||
          _visitsContentSignature(latestVisits) != _visitsContentSignature(_cachedVisits!);

      if (!force && !patientChanged && !visitsChanged) {
        return;
      }

      setState(() {
        if (latestPatient != null) {
          _patient = latestPatient;
        }
        _cachedVisits = latestVisits;
        _visitsFuture = Future.value(latestVisits);
      });
    } catch (_) {
    } finally {
      _isReloading = false;
    }
  }

  void _refreshScanPhotos() {
    setState(() {
      _scanPhotosFuture = _ocrRepo.getScanPhotoArchiveForPatient(
        patientUuid: _patient.id,
        patientId: _patient.patientId,
        campId: _patient.campId,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = _patient;
    final fmt = DateFormat('dd MMM yyyy');
    final sd = DateFormat('dd MMM yyyy');
    return LayoutBuilder(
      builder: (context, constraints) {
        final isMobile = constraints.maxWidth < 650;

        return SafeArea(
          top: true,
          bottom: true,
          child: Column(children: [
            _topBar(p, isMobile: isMobile),
            Expanded(child: FutureBuilder<List<ClinicalVisitModel>>(
              future: _visitsFuture,
              initialData: _cachedVisits,
              builder: (ctx, snap) {
                if (snap.connectionState == ConnectionState.waiting && _cachedVisits == null) {
                  return const Center(child: CircularProgressIndicator());
                }
                final visits = snap.data ?? _cachedVisits ?? const [];

                if (isMobile) {
                  return Column(
                    children: [
                      // Mobile segmented switcher: Overview vs Visits
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                        color: const Color(0xFFF1F5F9),
                        child: Row(
                          children: [
                            Expanded(
                              child: InkWell(
                                onTap: () => setState(() => _mobileTabIndex = 0),
                                borderRadius: BorderRadius.circular(8),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(vertical: 8),
                                  decoration: BoxDecoration(
                                    color: _mobileTabIndex == 0 ? Colors.white : Colors.transparent,
                                    borderRadius: BorderRadius.circular(8),
                                    boxShadow: _mobileTabIndex == 0
                                        ? const [BoxShadow(color: Color(0x0F000000), blurRadius: 4, offset: Offset(0, 1))]
                                        : null,
                                  ),
                                  child: Center(
                                    child: Text(
                                      'Patient Profile & History',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: _mobileTabIndex == 0 ? FontWeight.bold : FontWeight.w600,
                                        color: _mobileTabIndex == 0 ? AppTheme.primaryTeal : const Color(0xFF64748B),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: InkWell(
                                onTap: () => setState(() => _mobileTabIndex = 1),
                                borderRadius: BorderRadius.circular(8),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(vertical: 8),
                                  decoration: BoxDecoration(
                                    color: _mobileTabIndex == 1 ? Colors.white : Colors.transparent,
                                    borderRadius: BorderRadius.circular(8),
                                    boxShadow: _mobileTabIndex == 1
                                        ? const [BoxShadow(color: Color(0x0F000000), blurRadius: 4, offset: Offset(0, 1))]
                                        : null,
                                  ),
                                  child: Center(
                                    child: Text(
                                      'Encounters (${visits.length})',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: _mobileTabIndex == 1 ? FontWeight.bold : FontWeight.w600,
                                        color: _mobileTabIndex == 1 ? AppTheme.primaryTeal : const Color(0xFF64748B),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Expanded(
                        child: _mobileTabIndex == 0
                            ? _sidebar(p, visits, sd, isMobile: true)
                            : _timeline(visits, fmt, isMobile: true),
                      ),
                    ],
                  );
                }

                return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  SizedBox(width: 240, child: _sidebar(p, visits, sd, isMobile: false)),
                  Expanded(child: _timeline(visits, fmt, isMobile: false)),
                ]);
              },
            )),
            _bottomBar(isMobile: isMobile),
          ]),
        );
      },
    );
  }

  Widget _topBar(PatientModel p, {bool isMobile = false}) => Container(
    padding: EdgeInsets.symmetric(horizontal: isMobile ? 14 : 20, vertical: 12),
    decoration: const BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.only(topLeft: Radius.circular(20)),
      boxShadow: [BoxShadow(color: Color(0x0F000000), blurRadius: 6, offset: Offset(0, 2))],
    ),
    child: Row(children: [
      Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(color: AppTheme.primaryTeal.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(10)),
        child: const Icon(Icons.history_edu_rounded, color: AppTheme.primaryTeal, size: 24),
      ),
      const SizedBox(width: 10),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Clinical History & Dossier',
              style: TextStyle(
                fontSize: isMobile ? 15 : 17.5,
                fontWeight: FontWeight.bold,
                color: const Color(0xFF0F172A),
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            if (widget.camp != null || p.campCode.isNotEmpty) ...[
              const SizedBox(height: 2),
              Row(
                children: [
                  const Icon(Icons.campaign_outlined, size: 12, color: AppTheme.primaryTeal),
                  const SizedBox(width: 3),
                  Expanded(
                    child: Text(
                      widget.camp?.name ?? 'Camp: ${p.campCode}',
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.primaryTeal,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
      const SizedBox(width: 6),
      if (isMobile)
        IconButton(
          tooltip: 'Edit Page 1',
          style: IconButton.styleFrom(
            foregroundColor: AppTheme.primaryTeal,
            side: const BorderSide(color: AppTheme.primaryTeal),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            padding: const EdgeInsets.all(8),
          ),
          icon: const Icon(Icons.edit_note_rounded, size: 18),
          onPressed: () async {
            final updated = await Navigator.push<PatientModel?>(
              context,
              MaterialPageRoute(
                builder: (_) => PatientRegistrationView(patientToEdit: _patient),
              ),
            );
            if (updated != null && mounted) {
              setState(() {
                _patient = updated;
              });
              widget.onDataModified?.call();
            }
          },
        )
      else
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            foregroundColor: AppTheme.primaryTeal,
            side: const BorderSide(color: AppTheme.primaryTeal),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          ),
          icon: const Icon(Icons.edit_note_rounded, size: 16),
          label: const Text('Edit Page 1', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
          onPressed: () async {
            final updated = await Navigator.push<PatientModel?>(
              context,
              MaterialPageRoute(
                builder: (_) => PatientRegistrationView(patientToEdit: _patient),
              ),
            );
            if (updated != null && mounted) {
              setState(() {
                _patient = updated;
              });
              widget.onDataModified?.call();
            }
          },
        ),
      const SizedBox(width: 6),
      IconButton(
        tooltip: 'Delete Patient Record',
        style: IconButton.styleFrom(
          foregroundColor: AppTheme.dangerRose,
          backgroundColor: const Color(0xFFFFF1F2),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        ),
        icon: const Icon(Icons.delete_outline_rounded, size: 19),
        onPressed: () async {
          final confirmed = await showDialog<bool>(
            context: context,
            builder: (ctx) => AlertDialog(
              title: const Text('Delete Patient Record?'),
              content: Text(
                'Are you sure you want to permanently delete ${_patient.fullName} (ID: ${_patient.patientId}) and all associated clinical visits?',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('Cancel'),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.dangerRose,
                    foregroundColor: Colors.white,
                  ),
                  onPressed: () => Navigator.pop(ctx, true),
                  child: const Text('Delete Permanently'),
                ),
              ],
            ),
          );
          if (confirmed == true && mounted) {
            try {
              await widget.repo.deletePatient(
                _patient.id,
                deviceId: SessionService.current?.getRegisteredDeviceId() ?? 'dev-local',
              );
              widget.onDataModified?.call();
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    backgroundColor: const Color(0xFF0D9488),
                    content: Text('Deleted patient record ${_patient.fullName} (${_patient.patientId}).'),
                  ),
                );
                Navigator.of(context).pop();
              }
            } catch (e) {
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    backgroundColor: AppTheme.dangerRose,
                    content: Text('Failed to delete patient: $e'),
                  ),
                );
              }
            }
          }
        },
      ),
      const SizedBox(width: 6),
      IconButton(
        icon: const Icon(Icons.close_rounded, size: 20),
        style: IconButton.styleFrom(backgroundColor: const Color(0xFFF1F5F9)),
        onPressed: () => Navigator.of(context).pop(),
      ),
    ]),
  );

  Widget _sidebar(PatientModel p, List<ClinicalVisitModel> visits, DateFormat sd, {bool isMobile = false}) => Container(
    margin: EdgeInsets.all(isMobile ? 12 : 14),
    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: const Color(0xFFE2E8F0)), boxShadow: const [BoxShadow(color: Color(0x08000000), blurRadius: 8)]),
    child: SingleChildScrollView(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Center(child: Container(width: 60, height: 60, decoration: BoxDecoration(color: AppTheme.primaryTeal.withValues(alpha: 0.12), shape: BoxShape.circle),
        child: Center(child: Text(p.firstName.isNotEmpty ? p.firstName[0].toUpperCase() : '?', style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold, color: AppTheme.primaryTeal))))),
      const SizedBox(height: 10),
      Center(child: Text(p.fullName, textAlign: TextAlign.center, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: Color(0xFF0F172A)))),
      Center(child: Container(margin: const EdgeInsets.only(top: 4), padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(color: AppTheme.primaryTeal.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(6)),
        child: Text(p.patientId, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: AppTheme.primaryTeal)))),
      const SizedBox(height: 12), const Divider(color: Color(0xFFE2E8F0)), const SizedBox(height: 6),
      _infoRow(
        Icons.event_available_rounded,
        'Intake Date',
        NepaliLocalizationService.formatDualCalendarDate(p.intakeDate),
      ),
      _infoRow(Icons.cake_rounded, 'Age', p.age > 0 ? '${p.age} yrs' : 'Not recorded'),
      _infoRow(
        Icons.favorite_rounded,
        'Marital',
        p.maritalStatus.trim().isNotEmpty ? p.maritalStatus.trim() : 'Not recorded',
      ),
      _infoRow(
        Icons.location_on_rounded,
        'Address',
        () {
          final parts = <String>[
            if (p.ward.trim().isNotEmpty) 'Ward ${p.ward.trim()}',
            if (p.municipality.trim().isNotEmpty) p.municipality.trim(),
          ];
          return parts.isNotEmpty ? parts.join(', ') : 'Not recorded';
        }(),
      ),
      _infoRow(
        Icons.map_rounded,
        'District',
        p.district.trim().isNotEmpty ? p.district.trim() : 'Not recorded',
      ),
      if (p.province.trim().isNotEmpty) _infoRow(Icons.flag_outlined, 'Province', p.province.trim()),
      _infoRow(Icons.phone_rounded, 'Mobile', p.mobile.trim().isNotEmpty ? p.mobile.trim() : 'N/A'),
      if (p.spouseOrFatherName?.trim().isNotEmpty == true &&
          p.spouseOrFatherName!.trim().toLowerCase() != 'null')
        _infoRow(Icons.person_rounded, p.guardianShortRoleLabel, p.spouseOrFatherName!.trim()),
      if (p.contactPerson?.isNotEmpty == true)
        _infoRow(Icons.contact_phone_outlined, 'Contact', p.contactPerson!),
      if (p.contactMobile?.isNotEmpty == true)
        _infoRow(Icons.phone_iphone_rounded, 'Contact No.', p.contactMobile!),
      if (p.maritalAge != null)
        _infoRow(Icons.event_outlined, 'Age at Marriage', '${p.maritalAge} yrs'),
      if (!p.isUnassigned)
        _infoRow(
          Icons.layers_outlined,
          'Consultation Level',
          p.isCounseling
              ? 'Counseling (काउन्सिलिङ तह)'
              : 'Gynocheckup (गाइनो जाँच)',
        ),
      const SizedBox(height: 10), const Divider(color: Color(0xFFE2E8F0)), const SizedBox(height: 6),
      Row(
        children: [
          const Flexible(
            child: Text(
              'Obstetric History (प्रसूति विवरण)',
              style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF475569)),
            ),
          ),
          const SizedBox(width: 4),
          Tooltip(
            message: 'P: Parity/Deliveries (सुत्केरी संख्या)\nL: Living Children (जीवित सन्तान)\nA: Abortions/Losses (गर्भपतन)',
            child: const Icon(Icons.info_outline_rounded, size: 12, color: Color(0xFF94A3B8)),
          ),
        ],
      ),
      const SizedBox(height: 5),
      // Obstetrics from initial (chronologically earliest non-follow-up) visit; getClinicalVisits returns DESC order
      () {
        if (visits.isEmpty) {
          return const Text('No obstetric data', style: TextStyle(fontSize: 11, color: Color(0xFF94A3B8)));
        }
        final nonFollowUps = visits.where((vis) => !vis.isFollowUp).toList();
        final v = nonFollowUps.isNotEmpty
            ? nonFollowUps.firstWhere(
                (vis) => vis.deliveries != null || vis.livingChildren != null || vis.abortions != null,
                orElse: () => nonFollowUps.last,
              )
            : visits.firstWhere(
                (vis) => vis.deliveries != null || vis.livingChildren != null || vis.abortions != null,
                orElse: () => visits.last,
              );
        if (v.deliveries == null && v.livingChildren == null && v.abortions == null) {
          return const Text('Not recorded', style: TextStyle(fontSize: 11, color: Color(0xFF94A3B8)));
        }
        return Wrap(
          spacing: 5,
          runSpacing: 4,
          children: [
            _obsBadge('Deliveries (P)', v.deliveries?.toString() ?? '?', AppTheme.brandPurpleLight, AppTheme.brandPurple, tooltip: 'Parity / Total Deliveries (सुत्केरी संख्या)'),
            _obsBadge('Living (L)', v.livingChildren?.toString() ?? '?', const Color(0xFFF0FFF4), const Color(0xFF16A34A), tooltip: 'Living Children (जीवित सन्तान)'),
            _obsBadge('Losses (A)', v.abortions?.toString() ?? '?', const Color(0xFFFFF7ED), const Color(0xFFEA580C), tooltip: 'Abortions / Miscarriages (गर्भपतन वा खेर गएको)'),
          ],
        );
      }(),
      const SizedBox(height: 10), const Divider(color: Color(0xFFE2E8F0)), const SizedBox(height: 6),
      const Text('Reasons for Visit', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF475569))),
      const SizedBox(height: 4),
      p.reasonsForVisit.isEmpty
        ? const Text('None recorded', style: TextStyle(fontSize: 11, color: Color(0xFF94A3B8)))
        : Wrap(spacing: 4, runSpacing: 4, children: p.reasonsForVisit.map((r) => Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(color: AppTheme.brandPurpleLight, borderRadius: BorderRadius.circular(4), border: Border.all(color: AppTheme.brandPurpleBorder)),
            child: Text(r, style: const TextStyle(fontSize: 10, color: AppTheme.primaryDark)))).toList()),
      const SizedBox(height: 10), const Divider(color: Color(0xFFE2E8F0)), const SizedBox(height: 4),
      _consentRow('Consent to Treatment', p.consentTreatment),
      const SizedBox(height: 4),
      _consentRow('Consent to Store Data', p.consentStoreMedicalInfo),
      const SizedBox(height: 12),
      Container(padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(color: AppTheme.brandPurpleLight, borderRadius: BorderRadius.circular(8), border: Border.all(color: AppTheme.brandPurpleBorder)),
        child: Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [
          _statBadge('${visits.length}', 'Visits'),
          _statBadge('${visits.where((v) => v.isFollowUp).length}', 'FU'),
          if (visits.isNotEmpty)
            Flexible(
              child: () {
                final nonFu = visits.where((v) => !v.isFollowUp).toList();
                final firstVisit = nonFu.isNotEmpty
                    ? nonFu.reduce((a, b) => a.visitDate.isBefore(b.visitDate) ? a : b)
                    : visits.reduce((a, b) => a.visitDate.isBefore(b.visitDate) ? a : b);
                final src = firstVisit.visitDateSourceLabel(intakeDate: p.intakeDate);
                final shortSrc = src?.replaceFirst(' Date', '');
                final label = shortSrc != null
                    ? '1st Visit ($shortSrc)\n${sd.format(firstVisit.visitDate)}'
                    : '1st Visit\n${sd.format(firstVisit.visitDate)}';
                return Tooltip(
                  message: '${src ?? 'Visit Date'}: ${NepaliLocalizationService.formatDualCalendarDate(firstVisit.visitDate)}',
                  child: _statBadge(
                    NepaliLocalizationService.formatBsDateOnly(firstVisit.visitDate),
                    label,
                  ),
                );
              }(),
            ),
        ])),
      _buildScanPhotosSection(),
    ])),
  );

  Widget _buildScanPhotosSection() {
    return FutureBuilder<List<OfflineScanQueueItem>>(
      future: _scanPhotosFuture,
      builder: (context, snap) {
        final items = snap.data ?? const <OfflineScanQueueItem>[];
        if (items.isEmpty) return const SizedBox.shrink();

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 12),
            const Divider(color: Color(0xFFE2E8F0)),
            const SizedBox(height: 6),
            const Row(
              children: [
                Icon(Icons.photo_library_outlined, size: 14, color: AppTheme.primaryTeal),
                SizedBox(width: 5),
                Expanded(
                  child: Text(
                    'Scanned Yellow Form Photos',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF475569),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            ...items.map((item) {
              final p1 = item.page1Bytes;
              final p2 = item.page2Bytes;
              final hasP1 = p1 != null && p1.isNotEmpty;
              final hasP2 = p2 != null && p2.isNotEmpty;
              return Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: item.needsReview ? const Color(0xFFFFFBEB) : const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: item.needsReview ? Colors.amber.shade300 : const Color(0xFFE2E8F0),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        if (hasP1)
                          InkWell(
                            onTap: () => _showArchivedFormPreviewDialog(p1, p2, initialPage: 1),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(5),
                              child: Image.memory(
                                p1,
                                width: 36,
                                height: 46,
                                fit: BoxFit.cover,
                                errorBuilder: (_, _, _) => const Icon(Icons.image_outlined, size: 22),
                              ),
                            ),
                          ),
                        if (hasP1 && hasP2) const SizedBox(width: 6),
                        if (hasP2)
                          InkWell(
                            onTap: () => _showArchivedFormPreviewDialog(p1, p2, initialPage: 2),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(5),
                              child: Image.memory(
                                p2,
                                width: 36,
                                height: 46,
                                fit: BoxFit.cover,
                                errorBuilder: (_, _, _) => const Icon(Icons.image_outlined, size: 22),
                              ),
                            ),
                          ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                hasP1 && hasP2
                                    ? 'Page 1 & Page 2'
                                    : (hasP1 ? 'Page 1 Only' : 'Page 2 Only'),
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                  color: Color(0xFF0F172A),
                                ),
                              ),
                              const SizedBox(height: 2),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                                decoration: BoxDecoration(
                                  color: item.needsReview ? Colors.amber.shade100 : Colors.green.shade100,
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text(
                                  item.needsReview ? 'NEEDS REVIEW' : 'VERIFIED',
                                  style: TextStyle(
                                    fontSize: 9,
                                    fontWeight: FontWeight.bold,
                                    color: item.needsReview ? Colors.amber.shade900 : Colors.green.shade900,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                            ),
                            icon: const Icon(Icons.fact_check_outlined, size: 13),
                            label: const Text(
                              'Review & Correct',
                              style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold),
                            ),
                            onPressed: () async {
                              await ref
                                  .read(ocrScanProvider.notifier)
                                  .openArchivedScanForReview(item);
                              if (!context.mounted) return;
                              await Navigator.of(context).push(
                                MaterialPageRoute(builder: (_) => const FormScanView()),
                              );
                              if (mounted) {
                                await _reloadPatientAndVisits(force: true);
                                if (!mounted) return;
                                _refreshScanPhotos();
                                widget.onDataModified?.call();
                              }
                            },
                          ),
                        ),
                        const SizedBox(width: 4),
                        IconButton(
                          tooltip: 'Delete Stored Scan Photo (Keeps Patient Record)',
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(Icons.delete_outline, size: 16, color: AppTheme.dangerRose),
                          onPressed: () => _confirmDeletePatientScanPhoto(item),
                        ),
                      ],
                    ),
                  ],
                ),
              );
            }),
          ],
        );
      },
    );
  }

  Future<void> _showArchivedFormPreviewDialog(
    Uint8List? p1Bytes,
    Uint8List? p2Bytes, {
    int initialPage = 1,
  }) async {
    int currentPage = initialPage;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final activeBytes = currentPage == 1 ? (p1Bytes ?? p2Bytes) : (p2Bytes ?? p1Bytes);
          return Dialog(
            insetPadding: const EdgeInsets.all(16),
            child: Container(
              width: 720,
              height: 640,
              padding: const EdgeInsets.all(14),
              child: Column(
                children: [
                  Row(
                    children: [
                      const Icon(Icons.photo_library_outlined, color: AppTheme.primaryTeal),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Scanned Yellow Form — ${_patient.fullName} (${_patient.patientId})',
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.close),
                        onPressed: () => Navigator.of(ctx).pop(),
                      ),
                    ],
                  ),
                  if (p1Bytes != null && p2Bytes != null) ...[
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          child: ChoiceChip(
                            label: const Center(child: Text('Page 1 (Front)')),
                            selected: currentPage == 1,
                            onSelected: (_) => setDialogState(() => currentPage = 1),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: ChoiceChip(
                            label: const Center(child: Text('Page 2 (Back)')),
                            selected: currentPage == 2,
                            onSelected: (_) => setDialogState(() => currentPage = 2),
                          ),
                        ),
                      ],
                    ),
                  ],
                  const Divider(),
                  Expanded(
                    child: activeBytes != null
                        ? InteractiveViewer(
                            minScale: 0.7,
                            maxScale: 5.0,
                            child: Center(child: Image.memory(activeBytes, fit: BoxFit.contain)),
                          )
                        : const Center(child: Text('No image data available')),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _confirmDeletePatientScanPhoto(OfflineScanQueueItem item) async {
    final hasP1 = item.hasPage1;
    final hasP2 = item.hasPage2;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Stored Scan Photo?'),
        content: const Text(
          'This removes only the stored Yellow Form photo(s) to free storage. The patient and clinical visit record in the database will NOT be deleted.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          if (hasP1 && hasP2) ...[
            OutlinedButton(
              onPressed: () async {
                Navigator.of(ctx).pop();
                await ref.read(ocrScanProvider.notifier).deleteScanPhoto(item.id, pageNumber: 1);
                _refreshScanPhotos();
              },
              child: const Text('Delete Page 1 Photo'),
            ),
            OutlinedButton(
              onPressed: () async {
                Navigator.of(ctx).pop();
                await ref.read(ocrScanProvider.notifier).deleteScanPhoto(item.id, pageNumber: 2);
                _refreshScanPhotos();
              },
              child: const Text('Delete Page 2 Photo'),
            ),
          ],
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.dangerRose,
              foregroundColor: Colors.white,
            ),
            onPressed: () async {
              Navigator.of(ctx).pop();
              await ref.read(ocrScanProvider.notifier).deleteScanPhoto(item.id);
              _refreshScanPhotos();
            },
            child: Text(hasP1 && hasP2 ? 'Delete Both Photos' : 'Delete Photo'),
          ),
        ],
      ),
    );
  }

  Widget _timeline(List<ClinicalVisitModel> visits, DateFormat fmt, {bool isMobile = false}) {
    if (visits.isEmpty) {
      return Center(child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        Icon(Icons.history_toggle_off_rounded, size: 64, color: Colors.grey.shade300),
        const SizedBox(height: 12),
        const Text('No clinical encounters recorded yet', style: TextStyle(fontSize: 16, color: Color(0xFF94A3B8))),
        const SizedBox(height: 6),
        const Text('Complete Station 1-6 or a Follow-Up Form to log visits.', style: TextStyle(fontSize: 13, color: Color(0xFFCBD5E1))),
      ]));
    }
    int followUpCounter = 0;
    final followUpNumbers = <int, int>{};
    for (int idx = 0; idx < visits.length; idx++) {
      if (visits[idx].isFollowUp) {
        followUpCounter++;
        followUpNumbers[idx] = followUpCounter;
      }
    }
    return ListView.builder(
      padding: EdgeInsets.fromLTRB(isMobile ? 12 : 0, 14, 14, 24),
      itemCount: visits.length,
      itemBuilder: (ctx, i) => _card(visits[i], followUpNumbers[i] ?? (i + 1), fmt),
    );
  }

  Widget _card(ClinicalVisitModel v, int i, DateFormat fmt) {
    final isF = v.isFollowUp;
    final ac = isF ? AppTheme.brandMagenta : AppTheme.brandPurple;
    final bg = isF ? const Color(0xFFFDF2F8) : AppTheme.brandPurpleLight;

    // BP classification matching PDF slip (only classified when measurements exist)
    String? bpStatus;
    Color bpColor = AppTheme.textSecondaryLight;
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
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: ac.withValues(alpha: 0.25), width: 1.2),
        boxShadow: const [BoxShadow(color: Color(0x08000000), blurRadius: 8, offset: Offset(0, 2))],
      ),
      child: Column(
        children: [
          // Header Row
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(color: bg, borderRadius: const BorderRadius.vertical(top: Radius.circular(14))),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(7),
                  decoration: BoxDecoration(color: ac.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(8)),
                  child: Icon(isF ? Icons.replay_circle_filled_rounded : Icons.local_hospital_rounded, size: 17, color: ac),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isF ? 'Follow-Up Visit #$i' : 'Primary Camp Examination (Initial)',
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: ac),
                      ),
                      () {
                        final visitSource = v.visitDateSourceLabel(intakeDate: _patient.intakeDate);
                        final datePrefix = visitSource != null ? 'Visit Date ($visitSource)' : 'Visit Date';
                        return Text(
                          '$datePrefix: ${NepaliLocalizationService.formatDualCalendarDate(v.visitDate)}',
                          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w500, color: Color(0xFF475569)),
                        );
                      }(),
                    ],
                  ),
                ),
                if (isF)
                  IconButton(
                    tooltip: 'Download Follow-Up Slip (PDF)',
                    visualDensity: VisualDensity.compact,
                    icon: _downloadingSlipIds.contains(v.id)
                        ? SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2, color: ac),
                          )
                        : Icon(Icons.picture_as_pdf_outlined, size: 18, color: ac),
                    onPressed: _downloadingSlipIds.contains(v.id)
                        ? null
                        : () => _downloadFollowUpEncounterSlip(v),
                  ),
                IconButton(
                  tooltip: isF ? 'Edit Follow-Up Visit' : 'Edit Clinical Exam',
                  visualDensity: VisualDensity.compact,
                  icon: Icon(Icons.edit_outlined, size: 18, color: ac),
                  onPressed: () async {
                    if (isF) {
                      await Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => PatientFollowUpFormView(
                            patient: _patient,
                            camp: widget.camp,
                            initialFollowUpVisit: v,
                          ),
                        ),
                      );
                    } else {
                      await Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => ClinicalAssessmentView(
                            patient: _patient,
                            initialVisit: v,
                          ),
                        ),
                      );
                    }
                    if (mounted) {
                      await _reloadPatientAndVisits(force: true);
                      widget.onDataModified?.call();
                    }
                  },
                ),
                IconButton(
                  tooltip: 'Delete Clinical Exam',
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(
                    Icons.delete_outline_rounded,
                    size: 18,
                    color: AppTheme.dangerRose,
                  ),
                  onPressed: () async {
                    final confirmed = await showDialog<bool>(
                      context: context,
                      builder: (ctx) => AlertDialog(
                        title: const Text('Delete Clinical Examination?'),
                        content: const Text(
                          'Are you sure you want to delete this clinical examination record? The patient registration (Page 1) will be kept.',
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(ctx, false),
                            child: const Text('Cancel'),
                          ),
                          ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppTheme.dangerRose,
                              foregroundColor: Colors.white,
                            ),
                            onPressed: () => Navigator.pop(ctx, true),
                            child: const Text('Delete Exam'),
                          ),
                        ],
                      ),
                    );
                    if (confirmed == true && mounted) {
                      try {
                        await widget.repo.deleteClinicalVisit(
                          v.id,
                          deviceId: SessionService.current?.getRegisteredDeviceId() ?? 'dev-local',
                        );
                        if (mounted) {
                          await _reloadPatientAndVisits(force: true);
                          if (!mounted) return;
                          widget.onDataModified?.call();
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              backgroundColor: Color(0xFF0D9488),
                              content: Text('Deleted clinical examination record.'),
                            ),
                          );
                        }
                      } catch (e) {
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              backgroundColor: AppTheme.dangerRose,
                              content: Text('Failed to delete clinical examination: $e'),
                            ),
                          );
                        }
                      }
                    }
                  },
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (v.recordedStationDates.isNotEmpty) ...[
                  Container(
                    width: double.infinity,
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Station Dates (BS / AD):',
                          style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF475569)),
                        ),
                        const SizedBox(height: 5),
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          children: v.recordedStationDates
                              .map(
                                (entry) => _pb(
                                  entry.label,
                                  NepaliLocalizationService.formatDualCalendarDate(entry.date),
                                ),
                              )
                              .toList(),
                        ),
                      ],
                    ),
                  ),
                ],
                // 1a. Station 1 Anamnesis Complaints & Consultation Level (canonicalized — no duplicate alias chips)
                () {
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
                  final byCanonical = <String, ({String title, String extras})>{};

                  String formatExtras(Map m) {
                    final dur = (m['duration']?.toString() ?? '').trim();
                    final rem = (m['remarks']?.toString() ?? '').trim();
                    final subParts = <String>[];
                    final seenSub = <String>{};
                    void addSub(dynamic raw) {
                      if (raw == null) return;
                      if (raw is List) {
                        for (final x in raw) {
                          addSub(x);
                        }
                        return;
                      }
                      for (final p in raw.toString().split(',')) {
                        final s = ClinicalConstants.normalizeComplaintSubOption(p);
                        if (s.isNotEmpty && seenSub.add(s.toLowerCase())) {
                          subParts.add(s);
                        }
                      }
                    }

                    addSub(m['subOption']);
                    addSub(m['subOptions']);
                    addSub(m['options']);
                    return [
                      if (dur.isNotEmpty) dur,
                      if (subParts.isNotEmpty) subParts.join(', '),
                      if (rem.isNotEmpty) rem,
                    ].join(' • ');
                  }

                  final cc = v.anamnesisComplaints['clinicalComplaints'] ?? v.anamnesisComplaints['clinical_complaints'];
                  if (cc is List) {
                    for (final item in cc) {
                      final s = item?.toString().trim() ?? '';
                      if (s.isEmpty) continue;
                      final canon = ClinicalConstants.canonicalComplaintKey(s).toLowerCase();
                      final title = displayTitles[canon] ?? s.replaceAll('_', ' ');
                      byCanonical.putIfAbsent(canon, () => (title: title, extras: ''));
                    }
                  }
                  for (final entry in v.anamnesisComplaints.entries) {
                    if (entry.value is! Map) continue;
                    final m = entry.value as Map;
                    if (m['active'] == false || m['present'] == false) continue;
                    final extras = formatExtras(m);
                    final isAct = m['active'] == true || m['present'] == true || extras.isNotEmpty;
                    if (!isAct) continue;
                    final canon = ClinicalConstants.canonicalComplaintKey(entry.key).toLowerCase();
                    final title = displayTitles[canon] ?? entry.key.replaceAll('_', ' ');
                    final existing = byCanonical[canon];
                    if (existing == null || (existing.extras.isEmpty && extras.isNotEmpty)) {
                      byCanonical[canon] = (title: existing?.title ?? title, extras: extras);
                    }
                  }
                  final displayChips = byCanonical.values
                      .map((e) => e.extras.isNotEmpty ? '${e.title} (${e.extras})' : e.title)
                      .toList();
                  final tLevel = v.treatmentLevel?.trim() ?? '';
                  if (displayChips.isEmpty && tLevel.isEmpty) return const SizedBox.shrink();
                  return Container(
                    width: double.infinity,
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (tLevel.isNotEmpty)
                          _tb(
                            'Consultation: ${tLevel == 'counseling' ? 'Counseling' : (tLevel == 'gyno_checkup' ? 'Gynocheckup' : tLevel)}',
                            const Color(0xFF7C3AED),
                          ),
                        for (final c in displayChips)
                          _tb('Complaint: $c', const Color(0xFF0F766E)),
                      ],
                    ),
                  );
                }(),
                // 1. Obstetric History & Pelvic Floor Exam (Station 2)
                if (v.deliveries != null || v.livingChildren != null || v.abortions != null || v.vulvaRemarks != null || v.cervixRemarks != null || v.vaginaRemarks != null || v.uterusRemarks != null || v.pelvicFloorTone != null || v.uterusInside != null) ...[
                  Container(
                    width: double.infinity,
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Obstetric & Pelvic Floor Examination (प्रसूति तथा श्रोणी जाँच):',
                          style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF475569)),
                        ),
                        const SizedBox(height: 5),
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            if (v.deliveries != null || v.livingChildren != null || v.abortions != null) ...[
                              _obsBadge('Deliveries (P)', v.deliveries?.toString() ?? '?', AppTheme.brandPurpleLight, AppTheme.brandPurple, tooltip: 'Parity / Total Deliveries (सुत्केरी संख्या)'),
                              _obsBadge('Living (L)', v.livingChildren?.toString() ?? '?', const Color(0xFFF0FFF4), const Color(0xFF16A34A), tooltip: 'Living Children (जीवित सन्तान)'),
                              _obsBadge('Losses (A)', v.abortions?.toString() ?? '?', const Color(0xFFFFF7ED), const Color(0xFFEA580C), tooltip: 'Abortions / Miscarriages (गर्भपतन)'),
                            ],
                            if (v.pelvicFloorTone != null && v.pelvicFloorTone!.trim().isNotEmpty)
                              _tb('Pelvic Floor: ${v.pelvicFloorTone!.toUpperCase()}', AppTheme.primaryTeal),
                            if (v.uterusInside != null)
                              _tb(
                                v.uterusInside! ? 'Uterus Inside: Yes' : 'Uterus Inside: No',
                                v.uterusInside! ? AppTheme.successGreen : AppTheme.dangerRose,
                              ),
                            if (v.vulvaRemarks?.isNotEmpty == true)
                              _tb('Vulva: ${v.vulvaRemarks}', const Color(0xFF64748B)),
                            if (v.vaginaRemarks?.isNotEmpty == true)
                              _tb('Vagina: ${v.vaginaRemarks}', const Color(0xFF64748B)),
                            if (v.cervixRemarks?.isNotEmpty == true)
                              _tb('Cervix: ${v.cervixRemarks}', const Color(0xFF64748B)),
                            if (v.uterusRemarks?.isNotEmpty == true)
                              _tb('Uterus: ${v.uterusRemarks}', const Color(0xFF64748B)),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],

                // 2. Vitals & Screening Labs (Station 3)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 8,
                        runSpacing: 4,
                        children: [
                          const Text(
                            'Clinical Vitals & Screening Labs (स्वास्थ्य सूचक):',
                            style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF475569)),
                          ),
                          if (bpStatus != null)
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: bpColor.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(4),
                                border: Border.all(color: bpColor.withValues(alpha: 0.3)),
                              ),
                              child: Text(
                                'BP: $bpStatus',
                                style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.bold, color: bpColor),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 14,
                        runSpacing: 4,
                        children: [
                          _vc('BP', '${v.systolicBp ?? "-"}/${v.diastolicBp ?? "-"} mmHg'),
                          if (v.pulse != null) _vc('Pulse', '${v.pulse} bpm'),
                          if (v.spo2 != null) _vc('SpO2', '${v.spo2}%'),
                          if (v.glucose != null) _vc('Glucose', '${v.glucose} mg/dL'),
                          if (v.urineTest?.isNotEmpty == true) _vc('Urine', v.urineTest!.toUpperCase()),
                          if (v.pregnancyTest?.isNotEmpty == true) _vc('Pregnancy', v.pregnancyTest!.toUpperCase()),
                          _vc('ECG', v.ecgNotes?.isNotEmpty == true ? v.ecgNotes! : 'Not Recorded'),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),

                // 3. POP Staging (Station 2 & 4)
                Wrap(
                  spacing: 4,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    const Text('POP Staging:', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF475569))),
                    const SizedBox(width: 4),
                    if (v.popAnteriorStage == null && v.popMiddleStage == null && v.popPosteriorStage == null && v.highestPopStage == null) ...[
                      _pb('', 'Not Recorded', isNormal: false),
                    ] else if (v.popAnteriorStage == null && v.popMiddleStage == null && v.popPosteriorStage == null && v.highestPopStage != null) ...[
                      _pb('Highest POP', 'St ${v.highestPopStage}', ip: v.highestPopStage == 2, ic: v.highestPopStage! >= 3, isNormal: v.highestPopStage == 0),
                    ] else if (v.popAnteriorStage == 0 && v.popMiddleStage == 0 && v.popPosteriorStage == 0) ...[
                      _pb('', 'Normal (No Prolapse)', isNormal: true),
                      _pb('Ant', 'St 0', isNormal: true),
                      _pb('Mid', 'St 0', isNormal: true),
                      _pb('Post', 'St 0', isNormal: true),
                    ] else ...[
                      _pb('Ant', v.popAnteriorStage != null ? 'St ${v.popAnteriorStage}' : '—', ip: v.popAnteriorStage == 2, ic: (v.popAnteriorStage ?? 0) >= 3, isNormal: v.popAnteriorStage == 0),
                      _pb('Mid', v.popMiddleStage != null ? 'St ${v.popMiddleStage}' : '—', ip: v.popMiddleStage == 2, ic: (v.popMiddleStage ?? 0) >= 3, isNormal: v.popMiddleStage == 0),
                      _pb('Post', v.popPosteriorStage != null ? 'St ${v.popPosteriorStage}' : '—', ip: v.popPosteriorStage == 2, ic: (v.popPosteriorStage ?? 0) >= 3, isNormal: v.popPosteriorStage == 0),
                    ],
                  ],
                ),

                // 4. Confirmed Diagnoses (Station 5)
                if (v.diagnoses.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Diagnoses: ', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF475569))),
                      Expanded(
                        child: Wrap(
                          spacing: 4,
                          runSpacing: 4,
                          children: v.diagnoses.map((d) => Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: AppTheme.primaryLight.withValues(alpha: 0.5),
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(color: AppTheme.primaryTeal.withValues(alpha: 0.3)),
                            ),
                            child: Text(d, style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: AppTheme.primaryDark)),
                          )).toList(),
                        ),
                      ),
                    ],
                  ),
                ],

                // 5. Prescriptions & Treatments (Station 5)
                if (v.uniqueAllMedications.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Prescriptions: ', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF475569))),
                      Expanded(
                        child: Wrap(
                          spacing: 4,
                          runSpacing: 4,
                          children: [
                            ...v.deduplicatedFormularyMedications.map((m) => Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF0F9FF),
                                borderRadius: BorderRadius.circular(4),
                                border: Border.all(color: const Color(0xFF0891B2).withValues(alpha: 0.3)),
                              ),
                              child: Text(m, style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: Color(0xFF0C4A6E))),
                            )),
                            if (v.normalizedCustomMedication != null)
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFFFBEB),
                                  borderRadius: BorderRadius.circular(4),
                                  border: Border.all(color: const Color(0xFFF59E0B).withValues(alpha: 0.4)),
                                ),
                                child: Text('Other Medication: ${v.normalizedCustomMedication}', style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: Color(0xFF92400E))),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],

                // Interventions: Pessary, Surgery, Referral, Counseling
                if (v.pessaryType?.trim().isNotEmpty == true || v.pessarySize?.trim().isNotEmpty == true || v.surgeryDone || v.surgicalReferral?.isNotEmpty == true || v.counseling.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 5,
                    children: [
                      if (v.pessaryType?.trim().isNotEmpty == true || v.pessarySize?.trim().isNotEmpty == true)
                        _tb(
                          v.pessarySize?.trim().isNotEmpty == true
                              ? 'Pessary: ${v.pessaryType ?? "Ring"} Sz ${v.formattedPessarySize}'
                              : 'Pessary: ${v.pessaryType ?? "Ring"}',
                          AppTheme.primaryTeal,
                        ),
                      if (v.surgeryDone)
                        _tb('Surgery: ${v.surgeryType ?? "Done"}', AppTheme.successGreen),
                      if (v.surgicalReferral?.isNotEmpty == true)
                        _tb('Referral: ${v.surgicalReferral}', AppTheme.dangerRose),
                      if (v.counseling.isNotEmpty)
                        _tb('Counseling: ${v.counseling.join(", ")}', const Color(0xFF0284C7)),
                    ],
                  ),
                ],

                // 6. Continuity of Care & Referral notes (Station 6)
                if (v.followUpNeeded || v.followUpDestination?.isNotEmpty == true || v.followUpNotes?.isNotEmpty == true || v.outtakeNotes?.isNotEmpty == true) ...[
                  const SizedBox(height: 8),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(9),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF1F5F9),
                      borderRadius: BorderRadius.circular(7),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 6,
                          runSpacing: 3,
                          children: [
                            Text(
                              v.followUpNeeded ? 'Follow-Up Required: YES' : 'Follow-Up: Routine',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: v.followUpNeeded ? AppTheme.dangerRose : const Color(0xFF475569),
                              ),
                            ),
                            if (v.followUpDestination?.isNotEmpty == true) ...[
                              Text(
                                '• Center: ${v.followUpDestination}',
                                style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Color(0xFF334155)),
                              ),
                            ],
                          ],
                        ),
                        if (v.followUpNotes?.isNotEmpty == true) ...[
                          const SizedBox(height: 4),
                          Text('Clinical Notes: ${v.followUpNotes}', style: const TextStyle(fontSize: 11.5, fontStyle: FontStyle.italic, color: Color(0xFF334155))),
                        ],
                        if (v.outtakeNotes?.isNotEmpty == true && v.outtakeNotes != v.followUpNotes) ...[
                          const SizedBox(height: 4),
                          Text('Attending Notes: ${v.outtakeNotes}', style: const TextStyle(fontSize: 11.5, fontStyle: FontStyle.italic, color: Color(0xFF334155))),
                        ],
                      ],
                    ),
                  ),
                ],
                // 7. Examining Doctors & Attending Nurses
                if (v.attendingDoctorNames.isNotEmpty ||
                    (v.primaryDoctorName?.trim().isNotEmpty == true) ||
                    v.attendingNurseNames.isNotEmpty ||
                    (v.primaryNurseName?.trim().isNotEmpty == true)) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      if (v.attendingDoctorNames.isNotEmpty || (v.primaryDoctorName?.trim().isNotEmpty == true))
                        _tb(
                          'Doctor: ${v.attendingDoctorNames.isNotEmpty ? v.attendingDoctorNames.join(", ") : v.primaryDoctorName!}',
                          AppTheme.brandPurple,
                        ),
                      if (v.attendingNurseNames.isNotEmpty || (v.primaryNurseName?.trim().isNotEmpty == true))
                        _tb(
                          'Nurse: ${v.attendingNurseNames.isNotEmpty ? v.attendingNurseNames.join(", ") : v.primaryNurseName!}',
                          const Color(0xFF81005D),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _bottomBar({bool isMobile = false}) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: isMobile ? 14 : 20, vertical: 10),
      decoration: const BoxDecoration(color: Colors.white, boxShadow: [BoxShadow(color: Color(0x0F000000), blurRadius: 6, offset: Offset(0, -2))]),
      child: FutureBuilder<List<ClinicalVisitModel>>(
        future: _visitsFuture,
        initialData: _cachedVisits,
        builder: (ctx, snap) {
          final visits = snap.data ?? _cachedVisits ?? const [];
          final summaryMetadata = Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(5),
                decoration: BoxDecoration(
                  color: AppTheme.primaryLight.withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: const Icon(Icons.folder_shared_outlined, size: 15, color: AppTheme.primaryDark),
              ),
              const SizedBox(width: 6),
              Text(
                '${visits.length} Encounter${visits.length == 1 ? "" : "s"}',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF334155),
                ),
              ),
            ],
          );

          final closeBtn = OutlinedButton(
            onPressed: () => Navigator.of(context).pop(),
            style: OutlinedButton.styleFrom(
              foregroundColor: const Color(0xFF475569),
              side: const BorderSide(color: Color(0xFFCBD5E1)),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8.5),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            ),
            child: const Text('Close'),
          );

          Widget? dossierBtn;
          final initialIntakeVisit = visits.where((v) => !v.isFollowUp).firstOrNull;
          if (visits.isNotEmpty) {
            dossierBtn = ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.primaryTeal,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8.5),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
              ),
              icon: _dlDossier
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                    )
                  : const Icon(Icons.picture_as_pdf_rounded, size: 15),
              label: Text(_dlDossier ? 'Generating...' : (isMobile ? 'Full Dossier (PDF)' : 'Full Clinical Dossier (PDF)'), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
              onPressed: _dlDossier
                  ? null
                  : () async {
                      setState(() => _dlDossier = true);
                      try {
                        final bytes = await PdfReportService().generateIndividualPatientPdf(
                          patient: _patient,
                          visit: initialIntakeVisit,
                          allVisits: visits,
                          camp: widget.camp,
                          organizationName: widget.orgName,
                        );
                        final filename = ReportFilenameHelper.patientDossier(_patient.patientId);
                        final result = await FileDownloadHelper.saveAndDownloadFile(
                          bytes: bytes,
                          filename: filename,
                          mimeType: 'application/pdf',
                          autoOpen: true,
                        );
                        if (mounted) {
                          FileDownloadHelper.showDownloadFeedback(context, result, forceForegroundModal: true);
                        }
                      } catch (e) {
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text('Error: $e'), backgroundColor: AppTheme.dangerRose),
                          );
                        }
                      } finally {
                        if (mounted) setState(() => _dlDossier = false);
                      }
                    },
            );
          }

          if (isMobile) {
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    summaryMetadata,
                    closeBtn,
                  ],
                ),
                if (dossierBtn != null) ...[
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: dossierBtn,
                  ),
                ],
              ],
            );
          }

          return Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              summaryMetadata,
              Row(
                children: [
                  closeBtn,
                  if (dossierBtn != null) ...[
                    const SizedBox(width: 10),
                    dossierBtn,
                  ],
                ],
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _infoRow(IconData icon, String lbl, String val) => Padding(
    padding: const EdgeInsets.only(bottom: 5),
    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Icon(icon, size: 12, color: const Color(0xFF94A3B8)), const SizedBox(width: 5),
      Expanded(child: RichText(text: TextSpan(style: const TextStyle(fontSize: 11, color: Color(0xFF334155)), children: [
        TextSpan(text: '$lbl: ', style: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF475569))),
        TextSpan(text: val),
      ]))),
    ]),
  );

  Widget _consentRow(String lbl, bool ok) => Row(children: [
    Icon(ok ? Icons.check_circle_rounded : Icons.cancel_rounded, size: 13, color: ok ? AppTheme.successGreen : AppTheme.dangerRose),
    const SizedBox(width: 5), Expanded(child: Text(lbl, style: const TextStyle(fontSize: 10.5))),
  ]);

  Widget _statBadge(String val, String lbl) => Column(children: [
    Text(val, textAlign: TextAlign.center, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: AppTheme.primaryTeal)),
    Text(lbl, textAlign: TextAlign.center, style: const TextStyle(fontSize: 9, color: Color(0xFF64748B))),
  ]);

  Widget _vc(String lbl, String val) => RichText(text: TextSpan(style: const TextStyle(fontSize: 11, color: Color(0xFF64748B)), children: [
    TextSpan(text: '$lbl: ', style: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF334155))),
    TextSpan(text: val, style: const TextStyle(fontWeight: FontWeight.w600)),
  ]));

  Widget _pb(String lbl, String val, {bool ip = false, bool ic = false, bool isNormal = false}) {
    final bg = ic
        ? const Color(0xFFFFE4E6)
        : ip
            ? const Color(0xFFFEF3C7)
            : isNormal
                ? const Color(0xFFF0FDF4)
                : const Color(0xFFF1F5F9);
    final fg = ic
        ? AppTheme.dangerRose
        : ip
            ? const Color(0xFF92400E)
            : isNormal
                ? const Color(0xFF166534)
                : const Color(0xFF334155);
    final bd = ic
        ? AppTheme.dangerRose
        : ip
            ? const Color(0xFFF59E0B)
            : isNormal
                ? const Color(0xFF86EFAC)
                : const Color(0xFFCBD5E1);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2.5),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(4), border: Border.all(color: bd, width: 0.8)),
      child: Text(lbl.isEmpty ? val : '$lbl: $val', style: TextStyle(fontSize: 10, fontWeight: (ip || ic || isNormal) ? FontWeight.bold : FontWeight.w600, color: fg)),
    );
  }

  Widget _tb(String text, Color color) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(color: color.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(6), border: Border.all(color: color.withValues(alpha: 0.4))),
    child: Text(text, style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: color)),
  );

  Widget _obsBadge(String label, String value, Color bg, Color fg, {String? tooltip}) {
    final badge = Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(5), border: Border.all(color: fg.withValues(alpha: 0.3))),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Text(label, style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w600, color: fg.withValues(alpha: 0.85))),
        const SizedBox(width: 4),
        Text(value, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: fg)),
      ]),
    );
    if (tooltip != null) {
      return Tooltip(message: tooltip, child: badge);
    }
    return badge;
  }
}
