import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/config/app_config.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/industrial_widgets.dart';
import '../../data/demo/demo_state.dart';
import '../../domain/entities/entities.dart';
import '../../domain/models/scoped_views.dart';
import 'management_shell.dart';

/// PRODUCTION SUPERVISOR — "Production Control"
///
/// STRICTLY ZERO FINANCIAL INFORMATION:
/// Uses [quantityOnlyJobsProvider] which contains NO piece rates, NO earnings,
/// NO group percentages, NO labour cost, and ONLY the assigned Business Unit.
class ProductionSupervisorDashboardScreen extends ConsumerWidget {
  const ProductionSupervisorDashboardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final jobs = ref.watch(quantityOnlyJobsProvider);
    final activeJobs = jobs.where((j) => j.status == JobStatus.active).toList();
    final activeEmployees = activeJobs.map((j) => j.employeeCode).toSet().length;
    final activeMachines = activeJobs.map((j) => j.machineNumber).toSet().length;
    final totalQty = jobs.fold<int>(0, (s, j) => s + j.totalQty);
    final acceptedQty = jobs.fold<int>(0, (s, j) => s + j.acceptedQty);
    final rejQty = jobs.fold<int>(0, (s, j) => s + j.rejectedQty);
    final reworkQty = jobs.fold<int>(0, (s, j) => s + j.reworkQty);
    final pendingApprovals =
        jobs.where((j) => j.status == JobStatus.submitted).length;
    final pendingFpi = jobs
        .where((j) => j.fpiStatus == FpiStatus.pendingQualityApproval)
        .length;
    final holdQty = jobs
        .where((j) =>
            j.status == JobStatus.onHold ||
            j.fpiStatus == FpiStatus.qualityHold)
        .fold<int>(0, (s, j) => s + j.totalQty);

    // Group production by machine (quantities only!)
    final byMachine = <String, int>{};
    for (final j in jobs) {
      byMachine[j.machineNumber] =
          (byMachine[j.machineNumber] ?? 0) + j.totalQty;
    }

    return ManagementScaffold(
      pageTitle: 'Production Control',
      activeRoute: '/management/production-supervisor',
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
                        title: 'Employees / Machines Active',
                        value: '$activeEmployees Emp • $activeMachines Mc',
                        subtitle: '${activeJobs.length} open production job(s)',
                        icon: Icons.precision_manufacturing_outlined,
                        accent: AppColors.navy,
                        onTap: () => context.go('/management/prod/active'),
                      ),
                    ),
                    SizedBox(
                      width: w,
                      child: KpiCard(
                        title: 'Production Quantity',
                        value: '${AppFormatters.quantity(totalQty)} Nos',
                        subtitle:
                            'Accepted ${AppFormatters.quantity(acceptedQty)} Nos',
                        icon: Icons.inventory_2_outlined,
                        accent: AppColors.blue,
                      ),
                    ),
                    SizedBox(
                      width: w,
                      child: KpiCard(
                        title: 'Rejected / Rework',
                        value: '$rejQty / $reworkQty Nos',
                        subtitle: 'Hold Qty: $holdQty Nos',
                        icon: Icons.warning_amber_outlined,
                        accent: AppColors.orange,
                        onTap: () => context.go('/management/prod/rejections'),
                      ),
                    ),
                    SizedBox(
                      width: w,
                      child: KpiCard(
                        title: 'Pending Approvals & FPI',
                        value: '$pendingApprovals Qty • $pendingFpi FPI',
                        subtitle: 'Tap to verify submitted quantities',
                        icon: Icons.fact_check_outlined,
                        accent: AppColors.green,
                        onTap: () => context.go('/management/prod/approvals'),
                      ),
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: 18),
            // Machine-wise production quantities ONLY
            Card(
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Machine-wise Production (Assigned BU — Quantities Only)',
                      style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.navy,
                      ),
                    ),
                    const SizedBox(height: 12),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: DataTable(
                        columns: const [
                          DataColumn(label: Text('Machine')),
                          DataColumn(label: Text('Total Qty (Nos)')),
                          DataColumn(label: Text('Active Jobs')),
                          DataColumn(label: Text('FPI Status')),
                        ],
                        rows: byMachine.entries.map((e) {
                          final mJobs = jobs
                              .where((j) => j.machineNumber == e.key)
                              .toList();
                          final activeCount = mJobs
                              .where((j) => j.status == JobStatus.active)
                              .length;
                          return DataRow(cells: [
                            DataCell(Text(e.key,
                                style: const TextStyle(
                                    fontWeight: FontWeight.w700))),
                            DataCell(Text(AppFormatters.quantity(e.value))),
                            DataCell(Text('$activeCount')),
                            DataCell(StatusPill.fpi(mJobs.first.fpiStatus)),
                          ]);
                        }).toList(),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 18),
            // Inline Pending Quantity Approval Queue (ZERO monetary fields!)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Expanded(
                          child: Text(
                            'Pending Quantity Approvals',
                            style: TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w700,
                              color: AppColors.navy,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        TextButton(
                          onPressed: () =>
                              context.go('/management/prod/approvals'),
                          child: const Text('Open Full Queue'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    for (final job in jobs
                        .where((j) => j.status == JobStatus.submitted)) ...[
                      ProductionApprovalCard(job: job),
                      const SizedBox(height: 10),
                    ],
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

/// Reusable quantity-only approval card (NEVER displays rates or INR amounts).
class ProductionApprovalCard extends ConsumerWidget {
  const ProductionApprovalCard({super.key, required this.job});
  final QuantityOnlyJobView job;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isDualHold = job.status == JobStatus.onHold &&
        job.fpiStatus == FpiStatus.qualityHold;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                '${job.machineNumber} • ${job.partNumber}',
                style: const TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w800,
                  color: AppColors.navy,
                ),
              ),
              StatusPill(
                label: 'Batch: ${job.displayBatchNumber}',
                color: AppColors.navy,
                backgroundColor: AppColors.card,
                icon: Icons.layers_outlined,
              ),
              if (isDualHold)
                const StatusPill(
                  label: 'Job & FPI Hold',
                  color: AppColors.red,
                  backgroundColor: AppColors.redSoft,
                  icon: Icons.gpp_maybe_outlined,
                )
              else ...[
                StatusPill.job(job.status),
                StatusPill.fpi(job.fpiStatus),
              ],
            ],
          ),
          const SizedBox(height: 6),
          Text(
            '${job.employeeName} (${job.employeeCode}) • ${job.operationName} • Job ${job.jobCode}',
            style: const TextStyle(
              fontSize: 13,
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Total: ${job.totalQty} Nos  |  Accepted: ${job.acceptedQty}  |  Rejected: ${job.rejectedQty}  |  Rework: ${job.reworkQty}',
            style: const TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: 13.5,
            ),
          ),
          if (job.remarks != null) ...[
            const SizedBox(height: 4),
            Text(
              'Remarks: ${job.remarks}',
              style: const TextStyle(
                fontSize: 12.5,
                color: AppColors.textSecondary,
              ),
            ),
          ],
          const SizedBox(height: 10),
          Wrap(
            spacing: 10,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: AppColors.green),
                onPressed: job.status == JobStatus.submitted
                    ? () async {
                        if (!AppConfig.isDemo) {
                          final err = await ref
                              .read(demoAppProvider.notifier)
                              .approveProductionJobLive(job.jobId);
                          if (!context.mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(err ?? '${job.jobCode} quantity approved.'),
                            ),
                          );
                          return;
                        }
                        final ok = ref
                            .read(demoAppProvider.notifier)
                            .approveProductionJobById(job.jobId);
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(ok
                                ? '${job.jobCode} quantity approved.'
                                : 'Blocked by Quality Gate: FPI must be Approved before finalizing.'),
                          ),
                        );
                      }
                    : null,
                icon: const Icon(Icons.check, size: 18),
                label: const Text('Approve Quantity'),
              ),
              OutlinedButton.icon(
                onPressed: () async {
                  final ctrl = TextEditingController();
                  final reason = await showDialog<String>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      title: const Text('Return Quantity for Correction'),
                      content: TextField(
                        controller: ctrl,
                        decoration: const InputDecoration(
                          labelText: 'Mandatory Reason',
                          hintText: 'e.g., Recount scrap tray',
                        ),
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(ctx),
                          child: const Text('Cancel'),
                        ),
                        FilledButton(
                          onPressed: () {
                            if (ctrl.text.trim().isNotEmpty) {
                              Navigator.pop(ctx, ctrl.text.trim());
                            }
                          },
                          child: const Text('Return'),
                        ),
                      ],
                    ),
                  );
                  if (reason != null) {
                    if (!AppConfig.isDemo) {
                      await ref
                          .read(demoAppProvider.notifier)
                          .returnProductionJobLive(job.jobId, reason);
                    } else {
                      ref
                          .read(demoAppProvider.notifier)
                          .returnProductionJobById(job.jobId, reason);
                    }
                  }
                },
                icon: const Icon(Icons.undo, size: 18),
                label: const Text('Return for Correction'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
