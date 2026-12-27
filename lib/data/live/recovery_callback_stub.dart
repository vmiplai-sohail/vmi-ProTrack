import 'recovery_callback_models.dart';

export 'recovery_callback_models.dart';

RecoveryCallbackData captureAndScrubRecoveryCallback() =>
    RecoveryCallbackData.none;

void scrubRecoveryUrl() {}

String resolvePasswordResetRedirectUrl() =>
    'https://vmi-protrack.pages.dev/reset-password';
