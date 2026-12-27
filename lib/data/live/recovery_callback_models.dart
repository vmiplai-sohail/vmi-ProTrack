/// Pure-Dart password recovery callback models & URL parser.
///
/// SECURITY:
/// - Parsed objects live strictly in memory (never written to localStorage,
///   sessionStorage, logs, or analytics).
/// - `toString()` intentionally redacts all sensitive token/code values.
library;

enum RecoveryCallbackKind {
  none,
  implicitToken,
  tokenHash,
  pkceCode,
  error,
}

class RecoveryCallbackData {
  const RecoveryCallbackData({
    required this.kind,
    this.accessToken,
    this.tokenHash,
    this.code,
    this.errorCode,
    this.errorDescription,
  });

  static const none = RecoveryCallbackData(kind: RecoveryCallbackKind.none);

  final RecoveryCallbackKind kind;
  final String? accessToken;
  final String? tokenHash;
  final String? code;
  final String? errorCode;
  final String? errorDescription;

  bool get hasRecoveryIntent => kind != RecoveryCallbackKind.none;
  bool get hasError => kind == RecoveryCallbackKind.error;

  /// Friendly non-technical message safe to display to end users.
  String get friendlyErrorMessage {
    final codeLower = (errorCode ?? '').toLowerCase();
    final descLower = (errorDescription ?? '').toLowerCase();
    if (codeLower.contains('expired') || descLower.contains('expired')) {
      return 'This password reset link has expired. Please request a new reset link below.';
    }
    if (codeLower.contains('invalid') ||
        descLower.contains('invalid') ||
        descLower.contains('already') ||
        codeLower.contains('access_denied')) {
      return 'This password reset link is invalid or has already been used. Please request a new reset link below.';
    }
    if (kind == RecoveryCallbackKind.pkceCode) {
      return 'This reset link was opened using a session flow that cannot be verified here. Please request a new reset link below.';
    }
    return 'Unable to verify this password reset link. Please request a new reset link below.';
  }

  /// Parse a full callback URI covering ALL Supabase Auth redirect formats:
  /// 1. Implicit fragment: `/reset-password#access_token=...&type=recovery`
  /// 2. Nested hash query: `/#/reset-password?token_hash=...&type=recovery`
  /// 3. Direct query OTP:  `/reset-password?token_hash=...&type=recovery`
  /// 4. Error fragment/query: `#error=access_denied&error_code=otp_expired&error_description=...`
  /// 5. PKCE code callback: `/reset-password?code=...`
  static RecoveryCallbackData parseFromUri(Uri uri) {
    final merged = <String, String>{};

    // 1. Standard URL query parameters
    uri.queryParameters.forEach((k, v) {
      if (v.isNotEmpty) merged[k.toLowerCase()] = v;
    });

    // 2. Fragment parameters (handles both `#access_token=...` and `#/reset-password?...`)
    final frag = uri.fragment;
    var fragPath = '';
    if (frag.isNotEmpty) {
      final qIdx = frag.indexOf('?');
      if (qIdx >= 0) {
        fragPath = frag.substring(0, qIdx);
        final fragQuery = frag.substring(qIdx + 1);
        _parseKvInto(fragQuery, merged);
      } else if (frag.contains('=')) {
        _parseKvInto(frag.startsWith('/') ? frag.substring(1) : frag, merged);
      } else {
        fragPath = frag;
      }
    }

    final isResetRoute =
        uri.path.toLowerCase().contains('reset-password') ||
        fragPath.toLowerCase().contains('reset-password');
    final type = (merged['type'] ?? '').toLowerCase();

    // Error callback (expired / invalid / already used)
    final err = merged['error'];
    final errCode = merged['error_code'];
    final errDesc = merged['error_description'];
    if ((err != null || errCode != null) && (type == 'recovery' || isResetRoute || (errCode ?? '').toLowerCase().contains('otp'))) {
      return RecoveryCallbackData(
        kind: RecoveryCallbackKind.error,
        errorCode: errCode ?? err,
        errorDescription: errDesc,
      );
    }

    // Implicit flow recovery token (`#access_token=...&type=recovery`)
    final accessToken = merged['access_token'];
    if (accessToken != null &&
        accessToken.isNotEmpty &&
        (type == 'recovery' || isResetRoute)) {
      return RecoveryCallbackData(
        kind: RecoveryCallbackKind.implicitToken,
        accessToken: accessToken,
      );
    }

    // Token-hash / OTP recovery (`?token_hash=...&type=recovery`)
    final tokenHash = merged['token_hash'];
    if (tokenHash != null &&
        tokenHash.isNotEmpty &&
        (type == 'recovery' || isResetRoute)) {
      return RecoveryCallbackData(
        kind: RecoveryCallbackKind.tokenHash,
        tokenHash: tokenHash,
      );
    }

    // PKCE authorization code (`?code=...` on reset route)
    final code = merged['code'];
    if (code != null && code.isNotEmpty && (type == 'recovery' || isResetRoute)) {
      return RecoveryCallbackData(
        kind: RecoveryCallbackKind.pkceCode,
        code: code,
      );
    }

    // User opened `/reset-password` directly without a valid token
    if (isResetRoute) {
      return const RecoveryCallbackData(
        kind: RecoveryCallbackKind.error,
        errorCode: 'missing_token',
        errorDescription: 'No valid recovery token found in link.',
      );
    }

    return RecoveryCallbackData.none;
  }

  static void _parseKvInto(String raw, Map<String, String> target) {
    try {
      final qs = Uri.splitQueryString(raw);
      qs.forEach((k, v) {
        if (v.isNotEmpty) target[k.toLowerCase()] = v;
      });
    } catch (_) {
      for (final part in raw.split('&')) {
        final eq = part.indexOf('=');
        if (eq <= 0) continue;
        final k = Uri.decodeQueryComponent(part.substring(0, eq)).toLowerCase();
        final v = Uri.decodeQueryComponent(part.substring(eq + 1));
        if (v.isNotEmpty) target[k] = v;
      }
    }
  }

  @override
  String toString() =>
      'RecoveryCallbackData(kind: $kind, hasToken: ${accessToken != null}, hasHash: ${tokenHash != null}, errorCode: $errorCode)';
}
