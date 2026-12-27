/// Platform-aware password recovery callback reader & URL scrubber.
/// Recovery tokens are kept strictly in memory — never written to storage or logs.
library;

export 'recovery_callback_stub.dart'
    if (dart.library.js_interop) 'recovery_callback_web.dart';
