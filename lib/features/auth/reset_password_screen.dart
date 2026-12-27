/// Dedicated Reset Password Screen matching the approved VMI ProTrack login design.
///
/// SECURITY:
/// - Validates the recovery session against Supabase Auth BEFORE showing inputs.
/// - Recovery access token stays strictly in widget memory (never in storage/logs).
/// - Terminates the recovery session immediately after successful password update
///   and redirects to Admin Login (`/management/login`).
/// - Handles expired, invalid, already-used, and missing recovery links cleanly
///   with an inline "Request New Reset Link" form.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/config/app_config.dart';
import '../../core/theme/app_theme.dart';
import '../../data/demo/demo_state.dart';
import '../../data/live/live_sync_service.dart';
import '../../data/live/recovery_callback.dart';
import 'password_recovery_state.dart';

enum _ResetViewState { validating, form, success, invalidLink }

class ResetPasswordScreen extends ConsumerStatefulWidget {
  const ResetPasswordScreen({super.key});

  @override
  ConsumerState<ResetPasswordScreen> createState() =>
      _ResetPasswordScreenState();
}

class _ResetPasswordScreenState extends ConsumerState<ResetPasswordScreen> {
  final _newPassCtrl = TextEditingController();
  final _confirmPassCtrl = TextEditingController();
  final _resendEmailCtrl = TextEditingController();

  _ResetViewState _view = _ResetViewState.validating;
  String? _recoveryAccessToken;
  String? _error;
  String? _invalidMessage;
  String? _resendNotice;
  bool _hideNew = true;
  bool _hideConfirm = true;
  bool _submitting = false;
  bool _resending = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _validateRecovery());
  }

  @override
  void dispose() {
    _recoveryAccessToken = null;
    _newPassCtrl.dispose();
    _confirmPassCtrl.dispose();
    _resendEmailCtrl.dispose();
    super.dispose();
  }

  Future<void> _validateRecovery() async {
    final cb = ref.read(passwordRecoveryProvider).callback;
    if (!cb.hasRecoveryIntent || cb.hasError || cb.kind == RecoveryCallbackKind.pkceCode) {
      if (!mounted) return;
      setState(() {
        _view = _ResetViewState.invalidLink;
        _invalidMessage = cb.hasRecoveryIntent
            ? cb.friendlyErrorMessage
            : 'This password reset link is invalid or missing. Please request a new reset link below.';
      });
      return;
    }

    if (AppConfig.isDemo) {
      if (!mounted) return;
      setState(() {
        _view = _ResetViewState.invalidLink;
        _invalidMessage =
            'Password reset requires the live Supabase backend (disabled in Demo Mode).';
      });
      return;
    }

    try {
      final verified = await ref
          .read(liveBackendServiceProvider)
          .verifyRecoveryCallback(cb);
      if (!mounted) return;
      setState(() {
        _recoveryAccessToken = verified.accessToken;
        _view = _ResetViewState.form;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _recoveryAccessToken = null;
        _view = _ResetViewState.invalidLink;
        _invalidMessage = e
            .toString()
            .replaceFirst('Exception: ', '')
            .replaceFirst('RecoveryLinkException: ', '');
      });
    }
  }

  Future<void> _updatePassword() async {
    if (_submitting) return;
    final p1 = _newPassCtrl.text;
    final p2 = _confirmPassCtrl.text;
    if (p1.isEmpty) {
      setState(() => _error = 'Please enter a new password.');
      return;
    }
    if (p1.length < 8) {
      setState(() => _error = 'Password must be at least 8 characters long.');
      return;
    }
    if (p1 != p2) {
      setState(() => _error = 'Passwords do not match. Please re-enter both fields.');
      return;
    }
    final tok = _recoveryAccessToken;
    if (tok == null || tok.isEmpty) {
      setState(() {
        _view = _ResetViewState.invalidLink;
        _invalidMessage =
            'Your password reset session has expired. Please request a new reset link below.';
      });
      return;
    }

    setState(() {
      _submitting = true;
      _error = null;
    });

    try {
      await ref
          .read(liveBackendServiceProvider)
          .updatePasswordWithRecoveryToken(
            accessToken: tok,
            newPassword: p1,
          );
      _recoveryAccessToken = null;
      _newPassCtrl.clear();
      _confirmPassCtrl.clear();
      ref.read(passwordRecoveryProvider.notifier).clear();
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _view = _ResetViewState.success;
      });
      // Redirect cleanly to Admin Login after showing confirmation.
      Future<void>.delayed(const Duration(milliseconds: 2600), () {
        if (mounted) context.go('/management/login');
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _error = e
            .toString()
            .replaceFirst('Exception: ', '')
            .replaceFirst('RecoveryLinkException: ', '');
      });
    }
  }

  Future<void> _requestNewLink() async {
    if (_resending) return;
    final email = _resendEmailCtrl.text.trim();
    if (email.isEmpty || !email.contains('@')) {
      setState(() {
        _resendNotice = null;
        _error = 'Please enter a valid registered email address.';
      });
      return;
    }
    setState(() {
      _resending = true;
      _error = null;
      _resendNotice = null;
    });
    try {
      await ref.read(demoAppProvider.notifier).requestPasswordResetLive(email);
      if (!mounted) return;
      setState(() {
        _resending = false;
        _resendNotice =
            'If that email is registered, a fresh password reset link has been sent. Please open the latest email.';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _resending = false;
        _error = 'Unable to send reset link right now. Please try again in a moment.';
      });
    }
  }

  Future<void> _backToAdminLogin() async {
    final tok = _recoveryAccessToken;
    _recoveryAccessToken = null;
    if (tok != null && tok.isNotEmpty && !AppConfig.isDemo) {
      await ref.read(liveBackendServiceProvider).terminateRecoverySession(tok);
    }
    ref.read(passwordRecoveryProvider.notifier).clear();
    if (mounted) context.go('/management/login');
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final wide = size.width >= 900;
    final titleSize = (size.width * 0.032).clamp(28.0, 52.0);
    final companySize = (size.width * 0.015).clamp(13.5, 22.0);

    return Scaffold(
      backgroundColor: const Color(0xFF0E1D33),
      body: Stack(
        fit: StackFit.expand,
        children: [
          Image.asset(
            'assets/images/vmi_login_background.jpg',
            fit: BoxFit.cover,
            alignment: const Alignment(-0.25, 0),
          ),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Colors.black.withValues(alpha: 0.42),
                  Colors.black.withValues(alpha: 0.14),
                  Colors.black.withValues(alpha: 0.30),
                ],
              ),
            ),
          ),
          if (wide) ...[
            Positioned(
              left: 56,
              top: 48,
              child: _BrandHeader(titleSize: titleSize, companySize: companySize),
            ),
            Align(
              alignment: Alignment.centerRight,
              child: Padding(
                padding: EdgeInsets.only(right: size.width * 0.06),
                child: SizedBox(width: 410, child: _buildCard()),
              ),
            ),
          ] else
            SafeArea(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _BrandHeader(titleSize: titleSize, companySize: companySize),
                    const SizedBox(height: 20),
                    Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 410),
                        child: _buildCard(),
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildCard() {
    return Container(
      padding: const EdgeInsets.all(26),
      decoration: BoxDecoration(
        color: const Color(0xF5FBF8F3),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: Colors.white.withValues(alpha: 0.72), width: 1.2),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.22),
            blurRadius: 32,
            offset: const Offset(0, 14),
          ),
        ],
      ),
      child: switch (_view) {
        _ResetViewState.validating => _buildValidating(),
        _ResetViewState.form => _buildForm(),
        _ResetViewState.success => _buildSuccess(),
        _ResetViewState.invalidLink => _buildInvalidLink(),
      },
    );
  }

  Widget _buildValidating() => const Padding(
        padding: EdgeInsets.symmetric(vertical: 34),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(color: Color(0xFF1D63ED)),
            SizedBox(height: 18),
            Text(
              'Verifying Reset Link',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: Color(0xFF0F172A),
              ),
            ),
            SizedBox(height: 6),
            Text(
              'Please wait while we verify your recovery session...',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: Color(0xFF475569)),
            ),
          ],
        ),
      );

  Widget _buildForm() => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Row(
            children: [
              Icon(Icons.lock_reset_rounded, color: Color(0xFF1D63ED), size: 26),
              SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Create New Password',
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF0F172A),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          const Text(
            'Enter a strong new password (minimum 8 characters) for your VMI ProTrack administrator account.',
            style: TextStyle(fontSize: 13, color: Color(0xFF475569)),
          ),
          const SizedBox(height: 18),
          TextField(
            controller: _newPassCtrl,
            obscureText: _hideNew,
            enabled: !_submitting,
            decoration: InputDecoration(
              labelText: 'New Password',
              prefixIcon: const Icon(Icons.lock_outline),
              suffixIcon: IconButton(
                tooltip: _hideNew ? 'Show password' : 'Hide password',
                icon: Icon(_hideNew ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                onPressed: () => setState(() => _hideNew = !_hideNew),
              ),
              filled: true,
              fillColor: Colors.white,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
            ),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _confirmPassCtrl,
            obscureText: _hideConfirm,
            enabled: !_submitting,
            onSubmitted: (_) => _updatePassword(),
            decoration: InputDecoration(
              labelText: 'Confirm New Password',
              prefixIcon: const Icon(Icons.lock_outline),
              suffixIcon: IconButton(
                tooltip: _hideConfirm ? 'Show password' : 'Hide password',
                icon: Icon(_hideConfirm ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                onPressed: () => setState(() => _hideConfirm = !_hideConfirm),
              ),
              filled: true,
              fillColor: Colors.white,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppColors.redSoft,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AppColors.red.withValues(alpha: 0.4)),
              ),
              child: Text(
                _error!,
                style: const TextStyle(fontSize: 12.5, color: AppColors.red, fontWeight: FontWeight.w600),
              ),
            ),
          ],
          const SizedBox(height: 18),
          SizedBox(
            height: 48,
            child: FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF1D63ED),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              onPressed: _submitting ? null : _updatePassword,
              child: _submitting
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2.2, color: Colors.white),
                    )
                  : const Text(
                      'Update Password',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                    ),
            ),
          ),
          const SizedBox(height: 10),
          TextButton(
            onPressed: _submitting ? null : _backToAdminLogin,
            child: const Text('Cancel & Back to Admin Login'),
          ),
        ],
      );

  Widget _buildSuccess() => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Icon(Icons.check_circle_rounded, color: AppColors.green, size: 54),
          const SizedBox(height: 12),
          const Text(
            'Password Updated',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 21,
              fontWeight: FontWeight.w800,
              color: Color(0xFF0F172A),
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            'Your password has been updated securely and this reset session has been closed. Redirecting you to Admin Login...',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13.5, color: Color(0xFF475569)),
          ),
          const SizedBox(height: 18),
          SizedBox(
            height: 46,
            child: FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF1D63ED),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              onPressed: () => context.go('/management/login'),
              child: const Text(
                'Go to Admin Login',
                style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700),
              ),
            ),
          ),
        ],
      );

  Widget _buildInvalidLink() => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Icon(Icons.link_off_rounded, color: AppColors.red, size: 46),
          const SizedBox(height: 10),
          const Text(
            'Reset Link Unavailable',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w800,
              color: Color(0xFF0F172A),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            _invalidMessage ??
                'This password reset link is invalid or has expired. Request a new link below.',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 13, color: Color(0xFF475569)),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _resendEmailCtrl,
            keyboardType: TextInputType.emailAddress,
            enabled: !_resending,
            onSubmitted: (_) => _requestNewLink(),
            decoration: InputDecoration(
              labelText: 'Registered Email Address',
              prefixIcon: const Icon(Icons.email_outlined),
              filled: true,
              fillColor: Colors.white,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 10),
            Text(
              _error!,
              style: const TextStyle(fontSize: 12.5, color: AppColors.red, fontWeight: FontWeight.w600),
            ),
          ],
          if (_resendNotice != null) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppColors.greenSoft,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                _resendNotice!,
                style: const TextStyle(fontSize: 12.5, color: AppColors.green, fontWeight: FontWeight.w600),
              ),
            ),
          ],
          const SizedBox(height: 14),
          SizedBox(
            height: 46,
            child: FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF1D63ED),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              onPressed: _resending ? null : _requestNewLink,
              child: _resending
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2.2, color: Colors.white),
                    )
                  : const Text(
                      'Request New Reset Link',
                      style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700),
                    ),
            ),
          ),
          const SizedBox(height: 8),
          TextButton(
            onPressed: _backToAdminLogin,
            child: const Text('Back to Admin Login'),
          ),
        ],
      );
}

class _BrandHeader extends StatelessWidget {
  const _BrandHeader({required this.titleSize, required this.companySize});
  final double titleSize;
  final double companySize;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'VMI ProTrack',
            style: TextStyle(
              color: Colors.white,
              fontSize: titleSize,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.6,
              shadows: const [
                Shadow(color: Color(0x66000000), blurRadius: 14, offset: Offset(0, 3)),
              ],
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Vijaya Manohar Industries Pvt. Ltd.',
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.94),
              fontSize: companySize,
              fontWeight: FontWeight.w600,
              shadows: const [
                Shadow(color: Color(0x66000000), blurRadius: 10, offset: Offset(0, 2)),
              ],
            ),
          ),
        ],
      );
}
