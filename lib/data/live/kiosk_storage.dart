/// Platform-aware dev kiosk credential storage (conditional import).
/// NOTE: Browser localStorage lacks hardware attestation — documented limitation.
/// Future Android APK will replace this with Android Keystore storage.
library;

export 'kiosk_storage_stub.dart'
    if (dart.library.js_interop) 'kiosk_storage_web.dart';
