import 'package:fl_chart/fl_chart.dart';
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

/// PLANT HEAD — "Plant Overview"
/// Stage 3 corrections: clean section names, inactive BU machine filtering
/// (e.g. BRAKE-01 excluded), separate Active vs Quality Hold counts, full
/// overnight timestamps, priority sorting, and common date/BU/shift filters.
class PlantHeadDashboardScreen extends ConsumerStatefulWidget {
  const PlantHeadDashboardScreen({super.key});

  @override
  ConsumerState<PlantHeadDashboardScreen> createState() =>
      _PlantHeadDashboardScreenState();
}

class _PlantHeadDashboardScreenState
    extends ConsumerState<PlantHeadDashboardScreen> {
  DashboardFilterState _filter = const DashboardFilterState();
  bool _showAllMachines = false;

  @override
  Widget build(BuildContext context) {
    final app = ref.watch(demoAppProvider);
    final clock = ref.watch(businessClockProvider);
    final opToday = EarningsAggregationService.currentOperationalDate(clock);
    final activeBus = app.activeBusinessUnits;
    final activeBuIds = activeBus.map((b) => b.id).toSet();

    final baseActiveBuJobs = ref.watch(companyActiveFinancialJobsProvider);
    final scopedJobs = _filter.applyJobs(baseActiveBuJobs, opToday);
    final audits = ref.watch(auditLogsProvider);

    // Filter earnings using the centralized aggregation service.
    final sum = EarningsAggregationService.summarize(jobs: scopedJobs);

    // Split pending quality vs pending production explicitly.
    final pendingQcPaise = scopedJobs
        .where((j) =>
            j.totalQty > 0 &&
            j.earningsState == EarningsState.pendingQualityApproval)
        .fold<int>(0, (s, j) => s + j.grossEarningsPaise);
    final pendingSupPaise = scopedJobs
        .where((j) =>
            j.totalQty > 0 &&
            (j.earningsState == EarningsState.pendingProductionApproval ||
                j.earningsState == EarningsState.pendingBothApprovals))
        .fold<int>(0, (s, j) => s + j.grossEarningsPaise);

    // Strictly separate RUNNING active jobs from QUALITY HOLD jobs!
    final runningJobs =
        scopedJobs.where((j) => j.status == JobStatus.active).toList();
    final holdJobs = scopedJobs
        .where((j) =>
            j.status == JobStatus.onHold ||
            j.fpiStatus == FpiStatus.qualityHold)
        .toList();
    final uniqueActiveWorkers =
        BusinessRules.countUniqueActiveWorkers(runningJobs);
    final occupiedMachines =
        runningJobs.map((j) => j.machineId).toSet().length;
    final heldMachines = holdJobs.map((j) => j.machineId).toSet().length;

    final submittedTotal = scopedJobs.fold<int>(0, (s, j) => s + j.totalQty);
    final rejQty = scopedJobs.fold<int>(0, (s, j) => s + j.rejectedQty);
    final reworkQty = scopedJobs.fold<int>(0, (s, j) => s + j.reworkQty);
    final rejPct = submittedTotal > 0 ? rejQty * 100.0 / submittedTotal : 0.0;
    final ledgerPendingSupJobs = scopedJobs
        .where((j) =>
            j.earningsState == EarningsState.pendingProductionApproval ||
            j.earningsState == EarningsState.pendingBothApprovals)
        .toList();
    final unpostedJobs = scopedJobs
        .where((j) => j.earningsState == EarningsState.unpostedSubmission)
        .toList();
    final pendingQtyTotal =
        ledgerPendingSupJobs.fold<int>(0, (s, j) => s + j.totalQty);
    final pendingFpi = app.inspections
        .where((r) =>
            activeBuIds.contains(r.buId) &&
            (_filter.selectedBuId == null || r.buId == _filter.selectedBuId) &&
            r.status == FpiStatus.pendingQualityApproval)
        .length;
    final returnedCount =
        scopedJobs.where((j) => j.status == JobStatus.returned).length;
    final pendingSupCount = ledgerPendingSupJobs.length;
    final unpostedCount = unpostedJobs.length;
    final unsyncedDevices =
        app.devices.where((d) => d.pendingSyncCount > 0).length;

    // Strictly ACTIVE BU & ACTIVE machines only (excludes inactive BRAKE-01 & TEMP-CNC-99!)
    final eligibleMachines = app.machines.where((m) {
      if (!m.isActive) return false;
      if (!activeBuIds.contains(m.buId)) return false;
      if (_filter.selectedBuId != null && m.buId != _filter.selectedBuId) {
        return false;
      }
      return true;
    }).toList();

    final machineRows = eligibleMachines.map((m) {
      final activeList = baseActiveBuJobs
          .where((j) =>
              j.machineId == m.id &&
              (j.status == JobStatus.active || j.status == JobStatus.onHold))
          .toList();
      final active = activeList.firstOrNull;
      final hasConflict = activeList.length > 1;
      final prio = machineStatusSortPriority(active, hasConflict);
      return (
        machine: m,
        active: active,
        conflictCount: activeList.length,
        hasConflict: hasConflict,
        priority: prio,
      );
    }).toList()
      ..sort((a, b) {
        final p = a.priority.compareTo(b.priority);
        if (p != 0) return p;
        return a.machine.machineNumber.compareTo(b.machine.machineNumber);
      });

    final visibleMachineRows =
        _showAllMachines ? machineRows : machineRows.take(8).toList();

    return ManagementScaffold(
      pageTitle: 'Plant Overview',
      activeRoute: '/management/plant-head',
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

            // Plant Performance
            const _SectionLabel('Plant Performance'),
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
                            '$uniqueActiveWorkers worker(s) • $occupiedMachines running machine(s)',
                        icon: Icons.precision_manufacturing_outlined,
                        accent: AppColors.navy,
                        onTap: () => context.go('/management/live-production'),
                      ),
                    ),
                    SizedBox(
                      width: w,
                      child: KpiCard(
                        title: 'Quality Hold Jobs',
                        value: '${holdJobs.length} Held',
                        subtitle:
                            '$heldMachines machine(s) held • Excluded from running count',
                        icon: Icons.pause_circle_outline,
                        accent: AppColors.red,
                        onTap: () =>
                            context.go('/management/quality-management'),
                      ),
                    ),
                    SizedBox(
                      width: w,
                      child: KpiCard(
                        title: 'Pending Inspections',
                        value: '$pendingFpi FPI',
                        subtitle: unpostedCount > 0
                            ? '$pendingSupCount qty approval(s) (${AppFormatters.quantity(pendingQtyTotal)} Nos) • $unpostedCount unposted'
                            : '$pendingSupCount qty approval(s) • ${AppFormatters.quantity(pendingQtyTotal)} Nos',
                        icon: Icons.fact_check_outlined,
                        accent: AppColors.orange,
                        onTap: () =>
                            context.go('/management/quality-management'),
                      ),
                    ),
                    SizedBox(
                      width: w,
                      child: KpiCard(
                        title: 'Rejection & Rework',
                        value: '${rejPct.toStringAsFixed(1)}% Rej',
                        subtitle:
                            'Rej $rejQty Nos • Rework $reworkQty Nos • $returnedCount returned',
                        icon: Icons.warning_amber_outlined,
                        accent: AppColors.red,
                        onTap: () =>
                            context.go('/management/production-approvals'),
                      ),
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: 18),

            // Financial Overview
            const _SectionLabel('Financial Overview'),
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
                        title: 'Approved Piece-Rate Earnings',
                        value: AppFormatters.inrFromPaise(
                            sum.approvedEarningsPaise),
                        subtitle:
                            '${sum.approvedCount} approved job(s) • ${_filter.datePreset.label}',
                        icon: Icons.verified_outlined,
                        accent: AppColors.green,
                        onTap: () =>
                            context.go('/management/employee-earnings'),
                      ),
                    ),
                    SizedBox(
                      width: w,
                      child: KpiCard(
                        title: 'Pending Approval (Combined)',
                        value: AppFormatters.inrFromPaise(
                            sum.pendingEarningsPaise),
                        subtitle: sum.unpostedEstimatePaise > 0
                            ? 'QC: ${AppFormatters.inrFromPaise(pendingQcPaise, trimZeroDecimals: true)} • Sup: ${AppFormatters.inrFromPaise(pendingSupPaise, trimZeroDecimals: true)} • Submitted: ${AppFormatters.inrFromPaise(sum.unpostedEstimatePaise, trimZeroDecimals: true)}'
                            : 'QC: ${AppFormatters.inrFromPaise(pendingQcPaise, trimZeroDecimals: true)} • Sup: ${AppFormatters.inrFromPaise(pendingSupPaise, trimZeroDecimals: true)}',
                        icon: Icons.hourglass_top,
                        accent: AppColors.orange,
                        onTap: () =>
                            context.go('/management/production-approvals'),
                      ),
                    ),
                    SizedBox(
                      width: w,
                      child: KpiCard(
                        title: 'Quality Hold Earnings',
                        value: AppFormatters.inrFromPaise(
                            sum.qualityHoldEarningsPaise),
                        subtitle:
                            'Pending + Hold: ${AppFormatters.inrFromPaise(sum.combinedPendingAndHoldPaise, trimZeroDecimals: true)}',
                        icon: Icons.pause_circle_outline,
                        accent: AppColors.red,
                        onTap: () =>
                            context.go('/management/quality-management'),
                      ),
                    ),
                    SizedBox(
                      width: w,
                      child: KpiCard(
                        title: 'Returned for Correction',
                        value: AppFormatters.inrFromPaise(
                            sum.returnedEarningsPaise),
                        subtitle:
                            '${sum.returnedCount} job(s) • Kept separate from pending',
                        icon: Icons.undo,
                        accent: const Color(0xFF7C3AED),
                        onTap: () =>
                            context.go('/management/production-approvals'),
                      ),
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: 18),

            // Live Machine Status (Active BUs ONLY, priority-sorted, full overnight date+time!)
            Wrap(
              spacing: 12,
              runSpacing: 4,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                const _SectionLabel('Live Machine Status'),
                Text(
                  '${machineRows.length} active-BU machine(s) • Sorted: Hold → Pending FPI → Active → Idle',
                  style: const TextStyle(
                      fontSize: 12, color: AppColors.textSecondary),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    LayoutBuilder(
                      builder: (context, constraints) => SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                              minWidth: constraints.maxWidth),
                          child: DataTable(
                            columnSpacing: 20,
                            horizontalMargin: 12,
                            headingRowHeight: 42,
                            dataRowMinHeight: 44,
                            dataRowMaxHeight: 58,
                            columns: const [
                              DataColumn(label: Text('Machine')),
                              DataColumn(label: Text('Employee / Group')),
                              DataColumn(label: Text('Part & Operation')),
                              DataColumn(label: Text('Batch')),
                              DataColumn(label: Text('Started (IST)')),
                              DataColumn(label: Text('Job Status')),
                            ],
                            rows: visibleMachineRows.map((row) {
                              final m = row.machine;
                              final active = row.active;
                              final statusLabel = active == null
                                  ? 'No Active Job'
                                  : (row.hasConflict
                                      ? 'CONFLICT (${row.conflictCount})'
                                      : (active.status == JobStatus.onHold ||
                                              active.fpiStatus ==
                                                  FpiStatus.qualityHold
                                          ? 'Quality Hold'
                                          : (active.fpiStatus ==
                                                  FpiStatus
                                                      .pendingQualityApproval
                                              ? 'Pending FPI'
                                              : (active.fpiStatus ==
                                                      FpiStatus.notSubmitted
                                                  ? 'Awaiting FPI'
                                                  : 'Active Production'))));
                              final statusColor = active == null
                                  ? AppColors.textMuted
                                  : (row.hasConflict ||
                                          statusLabel == 'Quality Hold'
                                      ? AppColors.red
                                      : (statusLabel == 'Active Production'
                                          ? AppColors.green
                                          : const Color(0xFFB45309)));
                              return DataRow(cells: [
                                DataCell(Text(
                                  m.machineNumber,
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w700),
                                )),
                                DataCell(ConstrainedBox(
                                  constraints:
                                      const BoxConstraints(maxWidth: 190),
                                  child: Text(
                                    active == null
                                        ? '—'
                                        : (active.isGroup
                                            ? (active.groupName ?? 'Group')
                                            : active.employeeName),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                )),
                                DataCell(ConstrainedBox(
                                  constraints:
                                      const BoxConstraints(maxWidth: 220),
                                  child: Text(
                                    active == null
                                        ? '—'
                                        : '${active.partNumber} • ${active.operationName}',
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                )),
                                DataCell(Text(
                                    active?.displayBatchNumber ?? '—',
                                    style: const TextStyle(fontSize: 12.5))),
                                DataCell(Text(
                                  active == null
                                      ? '—'
                                      : AppFormatters.dateTimeIst(
                                          active.startedAt),
                                  style: const TextStyle(fontSize: 12.5),
                                )),
                                DataCell(StatusPill(
                                  label: statusLabel,
                                  color: statusColor,
                                  icon: active == null
                                      ? Icons.pause_circle_outline
                                      : (row.hasConflict
                                          ? Icons.error_outline
                                          : (statusLabel == 'Quality Hold'
                                              ? Icons.block_outlined
                                              : Icons
                                                  .precision_manufacturing_outlined)),
                                )),
                              ]);
                            }).toList(),
                          ),
                        ),
                      ),
                    ),
                    if (machineRows.length > 8)
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton.icon(
                          onPressed: () => setState(
                              () => _showAllMachines = !_showAllMachines),
                          icon: Icon(_showAllMachines
                              ? Icons.expand_less
                              : Icons.expand_more),
                          label: Text(_showAllMachines
                              ? 'Show Top 8'
                              : 'Show All ${machineRows.length} Machines'),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 18),

            // Production Analytics
            const _SectionLabel('Production Analytics'),
            const SizedBox(height: 8),
            LayoutBuilder(
              builder: (context, c) {
                final wide = c.maxWidth >= 880;
                final prodChart = _PlantProductionBarChart(jobs: scopedJobs);
                final costChart = _PlantLabourCostLineChart(jobs: scopedJobs);
                if (wide) {
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(flex: 6, child: prodChart),
                      const SizedBox(width: 16),
                      Expanded(flex: 5, child: costChart),
                    ],
                  );
                }
                return Column(
                  children: [
                    prodChart,
                    const SizedBox(height: 16),
                    costChart,
                  ],
                );
              },
            ),
            const SizedBox(height: 18),

            // Attention Required & Audit Feed
            const _SectionLabel('Attention Required & Audit Feed'),
            const SizedBox(height: 8),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    ActionChip(
                      avatar: const Icon(Icons.hourglass_top,
                          size: 16, color: AppColors.orange),
                      label: Text('$pendingFpi Pending FPI'),
                      onPressed: () =>
                          context.go('/management/quality-management'),
                    ),
                    ActionChip(
                      avatar: const Icon(Icons.fact_check_outlined,
                          size: 16, color: AppColors.blue),
                      label: Text('$pendingSupCount Pending Production'),
                      onPressed: () =>
                          context.go('/management/production-approvals'),
                    ),
                    ActionChip(
                      avatar: const Icon(Icons.pause_circle_outline,
                          size: 16, color: AppColors.red),
                      label: Text('${holdJobs.length} Quality Hold'),
                      onPressed: () =>
                          context.go('/management/quality-management'),
                    ),
                    ActionChip(
                      avatar: const Icon(Icons.undo,
                          size: 16, color: AppColors.red),
                      label: Text('$returnedCount Returned'),
                      onPressed: () =>
                          context.go('/management/production-approvals'),
                    ),
                    ActionChip(
                      avatar: const Icon(Icons.tablet_android_outlined,
                          size: 16, color: AppColors.navy),
                      label: Text('$unsyncedDevices Unsynced Tablet(s)'),
                      onPressed: () => context.go('/management/devices'),
                    ),
                    ActionChip(
                      avatar: const Icon(Icons.dataset_outlined,
                          size: 16, color: AppColors.green),
                      label: const Text('Master Data Setup Center'),
                      onPressed: () => context.go('/management/masters'),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'Recent Audit Activity',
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
                              context.go('/management/audit-logs'),
                          child: const Text('Open Audit Logs'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    for (final entry in audits.take(5)) ...[
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: AppColors.background,
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(color: AppColors.border),
                            ),
                            child: Text(
                              entry.action,
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: AppColors.navy,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              '${entry.detail} — ${entry.actor} (${AppFormatters.dateTimeIst(entry.timestamp)})',
                              style: const TextStyle(fontSize: 13),
                            ),
                          ),
                        ],
                      ),
                      const Divider(height: 16),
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

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: const TextStyle(
        fontSize: 15,
        fontWeight: FontWeight.w800,
        color: AppColors.navy,
        letterSpacing: 0.15,
      ),
    );
  }
}

class _PlantProductionBarChart extends StatelessWidget {
  const _PlantProductionBarChart({required this.jobs});
  final List<ProductionJob> jobs;

  @override
  Widget build(BuildContext context) {
    final byDate = <DateTime, int>{};
    for (final j in jobs) {
      if (j.totalQty <= 0) continue;
      final d = BusinessRules.dateOnly(j.shiftDate);
      byDate[d] = (byDate[d] ?? 0) + j.totalQty;
    }
    final sortedDates = byDate.keys.toList()..sort();
    final maxY = sortedDates.isEmpty
        ? 1000.0
        : (byDate.values.reduce((a, b) => a > b ? a : b) * 1.25)
            .clamp(500.0, double.infinity);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Submitted Production by Operational Date (Nos)',
              style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: AppColors.navy),
            ),
            const SizedBox(height: 4),
            Text(
              '${sortedDates.length} operational date(s) in current filter',
              style: const TextStyle(
                  fontSize: 12, color: AppColors.textSecondary),
            ),
            const SizedBox(height: 18),
            SizedBox(
              height: 220,
              child: sortedDates.isEmpty
                  ? const Center(
                      child: Text('No submitted production in selected range.'))
                  : BarChart(
                      BarChartData(
                        minY: 0,
                        maxY: maxY,
                        gridData: FlGridData(
                          drawVerticalLine: false,
                          getDrawingHorizontalLine: (_) => const FlLine(
                              color: AppColors.border, strokeWidth: 1),
                        ),
                        borderData: FlBorderData(show: false),
                        titlesData: FlTitlesData(
                          topTitles: const AxisTitles(
                              sideTitles: SideTitles(showTitles: false)),
                          rightTitles: const AxisTitles(
                              sideTitles: SideTitles(showTitles: false)),
                          leftTitles: AxisTitles(
                            sideTitles: SideTitles(
                              showTitles: true,
                              reservedSize: 48,
                              getTitlesWidget: (val, _) => Text(
                                val >= 1000
                                    ? '${(val / 1000).toStringAsFixed(1)}K'
                                    : val.toInt().toString(),
                                style: const TextStyle(
                                    fontSize: 11,
                                    color: AppColors.textSecondary),
                              ),
                            ),
                          ),
                          bottomTitles: AxisTitles(
                            sideTitles: SideTitles(
                              showTitles: true,
                              getTitlesWidget: (val, _) {
                                final idx = val.toInt();
                                if (idx < 0 || idx >= sortedDates.length) {
                                  return const SizedBox.shrink();
                                }
                                final d = sortedDates[idx];
                                return Padding(
                                  padding: const EdgeInsets.only(top: 6),
                                  child: Text(
                                    '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}',
                                    style: const TextStyle(
                                        fontSize: 10.5,
                                        color: AppColors.textSecondary),
                                  ),
                                );
                              },
                            ),
                          ),
                        ),
                        barGroups: [
                          for (var i = 0; i < sortedDates.length; i++)
                            BarChartGroupData(
                              x: i,
                              barRods: [
                                BarChartRodData(
                                  toY: byDate[sortedDates[i]]!.toDouble(),
                                  width: 24,
                                  color: i == sortedDates.length - 1
                                      ? AppColors.blue
                                      : AppColors.navy,
                                  borderRadius: const BorderRadius.vertical(
                                      top: Radius.circular(5)),
                                ),
                              ],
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

class _PlantLabourCostLineChart extends StatelessWidget {
  const _PlantLabourCostLineChart({required this.jobs});
  final List<ProductionJob> jobs;

  @override
  Widget build(BuildContext context) {
    final byDate = <DateTime, double>{};
    for (final j in jobs) {
      if (j.totalQty <= 0) continue;
      if (j.earningsState != EarningsState.approved &&
          j.earningsState != EarningsState.periodLocked) {
        continue;
      }
      final d = BusinessRules.dateOnly(j.shiftDate);
      byDate[d] = (byDate[d] ?? 0) + j.grossEarningsPaise / 100.0;
    }
    final sortedDates = byDate.keys.toList()..sort();
    final spots = [
      for (var i = 0; i < sortedDates.length; i++)
        FlSpot(i.toDouble(), byDate[sortedDates[i]]!),
    ];
    final maxVal = spots.isEmpty
        ? 5000.0
        : (spots.map((s) => s.y).reduce((a, b) => a > b ? a : b) * 1.25)
            .clamp(500.0, double.infinity);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Approved Piece-Rate Cost by Date (₹)',
              style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: AppColors.navy),
            ),
            const SizedBox(height: 4),
            Text(
              'Approved jobs only • ${sortedDates.length} date(s)',
              style: const TextStyle(
                  fontSize: 12, color: AppColors.textSecondary),
            ),
            const SizedBox(height: 18),
            SizedBox(
              height: 220,
              child: spots.isEmpty
                  ? const Center(
                      child: Text('No approved earnings in selected range.'))
                  : LineChart(
                      LineChartData(
                        minY: 0,
                        maxY: maxVal,
                        gridData: FlGridData(
                          drawVerticalLine: false,
                          getDrawingHorizontalLine: (_) => const FlLine(
                              color: AppColors.border, strokeWidth: 1),
                        ),
                        borderData: FlBorderData(show: false),
                        titlesData: FlTitlesData(
                          topTitles: const AxisTitles(
                              sideTitles: SideTitles(showTitles: false)),
                          rightTitles: const AxisTitles(
                              sideTitles: SideTitles(showTitles: false)),
                          leftTitles: AxisTitles(
                            sideTitles: SideTitles(
                              showTitles: true,
                              reservedSize: 52,
                              getTitlesWidget: (val, _) => Text(
                                val >= 1000
                                    ? '₹${(val / 1000).toStringAsFixed(1)}K'
                                    : '₹${val.toInt()}',
                                style: const TextStyle(
                                    fontSize: 11,
                                    color: AppColors.textSecondary),
                              ),
                            ),
                          ),
                          bottomTitles: AxisTitles(
                            sideTitles: SideTitles(
                              showTitles: true,
                              interval: 1,
                              getTitlesWidget: (val, _) {
                                final idx = val.toInt();
                                if (idx < 0 || idx >= sortedDates.length) {
                                  return const SizedBox.shrink();
                                }
                                final d = sortedDates[idx];
                                return Padding(
                                  padding: const EdgeInsets.only(top: 6),
                                  child: Text(
                                    '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}',
                                    style: const TextStyle(
                                        fontSize: 10.5,
                                        color: AppColors.textSecondary),
                                  ),
                                );
                              },
                            ),
                          ),
                        ),
                        lineBarsData: [
                          LineChartBarData(
                            spots: spots,
                            isCurved: false,
                            color: AppColors.green,
                            barWidth: 3,
                            dotData: const FlDotData(show: true),
                            belowBarData: BarAreaData(
                              show: true,
                              color: AppColors.green.withValues(alpha: 0.12),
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
