import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/industrial_widgets.dart';
import '../../data/demo/demo_state.dart';
import '../../domain/entities/entities.dart';
import '../../domain/rules/business_rules.dart';
import '../../domain/services/earnings_aggregation_service.dart';
import 'dashboard_filter_bar.dart';
import 'management_shell.dart';

/// OPERATIONAL HEAD — "Operations Overview"
/// Uses the exact same centralized [EarningsAggregationService], date/BU/shift
/// filters, and separate Active vs Quality Hold counts as Plant Head.
class OperationalHeadDashboardScreen extends ConsumerStatefulWidget {
  const OperationalHeadDashboardScreen({super.key});

  @override
  ConsumerState<OperationalHeadDashboardScreen> createState() =>
      _OperationalHeadDashboardScreenState();
}

class _OperationalHeadDashboardScreenState
    extends ConsumerState<OperationalHeadDashboardScreen> {
  DashboardFilterState _filter = const DashboardFilterState();

  @override
  Widget build(BuildContext context) {
    final app = ref.watch(demoAppProvider);
    final clock = ref.watch(businessClockProvider);
    final opToday = EarningsAggregationService.currentOperationalDate(clock);
    final activeBus = app.activeBusinessUnits;
    final allJobs = ref.watch(companyActiveFinancialJobsProvider);
    final jobs = _filter.applyJobs(allJobs, opToday);
    final inspections = ref.watch(qualityOnlyInspectionsProvider);

    final sum = EarningsAggregationService.summarize(jobs: jobs);
    final pendingQcPaise = jobs
        .where((j) =>
            j.totalQty > 0 &&
            j.earningsState == EarningsState.pendingQualityApproval)
        .fold<int>(0, (s, j) => s + j.grossEarningsPaise);
    final pendingSupPaise = jobs
        .where((j) =>
            j.totalQty > 0 &&
            (j.earningsState == EarningsState.pendingProductionApproval ||
                j.earningsState == EarningsState.pendingBothApprovals))
        .fold<int>(0, (s, j) => s + j.grossEarningsPaise);

    // Strictly separate Running active jobs from Quality Hold jobs!
    final runningJobs = jobs.where((j) => j.status == JobStatus.active).toList();
    final holdJobs = jobs
        .where((j) =>
            j.status == JobStatus.onHold ||
            j.fpiStatus == FpiStatus.qualityHold)
        .toList();
    final activeWorkers = BusinessRules.countUniqueActiveWorkers(runningJobs);
    final runningMachines = runningJobs.map((j) => j.machineId).toSet().length;
    final totalQty = BusinessRules.aggregatePhysicalProduction(jobs);
    final rejQty = jobs.fold<int>(0, (s, j) => s + j.rejectedQty);
    final reworkQty = jobs.fold<int>(0, (s, j) => s + j.reworkQty);
    final rejPct = totalQty > 0 ? rejQty * 100.0 / totalQty : 0.0;

    final pendingProd =
        jobs.where((j) => j.status == JobStatus.submitted).length;
    final pendingQc = inspections
        .where((q) => q.report.status == FpiStatus.pendingQualityApproval)
        .toList();
    final avgWaitMin = pendingQc.isEmpty
        ? 0
        : (pendingQc.fold<int>(0, (s, q) => s + q.waitingMinutes) /
                pendingQc.length)
            .round();
    final flagged = jobs.where((j) => j.exceptionFlags.isNotEmpty).toList();

    return ManagementScaffold(
      pageTitle: 'Operations Overview',
      activeRoute: '/management/operational-head',
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const ConnectionStatusBanner(),
            DashboardFilterBar(
              filter: _filter,
              activeBus: activeBus,
              operationalToday: opToday,
              onChanged: (next) => setState(() => _filter = next),
            ),
            const SizedBox(height: 18),
            const Text(
              'Plant Performance & Financial Overview (Read-Only)',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w800,
                color: AppColors.navy,
              ),
            ),
            const SizedBox(height: 8),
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
                        title: 'Active Production Jobs',
                        value: '${runningJobs.length} Running',
                        subtitle:
                            '$activeWorkers worker(s) • $runningMachines running machine(s) • ${holdJobs.length} hold',
                        icon: Icons.precision_manufacturing_outlined,
                        accent: AppColors.blue,
                        onTap: () =>
                            context.go('/management/ops/live-production'),
                      ),
                    ),
                    SizedBox(
                      width: w,
                      child: KpiCard(
                        title: 'Approved Piece-Rate Cost',
                        value: AppFormatters.inrFromPaise(
                            sum.approvedEarningsPaise),
                        subtitle:
                            '${sum.approvedCount} approved • Rej ${rejPct.toStringAsFixed(1)}% • RW $reworkQty',
                        icon: Icons.currency_rupee,
                        accent: AppColors.green,
                        onTap: () => context.go('/management/ops/labour-cost'),
                      ),
                    ),
                    SizedBox(
                      width: w,
                      child: KpiCard(
                        title: 'Pending Approval (Combined)',
                        value: AppFormatters.inrFromPaise(
                            sum.pendingEarningsPaise),
                        subtitle:
                            'QC: ${AppFormatters.inrFromPaise(pendingQcPaise, trimZeroDecimals: true)} • Sup: ${AppFormatters.inrFromPaise(pendingSupPaise, trimZeroDecimals: true)}',
                        icon: Icons.hourglass_top,
                        accent: AppColors.orange,
                        onTap: () => context.go('/management/ops/approvals'),
                      ),
                    ),
                    SizedBox(
                      width: w,
                      child: KpiCard(
                        title: 'Quality Hold & Returned',
                        value: AppFormatters.inrFromPaise(
                            sum.qualityHoldEarningsPaise),
                        subtitle:
                            'Pending+Hold: ${AppFormatters.inrFromPaise(sum.combinedPendingAndHoldPaise, trimZeroDecimals: true)} • Ret: ${AppFormatters.inrFromPaise(sum.returnedEarningsPaise, trimZeroDecimals: true)}',
                        icon: Icons.undo,
                        accent: AppColors.red,
                        onTap: () => context.go('/management/ops/alerts'),
                      ),
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: 18),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Active Business Unit Throughput',
                      style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.navy,
                      ),
                    ),
                    const SizedBox(height: 10),
                    for (final bu in activeBus) ...[
                      Builder(builder: (context) {
                        final buJobs =
                            jobs.where((j) => j.buId == bu.id).toList();
                        final qty =
                            BusinessRules.aggregatePhysicalProduction(buJobs);
                        final holds = buJobs
                            .where((j) => j.status == JobStatus.onHold)
                            .length;
                        return ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: const CircleAvatar(
                            backgroundColor: AppColors.greenSoft,
                            child: Icon(Icons.factory_outlined,
                                color: AppColors.green),
                          ),
                          title: Text(bu.name,
                              style:
                                  const TextStyle(fontWeight: FontWeight.w700)),
                          subtitle: Text(
                            'Jobs: ${buJobs.length} • Op Qty: ${AppFormatters.quantity(qty)} Nos • Holds: $holds • Pending Sup: $pendingProd • Avg FPI Wait: ${avgWaitMin}m',
                          ),
                          trailing: TextButton(
                            onPressed: () =>
                                context.go('/management/ops/bu-performance'),
                            child: const Text('Inspect'),
                          ),
                        );
                      }),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: 18),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Operational Exceptions & Escalations',
                      style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.navy,
                      ),
                    ),
                    const SizedBox(height: 8),
                    if (flagged.isEmpty)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 10),
                        child: Text('No flagged operational exceptions in current filter.'),
                      ),
                    for (final j in flagged) ...[
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.warning_amber_rounded,
                            color: AppColors.red),
                        title: Text(
                          '${j.machineNumber} • ${j.partNumber} — ${j.employeeName}',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        subtitle: Text(
                          'Flags: ${j.exceptionFlags.join(", ")} • Qty: ${j.totalQty} Nos${j.remarks != null ? " • ${j.remarks}" : ""}',
                        ),
                        trailing: StatusPill.job(j.status),
                      ),
                      const Divider(),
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
