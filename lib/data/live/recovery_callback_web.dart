import 'package:web/web.dart' as web;

import 'recovery_callback_models.dart';

export 'recovery_callback_models.dart';

/// Reads the incoming browser URL ONCE before Flutter's router initializes,
/// extracts any Supabase recovery callback parameters into memory, and
/// immediately scrubs sensitive tokens/codes from the URL bar & history.
RecoveryCallbackData captureAndScrubRecoveryCallback() {
  try {
    final href = web.window.location.href;
    final uri = Uri.parse(href);
    final data = RecoveryCallbackData.parseFromUri(uri);
    if (data.hasRecoveryIntent) {
      scrubRecoveryUrl();
    }
    return data;
  } catch (_) {
    return RecoveryCallbackData.none;
  }
}

/// Replaces the current address bar entry with `/#/reset-password` (no tokens,
/// no codes, no error fragments left in URL bar or browser history).
void scrubRecoveryUrl() {
  try {
    web.window.history.replaceState(null, '', '/#/reset-password');
  } catch (_) {}
}

/// Returns the exact redirect URL for the current deployment origin.
String resolvePasswordResetRedirectUrl() {
  try {
    final origin = web.window.location.origin;
    if (origin.startsWith('http://') || origin.startsWith('https://')) {
      return '$origin/reset-password';
    }
  } catch (_) {}
  return 'https://vmi-protrack.pages.dev/reset-password';
}
