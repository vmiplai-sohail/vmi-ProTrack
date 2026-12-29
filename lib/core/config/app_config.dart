/// Environment & configuration management for VMIPL ProTrack.
///
/// Supports three strictly separated modes:
/// - [AppEnv.demo]: Isolated in-memory demonstration mode (default for Stage 1/2 review).
/// - [AppEnv.dev]: Local or dedicated development Supabase PostgreSQL project.
/// - [AppEnv.prod]: Dedicated VMIPL production Supabase project (architecture only; NOT connected).
///
/// SECURITY RULE:
/// `dev` and `prod` FAIL CLOSED when `SUPABASE_URL` or `SUPABASE_ANON_KEY` are
/// missing or invalid. They NEVER fall back silently to `demo`.
/// Never embed `SUPABASE_SERVICE_ROLE_KEY` in the Flutter client.
library;

enum AppEnv { demo, dev, prod }

class ConfigurationException implements Exception {
  const ConfigurationException(this.message);
  final String message;

  @override
  String toString() => 'ConfigurationException: $message';
}

class RuntimeAppConfig {
  const RuntimeAppConfig({
    required this.environment,
    required this.supabaseUrl,
    required this.supabaseAnonKey,
    this.employeeIdleTimeoutSeconds = 60,
  });

  final AppEnv environment;
  final String supabaseUrl;
  final String supabaseAnonKey;
  final int employeeIdleTimeoutSeconds;

  bool get isDemo => environment == AppEnv.demo;
  bool get usesSupabase => environment == AppEnv.dev || environment == AppEnv.prod;

  /// Validates required configuration and throws [ConfigurationException] on failure.
  /// Never silently falls back from `dev` or `prod` to `demo`.
  void validateOrThrow() {
    if (environment == AppEnv.demo) return;

    final url = supabaseUrl.trim();
    final key = supabaseAnonKey.trim();

    if (url.isEmpty || key.isEmpty) {
      throw ConfigurationException(
        '${environment.name.toUpperCase()} mode requires SUPABASE_URL and '
        'SUPABASE_ANON_KEY via --dart-define. Refusing to fall back to DEMO.',
      );
    }

    final uri = Uri.tryParse(url);
    if (uri == null || !uri.hasScheme || !uri.hasAuthority) {
      throw ConfigurationException(
        'Invalid SUPABASE_URL format for ${environment.name.toUpperCase()} mode.',
      );
    }

    if (environment == AppEnv.prod && uri.scheme != 'https') {
      throw ConfigurationException(
        'PRODUCTION mode requires an https:// SUPABASE_URL.',
      );
    }

    if (key.toLowerCase().contains('service_role')) {
      throw const ConfigurationException(
        'Forbidden service_role key detected in client configuration.',
      );
    }
  }
}

class AppConfig {
  const AppConfig._();

  static const String companyName = 'Vijaya Manohar Industries Pvt. Ltd.';
  static const String appName = 'VMI ProTrack';
  static const String appVersion = '1.0.0+1';
  static const String timezone = 'Asia/Kolkata';

  static const String _rawEnv =
      String.fromEnvironment('APP_ENV', defaultValue: 'demo');

  static AppEnv get environment => parseEnv(_rawEnv);

  static AppEnv parseEnv(String raw) {
    switch (raw.trim().toLowerCase()) {
      case 'demo':
      case '':
        return AppEnv.demo;
      case 'dev':
      case 'development':
        return AppEnv.dev;
      case 'prod':
      case 'production':
        return AppEnv.prod;
      default:
        throw ConfigurationException(
          'Unknown APP_ENV "$raw". Allowed values: demo, dev, prod.',
        );
    }
  }

  static bool get isDemo => environment == AppEnv.demo;

  /// Temporary trial-run flag: when `false`, operators start production directly
  /// and FPI submission is optional. Flip to `true` once all Quality / FPI
  /// templates are uploaded to restore mandatory FPI gating.
  static const bool requireMandatoryFpi = false;

  /// Configurable employee inactivity logout duration (seconds).
  static const int defaultEmployeeIdleTimeoutSeconds = 60;

  /// Compile-time Supabase configuration via --dart-define (anon key ONLY!).
  static const String supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const String supabaseAnonKey =
      String.fromEnvironment('SUPABASE_ANON_KEY');

  static RuntimeAppConfig current() {
    final cfg = RuntimeAppConfig(
      environment: environment,
      supabaseUrl: supabaseUrl,
      supabaseAnonKey: supabaseAnonKey,
      employeeIdleTimeoutSeconds: defaultEmployeeIdleTimeoutSeconds,
    );
    cfg.validateOrThrow();
    return cfg;
  }
}
