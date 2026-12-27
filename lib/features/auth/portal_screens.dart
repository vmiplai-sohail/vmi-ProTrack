import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/config/app_config.dart';
import '../../core/security/rbac.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/industrial_widgets.dart';
import '../../data/demo/demo_seed.dart';
import '../../data/demo/demo_state.dart';
import '../../domain/entities/entities.dart';

class PortalEntryScreen extends ConsumerWidget {
  const PortalEntryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final app = ref.watch(demoAppProvider);
    final s = app.strings;
    final isWide = MediaQuery.sizeOf(context).width >= 820;

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            // Clean industrial header
            Container(
              padding: EdgeInsets.symmetric(
                horizontal: isWide ? 24 : 12,
                vertical: 12,
              ),
              decoration: const BoxDecoration(
                color: AppColors.card,
                border: Border(bottom: BorderSide(color: AppColors.border)),
              ),
              child: Row(
                children: [
                  CompanyLogoMark(size: isWide ? 38 : 34),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          s.appName,
                          style: TextStyle(
                            fontSize: isWide ? 17 : 15,
                            fontWeight: FontWeight.w800,
                            color: AppColors.navy,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          AppConfig.companyName,
                          style: const TextStyle(
                            fontSize: 11.5,
                            color: AppColors.textSecondary,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  if (isWide) ...[
                    DemoBadge(
                      label: AppConfig.isDemo
                          ? s.demoBanner
                          : 'DEVELOPMENT — Supabase Connected',
                    ),
                    const SizedBox(width: 10),
                  ],
                  const ConnectionBadge(),
                  const SizedBox(width: 6),
                  LanguageSelector(compact: !isWide),
                ],
              ),
            ),
            Expanded(
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(24),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 960),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (!isWide) ...[
                          DemoBadge(label: s.demoBanner),
                          const SizedBox(height: 14),
                        ],
                        Text(
                          s.appName,
                          style: const TextStyle(
                            fontSize: 32,
                            fontWeight: FontWeight.w800,
                            color: AppColors.navy,
                            letterSpacing: -0.6,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          s.portalSubtitle,
                          style: const TextStyle(
                            fontSize: 16,
                            color: AppColors.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 28),
                        if (isWide)
                          IntrinsicHeight(
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Expanded(
                                  child: _PortalCard(
                                    title: s.employeePortal,
                                    description: s.employeePortalDesc,
                                    icon: Icons.tablet_android_outlined,
                                    accent: AppColors.blue,
                                    cta: s.openPortal,
                                    meta: 'Shop Floor Kiosk • 4-Digit PIN • Multi-Machine',
                                    expand: true,
                                    onTap: () => context.go('/employee/login'),
                                  ),
                                ),
                                const SizedBox(width: 20),
                                Expanded(
                                  child: _PortalCard(
                                    title: s.managementPortal,
                                    description: s.managementPortalDesc,
                                    icon: Icons.analytics_outlined,
                                    accent: AppColors.navy,
                                    cta: s.openPortal,
                                    meta: 'Plant Head • Ops • Production • Quality',
                                    expand: true,
                                    onTap: () => context.go('/management/login'),
                                  ),
                                ),
                              ],
                            ),
                          )
                        else ...[
                          _PortalCard(
                            title: s.employeePortal,
                            description: s.employeePortalDesc,
                            icon: Icons.tablet_android_outlined,
                            accent: AppColors.blue,
                            cta: s.openPortal,
                            meta: 'Shop Floor Kiosk • 4-Digit PIN • Multi-Machine',
                            onTap: () => context.go('/employee/login'),
                          ),
                          const SizedBox(height: 16),
                          _PortalCard(
                            title: s.managementPortal,
                            description: s.managementPortalDesc,
                            icon: Icons.analytics_outlined,
                            accent: AppColors.navy,
                            cta: s.openPortal,
                            meta: 'Plant Head • Ops • Production • Quality',
                            onTap: () => context.go('/management/login'),
                          ),
                        ],
                        const SizedBox(height: 22),
                        InfoNoticeBar(
                          message: s.phase1Notice,
                          color: AppColors.navy,
                          backgroundColor: AppColors.card,
                          icon: Icons.verified_user_outlined,
                        ),
                        const SizedBox(height: 14),
                        Wrap(
                          spacing: 10,
                          runSpacing: 8,
                          children: app.businessUnits
                              .map(
                                (bu) => StatusPill(
                                  label: bu.name,
                                  color: bu.isActive
                                      ? AppColors.green
                                      : AppColors.textSecondary,
                                  backgroundColor: bu.isActive
                                      ? AppColors.greenSoft
                                      : AppColors.card,
                                  icon: bu.isActive
                                      ? Icons.check_circle_outline
                                      : Icons.block_outlined,
                                ),
                              )
                              .toList(),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PortalCard extends StatelessWidget {
  const _PortalCard({
    required this.title,
    required this.description,
    required this.icon,
    required this.accent,
    required this.cta,
    required this.meta,
    required this.onTap,
    this.expand = false,
  });

  final String title;
  final String description;
  final IconData icon;
  final Color accent;
  final String cta;
  final String meta;
  final VoidCallback onTap;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, size: 28, color: accent),
          ),
          const SizedBox(height: 18),
          Text(
            title,
            style: const TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            description,
            style: const TextStyle(
              fontSize: 14,
              color: AppColors.textSecondary,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 14),
          if (expand) const Spacer(),
          Text(
            meta,
            style: const TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: AppColors.textMuted,
            ),
          ),
          const SizedBox(height: 20),
          SizedBox(
            width: double.infinity,
            height: 52,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: accent),
              onPressed: onTap,
              icon: const Icon(Icons.arrow_forward, size: 18),
              label: Text(cta),
            ),
          ),
        ],
      ),
    );
  }
}

/// Screen #1: Employee Tablet Login (Code + Auto Name + Large 4-Digit PIN Keypad)
class EmployeeLoginScreen extends ConsumerStatefulWidget {
  const EmployeeLoginScreen({super.key});

  @override
  ConsumerState<EmployeeLoginScreen> createState() =>
      _EmployeeLoginScreenState();
}

class _EmployeeLoginScreenState extends ConsumerState<EmployeeLoginScreen> {
  final _codeController = TextEditingController(
    text: AppConfig.isDemo ? '00101' : '',
  );
  final _inviteCtrl = TextEditingController();
  String _pin = '';
  String? _error;
  String? _liveMatchedName;
  bool _lookingUp = false;

  @override
  void dispose() {
    _codeController.dispose();
    _inviteCtrl.dispose();
    super.dispose();
  }

  Future<void> _lookupLiveEmployee() async {
    setState(() {
      _error = null;
      _liveMatchedName = null;
      _lookingUp = true;
    });
    try {
      final name = await ref
          .read(demoAppProvider.notifier)
          .lookupEmployeeLive(_codeController.text);
      if (mounted) {
        setState(() {
          _liveMatchedName = name;
          _lookingUp = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString().replaceFirst('Exception: ', '');
          _lookingUp = false;
        });
      }
    }
  }

  Future<void> _enrollKiosk() async {
    final err = await ref
        .read(demoAppProvider.notifier)
        .enrollKioskLive(_inviteCtrl.text);
    if (!mounted) return;
    setState(() => _error = err);
  }

  Future<void> _submitLogin() async {
    if (!AppConfig.isDemo) {
      final err = await ref
          .read(demoAppProvider.notifier)
          .loginEmployeeLive(_codeController.text, _pin);
      if (!mounted) return;
      if (err == null) {
        setState(() => _error = null);
        context.go('/employee/dashboard');
      } else {
        setState(() {
          _error = err;
          _pin = '';
        });
      }
      return;
    }
    final ok = ref
        .read(demoAppProvider.notifier)
        .loginEmployee(_codeController.text, _pin);
    if (ok) {
      setState(() => _error = null);
      context.go('/employee/dashboard');
    } else {
      final s = ref.read(demoAppProvider).strings;
      setState(() {
        _error = s.invalidPin;
        _pin = '';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = ref.watch(demoAppProvider);
    final s = app.strings;
    final code = _codeController.text.trim();
    final matched =
        app.employees.where((e) => e.code == code).firstOrNull;
    final isWide = MediaQuery.sizeOf(context).width >= 820;
    final kiosk = app.kiosk;
    final isLiveUnenrolled = !AppConfig.isDemo && kiosk == null;

    final employeeCard = Card(
      child: Padding(
        padding: const EdgeInsets.all(22),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  isLiveUnenrolled ? Icons.warning_amber_outlined : Icons.verified_outlined,
                  size: 18,
                  color: isLiveUnenrolled ? const Color(0xFFB45309) : AppColors.green,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    AppConfig.isDemo
                        ? '${s.registeredTabletBadge} • TAB-MCH-01'
                        : isLiveUnenrolled
                            ? 'Unenrolled Browser — Kiosk Authorization Required'
                            : '${s.registeredTabletBadge} • ${kiosk?.deviceCode ?? ''}',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: isLiveUnenrolled ? const Color(0xFFB45309) : AppColors.green,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            if (isLiveUnenrolled) ...[
              const Text(
                'Enter the one-time enrollment invite token generated by the Plant Head to authorize this development kiosk.',
                style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _inviteCtrl,
                decoration: const InputDecoration(
                  labelText: 'One-Time Enrollment Token',
                  prefixIcon: Icon(Icons.qr_code_2),
                ),
              ),
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: FilledButton.icon(
                  onPressed: app.isLiveLoading ? null : _enrollKiosk,
                  icon: const Icon(Icons.tablet_android_outlined),
                  label: const Text('Enroll This Development Tablet'),
                ),
              ),
            ] else ...[
              Text(
                s.enterEmployeeCode,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _codeController,
                      keyboardType: TextInputType.number,
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1.5,
                      ),
                      decoration: InputDecoration(
                        prefixIcon: const Icon(Icons.badge_outlined),
                        hintText: AppConfig.isDemo ? '00101' : '0001',
                      ),
                      onChanged: (_) => setState(() {
                        _error = null;
                        _liveMatchedName = null;
                      }),
                    ),
                  ),
                  if (!AppConfig.isDemo) ...[
                    const SizedBox(width: 8),
                    SizedBox(
                      height: 54,
                      child: OutlinedButton(
                        onPressed: _lookingUp || code.isEmpty ? null : _lookupLiveEmployee,
                        child: _lookingUp
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Text('Lookup'),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 14),
              if (AppConfig.isDemo) ...[
                // Quick-pick demo employees (DEMO mode ONLY!)
                Row(
                  children: [
                    for (var i = 0; i < 2; i++) ...[
                      if (i > 0) const SizedBox(width: 8),
                      Expanded(
                        child: Builder(builder: (context) {
                          final e = app.employees.where((x) => x.isActive).elementAt(i);
                          return ChoiceChip(
                            label: Text(
                              '${e.code} • ${e.name.split(' ').first}',
                              overflow: TextOverflow.ellipsis,
                            ),
                            selected: code == e.code,
                            onSelected: (_) => setState(() {
                              _codeController.text = e.code;
                              _error = null;
                            }),
                          );
                        }),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    for (var i = 2; i < 4; i++) ...[
                      if (i > 2) const SizedBox(width: 8),
                      Expanded(
                        child: Builder(builder: (context) {
                          final e = app.employees.where((x) => x.isActive).elementAt(i);
                          return ChoiceChip(
                            label: Text(
                              '${e.code} • ${e.name.split(' ').first}',
                              overflow: TextOverflow.ellipsis,
                            ),
                            selected: code == e.code,
                            onSelected: (_) => setState(() {
                              _codeController.text = e.code;
                              _error = null;
                            }),
                          );
                        }),
                      ),
                    ],
                  ],
                ),
              ],
            ],
            const SizedBox(height: 18),
            // Matched employee card
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: (AppConfig.isDemo ? (matched != null && matched.isActive) : _liveMatchedName != null)
                    ? AppColors.blueSoft
                    : AppColors.background,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: (AppConfig.isDemo ? (matched != null && matched.isActive) : _liveMatchedName != null)
                      ? AppColors.blue.withValues(alpha: 0.35)
                      : AppColors.border,
                ),
              ),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 26,
                    backgroundColor: (AppConfig.isDemo ? matched != null : _liveMatchedName != null)
                        ? AppColors.navy
                        : AppColors.borderStrong,
                    child: Text(
                      AppConfig.isDemo
                          ? (matched != null
                              ? matched.name.split(' ').map((p) => p[0]).take(2).join()
                              : '?')
                          : (_liveMatchedName != null ? 'OK' : '?'),
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          AppConfig.isDemo
                              ? (matched?.name ?? 'Employee not found')
                              : (_liveMatchedName ?? 'Enter employee code & tap Lookup'),
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          AppConfig.isDemo
                              ? (matched == null
                                  ? 'Enter a valid active employee code (e.g., 00101).'
                                  : '${matched.designation} • ${matched.isContract ? "Contract" : "Direct"} • ${matched.isActive ? "Active" : "Inactive"}')
                              : (_liveMatchedName != null
                                  ? 'Verified via enrolled tablet ${kiosk?.deviceCode ?? ""}'
                                  : 'Server-side PIN auth • Inactive accounts blocked'),
                          style: const TextStyle(
                            fontSize: 13,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            InfoNoticeBar(
              message: AppConfig.isDemo
                  ? 'DEMO PIN for all active demo employees: 1234. In Stage 2+, PIN verification runs server-side with hashing, throttling & lockout.'
                  : 'Connected to VMIPL-ProTrack-Dev. PIN is verified server-side via PBKDF2-SHA256 (210k rounds) with throttling & lockout.',
              color: AppConfig.isDemo ? const Color(0xFFB45309) : AppColors.green,
              backgroundColor: AppConfig.isDemo ? AppColors.orangeSoft : const Color(0xFFE8F5E9),
              icon: Icons.security_outlined,
            ),
          ],
        ),
      ),
    );

    final pinCard = Card(
      child: Padding(
        padding: const EdgeInsets.all(22),
        child: Column(
          children: [
            Text(
              s.enterFourDigitPin,
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: AppColors.navy,
              ),
            ),
            const SizedBox(height: 14),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: List.generate(4, (i) {
                final filled = i < _pin.length;
                return Container(
                  width: 52,
                  height: 52,
                  margin: const EdgeInsets.symmetric(horizontal: 6),
                  decoration: BoxDecoration(
                    color: filled ? AppColors.navy : AppColors.background,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: filled ? AppColors.navy : AppColors.borderStrong,
                      width: 1.5,
                    ),
                  ),
                  alignment: Alignment.center,
                  child: filled
                      ? const Icon(Icons.circle, size: 14, color: Colors.white)
                      : null,
                );
              }),
            ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(
                _error!,
                style: const TextStyle(
                  color: AppColors.red,
                  fontWeight: FontWeight.w600,
                  fontSize: 13,
                ),
              ),
            ],
            const SizedBox(height: 18),
            NumericKeypad(
              onDigit: (d) {
                if (_pin.length < 4) {
                  setState(() {
                    _pin += d;
                    _error = null;
                  });
                }
              },
              onBackspace: () {
                if (_pin.isNotEmpty) {
                  setState(() => _pin = _pin.substring(0, _pin.length - 1));
                }
              },
              onClear: () => setState(() {
                _pin = '';
                _error = null;
              }),
            ),
            const SizedBox(height: 6),
            SizedBox(
              width: double.infinity,
              height: 56,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: AppColors.blue),
                onPressed:
                    (_pin.length == 4 && matched != null && matched.isActive)
                        ? _submitLogin
                        : null,
                icon: const Icon(Icons.login),
                label: Text(s.signIn),
              ),
            ),
          ],
        ),
      ),
    );

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          tooltip: s.back,
          onPressed: () => context.go('/'),
        ),
        title: Row(
          children: [
            const CompanyLogoMark(size: 32),
            const SizedBox(width: 10),
            Flexible(
              child: Text(
                s.employeePortal,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
        actions: [
          if (isWide) ...[
            DemoBadge(label: s.demoBanner),
            const SizedBox(width: 8),
          ],
          const ConnectionBadge(),
          const SizedBox(width: 8),
          const LanguageSelector(compact: true),
          const SizedBox(width: 12),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 940),
              child: isWide
                  ? IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(flex: 6, child: employeeCard),
                          const SizedBox(width: 20),
                          Expanded(flex: 5, child: pinCard),
                        ],
                      ),
                    )
                  : Column(
                      children: [
                        employeeCard,
                        const SizedBox(height: 16),
                        pinCard,
                      ],
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Screen #2: Management Portal Login with quick DEMO role sign-ins.
class ManagementLoginScreen extends ConsumerStatefulWidget {
  const ManagementLoginScreen({super.key});

  @override
  ConsumerState<ManagementLoginScreen> createState() =>
      _ManagementLoginScreenState();
}

class _ManagementLoginScreenState extends ConsumerState<ManagementLoginScreen> {
  final _emailCtrl = TextEditingController(
    text: AppConfig.isDemo ? 'Vivek Mittal' : '',
  );
  final _passCtrl = TextEditingController(
    text: AppConfig.isDemo ? '••••••••' : '',
  );
  bool _obscurePassword = true;
  String? _error;
  String? _info;

  @override
  void dispose() {
    _emailCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  void _enterAccount(AuthenticatedSession acct) {
    ref.read(demoAppProvider.notifier).loginManagementSession(acct);
    context.go(RoleDashboardConfig.forRole(acct.role).homeRoute);
  }

  Future<void> _submitLiveLogin() async {
    setState(() {
      _error = null;
      _info = null;
    });
    final err = await ref
        .read(demoAppProvider.notifier)
        .loginManagementLive(_emailCtrl.text, _passCtrl.text);
    if (!mounted) return;
    if (err != null) {
      setState(() => _error = err);
      return;
    }
    final role = ref.read(demoAppProvider).session?.role;
    if (role != null) {
      context.go(RoleDashboardConfig.forRole(role).homeRoute);
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = ref.watch(demoAppProvider);
    final s = app.strings;
    final accounts = DemoSeed.managementAccounts();
    final metaFor = {
      UserRole.plantHead: (
        Icons.admin_panel_settings_outlined,
        AppColors.navy,
        'All 5 BUs • Full Admin, Rates, Financials & Audit',
      ),
      UserRole.operationalHead: (
        Icons.analytics_outlined,
        AppColors.blue,
        'All Active BUs • Ops & Read-Only Financials (No Admin)',
      ),
      UserRole.productionSupervisor: (
        Icons.fact_check_outlined,
        AppColors.green,
        'Machining BU • Quantities Only (ZERO Financials)',
      ),
      UserRole.qualitySupervisor: (
        Icons.verified_outlined,
        const Color(0xFFB45309),
        'Machining BU • FPI & Holds Only (ZERO Financials)',
      ),
    };

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => context.go('/'),
        ),
        title: Row(
          children: [
            const CompanyLogoMark(size: 32),
            const SizedBox(width: 10),
            Flexible(
              child: Text(
                s.managementPortal,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
        actions: [
          const ConnectionBadge(),
          const SizedBox(width: 8),
          const LanguageSelector(compact: true),
          const SizedBox(width: 12),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 880),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  DemoBadge(
                    label: AppConfig.isDemo
                        ? s.demoBanner
                        : 'DEVELOPMENT — Supabase Connected (VMIPL-ProTrack-Dev)',
                  ),
                  const SizedBox(height: 16),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final wide = constraints.maxWidth >= 700;
                      final formCard = Card(
                        child: Padding(
                          padding: const EdgeInsets.all(22),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Account Sign In',
                                style: TextStyle(
                                  fontSize: 19,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.navy,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                AppConfig.isDemo
                                    ? 'Sign in with your username and password.'
                                    : 'Enter your assigned username and password. Role opens automatically.',
                                style: const TextStyle(
                                  fontSize: 13,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                              if (_error != null) ...[
                                const SizedBox(height: 12),
                                InfoNoticeBar(
                                  message: _error!,
                                  color: Colors.red.shade800,
                                  backgroundColor: const Color(0xFFFDECEC),
                                  icon: Icons.error_outline,
                                ),
                              ],
                              if (_info != null) ...[
                                const SizedBox(height: 12),
                                InfoNoticeBar(
                                  message: _info!,
                                  color: AppColors.green,
                                  backgroundColor: const Color(0xFFE8F5E9),
                                  icon: Icons.check_circle_outline,
                                ),
                              ],
                              const SizedBox(height: 18),
                              TextField(
                                key: const Key('mgmt_username_field'),
                                controller: _emailCtrl,
                                textInputAction: TextInputAction.next,
                                decoration: const InputDecoration(
                                  labelText: 'Username',
                                  prefixIcon: Icon(Icons.person_outline),
                                ),
                              ),
                              const SizedBox(height: 14),
                              TextField(
                                key: const Key('mgmt_password_field'),
                                controller: _passCtrl,
                                obscureText: _obscurePassword,
                                onSubmitted: (_) {
                                  if (!app.isLiveLoading) {
                                    if (AppConfig.isDemo) {
                                      _enterAccount(accounts.first);
                                    } else {
                                      _submitLiveLogin();
                                    }
                                  }
                                },
                                decoration: InputDecoration(
                                  labelText: 'Password',
                                  prefixIcon: const Icon(Icons.lock_outline),
                                  suffixIcon: IconButton(
                                    tooltip: _obscurePassword
                                        ? 'Show password'
                                        : 'Hide password',
                                    icon: Icon(
                                      _obscurePassword
                                          ? Icons.visibility_outlined
                                          : Icons.visibility_off_outlined,
                                    ),
                                    onPressed: () => setState(
                                      () =>
                                          _obscurePassword = !_obscurePassword,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 18),
                              SizedBox(
                                width: double.infinity,
                                height: 50,
                                child: FilledButton(
                                  key: const Key('mgmt_login_btn'),
                                  onPressed: app.isLiveLoading
                                      ? null
                                      : (AppConfig.isDemo
                                          ? () => _enterAccount(accounts.first)
                                          : _submitLiveLogin),
                                  child: app.isLiveLoading
                                      ? const SizedBox(
                                          width: 18,
                                          height: 18,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                            color: Colors.white,
                                          ),
                                        )
                                      : Text(AppConfig.isDemo
                                          ? 'Sign In (Demo Plant Head)'
                                          : 'Login'),
                                ),
                              ),
                              if (!AppConfig.isDemo) ...[
                                const SizedBox(height: 8),
                                Center(
                                  child: TextButton(
                                    onPressed: app.isLiveLoading
                                        ? null
                                        : () {
                                            setState(() => _info =
                                                'Contact Master Admin (Plant Head) to reset your account password.');
                                          },
                                    child: const Text('Forgot Password?'),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      );

                      final quickRoles = Card(
                        child: Padding(
                          padding: const EdgeInsets.all(22),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Quick Demo Role Accounts',
                                style: TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.navy,
                                ),
                              ),
                              const SizedBox(height: 12),
                              for (final acct in accounts) ...[
                                Builder(builder: (context) {
                                  final m = metaFor[acct.role]!;
                                  return InkWell(
                                    borderRadius: BorderRadius.circular(10),
                                    onTap: () => _enterAccount(acct),
                                    child: Container(
                                      padding: const EdgeInsets.all(12),
                                      decoration: BoxDecoration(
                                        borderRadius: BorderRadius.circular(10),
                                        border:
                                            Border.all(color: AppColors.border),
                                      ),
                                      child: Row(
                                        children: [
                                          Icon(m.$1, color: m.$2, size: 22),
                                          const SizedBox(width: 12),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  '${acct.fullName} — ${acct.designation}',
                                                  style: const TextStyle(
                                                    fontWeight: FontWeight.w700,
                                                    fontSize: 13.5,
                                                  ),
                                                ),
                                                Text(
                                                  m.$3,
                                                  style: const TextStyle(
                                                    fontSize: 11.5,
                                                    color:
                                                        AppColors.textSecondary,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                          const Icon(Icons.chevron_right,
                                              color: AppColors.textMuted),
                                        ],
                                      ),
                                    ),
                                  );
                                }),
                                const SizedBox(height: 8),
                              ],
                            ],
                          ),
                        ),
                      );

                      if (!AppConfig.isDemo) {
                        return Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 460),
                            child: formCard,
                          ),
                        );
                      }
                      if (wide) {
                        return Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(flex: 5, child: formCard),
                            const SizedBox(width: 18),
                            Expanded(flex: 6, child: quickRoles),
                          ],
                        );
                      }
                      return Column(
                        children: [
                          formCard,
                          const SizedBox(height: 16),
                          quickRoles,
                        ],
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
