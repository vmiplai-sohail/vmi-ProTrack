/// Stage 3.2 — Reusable Asynchronous Action Button with immediate pressed
/// feedback, loading spinner, double-click prevention, subtle success check
/// animation (180–250 ms), and user-friendly error sanitization.
library;

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Convert raw backend/PostgreSQL/HTTP errors into clean shop-floor messages.
/// Never leaks SQLSTATE, JSON payloads, repository names, or stack traces.
String friendlyErrorMessage(Object? error) {
  final raw = (error ?? '').toString();
  final lower = raw.toLowerCase();
  if (lower.contains('not mapped to this part')) {
    return 'This operation is unavailable for the selected part.';
  }
  if (lower.contains('already active on this machine') ||
      lower.contains('uq_active_machine_job') ||
      lower.contains('duplicate key')) {
    return 'Production is already active on this machine.';
  }
  if (lower.contains('invalid employee code') || lower.contains('employee not found')) {
    return 'Invalid employee code.';
  }
  if (lower.contains('invalid pin') || lower.contains('incorrect pin') || lower.contains('pin_mismatch')) {
    return 'Incorrect PIN. Please try again.';
  }
  if (lower.contains('invalid username or password') || lower.contains('invalid_credentials')) {
    return 'Incorrect username or password.';
  }
  if (lower.contains('locked')) {
    return 'Account temporarily locked due to repeated failed attempts.';
  }
  if (lower.contains('device') && lower.contains('not authorized')) {
    return 'Device not authorized. Please contact your administrator.';
  }
  if (lower.contains('mandatory ng') || lower.contains('cannot approve')) {
    return 'Cannot approve an inspection with failed (NG) measurements.';
  }
  if (lower.contains('already decided') || lower.contains('already approved')) {
    return 'This record was already processed by another user.';
  }
  if (lower.contains('forbidden') || lower.contains('permission denied')) {
    return 'You do not have permission to perform this action.';
  }
  if (lower.contains('timeout') || lower.contains('socketexception') || lower.contains('failed host')) {
    return 'Connection lost. Please check internet and try again.';
  }
  if (lower.contains('postgresql') ||
      lower.contains('postgrest') ||
      lower.contains('rpc ') ||
      lower.contains('http 5') ||
      lower.contains('{"code"')) {
    return 'Unable to save. Please try again.';
  }
  return raw.replaceAll('Exception: ', '').trim().isEmpty
      ? 'Unable to save. Please try again.'
      : raw.replaceAll('Exception: ', '').trim();
}

class AsyncActionButton extends StatefulWidget {
  const AsyncActionButton({
    super.key,
    required this.label,
    required this.loadingLabel,
    required this.onPressed,
    this.icon,
    this.backgroundColor,
    this.foregroundColor,
    this.outlined = false,
    this.height = 48,
    this.expand = false,
    this.enabled = true,
  });

  final String label;
  final String loadingLabel;
  /// Return `true` on success to trigger the subtle check animation.
  final Future<bool> Function() onPressed;
  final IconData? icon;
  final Color? backgroundColor;
  final Color? foregroundColor;
  final bool outlined;
  final double height;
  final bool expand;
  final bool enabled;

  @override
  State<AsyncActionButton> createState() => _AsyncActionButtonState();
}

class _AsyncActionButtonState extends State<AsyncActionButton> {
  bool _busy = false;
  bool _showSuccess = false;

  Future<void> _handleTap() async {
    if (_busy || !widget.enabled) return;
    setState(() {
      _busy = true;
      _showSuccess = false;
    });
    var ok = false;
    try {
      ok = await widget.onPressed();
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _showSuccess = ok;
        });
        if (ok) {
          Future<void>.delayed(const Duration(milliseconds: 1100), () {
            if (mounted) setState(() => _showSuccess = false);
          });
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final child = AnimatedSwitcher(
      duration: const Duration(milliseconds: 180),
      child: _busy
          ? Row(
              key: const ValueKey('busy'),
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: widget.outlined
                        ? (widget.foregroundColor ?? AppColors.navy)
                        : (widget.foregroundColor ?? Colors.white),
                  ),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    widget.loadingLabel,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            )
          : _showSuccess
              ? Row(
                  key: const ValueKey('ok'),
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.check_circle,
                      size: 18,
                      color: widget.outlined ? AppColors.green : Colors.white,
                    ),
                    const SizedBox(width: 6),
                    const Text('Done'),
                  ],
                )
              : Row(
                  key: const ValueKey('idle'),
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (widget.icon != null) ...[
                      Icon(widget.icon, size: 18),
                      const SizedBox(width: 8),
                    ],
                    Flexible(
                      child: Text(
                        widget.label,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
    );

    final btn = widget.outlined
        ? OutlinedButton(
            style: OutlinedButton.styleFrom(
              minimumSize: Size(0, widget.height),
              foregroundColor: widget.foregroundColor ?? AppColors.navy,
            ),
            onPressed: (widget.enabled && !_busy) ? _handleTap : null,
            child: child,
          )
        : FilledButton(
            style: FilledButton.styleFrom(
              minimumSize: Size(0, widget.height),
              backgroundColor: _showSuccess
                  ? AppColors.green
                  : (widget.backgroundColor ?? AppColors.navy),
              foregroundColor: widget.foregroundColor ?? Colors.white,
            ),
            onPressed: (widget.enabled && !_busy) ? _handleTap : null,
            child: child,
          );

    return widget.expand ? SizedBox(width: double.infinity, child: btn) : btn;
  }
}
