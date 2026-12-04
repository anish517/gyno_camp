import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gyno_camp/core/theme/app_theme.dart';
import 'package:gyno_camp/models/camp_model.dart';
import 'package:gyno_camp/models/ocr_scan_result_model.dart';
import 'package:gyno_camp/models/sync_payload_model.dart';
import 'package:gyno_camp/repositories/ocr_repository.dart';
import 'package:gyno_camp/repositories/sync_repository.dart';
import 'package:gyno_camp/viewmodels/camp_viewmodel.dart';
import 'package:gyno_camp/viewmodels/ocr_scan_viewmodel.dart';
import 'package:gyno_camp/viewmodels/sync_viewmodel.dart';
import 'package:gyno_camp/views/scanner/form_scan_view.dart';
import 'package:material_ui/material_ui.dart';

const String _pngP1B64 =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==';
final Uint8List _pngP2Bytes = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
);

class _InMemoryConflictOcrRepository implements IOcrRepository {
  final List<OfflineScanQueueItem> items;
  int extractCalledCount = 0;

  _InMemoryConflictOcrRepository(this.items);

  @override
  Future<List<OfflineScanQueueItem>> getOfflineScanQueue({String? campId}) async {
    if (campId == null || campId.isEmpty || campId == 'all') {
      return List<OfflineScanQueueItem>.from(items);
    }
    return items.where((i) => i.campId == campId).toList();
  }

  @override
  Future<OcrScanResultModel> extractQueuedOfflineItem(
    OfflineScanQueueItem item,
  ) async {
    extractCalledCount++;
    throw const FormPageVerificationException(
      code: 'DUPLICATE_PAGE',
      message: 'Should not call extractQueuedOfflineItem for photo conflicts',
    );
  }

  @override
  Future<OfflineScanQueueItem?> updateOfflineScanQueueItemPhotos({
    required String id,
    Uint8List? page1Bytes,
    String? page1Path,
    Uint8List? page2Bytes,
    String? page2Path,
    String? patientTokenHint,
    String? intakeDateHint,
    bool clearErrorAndResetToPending = true,
  }) async {
    final idx = items.indexWhere((i) => i.id == id);
    if (idx == -1) return null;
    final cur = items[idx];
    final updated = OfflineScanQueueItem(
      id: cur.id,
      campId: cur.campId,
      campCode: cur.campCode,
      page1ImageBase64:
          page1Bytes != null ? base64Encode(page1Bytes) : cur.page1ImageBase64,
      page1ImagePath: page1Path ?? cur.page1ImagePath,
      page2ImageBase64:
          page2Bytes != null ? base64Encode(page2Bytes) : cur.page2ImageBase64,
      page2ImagePath: page2Path ?? cur.page2ImagePath,
      patientTokenHint:
          (patientTokenHint != null && patientTokenHint.isNotEmpty)
              ? patientTokenHint
              : cur.patientTokenHint,
      intakeDateHint: (intakeDateHint != null && intakeDateHint.isNotEmpty)
          ? intakeDateHint
          : cur.intakeDateHint,
      status: clearErrorAndResetToPending ? 'pending' : cur.status,
      reviewStatus: cur.reviewStatus,
      errorMessage: clearErrorAndResetToPending ? null : cur.errorMessage,
      createdByUserId: cur.createdByUserId,
      createdByUserName: cur.createdByUserName,
      createdByUserRole: cur.createdByUserRole,
      deviceId: cur.deviceId,
      tenantId: cur.tenantId,
      createdAt: cur.createdAt,
      updatedAt: DateTime(2026, 12, 4, 10, 0),
    );
    items[idx] = updated;
    return updated;
  }

  @override
  Future<void> swapOfflineQueueItemPages(String id) async {
    final idx = items.indexWhere((i) => i.id == id);
    if (idx == -1) return;
    final cur = items[idx];
    items[idx] = OfflineScanQueueItem(
      id: cur.id,
      campId: cur.campId,
      campCode: cur.campCode,
      page1ImageBase64: cur.page2ImageBase64,
      page1ImagePath: cur.page2ImagePath,
      page2ImageBase64: cur.page1ImageBase64,
      page2ImagePath: cur.page1ImagePath,
      patientTokenHint: cur.patientTokenHint,
      intakeDateHint: cur.intakeDateHint,
      status: (cur.status == 'conflict' || cur.status == 'failed')
          ? 'pending'
          : cur.status,
      reviewStatus: cur.reviewStatus,
      createdByUserId: cur.createdByUserId,
      createdByUserName: cur.createdByUserName,
      createdByUserRole: cur.createdByUserRole,
      deviceId: cur.deviceId,
      tenantId: cur.tenantId,
      createdAt: cur.createdAt,
      updatedAt: DateTime(2026, 12, 4, 10, 0),
    );
  }

  @override
  Future<void> deleteOfflineScanQueueItem(String id) async {
    items.removeWhere((i) => i.id == id);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _NoOpSyncRepository implements ISyncRepository {
  @override
  Future<Map<String, int>> getPendingCounts() async => {
        'patients': 0,
        'visits': 0,
        'offline_scans': 0,
        'deletions': 0,
        'total': 0,
      };

  @override
  Future<DateTime?> getLastSyncedAt() async => null;

  @override
  Future<List<SyncHistoryItem>> getSyncHistory() async => const [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets(
    'FormScanView displays repair banner, Editing Above badge, Update button, in-place save, and Cancel Repair flow',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final conflictItem = OfflineScanQueueItem(
        id: 'dup-conflict-1',
        campId: 'camp-04',
        campCode: '4',
        page1ImageBase64: _pngP1B64,
        page2ImageBase64: _pngP1B64,
        patientTokenHint: '01267',
        status: 'conflict',
        errorMessage:
            'Duplicate page detected: both uploaded images are Page 1 (Front) (Form #01267). Please replace one slot with Page 2 (Back).',
        createdByUserId: 'usr-1',
        createdByUserName: 'Staff',
        createdByUserRole: 'DATA_TAKER',
        deviceId: 'dev-1',
        createdAt: DateTime(2026, 12, 3, 14, 0),
        updatedAt: DateTime(2026, 12, 3, 14, 5),
      );

      final fakeRepo = _InMemoryConflictOcrRepository([conflictItem]);
      final activeCamp = CampModel(
        id: 'camp-04',
        campCode: '4',
        name: 'Fikkal Camp',
        district: 'Sindhuli',
        municipality: 'Fikkal',
        province: 'Bagmati',
        ward: '01',
        venue: 'Fikkal Health Post',
        startDate: DateTime(2026, 12, 1),
        endDate: DateTime(2026, 12, 3),
        status: CampStatus.open,
        createdAt: DateTime(2026, 12, 1),
      );

      final container = ProviderContainer(
        overrides: [
          syncRepositoryProvider.overrideWithValue(_NoOpSyncRepository()),
          ocrRepositoryProvider.overrideWithValue(fakeRepo),
          ocrScanProvider.overrideWith(
            (ref) => OcrScanViewModel(repository: fakeRepo),
          ),
        ],
      );
      addTearDown(container.dispose);

      container.read(campStateProvider.notifier).state = CampState(
        camps: [activeCamp],
        activeCamp: activeCamp,
      );

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const FormScanView(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final resolveBtn = find.byKey(
        const ValueKey('review_single_queue_btn_dup-conflict-1'),
      );
      expect(resolveBtn, findsOneWidget);
      expect(
        find.byKey(const ValueKey('sync_single_queue_btn_dup-conflict-1')),
        findsNothing,
      );

      // Tap Resolve on the red DUPLICATE_PAGE conflict card -> 0 Gemini calls
      await tester.ensureVisible(resolveBtn);
      await tester.tap(resolveBtn);
      await tester.pumpAndSettle();

      expect(fakeRepo.extractCalledCount, 0);
      expect(
        find.byKey(const ValueKey('conflict_repair_banner')),
        findsOneWidget,
      );
      expect(find.text('Repairing Conflicted Queued Scan'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('conflict_repair_message')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('editing_above_badge_dup-conflict-1')),
        findsOneWidget,
      );
      expect(find.text('Editing Above'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('save_repaired_conflict_btn')),
        findsOneWidget,
      );
      expect(
        find.text('Update Queued Scan & Clear Conflict'),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('swap_capture_pages_btn')),
        findsOneWidget,
      );

      // Replace Slot 2 and tap Update Queued Scan & Clear Conflict
      await container.read(ocrScanProvider.notifier).stageCapturedImages(
            page2Bytes: _pngP2Bytes,
            page2Path: '01267_page2.png',
            campId: 'camp-04',
            campCode: '4',
          );
      await tester.pumpAndSettle();

      final updateBtn = find.byKey(
        const ValueKey('save_repaired_conflict_btn'),
      );
      await tester.ensureVisible(updateBtn);
      await tester.tap(updateBtn);
      await tester.pumpAndSettle();

      // Queue stays at 1 item and status resets from CONFLICT -> PENDING
      expect(
        find.byKey(const ValueKey('conflict_repair_banner')),
        findsNothing,
      );
      expect(find.text('Locally Stored Offline Scans (1)'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('sync_single_queue_btn_dup-conflict-1')),
        findsOneWidget,
      );
      expect(
        container.read(ocrScanProvider).pendingOfflineQueue.single.status,
        'pending',
      );
      expect(
        container.read(ocrScanProvider).pendingOfflineQueue.single.errorMessage,
        isNull,
      );

      // Simulate another conflict on the same item to verify Cancel Repair button
      fakeRepo.items[0] = fakeRepo.items[0].copyWith(
        status: 'conflict',
        errorMessage: 'Form Number mismatch: Form #01267 vs #01268.',
      );
      await container
          .read(ocrScanProvider.notifier)
          .loadOfflineQueue(campId: 'camp-04');
      await tester.pumpAndSettle();

      await tester.ensureVisible(resolveBtn);
      await tester.tap(resolveBtn);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('conflict_repair_banner')),
        findsOneWidget,
      );

      final cancelBtn = find.byKey(
        const ValueKey('cancel_conflict_repair_btn'),
      );
      await tester.ensureVisible(cancelBtn);
      await tester.tap(cancelBtn);
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('conflict_repair_banner')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('editing_above_badge_dup-conflict-1')),
        findsNothing,
      );
      expect(
        container.read(ocrScanProvider).isRepairingOfflineQueueItem,
        isFalse,
      );
    },
  );
}
