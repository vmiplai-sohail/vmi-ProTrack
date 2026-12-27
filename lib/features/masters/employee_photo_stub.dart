import 'dart:typed_data';

class CompressedEmployeePhoto {
  const CompressedEmployeePhoto({
    required this.bytes,
    required this.mimeType,
    required this.extension,
  });

  final Uint8List bytes;
  final String mimeType;
  final String extension;
}

Future<CompressedEmployeePhoto?> compressEmployeePhotoBytes(Uint8List raw) async =>
    null;

Future<CompressedEmployeePhoto?> captureEmployeePhotoFromCamera({
  bool useFrontCamera = true,
}) async =>
    null;

bool isValidEmployeePhotoBytes(Uint8List bytes) {
  if (bytes.length < 12 || bytes.length > 153600) return false;
  // JPEG magic: FF D8 FF
  final isJpeg = bytes[0] == 0xFF && bytes[1] == 0xD8 && bytes[2] == 0xFF;
  // WebP magic: RIFF....WEBP
  final isWebp = bytes[0] == 0x52 &&
      bytes[1] == 0x49 &&
      bytes[2] == 0x46 &&
      bytes[3] == 0x46 &&
      bytes[8] == 0x57 &&
      bytes[9] == 0x45 &&
      bytes[10] == 0x42 &&
      bytes[11] == 0x50;
  return isJpeg || isWebp;
}
