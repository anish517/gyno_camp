import 'dart:convert';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/database/database_service.dart';
import '../../core/providers/organization_provider.dart';
import '../../core/services/file_download_helper.dart';
import '../../core/services/report_aggregation_service.dart';
import '../../core/theme/app_theme.dart';
import '../../models/audit_log_model.dart';
import '../../models/user_model.dart';
import '../../viewmodels/audit_log_viewmodel.dart';
import '../../viewmodels/auth_viewmodel.dart';
import '../../viewmodels/camp_viewmodel.dart';
import '../../viewmodels/device_management_viewmodel.dart';
import '../../viewmodels/device_security_viewmodel.dart';
import '../../viewmodels/sync_viewmodel.dart';
import '../admin/audit_trail_view.dart';
import '../admin/camp_management_view.dart';
import '../../viewmodels/patient_list_viewmodel.dart';
import '../admin/device_management_view.dart';
import '../admin/master_config_view.dart';
import '../admin/user_management_view.dart';
import '../patient/clinical_assessment_view.dart';
import '../patient/patient_list_view.dart';
import '../patient/patient_registration_view.dart';
import '../shared/blank_form_download_dialog.dart';
import '../shared/pop_compartment_stage_pills.dart';
import '../../models/camp_model.dart';
import '../../models/camp_report_summary_model.dart';
import '../../models/clinical_visit_model.dart';
import '../../models/patient_model.dart';
import '../../core/constants/clinical_constants.dart';
import '../reports/camp_report_view.dart';
import '../scanner/form_scan_view.dart';
import '../sync/sync_status_view.dart';
import '../../repositories/reporting_repository.dart';
import '../../viewmodels/reporting_viewmodel.dart';
import '../../viewmodels/patient_registration_viewmodel.dart';
import '../../models/lookup_item_model.dart';
import '../../viewmodels/master_lookup_viewmodel.dart';

class HomeGatewayView extends ConsumerWidget {
  const HomeGatewayView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen<SyncState>(syncStateProvider, (previous, next) {
      if (previous?.dataRevision != next.dataRevision) {
        ref.read(campStateProvider.notifier).loadCamps(silent: true);
      }
    });
    // Background sync updates camps via campStateProvider


    final authState = ref.watch(authStateProvider);
    final user = authState.currentUser;
    final deviceState = ref.watch(deviceSecurityProvider);

    if (authState.isLoading && user == null) {
      return const Scaffold(
        body: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              CircularProgressIndicator(color: AppTheme.primaryTeal),
              SizedBox(height: 16),
              Text(
                'Verifying authorized role terminal...',
                style: TextStyle(color: AppTheme.textSecondaryLight, fontSize: 14),
              ),
            ],
          ),
        ),
      );
    }

    // Guard: Prevent premature dashboard render or flash during session termination
    if (!authState.isAuthenticated || user == null) {
      return const SizedBox.shrink();
    }

    final isSuperAdmin = user.isSuperAdmin || user.role == UserRole.superAdmin;
    final activeCamp = isSuperAdmin
        ? (ref.watch(userActiveCampProvider) ?? ref.watch(campStateProvider).activeCamp)
        : ref.watch(userActiveCampProvider);

    final patientState = ref.watch(patientListProvider);
    if (activeCamp != null &&
        (!patientState.hasLoaded || patientState.loadedCampId != activeCamp.id)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        ref.read(patientListProvider.notifier).ensureCampLoaded(activeCamp.id);
      });
    }

    final screenWidth = MediaQuery.sizeOf(context).width;
    final isCompact = screenWidth < 600;
    final isMedium = screenWidth >= 600 && screenWidth < 900;

    final double logoSize = isCompact ? 48.0 : (isMedium ? 60.0 : 72.0);
    final double headerToolbarHeight = isCompact ? 70.0 : (isMedium ? 80.0 : 88.0);
    final double titleFontSize = isCompact ? 16.0 : (isMedium ? 18.5 : 21.0);

    return Scaffold(
      appBar: AppBar(
        toolbarHeight: headerToolbarHeight,
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleSpacing: isCompact ? 8 : 20,
        flexibleSpace: Container(
          decoration: BoxDecoration(
            color: Colors.white,
            gradient: LinearGradient(
              colors: [
                const Color(0xFF30026E).withValues(alpha: 0.08), // Light brand purple with opacity
                const Color(0xFF81005D).withValues(alpha: 0.05), // Light brand magenta with opacity
                const Color(0xFFF8FAFC),
              ],
              begin: Alignment.centerLeft,
              end: Alignment.centerRight,
            ),
          ),
        ),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(2.5),
          child: Container(
            height: 2.5,
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  Color(0xFF81005D), // WFWSN deep magenta/pink from logo
                  Color(0xFFBE185D), // Vibrant dark pink
                  Color(0xFF9D174D), // Deep rich pink
                ],
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
              ),
            ),
          ),
        ),
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Brand Logo mark - large, clearly visible with clean circular border & soft glow
            Tooltip(
              message: 'Women For Women Social Network (WFWSN) • SoDeSI Nepal',
              child: Container(
                width: logoSize,
                height: logoSize,
                padding: const EdgeInsets.all(2.5),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white,
                  border: Border.all(
                    color: const Color(0xFF81005D).withValues(alpha: 0.28),
                    width: isCompact ? 1.5 : 2.0,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFF30026E).withValues(alpha: 0.14),
                      blurRadius: isCompact ? 6 : 12,
                      offset: const Offset(0, 3),
                    ),
                  ],
                ),
                child: ClipOval(
                  child: Image.asset(
                    'assets/WFWSNPrimaryCircle.jpg',
                    fit: BoxFit.contain,
                    filterQuality: FilterQuality.medium,
                    errorBuilder: (ctx, err, stack) => Container(
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          colors: [Color(0xFF30026E), Color(0xFF81005D)],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Icons.health_and_safety_rounded,
                        color: Colors.white,
                        size: logoSize * 0.5,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            SizedBox(width: isCompact ? 8 : 16),
            Flexible(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Gynocamp',
                        style: TextStyle(
                          color: const Color(0xFF1E0A38),
                          fontWeight: FontWeight.w900,
                          fontSize: titleFontSize,
                          letterSpacing: -0.4,
                        ),
                      ),
                      if (!isCompact) ...[
                        const SizedBox(width: 8),
                        if (user.hasMultipleRoles && !user.isSuperAdmin)
                          PopupMenuButton<UserRole>(
                            tooltip: 'Switch workspace',
                            initialValue: user.role,
                            onSelected: (r) {
                              if (r != user.role) _switchWorkspace(context, ref, r);
                            },
                            itemBuilder: (_) => [
                              for (final r in user.sortedRoles)
                                CheckedPopupMenuItem<UserRole>(
                                  value: r,
                                  checked: r == user.role,
                                  child: Text(r.displayNameEn),
                                ),
                            ],
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF30026E).withValues(alpha: 0.08),
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(color: const Color(0xFF30026E).withValues(alpha: 0.2)),
                                  ),
                                  child: Text(
                                    (user.isSuperAdmin ? UserRole.superAdmin : user.role).displayNameEn,
                                    style: const TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w700,
                                      color: Color(0xFF30026E),
                                      letterSpacing: 0.3,
                                    ),
                                  ),
                                ),
                                const Icon(Icons.arrow_drop_down_rounded, size: 18, color: Color(0xFF30026E)),
                              ],
                            ),
                          )
                        else
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
                            decoration: BoxDecoration(
                              color: const Color(0xFF30026E).withValues(alpha: 0.08),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(color: const Color(0xFF30026E).withValues(alpha: 0.2)),
                            ),
                            child: Text(
                              (user.isSuperAdmin ? UserRole.superAdmin : user.role).displayNameEn,
                              style: const TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF30026E),
                                letterSpacing: 0.3,
                              ),
                            ),
                          ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 2),
                  Builder(
                    builder: (ctx) {
                      final org = ref.watch(effectiveOrganizationProvider);
                      return Text(
                        isCompact
                            ? (deviceState.device?.deviceName ?? org)
                            : '$org • ${deviceState.device?.deviceName ?? "Authorized Device"}',
                        style: TextStyle(
                          fontSize: isCompact ? 10 : 11.5,
                          fontWeight: FontWeight.w500,
                          color: const Color(0xFF64748B),
                        ),
                        overflow: TextOverflow.ellipsis,
                        maxLines: 1,
                      );
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          // User Profile chip (clickable with expanded hit area)
          Center(
            child: Tooltip(
              message: 'Signed in as ${user.name.isNotEmpty ? user.name : "Authorized User"} • Tap to Sign Out',
              child: MouseRegion(
                cursor: SystemMouseCursors.click,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => _showSignOutDialog(context, ref, user, deviceState),
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Container(
                      height: isCompact ? 36 : 40,
                      padding: EdgeInsets.symmetric(
                        horizontal: isCompact ? 6 : 10,
                        vertical: isCompact ? 4 : 5,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFFE2E8F0)),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.03),
                            blurRadius: 4,
                            offset: const Offset(0, 1),
                          ),
                        ],
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          CircleAvatar(
                            radius: isCompact ? 11 : 13,
                            backgroundColor: const Color(0xFF81005D), // Logo Wine/Magenta
                            child: Text(
                              user.name.isNotEmpty ? user.name[0].toUpperCase() : 'U',
                              style: TextStyle(
                                fontSize: isCompact ? 10 : 12,
                                fontWeight: FontWeight.bold,
                                color: Colors.white,
                              ),
                            ),
                          ),
                          if (!isCompact) ...[
                            const SizedBox(width: 7),
                            ConstrainedBox(
                              constraints: BoxConstraints(maxWidth: isMedium ? 75 : 100),
                              child: Text(
                                user.name.isNotEmpty ? user.name : 'Authorized User',
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF0F172A),
                                ),
                                overflow: TextOverflow.ellipsis,
                                maxLines: 1,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          SizedBox(width: isCompact ? 5 : 8),
          // Dedicated Professional Logout / Sign Out Button
          Center(
            child: Padding(
              padding: EdgeInsets.only(right: isCompact ? 8 : 16),
              child: Tooltip(
                message: 'Logout / Terminate Clinical Session',
                child: MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => _showSignOutDialog(context, ref, user, deviceState),
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Material(
                        color: const Color(0xFFFFF1F2), // Elegant soft rose background
                        borderRadius: BorderRadius.circular(10),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(10),
                          hoverColor: const Color(0xFFFEE2E2),
                          splashColor: const Color(0xFFFECDD3),
                          onTap: () => _showSignOutDialog(context, ref, user, deviceState),
                          child: Container(
                            height: isCompact ? 36 : 40,
                            padding: EdgeInsets.symmetric(
                              horizontal: isCompact ? 9 : 13,
                              vertical: isCompact ? 4 : 6,
                            ),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: const Color(0xFFFECDD3), // Soft rose border
                                width: 1.2,
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: const Color(0xFFE11D48).withValues(alpha: 0.06),
                                  blurRadius: 4,
                                  offset: const Offset(0, 1),
                                ),
                              ],
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                const Icon(
                                  Icons.logout_rounded,
                                  size: 16.5,
                                  color: Color(0xFFE11D48), // Crisp high-visibility rose red
                                ),
                                if (!isCompact) ...[
                                  const SizedBox(width: 6),
                                  const Text(
                                    'Sign Out',
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w700,
                                      color: Color(0xFFBE123C),
                                      letterSpacing: 0.1,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
      body: switch (user.isSuperAdmin ? UserRole.superAdmin : user.role) {
        UserRole.superAdmin => RefreshIndicator(
            color: AppTheme.brandPurple,
            onRefresh: () => _handleDashboardRefresh(ref),
            child: _buildSuperAdminDashboard(context, ref),
          ),
        UserRole.staff => RefreshIndicator(
            color: AppTheme.brandPurple,
            onRefresh: () => _handleDashboardRefresh(ref),
            child: _buildStaffCoordinatorDashboard(context, ref),
          ),
        UserRole.dataAnalyst => _buildDataAnalystDashboard(context, ref),
        UserRole.dataTaker => RefreshIndicator(
            color: AppTheme.brandPurple,
            onRefresh: () => _handleDashboardRefresh(ref),
            child: _buildDataTakerDashboard(context, ref),
          ),
      },
    );
  }

  /// Moves a multi-role account to another of its workspaces (dashboard,
  /// permissions and camp scope follow the active role).
  Future<void> _switchWorkspace(BuildContext context, WidgetRef ref, UserRole role) async {
    final messenger = ScaffoldMessenger.of(context);
    final notifier = ref.read(authStateProvider.notifier);
    final ok = await notifier.switchRole(role);
    messenger.showSnackBar(SnackBar(
      content: Text(ok
          ? 'Now working as ${role.displayNameEn}'
          : (ref.read(authStateProvider).errorMessage ?? 'Could not switch to ${role.displayNameEn}')),
    ));
  }

  /// Pull-to-refresh handler for HomeGatewayView dashboards.
  /// Synchronizes deltas with the central server and reloads active camp,
  /// patient roster, lookup formulary, staff directory, and device state.
  Future<void> _handleDashboardRefresh(WidgetRef ref) async {
    final user = ref.read(authStateProvider).currentUser;
    final deviceId = ref.read(deviceSecurityProvider).device?.deviceId ?? 'dev-local';
    final userId = user?.id ?? 'usr-sync';

    try {
      await ref.read(syncStateProvider.notifier).syncNow(
            deviceId: deviceId,
            userId: userId,
          );
    } catch (_) {}

    try {
      await ref.read(campStateProvider.notifier).loadCamps(silent: true);
      final isSuperAdmin = user != null && (user.isSuperAdmin || user.role == UserRole.superAdmin);
      final activeCamp = isSuperAdmin
          ? (ref.read(userActiveCampProvider) ?? ref.read(campStateProvider).activeCamp)
          : ref.read(userActiveCampProvider);
      if (activeCamp != null) {
        await ref.read(patientListProvider.notifier).loadPatients(activeCamp.id, true);
      }
      await ref.read(masterLookupProvider.notifier).loadAll(silent: true);
      ref.invalidate(allUsersProvider);
      await ref.read(deviceSecurityProvider.notifier).checkCurrentDevice(silent: true);
      if (isSuperAdmin) {
        await ref.read(deviceManagementProvider.notifier).loadDevices();
        await ref.read(auditLogProvider.notifier).loadRecentLogs();
      }
    } catch (_) {}
  }

  Future<void> _showSignOutDialog(
    BuildContext context,
    WidgetRef ref,
    UserModel user,
    DeviceSecurityState deviceState,
  ) async {
    return showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (dialogCtx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        titlePadding: const EdgeInsets.fromLTRB(22, 22, 22, 12),
        contentPadding: const EdgeInsets.symmetric(horizontal: 22, vertical: 8),
        actionsPadding: const EdgeInsets.fromLTRB(22, 14, 22, 18),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(9),
              decoration: BoxDecoration(
                color: const Color(0xFFFFF1F2),
                shape: BoxShape.circle,
                border: Border.all(color: const Color(0xFFFECDD3)),
              ),
              child: const Icon(Icons.logout_rounded, color: Color(0xFFE11D48), size: 22),
            ),
            const SizedBox(width: 12),
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Confirm Sign Out',
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 17.5,
                      color: Color(0xFF0F172A),
                    ),
                  ),
                  SizedBox(height: 2),
                  Text(
                    'Session Security & Safe Logout',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w500,
                      color: Color(0xFF64748B),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 13,
                    backgroundColor: const Color(0xFF81005D),
                    child: Text(
                      user.name.isNotEmpty ? user.name[0].toUpperCase() : 'U',
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          user.name.isNotEmpty ? user.name : 'Authorized User',
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 12.5,
                            color: Color(0xFF0F172A),
                          ),
                        ),
                        Text(
                          (user.isSuperAdmin ? UserRole.superAdmin : user.role).displayNameEn,
                          style: const TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w500,
                            color: Color(0xFF64748B),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            if (user.hasMultipleRoles && !user.isSuperAdmin) ...[
              const SizedBox(height: 12),
              const Text(
                'Switch workspace instead',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF475569)),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (final r in user.sortedRoles.where((r) => r != user.role))
                    OutlinedButton.icon(
                      key: ValueKey('switch_role_${r.name}'),
                      icon: const Icon(Icons.swap_horiz_rounded, size: 16),
                      label: Text(r.displayNameEn, style: const TextStyle(fontSize: 12.5)),
                      onPressed: () {
                        Navigator.pop(dialogCtx);
                        _switchWorkspace(context, ref, r);
                      },
                    ),
                ],
              ),
            ],
            const SizedBox(height: 12),
            const Text(
              'Are you sure you want to end this clinical session? Unsaved form progress will be closed and you will be returned to the Staff Login screen.',
              style: TextStyle(
                fontSize: 13,
                color: Color(0xFF334155),
                height: 1.4,
              ),
            ),
          ],
        ),
        actions: [
          OutlinedButton(
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
              side: const BorderSide(color: Color(0xFFCBD5E1)),
            ),
            onPressed: () => Navigator.pop(dialogCtx),
            child: const Text(
              'Cancel',
              style: TextStyle(color: Color(0xFF475569), fontWeight: FontWeight.w600, fontSize: 13),
            ),
          ),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.dangerRose,
              foregroundColor: Colors.white,
              elevation: 0,
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            ),
            icon: const Icon(Icons.logout_rounded, size: 16),
            label: const Text(
              'Sign Out',
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
            ),
            onPressed: () async {
              Navigator.pop(dialogCtx);
              if (context.mounted) {
                Navigator.of(context).popUntil((route) => route.isFirst);
              }
              ref.read(patientListProvider.notifier).reset();
              ref.read(reportingViewModelProvider.notifier).reset();
              await ref.read(authStateProvider.notifier).logout(
                    deviceId: deviceState.device?.deviceId ?? 'dev-local',
                  );
            },
          ),
        ],
      ),
    );
  }

  // ==========================================
  // STAFF COORDINATOR DASHBOARD
  // ==========================================
  Widget _buildStaffCoordinatorDashboard(BuildContext context, WidgetRef ref) {
    final user = ref.watch(authStateProvider).currentUser;
    final campState = ref.watch(campStateProvider);
    final activeCamp = ref.watch(userActiveCampProvider) ?? campState.activeCamp;
    final usersAsync = ref.watch(allUsersProvider);
    final users = usersAsync.value ?? const <UserModel>[];

    final activeNurses = users.where((u) => u.hasRole(UserRole.dataTaker) && u.isActive).length;
    final activeStaffCoordinators = users.where((u) => u.hasRole(UserRole.staff) && u.isActive).length;
    final totalPersonnel = users.length;
    final openCamps = campState.camps.where((c) => c.isOpen).length;

    // Staff assigned to the currently selected active camp
    final activeCampStaff = activeCamp != null
        ? users.where((u) =>
            activeCamp.isStaffAssigned(u.id) ||
            u.assignedCampIds.contains(activeCamp.id) ||
            u.role == UserRole.superAdmin).toList()
        : <UserModel>[];

    return SingleChildScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.symmetric(horizontal: 20.0, vertical: 24.0),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1180),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 1. EXECUTIVE COMMAND HEADER WITH LIVE PULSE & QUICK ACTIONS
              ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: Container(
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: const Color(0xFFE2E8F0), width: 1.2),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFF0F172A).withValues(alpha: 0.04),
                        blurRadius: 16,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Top Accent Gradient Bar (Indigo -> Purple)
                      Container(
                        height: 4,
                        decoration: const BoxDecoration(
                          gradient: LinearGradient(
                            colors: [Color(0xFF4F46E5), Color(0xFF7E22CE), Color(0xFFBE185D)],
                            begin: Alignment.centerLeft,
                            end: Alignment.centerRight,
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.all(22.0),
                        child: LayoutBuilder(
                          builder: (context, constraints) {
                            final isMobile = constraints.maxWidth < 640;
                            final buttons = Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                ElevatedButton.icon(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: const Color(0xFF4F46E5),
                                    foregroundColor: Colors.white,
                                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                    elevation: 0,
                                  ),
                                  icon: const Icon(Icons.person_add_rounded, size: 17),
                                  label: const Text('Add Staff', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                                  onPressed: () {
                                    Navigator.push(
                                      context,
                                      MaterialPageRoute(builder: (_) => const UserManagementView()),
                                    );
                                  },
                                ),
                                OutlinedButton.icon(
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: const Color(0xFF1E293B),
                                    backgroundColor: const Color(0xFFF8FAFC),
                                    side: const BorderSide(color: Color(0xFFCBD5E1), width: 1.2),
                                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                  ),
                                  icon: const Icon(Icons.swap_horiz_rounded, size: 17, color: Color(0xFF4F46E5)),
                                  label: const Text('Switch Camp', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                                  onPressed: () => _showQuickCampSwitchDialog(context, ref),
                                ),
                              ],
                            );

                            final titleSection = Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Staff Operations & Roster Governance',
                                  style: TextStyle(
                                    fontSize: 21,
                                    fontWeight: FontWeight.w900,
                                    color: Color(0xFF0F172A),
                                    letterSpacing: -0.4,
                                  ),
                                ),
                                const SizedBox(height: 5),
                                const Text(
                                  'कर्मचारी परिचालन तथा शिविर रोस्टर व्यवस्थापन',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    color: Color(0xFF64748B),
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                                const SizedBox(height: 10),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 6,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFEEF2FF),
                                        borderRadius: BorderRadius.circular(6),
                                        border: Border.all(color: const Color(0xFFC7D2FE)),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Container(
                                            width: 7,
                                            height: 7,
                                            decoration: const BoxDecoration(
                                              color: Color(0xFF4F46E5),
                                              shape: BoxShape.circle,
                                            ),
                                          ),
                                          const SizedBox(width: 6),
                                          Text(
                                            user?.role.displayNameEn ?? 'Staff Coordinator',
                                            style: const TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w700,
                                              color: Color(0xFF4338CA),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    if (activeCamp != null)
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFF1F5F9),
                                          borderRadius: BorderRadius.circular(6),
                                          border: Border.all(color: const Color(0xFFE2E8F0)),
                                        ),
                                        child: Text(
                                          'Active: ${activeCamp.campCode} • ${activeCamp.venue}',
                                          style: const TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w600,
                                            color: Color(0xFF475569),
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ],
                            );

                            if (isMobile) {
                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  titleSection,
                                  const SizedBox(height: 16),
                                  buttons,
                                ],
                              );
                            } else {
                              return Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(child: titleSection),
                                  const SizedBox(width: 16),
                                  buttons,
                                ],
                              );
                            }
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              const SizedBox(height: 20),

              // 2. EXECUTIVE METRIC ROW
              LayoutBuilder(
                builder: (context, constraints) {
                  final isWide = constraints.maxWidth >= 840;
                  final isMedium = constraints.maxWidth >= 520;
                  final columns = isWide ? 4 : (isMedium ? 2 : 1);
                  const spacing = 14.0;
                  final cardWidth = (constraints.maxWidth - (spacing * (columns - 1))) / columns;

                  return Wrap(
                    spacing: spacing,
                    runSpacing: spacing,
                    children: [
                      SizedBox(
                        width: cardWidth,
                        child: _buildExecutiveMetricCard(
                          label: 'Total Personnel',
                          value: '$totalPersonnel Registered',
                          subtitle: usersAsync.isLoading ? 'Loading staff records...' : '$activeStaffCoordinators coordinator(s) active',
                          icon: Icons.badge_rounded,
                          accentColor: const Color(0xFF4F46E5),
                          onTap: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(builder: (_) => const UserManagementView()),
                            );
                          },
                        ),
                      ),
                      SizedBox(
                        width: cardWidth,
                        child: _buildExecutiveMetricCard(
                          label: 'Active Field Nurses',
                          value: '$activeNurses Active Nurses',
                          subtitle: 'Designated data intake personnel',
                          icon: Icons.medical_services_rounded,
                          accentColor: AppTheme.primaryTeal,
                          onTap: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(builder: (_) => const UserManagementView()),
                            );
                          },
                        ),
                      ),
                      SizedBox(
                        width: cardWidth,
                        child: _buildExecutiveMetricCard(
                          label: 'Current Camp Roster',
                          value: '${activeCampStaff.length} Staff Assigned',
                          subtitle: activeCamp != null ? '${activeCamp.campCode} on-site team' : 'No active camp selected',
                          icon: Icons.assignment_ind_rounded,
                          accentColor: AppTheme.brandPurple,
                          onTap: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(builder: (_) => const CampManagementView()),
                            );
                          },
                        ),
                      ),
                      SizedBox(
                        width: cardWidth,
                        child: _buildExecutiveMetricCard(
                          label: 'Outreach Camps',
                          value: '$openCamps Active / ${campState.camps.length} Total',
                          subtitle: activeCamp != null ? activeCamp.venue : 'All camps registered',
                          icon: Icons.campaign_rounded,
                          accentColor: const Color(0xFF0284C7),
                          onTap: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(builder: (_) => const CampManagementView()),
                            );
                          },
                        ),
                      ),
                    ],
                  );
                },
              ),

              const SizedBox(height: 24),

              // 3. CORE OPERATIONAL STATIONS (THE 2 AUTHORIZED MODULES)
              const Text(
                'Staff Coordination Stations',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF0F172A),
                  letterSpacing: -0.3,
                ),
              ),
              const SizedBox(height: 12),
              LayoutBuilder(
                builder: (context, constraints) {
                  final isWide = constraints.maxWidth >= 700;
                  final cardWidth = isWide ? (constraints.maxWidth - 12) / 2 : constraints.maxWidth;
                  return Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    children: [
                      _buildSupervisorActionCard(
                        context: context,
                        width: cardWidth,
                        icon: Icons.assignment_ind_rounded,
                        iconColor: AppTheme.brandPurple,
                        iconBgColor: AppTheme.brandPurpleLight,
                        badgeText: 'STAFF ROSTER',
                        badgeColor: AppTheme.brandPurple,
                        title: 'Camp Staff Assignments',
                        description: activeCamp != null
                            ? 'Provision field nurses, gynecologists & assign clinical roles to ${activeCamp.campCode}'
                            : 'Provision field nurses, gynecologists & assign staff rosters to outreach camps',
                        onTap: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(builder: (_) => const CampManagementView()),
                          );
                        },
                      ),
                      _buildSupervisorActionCard(
                        context: context,
                        width: cardWidth,
                        icon: Icons.badge_rounded,
                        iconColor: const Color(0xFF4F46E5),
                        iconBgColor: const Color(0xFFEEF2FF),
                        badgeText: 'RBAC ACTIVE',
                        badgeColor: const Color(0xFF4F46E5),
                        title: 'Staff & Personnel Directory (RBAC)',
                        description: 'Provision staff credentials, station role permissions, password/PIN resets & camp roster assignments.',
                        onTap: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(builder: (_) => const UserManagementView()),
                          );
                        },
                      ),
                    ],
                  );
                },
              ),

              const SizedBox(height: 24),

              // 4. ACTIVE CAMP ON-DUTY ROSTER SUMMARY
              if (activeCamp != null) ...[
                Card(
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                    side: const BorderSide(color: Color(0xFFE2E8F0), width: 1.2),
                  ),
                  color: Colors.white,
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: AppTheme.brandPurpleLight,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: const Icon(Icons.people_alt_rounded, color: AppTheme.brandPurple, size: 20),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'On-Duty Roster • ${activeCamp.campCode} (${activeCamp.venue})',
                                    style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: Color(0xFF0F172A)),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '${activeCampStaff.length} personnel assigned to this camp',
                                    style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                                  ),
                                ],
                              ),
                            ),
                            TextButton.icon(
                              style: TextButton.styleFrom(
                                foregroundColor: AppTheme.brandPurple,
                              ),
                              icon: const Icon(Icons.tune_rounded, size: 16),
                              label: const Text('Manage Roster', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                              onPressed: () {
                                Navigator.push(
                                  context,
                                  MaterialPageRoute(builder: (_) => const CampManagementView()),
                                );
                              },
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        if (activeCampStaff.isEmpty)
                          Container(
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF8FAFC),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: const Color(0xFFE2E8F0)),
                            ),
                            child: const Row(
                              children: [
                                Icon(Icons.info_outline, size: 20, color: Color(0xFF64748B)),
                                SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    'No personnel have been assigned to this camp yet. Click "Manage Roster" to deploy nurses, medical officers, and coordinators.',
                                    style: TextStyle(fontSize: 13, color: Color(0xFF475569)),
                                  ),
                                ),
                              ],
                            ),
                          )
                        else
                          Wrap(
                            spacing: 10,
                            runSpacing: 10,
                            children: activeCampStaff.map((st) {
                              final roleColor = st.role == UserRole.superAdmin
                                  ? AppTheme.primaryDark
                                  : (st.role == UserRole.staff
                                      ? const Color(0xFF4F46E5)
                                      : (st.role == UserRole.dataAnalyst ? const Color(0xFF334155) : AppTheme.primaryTeal));
                              return Container(
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFF8FAFC),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(color: const Color(0xFFE2E8F0)),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    CircleAvatar(
                                      radius: 13,
                                      backgroundColor: roleColor.withValues(alpha: 0.15),
                                      child: Text(
                                        st.name.isNotEmpty ? st.name[0].toUpperCase() : '?',
                                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: roleColor),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          st.name,
                                          style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold, color: Color(0xFF1E293B)),
                                        ),
                                        Text(
                                          st.rolesLabel,
                                          style: TextStyle(fontSize: 10, color: roleColor, fontWeight: FontWeight.w600),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              );
                            }).toList(),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  // ==========================================
  // 1. SUPER ADMIN DASHBOARD
  // ==========================================
  Widget _buildSuperAdminDashboard(BuildContext context, WidgetRef ref) {
    final user = ref.watch(authStateProvider).currentUser;
    final campState = ref.watch(campStateProvider);
    final deviceMgmt = ref.watch(deviceManagementProvider);
    final auditLogs = ref.watch(auditLogProvider);
    final patientState = ref.watch(patientListProvider);
    final superAdminSourcePatients = patientState.rawPatients.isNotEmpty
        ? patientState.rawPatients
        : patientState.patients;
    final activeCampPatients = campState.hasActiveCamp
        ? superAdminSourcePatients.where((p) => p.campId == campState.activeCamp!.id).toList()
        : superAdminSourcePatients;


    return SingleChildScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.symmetric(horizontal: 20.0, vertical: 24.0),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1180),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 1. EXECUTIVE COMMAND HEADER WITH LIVE PULSE & QUICK ACTIONS
              ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: Container(
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: const Color(0xFFE2E8F0), width: 1.2),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFF0F172A).withValues(alpha: 0.04),
                        blurRadius: 16,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Top Accent Gradient Bar
                      Container(
                        height: 4,
                        decoration: const BoxDecoration(
                          gradient: LinearGradient(
                            colors: [Color(0xFF30026E), Color(0xFF81005D), Color(0xFFBE185D)],
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.all(22),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // Main Title & Action Buttons Row (Responsive)
                            LayoutBuilder(
                              builder: (ctx, constraints) {
                                final isCompact = constraints.maxWidth < 720;
                                final actionButtons = Wrap(
                                  spacing: 10,
                                  runSpacing: 8,
                                  children: [
                                    ElevatedButton.icon(
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: AppTheme.brandPurple,
                                        foregroundColor: Colors.white,
                                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                        elevation: 0,
                                      ),
                                      icon: const Icon(Icons.add_location_alt_rounded, size: 17),
                                      label: const Text('New Camp', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                                      onPressed: () {
                                        Navigator.push(
                                          context,
                                          MaterialPageRoute(builder: (_) => const CampManagementView()),
                                        );
                                      },
                                    ),
                                    OutlinedButton.icon(
                                      style: OutlinedButton.styleFrom(
                                        foregroundColor: const Color(0xFF1E293B),
                                        backgroundColor: const Color(0xFFF8FAFC),
                                        side: const BorderSide(color: Color(0xFFCBD5E1), width: 1.2),
                                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                      ),
                                      icon: const Icon(Icons.swap_horiz_rounded, size: 17, color: AppTheme.brandPurple),
                                      label: const Text('Switch Camp', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                                      onPressed: () => _showQuickCampSwitchDialog(context, ref),
                                    ),
                                    OutlinedButton.icon(
                                      style: OutlinedButton.styleFrom(
                                        foregroundColor: const Color(0xFF1E293B),
                                        backgroundColor: const Color(0xFFF8FAFC),
                                        side: const BorderSide(color: Color(0xFFCBD5E1), width: 1.2),
                                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                      ),
                                      icon: const Icon(Icons.print_outlined, size: 17, color: Color(0xFFD97706)),
                                      label: const Text('Blank Forms', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                                      onPressed: () {
                                        final campState = ref.read(campStateProvider);
                                        BlankFormDownloadDialog.show(context, camp: campState.activeCamp);
                                      },
                                    ),
                                  ],
                                );

                                final titleSection = Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text(
                                      'Operations & Health Camp Governance',
                                      style: TextStyle(
                                        fontSize: 21,
                                        fontWeight: FontWeight.w900,
                                        color: Color(0xFF0F172A),
                                        letterSpacing: -0.4,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    const Text(
                                      'Manage lifecycle deployment, medical staff rosters, hardware identity whitelist, and intake synchronization across all field camps.',
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        color: Color(0xFF64748B),
                                        height: 1.4,
                                      ),
                                    ),
                                  ],
                                );

                                if (isCompact) {
                                  return Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      titleSection,
                                      const SizedBox(height: 14),
                                      actionButtons,
                                    ],
                                  );
                                }

                                return Row(
                                  crossAxisAlignment: CrossAxisAlignment.center,
                                  children: [
                                    Expanded(child: titleSection),
                                    const SizedBox(width: 20),
                                    actionButtons,
                                  ],
                                );
                              },
                            ),

                            // Bottom Integrated Operational Status Strip
                            const SizedBox(height: 18),
                            const Divider(height: 1, thickness: 1, color: Color(0xFFF1F5F9)),
                            const SizedBox(height: 14),
                            Wrap(
                              spacing: 24,
                              runSpacing: 10,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                const Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(Icons.check_circle_rounded, color: Color(0xFF10B981), size: 15),
                                    SizedBox(width: 6),
                                    Text('System Status: ', style: TextStyle(fontSize: 12, color: Color(0xFF64748B))),
                                    Text('All Services Online', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF065F46))),
                                  ],
                                ),
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(Icons.corporate_fare_rounded, color: AppTheme.brandPurple, size: 15),
                                    SizedBox(width: 6),
                                    const Text('Tenant: ', style: TextStyle(fontSize: 12, color: Color(0xFF64748B))),
                                    Builder(
                                      builder: (ctx) {
                                        final org = ref.watch(effectiveOrganizationProvider);
                                        return Text(org, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF0F172A)));
                                      },
                                    ),
                                  ],
                                ),
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(Icons.manage_accounts_outlined, color: Color(0xFF64748B), size: 15),
                                    SizedBox(width: 6),
                                    const Text('Console Root: ', style: TextStyle(fontSize: 12, color: Color(0xFF64748B))),
                                    Text(user?.name ?? 'Super Admin', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF0F172A))),
                                    const SizedBox(width: 4),
                                    InkWell(
                                      onTap: () => _showEditProfileDialog(context, ref, user),
                                      child: const Tooltip(
                                        message: 'Edit Profile & Organization',
                                        child: Icon(Icons.edit_outlined, size: 13, color: AppTheme.brandPurple),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 18),

              // 2. ACTION REQUIRED ALERT (IF FIELD DEVICES ARE PENDING REVIEW)
              if (deviceMgmt.pendingCount > 0) ...[
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFFBEB),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: const Color(0xFFFCD34D), width: 1.3),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.amber.withValues(alpha: 0.1),
                        blurRadius: 10,
                        offset: const Offset(0, 3),
                      ),
                    ],
                  ),
                  child: LayoutBuilder(
                    builder: (ctx, constraints) {
                      final isCompact = constraints.maxWidth < 580;
                      final reviewBtn = ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFFD97706),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                          elevation: 1,
                        ),
                        onPressed: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(builder: (_) => const DeviceManagementView()),
                          );
                        },
                        child: const Text('Review Devices', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                      );

                      if (isCompact) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Container(
                                  padding: const EdgeInsets.all(8),
                                  decoration: const BoxDecoration(
                                    color: Color(0xFFF59E0B),
                                    shape: BoxShape.circle,
                                  ),
                                  child: const Icon(Icons.devices_other_rounded, color: Colors.white, size: 20),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '${deviceMgmt.pendingCount} Field Tablet${deviceMgmt.pendingCount > 1 ? "s" : ""} Awaiting Whitelist',
                                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5, color: Color(0xFF78350F)),
                                      ),
                                      const SizedBox(height: 2),
                                      const Text(
                                        'Review hardware signatures before intake begins.',
                                        style: TextStyle(fontSize: 12, color: Color(0xFF92400E)),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            SizedBox(width: double.infinity, child: reviewBtn),
                          ],
                        );
                      }

                      return Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: const BoxDecoration(
                              color: Color(0xFFF59E0B),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(Icons.devices_other_rounded, color: Colors.white, size: 20),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${deviceMgmt.pendingCount} Field Tablet${deviceMgmt.pendingCount > 1 ? "s" : ""} Awaiting Hardware Whitelist Approval',
                                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5, color: Color(0xFF78350F)),
                                ),
                                const SizedBox(height: 2),
                                const Text(
                                  'New field workstations have submitted OTP verification challenges. Review hardware signatures before intake begins.',
                                  style: TextStyle(fontSize: 12, color: Color(0xFF92400E)),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 10),
                          reviewBtn,
                        ],
                      );
                    },
                  ),
                ),
                const SizedBox(height: 18),
              ],

              // 3. EXECUTIVE TELEMETRY & KPI METRICS (RESPONSIVE GRID)
              LayoutBuilder(
                builder: (ctx, constraints) {
                  final isWide = constraints.maxWidth > 850;
                  final isMedium = constraints.maxWidth > 550;
                  final cardWidth = isWide
                      ? (constraints.maxWidth - 32) / 3
                      : isMedium
                          ? (constraints.maxWidth - 16) / 2
                          : constraints.maxWidth;

                  return Wrap(
                    spacing: 16,
                    runSpacing: 14,
                    children: [
                      SizedBox(
                        width: cardWidth,
                        child: _buildExecutiveMetricCard(
                          label: 'Camp Operations',
                          value: () {
                             final openCount = campState.camps.where((c) => c.isOpen).length;
                             if (openCount == 0) return '0 Live Open';
                             if (openCount == 1) return '1 Live Active';
                             return '$openCount Live Active';
                           }(),
                           subtitle: () {
                             final openCount = campState.camps.where((c) => c.isOpen).length;
                             final totalCount = campState.camps.length;
                             if (openCount == 0) return '$totalCount total camp(s) registered';
                             return '$openCount active • $totalCount total camp(s)';
                           }(),
                          icon: Icons.campaign_rounded,
                          accentColor: AppTheme.brandPurple,
                          trailingBadge: campState.camps.any((c) => c.isOpen)
                              ? Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFECFDF5),
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(color: const Color(0xFFA7F3D0)),
                                  ),
                                  child: const Text('LIVE', style: TextStyle(color: Color(0xFF059669), fontSize: 10, fontWeight: FontWeight.bold)),
                                )
                              : null,
                          onTap: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(builder: (_) => const CampManagementView()),
                            );
                          },
                        ),
                      ),
                      SizedBox(
                        width: cardWidth,
                        child: _buildExecutiveMetricCard(
                          label: 'Hardware Security',
                          value: '${deviceMgmt.approvedCount} Authorized',
                          subtitle: deviceMgmt.pendingCount > 0
                              ? '${deviceMgmt.pendingCount} device(s) pending review'
                              : 'All hardware whitelisted',
                          icon: Icons.devices_rounded,
                          accentColor: const Color(0xFF4338CA),
                          trailingBadge: deviceMgmt.pendingCount > 0
                              ? Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFFEF3C7),
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(color: const Color(0xFFFCD34D)),
                                  ),
                                  child: Text('${deviceMgmt.pendingCount} PENDING', style: const TextStyle(color: Color(0xFFB45309), fontSize: 9.5, fontWeight: FontWeight.bold)),
                                )
                              : null,
                          onTap: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(builder: (_) => const DeviceManagementView()),
                            );
                          },
                        ),
                      ),
                      SizedBox(
                        width: cardWidth,
                        child: _buildExecutiveMetricCard(
                          label: 'Intake Throughput',
                          value: '${activeCampPatients.length} Registered',
                          subtitle: campState.hasActiveCamp
                              ? 'Active camp patient roll'
                              : '${patientState.patients.length} historical records',
                          icon: Icons.people_alt_rounded,
                          accentColor: AppTheme.brandMagenta,
                          onTap: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => PatientListView(
                                  campId: campState.activeCamp?.id,
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                  );
                },
              ),
              const SizedBox(height: 24),

              // 4. ACTIVE CAMP SPOTLIGHT & SUPERVISOR FIELD WORKSTATION HUB
              _buildActiveCampSpotlight(context, ref, campState, patientState),
              const SizedBox(height: 28),

              // 5. ADMINISTRATIVE CONTROL MODULES (2-COLUMN / 3-COLUMN GRID)
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 4,
                children: [
                  const Text(
                    'Administrative Governance & Master Controls',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: Color(0xFF0F172A), letterSpacing: -0.2),
                  ),
                  Text(
                    '4 System Modules Active',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Colors.grey.shade600),
                  ),
                ],
              ),
              const SizedBox(height: 14),

              LayoutBuilder(
                builder: (ctx, constraints) {
                  final isWide = constraints.maxWidth > 750;
                  final itemWidth = isWide ? (constraints.maxWidth - 16) / 2 : constraints.maxWidth;

                  return Wrap(
                    spacing: 16,
                    runSpacing: 16,
                    children: [
                      SizedBox(
                        width: itemWidth,
                        child: _buildAdminModuleCard(
                          context: context,
                          icon: Icons.badge_rounded,
                          title: 'Staff & Personnel Directory (RBAC)',
                          description: 'Provision staff credentials, station role permissions, password/PIN resets & camp roster assignments.',
                          badgeText: 'RBAC Active',
                          badgeColor: AppTheme.brandMagenta,
                          accentColor: AppTheme.brandMagenta,
                          actionPrompt: 'Staff Directory',
                          onTap: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(builder: (_) => const UserManagementView()),
                            );
                          },
                        ),
                      ),
                      SizedBox(
                        width: itemWidth,
                        child: _buildAdminModuleCard(
                          context: context,
                          icon: Icons.tune_rounded,
                          title: 'Clinical Master Data & Formulary',
                          description: 'Dynamic diagnoses, Yellow Form dropdown values, medicine formulary & referral hospital directories with EN/NE bilingual support.',
                          badgeText: 'Bilingual Formulary',
                          badgeColor: const Color(0xFF0284C7),
                          accentColor: const Color(0xFF0284C7),
                          actionPrompt: 'Configure Formularies',
                          onTap: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(builder: (_) => const MasterConfigView()),
                            );
                          },
                        ),
                      ),
                      SizedBox(
                        width: itemWidth,
                        child: _buildAdminModuleCard(
                          context: context,
                          icon: Icons.analytics_rounded,
                          title: 'Executive Reports & Cohort Analytics',
                          description: 'POP prolapse staging breakdown, cervical inspection metrics, 1-tap branded PDF clinical summary & full dataset Excel export.',
                          badgeText: 'PDF & Excel Ready',
                          badgeColor: const Color(0xFF7E22CE),
                          accentColor: const Color(0xFF7E22CE),
                          actionPrompt: 'Generate Reports',
                          onTap: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => CampReportView(
                                  initialCampId: campState.activeCamp?.id,
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                      SizedBox(
                        width: itemWidth,
                        child: _buildAdminModuleCard(
                          context: context,
                          icon: Icons.lock_clock_rounded,
                          title: 'Tamper-Evident System Audit Ledger',
                          description: 'Cryptographically chained event ledger, immutable SHA-256 verification & downloadable JSON compliance proof.',
                          badgeText: '${auditLogs.logs.length} Chained Blocks',
                          badgeColor: const Color(0xFF334155),
                          accentColor: const Color(0xFF334155),
                          actionPrompt: 'Inspect Audit Log',
                          onTap: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(builder: (_) => const AuditTrailView()),
                            );
                          },
                        ),
                      ),
                    ],
                  );
                },
              ),
              const SizedBox(height: 28),

              // 6. DISASTER RECOVERY & 1-TAP SYSTEM ACTIONS DOCK (hidden from UI)
              if (const bool.fromEnvironment('SHOW_DISASTER_RECOVERY')) ...[
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: LayoutBuilder(
                    builder: (ctx, constraints) {
                      final isCompact = constraints.maxWidth < 680;
                      final actionButtons = Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: AppTheme.brandPurple,
                              side: const BorderSide(color: AppTheme.brandPurple),
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                            ),
                            icon: const Icon(Icons.download_rounded, size: 16),
                            label: const Text('Export Audit Log', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold)),
                            onPressed: () => _exportAuditLogs(context, auditLogs.logs),
                          ),
                          ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppTheme.brandPurple,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                            ),
                            icon: const Icon(Icons.backup_table_rounded, size: 16),
                            label: const Text('Database Backup', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold)),
                            onPressed: () => _exportDatabaseBackup(context),
                          ),
                          OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: const Color(0xFF4338CA),
                              side: const BorderSide(color: Color(0xFF4338CA)),
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                            ),
                            icon: const Icon(Icons.settings_backup_restore_rounded, size: 16),
                            label: const Text('Restore Database', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold)),
                            onPressed: () => _showRestoreDatabaseDialog(context, ref),
                          ),
                        ],
                      );

                      if (isCompact) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Container(
                                  padding: const EdgeInsets.all(10),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFE2E8F0),
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: const Icon(Icons.storage_rounded, color: Color(0xFF334155), size: 22),
                                ),
                                const SizedBox(width: 12),
                                const Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Disaster Recovery & Data Export Operations',
                                        style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.bold, color: Color(0xFF0F172A)),
                                      ),
                                      SizedBox(height: 2),
                                      Text(
                                        'Safeguard clinical records with 1-tap local snapshots and proof-of-work exports.',
                                        style: TextStyle(fontSize: 11.5, color: Color(0xFF64748B)),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            actionButtons,
                          ],
                        );
                      }

                      return Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: const Color(0xFFE2E8F0),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: const Icon(Icons.storage_rounded, color: Color(0xFF334155), size: 22),
                          ),
                          const SizedBox(width: 14),
                          const Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Disaster Recovery & Data Export Operations',
                                  style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.bold, color: Color(0xFF0F172A)),
                                ),
                                SizedBox(height: 2),
                                Text(
                                  'Safeguard clinical records with 1-tap local database snapshots and proof-of-work audit exports.',
                                  style: TextStyle(fontSize: 11.5, color: Color(0xFF64748B)),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 12),
                          actionButtons,
                        ],
                      );
                    },
                  ),
                ),
                const SizedBox(height: 28),
              ],

              // 7. LIVE AUDIT ACTIVITY FEED
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Expanded(
                    child: Text(
                      'Live System Activity & Cryptographic Log',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Color(0xFF0F172A)),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 8),
                  TextButton.icon(
                    icon: const Icon(Icons.open_in_new, size: 14),
                    label: Text(
                      '${auditLogs.logs.length} Events (View All)',
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                    ),
                    onPressed: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => const AuditTrailView()),
                      );
                    },
                  ),
                ],
              ),
              const SizedBox(height: 10),
              _buildAuditFeedCard(context, auditLogs.logs),
            ],
          ),
        ),
      ),
    );
  }

  // ==========================================
  // SUPER ADMIN HELPER WIDGETS & METHODS
  // ==========================================
  Widget _buildActiveCampSpotlight(
    BuildContext context,
    WidgetRef ref,
    CampState campState,
    PatientListState patientState,
  ) {
    if (!campState.hasActiveCamp) {
      return Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: const Color(0xFFF8FAFC),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xFFE2E8F0), width: 1.2),
        ),
        child: LayoutBuilder(
          builder: (ctx, constraints) {
            final isCompact = constraints.maxWidth < 600;
            final openCampBtn = ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.primaryTeal,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
              ),
              icon: const Icon(Icons.swap_horiz_rounded, size: 16),
              label: const Text('Open Camp Session'),
              onPressed: () => _showQuickCampSwitchDialog(context, ref),
            );

            if (isCompact) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: Colors.amber.shade100,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(Icons.campaign_outlined, color: Colors.amber.shade900, size: 24),
                      ),
                      const SizedBox(width: 12),
                      const Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'No Active Clinical Camp Session In Progress',
                              style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.bold, color: Color(0xFF1E293B)),
                            ),
                            SizedBox(height: 3),
                            Text(
                              'Activate a scheduled camp session from your roster to begin recording patient intake and clinical exams.',
                              style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  SizedBox(width: double.infinity, child: openCampBtn),
                ],
              );
            }

            return Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.amber.shade100,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(Icons.campaign_outlined, color: Colors.amber.shade900, size: 28),
                ),
                const SizedBox(width: 16),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'No Active Clinical Camp Session In Progress',
                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: Color(0xFF1E293B)),
                      ),
                      SizedBox(height: 3),
                      Text(
                        'Activate a scheduled camp session from your roster to begin recording patient intake and clinical exams.',
                        style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                openCampBtn,
              ],
            );
          },
        ),
      );
    }

    final camp = campState.activeCamp!;
    final activeCampPatients = patientState.patients.where((p) => p.campId == camp.id).toList();

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppTheme.brandPurple.withValues(alpha: 0.25), width: 1.5),
        boxShadow: [
          BoxShadow(
            color: AppTheme.brandPurple.withValues(alpha: 0.06),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header: Code + Live Badge + Switch action (Responsive Wrap)
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFF30026E), Color(0xFF240046)],
                  ),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  camp.campCode,
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 11, letterSpacing: 0.5),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0xFFECFDF5),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: const Color(0xFFA7F3D0)),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.fiber_manual_record, color: Color(0xFF059669), size: 10),
                    SizedBox(width: 5),
                    Flexible(
                      child: Text(
                        'LIVE OPERATIONAL STATION',
                        style: TextStyle(color: Color(0xFF065F46), fontWeight: FontWeight.w700, fontSize: 10.5, letterSpacing: 0.3),
                        overflow: TextOverflow.ellipsis,
                        maxLines: 1,
                      ),
                    ),
                  ],
                ),
              ),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppTheme.brandPurple,
                  side: const BorderSide(color: AppTheme.brandPurple),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                ),
                icon: const Icon(Icons.swap_horiz_rounded, size: 15),
                label: const Text('Switch Camp', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                onPressed: () => _showQuickCampSwitchDialog(context, ref),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Camp Name
          Text(
            camp.name,
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: Color(0xFF0F172A), letterSpacing: -0.3),
          ),
          const SizedBox(height: 8),

          // Location & logistics pills
          Wrap(
            spacing: 16,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.location_on_rounded, size: 15, color: Color(0xFF64748B)),
                  const SizedBox(width: 4),
                  Flexible(
                    child: Text(
                      '${camp.venue}${camp.ward.trim().isNotEmpty ? ", Ward ${camp.ward.trim()}" : ""}, ${camp.municipality.isNotEmpty ? "${camp.municipality}, " : ""}${camp.district}',
                      style: const TextStyle(fontSize: 12.5, color: Color(0xFF475569), fontWeight: FontWeight.w500),
                      overflow: TextOverflow.ellipsis,
                      maxLines: 2,
                    ),
                  ),
                ],
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.date_range_rounded, size: 15, color: Color(0xFF64748B)),
                  const SizedBox(width: 4),
                  Flexible(
                    child: Text(
                      '${_formatDate(camp.startDate)} – ${_formatDate(camp.endDate)}',
                      style: const TextStyle(fontSize: 12, color: Color(0xFF475569)),
                      overflow: TextOverflow.ellipsis,
                      maxLines: 1,
                    ),
                  ),
                ],
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.badge_rounded, size: 15, color: AppTheme.brandPurple),
                  const SizedBox(width: 4),
                  Flexible(
                    child: Text(
                      '${camp.assignedStaffIds.length} Staff Assigned',
                      style: const TextStyle(fontSize: 12, color: AppTheme.brandPurple, fontWeight: FontWeight.bold),
                      overflow: TextOverflow.ellipsis,
                      maxLines: 1,
                    ),
                  ),
                ],
              ),
            ],
          ),

          const SizedBox(height: 18),
          const Divider(height: 1, color: Color(0xFFF1F5F9)),
          const SizedBox(height: 16),

          // Sub-Header
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Expanded(
                child: Text(
                  'Active Camp Operations & Roster Governance',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Color(0xFF334155), letterSpacing: 0.2),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: const Color(0xFFF1F5F9),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  '${activeCampPatients.length} Intakes Recorded',
                  style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF475569)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Operational Intelligence Card (Data Analyst Workstation)
          LayoutBuilder(
            builder: (context, constraints) {
              return _buildSupervisorActionCard(
                context: context,
                width: constraints.maxWidth,
                icon: Icons.analytics_rounded,
                iconColor: AppTheme.brandMagenta,
                iconBgColor: AppTheme.brandMagentaLight,
                badgeText: 'EPIDEMIOLOGY & CHARTS',
                badgeColor: AppTheme.brandMagenta,
                title: 'Data Analyst Workstation',
                description: 'Cross-camp POP staging charts, chief complaint ranking, age demographics & clinical dossiers',
                onTap: () {
                  Navigator.push(context, MaterialPageRoute(builder: (_) => const DataAnalystWorkstationPage()));
                },
              );
            },
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: LayoutBuilder(
              builder: (ctx, constraints) {
                final isCompact = constraints.maxWidth < 520;
                final overrideBtn = TextButton.icon(
                  icon: const Icon(Icons.open_in_new, size: 14),
                  label: const Text('Clinical Override', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                  onPressed: () => _showSupervisorClinicalOverrideDialog(context, campState),
                );

                if (isCompact) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Row(
                        children: [
                          Icon(Icons.verified_user_outlined, size: 18, color: Color(0xFF64748B)),
                          SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Clinical Intake & OCR Scanner are restricted to designated Data Taker consoles.',
                              style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Align(
                        alignment: Alignment.centerRight,
                        child: overrideBtn,
                      ),
                    ],
                  );
                }

                return Row(
                  children: [
                    const Icon(Icons.verified_user_outlined, size: 18, color: Color(0xFF64748B)),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        'Clinical Intake & OCR Scanner are restricted to designated Data Taker consoles.',
                        style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                      ),
                    ),
                    overrideBtn,
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildExecutiveMetricCard({
    required String label,
    required String value,
    required String subtitle,
    required IconData icon,
    required Color accentColor,
    VoidCallback? onTap,
    Widget? trailingBadge,
  }) {
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: Color(0xFFE2E8F0), width: 1.1),
      ),
      color: Colors.white,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 16.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Container(
                    padding: const EdgeInsets.all(9),
                    decoration: BoxDecoration(
                      color: accentColor.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(icon, color: accentColor, size: 20),
                  ),
                  if (trailingBadge != null)
                    trailingBadge
                  else
                    Icon(Icons.arrow_forward_ios_rounded, size: 12, color: Colors.grey.shade400),
                ],
              ),
              const SizedBox(height: 14),
              Text(
                value,
                style: const TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF0F172A),
                  letterSpacing: -0.4,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                label,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF475569),
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: const TextStyle(
                  fontSize: 11,
                  color: Color(0xFF94A3B8),
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAdminModuleCard({
    required BuildContext context,
    required IconData icon,
    required String title,
    required String description,
    required String badgeText,
    required Color badgeColor,
    required Color accentColor,
    required String actionPrompt,
    required VoidCallback onTap,
  }) {
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: Color(0xFFE2E8F0), width: 1.2),
      ),
      color: Colors.white,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        hoverColor: accentColor.withValues(alpha: 0.03),
        child: Padding(
          padding: const EdgeInsets.all(20.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [accentColor.withValues(alpha: 0.18), accentColor.withValues(alpha: 0.08)],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: accentColor.withValues(alpha: 0.25)),
                        ),
                        child: Icon(icon, color: accentColor, size: 24),
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: badgeColor.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: badgeColor.withValues(alpha: 0.28)),
                          ),
                          child: Text(
                            badgeText,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              color: badgeColor,
                              letterSpacing: 0.3,
                            ),
                            overflow: TextOverflow.ellipsis,
                            maxLines: 1,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF0F172A),
                      letterSpacing: -0.2,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    description,
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: Color(0xFF64748B),
                      height: 1.35,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Flexible(
                    child: Text(
                      actionPrompt,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.bold,
                        color: accentColor,
                      ),
                      overflow: TextOverflow.ellipsis,
                      maxLines: 1,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Icon(Icons.arrow_forward_rounded, size: 14, color: accentColor),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showQuickCampSwitchDialog(BuildContext context, WidgetRef ref) {
    final campState = ref.read(campStateProvider);

    showDialog(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: AppTheme.primaryTeal.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Icon(Icons.swap_horiz_rounded, color: AppTheme.primaryTeal),
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Switch Active Field Camp', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                    Text('Activates the selected camp for all staff intake sessions', style: TextStyle(fontSize: 11, color: Colors.grey)),
                  ],
                ),
              ),
            ],
          ),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 500),
            child: SizedBox(
              width: double.maxFinite,
              child: campState.camps.isEmpty
                ? const Padding(
                    padding: EdgeInsets.all(16.0),
                    child: Text('No camps configured yet. Please schedule a new camp first.'),
                  )
                : campState.camps.where((c) => c.isOpen).isEmpty
                  ? const Padding(
                      padding: EdgeInsets.all(16.0),
                      child: Text('No camps are currently open. Go to Camp Roster to open one.'),
                    )
                : ListView.separated(
                    shrinkWrap: true,
                    itemCount: campState.camps.where((c) => c.isOpen).length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (dialogCtx, index) {
                      final camp = campState.camps.where((c) => c.isOpen).toList()[index];

                      final isCurrent = camp.id == campState.activeCamp?.id;
                      return ListTile(
                        leading: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(
                            color: isCurrent ? AppTheme.primaryTeal : Colors.grey.shade200,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            camp.campCode,
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 11,
                              color: isCurrent ? Colors.white : Colors.black87,
                            ),
                          ),
                        ),
                        title: Text(camp.name, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                        subtitle: Text('${camp.venue}${camp.ward.trim().isNotEmpty ? ", Ward ${camp.ward.trim()}" : ""}, ${camp.district}', style: const TextStyle(fontSize: 11)),
                        trailing: isCurrent
                            ? Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                decoration: BoxDecoration(
                                  color: AppTheme.successGreen.withValues(alpha: 0.15),
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(color: AppTheme.successGreen.withValues(alpha: 0.3)),
                                ),
                                child: const Text(
                                  'ACTIVE',
                                  style: TextStyle(color: AppTheme.successGreen, fontSize: 10, fontWeight: FontWeight.bold),
                                ),
                              )
                            : OutlinedButton(
                                style: OutlinedButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                  minimumSize: Size.zero,
                                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                ),
                                onPressed: () {
                                  // Explicitly set this camp as the active live station
                                  // and persist to session — stable across syncs
                                  ref.read(campStateProvider.notifier).setActiveCamp(camp);
                                  ref.read(patientListProvider.notifier).loadPatients(camp.id, true);
                                  Navigator.pop(ctx);
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text('Live station switched to "${camp.name}" (${camp.campCode})'),
                                        backgroundColor: AppTheme.successGreen,
                                      ),
                                    );
                                  }
                                },
                                child: const Text('Set Active', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                              ),
                      );
                    },
                  ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Close'),
            ),
          ],
        );
      },
    );
  }

  Widget _buildAuditFeedCard(BuildContext context, List<AuditLogModel> logs) {
    if (logs.isEmpty) {
      return Card(
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: Color(0xFFE2E8F0)),
        ),
        color: Colors.white,
        child: const Padding(
          padding: EdgeInsets.all(24.0),
          child: Center(child: Text('No system audit events recorded yet.')),
        ),
      );
    }

    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: Color(0xFFE2E8F0)),
      ),
      color: Colors.white,
      child: ListView.separated(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        itemCount: logs.take(4).length,
        separatorBuilder: (_, _) => const Divider(height: 1, color: Color(0xFFF1F5F9)),
        itemBuilder: (context, index) {
          final log = logs[index];
          final categoryColor = _getAuditCategoryColor(log.action);
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 12.0),
            child: Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: categoryColor.withValues(alpha: 0.12),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(Icons.history_rounded, size: 18, color: categoryColor),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: categoryColor.withValues(alpha: 0.10),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              _extractCategoryTag(log.action),
                              style: TextStyle(
                                fontSize: 9.5,
                                fontWeight: FontWeight.bold,
                                color: categoryColor,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              log.action,
                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Color(0xFF1E293B)),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'By: ${log.userName} • ${log.timestamp.hour.toString().padLeft(2, "0")}:${log.timestamp.minute.toString().padLeft(2, "0")} (${_formatDate(log.timestamp)})',
                        style: const TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF1F5F9),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    log.logHash.length >= 8 ? log.logHash.substring(0, 8) : log.logHash,
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF475569),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Color _getAuditCategoryColor(String action) {
    final upper = action.toUpperCase();
    if (upper.contains('CAMP')) return AppTheme.brandPurple;
    if (upper.contains('DEVICE') || upper.contains('SECURITY') || upper.contains('LOCK')) return const Color(0xFF4338CA);
    if (upper.contains('USER') || upper.contains('STAFF')) return AppTheme.brandMagenta;
    if (upper.contains('PATIENT') || upper.contains('INTAKE') || upper.contains('ASSESSMENT')) return const Color(0xFF10B981);
    if (upper.contains('REPORT') || upper.contains('EXPORT')) return const Color(0xFF7E22CE);
    return const Color(0xFF64748B);
  }

  String _extractCategoryTag(String action) {
    final upper = action.toUpperCase();
    if (upper.contains('CAMP')) return 'CAMP';
    if (upper.contains('DEVICE') || upper.contains('SECURITY')) return 'SECURITY';
    if (upper.contains('USER') || upper.contains('STAFF')) return 'STAFF';
    if (upper.contains('PATIENT') || upper.contains('INTAKE')) return 'CLINICAL';
    if (upper.contains('REPORT') || upper.contains('EXPORT')) return 'REPORT';
    return 'SYSTEM';
  }

  String _formatDate(DateTime dt) {
    return '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
  }

  Future<void> _exportDatabaseBackup(BuildContext context) async {
    try {
      final snapshot = await DatabaseService().exportDatabaseSnapshot();
      final jsonString = const JsonEncoder.withIndent('  ').convert(snapshot);
      final bytes = utf8.encode(jsonString);
      final dateStr = DateTime.now().toIso8601String().replaceAll(':', '-').split('.').first;
      final filename = 'gynocamp_backup_$dateStr.json';
      final result = await FileDownloadHelper.saveAndDownloadFile(
        bytes: bytes,
        filename: filename,
        mimeType: 'application/json',
      );
      if (context.mounted) {
        FileDownloadHelper.showDownloadFeedback(context, result);
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Backup failed: $e'),
            backgroundColor: AppTheme.dangerRose,
          ),
        );
      }
    }
  }

  void _showRestoreDatabaseDialog(BuildContext context, WidgetRef ref) {
    final jsonCtrl = TextEditingController();
    Map<String, dynamic>? parsedSnapshot;
    String? validationError;

    showDialog(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final tables = parsedSnapshot?['tables'] as Map<String, dynamic>?;

          return AlertDialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            title: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFF4338CA).withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(Icons.settings_backup_restore_rounded, color: Color(0xFF4338CA)),
                ),
                const SizedBox(width: 12),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Restore Database Snapshot', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                      Text('Merge / restore offline clinical records from backup JSON', style: TextStyle(fontSize: 11, color: Colors.grey)),
                    ],
                  ),
                ),
              ],
            ),
            content: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 550),
              child: SizedBox(
                width: double.maxFinite,
                child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Paste the JSON content of a previously exported "gynocamp_backup_*.json" file below:',
                      style: TextStyle(fontSize: 12.5, color: Color(0xFF334155)),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: jsonCtrl,
                      maxLines: 7,
                      style: const TextStyle(fontFamily: 'monospace', fontSize: 11),
                      decoration: InputDecoration(
                        hintText: '{\n  "exported_at": "...",\n  "tables": {\n    "camps": [...],\n    "patients": [...]\n  }\n}',
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                        errorText: validationError,
                      ),
                      onChanged: (val) {
                        setDialogState(() {
                          try {
                            if (val.trim().isEmpty) {
                              parsedSnapshot = null;
                              validationError = null;
                              return;
                            }
                            final decoded = jsonDecode(val.trim());
                            if (decoded is Map<String, dynamic> && decoded.containsKey('tables') && decoded['tables'] is Map) {
                              parsedSnapshot = decoded;
                              validationError = null;
                            } else {
                              parsedSnapshot = null;
                              validationError = 'Invalid backup format: Missing "tables" object.';
                            }
                          } catch (e) {
                            parsedSnapshot = null;
                            validationError = 'Invalid JSON: ${e.toString().split(":").last}';
                          }
                        });
                      },
                    ),
                    if (parsedSnapshot != null && tables != null) ...[
                      const SizedBox(height: 14),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0xFFEEF2FF),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: const Color(0xFFC7D2FE)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                const Icon(Icons.verified_outlined, size: 16, color: Color(0xFF4338CA)),
                                const SizedBox(width: 6),
                                Text(
                                  'Backup Verified • Exported: ${parsedSnapshot!['exported_at'] ?? 'Unknown'}',
                                  style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: Color(0xFF3730A3)),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'Tables detected: ${tables.entries.map((e) => '${e.key} (${(e.value as List).length})').join(', ')}',
                              style: const TextStyle(fontSize: 11, color: Color(0xFF4338CA)),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogCtx),
                child: const Text('Cancel'),
              ),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF4338CA),
                  foregroundColor: Colors.white,
                ),
                icon: const Icon(Icons.restore_rounded, size: 16),
                label: const Text('Restore Records'),
                onPressed: parsedSnapshot == null
                    ? null
                    : () async {
                        Navigator.pop(dialogCtx);
                        try {
                          final results = await DatabaseService().restoreDatabaseSnapshot(parsedSnapshot!);
                          final totalRestored = results.values.fold<int>(0, (sum, count) => sum + count);

                          await ref.read(campStateProvider.notifier).loadCamps();
                          final activeCamp = ref.read(campStateProvider).activeCamp;
                          if (activeCamp != null) {
                            await ref.read(patientListProvider.notifier).loadPatients(activeCamp.id);
                          }
                          await ref.read(auditLogProvider.notifier).loadRecentLogs();

                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text('Database restored successfully: $totalRestored records merged across ${results.length} tables.'),
                                backgroundColor: AppTheme.successGreen,
                              ),
                            );
                          }
                        } catch (e) {
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text('Restore failed: $e'),
                                backgroundColor: AppTheme.dangerRose,
                              ),
                            );
                          }
                        }
                      },
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _exportAuditLogs(BuildContext context, List<AuditLogModel> logs) async {
    if (logs.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No audit logs available to export.')),
      );
      return;
    }
    try {
      final list = logs.map((l) => l.toMap()).toList();
      final jsonString = const JsonEncoder.withIndent('  ').convert(list);
      final bytes = utf8.encode(jsonString);
      final filename = ReportFilenameHelper.auditTrailJson();
      final result = await FileDownloadHelper.saveAndDownloadFile(
        bytes: bytes,
        filename: filename,
        mimeType: 'application/json',
      );
      if (context.mounted) {
        FileDownloadHelper.showDownloadFeedback(context, result);
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Export failed: $e'),
            backgroundColor: AppTheme.dangerRose,
          ),
        );
      }
    }
  }

  // ==========================================
  // 2. DATA TAKER (FIELD NURSE / CLERK) DASHBOARD
  // ==========================================
  Widget _buildDataTakerDashboard(BuildContext context, WidgetRef ref) {
    final campState = ref.watch(campStateProvider);
    // User-scoped camp: for DataTakers this is only the camp(s) they are
    // assigned to; for privileged roles it falls through to the global active.
    final userCamp = ref.watch(userActiveCampProvider);
    final syncState = ref.watch(syncStateProvider);
    final patientState = ref.watch(patientListProvider);
    final user = ref.watch(authStateProvider).currentUser;

    // isCampAssigned is true when the user has an assigned open camp.
    // userActiveCampProvider already handles the assignment filtering, so we
    // only need to check that it returned a non-null result.
    final isCampAssigned = userCamp != null;



    final dataTakerSourcePatients = patientState.rawPatients.isNotEmpty
        ? patientState.rawPatients
        : patientState.patients;
    final activeCampPatients = userCamp != null
        ? dataTakerSourcePatients.where((p) => p.campId == userCamp.id).toList()
        : dataTakerSourcePatients;
    final recentPatients = activeCampPatients.take(4).toList();
    final now = DateTime.now();
    final sessionTime = '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
    final totalRegistered = activeCampPatients.length;
    final pendingSync = syncState.pendingTotalCount;
    final syncedCount = (totalRegistered - pendingSync).clamp(0, totalRegistered);

    return SingleChildScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(20.0),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1080),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 1. Elevated Active Camp Field Station Banner
              Builder(
                builder: (context) {
                  final colorScheme = Theme.of(context).colorScheme;
                  final orgName = ref.watch(effectiveOrganizationProvider);
                  return Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [colorScheme.primary, colorScheme.secondary],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: [
                        BoxShadow(
                          color: colorScheme.primary.withValues(alpha: 0.18),
                          blurRadius: 10,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Organization Badge (no tenant ID)
                        Row(
                          children: [
                            const Icon(Icons.corporate_fare_rounded, color: Colors.white70, size: 14),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                orgName,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                  letterSpacing: 0.5,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),

                        Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.2),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 8,
                                height: 8,
                                decoration: BoxDecoration(
                                  color: isCampAssigned ? const Color(0xFF34D399) : const Color(0xFFFBBF24),
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  isCampAssigned ? 'LIVE FIELD STATION ACTIVE' : 'NO ACTIVE CAMP OPEN',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                    letterSpacing: 0.8,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                  maxLines: 1,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (isCampAssigned)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: Colors.white30),
                            ),
                            child: Text(
                              userCamp.campCode,
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                                fontSize: 11,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text(
                      userCamp?.name ?? 'No Active Camp Assigned',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    if (!isCampAssigned) ...[
                      const SizedBox(height: 6),
                      const Text(
                        'You are not assigned to any currently open camp. Please contact your Camp Supervisor to assign you to an active camp session.',
                        style: TextStyle(color: Colors.white70, fontSize: 13),
                      ),
                    ],
                    if (campState.hasActiveCamp && !isCampAssigned) ...[
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(
                          color: Colors.amber.shade900.withValues(alpha: 0.4),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: Colors.amber.shade300),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.gpp_maybe_rounded, color: Colors.amberAccent, size: 20),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                'Access Restricted: Your staff account is not assigned to any currently open camp. Contact your Camp Lead to update your roster assignment before recording data.',
                                style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    if (isCampAssigned) ...[
                      const SizedBox(height: 4),
                      Text(
                        'Location: ${userCamp.venue}${userCamp.ward.trim().isNotEmpty ? ", Ward ${userCamp.ward.trim()}" : ""}, ${userCamp.district}',
                        style: const TextStyle(color: Colors.white70, fontSize: 13),
                      ),
                      const SizedBox(height: 16),
                      const Divider(color: Colors.white24, height: 1),
                      const SizedBox(height: 14),
                      LayoutBuilder(
                        builder: (ctx, constraints) {
                          final isCompact = constraints.maxWidth < 520;
                          if (isCompact) {
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Wrap(
                                  spacing: 16,
                                  runSpacing: 10,
                                  children: [
                                    _buildStationBadge(
                                      icon: Icons.people_outline,
                                      label: 'Total Intake',
                                      value: '$totalRegistered Registered',
                                    ),
                                    _buildStationBadge(
                                      icon: syncState.hasPendingRecords ? Icons.cloud_queue : Icons.cloud_done,
                                      label: 'Sync Status',
                                      value: syncState.hasPendingRecords
                                          ? '${syncState.pendingTotalCount} Offline Pending'
                                          : '100% Synced',
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                Row(
                                  children: [
                                    const Icon(Icons.person_pin_rounded, color: Colors.white70, size: 15),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: Text(
                                        'Staff: ${user?.name ?? "Field Staff"} • Session: $sessionTime',
                                        style: const TextStyle(color: Colors.white70, fontSize: 11, fontWeight: FontWeight.w500),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            );
                          }
                          return Row(
                            children: [
                              _buildStationBadge(
                                icon: Icons.people_outline,
                                label: 'Total Intake',
                                value: '$totalRegistered Registered',
                              ),
                              const SizedBox(width: 20),
                              _buildStationBadge(
                                icon: syncState.hasPendingRecords ? Icons.cloud_queue : Icons.cloud_done,
                                label: 'Sync Status',
                                value: syncState.hasPendingRecords
                                    ? '${syncState.pendingTotalCount} Offline Pending'
                                    : '100% Synced',
                              ),
                              const Spacer(),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text(
                                    user?.name ?? 'Field Staff',
                                    style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold),
                                  ),
                                  Text(
                                    'Session: $sessionTime',
                                    style: const TextStyle(color: Colors.white60, fontSize: 10),
                                  ),
                                ],
                              ),
                            ],
                          );
                        },
                      ),
                      const SizedBox(height: 14),
                      const Divider(color: Colors.white12, height: 1),
                      const SizedBox(height: 12),
                      // TODAY'S SHIFT STATS ROW (Responsive Wrap)
                      Wrap(
                        spacing: 12,
                        runSpacing: 10,
                        children: [
                          _buildShiftStatChip(
                            icon: Icons.person_add_rounded,
                            label: 'Registered',
                            value: totalRegistered.toString(),
                            accent: const Color(0xFF34D399),
                          ),
                          _buildShiftStatChip(
                            icon: Icons.cloud_done_rounded,
                            label: 'Synced',
                            value: syncedCount.toString(),
                            accent: const Color(0xFF60A5FA),
                          ),
                          _buildShiftStatChip(
                            icon: Icons.cloud_queue_rounded,
                            label: 'Pending',
                            value: pendingSync.toString(),
                            accent: pendingSync > 0 ? const Color(0xFFFBBF24) : const Color(0xFF34D399),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              );
                },
              ),
              const SizedBox(height: 18),

              // 2. Fast Patient Search & Triage Bar
              _DashboardPatientSearchBar(
                canSearch: campState.hasActiveCamp ||
                    userCamp != null ||
                    (user?.assignedCampIds.isNotEmpty ?? false),
                effectiveCampId: userCamp?.id ??
                    (user?.assignedCampIds.isNotEmpty == true
                        ? user!.assignedCampIds.first
                        : null),
              ),
              const SizedBox(height: 22),

              // 3. Primary Clinical Action Stations Grid
              const Text(
                'Clinical Stations (Field Workstation Workflow)',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Color(0xFF1E293B)),
              ),
              const SizedBox(height: 12),
              LayoutBuilder(
                builder: (ctx, constraints) {
                  final isCompact = constraints.maxWidth < 620;
                  final tile1 = _buildActionTile(
                    icon: Icons.person_add_alt_1_rounded,
                    title: 'Register Patient (दर्ता)',
                    subtitle: 'Fast intake demographics, visit reasons, duplicate detection & consent',
                    color: AppTheme.primaryTeal,
                    stationBadge: 'Station 1: Intake',
                    actionPrompt: 'New Patient Intake',
                    onTap: () {
                      if (userCamp == null) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('No assigned open camp found. Please ask your Camp Lead to assign you to an active camp.'),
                          ),
                        );
                        return;
                      }
                      Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => const PatientRegistrationView()),
                      );
                    },
                  );

                  final tile2 = _buildActionTile(
                    icon: Icons.document_scanner_rounded,
                    title: 'Scan Yellow Form (स्क्यान)',
                    subtitle: 'Dual-page camera OCR, OMR checkbox detector & auto-population',
                    color: const Color(0xFF0284C7),
                    stationBadge: 'AI OCR Engine',
                    actionPrompt: 'Launch Form Scanner',
                    onTap: () {
                      if (userCamp == null) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('No assigned open camp found. Please ask your Camp Lead to assign you to an active camp.'),
                          ),
                        );
                        return;
                      }
                      Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => const FormScanView()),
                      );
                    },
                  );

                  final tile3 = _buildActionTile(
                    icon: Icons.people_alt_rounded,
                    title: 'Patient Roll & Triage (सूची)',
                    subtitle: 'Active triage queue, Station 1–6 clinical steppers & patient charts',
                    color: const Color(0xFF4F46E5),
                    stationBadge: 'Queue: $totalRegistered',
                    actionPrompt: 'View All Patients',
                    onTap: () {
                      if (!campState.hasActiveCamp) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Please open or select an active camp first!')),
                        );
                        return;
                      }
                      Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => PatientListView(campId: userCamp?.id)),
                      );
                    },
                  );

                  final tile4 = _buildActionTile(
                    icon: syncState.isSyncing
                        ? Icons.sync_rounded
                        : (syncState.hasPendingRecords
                            ? Icons.cloud_upload_rounded
                            : Icons.cloud_done_rounded),
                    title: 'Offline Sync Hub (सिंक)',
                    subtitle: 'Local AES-256 encrypted database & central server replication',
                    color: syncState.hasPendingRecords ? const Color(0xFFD97706) : const Color(0xFF059669),
                    stationBadge: syncState.hasPendingRecords
                        ? '${syncState.pendingTotalCount} Pending'
                        : '100% Synced',
                    actionPrompt: 'Check Sync Console',
                    onTap: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => const SyncStatusView()),
                      );
                    },
                  );

                  if (isCompact) {
                    return Column(
                      children: [
                        tile1,
                        const SizedBox(height: 12),
                        tile2,
                        const SizedBox(height: 12),
                        tile3,
                        const SizedBox(height: 12),
                        tile4,
                      ],
                    );
                  }

                  return Column(
                    children: [
                      Row(
                        children: [
                          Expanded(child: tile1),
                          const SizedBox(width: 14),
                          Expanded(child: tile2),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          Expanded(child: tile3),
                          const SizedBox(width: 14),
                          Expanded(child: tile4),
                        ],
                      ),
                    ],
                  );
                },
              ),
              const SizedBox(height: 24),

              // 4. Recent Station Intakes / Live Queue Section
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 4,
                children: [
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      const Text(
                        'Recent Station Intakes',
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Color(0xFF1E293B)),
                      ),
                      if (activeCampPatients.isNotEmpty)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(
                            color: AppTheme.primaryTeal.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            'Showing ${recentPatients.length} of $totalRegistered',
                            style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: AppTheme.primaryTeal),
                          ),
                        ),
                    ],
                  ),
                  if (activeCampPatients.isNotEmpty)
                    TextButton.icon(
                      icon: const Icon(Icons.arrow_forward_rounded, size: 14),
                      label: Text(
                        'View All ($totalRegistered)',
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppTheme.primaryTeal),
                      ),
                      onPressed: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(builder: (_) => PatientListView(campId: userCamp?.id)),
                        );
                      },
                    ),
                ],
              ),
              const SizedBox(height: 8),

              if (recentPatients.isEmpty)
                Card(
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                    side: const BorderSide(color: Color(0xFFE2E8F0)),
                  ),
                  color: Colors.white,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24.0, vertical: 28.0),
                    child: Column(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: AppTheme.primaryTeal.withValues(alpha: 0.1),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(Icons.assignment_turned_in_outlined, color: AppTheme.primaryTeal, size: 32),
                        ),
                        const SizedBox(height: 12),
                        const Text(
                          'Station Ready for Clinical Intake',
                          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: Color(0xFF1E293B)),
                        ),
                        const SizedBox(height: 4),
                        const Text(
                          'No patients registered in current camp yet today. Tap "Register Patient" or "Scan Yellow Form" to begin.',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 12.5, color: Color(0xFF64748B)),
                        ),
                      ],
                    ),
                  ),
                )
              else
                ListView.separated(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: recentPatients.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final p = recentPatients[index];
                    return Card(
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: const BorderSide(color: Color(0xFFE2E8F0)),
                      ),
                      color: Colors.white,
                      child: LayoutBuilder(
                        builder: (ctx, itemConstraints) {
                          final isNarrowItem = itemConstraints.maxWidth < 480;
                          if (isNarrowItem) {
                            return InkWell(
                              onTap: () {
                                Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => ClinicalAssessmentView(patient: p),
                                  ),
                                );
                              },
                              borderRadius: BorderRadius.circular(12),
                              child: Padding(
                                padding: const EdgeInsets.all(12),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        CircleAvatar(
                                          backgroundColor: AppTheme.primaryTeal.withValues(alpha: 0.12),
                                          child: Text(
                                            p.firstName.isNotEmpty ? p.firstName[0].toUpperCase() : 'P',
                                            style: const TextStyle(fontWeight: FontWeight.bold, color: AppTheme.primaryTeal),
                                          ),
                                        ),
                                        const SizedBox(width: 10),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Row(
                                                children: [
                                                  Flexible(
                                                    child: Text(
                                                      '${p.firstName} ${p.surname}',
                                                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                                                      overflow: TextOverflow.ellipsis,
                                                    ),
                                                  ),
                                                  const SizedBox(width: 6),
                                                  Container(
                                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                                    decoration: BoxDecoration(
                                                      color: Colors.blueGrey.withValues(alpha: 0.1),
                                                      borderRadius: BorderRadius.circular(4),
                                                    ),
                                                    child: Text(
                                                      p.patientId,
                                                      style: const TextStyle(fontFamily: 'monospace', fontSize: 10, fontWeight: FontWeight.bold),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                              const SizedBox(height: 2),
                                              Text(
                                                'Age: ${p.age} • Ward ${p.ward} • ${p.reasonsForVisit.isNotEmpty ? p.reasonsForVisit.first : "General Checkup"}',
                                                style: const TextStyle(fontSize: 11.5, color: Color(0xFF64748B)),
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 10),
                                    SizedBox(
                                      width: double.infinity,
                                      child: ElevatedButton.icon(
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: AppTheme.primaryTeal,
                                          foregroundColor: Colors.white,
                                          padding: const EdgeInsets.symmetric(vertical: 8),
                                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                        ),
                                        icon: const Icon(Icons.assignment_outlined, size: 14),
                                        label: const Text('Clinical Chart', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                                        onPressed: () {
                                          Navigator.push(
                                            context,
                                            MaterialPageRoute(
                                              builder: (_) => ClinicalAssessmentView(patient: p),
                                            ),
                                          );
                                        },
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          }

                          return ListTile(
                            contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                            leading: CircleAvatar(
                              backgroundColor: AppTheme.primaryTeal.withValues(alpha: 0.12),
                              child: Text(
                                p.firstName.isNotEmpty ? p.firstName[0].toUpperCase() : 'P',
                                style: const TextStyle(fontWeight: FontWeight.bold, color: AppTheme.primaryTeal),
                              ),
                            ),
                            title: Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    '${p.firstName} ${p.surname}',
                                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: Colors.blueGrey.withValues(alpha: 0.1),
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: Text(
                                    p.patientId,
                                    style: const TextStyle(fontFamily: 'monospace', fontSize: 10, fontWeight: FontWeight.bold),
                                  ),
                                ),
                              ],
                            ),
                            subtitle: Text(
                              'Age: ${p.age} • Ward ${p.ward} • ${p.reasonsForVisit.isNotEmpty ? p.reasonsForVisit.first : "General Checkup"}',
                              style: const TextStyle(fontSize: 11.5, color: Color(0xFF64748B)),
                              overflow: TextOverflow.ellipsis,
                            ),
                            trailing: ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppTheme.primaryTeal,
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                minimumSize: Size.zero,
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                              ),
                              icon: const Icon(Icons.assignment_outlined, size: 14),
                              label: const Text('Clinical Chart', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                              onPressed: () {
                                Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => ClinicalAssessmentView(patient: p),
                                  ),
                                );
                              },
                            ),
                          );
                        },
                      ),
                    );
                  },
                ),
              const SizedBox(height: 24),

              // 5. Shift Summary & Lead Handover Card (Responsive)
              Card(
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: const BorderSide(color: Color(0xFFE2E8F0)),
                ),
                color: Colors.white,
                child: Padding(
                  padding: const EdgeInsets.all(18.0),
                  child: LayoutBuilder(
                    builder: (ctx, constraints) {
                      final isCompact = constraints.maxWidth < 650;
                      final actionButtons = Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: Colors.teal.shade800,
                              side: BorderSide(color: Colors.teal.shade200),
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                            ),
                            icon: const Icon(Icons.history_edu_rounded, size: 18),
                            label: const Text('My Activity', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold)),
                            onPressed: () {
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => const AuditTrailView(),
                                ),
                              );
                            },
                          ),
                          ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.teal.shade700,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                            ),
                            icon: const Icon(Icons.summarize_rounded, size: 18),
                            label: const Text('Camp Summary', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
                            onPressed: () {
                              final staffCampId = userCamp?.id ??
                                  (user?.assignedCampIds.isNotEmpty == true
                                      ? user!.assignedCampIds.first
                                      : null);
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => CampReportView(
                                    initialCampId: staffCampId,
                                  ),
                                ),
                              );
                            },
                          ),
                        ],
                      );

                      if (isCompact) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Container(
                                  padding: const EdgeInsets.all(10),
                                  decoration: BoxDecoration(
                                    color: Colors.teal.shade50,
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Icon(Icons.picture_as_pdf_rounded, color: Colors.teal.shade700, size: 28),
                                ),
                                const SizedBox(width: 14),
                                const Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Camp Clinical Summary & Lead Handover',
                                        style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.bold, color: Color(0xFF1E293B)),
                                      ),
                                      SizedBox(height: 2),
                                      Text(
                                        'Generate instant PDF summary for the camp lead before leaving the venue.',
                                        style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 14),
                            actionButtons,
                          ],
                        );
                      }

                      return Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: Colors.teal.shade50,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Icon(Icons.picture_as_pdf_rounded, color: Colors.teal.shade700, size: 28),
                          ),
                          const SizedBox(width: 16),
                          const Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Camp Clinical Summary & Lead Handover',
                                  style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.bold, color: Color(0xFF1E293B)),
                                ),
                                SizedBox(height: 2),
                                Text(
                                  'Generate instant PDF summary for the camp lead before leaving the venue.',
                                  style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          actionButtons,
                        ],
                      );
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildStationBadge({
    required IconData icon,
    required String label,
    required String value,
  }) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 15, color: Colors.white70),
        const SizedBox(width: 6),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: const TextStyle(fontSize: 10, color: Colors.white60)),
            Text(value, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.white)),
          ],
        ),
      ],
    );
  }

  /// Shift stats chip for the data taker session header.
  Widget _buildShiftStatChip({
    required IconData icon,
    required String label,
    required String value,
    required Color accent,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.white.withValues(alpha: 0.15)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.all(5),
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.2),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, size: 13, color: accent),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                value,
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: accent, height: 1.0),
              ),
              Text(
                label,
                style: const TextStyle(fontSize: 9.5, color: Colors.white60, fontWeight: FontWeight.w500),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ==========================================
  // 3. DATA ANALYST DASHBOARD
  // ==========================================
  Widget _buildDataAnalystDashboard(BuildContext context, WidgetRef ref) {
    return const _DataAnalystWorkstation();
  }

  // ==========================================
  // SHARED REUSABLE COMPONENTS
  // ==========================================
  Widget _buildActionTile({
    required IconData icon,
    required String title,
    required String subtitle,
    required Color color,
    required VoidCallback onTap,
    String? stationBadge,
    String? actionPrompt,
  }) {
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: color.withValues(alpha: 0.25), width: 1.2),
      ),
      color: Colors.white,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.all(18.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(icon, color: color, size: 24),
                  ),
                  if (stationBadge != null)
                    Flexible(
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: color.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: color.withValues(alpha: 0.2)),
                        ),
                        child: Text(
                          stationBadge,
                          overflow: TextOverflow.ellipsis,
                          maxLines: 1,
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                            color: color,
                            letterSpacing: 0.3,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              Text(
                title,
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: Color(0xFF1E293B)),
              ),
              const SizedBox(height: 4),
              Text(
                subtitle,
                style: const TextStyle(fontSize: 12, color: Color(0xFF64748B), height: 1.3),
              ),
              if (actionPrompt != null) ...[
                const SizedBox(height: 14),
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        actionPrompt,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: color,
                        ),
                        overflow: TextOverflow.ellipsis,
                        maxLines: 1,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(Icons.arrow_forward_rounded, size: 14, color: color),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSupervisorActionCard({
    required BuildContext context,
    required double width,
    required IconData icon,
    required Color iconColor,
    required Color iconBgColor,
    required String badgeText,
    required Color badgeColor,
    required String title,
    required String description,
    required VoidCallback onTap,
  }) {
    return SizedBox(
      width: width,
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: iconColor.withValues(alpha: 0.22), width: 1.2),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Colors.white,
                  iconBgColor.withValues(alpha: 0.20),
                ],
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: iconBgColor,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(icon, color: iconColor, size: 22),
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: badgeColor.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: badgeColor.withValues(alpha: 0.3), width: 0.8),
                        ),
                        child: Text(
                          badgeText,
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.4,
                            color: badgeColor,
                          ),
                          overflow: TextOverflow.ellipsis,
                          maxLines: 1,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF0F172A),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  description,
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: Color(0xFF64748B),
                    height: 1.35,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Text(
                      'Launch Station',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: iconColor,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(Icons.arrow_forward_rounded, size: 14, color: iconColor),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _showNoCampAlert(BuildContext context) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.campaign_outlined, color: AppTheme.warningAmber, size: 40),
        title: const Text('No Active Camp Open'),
        content: const Text(
          'Direct supervisor clinical intake requires an active camp station. Please open or schedule a camp from the Camp Lifecycle management view.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton.icon(
            icon: const Icon(Icons.add),
            label: const Text('Go to Camp Management'),
            onPressed: () {
              Navigator.pop(ctx);
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const CampManagementView()),
              );
            },
          ),
        ],
      ),
    );
  }

  void _showSupervisorClinicalOverrideDialog(BuildContext context, CampState campState) {
    if (!campState.hasActiveCamp) {
      _showNoCampAlert(context);
      return;
    }
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        actionsOverflowButtonSpacing: 8,
        actionsOverflowDirection: VerticalDirection.down,
        title: const Row(
          children: [
            Icon(Icons.medical_services_rounded, color: AppTheme.primaryTeal),
            SizedBox(width: 10),
            Expanded(
              child: Text(
                'Supervisor Clinical Override',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        content: const Text(
          'You are launching field clinical entry from an administrative Super Admin console. Select the station you wish to access:',
          style: TextStyle(fontSize: 13, color: Color(0xFF475569)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton.icon(
            icon: const Icon(Icons.person_add_alt_1_rounded, size: 16),
            label: const Text('Station 1: Intake'),
            style: ElevatedButton.styleFrom(backgroundColor: AppTheme.primaryTeal, foregroundColor: Colors.white),
            onPressed: () {
              Navigator.pop(ctx);
              Navigator.push(context, MaterialPageRoute(builder: (_) => const PatientRegistrationView()));
            },
          ),
          ElevatedButton.icon(
            icon: const Icon(Icons.document_scanner_rounded, size: 16),
            label: const Text('Scan Form'),
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF4338CA), foregroundColor: Colors.white),
            onPressed: () {
              Navigator.pop(ctx);
              Navigator.push(context, MaterialPageRoute(builder: (_) => const FormScanView()));
            },
          ),
          ElevatedButton.icon(
            icon: const Icon(Icons.assignment_ind_rounded, size: 16),
            label: const Text('Patient Roll'),
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF7E22CE), foregroundColor: Colors.white),
            onPressed: () {
              Navigator.pop(ctx);
              Navigator.push(context, MaterialPageRoute(builder: (_) => const PatientListView()));
            },
          ),
        ],
      ),
    );
  }

  void _showEditProfileDialog(BuildContext context, WidgetRef ref, UserModel? user) {
    if (user == null) return;
    final nameCtrl = TextEditingController(text: user.name);
    final currentOrg = ref.read(effectiveOrganizationProvider);
    final tenantCtrl = TextEditingController(text: currentOrg);
    final phoneCtrl = TextEditingController(text: user.phone);
    final deviceState = ref.read(deviceSecurityProvider);

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: AppTheme.brandPurple.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Icon(Icons.business_center_outlined, color: AppTheme.brandPurple, size: 22),
            ),
            const SizedBox(width: 12),
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('SaaS Profile & Tenant Settings', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                  Text('Configure your admin identity & organization details', style: TextStyle(fontSize: 11, color: Colors.grey)),
                ],
              ),
            ),
          ],
        ),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: SizedBox(
            width: double.maxFinite,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Administrator / User Name *',
                      hintText: 'e.g. System Administrator or Dr. Jane Doe',
                      prefixIcon: Icon(Icons.person_outline, size: 18),
                    ),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: tenantCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Organization / Tenant Name *',
                      hintText: 'e.g. Nepal Health Outreach Network',
                      prefixIcon: Icon(Icons.corporate_fare_outlined, size: 18),
                    ),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: phoneCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Contact Phone Number',
                      hintText: 'e.g. 9851000001',
                      prefixIcon: Icon(Icons.phone_outlined, size: 18),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF0FDF4),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0xFFBBF7D0)),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.info_outline, size: 16, color: Color(0xFF16A34A)),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Tenant ID: ${user.tenantId} • ${user.hasMultipleRoles ? 'Roles: ${user.rolesLabel} (working as ${user.role.displayNameEn})' : 'Role: ${user.role.displayNameEn}'}',
                            style: const TextStyle(fontSize: 11, color: Color(0xFF15803D), fontWeight: FontWeight.w600),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.brandPurple,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            ),
            onPressed: () async {
              final newName = nameCtrl.text.trim();
              final newTenant = tenantCtrl.text.trim();
              if (newName.isEmpty) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Please enter an administrator name.')),
                );
                return;
              }
              final updated = user.copyWith(
                name: newName,
                tenantName: newTenant.isNotEmpty ? newTenant : user.tenantName,
                phone: phoneCtrl.text.trim(),
              );

              final messenger = ScaffoldMessenger.of(context);
              Navigator.pop(ctx);

              final success = await ref.read(authStateProvider.notifier).updateProfile(
                updatedUser: updated,
                deviceId: deviceState.device?.deviceId ?? 'dev-admin',
              );

              if (success) {
                if (newTenant.isNotEmpty) {
                  await ref.read(authStateProvider.notifier).updateTenantOrganization(
                    newOrgName: newTenant,
                    tenantId: user.tenantId,
                    deviceId: deviceState.device?.deviceId ?? 'dev-admin',
                  );
                  await ref.read(campStateProvider.notifier).loadCamps();
                }
                messenger.showSnackBar(
                  SnackBar(content: Text('Updated profile to "$newName" ($newTenant).')),
                );
              }
            },
            child: const Text('Save Profile'),
          ),
        ],
      ),
    );
  }
}

class DataAnalystWorkstationPage extends StatelessWidget {
  const DataAnalystWorkstationPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        toolbarHeight: 68,
        elevation: 0,
        backgroundColor: Colors.transparent,
        flexibleSpace: AppTheme.brandAppBarFlexibleSpace,
        bottom: AppTheme.brandAppBarBottomLine,
        iconTheme: const IconThemeData(color: Color(0xFF1E0A38)),
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Data Analyst Workstation',
              style: TextStyle(
                fontSize: 17.5,
                fontWeight: FontWeight.w800,
                color: Color(0xFF1E0A38),
                letterSpacing: -0.3,
              ),
            ),
            Text(
              'Cross-Camp Epidemiology & Visual Analytics',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w500,
                color: Color(0xFF64748B),
              ),
            ),
          ],
        ),
      ),
      body: const _DataAnalystWorkstation(),
    );
  }
}

class _DataAnalystWorkstation extends ConsumerStatefulWidget {
  const _DataAnalystWorkstation();

  @override
  ConsumerState<_DataAnalystWorkstation> createState() => _DataAnalystWorkstationState();
}

class _DataAnalystWorkstationState extends ConsumerState<_DataAnalystWorkstation> {
  final TextEditingController _searchController = TextEditingController();
  String _selectedCampId = 'all'; // 'all' or specific camp ID
  String _selectedPopStage = 'all'; // 'all', '0', '1', '2', '3', '4', 'significant'
  String _selectedVisitReason = 'all'; // 'all' or specific visit reason code/label
  String _selectedComplaint = 'all'; // 'all' or specific chief complaint code/label
  String _selectedSurgery = 'all'; // 'all', 'yes', 'no', 'referral'
  String _selectedAgeBracket = 'all'; // 'all', '<20', '20-35', '36-50', '51-65', '>65'
  String _selectedIntakeStatus = 'all'; // 'all', 'completed', 'pending', 'followup'
  String _selectedDoctor = 'all'; // 'all' or doctor name
  String _selectedNurse = 'all'; // 'all' or nurse name
  String _selectedDiagnosis = 'all'; // 'all' or specific dynamic diagnosis
  String _selectedTreatment = 'all'; // 'all', 'medications', or 'med:<name>'
  String _selectedTreatmentLevel = 'all'; // 'all', 'council_level', 'full_check_up', 'none'
  bool _highBpOnly = false;
  bool _pessaryOnly = false;
  String _activeTab = 'overview'; // 'overview', 'patients', 'charts', 'camps'
  bool _filtersExpanded = true;
  String? _exportingPatientId;
  bool _isExportingExcel = false;
  int _registryPage = 0; // pagination: current page for patient registry
  final Map<String, ClinicalVisitModel> _patientVisits = {};
  final Set<String> _attemptedVisitPatientIds = {};
  int _visitLoadGeneration = 0;
  bool _isLoadingVisits = false;
  List<PatientModel> _workstationPatients = [];
  bool _isLoadingPatients = false;
  List<LookupItemModel> _campVisitReasons = [];
  List<LookupItemModel> _campChiefComplaints = [];
  List<LookupItemModel> _campDiagnoses = [];
  List<LookupItemModel> _campMedicines = [];
  List<LookupItemModel> _campReferralHospitals = [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _initCampAndData();
    });
  }

  List<CampModel> _getVisibleCamps(CampState campState, UserModel? user) {
    final isSuperAdmin = user?.role == UserRole.superAdmin || (user?.isSuperAdmin ?? false);
    if (isSuperAdmin) return campState.camps;
    if (user == null) return [];
    return campState.camps
        .where((c) =>
            c.isStaffAssigned(user.id) ||
            user.assignedCampIds.contains(c.id))
        .toList();
  }

  void _initCampAndData() {
    final campState = ref.read(campStateProvider);
    final user = ref.read(authStateProvider).currentUser;
    final isSuperAdmin = user?.role == UserRole.superAdmin || (user?.isSuperAdmin ?? false);
    final visibleCamps = _getVisibleCamps(campState, user);

    if (!isSuperAdmin && visibleCamps.isNotEmpty) {
      if (!visibleCamps.any((c) => c.id == _selectedCampId)) {
        _selectedCampId = visibleCamps.length == 1 ? visibleCamps.first.id : 'all';
      }
    } else if (campState.activeCamp != null && _selectedCampId != 'all') {
      _selectedCampId = campState.activeCamp!.id;
    }
    _fetchDataForCamp(_selectedCampId);
  }

  Future<void> _fetchDataForCamp(String campId) async {
    final campState = ref.read(campStateProvider);
    final user = ref.read(authStateProvider).currentUser;
    final isSuperAdmin = user?.role == UserRole.superAdmin || (user?.isSuperAdmin ?? false);
    final visibleCamps = _getVisibleCamps(campState, user);
    final visibleCampIds = visibleCamps.map((c) => c.id).toList();

    // If non-superadmin and no assigned camps exist, clear immediately
    if (!isSuperAdmin && visibleCamps.isEmpty) {
      _visitLoadGeneration++;
      if (mounted) {
        setState(() {
          _workstationPatients = [];
          _patientVisits.clear();
          _attemptedVisitPatientIds.clear();
          _campVisitReasons = [];
          _campChiefComplaints = [];
          _campDiagnoses = [];
          _campMedicines = [];
          _campReferralHospitals = [];
          _isLoadingPatients = false;
        });
      }
      return;
    }

    final effectiveCampId = campId == 'all' ? null : campId;
    final allowedCampIds = campId == 'all'
        ? (!isSuperAdmin ? visibleCampIds : null)
        : [campId];

    _visitLoadGeneration++;
    if (mounted) {
      setState(() {
        _isLoadingPatients = true;
        _patientVisits.clear();
        _attemptedVisitPatientIds.clear();
      });
    }
    try {
      final repo = ref.read(patientRepositoryProvider);
      final patients = await repo.getPatientsByCamp(effectiveCampId, allowedCampIds);

      final lookupRepo = ref.read(lookupRepositoryProvider);
      final masterReasons = await lookupRepo.getItemsByCategory('visit_reason', campId: effectiveCampId, allowedCampIds: allowedCampIds, activeOnly: true);
      final masterComplaints = await lookupRepo.getItemsByCategory('chief_complaint', campId: effectiveCampId, allowedCampIds: allowedCampIds, activeOnly: true);
      final masterDiags = await lookupRepo.getItemsByCategory('diagnosis', campId: effectiveCampId, allowedCampIds: allowedCampIds, activeOnly: true);
      final masterMeds = await lookupRepo.getItemsByCategory('medicine', campId: effectiveCampId, allowedCampIds: allowedCampIds, activeOnly: true);
      final masterHosps = await lookupRepo.getItemsByCategory('referral_hospital', campId: effectiveCampId, allowedCampIds: allowedCampIds, activeOnly: true);

      await ref.read(reportingViewModelProvider.notifier).loadSummary(
            campId: effectiveCampId,
            allowedCampIds: allowedCampIds,
            diagnosisFilter: _selectedDiagnosis == 'all' ? null : _selectedDiagnosis,
            popStageFilter: _selectedPopStage == 'all' ? null : _selectedPopStage,
            treatmentFilter: _selectedTreatment != 'all'
                ? _selectedTreatment
                : (_pessaryOnly
                    ? 'pessary'
                    : (_selectedSurgery == 'surgery_done' ? 'surgery_done' : null)),
            doctorFilter: _selectedDoctor == 'all' ? null : _selectedDoctor,
            nurseFilter: _selectedNurse == 'all' ? null : _selectedNurse,
            visitReasonFilter: _selectedVisitReason == 'all' ? null : _selectedVisitReason,
            complaintFilter: _selectedComplaint == 'all' ? null : _selectedComplaint,
            treatmentLevelFilter: _selectedTreatmentLevel == 'all' ? null : _selectedTreatmentLevel,
          );

      final summary = ref.read(reportingViewModelProvider).summary;
      if (summary != null && summary.visits.isNotEmpty) {
        for (final v in summary.visits) {
          _patientVisits[v.patientId] = v;
          _attemptedVisitPatientIds.add(v.patientId);
        }
      }

      final finalPatients = patients.isNotEmpty
          ? patients
          : (summary?.patients ?? const <PatientModel>[]);

      if (mounted) {
        setState(() {
          _workstationPatients = finalPatients;
          _campVisitReasons = masterReasons;
          _campChiefComplaints = masterComplaints;
          _campDiagnoses = masterDiags;
          _campMedicines = masterMeds;
          _campReferralHospitals = masterHosps;
          _isLoadingPatients = false;
        });
      }

      if (finalPatients.isNotEmpty) {
        _loadVisitsForPatients(finalPatients);
      }
    } catch (_) {
      if (mounted) {
        setState(() => _isLoadingPatients = false);
      }
    }
  }

  void _onCampChanged(String? newCampId) {
    if (newCampId == null || newCampId == _selectedCampId) return;
    setState(() {
      _selectedCampId = newCampId;
      _registryPage = 0;
      // Reset camp-scoped filters so selections don't linger across camps
      _selectedDoctor = 'all';
      _selectedNurse = 'all';
      _selectedVisitReason = 'all';
      _selectedComplaint = 'all';
      _selectedDiagnosis = 'all';
      _selectedTreatment = 'all';
      _selectedSurgery = 'all';
      _pessaryOnly = false;
    });
    _fetchDataForCamp(newCampId);
  }

  void _loadVisitsForPatients(List<PatientModel> patients) async {
    final missingPatients = patients
        .where((p) =>
            !_patientVisits.containsKey(p.patientId) &&
            !_attemptedVisitPatientIds.contains(p.patientId))
        .toList();
    if (missingPatients.isEmpty) return;

    final generation = _visitLoadGeneration;
    _isLoadingVisits = true;
    for (final p in missingPatients) {
      _attemptedVisitPatientIds.add(p.patientId);
    }

    final repo = ref.read(patientRepositoryProvider);
    final Map<String, ClinicalVisitModel> loaded = {};
    for (final p in missingPatients) {
      if (generation != _visitLoadGeneration) return;
      try {
        final visit = await repo.getInitialClinicalVisit(p.patientId, patientUuid: p.id);
        if (visit != null) {
          loaded[p.patientId] = visit;
        }
      } catch (_) {}
    }

    if (generation != _visitLoadGeneration) return;
    if (mounted && loaded.isNotEmpty) {
      setState(() {
        _patientVisits.addAll(loaded);
        _isLoadingVisits = false;
      });
    } else {
      _isLoadingVisits = false;
    }
  }

  int get _activeFilterCount {
    int count = 0;
    if (_selectedCampId != 'all') count++;
    if (_selectedPopStage != 'all') count++;
    if (_selectedVisitReason != 'all') count++;
    if (_selectedComplaint != 'all') count++;
    if (_selectedSurgery != 'all') count++;
    if (_selectedAgeBracket != 'all') count++;
    if (_selectedDiagnosis != 'all') count++;
    if (_selectedTreatment != 'all') count++;
    if (_selectedTreatmentLevel != 'all') count++;
    if (_selectedIntakeStatus != 'all') count++;
    if (_selectedDoctor != 'all') count++;
    if (_selectedNurse != 'all') count++;
    if (_highBpOnly) count++;
    if (_pessaryOnly) count++;
    if (_searchController.text.trim().isNotEmpty) count++;
    return count;
  }

  void _resetFilters() {
    setState(() {
      _searchController.clear();
      _selectedPopStage = 'all';
      _selectedVisitReason = 'all';
      _selectedComplaint = 'all';
      _selectedSurgery = 'all';
      _selectedAgeBracket = 'all';
      _selectedDiagnosis = 'all';
      _selectedTreatment = 'all';
      _selectedTreatmentLevel = 'all';
      _selectedIntakeStatus = 'all';
      _selectedDoctor = 'all';
      _selectedNurse = 'all';
      _highBpOnly = false;
      _pessaryOnly = false;
      _registryPage = 0;
    });
    _fetchDataForCamp(_selectedCampId);
  }

  bool get _hasClientOnlyFilter =>
      _searchController.text.trim().isNotEmpty ||
      _selectedSurgery != 'all' ||
      _selectedAgeBracket != 'all' ||
      _highBpOnly ||
      _pessaryOnly ||
      _selectedIntakeStatus != 'all';

  Future<void> _exportExcel(
    UserModel? user,
    String deviceId, {
    List<PatientModel>? filteredPatients,
  }) async {
    setState(() => _isExportingExcel = true);
    try {
      CampReportSummaryModel? summaryOverride;
      if (_hasClientOnlyFilter && filteredPatients != null) {
        final campState = ref.read(campStateProvider);
        CampModel? targetCamp;
        if (_selectedCampId != 'all') {
          try {
            targetCamp = campState.camps.firstWhere((c) => c.id == _selectedCampId);
          } catch (_) {}
        }
        final filteredVisits = <ClinicalVisitModel>[];
        for (final p in filteredPatients) {
          final v = _patientVisits[p.patientId];
          if (v != null && !v.isFollowUp) {
            filteredVisits.add(v);
          }
        }
        final applied = <String, String>{
          if (_selectedPopStage != 'all') 'POP Stage': _selectedPopStage,
          if (_selectedVisitReason != 'all') 'Visit Reason': _selectedVisitReason,
          if (_selectedComplaint != 'all') 'Chief Complaint': _selectedComplaint,
          if (_selectedSurgery != 'all') 'Surgical Referral': _selectedSurgery,
          if (_selectedAgeBracket != 'all') 'Age Cohort': _selectedAgeBracket,
          if (_selectedDiagnosis != 'all') 'Diagnosis': _selectedDiagnosis,
          if (_selectedTreatment != 'all') 'Medication': _selectedTreatment,
          if (_pessaryOnly) 'Pessary': 'Pessary Fitted',
          if (_selectedTreatmentLevel != 'all') 'Consultation': _selectedTreatmentLevel,
          if (_selectedIntakeStatus != 'all') 'Intake Status': _selectedIntakeStatus,
          if (_highBpOnly) 'Vitals Alert': 'HTN >= 140/90',
          if (_selectedDoctor != 'all') 'Doctor': _selectedDoctor,
          if (_selectedNurse != 'all') 'Nurse': _selectedNurse,
          if (_searchController.text.trim().isNotEmpty) 'Search': _searchController.text.trim(),
        };
        summaryOverride = ReportAggregationService().aggregate(
          camp: targetCamp,
          patients: filteredPatients,
          visits: filteredVisits,
          generatedBy: user?.name ?? 'Data Analyst',
          appliedFilters: applied,
        );
      }
      final savedPath = await ref.read(reportingViewModelProvider.notifier).exportExcel(
            userId: user?.id ?? 'usr-analyst',
            userName: user?.name ?? 'Data Analyst',
            userRole: user?.role.toDbString() ?? 'DATA_ANALYST',
            deviceId: deviceId,
            summaryOverride: summaryOverride,
          );
      if (mounted) {
        if (savedPath != null) {
          final campState = ref.read(campStateProvider);
          final campCode = summaryOverride?.campCode ??
              campState.selectedCamp?.campCode ??
              campState.activeCamp?.campCode ??
              (_selectedCampId != 'all' ? _selectedCampId : 'CAMP');
          final result = DownloadResult.fromSavedPath(
            savedPath: savedPath,
            filename: ReportFilenameHelper.campExcelRegister(campCode),
            mimeType: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
          );
          FileDownloadHelper.showDownloadFeedback(context, result);
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              backgroundColor: Colors.red.shade700,
              content: const Text('Failed to export Excel report.'),
            ),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: Colors.red.shade700,
            content: Text('Error generating Excel: $e'),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isExportingExcel = false);
      }
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _exportPatientDossier(PatientModel patient) async {
    final user = ref.read(authStateProvider).currentUser;
    final deviceState = ref.read(deviceSecurityProvider);
    final campState = ref.read(campStateProvider);
    final targetCamp = campState.camps.isNotEmpty
        ? campState.camps.firstWhere((c) => c.id == patient.campId, orElse: () => campState.camps.first)
        : campState.selectedCamp ?? campState.activeCamp;

    setState(() {
      _exportingPatientId = patient.patientId;
    });

    try {
      final patientRepo = ref.read(patientRepositoryProvider);
      final allVisits = await patientRepo.getClinicalVisits(
        patient.patientId,
        patientUuid: patient.id,
      );
      final visit = _patientVisits[patient.patientId] ??
          await patientRepo.getInitialClinicalVisit(
            patient.patientId,
            patientUuid: patient.id,
          );

      final savedPath = await ref.read(reportingViewModelProvider.notifier).exportIndividualPatientPdf(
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

      if (mounted) {
        if (savedPath != null) {
          final result = DownloadResult.fromSavedPath(
            savedPath: savedPath,
            filename: ReportFilenameHelper.patientDossier(patient.patientId),
            mimeType: 'application/pdf',
          );
          FileDownloadHelper.showDownloadFeedback(context, result);
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              backgroundColor: Colors.red.shade700,
              content: Text('Failed to generate individual dossier for ${patient.fullName}.'),
            ),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: Colors.red.shade700,
            content: Text('Error generating PDF: $e'),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _exportingPatientId = null;
        });
      }
    }
  }

  void _inspectPatientDossier(PatientModel patient) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _PatientDossierInspectionSheet(
        patient: patient,
        cachedVisit: _patientVisits[patient.patientId],
        onExportPdf: () {
          Navigator.pop(ctx);
          _exportPatientDossier(patient);
        },
      ),
    );
  }

  List<String> _lookupAliasesForKey(List<LookupItemModel> items, String key) {
    final keyNorm = key.trim().toLowerCase();
    final keySpaced = keyNorm.replaceAll('_', ' ');
    final aliases = <String>{};
    for (final item in items) {
      final c = item.code.toLowerCase().trim();
      final cSpaced = c.replaceAll('_', ' ');
      final en = item.labelEn.toLowerCase().trim();
      final ne = item.labelNe.toLowerCase().trim();
      final id = item.id.toLowerCase().trim();
      if (keyNorm == c ||
          keySpaced == cSpaced ||
          keyNorm == en ||
          keySpaced == en ||
          (ne.isNotEmpty && (keyNorm == ne || keySpaced == ne)) ||
          keyNorm == id) {
        if (c.isNotEmpty) aliases.add(c);
        if (en.isNotEmpty) aliases.add(en);
        if (ne.isNotEmpty) aliases.add(ne);
      }
    }
    return aliases.toList();
  }

  bool _matchesVisitReason(PatientModel p, String reasonKey) {
    if (reasonKey == 'all') return true;
    return ReportingRepository.visitReasonMatchesFilter(
      reasonsForVisit: p.reasonsForVisit,
      targetReason: reasonKey,
      lookupAliases: _lookupAliasesForKey(_campVisitReasons, reasonKey),
    );
  }

  bool _matchesComplaint(PatientModel p, ClinicalVisitModel? visit, String complaintKey) {
    if (complaintKey == 'all') return true;
    return ReportingRepository.chiefComplaintMatchesFilter(
      visit: visit,
      targetComplaint: complaintKey,
      lookupAliases: _lookupAliasesForKey(_campChiefComplaints, complaintKey),
    );
  }

  bool _matchesTreatment(PatientModel p, ClinicalVisitModel? visit, String treatmentKey) {
    if (treatmentKey == 'all') return true;
    final pessaryType = visit != null ? visit.pessaryType : p.pessaryType;
    final pessarySize = visit != null ? visit.pessarySize : p.pessarySize;
    final surgicalReferral = visit != null ? visit.surgicalReferral : p.surgicalReferral;
    final surgeryDone = p.surgeryDone == true || (visit?.surgeryDone == true);
    final counselingList = visit != null ? visit.counseling : p.counseling;
    final allMeds = visit != null
        ? visit.uniqueAllMedications
        : ClinicalConstants.combineUniqueMedications(p.medications, p.customMedication);

    switch (treatmentKey) {
      case 'pessary':
        return (pessaryType != null && pessaryType.trim().isNotEmpty) ||
            (pessarySize != null && pessarySize.trim().isNotEmpty);
      case 'surgery':
        return ClinicalConstants.normalizeSurgicalReferral(surgicalReferral) != null;
      case 'surgery_done':
        return surgeryDone;
      case 'counseling':
        return counselingList.isNotEmpty;
      case 'medications':
        return allMeds.any(ReportingRepository.isRealMedication);
      default:
        if (treatmentKey.startsWith('med:')) {
          final targetMed = ReportingRepository.foldAccents(treatmentKey.substring(4).trim());
          return allMeds.any((m) => ReportingRepository.foldAccents(m).contains(targetMed));
        }
        if (treatmentKey.startsWith('hosp:')) {
          final targetHosp = treatmentKey.substring(5).trim();
          return ReportingRepository.surgicalReferralMatchesFilter(
            surgicalReferral,
            targetHosp,
          );
        }
        return true;
    }
  }

  bool _doctorNamesMatch(String a, String b) => DoctorProfile.namesMatch(a, b);

  bool _matchesDoctor(PatientModel p, ClinicalVisitModel? visit, String docName, CampState campState) {
    if (docName == 'all') return true;
    if (DoctorProfile.canonicalKey(docName).isEmpty) return false;

    if (visit != null) {
      final primaryMatch = visit.primaryDoctorName != null && _doctorNamesMatch(visit.primaryDoctorName!, docName);
      final attendingMatch = visit.attendingDoctorNames.any((d) => _doctorNamesMatch(d, docName));
      if (primaryMatch || attendingMatch) return true;
    }

    final patientPrimaryMatch = p.primaryDoctorName != null && _doctorNamesMatch(p.primaryDoctorName!, docName);
    final patientAttendingMatch = p.attendingDoctorNames.any((d) => _doctorNamesMatch(d, docName));
    if (patientPrimaryMatch || patientAttendingMatch) return true;

    return false;
  }

  bool _nurseNamesMatch(String a, String b) => NurseProfile.namesMatch(a, b);

  bool _matchesNurse(PatientModel p, ClinicalVisitModel? visit, String nurseName) {
    if (nurseName == 'all') return true;
    if (NurseProfile.canonicalKey(nurseName).isEmpty) return false;

    if (visit != null) {
      final primaryMatch = visit.primaryNurseName != null && _nurseNamesMatch(visit.primaryNurseName!, nurseName);
      final attendingMatch = visit.attendingNurseNames.any((n) => _nurseNamesMatch(n, nurseName));
      if (primaryMatch || attendingMatch) return true;
    }

    final patientPrimaryMatch = p.primaryNurseName != null && _nurseNamesMatch(p.primaryNurseName!, nurseName);
    final patientAttendingMatch = p.attendingNurseNames.any((n) => _nurseNamesMatch(n, nurseName));
    if (patientPrimaryMatch || patientAttendingMatch) return true;

    // Decision 5: Visit-based accountability only (no solo-nurse fallback)
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(authStateProvider).currentUser;
    final campState = ref.watch(campStateProvider);
    final reportingState = ref.watch(reportingViewModelProvider);
    final patientState = ref.watch(patientListProvider);
    final deviceState = ref.watch(deviceSecurityProvider);

    final isSuperAdmin = user?.role == UserRole.superAdmin || (user?.isSuperAdmin ?? false);
    final visibleCamps = _getVisibleCamps(campState, user);

    ref.listen<CampState>(campStateProvider, (previous, next) {
      final currentUser = ref.read(authStateProvider).currentUser;
      final currentVisible = _getVisibleCamps(next, currentUser);
      final currentVisibleIds = currentVisible.map((c) => c.id).toSet();

      // If a specific camp was selected and it no longer exists (e.g. was deleted)
      if (_selectedCampId != 'all' && !currentVisibleIds.contains(_selectedCampId)) {
        setState(() {
          _selectedCampId = currentVisible.length == 1 ? currentVisible.first.id : 'all';
          _registryPage = 0;
          _selectedDoctor = 'all';
          _selectedVisitReason = 'all';
          _selectedComplaint = 'all';
          _selectedDiagnosis = 'all';
          _selectedTreatment = 'all';
          _pessaryOnly = false;
        });
        _fetchDataForCamp(_selectedCampId);
      } else if (_selectedCampId == 'all' && previous?.camps.length != next.camps.length) {
        // Camp list changed (camp deleted or added); re-fetch to adjust scope
        _fetchDataForCamp('all');
      }
    });

    final summary = reportingState.summary;
    // Prefer isolated workstation cohort to prevent background sync from wiping patient list
    final basePatients = _workstationPatients.isNotEmpty
        ? _workstationPatients
        : (patientState.rawPatients.isNotEmpty ? patientState.rawPatients : patientState.patients);

    final visibleCampIds = visibleCamps.map((c) => c.id).toSet();
    final allPatients = !isSuperAdmin && user != null
        ? basePatients.where((p) => visibleCampIds.contains(p.campId)).toList()
        : basePatients;

    // Patients strictly scoped to currently selected camp (or all camps)
    final campScopedPatients = _selectedCampId == 'all'
        ? allPatients
        : allPatients.where((p) => p.campId == _selectedCampId).toList();

    // Collect all dynamic doctors scoped strictly to the selected camp (or all visible camps)
    final doctorMap = <String, DoctorProfile>{};
    void addDoctorRaw(String raw) {
      final trimmed = raw.trim();
      if (trimmed.isEmpty) return;
      final parsed = DoctorProfile.parse(trimmed);
      if (!parsed.isValid) return;
      final key = parsed.canonicalNameKey;
      if (key.isEmpty) return;
      final existing = doctorMap[key];
      doctorMap[key] = existing == null
          ? parsed
          : DoctorProfile.pickPreferred(existing, parsed);
    }

    for (final p in campScopedPatients) {
      final v = _patientVisits[p.patientId];
      if (v != null) {
        if (v.primaryDoctorName != null && v.primaryDoctorName!.trim().isNotEmpty) {
          addDoctorRaw(v.primaryDoctorName!);
        }
        for (final doc in v.attendingDoctorNames) {
          if (doc.trim().isNotEmpty) {
            addDoctorRaw(doc);
          }
        }
      }
      if (p.primaryDoctorName != null && p.primaryDoctorName!.trim().isNotEmpty) {
        addDoctorRaw(p.primaryDoctorName!);
      }
      for (final doc in p.attendingDoctorNames) {
        if (doc.trim().isNotEmpty) {
          addDoctorRaw(doc);
        }
      }
    }
    final sortedDoctorProfiles = doctorMap.values.toList()
      ..sort((a, b) => a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase()));
    final sortedDoctors = sortedDoctorProfiles.map((d) => d.formattedLabel).toList();
    if (_selectedDoctor != 'all' && !sortedDoctors.contains(_selectedDoctor)) {
      final matchingDoc = sortedDoctorProfiles.where((d) => _doctorNamesMatch(d.formattedLabel, _selectedDoctor)).firstOrNull;
      _selectedDoctor = matchingDoc?.formattedLabel ?? 'all';
    }

    // Compute live patient counts per doctor in the camp scope
    final doctorCounts = <String, int>{};
    for (final doc in sortedDoctors) {
      int count = 0;
      for (final p in campScopedPatients) {
        final v = _patientVisits[p.patientId];
        if (_matchesDoctor(p, v, doc, campState)) {
          count++;
        }
      }
      doctorCounts[doc] = count;
    }

    // Collect all dynamic nurses scoped strictly to nurses who have patient records in the selected camp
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
    for (final p in campScopedPatients) {
      final v = _patientVisits[p.patientId];
      if (v != null) {
        if (v.primaryNurseName != null && v.primaryNurseName!.trim().isNotEmpty) {
          addNurseRaw(v.primaryNurseName!);
        }
        for (final n in v.attendingNurseNames) {
          addNurseRaw(n);
        }
      }
      if (p.primaryNurseName != null && p.primaryNurseName!.trim().isNotEmpty) {
        addNurseRaw(p.primaryNurseName!);
      }
      for (final n in p.attendingNurseNames) {
        addNurseRaw(n);
      }
    }
    final sortedNurses = nurseMap.values.map((n) => n.formattedLabel).toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    if (_selectedNurse != 'all' && !sortedNurses.contains(_selectedNurse)) {
      final matchingNurse = sortedNurses
          .where((n) => _nurseNamesMatch(n, _selectedNurse))
          .firstOrNull;
      _selectedNurse = matchingNurse ?? 'all';
    }

    // Compute live patient counts per nurse in the camp scope
    final nurseCounts = <String, int>{};
    for (final nurse in sortedNurses) {
      int count = 0;
      for (final p in campScopedPatients) {
        final v = _patientVisits[p.patientId];
        if (_matchesNurse(p, v, nurse)) {
          count++;
        }
      }
      nurseCounts[nurse] = count;
    }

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

    // 1. Visit Reason definitions (Master Data Category: visit_reason) — deduplicated by semantic key & label
    final visitReasonDefinitions = <String, String>{};
    final seenVisitReasonSemanticKeys = <String>{};
    final seenVisitReasonLabels = <String>{};
    for (final item in _campVisitReasons) {
      if (item.isActive) {
        final label = item.bilingualLabel;
        final semKey = canonicalReasonOrComplaintKey('${item.code} ${item.labelEn} ${item.labelNe}');
        final normLabel = label.trim().toLowerCase();
        if (seenVisitReasonSemanticKeys.add(semKey) && seenVisitReasonLabels.add(normLabel)) {
          visitReasonDefinitions[item.code] = label;
        }
      }
    }
    // Include visit reasons actually recorded in existing camp patients (only if not already covered)
    for (final p in campScopedPatients) {
      for (final r in p.reasonsForVisit) {
        final rTrim = r.trim();
        if (rTrim.isNotEmpty) {
          final rCode = rTrim.toLowerCase();
          final label = ClinicalConstants.visitReasonOptions[rCode] ??
              ClinicalConstants.visitReasonOptions[rCode.replaceAll('_', ' ')] ??
              rTrim;
          final semKey = canonicalReasonOrComplaintKey('$rCode $label');
          final normLabel = label.trim().toLowerCase();
          if (seenVisitReasonSemanticKeys.add(semKey) && seenVisitReasonLabels.add(normLabel)) {
            visitReasonDefinitions[rCode] = label;
          }
        }
      }
    }
    // Only fallback to ClinicalConstants when viewing All Camps and no visit reasons are configured
    if (_selectedCampId == 'all' && visitReasonDefinitions.isEmpty) {
      ClinicalConstants.visitReasonOptions.forEach((key, label) {
        final semKey = canonicalReasonOrComplaintKey('$key $label');
        final normLabel = label.trim().toLowerCase();
        if (seenVisitReasonSemanticKeys.add(semKey) && seenVisitReasonLabels.add(normLabel)) {
          visitReasonDefinitions[key] = label;
        }
      });
    }
    if (_selectedVisitReason != 'all' && !visitReasonDefinitions.containsKey(_selectedVisitReason)) {
      _selectedVisitReason = 'all';
    }

    final visitReasonCounts = <String, int>{};
    for (final entry in visitReasonDefinitions.entries) {
      int count = 0;
      for (final p in campScopedPatients) {
        if (_matchesVisitReason(p, entry.key)) {
          count++;
        }
      }
      visitReasonCounts[entry.key] = count;
    }

    // 2. Chief Clinical Complaint definitions (Master Data Category: chief_complaint) — deduplicated by semantic key & label
    final complaintDefinitions = <String, String>{};
    final seenComplaintSemanticKeys = <String>{};
    final seenComplaintLabels = <String>{};
    for (final item in _campChiefComplaints) {
      if (item.isActive) {
        final label = item.bilingualLabel;
        final semKey = canonicalReasonOrComplaintKey('${item.code} ${item.labelEn} ${item.labelNe}');
        final normLabel = label.trim().toLowerCase();
        if (seenComplaintSemanticKeys.add(semKey) && seenComplaintLabels.add(normLabel)) {
          complaintDefinitions[item.code] = label;
        }
      }
    }
    // Include complaints actually recorded in existing camp visits (only if not already covered)
    for (final p in campScopedPatients) {
      final v = _patientVisits[p.patientId];
      if (v != null) {
        final complaints = ReportingRepository.extractActiveVisitComplaints(v);
        for (final c in complaints) {
          final cCode = c.toLowerCase();
          final label = ReportingRepository.canonicalStation1ComplaintLabels[cCode] ??
              ReportingRepository.canonicalStation1ComplaintLabels[cCode.replaceAll('_', ' ')] ??
              ClinicalConstants.visitReasonOptions[cCode] ??
              ClinicalConstants.visitReasonOptions[cCode.replaceAll('_', ' ')] ??
              c;
          final semKey = canonicalReasonOrComplaintKey('$cCode $label');
          final normLabel = label.trim().toLowerCase();
          if (seenComplaintSemanticKeys.add(semKey) && seenComplaintLabels.add(normLabel)) {
            complaintDefinitions[cCode] = label;
          }
        }
      }
    }
    if (_selectedComplaint != 'all' && !complaintDefinitions.containsKey(_selectedComplaint)) {
      _selectedComplaint = 'all';
    }

    final complaintCounts = <String, int>{};
    for (final entry in complaintDefinitions.entries) {
      int count = 0;
      for (final p in campScopedPatients) {
        final v = _patientVisits[p.patientId];
        if (_matchesComplaint(p, v, entry.key)) {
          count++;
        }
      }
      complaintCounts[entry.key] = count;
    }

    // Medication filter definitions (All Medications + Master Catalog + Recorded Custom Medications)
    final treatmentDefinitions = <String, String>{
      'medications': 'Any Medication Prescribed (औषधी दिइएको)',
    };
    final seenMedFoldedKeys = <String>{};
    void addRecordedMedication(String rawName, {String? customDisplay}) {
      final clean = rawName.trim();
      if (clean.isEmpty || !ReportingRepository.isRealMedication(clean)) return;
      final folded = ReportingRepository.foldAccents(clean);
      if (seenMedFoldedKeys.add(folded)) {
        treatmentDefinitions.putIfAbsent('med:${clean.toLowerCase()}', () => customDisplay ?? clean);
      }
    }

    for (final med in _campMedicines) {
      final name = med.labelEn.trim();
      if (name.isNotEmpty) {
        addRecordedMedication(name, customDisplay: med.bilingualLabel);
      }
    }
    if (summary != null) {
      for (final medName in summary.medicationDispensedCounts.keys) {
        addRecordedMedication(medName);
      }
    }
    for (final p in campScopedPatients) {
      final v = _patientVisits[p.patientId];
      final meds = v != null
          ? v.uniqueAllMedications
          : ClinicalConstants.combineUniqueMedications(p.medications, p.customMedication);
      for (final m in meds) {
        addRecordedMedication(m);
      }
    }
    if (_selectedTreatment != 'all' && !treatmentDefinitions.containsKey(_selectedTreatment)) {
      _selectedTreatment = 'all';
    }

    final treatmentCounts = <String, int>{};
    for (final entry in treatmentDefinitions.entries) {
      int count = 0;
      for (final p in campScopedPatients) {
        final v = _patientVisits[p.patientId];
        if (_matchesTreatment(p, v, entry.key)) {
          count++;
        }
      }
      treatmentCounts[entry.key] = count;
    }

    int pessaryFittedCount = 0;
    int surgeryDoneCount = 0;
    for (final p in campScopedPatients) {
      final v = _patientVisits[p.patientId];
      if (_matchesTreatment(p, v, 'pessary')) pessaryFittedCount++;
      if (_matchesTreatment(p, v, 'surgery_done')) surgeryDoneCount++;
    }

    // POP severity stage live patient counts
    final popStageCounts = <String, int>{
      '0': 0,
      '1': 0,
      '2': 0,
      '3': 0,
      '4': 0,
      'significant': 0,
      '3+': 0,
      'unrecorded': 0,
    };
    for (final p in campScopedPatients) {
      final v = _patientVisits[p.patientId];
      final stage = v?.highestPopStage ?? p.highestPopStage;
      if (stage != null) {
        final stageKey = stage.toString();
        if (popStageCounts.containsKey(stageKey)) {
          popStageCounts[stageKey] = (popStageCounts[stageKey] ?? 0) + 1;
        }
        if (stage >= 2) {
          popStageCounts['significant'] = (popStageCounts['significant'] ?? 0) + 1;
        }
        if (stage >= 3) {
          popStageCounts['3+'] = (popStageCounts['3+'] ?? 0) + 1;
        }
      } else {
        popStageCounts['unrecorded'] = (popStageCounts['unrecorded'] ?? 0) + 1;
      }
    }

    // Surgical Referral counts & dynamic custom referral hospitals (Yellow Form Station 5)
    int surgeryReferralCount = 0;
    int surgeryScheerCount = 0;
    int surgeryModelCount = 0;
    int surgeryGovCount = 0;
    int surgeryNoReferralCount = 0;
    int councilLevelCount = 0;
    int fullCheckUpCount = 0;
    int unassignedConsultCount = 0;
    int ageUnder20 = 0;
    int age20to35 = 0;
    int age36to50 = 0;
    int age51to65 = 0;
    int ageOver65 = 0;
    int ageUnspecified = 0;

    final customSurgeryHospitals = <String, String>{};
    final customSurgeryHospitalCounts = <String, int>{};
    void registerCustomSurgeryHospital(String rawName, {String? customDisplay}) {
      final normalized = ClinicalConstants.normalizeSurgicalReferral(rawName);
      if (normalized == null || normalized.isEmpty) return;
      final lower = normalized.toLowerCase();
      // Built-in canonical options are represented by 'scheer', 'model', 'government'
      if (lower.contains('scheer') || lower.contains('model') || lower.contains('gov') || lower.contains('loc')) {
        return;
      }
      final key = 'hosp:$lower';
      customSurgeryHospitals.putIfAbsent(key, () => customDisplay ?? normalized);
    }
    for (final hosp in _campReferralHospitals) {
      if (hosp.labelEn.trim().isNotEmpty) {
        registerCustomSurgeryHospital(hosp.labelEn, customDisplay: hosp.bilingualLabel);
      }
    }
    if (summary != null) {
      for (final hospName in summary.surgicalReferralCounts.keys) {
        registerCustomSurgeryHospital(hospName);
      }
    }

    for (final p in campScopedPatients) {
      final v = _patientVisits[p.patientId];
      final refHosp = ClinicalConstants.normalizeSurgicalReferral(
        v?.surgicalReferral ?? p.surgicalReferral,
      );
      if (refHosp != null && refHosp.isNotEmpty) {
        surgeryReferralCount++;
        final lowerHosp = refHosp.toLowerCase();
        if (lowerHosp.contains('scheer')) {
          surgeryScheerCount++;
        } else if (lowerHosp.contains('model')) {
          surgeryModelCount++;
        } else if (lowerHosp.contains('gov') || lowerHosp.contains('loc')) {
          surgeryGovCount++;
        } else {
          registerCustomSurgeryHospital(refHosp);
          final key = 'hosp:$lowerHosp';
          customSurgeryHospitalCounts[key] = (customSurgeryHospitalCounts[key] ?? 0) + 1;
        }
      } else {
        surgeryNoReferralCount++;
      }

      final tLevel = (v?.treatmentLevel?.trim().isNotEmpty == true)
          ? v!.treatmentLevel!.trim().toLowerCase()
          : (p.treatmentLevel?.trim().toLowerCase() ?? '');
      if (tLevel == 'counseling' || tLevel == 'council_level') {
        councilLevelCount++;
      } else if (tLevel == 'gyno_checkup' || tLevel == 'full_check_up') {
        fullCheckUpCount++;
      } else {
        unassignedConsultCount++;
      }

      if (p.age <= 0) {
        ageUnspecified++;
      } else if (p.age < 20) {
        ageUnder20++;
      } else if (p.age <= 35) {
        age20to35++;
      } else if (p.age <= 50) {
        age36to50++;
      } else if (p.age <= 65) {
        age51to65++;
      } else {
        ageOver65++;
      }
    }
    const builtInSurgeryKeys = {
      'all',
      'any',
      'referral',
      'yes',
      'scheer',
      'model',
      'government',
      'surgery_done',
      'none',
      'no',
    };
    if (!builtInSurgeryKeys.contains(_selectedSurgery) &&
        !customSurgeryHospitals.containsKey(_selectedSurgery)) {
      _selectedSurgery = 'all';
    }

    // Collect dynamic diagnoses from Master Data, visits, and patient fallback (case-insensitively deduplicated)
    final dynamicDiagnosesMap = <String, String>{};
    for (final item in _campDiagnoses) {
      if (item.isActive && item.labelEn.trim().isNotEmpty) {
        final clean = item.labelEn.trim();
        dynamicDiagnosesMap.putIfAbsent(clean.toLowerCase(), () => clean);
      }
    }
    for (final p in campScopedPatients) {
      final v = _patientVisits[p.patientId];
      final diags = v != null ? v.diagnoses : p.diagnoses;
      for (final d in diags) {
        final clean = d.trim();
        if (clean.isNotEmpty) {
          dynamicDiagnosesMap.putIfAbsent(clean.toLowerCase(), () => clean);
        }
      }
    }
    // Only fall back to ClinicalConstants default diagnoses when viewing All Camps and no diagnoses exist
    if (_selectedCampId == 'all' && dynamicDiagnosesMap.isEmpty) {
      for (final d in ClinicalConstants.defaultDiagnoses) {
        final clean = d.trim();
        if (clean.isNotEmpty) {
          dynamicDiagnosesMap.putIfAbsent(clean.toLowerCase(), () => clean);
        }
      }
    }
    final sortedDiagnoses = dynamicDiagnosesMap.values.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    if (_selectedDiagnosis != 'all' && !sortedDiagnoses.contains(_selectedDiagnosis)) {
      _selectedDiagnosis = 'all';
    }

    final diagnosisCounts = <String, int>{};
    for (final diag in sortedDiagnoses) {
      int count = 0;
      for (final p in campScopedPatients) {
        final v = _patientVisits[p.patientId];
        final diags = v != null ? v.diagnoses : p.diagnoses;
        if (diags.any((d) => ReportingRepository.diagnosisMatchesFilter(d, diag))) {
          count++;
        }
      }
      diagnosisCounts[diag] = count;
    }

    // Seed visits from summary if available
    if (summary != null && summary.visits.isNotEmpty) {
      for (final v in summary.visits) {
        if (!_patientVisits.containsKey(v.patientId)) {
          _patientVisits[v.patientId] = v;
        }
        _attemptedVisitPatientIds.add(v.patientId);
      }
    }

    final hasUnfetchedVisits = allPatients.any(
      (p) =>
          !_patientVisits.containsKey(p.patientId) &&
          !_attemptedVisitPatientIds.contains(p.patientId),
    );
    if (hasUnfetchedVisits && !_isLoadingVisits) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _loadVisitsForPatients(allPatients);
      });
    }

    final query = _searchController.text.trim().toLowerCase();
    final filteredPatients = allPatients.where((p) {
      // 1. Camp filter
      if (_selectedCampId != 'all' && p.campId != _selectedCampId) return false;

      // 2. Query search
      if (query.isNotEmpty) {
        final matchesName = p.fullName.toLowerCase().contains(query);
        final matchesId = p.patientId.toLowerCase().contains(query);
        final matchesMobile = p.mobile.contains(query);
        final matchesWard = p.ward.contains(query);
        final matchesPalika = p.municipality.toLowerCase().contains(query);
        final matchesDistrict = p.district.toLowerCase().contains(query);
        final matchesCampCode = p.campCode.toLowerCase().contains(query);
        if (!matchesName && !matchesId && !matchesMobile && !matchesWard && !matchesPalika && !matchesDistrict && !matchesCampCode) {
          return false;
        }
      }

      final visit = _patientVisits[p.patientId];

      // 3. POP Stage filter
      if (_selectedPopStage != 'all') {
        final popStage = visit?.highestPopStage ?? p.highestPopStage;
        if (_selectedPopStage == 'unrecorded') {
          if (popStage != null) return false;
        } else {
          if (popStage == null) return false;
          if (_selectedPopStage == 'significant' || _selectedPopStage == '2+') {
            if (popStage < 2) return false;
          } else if (_selectedPopStage == '3+') {
            if (popStage < 3) return false;
          } else {
            final targetStage = int.tryParse(_selectedPopStage);
            if (targetStage != null && popStage != targetStage) return false;
          }
        }
      }

      // 4. Visit Reason filter
      if (_selectedVisitReason != 'all') {
        if (!_matchesVisitReason(p, _selectedVisitReason)) return false;
      }

      // 4b. Chief Clinical Complaint filter
      if (_selectedComplaint != 'all') {
        if (!_matchesComplaint(p, visit, _selectedComplaint)) return false;
      }

      // 5. Surgical Referral filter (Yellow Form Station 5 — normalized to reject 'None'/'N/A')
      if (_selectedSurgery != 'all') {
        final normalizedRef = ClinicalConstants.normalizeSurgicalReferral(
          visit?.surgicalReferral ?? p.surgicalReferral,
        );
        if (_selectedSurgery == 'any' || _selectedSurgery == 'referral' || _selectedSurgery == 'yes') {
          if (normalizedRef == null || normalizedRef.isEmpty) return false;
        } else if (_selectedSurgery == 'scheer') {
          if (!ReportingRepository.surgicalReferralMatchesFilter(normalizedRef, 'Scheer Memorial')) return false;
        } else if (_selectedSurgery == 'model') {
          if (!ReportingRepository.surgicalReferralMatchesFilter(normalizedRef, 'Model Hospital')) return false;
        } else if (_selectedSurgery == 'government') {
          if (!ReportingRepository.surgicalReferralMatchesFilter(normalizedRef, 'loc government')) return false;
        } else if (_selectedSurgery == 'surgery_done') {
          if (!_matchesTreatment(p, visit, 'surgery_done')) return false;
        } else if (_selectedSurgery == 'none' || _selectedSurgery == 'no') {
          if (normalizedRef != null && normalizedRef.isNotEmpty) return false;
        } else {
          final targetHosp = _selectedSurgery.startsWith('hosp:')
              ? _selectedSurgery.substring(5).trim()
              : _selectedSurgery.trim();
          if (!ReportingRepository.surgicalReferralMatchesFilter(normalizedRef, targetHosp)) return false;
        }
      }

      // 6. Age bracket filter (guard blank/unrecorded OCR age <= 0 out of '<20')
      if (_selectedAgeBracket == 'unspecified' && p.age > 0) return false;
      if (_selectedAgeBracket == '<20' && (p.age <= 0 || p.age >= 20)) return false;
      if (_selectedAgeBracket == '20-35' && (p.age < 20 || p.age > 35)) return false;
      if (_selectedAgeBracket == '36-50' && (p.age < 36 || p.age > 50)) return false;
      if (_selectedAgeBracket == '51-65' && (p.age < 51 || p.age > 65)) return false;
      if (_selectedAgeBracket == '>65' && p.age <= 65) return false;

      // 7. Clinical Intake status filter
      if (_selectedIntakeStatus == 'completed') {
        if (!p.hasClinicalVisit && visit == null) return false;
      } else if (_selectedIntakeStatus == 'pending') {
        if (p.hasClinicalVisit || visit != null) return false;
      } else if (_selectedIntakeStatus == 'followup') {
        if (!p.isFollowUp && !(visit?.isFollowUp ?? false)) return false;
      }

      // 8. High BP filter
      if (_highBpOnly) {
        if (visit == null) return false;
        final sys = visit.systolicBp ?? 0;
        final dia = visit.diastolicBp ?? 0;
        if (sys < 140 && dia < 90) return false;
      }

      // 9. Doctor filter
      if (_selectedDoctor != 'all') {
        if (!_matchesDoctor(p, visit, _selectedDoctor, campState)) return false;
      }

      // 9b. Nurse filter (visit-based accountability)
      if (_selectedNurse != 'all') {
        if (!_matchesNurse(p, visit, _selectedNurse)) return false;
      }

      // 10. Dynamic Diagnosis filter (canonical word-boundary + acronym synonyms + PatientModel fallback)
      if (_selectedDiagnosis != 'all') {
        final visitDiags = visit != null ? visit.diagnoses : p.diagnoses;
        final matchesDiag = visitDiags.any(
          (d) => ReportingRepository.diagnosisMatchesFilter(d, _selectedDiagnosis),
        );
        if (!matchesDiag) return false;
      }

      // 11. Medication filter
      if (_selectedTreatment != 'all') {
        if (!_matchesTreatment(p, visit, _selectedTreatment)) return false;
      }

      // 11b. Pessary Fitted quick chip filter
      if (_pessaryOnly) {
        if (!_matchesTreatment(p, visit, 'pessary')) return false;
      }

      // 12. Consultation filter (परामर्श)
      if (_selectedTreatmentLevel != 'all') {
        final currentTLevel = (visit?.treatmentLevel?.trim().isNotEmpty == true)
            ? visit!.treatmentLevel!.trim().toLowerCase()
            : (p.treatmentLevel?.trim().toLowerCase() ?? '');
        if ((_selectedTreatmentLevel == 'counseling' || _selectedTreatmentLevel == 'council_level') &&
            !(currentTLevel == 'counseling' || currentTLevel == 'council_level')) {
          return false;
        }
        if ((_selectedTreatmentLevel == 'gyno_checkup' || _selectedTreatmentLevel == 'full_check_up') &&
            !(currentTLevel == 'gyno_checkup' || currentTLevel == 'full_check_up')) {
          return false;
        }
        if (_selectedTreatmentLevel == 'none' && currentTLevel.isNotEmpty) return false;
      }

      return true;
    }).toList();

    // Determine current camp display name
    String campDisplayName = 'All Camps (Cross-Camp Intelligence)';
    if (_selectedCampId != 'all') {
      try {
        final c = campState.camps.firstWhere((x) => x.id == _selectedCampId);
        campDisplayName = '${c.campCode} - ${c.name}';
      } catch (_) {
        campDisplayName = 'Selected Camp';
      }
    }

    return RefreshIndicator(
      color: AppTheme.brandPurple,
      onRefresh: () async {
        final deviceId = ref.read(deviceSecurityProvider).device?.deviceId ?? 'dev-local';
        final userId = user?.id ?? 'usr-sync';
        try {
          await ref.read(syncStateProvider.notifier).syncNow(
                deviceId: deviceId,
                userId: userId,
              );
        } catch (_) {}
        try {
          await ref.read(campStateProvider.notifier).loadCamps(silent: true);
          await ref.read(masterLookupProvider.notifier).loadAll(silent: true);
        } catch (_) {}
        await _fetchDataForCamp(_selectedCampId);
      },
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 20.0),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1200),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // 1. EXECUTIVE COMMAND HEADER
                _buildExecutiveCommandHeader(
                  user: user,
                  campState: campState,
                  visibleCamps: visibleCamps,
                  currentCampName: campDisplayName,
                  deviceState: deviceState,
                  filteredPatients: filteredPatients,
                ),

              const SizedBox(height: 18),

              LayoutBuilder(
                builder: (context, constraints) {
                  final isDesktop = constraints.maxWidth >= 960;

                  final mainContent = Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // REAL-TIME KPI METRICS (4 TELEMETRY CARDS)
                      _buildKpiMetricsRow(
                        summary: summary,
                        allPatients: allPatients,
                        filteredPatients: filteredPatients,
                      ),

                      const SizedBox(height: 18),

                      // VIEW MODE TABS NAVIGATION
                      _buildViewModeTabs(filteredCount: filteredPatients.length),

                      const SizedBox(height: 16),

                      // 1. PATIENT REGISTRY AT THE TOP OF CONTENT!
                      if (_activeTab == 'overview' || _activeTab == 'patients') ...[
                        _buildCampWisePatientRegistry(
                          filteredPatients: filteredPatients,
                          allPatientsCount: allPatients.length,
                          campState: campState,
                          currentPage: _registryPage,
                          onPageChanged: (p) => setState(() => _registryPage = p),
                        ),
                        const SizedBox(height: 18),
                      ],

                      // 2. EPIDEMIOLOGICAL CHARTS
                      if (_activeTab == 'overview' || _activeTab == 'charts') ...[
                        // POP-Q Staging Spectrum Bar Chart
                        _buildPopStagingBarChart(summary, filteredPatients),
                        const SizedBox(height: 18),

                        // Reason for Visit Distribution Chart
                        _buildVisitReasonsChart(filteredPatients, visitReasonDefinitions),
                        const SizedBox(height: 18),

                        // Chief Clinical Complaints Distribution Chart
                        _buildChiefComplaintsChart(filteredPatients, complaintDefinitions),
                        const SizedBox(height: 18),

                        // Demographic Age Cohort Chart
                        _buildAgeDistributionChart(summary, filteredPatients),
                        const SizedBox(height: 18),

                        // Clinical Interventions & Modalities Chart
                        _buildTreatmentModalityChart(summary, filteredPatients),
                        const SizedBox(height: 18),
                      ],

                      // 3. CROSS-CAMP COMPARISON
                      if (_activeTab == 'overview' || _activeTab == 'camps') ...[
                        // Cross-Camp Comparison Chart
                        _buildCampWiseComparisonChart(visibleCamps, allPatients),
                        const SizedBox(height: 18),
                      ],
                    ],
                  );

                  if (isDesktop) {
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Left Sidebar (320px) with Dropdowns, Toggles, and Export Actions
                        SizedBox(
                          width: 320,
                          child: _buildAnalyticsFilterBar(
                            isSidebar: true,
                            campState: campState,
                            totalPatients: allPatients.length,
                            filteredCount: filteredPatients.length,
                            filteredPatients: filteredPatients,
                            campScopedPatientsCount: campScopedPatients.length,
                            allDoctors: sortedDoctors,
                            doctorCounts: doctorCounts,
                            allNurses: sortedNurses,
                            nurseCounts: nurseCounts,
                            allDiagnoses: sortedDiagnoses,
                            diagnosisCounts: diagnosisCounts,
                            visitReasonDefinitions: visitReasonDefinitions,
                            visitReasonCounts: visitReasonCounts,
                            complaintDefinitions: complaintDefinitions,
                            complaintCounts: complaintCounts,
                            treatmentDefinitions: treatmentDefinitions,
                            treatmentCounts: treatmentCounts,
                            popStageCounts: popStageCounts,
                            surgeryReferralCount: surgeryReferralCount,
                            surgeryScheerCount: surgeryScheerCount,
                            surgeryModelCount: surgeryModelCount,
                            surgeryGovCount: surgeryGovCount,
                            surgeryDoneCount: surgeryDoneCount,
                            surgeryNoReferralCount: surgeryNoReferralCount,
                            pessaryFittedCount: pessaryFittedCount,
                            customSurgeryHospitals: customSurgeryHospitals,
                            customSurgeryHospitalCounts: customSurgeryHospitalCounts,
                            ageUnder20Count: ageUnder20,
                            age20To35Count: age20to35,
                            age36To50Count: age36to50,
                            age51To65Count: age51to65,
                            ageOver65Count: ageOver65,
                            ageUnspecifiedCount: ageUnspecified,
                            councilLevelCount: councilLevelCount,
                            fullCheckUpCount: fullCheckUpCount,
                            unassignedConsultCount: unassignedConsultCount,
                            user: user,
                            deviceState: deviceState,
                          ),
                        ),
                        const SizedBox(width: 18),
                        // Right Main Content
                        Expanded(child: mainContent),
                      ],
                    );
                  } else {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _buildAnalyticsFilterBar(
                          isSidebar: false,
                          campState: campState,
                          totalPatients: allPatients.length,
                          filteredCount: filteredPatients.length,
                          filteredPatients: filteredPatients,
                          campScopedPatientsCount: campScopedPatients.length,
                          allDoctors: sortedDoctors,
                          doctorCounts: doctorCounts,
                          allNurses: sortedNurses,
                          nurseCounts: nurseCounts,
                          allDiagnoses: sortedDiagnoses,
                          diagnosisCounts: diagnosisCounts,
                          visitReasonDefinitions: visitReasonDefinitions,
                          visitReasonCounts: visitReasonCounts,
                          complaintDefinitions: complaintDefinitions,
                          complaintCounts: complaintCounts,
                          treatmentDefinitions: treatmentDefinitions,
                          treatmentCounts: treatmentCounts,
                          popStageCounts: popStageCounts,
                          surgeryReferralCount: surgeryReferralCount,
                          surgeryScheerCount: surgeryScheerCount,
                          surgeryModelCount: surgeryModelCount,
                          surgeryGovCount: surgeryGovCount,
                          surgeryDoneCount: surgeryDoneCount,
                          surgeryNoReferralCount: surgeryNoReferralCount,
                          pessaryFittedCount: pessaryFittedCount,
                          customSurgeryHospitals: customSurgeryHospitals,
                          customSurgeryHospitalCounts: customSurgeryHospitalCounts,
                          ageUnder20Count: ageUnder20,
                          age20To35Count: age20to35,
                          age36To50Count: age36to50,
                          age51To65Count: age51to65,
                          ageOver65Count: ageOver65,
                          ageUnspecifiedCount: ageUnspecified,
                          councilLevelCount: councilLevelCount,
                          fullCheckUpCount: fullCheckUpCount,
                          unassignedConsultCount: unassignedConsultCount,
                          user: user,
                          deviceState: deviceState,
                        ),
                        const SizedBox(height: 18),
                        mainContent,
                      ],
                    );
                  }
                },
              ),
            ],
          ),
        ),
      ),
    ),
  );
  }

  // ==========================================
  // COMPONENT 1: EXECUTIVE COMMAND HEADER
  // ==========================================
  Widget _buildExecutiveCommandHeader({
    required UserModel? user,
    required CampState campState,
    required List<CampModel> visibleCamps,
    required String currentCampName,
    required DeviceSecurityState deviceState,
    required List<PatientModel> filteredPatients,
  }) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xFFE2E8F0), width: 1.2),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF0F172A).withValues(alpha: 0.04),
              blurRadius: 16,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Top Accent Gradient Bar
            Container(
              height: 4,
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  colors: [Color(0xFF30026E), Color(0xFF81005D), Color(0xFFBE185D)],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(22),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Top Eyebrow Row: Workstation Tag & Role
                  Wrap(
                    spacing: 10,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3.5),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF5F3FF),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: const Color(0xFFE9D5FF)),
                        ),
                        child: const FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.analytics_rounded, color: AppTheme.brandPurple, size: 13),
                              SizedBox(width: 5),
                              Text(
                                'CLINICAL DATA ANALYST WORKSTATION',
                                style: TextStyle(
                                  color: AppTheme.brandPurple,
                                  fontSize: 10,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 0.6,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      Builder(
                        builder: (context) {
                          final orgName = ref.watch(effectiveOrganizationProvider);
                          return Text(
                            '•  $orgName  •  Cross-Camp Intelligence',
                            style: const TextStyle(
                              color: Color(0xFF64748B),
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                            ),
                            overflow: TextOverflow.ellipsis,
                          );
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  // Main Title & Camp Selector Row
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final isNarrow = constraints.maxWidth < 750;
                      final titleSection = Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Cross-Camp Epidemiology & Visual Analytics',
                            style: TextStyle(
                              fontSize: 21,
                              fontWeight: FontWeight.w900,
                              color: Color(0xFF0F172A),
                              letterSpacing: -0.4,
                            ),
                          ),
                          const SizedBox(height: 4),
                          const Text(
                            'Multi-station POP-Q triage, epidemiological cohort breakdowns, and verified clinical dossiers.',
                            style: TextStyle(
                              fontSize: 12.5,
                              color: Color(0xFF64748B),
                              height: 1.4,
                            ),
                          ),
                        ],
                      );

                      final campDropdown = Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: const Color(0xFFCBD5E1), width: 1.2),
                        ),
                        child: DropdownButtonHideUnderline(
                          child: DropdownButton<String>(
                            isExpanded: true,
                            dropdownColor: Colors.white,
                            value: (visibleCamps.any((c) => c.id == _selectedCampId) || _selectedCampId == 'all')
                                ? _selectedCampId
                                : (visibleCamps.isNotEmpty ? visibleCamps.first.id : 'all'),
                            icon: const Icon(Icons.arrow_drop_down, color: Color(0xFF475569)),
                            items: [
                              DropdownMenuItem<String>(
                                value: 'all',
                                child: Row(
                                  children: [
                                    const Icon(Icons.public_rounded, color: AppTheme.brandPurple, size: 16),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        (user?.role == UserRole.superAdmin || (user?.isSuperAdmin ?? false))
                                            ? 'All Camps (Cross-Camp Intelligence)'
                                            : 'All Assigned Camps (${visibleCamps.length})',
                                        style: const TextStyle(color: Color(0xFF0F172A), fontSize: 13, fontWeight: FontWeight.bold),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              ...visibleCamps.map((c) => DropdownMenuItem<String>(
                                    value: c.id,
                                    child: Row(
                                      children: [
                                        const Icon(Icons.location_on_outlined, color: Color(0xFF64748B), size: 16),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            '${c.campCode} - ${c.name}',
                                            style: const TextStyle(color: Color(0xFF1E293B), fontSize: 13, fontWeight: FontWeight.w600),
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                      ],
                                    ),
                                  )),
                            ],
                            onChanged: _onCampChanged,
                          ),
                        ),
                      );

                      if (isNarrow) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            titleSection,
                            const SizedBox(height: 14),
                            campDropdown,
                          ],
                        );
                      }

                      return Row(
                        children: [
                          Expanded(child: titleSection),
                          const SizedBox(width: 20),
                          SizedBox(width: 320, child: campDropdown),
                        ],
                      );
                    },
                  ),

                  const SizedBox(height: 18),
                  const Divider(color: Color(0xFFF1F5F9), height: 1, thickness: 1),
                  const SizedBox(height: 14),

                  // Actions Row
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    children: [
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppTheme.brandPurple,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                          elevation: 0,
                        ),
                        icon: const Icon(Icons.picture_as_pdf_rounded, size: 16),
                        label: const Text('Aggregate Camp Report (पिडिएफ)', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                        onPressed: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => CampReportView(
                                initialCampId: _selectedCampId == 'all' ? null : _selectedCampId,
                              ),
                            ),
                          );
                        },
                      ),
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF059669),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                          elevation: 0,
                        ),
                        icon: _isExportingExcel
                            ? const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                              )
                            : const Icon(Icons.table_view_rounded, size: 16),
                        label: Text(
                          _isExportingExcel ? 'Exporting...' : 'Export Excel (एक्सेल)',
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                        ),
                        onPressed: _isExportingExcel
                            ? null
                            : () => _exportExcel(
                                  user,
                                  deviceState.device?.deviceId ?? 'dev-field',
                                  filteredPatients: filteredPatients,
                                ),
                      ),
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFF334155),
                          backgroundColor: const Color(0xFFF8FAFC),
                          side: const BorderSide(color: Color(0xFFCBD5E1), width: 1.2),
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                        ),
                        icon: const Icon(Icons.history_edu_rounded, size: 16, color: AppTheme.brandPurple),
                        label: const Text('Audit Trail', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                        onPressed: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(builder: (_) => const AuditTrailView()),
                          );
                        },
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ==========================================
  // COMPONENT 2: REAL-TIME KPI METRICS
  // ==========================================
  Widget _buildKpiMetricsRow({
    required CampReportSummaryModel? summary,
    required List<PatientModel> allPatients,
    required List<PatientModel> filteredPatients,
  }) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= 720;
        final isFiltered = filteredPatients.length < allPatients.length;
        final cohortPatients = isFiltered ? filteredPatients : allPatients;

        final totalReg = isFiltered ? filteredPatients.length : allPatients.length;
        final cohortExams = cohortPatients.where((p) => p.hasClinicalVisit || _patientVisits.containsKey(p.patientId)).length;
        final totalExam = allPatients.where((p) => p.hasClinicalVisit || _patientVisits.containsKey(p.patientId)).length;

        final stagedPopCount = cohortPatients.where((p) {
          final v = _patientVisits[p.patientId];
          return (v?.highestPopStage ?? p.highestPopStage) != null;
        }).length;
        final popSignificant = cohortPatients.where((p) {
          final v = _patientVisits[p.patientId];
          final stage = v?.highestPopStage ?? p.highestPopStage;
          return stage != null && stage >= 2;
        }).length;
        final popPct = stagedPopCount > 0 ? (popSignificant / stagedPopCount * 100).toStringAsFixed(1) : '0.0';

        final referrals = cohortPatients.where((p) {
          final v = _patientVisits[p.patientId];
          return ClinicalConstants.normalizeSurgicalReferral(
                v?.surgicalReferral ?? p.surgicalReferral,
              ) !=
              null;
        }).length;

        final pessaries = cohortPatients.where((p) {
          final v = _patientVisits[p.patientId];
          final pType = v != null ? v.pessaryType : p.pessaryType;
          final pSize = v != null ? v.pessarySize : p.pessarySize;
          return (pType != null && pType.trim().isNotEmpty) ||
              (pSize != null && pSize.trim().isNotEmpty);
        }).length;

        final prescriptions = cohortPatients.where((p) {
          final v = _patientVisits[p.patientId];
          final meds = v != null
              ? v.uniqueAllMedications
              : ClinicalConstants.combineUniqueMedications(p.medications, p.customMedication);
          return meds.any(ReportingRepository.isRealMedication);
        }).length;

        final cards = [
          _buildTelemetryCard(
            title: isFiltered ? 'Filtered Cohort' : 'Registered Cohort',
            value: '$totalReg',
            subtitle: isFiltered
                ? 'Exams: $cohortExams • of ${allPatients.length} Total'
                : 'Exams Completed: $totalExam',
            icon: Icons.people_alt_rounded,
            color: AppTheme.brandPurple,
          ),
          _buildTelemetryCard(
            title: 'POP Grade II-IV',
            value: '$popPct%',
            subtitle: '$popSignificant High-Grade Prolapse',
            icon: Icons.healing_rounded,
            color: const Color(0xFFF59E0B),
          ),
          _buildTelemetryCard(
            title: 'Surgical Candidates',
            value: '$referrals',
            subtitle: 'Hospital Referrals',
            icon: Icons.local_hospital_rounded,
            color: const Color(0xFFF43F5E),
          ),
          _buildTelemetryCard(
            title: 'Prescriptions',
            value: '$prescriptions',
            subtitle: 'Pessaries Fitted: $pessaries',
            icon: Icons.medication_rounded,
            color: const Color(0xFF3B82F6),
          ),
        ];

        if (isWide) {
          return Row(
            children: cards
                .map((c) => Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: c,
                      ),
                    ))
                .toList(),
          );
        }

        return GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
          childAspectRatio: constraints.maxWidth < 420 ? 1.3 : 1.6,
          children: cards,
        );
      },
    );
  }

  // ==========================================
  // COMPONENT 3: MULTI-DIMENSIONAL FILTER BAR
  // ==========================================
  Widget _buildAnalyticsFilterBar({
    required bool isSidebar,
    required CampState campState,
    required int totalPatients,
    required int filteredCount,
    required List<PatientModel> filteredPatients,
    required int campScopedPatientsCount,
    required List<String> allDoctors,
    required Map<String, int> doctorCounts,
    required List<String> allNurses,
    required Map<String, int> nurseCounts,
    required List<String> allDiagnoses,
    required Map<String, int> diagnosisCounts,
    required Map<String, String> visitReasonDefinitions,
    required Map<String, int> visitReasonCounts,
    required Map<String, String> complaintDefinitions,
    required Map<String, int> complaintCounts,
    required Map<String, String> treatmentDefinitions,
    required Map<String, int> treatmentCounts,
    required Map<String, int> popStageCounts,
    required int surgeryReferralCount,
    required int surgeryScheerCount,
    required int surgeryModelCount,
    required int surgeryGovCount,
    required int surgeryDoneCount,
    required int surgeryNoReferralCount,
    required int pessaryFittedCount,
    required Map<String, String> customSurgeryHospitals,
    required Map<String, int> customSurgeryHospitalCounts,
    required int ageUnder20Count,
    required int age20To35Count,
    required int age36To50Count,
    required int age51To65Count,
    required int ageOver65Count,
    required int ageUnspecifiedCount,
    required int councilLevelCount,
    required int fullCheckUpCount,
    required int unassignedConsultCount,
    required UserModel? user,
    required DeviceSecurityState deviceState,
  }) {
    InputDecoration filterInputDecoration({
      required String labelText,
      required IconData prefixIcon,
    }) {
      return InputDecoration(
        labelText: labelText,
        labelStyle: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: Color(0xFF475569)),
        prefixIcon: Icon(prefixIcon, size: 18, color: AppTheme.brandPurple),
        filled: true,
        fillColor: const Color(0xFFF8FAFC),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
        ),
        focusedBorder: const OutlineInputBorder(
          borderRadius: BorderRadius.all(Radius.circular(10)),
          borderSide: BorderSide(color: AppTheme.brandPurple, width: 1.5),
        ),
        contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        isDense: true,
      );
    }

    Widget buildOptionRow(String label, int count, {bool isBold = false}) {
      return Text(
        label,
        style: TextStyle(
          fontSize: 12.5,
          fontWeight: isBold ? FontWeight.bold : FontWeight.w500,
          color: const Color(0xFF1E293B),
        ),
        overflow: TextOverflow.ellipsis,
      );
    }

    final popDropdown = DropdownButtonFormField<String>(
      key: ValueKey('pop_stage_filter_$_selectedPopStage'),
      initialValue: _selectedPopStage,
      isExpanded: true,
      decoration: filterInputDecoration(
        labelText: 'POP Severity',
        prefixIcon: Icons.bubble_chart_rounded,
      ),
      items: [
        DropdownMenuItem(
          value: 'all',
          child: buildOptionRow('All POP Stages (Highest)', campScopedPatientsCount, isBold: true),
        ),
        DropdownMenuItem(
          value: '0',
          child: buildOptionRow('Stage 0 (Normal)', popStageCounts['0'] ?? 0),
        ),
        DropdownMenuItem(
          value: '1',
          child: buildOptionRow('Stage I (Mild)', popStageCounts['1'] ?? 0),
        ),
        DropdownMenuItem(
          value: '2',
          child: buildOptionRow('Stage II (Moderate)', popStageCounts['2'] ?? 0),
        ),
        DropdownMenuItem(
          value: '3',
          child: buildOptionRow('Stage III (Severe)', popStageCounts['3'] ?? 0),
        ),
        DropdownMenuItem(
          value: '4',
          child: buildOptionRow('Stage IV (Procidentia)', popStageCounts['4'] ?? 0),
        ),
        DropdownMenuItem(
          value: 'significant',
          child: buildOptionRow('Stages II-IV (Significant)', popStageCounts['significant'] ?? 0, isBold: true),
        ),
        DropdownMenuItem(
          value: '3+',
          child: buildOptionRow('Stages III-IV (Severe)', popStageCounts['3+'] ?? 0),
        ),
        DropdownMenuItem(
          value: 'unrecorded',
          child: buildOptionRow('Not Recorded / Blank POP', popStageCounts['unrecorded'] ?? 0),
        ),
      ],
      onChanged: (v) {
        setState(() {
          _selectedPopStage = v ?? 'all';
          _registryPage = 0;
          if (_activeTab == 'charts' || _activeTab == 'camps') _activeTab = 'overview';
        });
        _fetchDataForCamp(_selectedCampId);
      },
    );

    final visitReasonDropdown = DropdownButtonFormField<String>(
      key: ValueKey('visit_reason_filter_$_selectedVisitReason'),
      initialValue: _selectedVisitReason,
      isExpanded: true,
      decoration: filterInputDecoration(
        labelText: 'Reason for Visit (आगमन कारण)',
        prefixIcon: Icons.how_to_reg_rounded,
      ),
      items: [
        DropdownMenuItem(
          value: 'all',
          child: buildOptionRow(
            visitReasonDefinitions.isEmpty && _selectedCampId != 'all'
                ? 'No Visit Reasons Configured for Camp'
                : 'All Visit Reasons',
            campScopedPatientsCount,
            isBold: true,
          ),
        ),
        ...visitReasonDefinitions.entries.map((entry) => DropdownMenuItem(
              value: entry.key,
              child: buildOptionRow(entry.value, visitReasonCounts[entry.key] ?? 0),
            )),
      ],
      onChanged: (v) {
        setState(() {
          _selectedVisitReason = v ?? 'all';
          _registryPage = 0;
          if (_activeTab == 'charts' || _activeTab == 'camps') _activeTab = 'overview';
        });
        _fetchDataForCamp(_selectedCampId);
      },
    );

    final complaintDropdown = DropdownButtonFormField<String>(
      key: ValueKey('complaint_filter_$_selectedComplaint'),
      initialValue: _selectedComplaint,
      isExpanded: true,
      decoration: filterInputDecoration(
        labelText: 'Chief Clinical Complaint (मुख्य समस्या)',
        prefixIcon: Icons.healing_rounded,
      ),
      items: [
        DropdownMenuItem(
          value: 'all',
          child: buildOptionRow(
            complaintDefinitions.isEmpty && _selectedCampId != 'all'
                ? 'No Chief Complaints Configured for Camp'
                : 'All Chief Complaints',
            campScopedPatientsCount,
            isBold: true,
          ),
        ),
        ...complaintDefinitions.entries.map((entry) => DropdownMenuItem(
              value: entry.key,
              child: buildOptionRow(entry.value, complaintCounts[entry.key] ?? 0),
            )),
      ],
      onChanged: (v) {
        setState(() {
          _selectedComplaint = v ?? 'all';
          _registryPage = 0;
          if (_activeTab == 'charts' || _activeTab == 'camps') _activeTab = 'overview';
        });
        _fetchDataForCamp(_selectedCampId);
      },
    );

    final surgeryDropdown = DropdownButtonFormField<String>(
      key: ValueKey('surgery_filter_$_selectedSurgery'),
      initialValue: _selectedSurgery,
      isExpanded: true,
      decoration: filterInputDecoration(
        labelText: 'Surgical Referral (शल्यक्रिया सिफारिस)',
        prefixIcon: Icons.local_hospital_rounded,
      ),
      items: [
        DropdownMenuItem(
          value: 'all',
          child: buildOptionRow('All / Any (सबै)', campScopedPatientsCount, isBold: true),
        ),
        DropdownMenuItem(
          value: 'any',
          child: buildOptionRow('Referred for Surgery (सिफारिस)', surgeryReferralCount),
        ),
        DropdownMenuItem(
          value: 'scheer',
          child: buildOptionRow('Scheer Memorial', surgeryScheerCount),
        ),
        DropdownMenuItem(
          value: 'model',
          child: buildOptionRow('Model Hospital', surgeryModelCount),
        ),
        DropdownMenuItem(
          value: 'government',
          child: buildOptionRow('Local Government', surgeryGovCount),
        ),
        ...customSurgeryHospitals.entries.map((entry) => DropdownMenuItem(
              value: entry.key,
              child: buildOptionRow(entry.value, customSurgeryHospitalCounts[entry.key] ?? 0),
            )),
        if (surgeryDoneCount > 0 || _selectedSurgery == 'surgery_done')
          DropdownMenuItem(
            value: 'surgery_done',
            child: buildOptionRow('Surgery History / Done (शल्यक्रिया भएको)', surgeryDoneCount),
          ),
        DropdownMenuItem(
          value: 'none',
          child: buildOptionRow('No Referral (सिफारिस नभएको)', surgeryNoReferralCount),
        ),
      ],
      onChanged: (v) {
        setState(() {
          _selectedSurgery = v ?? 'all';
          _registryPage = 0;
          if (_activeTab == 'charts' || _activeTab == 'camps') _activeTab = 'overview';
        });
        _fetchDataForCamp(_selectedCampId);
      },
    );

    final ageDropdown = DropdownButtonFormField<String>(
      key: ValueKey('age_filter_$_selectedAgeBracket'),
      initialValue: _selectedAgeBracket,
      isExpanded: true,
      decoration: filterInputDecoration(
        labelText: 'Age Cohort',
        prefixIcon: Icons.groups_rounded,
      ),
      items: [
        DropdownMenuItem(
          value: 'all',
          child: buildOptionRow('All Age Cohorts', campScopedPatientsCount, isBold: true),
        ),
        DropdownMenuItem(
          value: '<20',
          child: buildOptionRow('< 20 Years', ageUnder20Count),
        ),
        DropdownMenuItem(
          value: '20-35',
          child: buildOptionRow('20 - 35 Years', age20To35Count),
        ),
        DropdownMenuItem(
          value: '36-50',
          child: buildOptionRow('36 - 50 Years', age36To50Count),
        ),
        DropdownMenuItem(
          value: '51-65',
          child: buildOptionRow('51 - 65 Years', age51To65Count),
        ),
        DropdownMenuItem(
          value: '>65',
          child: buildOptionRow('> 65 Years', ageOver65Count),
        ),
        DropdownMenuItem(
          value: 'unspecified',
          child: buildOptionRow('Unspecified / Blank Age', ageUnspecifiedCount),
        ),
      ],
      onChanged: (v) => setState(() {
        _selectedAgeBracket = v ?? 'all';
        _registryPage = 0;
        if (_activeTab == 'charts' || _activeTab == 'camps') _activeTab = 'overview';
      }),
    );

    final diagnosisDropdown = DropdownButtonFormField<String>(
      key: ValueKey('diag_filter_$_selectedDiagnosis'),
      initialValue: _selectedDiagnosis,
      isExpanded: true,
      decoration: filterInputDecoration(
        labelText: 'Clinical Diagnosis (निदान)',
        prefixIcon: Icons.assignment_turned_in_rounded,
      ),
      items: [
        DropdownMenuItem(
          value: 'all',
          child: buildOptionRow(
            allDiagnoses.isEmpty && _selectedCampId != 'all'
                ? 'No Diagnoses Configured for Camp'
                : 'All Diagnoses',
            campScopedPatientsCount,
            isBold: true,
          ),
        ),
        ...allDiagnoses.map((d) => DropdownMenuItem(
              value: d,
              child: buildOptionRow(
                d.isNotEmpty ? '${d[0].toUpperCase()}${d.substring(1)}' : d,
                diagnosisCounts[d] ?? 0,
              ),
            )),
      ],
      onChanged: (v) {
        setState(() {
          _selectedDiagnosis = v ?? 'all';
          _registryPage = 0;
          if (_activeTab == 'charts' || _activeTab == 'camps') _activeTab = 'overview';
        });
        _fetchDataForCamp(_selectedCampId);
      },
    );

    final treatmentDropdown = DropdownButtonFormField<String>(
      key: ValueKey('treat_filter_$_selectedTreatment'),
      initialValue: _selectedTreatment,
      isExpanded: true,
      decoration: filterInputDecoration(
        labelText: 'Medication (औषधी)',
        prefixIcon: Icons.medication_liquid_rounded,
      ),
      items: [
        DropdownMenuItem(
          value: 'all',
          child: buildOptionRow('All Medications (सबै औषधी)', campScopedPatientsCount, isBold: true),
        ),
        ...treatmentDefinitions.entries.map((entry) => DropdownMenuItem(
              value: entry.key,
              child: buildOptionRow(entry.value, treatmentCounts[entry.key] ?? 0),
            )),
      ],
      onChanged: (v) {
        setState(() {
          _selectedTreatment = v ?? 'all';
          _registryPage = 0;
          if (_activeTab == 'charts' || _activeTab == 'camps') _activeTab = 'overview';
        });
        _fetchDataForCamp(_selectedCampId);
      },
    );

    final treatmentLevelDropdown = DropdownButtonFormField<String>(
      key: ValueKey('treatment_level_filter_$_selectedTreatmentLevel'),
      initialValue: (_selectedTreatmentLevel == 'council_level' || _selectedTreatmentLevel == 'counseling')
          ? 'counseling'
          : ((_selectedTreatmentLevel == 'full_check_up' || _selectedTreatmentLevel == 'gyno_checkup')
              ? 'gyno_checkup'
              : ((_selectedTreatmentLevel == 'unassigned' || _selectedTreatmentLevel == 'none')
                  ? 'none'
                  : _selectedTreatmentLevel)),
      isExpanded: true,
      decoration: filterInputDecoration(
        labelText: 'Consultation (परामर्श)',
        prefixIcon: Icons.medical_information_outlined,
      ),
      items: [
        DropdownMenuItem(
          value: 'all',
          child: buildOptionRow('All Consultations (सबै परामर्श)', campScopedPatientsCount, isBold: true),
        ),
        DropdownMenuItem(
          value: 'counseling',
          child: buildOptionRow('Counseling (काउन्सिलिङ)', councilLevelCount),
        ),
        DropdownMenuItem(
          value: 'gyno_checkup',
          child: buildOptionRow('Gynocheckup (गाइनो जाँच)', fullCheckUpCount),
        ),
        DropdownMenuItem(
          value: 'none',
          child: buildOptionRow('Unassigned / Blank (उल्लेख नभएको)', unassignedConsultCount),
        ),
      ],
      onChanged: (v) {
        setState(() {
          _selectedTreatmentLevel = v ?? 'all';
          _registryPage = 0;
          if (_activeTab == 'charts' || _activeTab == 'camps') _activeTab = 'overview';
        });
        _fetchDataForCamp(_selectedCampId);
      },
    );

    final doctorDropdown = allDoctors.isEmpty
        ? const SizedBox.shrink()
        : DropdownButtonFormField<String>(
            key: ValueKey('doctor_filter_$_selectedDoctor'),
            initialValue: _selectedDoctor,
            isExpanded: true,
            decoration: filterInputDecoration(
              labelText: 'Attending Doctor',
              prefixIcon: Icons.person_pin_rounded,
            ),
            items: [
              DropdownMenuItem(
                value: 'all',
                child: buildOptionRow('All Doctors', campScopedPatientsCount, isBold: true),
              ),
              ...allDoctors.map((d) => DropdownMenuItem(
                    value: d,
                    child: buildOptionRow(d, doctorCounts[d] ?? 0),
                  )),
            ],
            onChanged: (v) {
              setState(() {
                _selectedDoctor = v ?? 'all';
                _registryPage = 0;
                if (_activeTab == 'charts' || _activeTab == 'camps') _activeTab = 'overview';
              });
              _fetchDataForCamp(_selectedCampId);
            },
          );

    final nurseDropdown = allNurses.isEmpty
        ? const SizedBox.shrink()
        : DropdownButtonFormField<String>(
            key: ValueKey('nurse_filter_$_selectedNurse'),
            initialValue: _selectedNurse,
            isExpanded: true,
            decoration: filterInputDecoration(
              labelText: 'Attending Nurse',
              prefixIcon: Icons.person_pin_circle_outlined,
            ),
            items: [
              DropdownMenuItem(
                value: 'all',
                child: buildOptionRow('All Nurses', campScopedPatientsCount, isBold: true),
              ),
              ...allNurses.map((n) => DropdownMenuItem(
                    value: n,
                    child: buildOptionRow(n, nurseCounts[n] ?? 0),
                  )),
            ],
            onChanged: (v) {
              setState(() {
                _selectedNurse = v ?? 'all';
                _registryPage = 0;
                if (_activeTab == 'charts' || _activeTab == 'camps') _activeTab = 'overview';
              });
              _fetchDataForCamp(_selectedCampId);
            },
          );

    final togglesWrap = Wrap(
      spacing: 8,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        FilterChip(
          label: Text(
            pessaryFittedCount > 0
                ? 'Pessary Fitted (रिङ पेसरी) ($pessaryFittedCount)'
                : 'Pessary Fitted (रिङ पेसरी)',
            style: const TextStyle(fontSize: 11.5),
          ),
          selected: _pessaryOnly,
          selectedColor: const Color(0xFFF3E8FF),
          checkmarkColor: AppTheme.brandPurple,
          labelStyle: TextStyle(
            color: _pessaryOnly ? AppTheme.brandPurple : const Color(0xFF334155),
            fontWeight: _pessaryOnly ? FontWeight.bold : FontWeight.normal,
          ),
          onSelected: (val) {
            setState(() {
              _pessaryOnly = val;
              _registryPage = 0;
              if (_activeTab == 'charts' || _activeTab == 'camps') _activeTab = 'overview';
            });
            _fetchDataForCamp(_selectedCampId);
          },
        ),
        FilterChip(
          label: const Text('Hypertension Alert (HTN >= 140/90)', style: TextStyle(fontSize: 11.5)),
          selected: _highBpOnly,
          selectedColor: const Color(0xFFFEE2E2),
          checkmarkColor: const Color(0xFFDC2626),
          labelStyle: TextStyle(
            color: _highBpOnly ? const Color(0xFFDC2626) : const Color(0xFF334155),
            fontWeight: _highBpOnly ? FontWeight.bold : FontWeight.normal,
          ),
          onSelected: (val) => setState(() => _highBpOnly = val),
        ),
        FilterChip(
          label: const Text('Clinical Intake Completed', style: TextStyle(fontSize: 11.5)),
          selected: _selectedIntakeStatus == 'completed',
          selectedColor: const Color(0xFFF5F3FF),
          checkmarkColor: AppTheme.brandPurple,
          labelStyle: TextStyle(
            color: _selectedIntakeStatus == 'completed' ? AppTheme.brandPurple : const Color(0xFF334155),
            fontWeight: _selectedIntakeStatus == 'completed' ? FontWeight.bold : FontWeight.normal,
          ),
          onSelected: (val) => setState(() => _selectedIntakeStatus = val ? 'completed' : 'all'),
        ),
        FilterChip(
          label: const Text('Intake Pending', style: TextStyle(fontSize: 11.5)),
          selected: _selectedIntakeStatus == 'pending',
          selectedColor: const Color(0xFFFEF3C7),
          checkmarkColor: const Color(0xFFD97706),
          labelStyle: TextStyle(
            color: _selectedIntakeStatus == 'pending' ? const Color(0xFFD97706) : const Color(0xFF334155),
            fontWeight: _selectedIntakeStatus == 'pending' ? FontWeight.bold : FontWeight.normal,
          ),
          onSelected: (val) => setState(() => _selectedIntakeStatus = val ? 'pending' : 'all'),
        ),
        FilterChip(
          label: const Text('Follow-Up Visits', style: TextStyle(fontSize: 11.5)),
          selected: _selectedIntakeStatus == 'followup',
          selectedColor: const Color(0xFFEDE9FE),
          checkmarkColor: const Color(0xFF7C3AED),
          labelStyle: TextStyle(
            color: _selectedIntakeStatus == 'followup' ? const Color(0xFF7C3AED) : const Color(0xFF334155),
            fontWeight: _selectedIntakeStatus == 'followup' ? FontWeight.bold : FontWeight.normal,
          ),
          onSelected: (val) => setState(() => _selectedIntakeStatus = val ? 'followup' : 'all'),
        ),
      ],
    );

    final resultsBar = Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: const Color(0xFFF1F5F9),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          if (_isLoadingPatients) ...[
            const SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(strokeWidth: 2, color: AppTheme.brandPurple),
            ),
            const SizedBox(width: 8),
          ] else ...[
            const Icon(Icons.info_outline, size: 14, color: Color(0xFF475569)),
            const SizedBox(width: 6),
          ],
          Expanded(
            child: Text(
              _isLoadingPatients
                  ? 'Refreshing cohort data for selected camp...'
                  : 'Displaying $filteredCount of $totalPatients registered cohort records',
              style: const TextStyle(fontSize: 11.5, color: Color(0xFF475569), fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );

    return Card(
      elevation: 1,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: Color(0xFFE2E8F0)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Filter Header & Toggle
            Row(
              children: [
                const Icon(Icons.filter_list_rounded, color: AppTheme.brandPurple, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Wrap(
                    spacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      const Text(
                        'Multi-Dimensional Analytics Filters',
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5, color: Color(0xFF1E293B)),
                      ),
                      if (_activeFilterCount > 0)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(
                            color: AppTheme.brandPurple,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            '$_activeFilterCount Active',
                            style: const TextStyle(color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.bold),
                          ),
                        ),
                    ],
                  ),
                ),
                if (_activeFilterCount > 0)
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      foregroundColor: const Color(0xFFDC2626),
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                      visualDensity: VisualDensity.compact,
                    ),
                    icon: const Icon(Icons.clear_all_rounded, size: 16),
                    label: const Text('Reset All', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                    onPressed: _resetFilters,
                  ),
                if (!isSidebar)
                  IconButton(
                    icon: Icon(_filtersExpanded ? Icons.keyboard_arrow_up : Icons.keyboard_arrow_down, size: 20),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(),
                    onPressed: () => setState(() => _filtersExpanded = !_filtersExpanded),
                    tooltip: _filtersExpanded ? 'Collapse Filters' : 'Expand Filters',
                  ),
              ],
            ),

            // Search Bar
            const SizedBox(height: 8),
            TextField(
              controller: _searchController,
              decoration: InputDecoration(
                hintText: 'Search cohort by Name, ID, Mobile, Ward...',
                prefixIcon: const Icon(Icons.search, size: 18),
                suffixIcon: _searchController.text.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear, size: 16),
                        onPressed: () => setState(() => _searchController.clear()),
                      )
                    : null,
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
              ),
              onChanged: (_) => setState(() {}),
            ),

            if (isSidebar || _filtersExpanded) ...[
              const SizedBox(height: 12),
              if (isSidebar) ...[
                // Vertical Stack in Sidebar
                popDropdown,
                const SizedBox(height: 10),
                visitReasonDropdown,
                const SizedBox(height: 10),
                complaintDropdown,
                const SizedBox(height: 10),
                surgeryDropdown,
                const SizedBox(height: 10),
                ageDropdown,
                const SizedBox(height: 10),
                diagnosisDropdown,
                const SizedBox(height: 10),
                treatmentDropdown,
                const SizedBox(height: 10),
                treatmentLevelDropdown,
                if (allDoctors.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  doctorDropdown,
                ],
                if (allNurses.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  nurseDropdown,
                ],
                const SizedBox(height: 14),
                const Text(
                  'CLINICAL ALERTS & STATUS',
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF64748B), letterSpacing: 0.5),
                ),
                const SizedBox(height: 6),
                togglesWrap,
                const SizedBox(height: 12),
                resultsBar,
                const SizedBox(height: 14),
                const Divider(height: 1, color: Color(0xFFE2E8F0)),
                const SizedBox(height: 12),
                const Text(
                  'REPORTS & DOSSIERS (प्रतिवेदन)',
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF64748B), letterSpacing: 0.5),
                ),
                const SizedBox(height: 8),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.brandPurple,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                  icon: const Icon(Icons.picture_as_pdf_rounded, size: 15),
                  label: const Text('Camp Aggregate PDF', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold)),
                  onPressed: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => CampReportView(
                          initialCampId: _selectedCampId == 'all' ? null : _selectedCampId,
                        ),
                      ),
                    );
                  },
                ),
                const SizedBox(height: 8),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF047857),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                  icon: _isExportingExcel
                      ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                      : const Icon(Icons.table_view_rounded, size: 15),
                  label: Text(
                    _isExportingExcel ? 'Exporting...' : 'Export Excel Dataset',
                    style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold),
                  ),
                  onPressed: _isExportingExcel
                      ? null
                      : () => _exportExcel(
                            user,
                            deviceState.device?.deviceId ?? 'dev-field',
                            filteredPatients: filteredPatients,
                          ),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFF475569),
                    side: const BorderSide(color: Color(0xFFCBD5E1)),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                  icon: const Icon(Icons.history_edu_rounded, size: 15),
                  label: const Text('Audit Trail Log', style: TextStyle(fontSize: 11.5)),
                  onPressed: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const AuditTrailView()),
                    );
                  },
                ),
              ] else ...[
                // Responsive Grid in Stacked Mobile Mode
                LayoutBuilder(
                  builder: (context, constraints) {
                    final width = constraints.maxWidth;
                    if (width >= 750) {
                      return Column(
                        children: [
                          Row(
                            children: [
                              Expanded(child: popDropdown),
                              const SizedBox(width: 8),
                              Expanded(child: visitReasonDropdown),
                              const SizedBox(width: 8),
                              Expanded(child: complaintDropdown),
                              const SizedBox(width: 8),
                              Expanded(child: surgeryDropdown),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Expanded(child: ageDropdown),
                              const SizedBox(width: 8),
                              Expanded(child: diagnosisDropdown),
                              const SizedBox(width: 8),
                              Expanded(child: treatmentDropdown),
                              const SizedBox(width: 8),
                              Expanded(child: treatmentLevelDropdown),
                              if (allDoctors.isNotEmpty) ...[
                                const SizedBox(width: 8),
                                Expanded(child: doctorDropdown),
                              ] else ...[
                                const SizedBox(width: 8),
                                const Expanded(child: SizedBox.shrink()),
                              ],
                              if (allNurses.isNotEmpty) ...[
                                const SizedBox(width: 8),
                                Expanded(child: nurseDropdown),
                              ] else ...[
                                const SizedBox(width: 8),
                                const Expanded(child: SizedBox.shrink()),
                              ],
                            ],
                          ),
                        ],
                      );
                    } else if (width >= 550) {
                      // 2-column grid on tablets
                      return Column(
                        children: [
                          Row(
                            children: [
                              Expanded(child: popDropdown),
                              const SizedBox(width: 8),
                              Expanded(child: visitReasonDropdown),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Expanded(child: complaintDropdown),
                              const SizedBox(width: 8),
                              Expanded(child: surgeryDropdown),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Expanded(child: ageDropdown),
                              const SizedBox(width: 8),
                              Expanded(child: diagnosisDropdown),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Expanded(child: treatmentDropdown),
                              const SizedBox(width: 8),
                              Expanded(child: treatmentLevelDropdown),
                            ],
                          ),
                          if (allDoctors.isNotEmpty || allNurses.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                if (allDoctors.isNotEmpty) ...[
                                  Expanded(child: doctorDropdown),
                                  const SizedBox(width: 8),
                                ] else
                                  const Expanded(child: SizedBox.shrink()),
                                if (allNurses.isNotEmpty)
                                  Expanded(child: nurseDropdown)
                                else
                                  const Expanded(child: SizedBox.shrink()),
                              ],
                            ),
                          ],
                        ],
                      );
                    }

                    // Clean full-width single-column layout on Mobile (< 550px)
                    // Eliminates cramped truncation ("All ...", "Reason for Vi...", etc.)
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        popDropdown,
                        const SizedBox(height: 8),
                        visitReasonDropdown,
                        const SizedBox(height: 8),
                        complaintDropdown,
                        const SizedBox(height: 8),
                        surgeryDropdown,
                        const SizedBox(height: 8),
                        ageDropdown,
                        const SizedBox(height: 8),
                        diagnosisDropdown,
                        const SizedBox(height: 8),
                        treatmentDropdown,
                        const SizedBox(height: 8),
                        treatmentLevelDropdown,
                        if (allDoctors.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          doctorDropdown,
                        ],
                        if (allNurses.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          nurseDropdown,
                        ],
                      ],
                    );
                  },
                ),
                const SizedBox(height: 10),
                togglesWrap,
                const SizedBox(height: 8),
                resultsBar,
              ],
            ],
          ],
        ),
      ),
    );
  }

  // ==========================================
  // COMPONENT 4: VIEW MODE TABS NAVIGATION
  // ==========================================
  Widget _buildViewModeTabs({required int filteredCount}) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          _buildNavTab(
            id: 'overview',
            label: 'All-In-One Dashboard',
            icon: Icons.dashboard_customize_rounded,
          ),
          const SizedBox(width: 8),
          _buildNavTab(
            id: 'patients',
            label: 'Camp-Wise Patients ($filteredCount)',
            icon: Icons.people_outline_rounded,
          ),
          const SizedBox(width: 8),
          _buildNavTab(
            id: 'charts',
            label: 'Epidemiological Charts',
            icon: Icons.bar_chart_rounded,
          ),
          const SizedBox(width: 8),
          _buildNavTab(
            id: 'camps',
            label: 'Cross-Camp Comparison',
            icon: Icons.map_outlined,
          ),
        ],
      ),
    );
  }

  Widget _buildNavTab({
    required String id,
    required String label,
    required IconData icon,
  }) {
    final isSelected = _activeTab == id;
    return ChoiceChip(
      selected: isSelected,
      onSelected: (_) => setState(() => _activeTab = id),
      avatar: Icon(icon, size: 16, color: isSelected ? Colors.white : const Color(0xFF475569)),
      label: Text(label),
      selectedColor: AppTheme.brandPurple,
      labelStyle: TextStyle(
        color: isSelected ? Colors.white : const Color(0xFF334155),
        fontSize: 12.5,
        fontWeight: isSelected ? FontWeight.bold : FontWeight.w600,
      ),
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(
          color: isSelected ? AppTheme.brandPurple : const Color(0xFFCBD5E1),
          width: 1,
        ),
      ),
    );
  }

  // ==========================================
  // CHART 1: POP-Q SEVERITY SPECTRUM
  // ==========================================
  Widget _buildPopStagingBarChart(CampReportSummaryModel? summary, List<PatientModel> patients) {
    // Calculate stage counts from filtered patients whenever client-only filters are active,
    // or from summary otherwise (strictly using staged POP count as denominator, never total visits).
    int st0 = 0, st1 = 0, st2 = 0, st3 = 0, st4 = 0;
    int totalExams = 0;

    final bool useServerSummary =
        !_hasClientOnlyFilter && summary != null && summary.totalVisitsRecorded > 0;

    if (useServerSummary && summary.highestPopStages.isNotEmpty) {
      st0 = summary.highestPopStages[0] ?? 0;
      st1 = summary.highestPopStages[1] ?? 0;
      st2 = summary.highestPopStages[2] ?? 0;
      st3 = summary.highestPopStages[3] ?? 0;
      st4 = summary.highestPopStages[4] ?? 0;
      totalExams = st0 + st1 + st2 + st3 + st4;
    } else {
      for (final p in patients) {
        final v = _patientVisits[p.patientId];
        final s = v?.highestPopStage ?? p.highestPopStage;
        if (s != null) {
          totalExams++;
          if (s == 0) {
            st0++;
          } else if (s == 1) {
            st1++;
          } else if (s == 2) {
            st2++;
          } else if (s == 3) {
            st3++;
          } else if (s >= 4) {
            st4++;
          }
        }
      }
    }

    final antStages = <int, int>{0: 0, 1: 0, 2: 0, 3: 0};
    final midStages = <int, int>{0: 0, 1: 0, 2: 0, 3: 0, 4: 0};
    final postStages = <int, int>{0: 0, 1: 0, 2: 0, 3: 0};

    if (useServerSummary &&
        (summary.anteriorStages.isNotEmpty ||
            summary.middleStages.isNotEmpty ||
            summary.posteriorStages.isNotEmpty)) {
      for (final s in [0, 1, 2, 3]) {
        antStages[s] = summary.anteriorStages[s] ?? 0;
        postStages[s] = summary.posteriorStages[s] ?? 0;
      }
      for (final s in [0, 1, 2, 3, 4]) {
        midStages[s] = summary.middleStages[s] ?? 0;
      }
    } else {
      for (final p in patients) {
        final v = _patientVisits[p.patientId];
        if (v != null) {
          if (v.popAnteriorStage != null) {
            final a = v.popAnteriorStage!.clamp(0, 3);
            antStages[a] = (antStages[a] ?? 0) + 1;
          }
          if (v.popMiddleStage != null) {
            final m = v.popMiddleStage!.clamp(0, 4);
            midStages[m] = (midStages[m] ?? 0) + 1;
          }
          if (v.popPosteriorStage != null) {
            final post = v.popPosteriorStage!.clamp(0, 3);
            postStages[post] = (postStages[post] ?? 0) + 1;
          }
        }
      }
    }

    final int antCount = (antStages[1] ?? 0) + (antStages[2] ?? 0) + (antStages[3] ?? 0);
    final int midCount = (midStages[1] ?? 0) + (midStages[2] ?? 0) + (midStages[3] ?? 0) + (midStages[4] ?? 0);
    final int postCount = (postStages[1] ?? 0) + (postStages[2] ?? 0) + (postStages[3] ?? 0);

    final significant = st2 + st3 + st4;
    final sigPct = totalExams > 0 ? (significant / totalExams * 100).toStringAsFixed(1) : '0.0';

    return Card(
      elevation: 1,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AppTheme.brandPurple.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(Icons.stacked_bar_chart_rounded, color: AppTheme.brandPurple, size: 20),
                ),
                const SizedBox(width: 10),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'पाठेघर खस्ने अवस्था (Pelvic Organ Prolapse Staging - Highest Stage)',
                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: Color(0xFF0F172A)),
                      ),
                      Text(
                        'Yellow Form Station 2 & Station 4 Clinical Staging (अधिकतम स्टेज ० - ४)',
                        style: TextStyle(fontSize: 11.5, color: Color(0xFF64748B)),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF1F5F9),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    '$totalExams Evaluated',
                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF475569)),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),

            // POP Stage Breakdown Cards (Responsive 4-column on desktop, 2x2 on mobile)
            LayoutBuilder(
              builder: (context, constraints) {
                final isWide = constraints.maxWidth >= 640;
                final cards = [
                  _buildPopStageGridCard('Stage 0 (सामान्य)', '$st0', const Color(0xFF10B981)),
                  _buildPopStageGridCard('Stage 1 (हल्का)', '$st1', const Color(0xFF06B6D4)),
                  _buildPopStageGridCard('Stage 2 (मध्यम)', '$st2', const Color(0xFFF59E0B)),
                  _buildPopStageGridCard('Stage 3-4 (गम्भीर/पूर्ण)', '${st3 + st4}', const Color(0xFFEA580C)),
                ];

                if (isWide) {
                  return Row(
                    children: cards
                        .map((c) => Expanded(
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 4),
                                child: c,
                              ),
                            ))
                        .toList(),
                  );
                }

                return Column(
                  children: [
                    Row(
                      children: [
                        Expanded(child: cards[0]),
                        const SizedBox(width: 8),
                        Expanded(child: cards[1]),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(child: cards[2]),
                        const SizedBox(width: 8),
                        Expanded(child: cards[3]),
                      ],
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: 14),

            // Horizontal Distribution Bars
            _buildChartHorizontalBar(
              label: 'Stage 0 - सामान्य (Normal / No Prolapse)',
              subtitle: 'सामान्य शारीरिक अवस्था • Normal pelvic anatomy & support',
              count: st0,
              total: totalExams,
              color: const Color(0xFF10B981),
            ),
            const SizedBox(height: 10),
            _buildChartHorizontalBar(
              label: 'Stage 1 - हल्का खसेको (Stage 1 Mild Prolapse)',
              subtitle: 'योनीको माथिल्लो भागमा सीमित • Descent within upper vagina above hymen',
              count: st1,
              total: totalExams,
              color: const Color(0xFF06B6D4),
            ),
            const SizedBox(height: 10),
            _buildChartHorizontalBar(
              label: 'Stage 2 - मध्यम खसेको (Stage 2 Moderate Prolapse)',
              subtitle: 'योनीद्वार सम्म आएको • Descent to introitus (Pessary / pelvic floor candidate)',
              count: st2,
              total: totalExams,
              color: const Color(0xFFF59E0B),
            ),
            const SizedBox(height: 10),
            _buildChartHorizontalBar(
              label: 'Stage 3 - गम्भीर खसेको (Stage 3 Severe Prolapse)',
              subtitle: 'योनीद्वार बाहिर निस्किएको • Protrusion outside introitus',
              count: st3,
              total: totalExams,
              color: const Color(0xFFEA580C),
            ),
            const SizedBox(height: 10),
            _buildChartHorizontalBar(
              label: 'Stage 4 - पूर्ण खसेको (Stage 4 Complete Procidentia)',
              subtitle: 'पूर्ण रूपमा बाहिर निस्केको पाठेघर • Complete procidentia (Surgical candidate)',
              count: st4,
              total: totalExams,
              color: const Color(0xFFDC2626),
            ),

            const SizedBox(height: 16),
            // Significant POP Summary Banner
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: const Color(0xFFFEF3C7),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFFDE68A)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.warning_amber_rounded, color: Color(0xFFD97706), size: 22),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Epidemiological Prolapse Burden: $sigPct% ($significant Patients) have Stage II-IV Prolapse requiring clinical intervention.',
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF92400E)),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // Station 2: Three Anatomical Compartments (Yellow Form Page 2)
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.view_column_rounded, size: 16, color: AppTheme.brandPurple),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'Station 2: Anatomical Compartments Affected (प्रभावित शारीरिक भाग)',
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF1E293B)),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final cards = [
                        _buildStation2CompartmentCard(
                          title: 'Anterior Wall (अगाडिको भित्ति)',
                          subtitle: 'Cystocele',
                          activeCount: antCount,
                          stageCounts: antStages,
                          maxStage: 3,
                        ),
                        _buildStation2CompartmentCard(
                          title: 'Apical Compartment (शीर्ष/मध्य भाग)',
                          subtitle: 'Uterine Prolapse',
                          activeCount: midCount,
                          stageCounts: midStages,
                          maxStage: 4,
                        ),
                        _buildStation2CompartmentCard(
                          title: 'Posterior Wall (पछाडिको भित्ति)',
                          subtitle: 'Rectocele',
                          activeCount: postCount,
                          stageCounts: postStages,
                          maxStage: 3,
                        ),
                      ];

                      if (constraints.maxWidth < 520) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            cards[0],
                            const SizedBox(height: 6),
                            cards[1],
                            const SizedBox(height: 6),
                            cards[2],
                          ],
                        );
                      }

                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: cards[0]),
                          const SizedBox(width: 6),
                          Expanded(child: cards[1]),
                          const SizedBox(width: 6),
                          Expanded(child: cards[2]),
                        ],
                      );
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStation2CompartmentCard({
    required String title,
    required String subtitle,
    required int activeCount,
    required Map<int, int> stageCounts,
    required int maxStage,
  }) {
    final caseLabel = activeCount == 1 ? '1 Case' : '$activeCount Cases';
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: const Color(0xFFCBD5E1)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(fontSize: 10, color: Color(0xFF64748B)),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 2),
          Row(
            children: [
              Text(
                caseLabel,
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF0F172A)),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  subtitle,
                  style: const TextStyle(fontSize: 9.5, color: Color(0xFF94A3B8)),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          PopCompartmentStagePills(
            stageCounts: stageCounts,
            maxStage: maxStage,
          ),
        ],
      ),
    );
  }

  // ==========================================
  // CHART 2A: REASON FOR VISIT DISTRIBUTION
  // ==========================================
  Widget _buildVisitReasonsChart(
    List<PatientModel> patients,
    Map<String, String> visitReasonDefinitions,
  ) {
    final totalCohort = patients.length;
    const chartPalette = [
      AppTheme.brandPurple, // Brand Purple
      Color(0xFF0284C7), // Sky Blue
      Color(0xFFD97706), // Amber
      Color(0xFF7C3AED), // Violet
      Color(0xFF10B981), // Emerald
      Color(0xFFE11D48), // Rose
      Color(0xFF4F46E5), // Indigo
      Color(0xFFEA580C), // Orange
    ];

    final items = <Map<String, dynamic>>[];
    int colorIdx = 0;

    for (final entry in visitReasonDefinitions.entries) {
      int count = 0;
      for (final p in patients) {
        if (_matchesVisitReason(p, entry.key)) {
          count++;
        }
      }
      items.add({
        'key': entry.key,
        'label': entry.value,
        'count': count,
        'color': chartPalette[colorIdx % chartPalette.length],
      });
      colorIdx++;
    }

    // Sort descending by count, then label
    items.sort((a, b) {
      final cComp = (b['count'] as int).compareTo(a['count'] as int);
      if (cComp != 0) return cComp;
      return (a['label'] as String).compareTo(b['label'] as String);
    });

    final displayItems = items.where((it) => (it['count'] as int) > 0).toList();
    if (displayItems.length < 6) {
      for (final it in items) {
        if (!displayItems.contains(it) && displayItems.length < 8) {
          displayItems.add(it);
        }
      }
    }

    for (int i = 0; i < displayItems.length; i++) {
      displayItems[i]['color'] = chartPalette[i % chartPalette.length];
    }

    return Card(
      elevation: 1,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AppTheme.brandPurple.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(Icons.how_to_reg_rounded, color: AppTheme.brandPurple, size: 20),
                ),
                const SizedBox(width: 10),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Reason for Visit Frequency & Ranking (आगमन कारण)',
                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: Color(0xFF0F172A)),
                      ),
                      Text(
                        'Page 1 Intake & demographics standard reasons ranked by cohort frequency',
                        style: TextStyle(fontSize: 11.5, color: Color(0xFF64748B)),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            if (displayItems.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Center(
                  child: Text(
                    'No visit reasons recorded for this cohort',
                    style: TextStyle(color: Color(0xFF94A3B8), fontSize: 13),
                  ),
                ),
              )
            else
              ...displayItems.asMap().entries.map((entry) {
                final idx = entry.key + 1;
                final item = entry.value;
                final count = item['count'] as int;
                final color = item['color'] as Color;
                final label = item['label'] as String;

                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _buildRankedBarItem(
                    rank: idx,
                    label: label,
                    count: count,
                    total: totalCohort,
                    color: color,
                  ),
                );
              }),
          ],
        ),
      ),
    );
  }

  // ==========================================
  // CHART 2B: CHIEF CLINICAL COMPLAINTS
  // ==========================================
  Widget _buildChiefComplaintsChart(
    List<PatientModel> patients,
    Map<String, String> complaintDefinitions,
  ) {
    final totalCohort = patients.length;
    const chartPalette = [
      Color(0xFFE11D48), // Rose
      Color(0xFF0284C7), // Sky Blue
      Color(0xFF7C3AED), // Violet
      Color(0xFFD97706), // Amber
      Color(0xFF30026E), // Purple
      Color(0xFFDB2777), // Pink
      Color(0xFF4F46E5), // Indigo
      Color(0xFF10B981), // Emerald
      Color(0xFFEA580C), // Orange
      Color(0xFF06B6D4), // Cyan
      Color(0xFF8B5CF6), // Purple
      Color(0xFF84CC16), // Lime
    ];

    final items = <Map<String, dynamic>>[];
    int colorIdx = 0;

    for (final entry in complaintDefinitions.entries) {
      int count = 0;
      for (final p in patients) {
        final visit = _patientVisits[p.patientId];
        if (_matchesComplaint(p, visit, entry.key)) {
          count++;
        }
      }
      items.add({
        'key': entry.key,
        'label': entry.value,
        'count': count,
        'color': chartPalette[colorIdx % chartPalette.length],
      });
      colorIdx++;
    }

    // Sort descending by count, then label
    items.sort((a, b) {
      final cComp = (b['count'] as int).compareTo(a['count'] as int);
      if (cComp != 0) return cComp;
      return (a['label'] as String).compareTo(b['label'] as String);
    });

    // Top items to display: prioritize items with patients (>0),
    // and show at least top 6-8 items for visual completeness
    final displayItems = items.where((it) => (it['count'] as int) > 0).toList();
    if (displayItems.length < 6) {
      for (final it in items) {
        if (!displayItems.contains(it) && displayItems.length < 8) {
          displayItems.add(it);
        }
      }
    }

    // Re-assign distinct palette colors to the displayed items
    for (int i = 0; i < displayItems.length; i++) {
      displayItems[i]['color'] = chartPalette[i % chartPalette.length];
    }

    return Card(
      elevation: 1,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFF7C3AED).withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(Icons.healing_rounded, color: Color(0xFF7C3AED), size: 20),
                ),
                const SizedBox(width: 10),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Chief Clinical Complaints Frequency & Ranking (क्लिनिकल मुख्य समस्या)',
                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: Color(0xFF0F172A)),
                      ),
                      Text(
                        'Reported symptomatology ranked by cohort frequency (Doctor Examination Station 1)',
                        style: TextStyle(fontSize: 11.5, color: Color(0xFF64748B)),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            if (displayItems.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Center(
                  child: Text(
                    'No chief clinical complaints recorded for this cohort',
                    style: TextStyle(color: Color(0xFF94A3B8), fontSize: 13),
                  ),
                ),
              )
            else
              ...displayItems.asMap().entries.map((entry) {
                final idx = entry.key + 1;
                final item = entry.value;
                final count = item['count'] as int;
                final color = item['color'] as Color;
                final label = item['label'] as String;

                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _buildRankedBarItem(
                    rank: idx,
                    label: label,
                    count: count,
                    total: totalCohort,
                    color: color,
                  ),
                );
              }),
          ],
        ),
      ),
    );
  }

  // ==========================================
  // CHART 3: DEMOGRAPHIC AGE COHORT
  // ==========================================
  Widget _buildAgeDistributionChart(CampReportSummaryModel? summary, List<PatientModel> patients) {
    int under20 = 0, a20to35 = 0, a36to50 = 0, a51to65 = 0, over65 = 0, unspecified = 0;
    final totalPatients = patients.length;

    for (final p in patients) {
      if (p.age <= 0) {
        unspecified++;
      } else if (p.age < 20) {
        under20++;
      } else if (p.age <= 35) {
        a20to35++;
      } else if (p.age <= 50) {
        a36to50++;
      } else if (p.age <= 65) {
        a51to65++;
      } else {
        over65++;
      }
    }

    return Card(
      elevation: 1,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0284C7).withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(Icons.cake_rounded, color: Color(0xFF0284C7), size: 20),
                ),
                const SizedBox(width: 10),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Demographic Age Cohort Distribution',
                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: Color(0xFF0F172A)),
                      ),
                      Text(
                        'Age bracket breakdown across registered female population',
                        style: TextStyle(fontSize: 11.5, color: Color(0xFF64748B)),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),

            _buildChartHorizontalBar(
              label: '< 20 Years (युवा / किशोरावस्था)',
              subtitle: 'Patients aged <20 years',
              count: under20,
              total: totalPatients,
              color: const Color(0xFF38BDF8),
            ),
            const SizedBox(height: 10),
            _buildChartHorizontalBar(
              label: '20 - 35 Years (प्रजनन उमेर समूह)',
              subtitle: 'Patients aged 20–35 years',
              count: a20to35,
              total: totalPatients,
              color: AppTheme.brandPurple,
            ),
            const SizedBox(height: 10),
            _buildChartHorizontalBar(
              label: '36 - 50 Years (मध्यम उमेर समूह)',
              subtitle: 'Patients aged 36–50 years',
              count: a36to50,
              total: totalPatients,
              color: const Color(0xFFF59E0B),
            ),
            const SizedBox(height: 10),
            _buildChartHorizontalBar(
              label: '51 - 65 Years (जेष्ठ उमेर समूह)',
              subtitle: 'Patients aged 51–65 years',
              count: a51to65,
              total: totalPatients,
              color: const Color(0xFFEA580C),
            ),
            const SizedBox(height: 10),
            _buildChartHorizontalBar(
              label: '> 65 Years (ज्येष्ठ नागरिक)',
              subtitle: 'Patients aged >65 years',
              count: over65,
              total: totalPatients,
              color: const Color(0xFF9333EA),
            ),
            if (unspecified > 0) ...[
              const SizedBox(height: 10),
              _buildChartHorizontalBar(
                label: 'Unspecified Age (उमेर उल्लेख नभएको)',
                subtitle: 'Blank or unrecorded OCR age',
                count: unspecified,
                total: totalPatients,
                color: const Color(0xFF94A3B8),
              ),
            ],
          ],
        ),
      ),
    );
  }

  // ==========================================
  // CHART 4: TREATMENT & CLINICAL MODALITY
  // ==========================================
  Widget _buildTreatmentModalityChart(CampReportSummaryModel? summary, List<PatientModel> patients) {
    int surgicalCount = 0;
    int pessaryCount = 0;
    int prescriptionCount = 0;
    int counselingCount = 0;

    if (!_hasClientOnlyFilter && summary != null) {
      surgicalCount = summary.totalSurgicalReferrals;
      pessaryCount = summary.totalPessariesInserted;
      prescriptionCount = summary.totalPrescriptionsCount;
      counselingCount = summary.pelvicFloorCounselingCount;
    } else {
      for (final p in patients) {
        final v = _patientVisits[p.patientId];
        final refHosp = v != null ? v.surgicalReferral : p.surgicalReferral;
        final pesType = v != null ? v.pessaryType : p.pessaryType;
        final pesSize = v != null ? v.pessarySize : p.pessarySize;
        final counselingList = v != null ? v.counseling : p.counseling;
        final meds = v != null
            ? v.uniqueAllMedications
            : ClinicalConstants.combineUniqueMedications(p.medications, p.customMedication);

        if (ClinicalConstants.normalizeSurgicalReferral(refHosp) != null) {
          surgicalCount++;
        }
        if ((pesType != null && pesType.trim().isNotEmpty) ||
            (pesSize != null && pesSize.trim().isNotEmpty)) {
          pessaryCount++;
        }
        prescriptionCount += meds.where(ReportingRepository.isRealMedication).length;
        if (counselingList.isNotEmpty) counselingCount++;
      }
    }

    return Card(
      elevation: 1,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFF10B981).withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(Icons.medical_services_rounded, color: Color(0xFF10B981), size: 20),
                ),
                const SizedBox(width: 10),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Clinical Treatment & Management Modalities',
                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: Color(0xFF0F172A)),
                      ),
                      Text(
                        'Distribution of surgical, mechanical & pharmacological care delivered',
                        style: TextStyle(fontSize: 11.5, color: Color(0xFF64748B)),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),

            LayoutBuilder(
              builder: (context, constraints) {
                final isWide = constraints.maxWidth >= 600;
                final items = [
                  _buildModalityCard(
                    title: 'Surgical Referrals',
                    count: '$surgicalCount',
                    desc: 'Tertiary Hospital Referrals',
                    icon: Icons.local_hospital_rounded,
                    color: const Color(0xFFDC2626),
                  ),
                  _buildModalityCard(
                    title: 'Pessary Fittings',
                    count: '$pessaryCount',
                    desc: 'Ring & Shelf Devices Inserted',
                    icon: Icons.donut_large_rounded,
                    color: const Color(0xFFF59E0B),
                  ),
                  _buildModalityCard(
                    title: 'Medications Dispensed',
                    count: '$prescriptionCount',
                    desc: 'Total Medication Items Prescribed',
                    icon: Icons.medication_rounded,
                    color: AppTheme.brandPurple,
                  ),
                  _buildModalityCard(
                    title: 'Specific Counseling',
                    count: '$counselingCount',
                    desc: 'Pelvic Floor, POP & Incontinence Guidance',
                    icon: Icons.fitness_center_rounded,
                    color: const Color(0xFF3B82F6),
                  ),
                ];

                if (isWide) {
                  return Row(
                    children: items
                        .map((it) => Expanded(
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 4),
                                child: it,
                              ),
                            ))
                        .toList(),
                  );
                }

                return GridView.count(
                  crossAxisCount: 2,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  mainAxisSpacing: 8,
                  crossAxisSpacing: 8,
                  childAspectRatio: 1.18,
                  children: items,
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  // ==========================================
  // CHART 5: CROSS-CAMP VOLUME & PREVALENCE COMPARISON
  // ==========================================
  Widget _buildCampWiseComparisonChart(List<CampModel> camps, List<PatientModel> allPatients) {
    if (camps.isEmpty) {
      return const SizedBox.shrink();
    }

    return Card(
      elevation: 1,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFF4338CA).withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(Icons.hub_rounded, color: Color(0xFF4338CA), size: 20),
                ),
                const SizedBox(width: 10),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Cross-Camp Volume & Epidemiological Comparison',
                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: Color(0xFF0F172A)),
                      ),
                      Text(
                        'Comparative patient registry and prolapse prevalence across camps',
                        style: TextStyle(fontSize: 11.5, color: Color(0xFF64748B)),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEDE9FE),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    camps.length == 1 ? '1 Camp' : '${camps.length} Camps',
                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF4338CA)),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),

            ...camps.map((camp) {
              final campPatients = allPatients.where((p) => p.campId == camp.id).toList();
              final exams = campPatients.where((p) => p.hasClinicalVisit || _patientVisits.containsKey(p.patientId)).length;
              final stagedPop = campPatients.where((p) {
                final v = _patientVisits[p.patientId];
                return (v?.highestPopStage ?? p.highestPopStage) != null;
              }).length;
              final sigPop = campPatients.where((p) {
                final v = _patientVisits[p.patientId];
                final stage = v?.highestPopStage ?? p.highestPopStage;
                return stage != null && stage >= 2;
              }).length;
              final sigPopPct = stagedPop > 0 ? (sigPop / stagedPop * 100).toStringAsFixed(1) : '0.0';
              final pctOfTotal = allPatients.isNotEmpty ? (campPatients.length / allPatients.length * 100).toStringAsFixed(1) : '0.0';

              return Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            '${camp.name} (${camp.campCode})',
                            style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.bold, color: Color(0xFF0F172A)),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: AppTheme.brandPurple.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            '${campPatients.length} Patients ($pctOfTotal%)',
                            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: AppTheme.brandPurple),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${camp.district}, ${camp.municipality} • Venue: ${camp.venue}',
                      style: const TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                    ),
                    const SizedBox(height: 8),

                    // Progress Bar of volume
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: allPatients.isNotEmpty ? campPatients.length / allPatients.length : 0,
                        minHeight: 6,
                        backgroundColor: const Color(0xFFE2E8F0),
                        valueColor: const AlwaysStoppedAnimation<Color>(AppTheme.brandPurple),
                      ),
                    ),
                    const SizedBox(height: 6),

                    // Metrics Badges
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        Text('Exams: $exams', style: const TextStyle(fontSize: 11, color: Color(0xFF475569))),
                        const Text('•', style: TextStyle(fontSize: 11, color: Color(0xFFCBD5E1))),
                        Text('POP Stages II–IV: $sigPop ($sigPopPct%)', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFFD97706))),
                      ],
                    ),
                  ],
                ),
              );
            }),
          ],
        ),
      ),
    );
  }

  // ==========================================
  // COMPONENT 5: CAMP-WISE PATIENTS REGISTRY & DOSSIER HUB
  // ==========================================
  Widget _buildCampWisePatientRegistry({
    required List<PatientModel> filteredPatients,
    required int allPatientsCount,
    required CampState campState,
    required int currentPage,
    required ValueChanged<int> onPageChanged,
  }) {
    const int pageSize = 25;
    final int totalPages = (filteredPatients.length / pageSize).ceil().clamp(1, 9999);
    final int safePage = currentPage.clamp(0, totalPages - 1);
    final int startIdx = safePage * pageSize;
    final int endIdx = (startIdx + pageSize).clamp(0, filteredPatients.length);
    final pagePatients = filteredPatients.sublist(startIdx, endIdx);

    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AppTheme.brandPurple.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.folder_shared_rounded, color: AppTheme.brandPurple, size: 24),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Camp-Wise Individual Patient Clinical Dossiers (बिरामी कागजात)',
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Color(0xFF1E293B)),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${filteredPatients.length} patients${filteredPatients.length != allPatientsCount ? " (filtered from $allPatientsCount)" : ""} · Showing ${startIdx + 1}–$endIdx',
                        style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),

            // Patient List
            if (filteredPatients.isEmpty)
              Container(
                padding: const EdgeInsets.symmetric(vertical: 36),
                alignment: Alignment.center,
                child: Column(
                  children: [
                    Icon(Icons.person_search_rounded, size: 48, color: Colors.grey.shade400),
                    const SizedBox(height: 10),
                    Text(
                      allPatientsCount == 0
                          ? 'No patients registered yet.'
                          : 'No patients match your search or filter criteria.',
                      style: const TextStyle(color: Color(0xFF64748B), fontSize: 13.5),
                    ),
                    const SizedBox(height: 6),
                    TextButton(
                      onPressed: _resetFilters,
                      child: const Text('Reset All Filters'),
                    ),
                  ],
                ),
              )
            else
              ListView.separated(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: pagePatients.length,
                separatorBuilder: (_, _) => const Divider(height: 1, color: Color(0xFFF1F5F9)),
                itemBuilder: (context, index) {
                  final patient = pagePatients[index];
                  final visit = _patientVisits[patient.patientId];
                  final isExporting = _exportingPatientId == patient.patientId;

                  // Find camp name for this patient
                  String patientCampLabel = patient.campCode;
                  try {
                    final c = campState.camps.firstWhere((x) => x.id == patient.campId);
                    patientCampLabel = '${c.campCode} • ${c.name}';
                  } catch (_) {}

                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
                    child: LayoutBuilder(
                      builder: (ctx, constraints) {
                        final isCompact = constraints.maxWidth < 640;

                        final avatar = CircleAvatar(
                          radius: 22,
                          backgroundColor: AppTheme.brandPurple.withValues(alpha: 0.12),
                          child: Text(
                            patient.firstName.isNotEmpty ? patient.firstName[0].toUpperCase() : 'P',
                            style: const TextStyle(fontWeight: FontWeight.bold, color: AppTheme.brandPurple, fontSize: 16),
                          ),
                        );

                        final bioColumn = Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    patient.fullName,
                                    style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.bold, color: Color(0xFF0F172A)),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFF1F5F9),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    patient.patientId,
                                    style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, color: Color(0xFF475569)),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 3),
                            Text(
                              'Age: ${patient.age > 0 ? "${patient.age}y" : "Not recorded"} • Ward: ${patient.ward.isNotEmpty ? patient.ward : "N/A"}${patient.municipality.trim().isNotEmpty ? " • ${patient.municipality}" : ""} • Mobile: ${patient.mobile.isNotEmpty ? patient.mobile : "N/A"}',
                              style: const TextStyle(fontSize: 11.5, color: Color(0xFF64748B)),
                            ),
                            const SizedBox(height: 4),
                            // Camp Badge & Clinical Badges
                            Wrap(
                              spacing: 6,
                              runSpacing: 4,
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                                  constraints: const BoxConstraints(maxWidth: 160),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFE0E7FF),
                                    borderRadius: BorderRadius.circular(4),
                                    border: Border.all(color: const Color(0xFFC7D2FE)),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(Icons.location_on, size: 10, color: Color(0xFF4338CA)),
                                      const SizedBox(width: 3),
                                      Flexible(
                                        child: Text(
                                          patientCampLabel,
                                          style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.bold, color: Color(0xFF4338CA)),
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                if ((visit?.highestPopStage ?? patient.highestPopStage) != null)
                                  _buildMiniBadge(
                                    text: 'POP Stage ${visit?.highestPopStage ?? patient.highestPopStage}',
                                    color: (visit?.highestPopStage ?? patient.highestPopStage ?? 0) >= 2
                                        ? const Color(0xFFF59E0B)
                                        : const Color(0xFF10B981),
                                  ),
                                if (visit?.systolicBp != null && visit?.diastolicBp != null)
                                  _buildMiniBadge(
                                    text: 'BP ${visit!.systolicBp}/${visit.diastolicBp}',
                                    color: (visit.systolicBp! >= 140 || visit.diastolicBp! >= 90)
                                        ? const Color(0xFFEF4444)
                                        : const Color(0xFF3B82F6),
                                  ),
                                if (ClinicalConstants.normalizeSurgicalReferral(visit?.surgicalReferral ?? patient.surgicalReferral) != null)
                                  _buildMiniBadge(
                                    text: 'Ref: ${ClinicalConstants.normalizeSurgicalReferral(visit?.surgicalReferral ?? patient.surgicalReferral)}',
                                    color: const Color(0xFFDC2626),
                                  ),
                                if (patient.isFollowUp || (visit?.isFollowUp ?? false))
                                  _buildMiniBadge(
                                    text: 'Follow-Up',
                                    color: const Color(0xFF7C3AED),
                                  ),
                              ],
                            ),
                          ],
                        );

                        final inspectBtn = OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppTheme.brandPurple,
                            side: const BorderSide(color: AppTheme.brandPurpleBorder),
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                          ),
                          icon: const Icon(Icons.visibility_outlined, size: 15),
                          label: const Text('Inspect', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                          onPressed: () => _inspectPatientDossier(patient),
                        );

                        final dossierBtn = ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppTheme.brandPurple,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                          ),
                          icon: isExporting
                              ? const SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                                )
                              : const Icon(Icons.picture_as_pdf_rounded, size: 15),
                          label: Text(
                            isExporting ? 'Exporting...' : 'PDF Dossier',
                            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                          ),
                          onPressed: isExporting ? null : () => _exportPatientDossier(patient),
                        );

                        if (isCompact) {
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  avatar,
                                  const SizedBox(width: 12),
                                  Expanded(child: bioColumn),
                                ],
                              ),
                              const SizedBox(height: 10),
                              Row(
                                children: [
                                  Expanded(child: inspectBtn),
                                  const SizedBox(width: 8),
                                  Expanded(child: dossierBtn),
                                ],
                              ),
                            ],
                          );
                        }

                        return Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            avatar,
                            const SizedBox(width: 14),
                            Expanded(child: bioColumn),
                            const SizedBox(width: 10),
                            inspectBtn,
                            const SizedBox(width: 8),
                            dossierBtn,
                          ],
                        );
                      },
                    ),
                  );
                },
              ),

            // Pagination controls (only if more than one page)
            if (filteredPatients.length > pageSize) ...[
              const SizedBox(height: 12),
              const Divider(height: 1),
              const SizedBox(height: 10),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppTheme.brandPurple,
                      side: BorderSide(color: safePage > 0 ? AppTheme.brandPurple : Colors.grey.shade300),
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    ),
                    icon: const Icon(Icons.arrow_back_rounded, size: 16),
                    label: const Text('Previous', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
                    onPressed: safePage > 0 ? () => onPageChanged(safePage - 1) : null,
                  ),
                  Column(
                    children: [
                      Text(
                        'Page ${safePage + 1} of $totalPages',
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Color(0xFF1E293B)),
                      ),
                      Text(
                        '${filteredPatients.length} total results',
                        style: const TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                      ),
                    ],
                  ),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppTheme.brandPurple,
                      side: BorderSide(color: safePage < totalPages - 1 ? AppTheme.brandPurple : Colors.grey.shade300),
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    ),
                    icon: const Icon(Icons.arrow_forward_rounded, size: 16),
                    label: const Text('Next', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
                    onPressed: safePage < totalPages - 1 ? () => onPageChanged(safePage + 1) : null,
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  // ==========================================
  // SHARED CHART & CARD HELPERS
  // ==========================================
  Widget _buildPopStageGridCard(String title, String count, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Text(
              title,
              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold, color: color),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              count,
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w900, color: color),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildChartHorizontalBar({
    required String label,
    required String subtitle,
    required int count,
    required int total,
    required Color color,
  }) {
    final pctValue = total > 0 ? (count / total) : 0.0;
    final pctText = total > 0 ? (count / total * 100).toStringAsFixed(1) : '0.0';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Text(
                label,
                style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold, color: Color(0xFF1E293B)),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            Text(
              '$count ($pctText%)',
              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold, color: color),
            ),
          ],
        ),
        const SizedBox(height: 2),
        Text(
          subtitle,
          style: const TextStyle(fontSize: 10.5, color: Color(0xFF64748B)),
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: pctValue.clamp(0.0, 1.0),
            minHeight: 8,
            backgroundColor: const Color(0xFFF1F5F9),
            valueColor: AlwaysStoppedAnimation<Color>(color),
          ),
        ),
      ],
    );
  }

  Widget _buildRankedBarItem({
    required int rank,
    required String label,
    required int count,
    required int total,
    required Color color,
  }) {
    final pctValue = total > 0 ? (count / total) : 0.0;
    final pctText = total > 0 ? (count / total * 100).toStringAsFixed(1) : '0.0';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Container(
              width: 22,
              height: 22,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                '#$rank',
                style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: color),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                label,
                style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: Color(0xFF1E293B)),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            Text(
              '$count ($pctText%)',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: color),
            ),
          ],
        ),
        const SizedBox(height: 4),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: pctValue.clamp(0.0, 1.0),
            minHeight: 6,
            backgroundColor: const Color(0xFFF1F5F9),
            valueColor: AlwaysStoppedAnimation<Color>(color),
          ),
        ),
      ],
    );
  }

  Widget _buildModalityCard({
    required String title,
    required String count,
    required String desc,
    required IconData icon,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Icon(icon, color: color, size: 18),
              Text(
                count,
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: color),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            title,
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF1E293B)),
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 2),
          Text(
            desc,
            style: const TextStyle(fontSize: 10, color: Color(0xFF64748B)),
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }

  Widget _buildTelemetryCard({
    required String title,
    required String value,
    required String subtitle,
    required IconData icon,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(icon, color: color, size: 20),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  value,
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: color),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  title,
                  style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Color(0xFF1E293B)),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  subtitle,
                  style: const TextStyle(fontSize: 9.5, color: Color(0xFF64748B)),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMiniBadge({required String text, required Color color}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Text(
        text,
        style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: color),
      ),
    );
  }
}

class _PatientDossierInspectionSheet extends ConsumerStatefulWidget {
  final PatientModel patient;
  final ClinicalVisitModel? cachedVisit;
  final VoidCallback onExportPdf;

  const _PatientDossierInspectionSheet({
    required this.patient,
    this.cachedVisit,
    required this.onExportPdf,
  });

  @override
  ConsumerState<_PatientDossierInspectionSheet> createState() => _PatientDossierInspectionSheetState();
}

class _PatientDossierInspectionSheetState extends ConsumerState<_PatientDossierInspectionSheet> {
  ClinicalVisitModel? _visit;
  bool _isLoading = false;

  @override
  void initState() {
    super.initState();
    _visit = widget.cachedVisit;
    if (_visit == null) {
      _loadVisit();
    }
  }

  void _loadVisit() async {
    setState(() => _isLoading = true);
    try {
      final v = await ref.read(patientRepositoryProvider).getInitialClinicalVisit(
            widget.patient.patientId,
            patientUuid: widget.patient.id,
          );
      if (mounted) {
        setState(() {
          _visit = v;
          _isLoading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.patient;
    final v = _visit;

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.88,
      ),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      child: Column(
        children: [
          // Drag handle
          Container(
            margin: const EdgeInsets.only(top: 10, bottom: 6),
            width: 40,
            height: 4,
            decoration: BoxDecoration(
              color: Colors.grey.shade300,
              borderRadius: BorderRadius.circular(2),
            ),
          ),

          // Header
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              p.fullName,
                              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Color(0xFF0F172A)),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(
                              color: AppTheme.brandPurple.withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              p.patientId,
                              style: const TextStyle(fontWeight: FontWeight.bold, color: AppTheme.brandPurple, fontSize: 11),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Age: ${p.age > 0 ? "${p.age}y" : "Not recorded"} • Ward: ${p.ward.isNotEmpty ? p.ward : "N/A"} • Mobile: ${p.mobile.isNotEmpty ? p.mobile : "N/A"}',
                        style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                      ),
                      Builder(
                        builder: (context) {
                          final locParts = [
                            if (p.municipality.trim().isNotEmpty) p.municipality.trim(),
                            if (p.district.trim().isNotEmpty) p.district.trim(),
                            if (p.province.trim().isNotEmpty) p.province.trim(),
                          ];
                          final rawLevel = v?.treatmentLevel ?? p.treatmentLevel;
                          final levelLabel = () {
                            final norm = PatientModel.normalizeTreatmentLevel(rawLevel);
                            if (norm == 'counseling' || norm == 'council_level') return 'Counseling';
                            if (norm == 'gyno_checkup' || norm == 'full_check_up') return 'Gynocheckup';
                            return null;
                          }();
                          if (locParts.isEmpty && levelLabel == null) return const SizedBox.shrink();
                          return Padding(
                            padding: const EdgeInsets.only(top: 3),
                            child: Wrap(
                              spacing: 8,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                if (locParts.isNotEmpty)
                                  Text(
                                    locParts.join(', '),
                                    style: const TextStyle(fontSize: 11.5, color: Color(0xFF64748B)),
                                  ),
                                if (levelLabel != null)
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFEDE9FE),
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                    child: Text(
                                      levelLabel,
                                      style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: AppTheme.brandPurple),
                                    ),
                                  ),
                              ],
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
          ),

          const Divider(height: 1),

          // Content
          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator(color: AppTheme.brandPurple))
                : SingleChildScrollView(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // Section 1: Obstetric History & Anamnesis (Station 1)
                        _buildSectionHeader('1. Obstetric History (प्रसूति इतिहास)'),
                        _buildInfoGrid([
                          {'label': 'Parity / Deliveries', 'val': '${v?.deliveries ?? "Not recorded"}'},
                          {'label': 'Living Children', 'val': '${v?.livingChildren ?? "Not recorded"}'},
                          {'label': 'Abortions', 'val': '${v?.abortions ?? "Not recorded"}'},
                          {'label': 'Marital Status', 'val': p.maritalStatus.trim().isNotEmpty ? p.maritalStatus : 'Not recorded'},
                        ]),

                        if (p.reasonsForVisit.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          const Text('Reasons for Visit (आगमन कारण):', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF334155))),
                          const SizedBox(height: 4),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: p.reasonsForVisit
                                .where((r) => r.trim().isNotEmpty)
                                .map((r) => Chip(
                                      label: Text(
                                        ClinicalConstants.visitReasonOptions[r.trim().toLowerCase()] ?? r.trim(),
                                        style: const TextStyle(fontSize: 11),
                                      ),
                                      backgroundColor: const Color(0xFFF5F3FF),
                                      visualDensity: VisualDensity.compact,
                                    ))
                                .toList(),
                          ),
                        ],

                        if (v != null) ...() {
                          final activeComplaints = ReportingRepository.extractActiveVisitComplaints(v);
                          if (activeComplaints.isEmpty) return const <Widget>[];
                          final complaintRows = <String>[];
                          for (final c in activeComplaints) {
                            final label = ReportingRepository.canonicalStation1ComplaintLabels[c] ??
                                ReportingRepository.canonicalStation1ComplaintLabels[c.replaceAll('_', ' ')] ??
                                c;
                            // Attach structured duration / options / remarks if present in anamnesis map
                            Map<String, dynamic>? detailMap;
                            for (final entry in v.anamnesisComplaints.entries) {
                              if (entry.value is! Map) continue;
                              final ek = entry.key.trim().toLowerCase().replaceAll('_', ' ');
                              if (ek == c || ek.contains(c) || c.contains(ek)) {
                                final m = Map<String, dynamic>.from(entry.value as Map);
                                if (m['active'] != false && m['present'] != false) {
                                  detailMap = m;
                                  break;
                                }
                              }
                            }
                            final detailParts = <String>[];
                            if (detailMap != null) {
                              final dur = detailMap['duration']?.toString().trim() ?? '';
                              if (dur.isNotEmpty) detailParts.add('Duration: $dur');
                              final seenSubs = <String>{};
                              final subParts = <String>[];
                              void addSubVal(dynamic raw) {
                                if (raw == null) return;
                                if (raw is List) {
                                  for (final item in raw) {
                                    addSubVal(item);
                                  }
                                  return;
                                }
                                for (final part in raw.toString().split(',')) {
                                  final norm = ClinicalConstants.normalizeComplaintSubOption(part);
                                  if (norm.isNotEmpty && seenSubs.add(norm.toLowerCase())) {
                                    subParts.add(norm);
                                  }
                                }
                              }
                              addSubVal(detailMap['subOption']);
                              addSubVal(detailMap['subOptions']);
                              addSubVal(detailMap['options']);
                              if (subParts.isNotEmpty) detailParts.add(subParts.join(', '));
                              final rem = detailMap['remarks']?.toString().trim() ?? '';
                              if (rem.isNotEmpty) detailParts.add('Note: $rem');
                            }
                            complaintRows.add(detailParts.isNotEmpty ? '$label — ${detailParts.join(" • ")}' : label);
                          }
                          return <Widget>[
                            const SizedBox(height: 10),
                            const Text('Station 1 Chief Clinical Complaints:', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF334155))),
                            const SizedBox(height: 4),
                            ...complaintRows.map((row) => Padding(
                                  padding: const EdgeInsets.only(bottom: 2),
                                  child: Text('• $row', style: const TextStyle(fontSize: 12, color: Color(0xFF475569))),
                                )),
                          ];
                        }(),

                        const SizedBox(height: 16),

                        // Section 2: Vitals Screening & Physical Exam
                        _buildSectionHeader('2. Triage & Vitals (शारीरिक परीक्षण)'),
                        _buildInfoGrid([
                          {
                            'label': 'Blood Pressure',
                            'val': (v?.systolicBp != null || v?.diastolicBp != null)
                                ? '${v?.systolicBp ?? "—"}/${v?.diastolicBp ?? "—"} mmHg'
                                : 'N/A',
                          },
                          {'label': 'Pulse', 'val': v?.pulse != null ? '${v!.pulse} bpm' : 'N/A'},
                          {'label': 'SpO2', 'val': v?.spo2 != null ? '${v!.spo2}%' : 'N/A'},
                          {'label': 'Blood Glucose', 'val': v?.glucose != null ? '${v!.glucose} mg/dL' : 'N/A'},
                          {'label': 'Urine Test', 'val': v?.urineTest?.trim().isNotEmpty == true ? v!.urineTest!.trim() : 'N/A'},
                          {'label': 'Pregnancy Test', 'val': v?.pregnancyTest?.trim().isNotEmpty == true ? v!.pregnancyTest!.trim() : 'N/A'},
                          {'label': 'ECG / Notes', 'val': v?.ecgNotes?.trim().isNotEmpty == true ? v!.ecgNotes!.trim() : 'Not recorded'},
                        ]),

                        if (v != null &&
                            (v.uterusInside != null ||
                                (v.pelvicFloorTone?.trim().isNotEmpty ?? false) ||
                                (v.vulvaRemarks?.trim().isNotEmpty ?? false) ||
                                (v.vaginaRemarks?.trim().isNotEmpty ?? false) ||
                                (v.cervixRemarks?.trim().isNotEmpty ?? false) ||
                                (v.uterusRemarks?.trim().isNotEmpty ?? false))) ...[
                          const SizedBox(height: 10),
                          const Text('Physical Examination (Station 2):', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF334155))),
                          const SizedBox(height: 6),
                          _buildInfoGrid([
                            if (v.uterusInside != null)
                              {'label': 'Uterus Inside', 'val': v.uterusInside! ? 'Yes' : 'No'},
                            if (v.pelvicFloorTone?.trim().isNotEmpty == true)
                              {'label': 'Pelvic Floor Muscle', 'val': v.pelvicFloorTone!.trim()},
                            if (v.vulvaRemarks?.trim().isNotEmpty == true)
                              {'label': 'Vulva', 'val': v.vulvaRemarks!.trim()},
                            if (v.vaginaRemarks?.trim().isNotEmpty == true)
                              {'label': 'Vagina', 'val': v.vaginaRemarks!.trim()},
                            if (v.cervixRemarks?.trim().isNotEmpty == true)
                              {'label': 'Cervix', 'val': v.cervixRemarks!.trim()},
                            if (v.uterusRemarks?.trim().isNotEmpty == true)
                              {'label': 'Uterus', 'val': v.uterusRemarks!.trim()},
                          ]),
                        ],

                        const SizedBox(height: 16),

                        // Section 3: POP Staging
                        _buildSectionHeader('3. Pelvic Organ Prolapse Staging (पाठेघर खस्ने अवस्था - Station 2 & 4)'),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF8FAFC),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: const Color(0xFFE2E8F0)),
                          ),
                          child: Row(
                            children: [
                              Expanded(child: _buildPopBox('Anterior (अगाडि)', v?.popAnteriorStage != null ? 'Stage ${v!.popAnteriorStage}' : 'N/A')),
                              const SizedBox(width: 4),
                              Expanded(child: _buildPopBox('Middle (बीचको)', v?.popMiddleStage != null ? 'Stage ${v!.popMiddleStage}' : 'N/A')),
                              const SizedBox(width: 4),
                              Expanded(child: _buildPopBox('Posterior (पछाडि)', v?.popPosteriorStage != null ? 'Stage ${v!.popPosteriorStage}' : 'N/A')),
                              const SizedBox(width: 4),
                              Expanded(
                                child: _buildPopBox(
                                  'Overall Highest',
                                  v?.highestPopStage != null ? 'Stage ${v!.highestPopStage}' : 'N/A',
                                  isHighlight: true,
                                ),
                              ),
                            ],
                          ),
                        ),

                        const SizedBox(height: 16),

                        // Section 4: Diagnoses & Management
                        _buildSectionHeader('4. Diagnoses & Management (निदान तथा उपचार)'),
                        if ((v?.diagnoses ?? p.diagnoses).isNotEmpty)
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: (v?.diagnoses ?? p.diagnoses)
                                .map((d) => Chip(
                                      label: Text(d, style: const TextStyle(fontSize: 11)),
                                      backgroundColor: const Color(0xFFE0F2FE),
                                    ))
                                .toList(),
                          )
                        else
                          const Text('No diagnoses specified.', style: TextStyle(fontSize: 12, color: Color(0xFF64748B))),

                        if ((v?.counseling ?? p.counseling).isNotEmpty) ...[
                          const SizedBox(height: 10),
                          const Text('Specific Counseling (विशेष परामर्श):', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF334155))),
                          const SizedBox(height: 4),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: (v?.counseling ?? p.counseling)
                                .map((c) => Chip(
                                      label: Text(c, style: const TextStyle(fontSize: 11)),
                                      backgroundColor: const Color(0xFFECFDF5),
                                      visualDensity: VisualDensity.compact,
                                    ))
                                .toList(),
                          ),
                        ],

                        const SizedBox(height: 10),

                        Builder(
                          builder: (context) {
                            final pType = (v?.pessaryType ?? p.pessaryType)?.trim() ?? '';
                            final pSizeRaw = (v?.pessarySize ?? p.pessarySize)?.trim() ?? '';
                            final pSizeFormatted = pSizeRaw.isNotEmpty
                                ? ClinicalConstants.formatPessarySize(pSizeRaw)
                                : '';
                            final pessaryDisplay = (pType.isNotEmpty || pSizeFormatted.isNotEmpty)
                                ? () {
                                    final effType = pType.isNotEmpty ? pType : 'Ring';
                                    return pSizeFormatted.isNotEmpty ? '$effType ($pSizeFormatted)' : effType;
                                  }()
                                : 'None';

                            final normalizedRef = ClinicalConstants.normalizeSurgicalReferral(
                              v?.surgicalReferral ?? p.surgicalReferral,
                            );

                            final followUpDest = v?.followUpDestination?.trim() ?? '';
                            final followUpDisplay = followUpDest.isNotEmpty
                                ? followUpDest
                                : (v != null && v.followUpNeeded == false
                                    ? 'No follow up needed'
                                    : 'Not recorded');

                            final doctorList = (v?.attendingDoctorNames.isNotEmpty == true)
                                ? v!.attendingDoctorNames
                                : (v?.primaryDoctorName?.trim().isNotEmpty == true
                                    ? [v!.primaryDoctorName!.trim()]
                                    : (p.attendingDoctorNames.isNotEmpty
                                        ? p.attendingDoctorNames
                                        : (p.primaryDoctorName?.trim().isNotEmpty == true
                                            ? [p.primaryDoctorName!.trim()]
                                            : const <String>[])));
                            final nurseList = (v?.attendingNurseNames.isNotEmpty == true)
                                ? v!.attendingNurseNames
                                : (v?.primaryNurseName?.trim().isNotEmpty == true
                                    ? [v!.primaryNurseName!.trim()]
                                    : (p.attendingNurseNames.isNotEmpty
                                        ? p.attendingNurseNames
                                        : (p.primaryNurseName?.trim().isNotEmpty == true
                                            ? [p.primaryNurseName!.trim()]
                                            : const <String>[])));

                            return _buildInfoGrid([
                              {'label': 'Pessary Fitted', 'val': pessaryDisplay},
                              {'label': 'Surgical Referral', 'val': normalizedRef ?? 'None'},
                              {'label': 'Follow-Up', 'val': followUpDisplay},
                              if (doctorList.isNotEmpty)
                                {
                                  'label': 'Examining Doctor',
                                  'val': doctorList.map((d) => DoctorProfile.parse(d).displayName).join(', '),
                                },
                              if (nurseList.isNotEmpty)
                                {
                                  'label': 'Attending Nurse',
                                  'val': nurseList.map((n) => NurseProfile.stripPrefixes(n).trim()).where((n) => n.isNotEmpty).join(', '),
                                },
                            ]);
                          },
                        ),

                        ...() {
                          final realMeds = (v != null
                                  ? v.uniqueAllMedications
                                  : ClinicalConstants.combineUniqueMedications(p.medications, p.customMedication))
                              .where(ReportingRepository.isRealMedication)
                              .toList();
                          if (realMeds.isEmpty) return const <Widget>[];
                          return <Widget>[
                            const SizedBox(height: 10),
                            const Text('Dispensed Medications:', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF334155))),
                            const SizedBox(height: 4),
                            ...realMeds.map((m) => Text('• $m', style: const TextStyle(fontSize: 12, color: Color(0xFF475569)))),
                          ];
                        }(),

                        if (v != null &&
                            ((v.outtakeNotes?.trim().isNotEmpty ?? false) ||
                                (v.followUpNotes?.trim().isNotEmpty ?? false))) ...[
                          const SizedBox(height: 10),
                          const Text('Clinical / Outtake Notes (Station 6):', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF334155))),
                          const SizedBox(height: 4),
                          Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF8FAFC),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: const Color(0xFFE2E8F0)),
                            ),
                            child: Text(
                              v.outtakeNotes?.trim().isNotEmpty == true
                                  ? v.outtakeNotes!.trim()
                                  : v.followUpNotes!.trim(),
                              style: const TextStyle(fontSize: 12, color: Color(0xFF334155)),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
          ),

          // Bottom Action
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white,
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.05),
                  blurRadius: 8,
                  offset: const Offset(0, -2),
                ),
              ],
            ),
            child: SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppTheme.brandPurple,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                icon: const Icon(Icons.picture_as_pdf_rounded, size: 20),
                label: const Text(
                  'Download Individual Dossier PDF (पिडिएफ डाउनलोड)',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
                ),
                onPressed: widget.onExportPdf,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSectionHeader(String title) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        title,
        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: AppTheme.brandPurple),
      ),
    );
  }

  Widget _buildInfoGrid(List<Map<String, String>> items) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Wrap(
        spacing: 16,
        runSpacing: 10,
        children: items.map((it) {
          return SizedBox(
            width: 140,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(it['label']!, style: const TextStyle(fontSize: 10.5, color: Color(0xFF64748B))),
                const SizedBox(height: 2),
                Text(
                  it['val']!,
                  style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold, color: Color(0xFF1E293B)),
                ),
              ],
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildPopBox(String label, String value, {bool isHighlight = false}) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 10.5, color: Color(0xFF64748B)),
        ),
        const SizedBox(height: 3),
        Container(
          width: double.infinity,
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
          decoration: BoxDecoration(
            color: isHighlight ? AppTheme.brandPurple : const Color(0xFFE2E8F0),
            borderRadius: BorderRadius.circular(6),
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              maxLines: 1,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.bold,
                color: isHighlight ? Colors.white : const Color(0xFF1E293B),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _DashboardPatientSearchBar extends StatefulWidget {
  final bool canSearch;
  final String? effectiveCampId;

  const _DashboardPatientSearchBar({
    required this.canSearch,
    required this.effectiveCampId,
  });

  @override
  State<_DashboardPatientSearchBar> createState() =>
      _DashboardPatientSearchBarState();
}

class _DashboardPatientSearchBarState extends State<_DashboardPatientSearchBar> {
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _openPatientRoll({String? query}) {
    final trimmed = query?.trim();
    FocusScope.of(context).unfocus();
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => PatientListView(
          initialQuery: (trimmed != null && trimmed.isNotEmpty) ? trimmed : null,
          campId: widget.effectiveCampId,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final hasQuery = _controller.text.trim().isNotEmpty;
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: Color(0xFFE2E8F0)),
      ),
      color: Colors.white,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12.0, vertical: 4.0),
        child: Row(
          children: [
            const Icon(Icons.search_rounded, color: AppTheme.primaryTeal, size: 20),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                key: const ValueKey('dashboard_patient_search_field'),
                controller: _controller,
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  hintText: 'Search Name, Mobile, or Patient ID...',
                  hintStyle: const TextStyle(fontSize: 13, color: Color(0xFF94A3B8)),
                  border: InputBorder.none,
                  suffixIcon: hasQuery
                      ? IconButton(
                          icon: const Icon(Icons.close_rounded, size: 18, color: Color(0xFF94A3B8)),
                          tooltip: 'Clear Search',
                          onPressed: () {
                            _controller.clear();
                            setState(() {});
                          },
                        )
                      : null,
                ),
                onChanged: (_) => setState(() {}),
                onSubmitted: (query) {
                  if (query.trim().isNotEmpty && widget.canSearch) {
                    _openPatientRoll(query: query);
                  }
                },
              ),
            ),
            const SizedBox(width: 6),
            ElevatedButton(
              key: const ValueKey('dashboard_patient_search_btn'),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.primaryTeal,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              onPressed: () {
                if (hasQuery && widget.canSearch) {
                  _openPatientRoll(query: _controller.text);
                } else {
                  _openPatientRoll();
                }
              },
              child: Text(
                hasQuery ? 'Search' : 'Patient Roll',
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
