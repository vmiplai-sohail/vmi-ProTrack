/// Stage 3.1 — Simplified Master Data Hub (EXACTLY 6 Primary Cards!)
/// + Prominent MASTER EXCEL SETUP button + concise data readiness indicator.
library;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/industrial_widgets.dart';
import '../management/management_shell.dart';
import 'file_download.dart';
import 'final_master_excel.dart';
import 'master_data_service.dart';
import 'xlsx_engine.dart';

class MasterDataHubScreenV2 extends ConsumerStatefulWidget {
  const MasterDataHubScreenV2({super.key});

  @override
  ConsumerState<MasterDataHubScreenV2> createState() =>
      _MasterDataHubScreenV2State();
}

class _MasterDataHubScreenV2State extends ConsumerState<MasterDataHubScreenV2> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(stage3MasterProvider.notifier).loadAll();
    });
  }

  @override
  Widget build(BuildContext context) {
    final m = ref.watch(stage3MasterProvider);
    final activeBUs = m.businessUnits.where((b) => b['is_active'] == true).length;
    final activeEmps = m.employees.where((e) => e['is_active'] != false).length;
    final activeParts = m.parts.where((p) => p['is_active'] != false).length;
    final activeMachs = m.machines.where((mc) => mc['is_active'] != false).length;
    final pendingPin = m.readinessCount('employees_pending_pin');
    final missingRates = m.readinessCount('part_ops_without_rate');

    final cards = [
      (
        'Employee Master',
        '$activeEmps active employees',
        'Add/edit operators, contractors & 4-digit PINs',
        Icons.badge_outlined,
        '/management/masters/employees',
        AppColors.navy,
      ),
      (
        'Customer Master',
        '${m.customers.length} customers',
        'Manage customer names & optional codes',
        Icons.business_outlined,
        '/management/masters/customers',
        AppColors.blue,
      ),
      (
        'Business Unit Master',
        '$activeBUs of ${m.businessUnits.length} active',
        'Activate or manage the 5 company units',
        Icons.factory_outlined,
        '/management/business-units',
        AppColors.green,
      ),
      (
        'Machine Master',
        '$activeMachs active machines',
        'Company machines & operation suitability',
        Icons.precision_manufacturing_outlined,
        '/management/masters/machines',
        AppColors.navy,
      ),
      (
        'Part Master',
        '$activeParts active components',
        '3-tab setup: Details, Rates & Simple FPI',
        Icons.category_outlined,
        '/management/masters/parts',
        AppColors.blue,
      ),
      (
        'Operation & Piece Rate Master',
        '${m.operations.length} operations • ${m.pieceRates.length} rates',
        'Manage processes & PER NOS INR rates',
        Icons.currency_rupee,
        '/management/masters/piece-rates',
        AppColors.green,
      ),
    ];

    return ManagementScaffold(
      pageTitle: 'Master Data',
      activeRoute: '/management/masters',
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Consolidated 7-sheet Master Data Setup (EXACTLY 3 primary actions!)
            Card(
              color: const Color(0xFFF0F6FF),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Consolidated 7-Sheet Master Data Setup',
                      style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w800,
                        color: AppColors.navy,
                      ),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Sheets: Employees • Machines • Parts • Operations_Rates • FPI • Management_Users • Rejection_Reasons',
                      style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 10,
                      runSpacing: 8,
                      children: [
                        FilledButton.icon(
                          icon: const Icon(Icons.download_outlined, size: 18),
                          label: const Text('Download Master Template'),
                          onPressed: () async {
                            final bytes = FinalSevenSheetExcel.buildBlankTemplate();
                            await downloadBytesFile(
                              filename: 'VMI_ProTrack_Master_Data.xlsx',
                              bytes: bytes,
                              mimeType: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
                            );
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(content: Text('Downloaded VMI_ProTrack_Master_Data.xlsx (7 sheets).')),
                              );
                            }
                          },
                        ),
                        FilledButton.icon(
                          style: FilledButton.styleFrom(backgroundColor: AppColors.green),
                          icon: const Icon(Icons.upload_file, size: 18),
                          label: const Text('Upload Master Data'),
                          onPressed: () async {
                            final files = await FilePicker.pickFiles(
                              type: FileType.custom,
                              allowedExtensions: ['xlsx'],
                            );
                            if (files.isEmpty || !context.mounted) return;
                            final f = files.first;
                            final bytes = await f.readAsBytes();
                            final parsed = XlsxEngine.parseXlsx(bytes);
                            final res = FinalSevenSheetExcel.validate(
                              workbook: parsed,
                              existing: ref.read(stage3MasterProvider),
                              filename: f.name,
                            );
                            if (!context.mounted) return;
                            final ok = await showDialog<bool>(
                              context: context,
                              builder: (ctx) => AlertDialog(
                                title: Text('Import Preview — ${f.name}'),
                                content: SizedBox(
                                  width: 460,
                                  child: SingleChildScrollView(
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      crossAxisAlignment: CrossAxisAlignment.stretch,
                                      children: [
                                        Wrap(
                                          spacing: 8,
                                          runSpacing: 6,
                                          children: [
                                            Chip(label: Text('New: ${res.newCount}')),
                                            Chip(label: Text('Updated: ${res.updatedCount}')),
                                            Chip(label: Text('Unchanged: ${res.unchangedCount}')),
                                            Chip(label: Text('Invalid: ${res.invalidCount}')),
                                            Chip(label: Text('Duplicate: ${res.duplicateCount}')),
                                          ],
                                        ),
                                        if (res.issues.isNotEmpty) ...[
                                          const SizedBox(height: 10),
                                          InfoNoticeBar(
                                            message: res.issues.take(6).map((i) => '${i.sheet} R${i.row}: ${i.problem}').join('\n'),
                                            color: AppColors.red,
                                            backgroundColor: AppColors.redSoft,
                                          ),
                                          const SizedBox(height: 8),
                                          OutlinedButton.icon(
                                            onPressed: () => downloadBytesFile(
                                              filename: 'VMI_Import_Errors.xlsx',
                                              bytes: FinalSevenSheetExcel.buildErrorReport(res.issues),
                                              mimeType: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
                                            ),
                                            icon: const Icon(Icons.download, size: 16),
                                            label: const Text('Download Error Report'),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                ),
                                actions: [
                                  TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
                                  FilledButton(
                                    onPressed: res.canImport ? () => Navigator.pop(ctx, true) : null,
                                    child: const Text('Confirm & Import'),
                                  ),
                                ],
                              ),
                            );
                            if (ok != true || !context.mounted) return;
                            final out = await ref.read(stage3MasterProvider.notifier).commitSevenSheetWorkbook(res.payload);
                            if (!context.mounted) return;
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(out.error ?? 'Master data imported & saved permanently!'),
                                backgroundColor: out.error != null ? AppColors.red : AppColors.green,
                              ),
                            );
                          },
                        ),
                        OutlinedButton.icon(
                          icon: const Icon(Icons.ios_share, size: 18),
                          label: const Text('Download Existing Data'),
                          onPressed: () async {
                            final bytes = FinalSevenSheetExcel.buildExportFromState(ref.read(stage3MasterProvider));
                            await downloadBytesFile(
                              filename: 'VMI_ProTrack_Existing_Data.xlsx',
                              bytes: bytes,
                              mimeType: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
                            );
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(content: Text('Exported current database to 7-sheet Excel.')),
                              );
                            }
                          },
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),

            if (m.loading && !m.hasLoaded)
              const LinearProgressIndicator()
            else if (m.error != null)
              InfoNoticeBar(
                message: 'Could not load master data: ${m.error}',
                color: AppColors.red,
                backgroundColor: AppColors.redSoft,
                icon: Icons.error_outline,
              )
            else if (pendingPin > 0 || missingRates > 0) ...[
              Wrap(
                spacing: 10,
                runSpacing: 8,
                children: [
                  if (pendingPin > 0)
                    ActionChip(
                      avatar: const Icon(Icons.pin_outlined,
                          size: 16, color: Color(0xFFB45309)),
                      label: Text('$pendingPin Employee(s) need PIN setup'),
                      onPressed: () =>
                          context.go('/management/masters/employees'),
                    ),
                  if (missingRates > 0)
                    ActionChip(
                      avatar: const Icon(Icons.currency_rupee,
                          size: 16, color: AppColors.red),
                      label: Text('$missingRates Operation(s) missing rate'),
                      onPressed: () =>
                          context.go('/management/masters/piece-rates'),
                    ),
                ],
              ),
              const SizedBox(height: 14),
            ],

            // EXACTLY 6 Primary Master Cards
            LayoutBuilder(
              builder: (context, c) {
                final cols = c.maxWidth >= 960
                    ? 3
                    : (c.maxWidth >= 600 ? 2 : 1);
                final w = (c.maxWidth - (cols - 1) * 16) / cols;
                return Wrap(
                  spacing: 16,
                  runSpacing: 16,
                  children: cards
                      .map(
                        (item) => SizedBox(
                          width: w,
                          child: Card(
                            child: InkWell(
                              borderRadius: BorderRadius.circular(12),
                              onTap: () => context.go(item.$5),
                              child: Padding(
                                padding: const EdgeInsets.all(20),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        CircleAvatar(
                                          radius: 22,
                                          backgroundColor:
                                              item.$6.withValues(alpha: 0.12),
                                          child: Icon(item.$4,
                                              color: item.$6, size: 22),
                                        ),
                                        const Spacer(),
                                        const Icon(Icons.chevron_right,
                                            color: AppColors.textMuted),
                                      ],
                                    ),
                                    const SizedBox(height: 14),
                                    Text(
                                      item.$1,
                                      style: const TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.w800,
                                        color: AppColors.navy,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      item.$2,
                                      style: TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w700,
                                        color: item.$6,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      item.$3,
                                      style: const TextStyle(
                                        fontSize: 12.5,
                                        color: AppColors.textSecondary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      )
                      .toList(),
                );
              },
            ),
            const SizedBox(height: 18),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: () => context.go('/management/masters/readiness'),
                icon: const Icon(Icons.health_and_safety_outlined, size: 18),
                label: const Text('View Data Readiness Summary'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Consolidated Readiness Dashboard (GREEN / AMBER / RED)
class MasterReadinessDashboardScreen extends ConsumerStatefulWidget {
  const MasterReadinessDashboardScreen({super.key});

  @override
  ConsumerState<MasterReadinessDashboardScreen> createState() =>
      _MasterReadinessDashboardScreenState();
}

class _MasterReadinessDashboardScreenState
    extends ConsumerState<MasterReadinessDashboardScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(stage3MasterProvider.notifier).loadAll(force: true);
    });
  }

  @override
  Widget build(BuildContext context) {
    final m = ref.watch(stage3MasterProvider);
    final items = [
      ('Ready', 'Active Employees', m.readinessCount('active_employees'), AppColors.green, '/management/masters/employees'),
      ('Ready', 'Active Customers', m.readinessCount('active_customers'), AppColors.green, '/management/masters/customers'),
      ('Ready', 'Active Parts', m.readinessCount('active_parts'), AppColors.green, '/management/masters/parts'),
      ('Ready', 'Active Machines', m.readinessCount('active_machines'), AppColors.green, '/management/masters/machines'),
      ('Attention', 'Employees Needing PIN Setup', m.readinessCount('employees_pending_pin'), const Color(0xFFB45309), '/management/masters/employees'),
      ('Attention', 'Parts Without Drawing (Optional)', m.readinessCount('parts_without_drawing'), const Color(0xFFB45309), '/management/masters/parts'),
      ('Incomplete', 'Parts Without Operations', m.readinessCount('parts_without_operations'), AppColors.red, '/management/masters/parts'),
      ('Incomplete', 'Operations Missing Piece Rate', m.readinessCount('part_ops_without_rate'), AppColors.red, '/management/masters/piece-rates'),
      ('Incomplete', 'Operations Missing FPI Check', m.readinessCount('part_ops_without_fpi'), AppColors.red, '/management/masters/parts'),
    ];

    return ManagementScaffold(
      pageTitle: 'Master Data Readiness',
      activeRoute: '/management/masters',
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                TextButton.icon(
                  onPressed: () => context.go('/management/masters'),
                  icon: const Icon(Icons.arrow_back),
                  label: const Text('Master Data'),
                ),
                const Spacer(),
                FilledButton.icon(
                  onPressed: () =>
                      ref.read(stage3MasterProvider.notifier).loadAll(force: true),
                  icon: const Icon(Icons.refresh),
                  label: const Text('Refresh'),
                ),
              ],
            ),
            const SizedBox(height: 12),
            LayoutBuilder(
              builder: (context, c) {
                final cols = c.maxWidth >= 960 ? 3 : (c.maxWidth >= 600 ? 2 : 1);
                final w = (c.maxWidth - (cols - 1) * 14) / cols;
                return Wrap(
                  spacing: 14,
                  runSpacing: 14,
                  children: items
                      .map((it) => SizedBox(
                            width: w,
                            child: KpiCard(
                              title: it.$2,
                              value: '${it.$3}',
                              subtitle: it.$1,
                              icon: it.$1 == 'Incomplete'
                                  ? Icons.error_outline
                                  : (it.$1 == 'Attention'
                                      ? Icons.warning_amber_outlined
                                      : Icons.check_circle_outline),
                              accent: it.$4,
                              onTap: () => context.go(it.$5),
                            ),
                          ))
                      .toList(),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
