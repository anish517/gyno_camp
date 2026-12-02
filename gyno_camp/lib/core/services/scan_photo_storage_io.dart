import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

const int _nativeCompressThresholdBytes = 450 * 1024; // 450 KB
const int _nativeMaxDimension = 2048;

Uint8List? _compressNativeScanPhotoIsolate(Uint8List bytes) {
  try {
    final rawDecoded = img.decodeImage(bytes);
    if (rawDecoded == null) return null;
    // Bake EXIF orientation into pixels before resizing/re-encoding so portrait
    // Android/iOS camera scans never lose orientation and rotate 90/180/270 deg.
    final decoded = img.bakeOrientation(rawDecoded);
    final img.Image target =
        (decoded.width > _nativeMaxDimension || decoded.height > _nativeMaxDimension)
            ? img.copyResize(
                decoded,
                width: decoded.width >= decoded.height ? _nativeMaxDimension : null,
                height: decoded.height > decoded.width ? _nativeMaxDimension : null,
              )
            : decoded;
    var jpg = Uint8List.fromList(img.encodeJpg(target, quality: 82));
    if (jpg.length > 850 * 1024) {
      jpg = Uint8List.fromList(img.encodeJpg(target, quality: 74));
    }
    return jpg;
  } catch (_) {
    return null;
  }
}

Future<Directory?> _resolveOfflineScansDir({String? directoryOverride}) async {
  try {
    final basePath = (directoryOverride != null && directoryOverride.trim().isNotEmpty)
        ? directoryOverride.trim()
        : (await getApplicationDocumentsDirectory()).path;
    final dir = Directory(p.join(basePath, 'offline_scans'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  } catch (e) {
    if (kDebugMode) {
      debugPrint('[ScanPhotoStorage] Persistent dir unavailable, falling back to SQLite Base64: $e');
    }
    return null;
  }
}

Future<({String? base64, String? managedPath, String mimeType})>
    persistScanPhotoImpl({
  required String itemId,
  required int pageNumber,
  required Uint8List bytes,
  String? originalPath,
  String? directoryOverride,
}) async {
  final isPng = bytes.length > 4 &&
      bytes[0] == 0x89 &&
      bytes[1] == 0x50 &&
      bytes[2] == 0x4E &&
      bytes[3] == 0x47;
  var outputBytes = bytes;
  var mimeType = isPng ? 'image/png' : 'image/jpeg';

  if (bytes.length > _nativeCompressThresholdBytes) {
    try {
      final compressed = await compute(_compressNativeScanPhotoIsolate, bytes)
          .timeout(const Duration(seconds: 6), onTimeout: () => null);
      if (compressed != null && compressed.isNotEmpty) {
        outputBytes = compressed;
        mimeType = 'image/jpeg';
      }
    } catch (_) {}
  }

  final dir = await _resolveOfflineScansDir(directoryOverride: directoryOverride);
  if (dir != null) {
    try {
      final safeId = itemId.replaceAll(RegExp(r'[^A-Za-z0-9_\-]'), '_');
      final ext = mimeType == 'image/png' ? 'png' : 'jpg';
      final filePath = p.join(dir.path, '${safeId}_p$pageNumber.$ext');
      final file = File(filePath);
      await file.writeAsBytes(outputBytes, flush: true);
      return (base64: null, managedPath: file.path, mimeType: mimeType);
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[ScanPhotoStorage] Disk write failed, falling back to Base64: $e');
      }
    }
  }

  return (
    base64: base64Encode(outputBytes),
    managedPath: originalPath,
    mimeType: mimeType,
  );
}

Future<Uint8List?> readPhotoFileBytesImpl(String filePath) async {
  try {
    final file = File(filePath);
    if (!await file.exists()) return null;
    final bytes = await file.readAsBytes();
    return bytes.isNotEmpty ? bytes : null;
  } catch (_) {
    return null;
  }
}

Future<void> deleteManagedPhotoFileImpl(
  String filePath, {
  String? directoryOverride,
}) async {
  try {
    final norm = filePath.replaceAll('\\', '/').toLowerCase();
    if (!norm.contains('/offline_scans/')) return;
    final file = File(filePath);
    if (await file.exists()) {
      await file.delete();
    }
  } catch (_) {}
}
