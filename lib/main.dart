import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';
import 'core/config/app_config.dart';
import 'data/live/recovery_callback.dart';
import 'features/auth/password_recovery_state.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // Capture & scrub any Supabase password recovery tokens BEFORE GoRouter reads
  // the browser URL, keeping tokens strictly in memory (never in storage/logs).
  final initialRecovery = captureAndScrubRecoveryCallback();
  // Fail-closed validation for dev/prod; demo always succeeds cleanly.
  // ONE unified VmiplProTrackApp across DEMO, DEVELOPMENT, and PRODUCTION!
  AppConfig.current();
  runApp(
    ProviderScope(
      overrides: [
        initialRecoveryCallbackProvider.overrideWithValue(initialRecovery),
      ],
      child: const VmiplProTrackApp(),
    ),
  );
}
