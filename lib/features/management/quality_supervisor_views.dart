import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/config/app_config.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/industrial_widgets.dart';
import '../../data/demo/demo_state.dart';
import '../../domain/entities/entities.dart';
import '../../domain/models/scoped_views.dart';
import '../../domain/rules/business_rules.dart';
import 'management_shell.dart';

/// QUALITY SUPERVISOR — "Quality Control"
///
/// STRICTLY ZERO FINANCIAL INFORMATION & ZERO PRODUCTION QTY APPROVAL ACTIONS.
/// Uses [qualityOnlyInspectionsProvider] scoped strictly to authorized BUs.
class QualitySupervisorDashboardScreen extends ConsumerWidget {
  const QualitySupervisorDashboardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ref.watch(qualityOnlyInspectionsProvider);
    final pending = items
        .where((i) => i.report.status == FpiStatus.pendingQualityApproval)
        .toList();
    final approved =
        items.where((i) => i.report.status == FpiStatus.approved).length;
    final rejected =
        items.where((i) => i.report.status == FpiStatus.rejected).length;
    final reinspect = items
        .where((i) => i.report.status == FpiStatus.reinspectionRequired)
        .length;
    final holds = items
        .where((i) => i.report.status == FpiStatus.qualityHold)
        .toList();
    final holdQty = holds.fold<int>(0, (s, i) => s + i.affectedQty);
    final ctqFails = items.fold<int>(0, (s, i) => s + i.ctqFailureCount);
    final oldestMin = pending.isEmpty
        ? 0
        : pending
            .map((p) => p.waitingMinutes)
            .reduce((a, b) => a > b ? a : b);
    final avgWait = pending.isEmpty
        ? 0
        : (pending.fold<int>(0, (s, p) => s + p.waitingMinutes) / pending.length)
            .round();

    return ManagementScaffold(
      pageTitle: 'Quality Control',
      activeRoute: '/management/quality-supervisor',
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            LayoutBuilder(
              builder: (context, c) {
                final cols = c.maxWidth >= 1040
                    ? 4
                    : (c.maxWidth >= 600 ? 2 : 1);
                final w = (c.maxWidth - (cols - 1) * 14) / cols;
                return Wrap(
                  spacing: 14,
                  runSpacing: 14,
                  children: [
                    SizedBox(
                      width: w,
                      child: KpiCard(
                        title: 'Pending FPI Queue',
                        value: '${pending.length}',
                        subtitle:
                            'Oldest: ${oldestMin}m • Avg wait: ${avgWait}m',
                        icon: Icons.hourglass_top,
                        accent: AppColors.orange,
                        onTap: () => context.go('/management/qc/pending'),
                      ),
                    ),
                    SizedBox(
                      width: w,
                      child: KpiCard(
                        title: 'Approved / Rejected',
                        value: '$approved / $rejected',
                        subtitle: 'Reinspection pending: $reinspect',
                        icon: Icons.verified_outlined,
                        accent: AppColors.green,
                      ),
                    ),
                    SizedBox(
                      width: w,
                      child: KpiCard(
                        title: 'Quality Hold Quantity',
                        value: '$holdQty Nos',
                        subtitle: '${holds.length} active hold setup(s)',
                        icon: Icons.pause_circle_outline,
                        accent: AppColors.red,
                        onTap: () => context.go('/management/qc/holds'),
                      ),
                    ),
                    SizedBox(
                      width: w,
                      child: KpiCard(
                        title: 'CTQ Failures',
                        value: '$ctqFails',
                        subtitle: 'Requires mandatory disposition',
                        icon: Icons.priority_high,
                        accent: AppColors.red,
                        onTap: () => context.go('/management/qc/rejections'),
                      ),
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: 18),
            // Prioritized pending & hold inspections
            for (final item in [...pending, ...holds]
              ..sort((a, b) => b.waitingMinutes.compareTo(a.waitingMinutes))) ...[
              QualityInspectionCard(item: item, allowActions: true),
              const SizedBox(height: 12),
            ],
          ],
        ),
      ),
    );
  }
}

class QualityInspectionCard extends ConsumerWidget {
  const QualityInspectionCard({
    super.key,
    required this.item,
    required this.allowActions,
  });

  final QualityInspectionView item;
  final bool allowActions;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rep = item.report;
    final approvalBlockReason = BusinessRules.validateFpiApproval(rep);
    final canApprove = approvalBlockReason == null;
    final failedObs = rep.failedObservations;

    return Card(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: rep.hasMandatoryNg
              ? AppColors.red.withValues(alpha: 0.6)
              : AppColors.border,
          width: rep.hasMandatoryNg ? 1.5 : 1,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 10,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  '${rep.reportCode} • ${rep.machineNumber} • ${rep.partNumber}',
                  style: const TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w800,
                    color: AppColors.navy,
                  ),
                ),
                StatusPill(
                  label: 'Batch: ${rep.displayBatchNumber}',
                  color: AppColors.navy,
                  backgroundColor: AppColors.background,
                  icon: Icons.layers_outlined,
                ),
                StatusPill.fpi(rep.status),
                StatusPill(
                  label: 'Waiting ${item.waitingMinutes} min',
                  color: item.waitingMinutes > 60
                      ? AppColors.red
                      : AppColors.textSecondary,
                  backgroundColor: item.waitingMinutes > 60
                      ? AppColors.redSoft
                      : AppColors.background,
                  icon: Icons.schedule,
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              '${rep.partName} • ${rep.operationName} • Setup ${rep.setupCode} • Drg ${rep.drawingRevision} • Attempt #${rep.attemptNo} • Operator: ${rep.employeeName}',
              style: const TextStyle(
                fontSize: 12.5,
                color: AppColors.textSecondary,
              ),
            ),
            if (failedObs.isNotEmpty) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.redSoft,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: AppColors.red.withValues(alpha: 0.5)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Row(
                      children: [
                        Icon(Icons.gpp_bad_outlined,
                            color: AppColors.red, size: 18),
                        SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            'APPROVAL LOCKED — Mandatory NG Observation Detected',
                            style: TextStyle(
                              color: AppColors.red,
                              fontWeight: FontWeight.w800,
                              fontSize: 12.5,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    for (final fo in failedObs) ...[
                      Builder(builder: (context) {
                        final dev = fo.deviationFromLimit;
                        final devText = dev != null
                            ? ' (Deviation: ${dev >= 0 ? "+" : ""}${dev.toStringAsFixed(2)} ${fo.param.unit})'
                            : '';
                        return Text(
                          '• ${fo.param.name}: Actual ${fo.param.observationType == "numeric" ? "${fo.numericValue?.toStringAsFixed(2)} ${fo.param.unit}" : fo.choiceValue} vs Limits ${fo.param.minValue?.toStringAsFixed(2)}–${fo.param.maxValue?.toStringAsFixed(2)} ${fo.param.unit}$devText',
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF991B1B),
                          ),
                        );
                      }),
                    ],
                  ],
                ),
              ),
            ],
            const SizedBox(height: 10),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                headingRowHeight: 38,
                dataRowMinHeight: 36,
                dataRowMaxHeight: 42,
                columns: const [
                  DataColumn(label: Text('Parameter')),
                  DataColumn(label: Text('Limits')),
                  DataColumn(label: Text('Actual')),
                  DataColumn(label: Text('Result')),
                ],
                rows: rep.observations
                    .map(
                      (o) => DataRow(
                        cells: [
                          DataCell(Text(
                            '${o.param.name}${o.param.isCtq ? " (CTQ)" : ""}',
                          )),
                          DataCell(Text(
                            o.param.observationType == 'numeric'
                                ? '${o.param.minValue!.toStringAsFixed(2)} – ${o.param.maxValue!.toStringAsFixed(2)} ${o.param.unit}'
                                : 'OK / NG',
                          )),
                          DataCell(Text(
                            o.param.observationType == 'numeric'
                                ? '${o.numericValue?.toStringAsFixed(2) ?? "-"} ${o.param.unit}'
                                : (o.choiceValue ?? '-'),
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          )),
                          DataCell(
                            Text(
                              o.isOk == true ? 'OK' : 'NG',
                              style: TextStyle(
                                fontWeight: FontWeight.w800,
                                color: o.isOk == true
                                    ? AppColors.green
                                    : AppColors.red,
                              ),
                            ),
                          ),
                        ],
                      ),
                    )
                    .toList(),
              ),
            ),
            if (allowActions &&
                (rep.status == FpiStatus.pendingQualityApproval ||
                    rep.status == FpiStatus.qualityHold ||
                    rep.status == FpiStatus.reinspectionRequired)) ...[
              const SizedBox(height: 12),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                children: [
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.green,
                    ),
                    // Hard lockout: disabled when ANY mandatory observation is NG or incomplete!
                    onPressed: canApprove
                        ? () async {
                            if (!AppConfig.isDemo) {
                              final err = await ref
                                  .read(demoAppProvider.notifier)
                                  .decideInspectionLive(
                                    report: rep,
                                    decision: FpiStatus.approved,
                                    remarks: 'Dimensions verified within tolerance.',
                                  );
                              if (err != null && context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(content: Text(err)),
                                );
                              }
                              return;
                            }
                            ref
                                .read(demoAppProvider.notifier)
                                .decideInspection(
                                  report: rep,
                                  decision: FpiStatus.approved,
                                  remarks: 'Dimensions verified within tolerance.',
                                );
                          }
                        : null,
                    icon: const Icon(Icons.verified_outlined, size: 18),
                    label: const Text('Approve FPI'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () async {
                      if (!AppConfig.isDemo) {
                        await ref
                            .read(demoAppProvider.notifier)
                            .decideInspectionLive(
                              report: rep,
                              decision: FpiStatus.reinspectionRequired,
                              remarks: 'Reinspection requested after adjustment.',
                            );
                        return;
                      }
                      ref
                          .read(demoAppProvider.notifier)
                          .decideInspection(
                            report: rep,
                            decision: FpiStatus.reinspectionRequired,
                            remarks: 'Reinspection requested after adjustment.',
                          );
                    },
                    icon: const Icon(Icons.refresh, size: 18),
                    label: const Text('Request Reinspection'),
                  ),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.red,
                    ),
                    onPressed: () async {
                      final ctrl = TextEditingController();
                      final reason = await showDialog<String>(
                        context: context,
                        builder: (ctx) => AlertDialog(
                          title: const Text('Reject FPI (Mandatory Reason)'),
                          content: TextField(
                            controller: ctrl,
                            decoration: const InputDecoration(
                              labelText: 'Rejection Reason',
                              hintText: 'e.g., Bore ID oversize',
                            ),
                          ),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(ctx),
                              child: const Text('Cancel'),
                            ),
                            FilledButton(
                              style: FilledButton.styleFrom(
                                  backgroundColor: AppColors.red),
                              onPressed: () {
                                if (ctrl.text.trim().isNotEmpty) {
                                  Navigator.pop(ctx, ctrl.text.trim());
                                }
                              },
                              child: const Text('Reject & Hold'),
                            ),
                          ],
                        ),
                      );
                      if (reason != null) {
                        if (!AppConfig.isDemo) {
                          await ref
                              .read(demoAppProvider.notifier)
                              .decideInspectionLive(
                                report: rep,
                                decision: FpiStatus.rejected,
                                remarks: reason,
                              );
                        } else {
                          ref.read(demoAppProvider.notifier).decideInspection(
                                report: rep,
                                decision: FpiStatus.rejected,
                                remarks: reason,
                              );
                        }
                      }
                    },
                    icon: const Icon(Icons.cancel_outlined, size: 18),
                    label: const Text('Reject & Hold'),
                  ),
                ],
              ),
            ],
            if (item.previousAttempts.isNotEmpty) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppColors.background,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: AppColors.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Previous Attempts (Preserved Audit History)',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: AppColors.navy,
                      ),
                    ),
                    const SizedBox(height: 4),
                    for (final old in item.previousAttempts)
                      Text(
                        'Attempt #${old.attemptNo} (${old.reportCode}): ${old.status.label} — ${old.observations.where((o) => o.param.observationType == "numeric").take(1).map((o) => "${o.param.name}: ${o.numericValue?.toStringAsFixed(2)} ${o.param.unit} (${o.isOk == true ? "OK" : "NG"})").join(", ")}',
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.textSecondary,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
