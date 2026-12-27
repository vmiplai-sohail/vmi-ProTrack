/// Stage 3.1 — Simplified Settings Hub for Plant Head (Vivek Mittal).
/// Consolidates Users, Roles, Tablet Management, Shifts, Audit History,
/// Monthly Closing, System Configuration & DEV-only Reset Demo Data.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/config/app_config.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/notification_sound.dart';
import '../../core/widgets/async_action_button.dart';
import '../../data/demo/demo_state.dart';
import '../../data/live/live_sync_service.dart';
import '../management/management_shell.dart';

class SettingsHubScreen extends ConsumerStatefulWidget {
  const SettingsHubScreen({super.key});

  @override
  ConsumerState<SettingsHubScreen> createState() => _SettingsHubScreenState();
}

class _SettingsHubScreenState extends ConsumerState<SettingsHubScreen> {
  int? _selectedTimeout;
  int _rem1 = 5;
  int _rem2 = 10;
  int _esc = 15;
  bool _soundOn = true;

  @override
  Widget build(BuildContext context) {
    final live = ref.read(liveBackendServiceProvider);
    final currentTimeout = _selectedTimeout ?? live.employeeIdleTimeoutSeconds;
    final safeTimeout = const [60, 120, 300, 600].contains(currentTimeout)
        ? currentTimeout
        : 300;
    final tiles = [
      ('User Management', 'Manage accounts & access', Icons.people_outline, '/management/users'),
      ('Role Permissions', 'View 6-role access rules', Icons.admin_panel_settings_outlined, '/management/masters/user-roles'),
      ('Tablet Management', 'Enroll & authorize shop-floor tablets', Icons.tablet_android_outlined, '/management/devices'),
      ('Shift Settings', 'Day (8AM–8PM) & Night (8PM–8AM)', Icons.schedule_outlined, '/management/masters/shifts'),
      ('Audit History', 'Complete activity & approval trail', Icons.history_outlined, '/management/audit-logs'),
      ('Engineering Drawings', 'Upload & view drawing files & SOPs', Icons.architecture_outlined, '/management/masters/drawings'),
      ('Google Sheets Integration', 'Live 20-tab one-way reporting sync', Icons.table_chart_outlined, '/management/settings/google-sheets'),
      ('System Configuration', 'Time zone, currency & PIN policy', Icons.settings_outlined, '/management/masters/settings'),
    ];

    return ManagementScaffold(
      pageTitle: 'Settings',
      activeRoute: '/management/settings',
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Wrap(
                  spacing: 16,
                  runSpacing: 12,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    const CircleAvatar(
                      backgroundColor: AppColors.blueSoft,
                      child: Icon(Icons.timer_outlined, color: AppColors.navy),
                    ),
                    const SizedBox(
                      width: 280,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Employee Inactivity Auto-Logout',
                            style: TextStyle(
                                fontWeight: FontWeight.w800, fontSize: 14.5),
                          ),
                          Text(
                            'Automatically logs out idle shop-floor tablets after a 30-second warning.',
                            style: TextStyle(
                                fontSize: 12, color: AppColors.textSecondary),
                          ),
                        ],
                      ),
                    ),
                    SizedBox(
                      width: 170,
                      child: DropdownButtonFormField<int>(
                        key: ValueKey('timeout_$safeTimeout'),
                        initialValue: safeTimeout,
                        isDense: true,
                        decoration: const InputDecoration(
                            labelText: 'Timeout', isDense: true),
                        items: const [
                          DropdownMenuItem(value: 60, child: Text('1 minute')),
                          DropdownMenuItem(value: 120, child: Text('2 minutes')),
                          DropdownMenuItem(value: 300, child: Text('5 minutes')),
                          DropdownMenuItem(value: 600, child: Text('10 minutes')),
                        ],
                        onChanged: (v) {
                          if (v != null) setState(() => _selectedTimeout = v);
                        },
                      ),
                    ),
                    AsyncActionButton(
                      label: 'Save Timeout',
                      loadingLabel: 'Saving...',
                      onPressed: () async {
                        if (AppConfig.isDemo) {
                          live.employeeIdleTimeoutSeconds = safeTimeout;
                          if (!context.mounted) return false;
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                  'Timeout set to ${safeTimeout ~/ 60} min.'),
                            ),
                          );
                          return true;
                        }
                        final err = await live.updateInactivityTimeout(safeTimeout);
                        if (!context.mounted) return false;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(err != null
                                ? friendlyErrorMessage(err)
                                : 'Employee inactivity timeout updated to ${safeTimeout ~/ 60} minute(s).'),
                            backgroundColor:
                                err != null ? AppColors.red : AppColors.green,
                          ),
                        );
                        return err == null;
                      },
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Wrap(
                  spacing: 14,
                  runSpacing: 12,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    const CircleAvatar(
                      backgroundColor: AppColors.orangeSoft,
                      child: Icon(Icons.notifications_active_outlined,
                          color: Color(0xFFB45309)),
                    ),
                    const SizedBox(
                      width: 240,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Notification Sound & Escalation',
                            style: TextStyle(
                                fontWeight: FontWeight.w800, fontSize: 14.5),
                          ),
                          Text(
                            'FPI reminders and Quality Supervisor escalation timers (minutes).',
                            style: TextStyle(
                                fontSize: 12, color: AppColors.textSecondary),
                          ),
                        ],
                      ),
                    ),
                    SizedBox(
                      width: 110,
                      child: DropdownButtonFormField<int>(
                        initialValue: _rem1,
                        isDense: true,
                        decoration: const InputDecoration(
                            labelText: 'Reminder 1', isDense: true),
                        items: const [
                          DropdownMenuItem(value: 3, child: Text('3 min')),
                          DropdownMenuItem(value: 5, child: Text('5 min')),
                          DropdownMenuItem(value: 10, child: Text('10 min')),
                        ],
                        onChanged: (v) {
                          if (v != null) setState(() => _rem1 = v);
                        },
                      ),
                    ),
                    SizedBox(
                      width: 110,
                      child: DropdownButtonFormField<int>(
                        initialValue: _rem2,
                        isDense: true,
                        decoration: const InputDecoration(
                            labelText: 'Reminder 2', isDense: true),
                        items: const [
                          DropdownMenuItem(value: 8, child: Text('8 min')),
                          DropdownMenuItem(value: 10, child: Text('10 min')),
                          DropdownMenuItem(value: 15, child: Text('15 min')),
                        ],
                        onChanged: (v) {
                          if (v != null) setState(() => _rem2 = v);
                        },
                      ),
                    ),
                    SizedBox(
                      width: 115,
                      child: DropdownButtonFormField<int>(
                        initialValue: _esc,
                        isDense: true,
                        decoration: const InputDecoration(
                            labelText: 'Escalation', isDense: true),
                        items: const [
                          DropdownMenuItem(value: 15, child: Text('15 min')),
                          DropdownMenuItem(value: 20, child: Text('20 min')),
                          DropdownMenuItem(value: 30, child: Text('30 min')),
                        ],
                        onChanged: (v) {
                          if (v != null) setState(() => _esc = v);
                        },
                      ),
                    ),
                    FilterChip(
                      avatar: Icon(
                        _soundOn ? Icons.volume_up : Icons.volume_off,
                        size: 16,
                      ),
                      label: Text(_soundOn ? 'Sound ON' : 'Muted'),
                      selected: _soundOn,
                      onSelected: (v) {
                        NotificationSound.unlockAudio();
                        setState(() {
                          _soundOn = v;
                          NotificationSound.muted = !v;
                        });
                        if (v) NotificationSound.play();
                      },
                    ),
                    OutlinedButton.icon(
                      onPressed: () {
                        NotificationSound.unlockAudio();
                        NotificationSound.play(critical: true);
                      },
                      icon: const Icon(Icons.music_note_outlined, size: 17),
                      label: const Text('Test Sound'),
                    ),
                    AsyncActionButton(
                      label: 'Save Alerts',
                      loadingLabel: 'Saving...',
                      onPressed: () async {
                        NotificationSound.muted = !_soundOn;
                        if (AppConfig.isDemo) return true;
                        final err = await live.updateNotificationSettings(
                          reminder1Min: _rem1,
                          reminder2Min: _rem2,
                          escalationMin: _esc,
                          soundEnabled: _soundOn,
                        );
                        if (!context.mounted) return false;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(err ?? 'Notification & escalation rules saved.'),
                            backgroundColor:
                                err != null ? AppColors.red : AppColors.green,
                          ),
                        );
                        return err == null;
                      },
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            LayoutBuilder(
              builder: (context, c) {
                final cols = c.maxWidth >= 1180
                    ? 4
                    : (c.maxWidth >= 900 ? 3 : (c.maxWidth >= 600 ? 2 : 1));
                final w = (c.maxWidth - (cols - 1) * 14) / cols;
                return Wrap(
                  spacing: 14,
                  runSpacing: 14,
                  children: tiles
                      .map((t) => SizedBox(
                            width: w,
                            child: Card(
                              child: ListTile(
                                leading: CircleAvatar(
                                  backgroundColor: AppColors.blueSoft,
                                  child: Icon(t.$3, color: AppColors.navy),
                                ),
                                title: Text(t.$1,
                                    style: const TextStyle(fontWeight: FontWeight.w700)),
                                subtitle: Text(t.$2, style: const TextStyle(fontSize: 12.5)),
                                trailing: const Icon(Icons.chevron_right),
                                onTap: () => context.go(t.$4),
                              ),
                            ),
                          ))
                      .toList(),
                );
              },
            ),
            if (AppConfig.environment == AppEnv.dev) ...[
              const SizedBox(height: 20),
              Card(
                color: const Color(0xFFFFF8E1),
                child: ListTile(
                  leading: const Icon(Icons.restart_alt, color: Color(0xFFB45309), size: 30),
                  title: const Text(
                    'Reset Demo Data (Development Only)',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: const Text(
                    'Restores the approved 15-job baseline without removing user accounts, master configuration, or tablet enrollment.',
                  ),
                  trailing: FilledButton(
                    style: FilledButton.styleFrom(backgroundColor: const Color(0xFFB45309)),
                    onPressed: () async {
                      final ok = await showDialog<bool>(
                        context: context,
                        builder: (ctx) => AlertDialog(
                          title: const Text('Reset Demo Data?'),
                          content: const Text(
                            'Restore the development database to the approved 15 demonstration jobs?',
                          ),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(ctx, false),
                              child: const Text('Cancel'),
                            ),
                            FilledButton(
                              onPressed: () => Navigator.pop(ctx, true),
                              child: const Text('Reset Now'),
                            ),
                          ],
                        ),
                      );
                      if (ok != true || !context.mounted) return;
                      final msg = await ref
                          .read(demoAppProvider.notifier)
                          .resetDemoDataLive();
                      if (context.mounted && msg != null) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text(msg)),
                        );
                      }
                    },
                    child: const Text('Reset Demo Data'),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
