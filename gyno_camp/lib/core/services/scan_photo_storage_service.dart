import 'dart:convert';
import 'dart:typed_data';

import 'scan_photo_storage_stub.dart'
    if (dart.library.js_interop) 'scan_photo_storage_web.dart'
    if (dart.library.io) 'scan_photo_storage_io.dart' as impl;

/// Cross-platform persistent storage & compression helper for offline Yellow Form scans.
///
/// - **Android / iOS / Windows / Desktop:** Compresses large photos (> 450 KB)
///   off the UI thread to sharp <= 2048px JPEGs and stores them as persistent files
///   inside `<ApplicationDocumentsDirectory>/offline_scans/` so SQLite stays tiny
///   and 1,000+ scans consume < 2 MB of RAM in list views.
/// - **Web:** Uses browser-native Canvas JPEG compression (<= 2048px, quality 0.82)
///   before Base64 storage in IndexedDB/SQLite so large phone photos drop from
///   3–6 MB down to ~300–450 KB without freezing the browser thread.
class ScanPhotoStorageService {
  /// Optional directory override used in automated tests to verify real disk
  /// persistence and cleanup without relying on Flutter platform channels.
  static String? testDirectoryOverride;

  /// Persists a scan page image and returns either a managed disk file path
  /// (native platforms) or compressed Base64 (Web / test fallback without path_provider).
  static Future<({String? base64, String? managedPath, String mimeType})>
      persistScanPhoto({
    required String itemId,
    required int pageNumber,
    required Uint8List bytes,
    String? originalPath,
  }) {
    return impl.persistScanPhotoImpl(
      itemId: itemId,
      pageNumber: pageNumber,
      bytes: bytes,
      originalPath: originalPath,
      directoryOverride: testDirectoryOverride,
    );
  }

  /// Reads raw image bytes from either inline Base64 (Web / legacy SQLite rows)
  /// or a persistent disk file path (Android / iOS / Desktop).
  static Future<Uint8List?> readPhotoBytes({
    String? filePath,
    String? base64Data,
  }) async {
    if (base64Data != null && base64Data.isNotEmpty) {
      try {
        return base64Decode(base64Data);
      } catch (_) {}
    }
    if (filePath != null && filePath.trim().isNotEmpty) {
      return impl.readPhotoFileBytesImpl(filePath.trim());
    }
    return null;
  }

  /// Deletes a photo file ONLY if it is managed inside our `offline_scans` directory.
  /// Never touches user gallery photos or arbitrary filesystem paths.
  static Future<void> deleteManagedPhotoFile(String? filePath) async {
    if (filePath == null || filePath.trim().isEmpty) return;
    await impl.deleteManagedPhotoFileImpl(
      filePath.trim(),
      directoryOverride: testDirectoryOverride,
    );
  }

  /// Returns true if [filePath] resides inside our managed `offline_scans` folder.
  static bool isManagedPhotoPath(String? filePath) {
    if (filePath == null || filePath.trim().isEmpty) return false;
    final norm = filePath.replaceAll('\\', '/').toLowerCase();
    return norm.contains('/offline_scans/');
  }
}
