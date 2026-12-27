/// Platform-aware Employee Profile Photo capture, square crop & compression helper.
///
/// Compression target:
///   - Resolution: 400 × 400 px (square center crop)
///   - Preferred format: WebP (JPEG fallback)
///   - Target size: 50–100 KB, hard ceiling 150 KB (153,600 bytes)
///   - Strips unnecessary EXIF/metadata via Canvas re-encoding
///   - Immediately stops camera tracks on capture or cancellation
///   - Zero facial recognition
library;

export 'employee_photo_stub.dart'
    if (dart.library.js_interop) 'employee_photo_web.dart';
