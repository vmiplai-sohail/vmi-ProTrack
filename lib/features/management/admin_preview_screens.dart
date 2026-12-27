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
import 'management_shell.dart';

/// Screen #13: Master Data Navigation (All 21 Phase 1 Masters)
class MasterDataHubScreen extends ConsumerStatefulWidget {
  const MasterDataHubScreen({super.key});

  @override
  ConsumerState<MasterDataHubScreen> createState() =>
      _MasterDataHubScreenState();
}

class _MasterDataHubScreenState extends ConsumerState<MasterDataHubScreen> {
  String _search = '';

  @override
  Widget build(BuildContext context) {
    final app = ref.watch(demoAppProvider);
    final masters = [
      ('Business Unit Master', '${app.businessUnits.length} units (1 active)', Icons.factory_outlined),
      ('Employee Master', '${app.employees.length} employees', Icons.badge_outlined),
      ('Contractor Master', '${app.contractors.length} contractors', Icons.engineering_outlined),
      ('Customer Master', '${app.customers.length} customers', Icons.business_outlined),
      ('Part Master', '${app.parts.length} parts', Icons.category_outlined),
      ('Operation Master', '${app.operations.length} operations', Icons.build_outlined),
      ('Part Operation Mapping', 'Effective-dated routing', Icons.account_tree_outlined),
      ('Machine Master', '${app.machines.length} machines', Icons.precision_manufacturing_outlined),
      ('Piece Rate Master', 'PER NOS effective revisions', Icons.currency_rupee),
      ('Group Master', '${app.groups.length} groups', Icons.groups_outlined),
      ('Group Distribution Master', 'Strict 100% validation', Icons.pie_chart_outline),
      ('Shift Master', 'Day & Night (12h IST)', Icons.schedule_outlined),
      ('FPI Template Master', 'Dynamic spec sheets', Icons.fact_check_outlined),
      ('Inspection Parameter Master', 'CTQ & tolerance bounds', Icons.straighten_outlined),
      ('Measuring Instrument Master', 'Calibration tracking', Icons.speed_outlined),
      ('Rejection Reason Master', 'Scrap reason codes', Icons.report_gmailerrorred_outlined),
      ('Rework Reason Master', 'Zero-rate rework codes', Icons.build_circle_outlined),
      ('Document Master', 'Drawings, SOPs, Photos', Icons.folder_outlined),
      ('User Role Master', '5 RBAC roles + matrix', Icons.admin_panel_settings_outlined),
      ('Registered Device Master', '${app.devices.length} tablets', Icons.tablet_android_outlined),
      ('Application Settings', 'Timeout, sync & closing', Icons.settings_outlined),
    ].where((m) =>
        _search.isEmpty ||
        m.$1.toLowerCase().contains(_search.toLowerCase())).toList();

    return ManagementScaffold(
      pageTitle: 'Master Data Modules (21)',
      activeRoute: '/management/masters',
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Search master module...',
              ),
              onChanged: (v) => setState(() => _search = v),
            ),
            const SizedBox(height: 16),
            LayoutBuilder(
              builder: (context, c) {
                final cols = c.maxWidth >= 980
                    ? 3
                    : (c.maxWidth >= 600 ? 2 : 1);
                final w = (c.maxWidth - (cols - 1) * 12) / cols;
                return Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: masters
                      .map(
                        (m) => SizedBox(
                          width: w,
                          child: Card(
                            child: ListTile(
                              leading: CircleAvatar(
                                backgroundColor: AppColors.blueSoft,
                                child: Icon(m.$3, color: AppColors.navy, size: 20),
                              ),
                              title: Text(
                                m.$1,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13.5,
                                ),
                              ),
                              subtitle: Text(m.$2,
                                  style: const TextStyle(fontSize: 12)),
                              trailing: const Icon(Icons.chevron_right,
                                  color: AppColors.textMuted),
                              onTap: () {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      '${m.$1} — available under Master Data.',
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                        ),
                      )
                      .toList(),
                );
              },
            ),
            const SizedBox(height: 20),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Sample Piece Rate Preview (Effective-Dated Revisions)',
                      style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.navy,
                      ),
                    ),
                    const SizedBox(height: 10),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: DataTable(
                        columns: const [
                          DataColumn(label: Text('Op Code')),
                          DataColumn(label: Text('Operation')),
                          DataColumn(label: Text('Unit')),
                          DataColumn(label: Text('Rate (INR)')),
                          DataColumn(label: Text('Revision')),
                          DataColumn(label: Text('FPI Required')),
                        ],
                        rows: app.operations
                            .map(
                              (o) => DataRow(
                                cells: [
                                  DataCell(Text(o.code)),
                                  DataCell(Text(o.name)),
                                  const DataCell(Text('PER NOS')),
                                  DataCell(Text(
                                    AppFormatters.inrFromPaise(o.ratePaise),
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w700),
                                  )),
                                  DataCell(Text('R${o.rateRevisionNo}')),
                                  DataCell(Text(
                                      o.inspectionRequired ? 'Yes' : 'No')),
                                ],
                              ),
                            )
                            .toList(),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Screen #14: Business Unit Activation Settings
class BusinessUnitSettingsScreen extends ConsumerWidget {
  const BusinessUnitSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final app = ref.watch(demoAppProvider);

    return ManagementScaffold(
      pageTitle: 'Business Unit Activation Settings',
      activeRoute: '/management/business-units',
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const InfoNoticeBar(
              message:
                  'Exact company display names preserved. Inactive units keep master data & history, remain hidden from employees, and block new jobs.',
            ),
            const SizedBox(height: 16),
            for (final bu in app.businessUnits) ...[
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Row(
                    children: [
                      CircleAvatar(
                        backgroundColor: bu.isActive
                            ? AppColors.greenSoft
                            : AppColors.background,
                        child: Icon(
                          Icons.factory_outlined,
                          color: bu.isActive
                              ? AppColors.green
                              : AppColors.textMuted,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              bu.name,
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              'Code: ${bu.code} • Open Jobs: ${bu.openJobsCount} • ${bu.lastUpdatedLabel}',
                              style: const TextStyle(
                                fontSize: 12.5,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      StatusPill(
                        label: bu.isActive ? 'Active' : 'Inactive',
                        color: bu.isActive
                            ? AppColors.green
                            : AppColors.textSecondary,
                        backgroundColor: bu.isActive
                            ? AppColors.greenSoft
                            : AppColors.background,
                        icon: bu.isActive
                            ? Icons.check_circle_outline
                            : Icons.block_outlined,
                      ),
                      const SizedBox(width: 12),
                      Switch(
                        value: bu.isActive,
                        onChanged: (next) async {
                          if (!next && bu.openJobsCount > 0) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  'Controlled Closure Required: ${bu.name} has ${bu.openJobsCount} open jobs.',
                                ),
                              ),
                            );
                            return;
                          }
                          if (!AppConfig.isDemo) {
                            final err = await ref
                                .read(demoAppProvider.notifier)
                                .toggleBusinessUnitLive(bu, next);
                            if (err != null && context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text(err)),
                              );
                            }
                            return;
                          }
                          ref
                              .read(demoAppProvider.notifier)
                              .toggleBusinessUnit(bu, activate: next);
                        },
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 10),
            ],
          ],
        ),
      ),
    );
  }
}

/// Screen #15: Registered Tablet Management Preview
class RegisteredTabletsScreen extends ConsumerWidget {
  const RegisteredTabletsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final app = ref.watch(demoAppProvider);

    return ManagementScaffold(
      pageTitle: 'Registered Company Tablets',
      activeRoute: '/management/devices',
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const InfoNoticeBar(
              message:
                  'Tablets authenticate using server-verified device tokens. Revoking or suspending a tablet takes effect immediately when online or upon reconnection.',
              color: Color(0xFFB45309),
              backgroundColor: AppColors.orangeSoft,
              icon: Icons.security_outlined,
            ),
            if (!AppConfig.isDemo &&
                app.businessUnits.any((b) => b.isActive)) ...[
              const SizedBox(height: 12),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton.icon(
                  icon: const Icon(Icons.qr_code_2),
                  label: const Text('Generate Enrollment Invite'),
                  onPressed: () async {
                    final bu = app.businessUnits.firstWhere((b) => b.isActive);
                    final tok = await ref
                        .read(demoAppProvider.notifier)
                        .createDeviceInviteLive(
                          bu.id,
                          '[DEV] Browser Tablet ${app.devices.length + 1}',
                        );
                    if (tok != null && context.mounted) {
                      showDialog(
                        context: context,
                        builder: (ctx) => AlertDialog(
                          title: const Text('One-Time Enrollment Token'),
                          content: SelectableText(tok),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(ctx),
                              child: const Text('Close'),
                            ),
                          ],
                        ),
                      );
                    }
                  },
                ),
              ),
            ],
            if (AppConfig.environment == AppEnv.dev &&
                app.session?.role == UserRole.plantHead) ...[
              const SizedBox(height: 12),
              Card(
                color: const Color(0xFFFFF8E1),
                child: ListTile(
                  leading: const Icon(Icons.restart_alt, color: Color(0xFFB45309)),
                  title: const Text('Reset Demo Data (DEVELOPMENT ONLY)'),
                  subtitle: const Text(
                    'Restores the approved 15-job baseline without modifying masters, accounts, tablets, or audit logs.',
                  ),
                  trailing: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFFB45309),
                    ),
                    onPressed: () async {
                      final ok = await showDialog<bool>(
                        context: context,
                        builder: (ctx) => AlertDialog(
                          title: const Text('Confirm Reset Demo Data'),
                          content: const Text(
                            'Restore VMIPL-ProTrack-Dev to the approved 15-job baseline?',
                          ),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(ctx, false),
                              child: const Text('Cancel'),
                            ),
                            FilledButton(
                              onPressed: () => Navigator.pop(ctx, true),
                              child: const Text('Reset to 15 Jobs'),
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
            const SizedBox(height: 16),
            for (final d in app.devices) ...[
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Row(
                    children: [
                      const Icon(Icons.tablet_android,
                          size: 32, color: AppColors.navy),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${d.deviceCode} — ${d.deviceName}',
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 15,
                              ),
                            ),
                            Text(
                              '${d.buName} • App v${d.appVersion}',
                              style: const TextStyle(
                                fontSize: 12.5,
                                color: AppColors.textSecondary,
                              ),
                            ),
                            Text(
                              'Last Sync: ${d.lastSyncLabel} • Pending Records: ${d.pendingSyncCount}',
                              style: TextStyle(
                                fontSize: 12,
                                color: d.pendingSyncCount > 0
                                    ? const Color(0xFFB45309)
                                    : AppColors.textSecondary,
                                fontWeight: d.pendingSyncCount > 0
                                    ? FontWeight.w700
                                    : FontWeight.w400,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      StatusPill(
                        label: d.status.toUpperCase(),
                        color: switch (d.status) {
                          'authorized' => AppColors.green,
                          'pending' => const Color(0xFFB45309),
                          _ => AppColors.red,
                        },
                        backgroundColor: switch (d.status) {
                          'authorized' => AppColors.greenSoft,
                          'pending' => AppColors.orangeSoft,
                          _ => AppColors.redSoft,
                        },
                        icon: switch (d.status) {
                          'authorized' => Icons.verified_outlined,
                          'pending' => Icons.hourglass_top,
                          _ => Icons.block,
                        },
                      ),
                      const SizedBox(width: 12),
                      SizedBox(
                        width: 122,
                        child: d.status != 'authorized'
                            ? FilledButton(
                                style: FilledButton.styleFrom(
                                  backgroundColor: AppColors.green,
                                ),
                                onPressed: () => !AppConfig.isDemo
                                    ? ref
                                        .read(demoAppProvider.notifier)
                                        .setDeviceStatusLive(
                                          d.id,
                                          'authorized',
                                          'Authorized by Plant Head',
                                        )
                                    : ref
                                        .read(demoAppProvider.notifier)
                                        .setDeviceStatus(d, 'authorized'),
                                child: const Text('Authorize'),
                              )
                            : OutlinedButton(
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: AppColors.red,
                                ),
                                onPressed: () => !AppConfig.isDemo
                                    ? ref
                                        .read(demoAppProvider.notifier)
                                        .setDeviceStatusLive(
                                          d.id,
                                          'revoked',
                                          'Revoked by Plant Head',
                                        )
                                    : ref
                                        .read(demoAppProvider.notifier)
                                        .setDeviceStatus(d, 'revoked'),
                                child: const Text('Revoke'),
                              ),
                      ),
                      const SizedBox(width: 6),
                      IconButton(
                        tooltip: 'Delete device',
                        icon: const Icon(Icons.delete_outline,
                            size: 19, color: AppColors.red),
                        onPressed: () async {
                          final ok = await showDialog<bool>(
                            context: context,
                            builder: (ctx) => AlertDialog(
                              title: const Text('Delete Device?'),
                              content: Text(
                                'Permanently delete tablet "${d.deviceName} (${d.deviceCode})"? Blocked automatically if historical sessions depend on it.',
                              ),
                              actions: [
                                TextButton(
                                  onPressed: () => Navigator.pop(ctx, false),
                                  child: const Text('Cancel'),
                                ),
                                FilledButton(
                                  style: FilledButton.styleFrom(
                                      backgroundColor: AppColors.red),
                                  onPressed: () => Navigator.pop(ctx, true),
                                  child: const Text('Delete'),
                                ),
                              ],
                            ),
                          );
                          if (ok != true || !context.mounted) return;
                          if (AppConfig.isDemo) return;
                          final err = await ref
                              .read(liveBackendServiceProvider)
                              .deleteMasterRecord('device', d.id);
                          if (!context.mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(err ?? 'Device deleted.'),
                              backgroundColor:
                                  err != null ? AppColors.red : AppColors.green,
                            ),
                          );
                          if (err == null) {
                            await ref.read(demoAppProvider.notifier).refreshLive();
                          }
                        },
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 10),
            ],
          ],
        ),
      ),
    );
  }
}

/// Screen #16: Excel Import & Column Mapping Wizard Preview
class ExcelImportPreviewScreen extends StatefulWidget {
  const ExcelImportPreviewScreen({super.key});

  @override
  State<ExcelImportPreviewScreen> createState() =>
      _ExcelImportPreviewScreenState();
}

class _ExcelImportPreviewScreenState extends State<ExcelImportPreviewScreen> {
  String _targetMaster = 'Part Master';
  String _sheet = 'Parts_List_Dec2026';
  int _headerRow = 2;
  bool _validated = false;

  final _mappings = <String, String>{
    'Part No (Text)': 'part_number',
    'Item Description': 'part_name',
    'Client Name': 'customer_code',
    'Drg No': 'drawing_number',
    'Rev': 'drawing_revision',
  };

  @override
  Widget build(BuildContext context) {
    return ManagementScaffold(
      pageTitle: 'Excel Import Mapping Wizard (Preview)',
      activeRoute: '/management/excel-import',
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const InfoNoticeBar(
              message:
                  'Leading zeros are preserved and Excel formulas/macros are never executed during import validation.',
            ),
            const SizedBox(height: 16),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      '1. Source File & Destination Master',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: AppColors.navy,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Wrap(
                      spacing: 14,
                      runSpacing: 12,
                      children: [
                        SizedBox(
                          width: 240,
                          child: DropdownButtonFormField<String>(
                            initialValue: _targetMaster,
                            decoration: const InputDecoration(
                                labelText: 'Destination Master'),
                            items: const [
                              'Employee Master',
                              'Part Master',
                              'Part Operation Mapping',
                              'Piece Rate Master',
                              'Machine Master',
                            ]
                                .map((e) =>
                                    DropdownMenuItem(value: e, child: Text(e)))
                                .toList(),
                            onChanged: (v) {
                              if (v != null) setState(() => _targetMaster = v);
                            },
                          ),
                        ),
                        SizedBox(
                          width: 240,
                          child: DropdownButtonFormField<String>(
                            initialValue: _sheet,
                            decoration:
                                const InputDecoration(labelText: 'Worksheet'),
                            items: const [
                              'Parts_List_Dec2026',
                              'Rate_Sheet_R3',
                              'Archived',
                            ]
                                .map((e) =>
                                    DropdownMenuItem(value: e, child: Text(e)))
                                .toList(),
                            onChanged: (v) {
                              if (v != null) setState(() => _sheet = v);
                            },
                          ),
                        ),
                        SizedBox(
                          width: 140,
                          child: DropdownButtonFormField<int>(
                            initialValue: _headerRow,
                            decoration:
                                const InputDecoration(labelText: 'Header Row'),
                            items: const [1, 2, 3, 4]
                                .map((e) => DropdownMenuItem(
                                    value: e, child: Text('Row $e')))
                                .toList(),
                            onChanged: (v) {
                              if (v != null) setState(() => _headerRow = v);
                            },
                          ),
                        ),
                      ],
                    ),
                    const Divider(height: 28),
                    const Text(
                      '2. Column Heading Mapping',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: AppColors.navy,
                      ),
                    ),
                    const SizedBox(height: 10),
                    for (final entry in _mappings.entries) ...[
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                entry.key,
                                style: const TextStyle(
                                    fontWeight: FontWeight.w600),
                              ),
                            ),
                            const Icon(Icons.arrow_forward,
                                size: 18, color: AppColors.textMuted),
                            const SizedBox(width: 12),
                            Expanded(
                              child: DropdownButtonFormField<String>(
                                initialValue: entry.value,
                                isExpanded: true,
                                items: const [
                                  'part_number',
                                  'part_name',
                                  'customer_code',
                                  'drawing_number',
                                  'drawing_revision',
                                  'ignore',
                                ]
                                    .map((f) => DropdownMenuItem(
                                        value: f, child: Text(f)))
                                    .toList(),
                                onChanged: (v) {
                                  if (v != null) {
                                    setState(() => _mappings[entry.key] = v);
                                  }
                                },
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),
                    Wrap(
                      spacing: 12,
                      runSpacing: 10,
                      children: [
                        FilledButton.icon(
                          onPressed: () => setState(() => _validated = true),
                          icon: const Icon(Icons.fact_check_outlined),
                          label: const Text('Run Dry-Run Validation'),
                        ),
                        OutlinedButton.icon(
                          onPressed: () =>
                              GoRouter.of(context).go('/management/excel-import'),
                          icon: const Icon(Icons.download_outlined),
                          label: const Text('Open Excel Setup Centre'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            if (_validated) ...[
              const SizedBox(height: 16),
              LayoutBuilder(
                builder: (context, c) {
                  final cols = c.maxWidth >= 680 ? 3 : 1;
                  final w = (c.maxWidth - (cols - 1) * 12) / cols;
                  return Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    children: [
                      SizedBox(
                        width: w,
                        child: const KpiCard(
                          title: 'New Inserts',
                          value: '18',
                          subtitle: 'Ready to commit',
                          icon: Icons.add_circle_outline,
                          accent: AppColors.green,
                        ),
                      ),
                      SizedBox(
                        width: w,
                        child: const KpiCard(
                          title: 'Updates',
                          value: '6',
                          subtitle: 'Drawing rev updates',
                          icon: Icons.update,
                          accent: AppColors.blue,
                        ),
                      ),
                      SizedBox(
                        width: w,
                        child: const KpiCard(
                          title: 'Validation Errors',
                          value: '2',
                          subtitle: 'Missing customer code',
                          icon: Icons.error_outline,
                          accent: AppColors.red,
                        ),
                      ),
                    ],
                  );
                },
              ),
            ],
          ],
        ),
      ),
    );
  }
}
