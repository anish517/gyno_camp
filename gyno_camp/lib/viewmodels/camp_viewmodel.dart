import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/services/session_service.dart';
import '../models/camp_model.dart';
import '../models/user_model.dart';
import '../repositories/camp_repository.dart';
import 'auth_viewmodel.dart';

class CampState {
  final List<CampModel> camps;
  final CampModel? activeCamp; // Current open camp for data entry
  final CampModel? selectedCamp;
  final DefaultCampRoster? defaultRoster;
  final String? nextAutoCampCode;
  final bool isLoading;
  final String? errorMessage;

  const CampState({
    this.camps = const [],
    this.activeCamp,
    this.selectedCamp,
    this.defaultRoster,
    this.nextAutoCampCode,
    this.isLoading = false,
    this.errorMessage,
  });

  bool get hasActiveCamp => activeCamp != null;

  /// Resolves the sticky default camp roster (explicitly persisted in metadata
  /// or derived from the most recently created camp with doctors/nurses/staff).
  DefaultCampRoster? get effectiveDefaultRoster =>
      defaultRoster ?? DefaultCampRoster.deriveFromCamps(camps);

  /// Resolves the next auto-increment camp code (starting at 1), honoring the
  /// dedicated persisted counter when loaded and skipping any occupied code.
  String get effectiveNextCampCode {
    final startFrom = int.tryParse((nextAutoCampCode ?? '').trim()) ?? 1;
    return CampRepository.computeNextAutoCampCode(
      startFrom: startFrom,
      existingCampCodes: camps.map((c) => c.campCode),
    );
  }

  CampState copyWith({
    List<CampModel>? camps,
    CampModel? activeCamp,
    CampModel? selectedCamp,
    DefaultCampRoster? defaultRoster,
    String? nextAutoCampCode,
    bool? isLoading,
    String? errorMessage,
    bool clearActiveCamp = false,
    bool clearError = false,
  }) {
    return CampState(
      camps: camps ?? this.camps,
      activeCamp: clearActiveCamp ? null : (activeCamp ?? this.activeCamp),
      selectedCamp: selectedCamp ?? this.selectedCamp,
      defaultRoster: defaultRoster ?? this.defaultRoster,
      nextAutoCampCode: nextAutoCampCode ?? this.nextAutoCampCode,
      isLoading: isLoading ?? this.isLoading,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

class CampViewModel extends StateNotifier<CampState> {
  final ICampRepository _campRepository;

  CampViewModel(this._campRepository) : super(const CampState()) {
    loadCamps();
  }

  Future<DefaultCampRoster?> _resolveDefaultRoster(List<CampModel> camps) async {
    final repo = _campRepository;
    if (repo is IDefaultCampRosterRepository) {
      final stored = await (repo as IDefaultCampRosterRepository).getDefaultCampRoster();
      if (stored != null) {
        return stored;
      }
    }
    return DefaultCampRoster.deriveFromCamps(camps);
  }

  Future<String> _resolveNextCampCode(List<CampModel> camps) async {
    final repo = _campRepository;
    if (repo is ICampCodeSequenceRepository) {
      return await (repo as ICampCodeSequenceRepository).getNextCampCode();
    }
    return CampRepository.computeNextAutoCampCode(
      startFrom: 1,
      existingCampCodes: camps.map((c) => c.campCode),
    );
  }

  Future<void> loadCamps({bool silent = false}) async {
    if (!silent) {
      state = state.copyWith(isLoading: true, clearError: true);
    }
    try {
      final camps = await _campRepository.getAllCamps();
      final resolvedDefaultRoster = await _resolveDefaultRoster(camps);
      final resolvedNextCampCode = await _resolveNextCampCode(camps);

      // ── Active camp resolution (stable across syncs) ───────────────────
      // Priority 1: the camp the user explicitly chose (saved in session).
      //   This prevents sync from flipping the live station every 5 seconds
      //   just because a background update changed a camp's updatedAt.
      // Priority 2: the most recently CREATED open camp (first-time fallback).
      CampModel? active;
      final openCamps = camps.where((c) => c.status == CampStatus.open).toList();

      if (openCamps.isNotEmpty && SessionService.current != null) {
        final savedCampId = SessionService.current!.getSavedActiveCampId();
        if (savedCampId != null) {
          // Honour the user's explicit choice if it is still open
          final saved = openCamps.where((c) => c.id == savedCampId).toList();
          if (saved.isNotEmpty) active = saved.first;
        }
      }

      // Fallback: pick the most recently CREATED open camp (stable — createdAt never changes)
      if (active == null && openCamps.isNotEmpty) {
        active = openCamps.reduce((a, b) {
          final aTime = a.createdAt.toUtc();
          final bTime = b.createdAt.toUtc();
          return bTime.isAfter(aTime) ? b : a;
        });
      }

      if (active != null) {
        await SessionService.current?.saveActiveCampId(active.id);
      } else {
        await SessionService.current?.clearActiveCampId();
      }

      if (!mounted) return;
      state = state.copyWith(
        camps: camps,
        activeCamp: active,
        clearActiveCamp: active == null,
        defaultRoster: resolvedDefaultRoster,
        nextAutoCampCode: resolvedNextCampCode,
        selectedCamp: state.selectedCamp != null
            ? camps.firstWhere((c) => c.id == state.selectedCamp!.id, orElse: () => active ?? (camps.isNotEmpty ? camps.first : state.selectedCamp!))
            : (active ?? (camps.isNotEmpty ? camps.first : null)),
        isLoading: false,
      );
    } catch (e) {
      if (!mounted) return;
      state = state.copyWith(
        isLoading: false,
        errorMessage: 'Failed to load camps: $e',
      );
    }
  }

  /// Selects a camp for inspection/editing in the UI.
  /// Does NOT change activeCamp — multiple camps can be open simultaneously.
  void selectCamp(CampModel camp) {
    state = state.copyWith(selectedCamp: camp);
    // If the selected camp is open, promote it to activeCamp
    // so that patient registration defaults to this camp.
    if (camp.status == CampStatus.open) {
      state = state.copyWith(activeCamp: camp);
      SessionService.current?.saveActiveCampId(camp.id);
    }
  }

  /// Explicitly sets the active camp (e.g. after opening from the dialog).
  void setActiveCamp(CampModel camp) {
    state = state.copyWith(
      activeCamp: camp.status == CampStatus.open ? camp : state.activeCamp,
      selectedCamp: camp,
      clearActiveCamp: camp.status != CampStatus.open && state.activeCamp?.id == camp.id,
    );
    if (camp.status == CampStatus.open) {
      SessionService.current?.saveActiveCampId(camp.id);
    }
  }

  Future<bool> createCamp(CampModel camp, {required String adminUserId, required String deviceId}) async {
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      final created = await _campRepository.createCamp(
        camp,
        createdByUserId: adminUserId,
        deviceId: deviceId,
      );
      if (!mounted) return false;
      if (created.status == CampStatus.open) {
        await SessionService.current?.saveActiveCampId(created.id);
      }
      await loadCamps();
      if (mounted) {
        state = state.copyWith(selectedCamp: created);
      }
      return true;
    } catch (e) {
      if (!mounted) return false;
      state = state.copyWith(isLoading: false, errorMessage: 'Create camp failed: $e');
      return false;
    }
  }

  Future<bool> openCamp(String campId, {required String adminUserId, required String deviceId}) async {
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      final success = await _campRepository.openCamp(
        campId,
        adminUserId: adminUserId,
        deviceId: deviceId,
      );
      if (success) {
        // ✅ BUG FIX: Save the newly-opened camp's ID to session BEFORE loadCamps().
        // loadCamps() resolves activeCamp from the saved session ID. Without this,
        // the session might still point to a different camp, causing the wrong
        // camp to become active (or the newly-opened camp appearing briefly closed).
        await SessionService.current?.saveActiveCampId(campId);
        await loadCamps();
        return true;
      }
      if (!mounted) return false;
      state = state.copyWith(isLoading: false, errorMessage: 'Unable to open camp.');
      return false;
    } catch (e) {
      if (!mounted) return false;
      state = state.copyWith(isLoading: false, errorMessage: 'Open camp error: $e');
      return false;
    }
  }

  Future<bool> closeCamp(String campId, {required String adminUserId, required String deviceId}) async {
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      final success = await _campRepository.closeCamp(
        campId,
        adminUserId: adminUserId,
        deviceId: deviceId,
      );
      if (success) {
        if (SessionService.current?.getSavedActiveCampId() == campId) {
          await SessionService.current?.clearActiveCampId();
        }
        await loadCamps();
        return true;
      }
      if (!mounted) return false;
      state = state.copyWith(isLoading: false, errorMessage: 'Unable to close camp.');
      return false;
    } catch (e) {
      if (!mounted) return false;
      state = state.copyWith(isLoading: false, errorMessage: 'Close camp error: $e');
      return false;
    }
  }

  Future<bool> archiveCamp(String campId, {required String adminUserId, required String deviceId}) async {
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      final success = await _campRepository.archiveCamp(
        campId,
        adminUserId: adminUserId,
        deviceId: deviceId,
      );
      if (success) {
        if (SessionService.current?.getSavedActiveCampId() == campId) {
          await SessionService.current?.clearActiveCampId();
        }
        await loadCamps();
        return true;
      }
      if (!mounted) return false;
      state = state.copyWith(isLoading: false, errorMessage: 'Unable to archive camp.');
      return false;
    } catch (e) {
      if (!mounted) return false;
      state = state.copyWith(isLoading: false, errorMessage: 'Archive camp error: $e');
      return false;
    }
  }

  Future<bool> updateCamp(CampModel camp, {required String adminUserId, required String deviceId}) async {
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      final savedCamp = await _campRepository.updateCamp(
        camp,
        adminUserId: adminUserId,
        deviceId: deviceId,
      );
      if (!mounted) return true;
      // ✅ BUG FIX: Only replace the edited camp in the list.
      // Previously this also cascade-closed all OTHER open camps in memory, which:
      //   - Visually "closed" every other open camp the moment any camp was edited
      //   - Contradicted the repository rule: "Multiple camps can be open simultaneously"
      //   - They would bounce back to Open on the next loadCamps() from DB, causing
      //     the flickering Open→Closed→Open behavior seen in the UI.
      final updatedList = state.camps.map((c) {
        if (c.id == savedCamp.id) return savedCamp;
        return c; // ← leave all other camps untouched
      }).toList();
      final resolvedDefaultRoster = await _resolveDefaultRoster(updatedList);
      if (!mounted) {
        return true;
      }

      final wasActive = state.activeCamp?.id == savedCamp.id;
      final newActive = savedCamp.status == CampStatus.open
          ? savedCamp
          : (wasActive ? null : state.activeCamp);

      state = state.copyWith(
        camps: updatedList,
        isLoading: false,
        activeCamp: newActive,
        clearActiveCamp: newActive == null,
        defaultRoster: resolvedDefaultRoster,
        selectedCamp: state.selectedCamp?.id == savedCamp.id ? savedCamp : state.selectedCamp,
      );

      if (savedCamp.status == CampStatus.open) {
        await SessionService.current?.saveActiveCampId(savedCamp.id);
      } else if (wasActive) {
        await SessionService.current?.clearActiveCampId();
      }

      return true;
    } catch (e) {
      if (!mounted) return false;
      state = state.copyWith(isLoading: false, errorMessage: 'Update camp error: $e');
      return false;
    }
  }

  Future<bool> deleteCamp(String campId, {required String adminUserId, required String deviceId}) async {
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      final success = await _campRepository.deleteCamp(
        campId,
        adminUserId: adminUserId,
        deviceId: deviceId,
      );
      if (success) {
        if (SessionService.current?.getSavedActiveCampId() == campId) {
          await SessionService.current?.clearActiveCampId();
        }
        if (!mounted) return true;
        // ✅ Immediately remove from in-memory list so UI refreshes without DB round-trip
        final updatedList = state.camps.where((c) => c.id != campId).toList();
        state = state.copyWith(
          camps: updatedList,
          isLoading: false,
          clearActiveCamp: state.activeCamp?.id == campId,
          selectedCamp: state.selectedCamp?.id == campId
              ? (updatedList.isNotEmpty ? updatedList.first : null)
              : state.selectedCamp,
        );
        return true;
      }
      if (!mounted) return false;
      state = state.copyWith(isLoading: false, errorMessage: 'Unable to delete camp.');
      return false;
    } catch (e) {
      if (!mounted) return false;
      state = state.copyWith(isLoading: false, errorMessage: 'Delete camp error: $e');
      return false;
    }
  }

  Future<bool> assignStaff(String campId, List<String> staffIds, {required String adminUserId, required String deviceId}) async {
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      final success = await _campRepository.assignStaff(
        campId,
        staffIds,
        adminUserId: adminUserId,
        deviceId: deviceId,
      );
      if (success) {
        await loadCamps();
        return true;
      }
      if (!mounted) return false;
      state = state.copyWith(isLoading: false, errorMessage: 'Unable to assign staff.');
      return false;
    } catch (e) {
      if (!mounted) return false;
      state = state.copyWith(isLoading: false, errorMessage: 'Assign staff error: $e');
      return false;
    }
  }
}

final campRepositoryProvider = Provider<ICampRepository>((ref) {
  return CampRepository(enableCentralSync: true);
});

final campStateProvider = StateNotifierProvider<CampViewModel, CampState>((ref) {
  final repository = ref.watch(campRepositoryProvider);
  return CampViewModel(repository);
});

/// User-scoped active camp provider.
///
/// • SuperAdmin / DataAnalyst → same as [campStateProvider].activeCamp (all camps visible).
/// • DataTaker / staff → only open camps the user is explicitly assigned to
///   (via camp.assignedStaffIds OR user.assignedCampIds). Falls back to the
///   most recently created assigned open camp when no session-saved ID matches.
///
/// Using this provider instead of `campState.activeCamp` in Data-Taker views
/// prevents the "Access Restricted" banner that appeared when a globally
/// newer camp was auto-selected as the active one despite the staff not being
/// assigned to it.
final userActiveCampProvider = Provider<CampModel?>((ref) {
  final campState = ref.watch(campStateProvider);
  final user = ref.watch(authStateProvider).currentUser;

  // No camps loaded yet
  if (!campState.hasActiveCamp && campState.camps.isEmpty) return null;

  // Privileged roles (SuperAdmin / DataAnalyst) see the global active camp without restriction.
  // Staff Coordinators with explicit camp assignments default to their assigned camp first.
  final isGlobalAdmin = user == null ||
      user.isSuperAdmin ||
      user.role == UserRole.dataAnalyst;

  if (isGlobalAdmin) return campState.activeCamp;

  // Data Taker / assigned Staff: filter to open camps they are assigned to
  final assignedOpenCamps = campState.camps
      .where((c) =>
          c.status == CampStatus.open &&
          (c.isStaffAssigned(user.id) ||
              user.assignedCampIds.contains(c.id)))
      .toList();

  if (assignedOpenCamps.isEmpty) {
    return user.role == UserRole.staff ? campState.activeCamp : null;
  }

  // Honour session-saved camp ID if it is still in the assigned list
  final savedId = SessionService.current?.getSavedActiveCampId();
  if (savedId != null) {
    try {
      return assignedOpenCamps.firstWhere((c) => c.id == savedId);
    } catch (_) {}
  }

  // Fallback: most recently created assigned open camp (stable — createdAt never changes)
  return assignedOpenCamps.reduce((a, b) =>
      b.createdAt.toUtc().isAfter(a.createdAt.toUtc()) ? b : a);
});
