/// Validates real file magic bytes for Engineering Drawings & SOPs.
/// Strictly permits PNG, JPEG, and PDF; rejects TIFF (.tif/.tiff) and spoofed files.
library;

import 'dart:typed_data';

class ValidatedFileType {
  const ValidatedFileType({required this.mimeType, required this.extension});
  final String mimeType;
  final String extension;
}

class DrawingFileValidator {
  const DrawingFileValidator._();

  static ({ValidatedFileType? file, String? error}) validate(
    Uint8List bytes,
    String filename,
  ) {
    final lower = filename.trim().toLowerCase();
    if (bytes.length < 8) {
      return (file: null, error: 'File is empty or corrupted.');
    }
    // Check for TIFF magic bytes (II*\0 or MM\0*)
    final isTiffLe = bytes[0] == 0x49 && bytes[1] == 0x49 && bytes[2] == 0x2A && bytes[3] == 0x00;
    final isTiffBe = bytes[0] == 0x4D && bytes[1] == 0x4D && bytes[2] == 0x00 && bytes[3] == 0x2A;
    if (isTiffLe || isTiffBe || lower.endsWith('.tif') || lower.endsWith('.tiff')) {
      return (
        file: null,
        error:
            'TIFF (.tif/.tiff) files cannot be displayed directly in web browsers. Please convert this drawing to PDF, PNG, or JPEG and upload again.',
      );
    }
    // PNG: 89 50 4E 47 0D 0A 1A 0A
    if (bytes[0] == 0x89 && bytes[1] == 0x50 && bytes[2] == 0x4E && bytes[3] == 0x47) {
      return (
        file: const ValidatedFileType(mimeType: 'image/png', extension: 'png'),
        error: null,
      );
    }
    // JPEG: FF D8 FF
    if (bytes[0] == 0xFF && bytes[1] == 0xD8 && bytes[2] == 0xFF) {
      return (
        file: const ValidatedFileType(mimeType: 'image/jpeg', extension: 'jpg'),
        error: null,
      );
    }
    // PDF: %PDF-
    if (bytes[0] == 0x25 && bytes[1] == 0x50 && bytes[2] == 0x44 && bytes[3] == 0x46) {
      return (
        file: const ValidatedFileType(mimeType: 'application/pdf', extension: 'pdf'),
        error: null,
      );
    }
    return (
      file: null,
      error:
          'Unsupported file format for "$filename". Only genuine PNG, JPEG, and PDF drawings are allowed.',
    );
  }
}
