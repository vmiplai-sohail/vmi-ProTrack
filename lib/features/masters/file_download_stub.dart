import 'dart:typed_data';

Future<bool> downloadBytesFile({
  required String filename,
  required Uint8List bytes,
  required String mimeType,
}) async {
  // Non-web fallback handled by native share/save in future APK stage.
  return false;
}
