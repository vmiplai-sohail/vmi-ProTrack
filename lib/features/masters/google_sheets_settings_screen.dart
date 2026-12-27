/// Plant Head — Google Sheets One-Way Live Integration Settings Screen.
/// Zero credentials or private keys are ever entered or stored in Flutter!
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/config/app_config.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/async_action_button.dart';
import '../../core/widgets/industrial_widgets.dart';
import '../../data/live/live_sync_service.dart';
import '../management/management_shell.dart';
import 'inline_pdf_viewer.dart';

const List<String> kGoogleSheetsTabs = [
  '01. Live Production',
  '02. Production History',
  '03. FPI Records',
  '04. FPI Measurements',
  '05. Quality Approvals',
  '06. In-Process Inspection',
  '07. Supervisor Approvals',
  '08. Rejection Register',
  '09. Rework Register',
  '10. Employee Earnings',
  '11. Historical Group Earnings',
  '12. Monthly Earnings',
  '13. Machine History',
  '14. Employee Master',
  '15. Part Master',
  '16. Machine Master',
  '17. Operations and Rates',
  '18. FPI Master',
  '19. Audit History',
  '20. Synchronization Status',
];

class GoogleSheetsSettingsScreen extends ConsumerStatefulWidget {
  const GoogleSheetsSettingsScreen({super.key});

  @override
  ConsumerState<GoogleSheetsSettingsScreen> createState() =>
      _GoogleSheetsSettingsScreenState();
}

class _GoogleSheetsSettingsScreenState
    extends ConsumerState<GoogleSheetsSettingsScreen> {
  final _urlCtrl = TextEditingController();
  final _nameCtrl = TextEditingController(
    text: 'VMI ProTrack – Central Production Database',
  );
  final _emailCtrl = TextEditingController();
  bool _enabled = false;
  bool _loading = true;
  String? _error;
  Map<String, dynamic> _status = const {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _urlCtrl.dispose();
    _nameCtrl.dispose();
    _emailCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    if (AppConfig.isDemo) {
      setState(() {
        _loading = false;
        _status = const {
          'connection_status': 'not_configured',
          'pending_count': 0,
          'synced_count': 0,
          'failed_count': 0,
        };
      });
      return;
    }
    try {
      final ctx = ref.read(liveBackendServiceProvider).ctx;
      final s = await ctx.rpc('fn_get_google_sheets_status', const {});
      if (mounted) {
        setState(() {
          _status = s;
          _urlCtrl.text = (s['spreadsheet_url'] ?? s['spreadsheet_id'] ?? '').toString();
          _nameCtrl.text = (s['spreadsheet_name'] ?? 'VMI ProTrack – Central Production Database').toString();
          _emailCtrl.text = (s['service_account_email'] ?? '').toString();
          _enabled = s['is_enabled'] == true;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = friendlyErrorMessage(e);
        });
      }
    }
  }

  Future<bool> _saveConfig() async {
    if (AppConfig.isDemo) return false;
    try {
      final ctx = ref.read(liveBackendServiceProvider).ctx;
      final s = await ctx.rpc('fn_update_google_sheets_config', {
        'p_data': {
          'spreadsheet_url': _urlCtrl.text.trim(),
          'spreadsheet_name': _nameCtrl.text.trim(),
          'service_account_email': _emailCtrl.text.trim(),
          'is_enabled': _enabled,
        },
      });
      if (mounted) {
        setState(() => _status = s);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Google Sheets settings saved.'),
            backgroundColor: AppColors.green,
          ),
        );
      }
      return true;
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(friendlyErrorMessage(e)),
            backgroundColor: AppColors.red,
          ),
        );
      }
      return false;
    }
  }

  Future<bool> _invokeEdge(String action, String successMsg) async {
    if (AppConfig.isDemo) return false;
    try {
      final ctx = ref.read(liveBackendServiceProvider).ctx;
      final res = await ctx.edgeFunction('google-sheets-sync', {'action': action});
      await _load();
      if (mounted) {
        final detail = action == 'sync'
            ? 'Synced ${res['synced'] ?? 0} row(s), Failed: ${res['failed'] ?? 0}'
            : successMsg;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(detail), backgroundColor: AppColors.green),
        );
      }
      return true;
    } catch (e) {
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(e.toString().replaceFirst('Exception: ', '')),
            backgroundColor: AppColors.red,
            duration: const Duration(seconds: 6),
          ),
        );
      }
      return false;
    }
  }

  Future<bool> _enqueueFullSync() async {
    if (AppConfig.isDemo) return false;
    try {
      final ctx = ref.read(liveBackendServiceProvider).ctx;
      await ctx.rpc('fn_enqueue_sheets_full_sync', const {});
      return await _invokeEdge('sync', 'Existing records queued and synced.');
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(friendlyErrorMessage(e)),
            backgroundColor: AppColors.red,
          ),
        );
      }
      return false;
    }
  }

  Future<bool> _retryFailed() async {
    if (AppConfig.isDemo) return false;
    try {
      final ctx = ref.read(liveBackendServiceProvider).ctx;
      await ctx.rpc('fn_retry_failed_sheets_sync', const {});
      return await _invokeEdge('sync', 'Retried failed records.');
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(friendlyErrorMessage(e)),
            backgroundColor: AppColors.red,
          ),
        );
      }
      return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final conn = (_status['connection_status'] ?? 'not_configured').toString();
    final sheetUrl = _status['spreadsheet_url']?.toString();
    final lastSync = DateTime.tryParse((_status['last_sync_at'] ?? '').toString());
    final lastErr = _status['last_error']?.toString();
    final pending = _status['pending_count'] ?? 0;
    final synced = _status['synced_count'] ?? 0;
    final failed = _status['failed_count'] ?? 0;

    final statusColor = conn == 'connected'
        ? AppColors.green
        : (conn == 'error' ? AppColors.red : const Color(0xFFB45309));
    final statusBg = conn == 'connected'
        ? AppColors.greenSoft
        : (conn == 'error' ? AppColors.redSoft : AppColors.orangeSoft);

    return ManagementScaffold(
      pageTitle: 'Google Sheets Integration',
      activeRoute: '/management/settings',
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 10,
              runSpacing: 8,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                TextButton.icon(
                  onPressed: () => context.go('/management/settings'),
                  icon: const Icon(Icons.arrow_back),
                  label: const Text('Settings'),
                ),
                StatusPill(
                  label: conn.replaceAll('_', ' ').toUpperCase(),
                  color: statusColor,
                  backgroundColor: statusBg,
                  icon: conn == 'connected'
                      ? Icons.cloud_done_outlined
                      : Icons.cloud_queue_outlined,
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (_loading)
              const LinearProgressIndicator()
            else ...[
              if (_error != null)
                InfoNoticeBar(
                  message: _error!,
                  color: AppColors.red,
                  backgroundColor: AppColors.redSoft,
                  icon: Icons.error_outline,
                ),
              LayoutBuilder(
                builder: (context, c) {
                  final cols = c.maxWidth >= 900 ? 4 : 2;
                  final w = (c.maxWidth - (cols - 1) * 12) / cols;
                  return Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    children: [
                      SizedBox(
                        width: w,
                        child: KpiCard(
                          title: 'Pending Outbox',
                          value: '$pending',
                          subtitle: 'Queued server-side',
                          icon: Icons.hourglass_bottom_outlined,
                          accent: const Color(0xFFB45309),
                        ),
                      ),
                      SizedBox(
                        width: w,
                        child: KpiCard(
                          title: 'Synced Records',
                          value: '$synced',
                          subtitle: 'One-way reporting copy',
                          icon: Icons.check_circle_outline,
                          accent: AppColors.green,
                        ),
                      ),
                      SizedBox(
                        width: w,
                        child: KpiCard(
                          title: 'Failed Records',
                          value: '$failed',
                          subtitle: 'Auto-retry supported',
                          icon: Icons.error_outline,
                          accent: AppColors.red,
                        ),
                      ),
                      SizedBox(
                        width: w,
                        child: KpiCard(
                          title: 'Last Sync (IST)',
                          value: lastSync != null ? AppFormatters.timeIst(lastSync) : 'Never',
                          subtitle: lastSync != null ? AppFormatters.dateIst(lastSync) : 'Awaiting Google auth',
                          icon: Icons.sync_outlined,
                          accent: AppColors.navy,
                        ),
                      ),
                    ],
                  );
                },
              ),
              const SizedBox(height: 16),
              if (lastErr != null && lastErr.isNotEmpty) ...[
                InfoNoticeBar(
                  message: lastErr,
                  color: const Color(0xFFB45309),
                  backgroundColor: AppColors.orangeSoft,
                  icon: Icons.info_outline,
                ),
                const SizedBox(height: 12),
              ],
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text(
                        'Spreadsheet Connection Settings',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: AppColors.navy,
                        ),
                      ),
                      const SizedBox(height: 6),
                      const Text(
                        'One-way reporting sync from Supabase PostgreSQL to Google Sheets. Never stores private keys, PINs, or passwords in the app or spreadsheet.',
                        style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
                      ),
                      const SizedBox(height: 14),
                      TextField(
                        controller: _nameCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Spreadsheet Name',
                          isDense: true,
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _urlCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Google Spreadsheet URL or ID',
                          hintText: 'https://docs.google.com/spreadsheets/d/...',
                          isDense: true,
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _emailCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Service Account Email (non-secret reference)',
                          hintText: 'vmi-sheets@your-project.iam.gserviceaccount.com',
                          isDense: true,
                        ),
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Enable automatic outbox synchronization'),
                        value: _enabled,
                        onChanged: (v) => setState(() => _enabled = v),
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 10,
                        runSpacing: 8,
                        children: [
                          AsyncActionButton(
                            label: 'Save Settings',
                            loadingLabel: 'Saving...',
                            icon: Icons.save_outlined,
                            onPressed: _saveConfig,
                          ),
                          AsyncActionButton(
                            label: 'Test Connection',
                            loadingLabel: 'Testing...',
                            icon: Icons.cable_outlined,
                            outlined: true,
                            onPressed: () => _invokeEdge('test', 'Connection verified & 20 tabs ensured!'),
                          ),
                          AsyncActionButton(
                            label: 'Sync Existing Records',
                            loadingLabel: 'Syncing...',
                            icon: Icons.cloud_upload_outlined,
                            backgroundColor: AppColors.green,
                            onPressed: _enqueueFullSync,
                          ),
                          AsyncActionButton(
                            label: 'Retry Failed',
                            loadingLabel: 'Retrying...',
                            icon: Icons.refresh,
                            outlined: true,
                            onPressed: _retryFailed,
                          ),
                          if (sheetUrl != null && sheetUrl.isNotEmpty)
                            OutlinedButton.icon(
                              onPressed: () => openExternalUrl(sheetUrl),
                              icon: const Icon(Icons.open_in_new, size: 17),
                              label: const Text('Open Google Sheet'),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        '20 Automatically Managed Tabs',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: AppColors.navy,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: kGoogleSheetsTabs
                            .map((t) => Chip(label: Text(t, style: const TextStyle(fontSize: 12))))
                            .toList(),
                      ),
                    ],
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
