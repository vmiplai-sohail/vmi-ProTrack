import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/config/app_config.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/industrial_widgets.dart';
import '../../data/demo/demo_state.dart';
import '../../data/live/live_sync_service.dart';
import '../../domain/entities/entities.dart';
import '../../domain/rules/business_rules.dart';

/// Shared responsive industrial tablet chrome for the Employee Portal (Stage 3.2).
/// Displays operational date, active shift, employee identity, language switcher,
/// connection badge, single Logout button, and configurable inactivity auto-logout.
class EmployeePortalScaffold extends ConsumerStatefulWidget {
  const EmployeePortalScaffold({
    super.key,
    required this.title,
    required this.body,
    this.showBack = true,
    this.backRoute = '/employee/dashboard',
  });

  final String title;
  final Widget body;
  final bool showBack;
  final String backRoute;

  @override
  ConsumerState<EmployeePortalScaffold> createState() =>
      _EmployeePortalScaffoldState();
}

class _EmployeePortalScaffoldState
    extends ConsumerState<EmployeePortalScaffold> {
  Timer? _idleTimer;
  Timer? _countdownTimer;
  bool _warningOpen = false;
  int _secondsLeft = 30;

  @override
  void initState() {
    super.initState();
    _resetIdleTimer();
  }

  @override
  void dispose() {
    _idleTimer?.cancel();
    _countdownTimer?.cancel();
    super.dispose();
  }

  int _timeoutSeconds() {
    if (AppConfig.isDemo) return 300;
    final configured =
        ref.read(liveBackendServiceProvider).employeeIdleTimeoutSeconds;
    return configured >= 60 ? configured : 300;
  }

  void _resetIdleTimer() {
    _idleTimer?.cancel();
    final total = _timeoutSeconds();
    final warnDelay = total > 35 ? total - 30 : total;
    _idleTimer = Timer(Duration(seconds: warnDelay), _showTimeoutWarning);
  }

  void _showTimeoutWarning() {
    if (!mounted || _warningOpen) return;
    if (ref.read(demoAppProvider).session?.isEmployee != true) return;
    _warningOpen = true;
    _secondsLeft = 30;
    _countdownTimer?.cancel();
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) {
        t.cancel();
        return;
      }
      setState(() => _secondsLeft--);
      if (_secondsLeft <= 0) {
        t.cancel();
        _performLogout();
      }
    });

    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.timer_outlined, color: AppColors.orange),
            SizedBox(width: 8),
            Text('Session Timing Out'),
          ],
        ),
        content: const Text(
          'No activity detected. For security on shared tablets, you will be logged out automatically in 30 seconds.',
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.of(ctx).pop();
              _performLogout();
            },
            child: const Text('Logout Now'),
          ),
          FilledButton(
            onPressed: () {
              _countdownTimer?.cancel();
              _warningOpen = false;
              Navigator.of(ctx).pop();
              _resetIdleTimer();
            },
            child: const Text('Stay Logged In'),
          ),
        ],
      ),
    ).then((_) {
      _countdownTimer?.cancel();
      _warningOpen = false;
    });
  }

  void _performLogout() {
    _idleTimer?.cancel();
    _countdownTimer?.cancel();
    ref.read(demoAppProvider.notifier).logoutEmployee();
    if (mounted) context.go('/employee/login');
  }

  @override
  Widget build(BuildContext context) {
    final app = ref.watch(demoAppProvider);
    final clock = ref.watch(businessClockProvider);
    final s = app.strings;
    final emp = app.activeEmployee ?? app.employees.first;
    final isWide = MediaQuery.sizeOf(context).width >= 760;
    final shiftInfo = BusinessRules.resolveIstShift(clock.now());
    final shiftLabel =
        shiftInfo.shift == ShiftType.day ? s.shiftDay : s.shiftNight;

    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) {
        if (!_warningOpen) _resetIdleTimer();
      },
      child: Scaffold(
      appBar: AppBar(
        backgroundColor: AppColors.navy,
        foregroundColor: Colors.white,
        leading: widget.showBack
            ? IconButton(
                icon: const Icon(Icons.arrow_back),
                tooltip: s.back,
                onPressed: () => context.go(widget.backRoute),
              )
            : const Padding(
                padding: EdgeInsets.all(10),
                child: CompanyLogoMark(size: 32, light: true),
              ),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.title,
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: Colors.white,
              ),
              overflow: TextOverflow.ellipsis,
            ),
            Text(
              isWide
                  ? '${emp.name} (${emp.code}) • ${AppFormatters.dateIst(shiftInfo.operationalDate)} • $shiftLabel'
                  : '${emp.name} (${emp.code})',
              style: const TextStyle(fontSize: 11.5, color: Color(0xFFCBD5E1)),
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
        actions: [
          if (isWide) ...[
            const ConnectionBadge(),
            const SizedBox(width: 8),
          ],
          const LanguageSelector(compact: true),
          const SizedBox(width: 6),
          IconButton(
            tooltip: s.logout,
            icon: const Icon(Icons.logout),
            onPressed: _performLogout,
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            if (!isWide)
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                color: AppColors.card,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      '${AppFormatters.dateIst(shiftInfo.operationalDate)} • $shiftLabel',
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const ConnectionBadge(),
                  ],
                ),
              ),
            Expanded(child: widget.body),
          ],
        ),
      ),
      ),
    );
  }
}
