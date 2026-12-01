import 'dart:convert';
import 'dart:typed_data';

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
  return (
    base64: base64Encode(bytes),
    managedPath: originalPath,
    mimeType: isPng ? 'image/png' : 'image/jpeg',
  );
}

Future<Uint8List?> readPhotoFileBytesImpl(String filePath) async => null;

Future<void> deleteManagedPhotoFileImpl(
  String filePath, {
  String? directoryOverride,
}) async {}
