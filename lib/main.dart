import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';
import 'core/config/app_config.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // Fail-closed validation for dev/prod; demo always succeeds cleanly.
  // ONE unified VmiplProTrackApp across DEMO, DEVELOPMENT, and PRODUCTION!
  AppConfig.current();
  runApp(const ProviderScope(child: VmiplProTrackApp()));
}
