import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vmipl_protrack/core/security/rbac.dart';
import 'package:vmipl_protrack/data/live/recovery_callback_models.dart';
import 'package:vmipl_protrack/features/auth/password_recovery_state.dart';
import 'package:vmipl_protrack/features/auth/reset_password_screen.dart';

void main() {
  group('RecoveryCallbackData.parseFromUri', () {
    test('normal login URL yields none', () {
      final res = RecoveryCallbackData.parseFromUri(
        Uri.parse('https://vmi-protrack.pages.dev/'),
      );
      expect(res.kind, RecoveryCallbackKind.none);
      expect(res.hasRecoveryIntent, isFalse);
    });

    test('parses Supabase implicit recovery fragment and redacts toString()', () {
      final res = RecoveryCallbackData.parseFromUri(
        Uri.parse(
          'https://vmi-protrack.pages.dev/reset-password#access_token=SUPER_SECRET_JWT&refresh_token=REFRESH_X&type=recovery',
        ),
      );
      expect(res.kind, RecoveryCallbackKind.implicitToken);
      expect(res.accessToken, 'SUPER_SECRET_JWT');
      expect(res.hasRecoveryIntent, isTrue);
      expect(res.toString().contains('SUPER_SECRET_JWT'), isFalse);
    });

    test('parses implicit recovery fragment on root URL', () {
      final res = RecoveryCallbackData.parseFromUri(
        Uri.parse(
          'https://vmi-protrack.pages.dev/#access_token=TOK_ROOT&type=recovery',
        ),
      );
      expect(res.kind, RecoveryCallbackKind.implicitToken);
      expect(res.accessToken, 'TOK_ROOT');
    });

    test('parses token_hash query on /reset-password and nested hash route', () {
      final q = RecoveryCallbackData.parseFromUri(
        Uri.parse(
          'https://vmi-protrack.pages.dev/reset-password?token_hash=HASH_1&type=recovery',
        ),
      );
      expect(q.kind, RecoveryCallbackKind.tokenHash);
      expect(q.tokenHash, 'HASH_1');

      final nested = RecoveryCallbackData.parseFromUri(
        Uri.parse(
          'https://vmi-protrack.pages.dev/#/reset-password?token_hash=HASH_2&type=recovery',
        ),
      );
      expect(nested.kind, RecoveryCallbackKind.tokenHash);
      expect(nested.tokenHash, 'HASH_2');
    });

    test('parses expired OTP error fragment into friendly message', () {
      final res = RecoveryCallbackData.parseFromUri(
        Uri.parse(
          'https://vmi-protrack.pages.dev/#error=access_denied&error_code=otp_expired&error_description=Email+link+is+invalid+or+has+expired',
        ),
      );
      expect(res.kind, RecoveryCallbackKind.error);
      expect(res.hasError, isTrue);
      expect(res.friendlyErrorMessage.toLowerCase(), contains('expired'));
    });

    test('handles missing token on /reset-password cleanly', () {
      final res = RecoveryCallbackData.parseFromUri(
        Uri.parse('https://vmi-protrack.pages.dev/reset-password'),
      );
      expect(res.kind, RecoveryCallbackKind.error);
      expect(res.hasRecoveryIntent, isTrue);
    });

    test('handles PKCE code callback cleanly', () {
      final res = RecoveryCallbackData.parseFromUri(
        Uri.parse('https://vmi-protrack.pages.dev/reset-password?code=PKCE_123'),
      );
      expect(res.kind, RecoveryCallbackKind.pkceCode);
      expect(res.code, 'PKCE_123');
    });
  });

  group('RouteAccessGuard recovery allowance', () {
    test('/reset-password is public when unauthenticated', () {
      expect(
        RouteAccessGuard.evaluate(session: null, path: '/reset-password'),
        isNull,
      );
    });
  });

  group('ResetPasswordScreen widget states', () {
    testWidgets('shows friendly expired-link screen with resend form', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            initialRecoveryCallbackProvider.overrideWithValue(
              const RecoveryCallbackData(
                kind: RecoveryCallbackKind.error,
                errorCode: 'otp_expired',
                errorDescription: 'Email link expired',
              ),
            ),
          ],
          child: const MaterialApp(home: ResetPasswordScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Reset Link Unavailable'), findsOneWidget);
      expect(find.textContaining('expired'), findsOneWidget);
      expect(find.text('Request New Reset Link'), findsOneWidget);
      expect(find.text('Back to Admin Login'), findsOneWidget);
    });
  });
}
