import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/security/rbac.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/notification_sound.dart';
import '../../core/widgets/industrial_widgets.dart';
import '../../data/demo/demo_state.dart';
import '../../data/live/live_sync_service.dart';
import '../../core/config/app_config.dart';
import '../../domain/entities/entities.dart';

IconData _iconFor(String name) => switch (name) {
      'dashboard' => Icons.dashboard_outlined,
      'precision' => Icons.precision_manufacturing_outlined,
      'fact_check' => Icons.fact_check_outlined,
      'verified' => Icons.verified_outlined,
      'rupee' => Icons.currency_rupee,
      'analytics' => Icons.analytics_outlined,
      'engineering' => Icons.engineering_outlined,
      'dataset' => Icons.dataset_outlined,
      'upload' => Icons.upload_file_outlined,
      'assessment' => Icons.assessment_outlined,
      'admin' => Icons.admin_panel_settings_outlined,
      'tablet' => Icons.tablet_android_outlined,
      'factory' => Icons.factory_outlined,
      'lock' => Icons.lock_clock_outlined,
      'history' => Icons.history_outlined,
      'settings' => Icons.settings_outlined,
      'trending' => Icons.trending_up_outlined,
      'warning' => Icons.warning_amber_outlined,
      'check_circle' => Icons.check_circle_outline,
      'people' => Icons.groups_outlined,
      'machine' => Icons.memory_outlined,
      'hourglass' => Icons.hourglass_top,
      'cancel' => Icons.cancel_outlined,
      'refresh' => Icons.refresh,
      'pause' => Icons.pause_circle_outline,
      'description' => Icons.description_outlined,
      _ => Icons.circle_outlined,
    };

/// Strictly permission-driven Management Portal shell.
/// Navigation items come EXCLUSIVELY from [RoleNavigationConfiguration.itemsFor]
/// (desktop sidebar AND mobile drawer). Zero hardcoded cross-role shortcuts.
class ManagementScaffold extends ConsumerStatefulWidget {
  const ManagementScaffold({
    super.key,
    required this.pageTitle,
    required this.activeRoute,
    required this.body,
  });

  final String pageTitle;
  final String activeRoute;
  final Widget body;

  @override
  ConsumerState<ManagementScaffold> createState() => _ManagementScaffoldState();
}

class _ManagementScaffoldState extends ConsumerState<ManagementScaffold> {
  bool _collapsed = false;

  void _logout() {
    ref.read(demoAppProvider.notifier).logoutManagement();
    context.go('/management/login');
  }

  @override
  Widget build(BuildContext context) {
    final app = ref.watch(demoAppProvider);
    final session = app.session;
    final s = app.strings;
    final isDesktop = MediaQuery.sizeOf(context).width >= 1024;
    final navItems = RoleNavigationConfiguration.itemsFor(session);
    final roleCfg =
        session != null ? RoleDashboardConfig.forRole(session.role) : null;
    final nowLabel = AppFormatters.dateTimeIst(DateTime.now());

    Widget buildSidebarContent({required bool compact}) {
      return Material(
        color: AppColors.navy,
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: compact ? 10 : 16,
                  vertical: 14,
                ),
                child: Row(
                  mainAxisAlignment: compact
                      ? MainAxisAlignment.center
                      : MainAxisAlignment.start,
                  children: [
                    const CompanyLogoMark(size: 34, light: true),
                    if (!compact) ...[
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'VMI ProTrack',
                              style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w800,
                                fontSize: 15,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                            Text(
                              roleCfg?.title ?? 'Portal',
                              style: const TextStyle(
                                color: Color(0xFF93C5FD),
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (!compact && session != null) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: AppColors.navyLight.withValues(alpha: 0.65),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          session.fullName,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          session.designation,
                          style: const TextStyle(
                            color: Color(0xFFCBD5E1),
                            fontSize: 11.5,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          session.buScope.label,
                          style: const TextStyle(
                            color: Color(0xFF93C5FD),
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              const Divider(color: Color(0xFF264063)),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  children: [
                    for (final item in navItems) ...[
                      Builder(builder: (context) {
                        final selected = widget.activeRoute == item.route;
                        return Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 1.5,
                          ),
                          child: Material(
                            color: selected
                                ? AppColors.blue
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(8),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(8),
                              onTap: () {
                                if (!isDesktop) {
                                  Navigator.of(context).pop();
                                }
                                context.go(item.route);
                              },
                              child: Padding(
                                padding: EdgeInsets.symmetric(
                                  horizontal: compact ? 0 : 12,
                                  vertical: 10,
                                ),
                                child: Row(
                                  mainAxisAlignment: compact
                                      ? MainAxisAlignment.center
                                      : MainAxisAlignment.start,
                                  children: [
                                    Icon(
                                      _iconFor(item.iconName),
                                      size: 19,
                                      color: selected
                                          ? Colors.white
                                          : const Color(0xFFCBD5E1),
                                    ),
                                    if (!compact) ...[
                                      const SizedBox(width: 11),
                                      Expanded(
                                        child: Text(
                                          item.label,
                                          style: TextStyle(
                                            color: selected
                                                ? Colors.white
                                                : const Color(0xFFE2E8F0),
                                            fontWeight: selected
                                                ? FontWeight.w700
                                                : FontWeight.w500,
                                            fontSize: 13,
                                          ),
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                          ),
                        );
                      }),
                    ],
                  ],
                ),
              ),
              const Divider(color: Color(0xFF264063)),
              Padding(
                padding: const EdgeInsets.all(8),
                child: Column(
                  children: [
                    if (isDesktop)
                      IconButton(
                        tooltip: _collapsed ? 'Expand menu' : 'Collapse menu',
                        color: const Color(0xFFCBD5E1),
                        icon: Icon(
                          _collapsed
                              ? Icons.chevron_right
                              : Icons.chevron_left,
                        ),
                        onPressed: () =>
                            setState(() => _collapsed = !_collapsed),
                      ),
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.symmetric(
                        horizontal: compact ? 4 : 8,
                      ),
                      leading: const Icon(Icons.logout,
                          size: 18, color: Color(0xFFFCA5A5)),
                      title: compact
                          ? null
                          : Text(
                              s.logout,
                              style: const TextStyle(
                                color: Color(0xFFFCA5A5),
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                      onTap: _logout,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }

    final topBar = AppBar(
      automaticallyImplyLeading: !isDesktop,
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            widget.pageTitle,
            style: TextStyle(
              fontSize: isDesktop ? 17 : 15,
              fontWeight: FontWeight.w700,
            ),
            overflow: TextOverflow.ellipsis,
          ),
          if (session != null && isDesktop)
            Text(
              '${session.fullName} • ${session.designation} • Role: ${session.role.label} • Scope: ${session.buScope.label} • $nowLabel',
              style: const TextStyle(
                fontSize: 11.5,
                color: AppColors.textSecondary,
              ),
              overflow: TextOverflow.ellipsis,
            ),
        ],
      ),
      actions: [
        if (isDesktop) ...[
          DemoBadge(label: s.demoBanner),
          const SizedBox(width: 8),
        ],
        const ConnectionBadge(),
        const SizedBox(width: 4),
        if (session != null) _NotificationBell(session: session),
        const SizedBox(width: 4),
        LanguageSelector(compact: !isDesktop),
        if (isDesktop) ...[
          const SizedBox(width: 6),
          IconButton(
            tooltip: s.logout,
            icon: const Icon(Icons.logout, size: 20, color: AppColors.navy),
            onPressed: _logout,
          ),
        ],
        const SizedBox(width: 10),
      ],
    );

    if (isDesktop) {
      return Scaffold(
        body: Row(
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              width: _collapsed ? 70 : 254,
              child: buildSidebarContent(compact: _collapsed),
            ),
            Expanded(
              child: Column(
                children: [
                  topBar,
                  const Divider(height: 1),
                  Expanded(child: widget.body),
                ],
              ),
            ),
          ],
        ),
      );
    }

    return Scaffold(
      appBar: topBar,
      drawer: Drawer(
        width: 274,
        child: buildSidebarContent(compact: false),
      ),
      body: widget.body,
    );
  }
}

/// Role-scoped notification bell fed from `fn_get_notifications_for_caller()`
/// in live mode (and derived safely in demo mode). Deduplicates items and
/// routes directly to the matching module when tapped.
class _NotificationBell extends ConsumerStatefulWidget {
  const _NotificationBell({required this.session});
  final AuthenticatedSession session;

  @override
  ConsumerState<_NotificationBell> createState() => _NotificationBellState();
}

class _NotificationBellState extends ConsumerState<_NotificationBell> {
  List<Map<String, dynamic>> _items = const [];
  bool _loading = false;
  DateTime? _lastFetch;

  @override
  void initState() {
    super.initState();
    if (!AppConfig.isDemo) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _refresh());
    }
  }

  Future<void> _refresh() async {
    if (AppConfig.isDemo || _loading) return;
    if (_lastFetch != null &&
        DateTime.now().difference(_lastFetch!) < const Duration(seconds: 20)) {
      return;
    }
    setState(() => _loading = true);
    try {
      final rows = await ref
          .read(liveBackendServiceProvider)
          .fetchNotifications();
      final seen = <String>{};
      final dedup = <Map<String, dynamic>>[];
      for (final r in rows) {
        final key = '${r['category']}|${r['title']}|${r['route_hint']}';
        if (seen.add(key)) dedup.add(r);
      }
      if (mounted) {
        setState(() {
          _items = dedup;
          _lastFetch = DateTime.now();
        });
      }
    } catch (_) {
      // Quietly degrade; bell stays accessible on manual open.
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  List<Map<String, dynamic>> _effectiveItems() {
    if (!AppConfig.isDemo) return _items;
    final app = ref.read(demoAppProvider);
    final role = widget.session.role;
    final out = <Map<String, dynamic>>[];
    final holds = app.jobs
        .where((j) => j.fpiStatus == FpiStatus.qualityHold)
        .length;
    final pendingFpi = app.jobs
        .where((j) => j.fpiStatus == FpiStatus.pendingQualityApproval)
        .length;
    final pendingQty =
        app.jobs.where((j) => j.status == JobStatus.submitted).length;
    final returned =
        app.jobs.where((j) => j.status == JobStatus.returned).length;

    if (pendingFpi > 0 &&
        (role == UserRole.qualitySupervisor ||
            role == UserRole.plantHead ||
            role == UserRole.operationalHead)) {
      out.add({
        'category': 'FPI',
        'title': '$pendingFpi inspection${pendingFpi == 1 ? '' : 's'} awaiting approval',
        'subtitle': 'Review actual observations and release approved batches.',
        'severity': 'warning',
        'route_hint': role == UserRole.qualitySupervisor
            ? '/management/qc/pending'
            : role == UserRole.operationalHead
                ? '/management/ops/quality'
                : '/management/quality-management',
      });
    }
    if (holds > 0) {
      out.add({
        'category': 'HOLD',
        'title': '$holds active quality hold${holds == 1 ? '' : 's'}',
        'subtitle': 'Corrective action & reinspection required.',
        'severity': 'critical',
        'route_hint': role == UserRole.qualitySupervisor
            ? '/management/qc/holds'
            : role == UserRole.productionSupervisor
                ? '/management/prod/quality'
                : role == UserRole.operationalHead
                    ? '/management/ops/quality'
                    : '/management/quality-management',
      });
    }
    if (pendingQty > 0 && role != UserRole.qualitySupervisor) {
      out.add({
        'category': 'APPROVAL',
        'title': '$pendingQty job${pendingQty == 1 ? '' : 's'} pending quantity approval',
        'subtitle': 'Verify completed production quantities.',
        'severity': 'info',
        'route_hint': role == UserRole.productionSupervisor
            ? '/management/prod/approvals'
            : role == UserRole.operationalHead
                ? '/management/ops/approvals'
                : '/management/production-approvals',
      });
    }
    if (returned > 0 && role != UserRole.qualitySupervisor) {
      out.add({
        'category': 'RETURNED',
        'title': '$returned job${returned == 1 ? '' : 's'} returned for correction',
        'subtitle': 'Awaiting employee resubmission.',
        'severity': 'warning',
        'route_hint': role == UserRole.productionSupervisor
            ? '/management/prod/approvals'
            : role == UserRole.operationalHead
                ? '/management/ops/alerts'
                : '/management/production-approvals',
      });
    }
    return out;
  }

  Future<void> _showDialog() async {
    NotificationSound.unlockAudio();
    _lastFetch = null;
    await _refresh();
    if (!mounted) return;
    final items = _effectiveItems();
    if (items.any((n) => n['requires_sound'] == true && n['is_read'] != true)) {
      NotificationSound.play(
        critical: items.any((n) => n['severity'] == 'critical'),
      );
    }
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            const Icon(Icons.notifications_outlined, color: AppColors.navy),
            const SizedBox(width: 8),
            const Text('Notifications',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
            const Spacer(),
            if (!AppConfig.isDemo && items.isNotEmpty)
              TextButton(
                onPressed: () async {
                  await ref
                      .read(liveBackendServiceProvider)
                      .markAllNotificationsRead();
                  if (ctx.mounted) Navigator.pop(ctx);
                  _lastFetch = null;
                  await _refresh();
                },
                child: const Text('Mark all read', style: TextStyle(fontSize: 11.5)),
              ),
            IconButton(
              tooltip: NotificationSound.muted ? 'Unmute sound' : 'Mute sound',
              icon: Icon(
                NotificationSound.muted ? Icons.volume_off : Icons.volume_up,
                size: 18,
              ),
              onPressed: () {
                setState(() => NotificationSound.muted = !NotificationSound.muted);
                if (!NotificationSound.muted) NotificationSound.play();
              },
            ),
            Text('${items.length}',
                style: const TextStyle(
                    fontSize: 12.5,
                    color: AppColors.textSecondary,
                    fontWeight: FontWeight.w600)),
          ],
        ),
        content: SizedBox(
          width: 440,
          child: items.isEmpty
              ? const Padding(
                  padding: EdgeInsets.symmetric(vertical: 20),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.check_circle_outline,
                          color: AppColors.green, size: 38),
                      SizedBox(height: 8),
                      Text('No pending notifications',
                          style: TextStyle(fontWeight: FontWeight.w600)),
                      SizedBox(height: 2),
                      Text('All queues for your role are clear.',
                          style: TextStyle(
                              fontSize: 12.5, color: AppColors.textSecondary)),
                    ],
                  ),
                )
              : ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 380),
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: items.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (_, i) {
                      final n = items[i];
                      final sev = (n['severity'] ?? 'info').toString();
                      final color = switch (sev) {
                        'critical' => AppColors.red,
                        'warning' => AppColors.orange,
                        _ => AppColors.blue,
                      };
                      final route = n['route_hint']?.toString();
                      return ListTile(
                        dense: true,
                        leading: Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            color: color.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Icon(
                            sev == 'critical'
                                ? Icons.gpp_maybe_outlined
                                : sev == 'warning'
                                    ? Icons.warning_amber_outlined
                                    : Icons.info_outline,
                            size: 18,
                            color: color,
                          ),
                        ),
                        title: Text(
                          (n['title'] ?? 'Notification').toString(),
                          style: const TextStyle(
                              fontSize: 13, fontWeight: FontWeight.w700),
                        ),
                        subtitle: Text(
                          (n['subtitle'] ?? n['body'] ?? '').toString(),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12),
                        ),
                        trailing: route != null && route.startsWith('/')
                            ? const Icon(Icons.chevron_right, size: 18)
                            : null,
                        onTap: route != null && route.startsWith('/')
                            ? () {
                                Navigator.of(ctx).pop();
                                context.go(route);
                              }
                            : null,
                      );
                    },
                  ),
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final count = _effectiveItems().length;
    return IconButton(
      tooltip: 'Notifications',
      onPressed: _showDialog,
      icon: Stack(
        clipBehavior: Clip.none,
        children: [
          const Icon(Icons.notifications_outlined,
              size: 21, color: AppColors.navy),
          if (count > 0)
            Positioned(
              right: -4,
              top: -4,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                constraints: const BoxConstraints(minWidth: 16, minHeight: 16),
                decoration: BoxDecoration(
                  color: AppColors.red,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Colors.white, width: 1.2),
                ),
                alignment: Alignment.center,
                child: Text(
                  count > 9 ? '9+' : '$count',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 9.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
