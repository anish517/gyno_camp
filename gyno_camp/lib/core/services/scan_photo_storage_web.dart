import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

const int _webCompressThresholdBytes = 450 * 1024; // 450 KB
const int _webMaxDimension = 2048;

Future<String?> _compressImageViaBrowserCanvas(
  Uint8List bytes,
  String inputMime,
) async {
  final blob = web.Blob(
    [bytes.toJS].toJS,
    web.BlobPropertyBag(type: inputMime),
  );
  final objectUrl = web.URL.createObjectURL(blob);
  final completer = Completer<String?>();
  final imageEl = web.HTMLImageElement();

  void finish(String? value) {
    if (!completer.isCompleted) {
      completer.complete(value);
    }
    try {
      web.URL.revokeObjectURL(objectUrl);
    } catch (_) {}
  }

  imageEl.onload = (web.Event _) {
    try {
      final origW = imageEl.naturalWidth;
      final origH = imageEl.naturalHeight;
      if (origW <= 0 || origH <= 0) {
        finish(null);
        return;
      }

      int targetW = origW;
      int targetH = origH;
      if (origW > _webMaxDimension || origH > _webMaxDimension) {
        if (origW >= origH) {
          targetW = _webMaxDimension;
          targetH = (origH * (_webMaxDimension / origW)).round().clamp(1, _webMaxDimension);
        } else {
          targetH = _webMaxDimension;
          targetW = (origW * (_webMaxDimension / origH)).round().clamp(1, _webMaxDimension);
        }
      }

      final canvas = web.HTMLCanvasElement()
        ..width = targetW
        ..height = targetH;
      final ctx = canvas.getContext('2d') as web.CanvasRenderingContext2D?;
      if (ctx == null) {
        finish(null);
        return;
      }
      ctx.fillStyle = '#FFFFFF'.toJS;
      ctx.fillRect(0, 0, targetW, targetH);
      ctx.drawImage(imageEl, 0, 0, targetW, targetH);

      final dataUrl = canvas.toDataURL('image/jpeg', 0.82.toJS);
      final commaIdx = dataUrl.indexOf(',');
      if (commaIdx > 0 && commaIdx + 1 < dataUrl.length) {
        finish(dataUrl.substring(commaIdx + 1));
      } else {
        finish(null);
      }
    } catch (_) {
      finish(null);
    }
  }.toJS;

  imageEl.onerror = (web.Event _) {
    finish(null);
  }.toJS;

  imageEl.src = objectUrl;
  return completer.future.timeout(
    const Duration(seconds: 5),
    onTimeout: () {
      finish(null);
      return null;
    },
  );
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
  final defaultMime = isPng ? 'image/png' : 'image/jpeg';

  if (bytes.length > _webCompressThresholdBytes) {
    final compressedB64 = await _compressImageViaBrowserCanvas(bytes, defaultMime);
    if (compressedB64 != null && compressedB64.isNotEmpty) {
      return (
        base64: compressedB64,
        managedPath: originalPath,
        mimeType: 'image/jpeg',
      );
    }
  }

  return (
    base64: base64Encode(bytes),
    managedPath: originalPath,
    mimeType: defaultMime,
  );
}

Future<Uint8List?> readPhotoFileBytesImpl(String filePath) async => null;

Future<void> deleteManagedPhotoFileImpl(
  String filePath, {
  String? directoryOverride,
}) async {}
