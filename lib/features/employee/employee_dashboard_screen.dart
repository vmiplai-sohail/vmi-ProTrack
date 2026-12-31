import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/config/app_config.dart';
import '../../core/localization/app_strings.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/industrial_widgets.dart';
import '../../data/demo/demo_state.dart';
import '../../data/live/live_sync_service.dart';
import '../../domain/entities/entities.dart';
import '../../domain/services/earnings_aggregation_service.dart';
import 'employee_shell.dart';

/// Shared helper to open the Return-for-Correction resubmission dialog.
Future<void> showReturnedCorrectionDialog({
  required BuildContext context,
  required WidgetRef ref,
  required ProductionJob job,
}) async {
  final app = ref.read(demoAppProvider);
  final s = app.strings;
  final totalCtrl = TextEditingController(text: '${job.totalQty}');
  final rejCtrl = TextEditingController(text: '${job.rejectedQty}');
  final rwCtrl = TextEditingController(text: '${job.reworkQty}');
  final remarksCtrl = TextEditingController();
  String? error;

  await showDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setStateDialog) => AlertDialog(
        title: Text('${s.correctAndResubmit} • ${job.machineNumber}'),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                InfoNoticeBar(
                  message:
                      '${job.returnReason ?? job.remarks ?? "Correction requested."}\nOriginal Qty: ${job.totalQty} Nos (v${job.submissionVersion})',
                  color: AppColors.red,
                  backgroundColor: AppColors.redSoft,
                  icon: Icons.undo,
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: totalCtrl,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(labelText: s.totalQuantity),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: rejCtrl,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(labelText: s.rejectedQuantity),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: rwCtrl,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(labelText: s.reworkQuantity),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: remarksCtrl,
                  decoration: const InputDecoration(
                      labelText: 'Correction Note (Optional)'),
                ),
                if (error != null) ...[
                  const SizedBox(height: 8),
                  Text(error!,
                      style: const TextStyle(
                          color: AppColors.red, fontWeight: FontWeight.w600)),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(s.cancel),
          ),
          FilledButton(
            onPressed: () {
              final t = int.tryParse(totalCtrl.text.trim());
              final rj = int.tryParse(rejCtrl.text.trim());
              final rw = int.tryParse(rwCtrl.text.trim());
              if (t == null || rj == null || rw == null) {
                setStateDialog(
                    () => error = 'Enter valid whole-number quantities.');
                return;
              }
              final err = ref
                  .read(demoAppProvider.notifier)
                  .resubmitReturnedJob(
                    job: job,
                    totalQty: t,
                    rejectedQty: rj,
                    reworkQty: rw,
                    remarks: remarksCtrl.text.trim().isEmpty
                        ? null
                        : remarksCtrl.text.trim(),
                  );
              if (err != null) {
                setStateDialog(() => error = err);
                return;
              }
              Navigator.pop(ctx);
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                      '${job.jobCode} revised and resubmitted (no duplicate earnings created).'),
                ),
              );
            },
            child: Text(s.submit),
          ),
        ],
      ),
    ),
  );
}

/// EMPLOYEE DASHBOARD — "My Production" (Stage 1.2 Refined)
class EmployeeDashboardScreen extends ConsumerWidget {
  const EmployeeDashboardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final app = ref.watch(demoAppProvider);
    final clock = ref.watch(businessClockProvider);
    final s = app.strings;
    final emp = app.activeEmployee ?? app.employees.first;
    final myJobs = ref.watch(employeeOwnJobsProvider);
    final opToday = EarningsAggregationService.currentOperationalDate(clock);

    final todaySum = EarningsAggregationService.today(
      jobs: myJobs,
      operationalToday: opToday,
      employeeId: emp.id,
    );
    final monthSum = EarningsAggregationService.currentMonth(
      jobs: myJobs,
      operationalToday: opToday,
      employeeId: emp.id,
    );

    final activeJobs =
        myJobs.where((j) => j.status == JobStatus.active).toList();
    final returnedJobs =
        myJobs.where((j) => j.status == JobStatus.returned).toList();
    final pendingFpiCount = myJobs
        .where((j) =>
            j.fpiStatus == FpiStatus.pendingQualityApproval ||
            j.fpiStatus == FpiStatus.notSubmitted ||
            j.fpiStatus == FpiStatus.draft)
        .length;
    final completedTodayCount = myJobs
        .where((j) =>
            j.shiftDate == opToday &&
            (j.status == JobStatus.approved || j.status == JobStatus.submitted))
        .length;

    return EmployeePortalScaffold(
      title: s.myProduction,
      showBack: false,
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(18),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1180),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const ConnectionStatusBanner(),
                // Primary 4 Earnings Cards (Centralized Aggregation Service!)
                LayoutBuilder(
                  builder: (context, c) {
                    final cols = c.maxWidth >= 860 ? 4 : 2;
                    final w = (c.maxWidth - (cols - 1) * 12) / cols;
                    return Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      children: [
                        SizedBox(
                          width: w,
                          child: KpiCard(
                            title: s.todayApprovedEarnings,
                            value: AppFormatters.inrFromPaise(
                                todaySum.approvedEarningsPaise),
                            subtitle:
                                '${AppFormatters.dateIst(opToday)} • ${s.pieceRateCleared}',
                            icon: Icons.check_circle_outline,
                            accent: AppColors.green,
                            onTap: () => context.go('/employee/earnings'),
                          ),
                        ),
                        SizedBox(
                          width: w,
                          child: KpiCard(
                            title: s.monthApprovedEarnings,
                            value: AppFormatters.inrFromPaise(
                                monthSum.approvedEarningsPaise),
                            subtitle:
                                '${monthSum.approvedCount} ${s.completedJobs}',
                            icon: Icons.calendar_month_outlined,
                            accent: AppColors.navy,
                            onTap: () => context.go('/employee/earnings'),
                          ),
                        ),
                        SizedBox(
                          width: w,
                          child: KpiCard(
                            title: s.pendingEarningsLabel,
                            value: AppFormatters.inrFromPaise(
                                monthSum.pendingEarningsPaise +
                                    monthSum.unpostedEstimatePaise),
                            subtitle: monthSum.unpostedEstimatePaise > 0
                                ? '${monthSum.pendingCount + monthSum.unpostedCount} ${s.awaitingApproval}'
                                : s.awaitingApproval,
                            icon: Icons.hourglass_top,
                            accent: AppColors.orange,
                            onTap: () => context.go('/employee/earnings'),
                          ),
                        ),
                        SizedBox(
                          width: w,
                          child: KpiCard(
                            title: s.correctionRequired,
                            value: AppFormatters.inrFromPaise(
                                monthSum.returnedEarningsPaise),
                            subtitle:
                                '${monthSum.returnedCount} ${s.returnedEntriesSub}',
                            icon: Icons.undo,
                            accent: monthSum.returnedCount > 0
                                ? AppColors.red
                                : AppColors.textSecondary,
                            onTap: () => context.go('/employee/history'),
                          ),
                        ),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 14),
                // Production Summary strip
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  decoration: BoxDecoration(
                    color: AppColors.card,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: Wrap(
                    spacing: 24,
                    runSpacing: 8,
                    children: [
                      _SummaryStat(
                        label: s.todayProduction,
                        value:
                            '${AppFormatters.quantity(todaySum.submittedOriginalQty)} Nos',
                      ),
                      _SummaryStat(
                        label: s.activeJobs,
                        value: '${activeJobs.length}',
                      ),
                      _SummaryStat(
                        label: s.pendingFpi,
                        value: '$pendingFpiCount',
                      ),
                      _SummaryStat(
                        label: s.completedJobs,
                        value: '$completedTodayCount',
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                // 4 Primary Actions (NO duplicate Logout button!)
                LayoutBuilder(
                  builder: (context, c) {
                    final cols = c.maxWidth >= 780 ? 4 : 2;
                    final w = (c.maxWidth - (cols - 1) * 12) / cols;
                    return Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      children: [
                        SizedBox(
                          width: w,
                          height: 60,
                          child: FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor: AppColors.blue,
                            ),
                            onPressed: () =>
                                context.go('/employee/start-production'),
                            icon: const Icon(Icons.play_arrow, size: 22),
                            label: Text(
                              s.startProduction,
                              textAlign: TextAlign.center,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                        SizedBox(
                          width: w,
                          height: 60,
                          child: FilledButton.icon(
                            onPressed: () =>
                                context.go('/employee/active-jobs'),
                            icon: const Icon(Icons.precision_manufacturing,
                                size: 20),
                            label: Text(
                              '${s.activeProduction} (${activeJobs.length})',
                              textAlign: TextAlign.center,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                        SizedBox(
                          width: w,
                          height: 60,
                          child: OutlinedButton.icon(
                            onPressed: () => context.go('/employee/history'),
                            icon: const Icon(Icons.history, size: 20),
                            label: Text(
                              s.productionHistory,
                              textAlign: TextAlign.center,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                        SizedBox(
                          width: w,
                          height: 60,
                          child: OutlinedButton.icon(
                            onPressed: () => context.go('/employee/earnings'),
                            icon: const Icon(Icons.currency_rupee, size: 20),
                            label: Text(
                              s.myEarnings,
                              textAlign: TextAlign.center,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
                // Immediately visible Returned Entries alert section
                if (returnedJobs.isNotEmpty) ...[
                  const SizedBox(height: 18),
                  for (final rj in returnedJobs) ...[
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: AppColors.redSoft,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                            color: AppColors.red.withValues(alpha: 0.4)),
                      ),
                      child: Wrap(
                        spacing: 12,
                        runSpacing: 10,
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${s.correctionRequired}: ${rj.machineNumber} • ${rj.partNumber} (${rj.displayBatchNumber})',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.red,
                                ),
                              ),
                              Text(
                                '${rj.returnReason ?? rj.remarks ?? ""} • ${rj.totalQty} Nos',
                                style: const TextStyle(
                                    fontSize: 12.5,
                                    color: AppColors.textPrimary),
                              ),
                            ],
                          ),
                          FilledButton.icon(
                            style: FilledButton.styleFrom(
                                backgroundColor: AppColors.red),
                            onPressed: () => showReturnedCorrectionDialog(
                              context: context,
                              ref: ref,
                              job: rj,
                            ),
                            icon: const Icon(Icons.edit_outlined, size: 18),
                            label: Text(s.correctAndResubmit),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                ],
                const SizedBox(height: 20),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        s.activeProduction,
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          color: AppColors.navy,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    TextButton(
                      onPressed: () => context.go('/employee/active-jobs'),
                      child: Text(s.viewAll),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (activeJobs.isEmpty)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Center(child: Text(s.noActiveJobs)),
                    ),
                  )
                else
                  LayoutBuilder(
                    builder: (context, c) {
                      final twoCols = c.maxWidth >= 820;
                      final cardWidth =
                          twoCols ? (c.maxWidth - 14) / 2 : c.maxWidth;
                      return Wrap(
                        spacing: 14,
                        runSpacing: 14,
                        children: activeJobs
                            .map(
                              (j) => SizedBox(
                                width: cardWidth,
                                child: ActiveJobCard(job: j),
                              ),
                            )
                            .toList(),
                      );
                    },
                  ),
                const SizedBox(height: 14),
                Builder(builder: (context) {
                  final timeoutSec = AppConfig.isDemo
                      ? 300
                      : ref
                          .read(liveBackendServiceProvider)
                          .employeeIdleTimeoutSeconds;
                  final mins = (timeoutSec / 60).round();
                  final idleMsg = switch (app.language) {
                    AppLanguage.hi =>
                      '$mins मिनट निष्क्रिय रहने पर स्वतः लॉगआउट। सक्रिय कार्य चलते रहेंगे।',
                    AppLanguage.mr =>
                      '$mins मिनिटे निष्क्रिय राहिल्यास आपोआप लॉगआउट. सुरू कामे चालू राहतील.',
                    AppLanguage.en =>
                      'Auto-logout after $mins min inactivity. Active jobs continue running.',
                  };
                  return InfoNoticeBar(
                    message: AppConfig.isDemo
                        ? '$idleMsg  •  ${s.demoBanner}'
                        : idleMsg,
                    color: AppColors.textSecondary,
                    backgroundColor: AppColors.card,
                    icon: Icons.timer_outlined,
                  );
                }),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SummaryStat extends StatelessWidget {
  const _SummaryStat({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '$label: ',
          style: const TextStyle(
            fontSize: 13,
            color: AppColors.textSecondary,
            fontWeight: FontWeight.w500,
          ),
        ),
        Text(
          value,
          style: const TextStyle(
            fontSize: 14,
            color: AppColors.navy,
            fontWeight: FontWeight.w800,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}

/// Active Production Jobs Screen (2 equal-width cards per row in landscape)
class ActiveProductionScreen extends ConsumerWidget {
  const ActiveProductionScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(demoAppProvider).strings;
    final jobs = ref
        .watch(employeeOwnJobsProvider)
        .where(
            (j) => j.status == JobStatus.active || j.status == JobStatus.onHold)
        .toList();

    return EmployeePortalScaffold(
      title: s.activeProduction,
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(18),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1180),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const ConnectionStatusBanner(),
                InfoNoticeBar(message: s.multiMachineHint),
                const SizedBox(height: 16),
                LayoutBuilder(
                  builder: (context, c) {
                    final twoCols = c.maxWidth >= 820;
                    final w = twoCols ? (c.maxWidth - 14) / 2 : c.maxWidth;
                    return Wrap(
                      spacing: 14,
                      runSpacing: 14,
                      children: jobs
                          .map((j) =>
                              SizedBox(width: w, child: ActiveJobCard(job: j)))
                          .toList(),
                    );
                  },
                ),
                const SizedBox(height: 16),
                Align(
                  alignment: Alignment.centerLeft,
                  child: SizedBox(
                    height: 54,
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                          backgroundColor: AppColors.blue),
                      onPressed: () =>
                          context.go('/employee/start-production'),
                      icon: const Icon(Icons.add),
                      label: Text(s.startProduction),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class ActiveJobCard extends ConsumerWidget {
  const ActiveJobCard({super.key, required this.job});
  final ProductionJob job;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(demoAppProvider).strings;
    final fpiBtnText = s.fpiActionLabel(job.fpiStatus.actionKey);
    final fpiIsAlert = job.fpiStatus == FpiStatus.notSubmitted ||
        job.fpiStatus == FpiStatus.qualityHold ||
        job.fpiStatus == FpiStatus.rejected;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: AppColors.navy,
                    borderRadius: BorderRadius.circular(7),
                  ),
                  child: Text(
                    job.machineNumber,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                      fontSize: 15,
                    ),
                  ),
                ),
                Text(
                  job.partNumber,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                StatusPill.fpi(job.fpiStatus, strings: s),
                if (job.isGroup)
                  StatusPill(
                    label: s.group,
                    color: AppColors.blue,
                    icon: Icons.groups_outlined,
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              '${job.partName} • ${job.operationName}',
              style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 5),
            Text(
              '${s.batch}: ${job.displayBatchNumber} • ${s.rate}: ${AppFormatters.inrFromPaise(job.ratePaiseSnapshot)} ${s.perNos} • ${s.started}: ${AppFormatters.timeIst(job.startedAt)}',
              style: const TextStyle(
                fontSize: 12,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 48,
                    child: OutlinedButton.icon(
                      style: fpiIsAlert
                          ? OutlinedButton.styleFrom(
                              foregroundColor: AppColors.red,
                              side: const BorderSide(color: AppColors.red),
                            )
                          : null,
                      onPressed: () => context.go('/employee/fpi/${job.id}'),
                      icon: const Icon(Icons.fact_check_outlined, size: 18),
                      label: Text(
                        fpiBtnText,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: SizedBox(
                    height: 48,
                    child: FilledButton.icon(
                      onPressed: () =>
                          context.go('/employee/complete/${job.id}'),
                      icon: const Icon(Icons.task_alt, size: 18),
                      label: Text(
                        s.completeProduction,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// NEW DEDICATED SCREEN: Employee Production History (personally scoped only!)
class EmployeeProductionHistoryScreen extends ConsumerStatefulWidget {
  const EmployeeProductionHistoryScreen({super.key});

  @override
  ConsumerState<EmployeeProductionHistoryScreen> createState() =>
      _EmployeeProductionHistoryScreenState();
}

class _EmployeeProductionHistoryScreenState
    extends ConsumerState<EmployeeProductionHistoryScreen> {
  String _periodFilter = 'All';
  String _statusFilter = 'All';
  String _search = '';

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(demoAppProvider).strings;
    final clock = ref.watch(businessClockProvider);
    final opToday = EarningsAggregationService.currentOperationalDate(clock);
    final opYesterday = opToday.subtract(const Duration(days: 1));
    final all = ref
        .watch(employeeOwnJobsProvider)
        .where((j) => j.totalQty > 0)
        .toList();

    final filtered = all.where((j) {
      if (_periodFilter == 'Today' && j.shiftDate != opToday) return false;
      if (_periodFilter == 'Yesterday' && j.shiftDate != opYesterday) {
        return false;
      }
      if (_periodFilter == 'Current Month' &&
          (j.shiftDate.year != opToday.year ||
              j.shiftDate.month != opToday.month)) {
        return false;
      }
      if (_statusFilter != 'All' && j.status.label != _statusFilter) {
        return false;
      }
      if (_search.isNotEmpty) {
        final q = _search.toLowerCase();
        if (!j.partNumber.toLowerCase().contains(q) &&
            !j.machineNumber.toLowerCase().contains(q) &&
            !j.displayBatchNumber.toLowerCase().contains(q)) {
          return false;
        }
      }
      return true;
    }).toList();

    return EmployeePortalScaffold(
      title: s.productionHistory,
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(18),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1180),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const ConnectionStatusBanner(),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Wrap(
                      spacing: 12,
                      runSpacing: 10,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        SizedBox(
                          width: 240,
                          child: TextField(
                            decoration: InputDecoration(
                              prefixIcon: const Icon(Icons.search),
                              hintText: '${s.machine} / ${s.batch} / Part...',
                            ),
                            onChanged: (v) => setState(() => _search = v),
                          ),
                        ),
                        SizedBox(
                          width: 180,
                          child: DropdownButtonFormField<String>(
                            initialValue: _periodFilter,
                            decoration:
                                const InputDecoration(labelText: 'Period'),
                            items: const [
                              'All',
                              'Today',
                              'Yesterday',
                              'Current Month',
                            ]
                                .map((e) =>
                                    DropdownMenuItem(value: e, child: Text(e)))
                                .toList(),
                            onChanged: (v) {
                              if (v != null) setState(() => _periodFilter = v);
                            },
                          ),
                        ),
                        SizedBox(
                          width: 210,
                          child: DropdownButtonFormField<String>(
                            initialValue: _statusFilter,
                            decoration:
                                InputDecoration(labelText: s.status),
                            items: [
                              'All',
                              ...JobStatus.values.map((st) => st.label),
                            ]
                                .map((e) =>
                                    DropdownMenuItem(value: e, child: Text(e)))
                                .toList(),
                            onChanged: (v) {
                              if (v != null) setState(() => _statusFilter = v);
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                if (filtered.isEmpty)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(28),
                      child: Center(child: Text(s.emptyHistory)),
                    ),
                  )
                else
                  for (final job in filtered) ...[
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Wrap(
                          spacing: 12,
                          runSpacing: 10,
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Column(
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
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    StatusPill.job(job.status, strings: s),
                                    StatusPill(
                                      label: job.displayBatchNumber,
                                      color: AppColors.navy,
                                      backgroundColor: AppColors.background,
                                      icon: Icons.layers_outlined,
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 5),
                                Text(
                                  '${AppFormatters.dateIst(job.shiftDate)} • ${job.shiftType == ShiftType.day ? s.shiftDay : s.shiftNight} • ${job.operationName}',
                                  style: const TextStyle(
                                      fontSize: 12.5,
                                      color: AppColors.textSecondary),
                                ),
                                Text(
                                  'Original: ${job.totalQty} Nos • Rejected: ${job.rejectedQty} • Rework: ${job.reworkQty} • Accepted: ${job.acceptedQty}',
                                  style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600),
                                ),
                              ],
                            ),
                            if (job.status == JobStatus.returned)
                              FilledButton.icon(
                                style: FilledButton.styleFrom(
                                    backgroundColor: AppColors.red),
                                onPressed: () => showReturnedCorrectionDialog(
                                  context: context,
                                  ref: ref,
                                  job: job,
                                ),
                                icon:
                                    const Icon(Icons.edit_outlined, size: 18),
                                label: Text(s.correctAndResubmit),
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
        ),
      ),
    );
  }
}

/// EMPLOYEE PERSONAL EARNINGS SCREEN (strictly separated states!)
class EmployeeEarningsScreen extends ConsumerWidget {
  const EmployeeEarningsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final app = ref.watch(demoAppProvider);
    final clock = ref.watch(businessClockProvider);
    final s = app.strings;
    final emp = app.activeEmployee ?? app.employees.first;
    final myJobs = ref
        .watch(employeeOwnJobsProvider)
        .where((j) => j.totalQty > 0 || j.status != JobStatus.active)
        .toList();
    final opToday = EarningsAggregationService.currentOperationalDate(clock);

    final todaySum = EarningsAggregationService.today(
      jobs: myJobs,
      operationalToday: opToday,
      employeeId: emp.id,
    );
    final monthSum = EarningsAggregationService.currentMonth(
      jobs: myJobs,
      operationalToday: opToday,
      employeeId: emp.id,
    );

    return EmployeePortalScaffold(
      title: s.myEarnings,
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(18),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1120),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const ConnectionStatusBanner(),
                InfoNoticeBar(
                  message: s.myEarningsNotice,
                  color: AppColors.navy,
                  backgroundColor: AppColors.card,
                ),
                const SizedBox(height: 14),
                LayoutBuilder(
                  builder: (context, c) {
                    final cols = c.maxWidth >= 820 ? 4 : 2;
                    final w = (c.maxWidth - (cols - 1) * 12) / cols;
                    return Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      children: [
                        SizedBox(
                          width: w,
                          child: KpiCard(
                            title: s.todayApprovedEarnings,
                            value: AppFormatters.inrFromPaise(
                                todaySum.approvedEarningsPaise),
                            subtitle: AppFormatters.dateIst(opToday),
                            icon: Icons.today_outlined,
                            accent: AppColors.green,
                          ),
                        ),
                        SizedBox(
                          width: w,
                          child: KpiCard(
                            title: s.monthApprovedEarnings,
                            value: AppFormatters.inrFromPaise(
                                monthSum.approvedEarningsPaise),
                            subtitle: s.pieceRateCleared,
                            icon: Icons.verified_outlined,
                            accent: AppColors.navy,
                          ),
                        ),
                        SizedBox(
                          width: w,
                          child: KpiCard(
                            title: s.pendingEarningsLabel,
                            value: AppFormatters.inrFromPaise(
                                monthSum.pendingEarningsPaise +
                                    monthSum.unpostedEstimatePaise),
                            subtitle: monthSum.unpostedEstimatePaise > 0
                                ? '${monthSum.pendingCount + monthSum.unpostedCount} ${s.awaitingApproval}'
                                : s.awaitingApproval,
                            icon: Icons.hourglass_top,
                            accent: AppColors.orange,
                          ),
                        ),
                        SizedBox(
                          width: w,
                          child: KpiCard(
                            title: s.correctionRequired,
                            value: AppFormatters.inrFromPaise(
                                monthSum.returnedEarningsPaise),
                            subtitle:
                                '${monthSum.returnedCount} ${s.returnedEntriesSub}',
                            icon: Icons.undo,
                            accent: AppColors.red,
                          ),
                        ),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 18),
                for (final job in myJobs) ...[
                  Builder(builder: (context) {
                    final myShare = EarningsAggregationService.sharePaiseForJob(
                      job,
                      employeeId: emp.id,
                    );
                    final member = job.groupMembers
                        .where((m) => m.employeeId == emp.id)
                        .firstOrNull;
                    return Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 6,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    children: [
                                      Text(
                                        '${job.machineNumber} • ${job.partNumber}',
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w700,
                                          fontSize: 15,
                                        ),
                                      ),
                                      StatusPill.fpi(job.fpiStatus, strings: s),
                                      StatusPill(
                                        label: job.earningsState.label,
                                        color: switch (job.earningsState) {
                                          EarningsState.approved ||
                                          EarningsState.adjusted ||
                                          EarningsState.periodLocked =>
                                            AppColors.green,
                                          EarningsState.qualityHold ||
                                          EarningsState.returnedForCorrection =>
                                            AppColors.red,
                                          EarningsState.unpostedSubmission =>
                                            AppColors.textSecondary,
                                          _ => const Color(0xFFB45309),
                                        },
                                        backgroundColor: switch (job.earningsState) {
                                          EarningsState.approved ||
                                          EarningsState.adjusted ||
                                          EarningsState.periodLocked =>
                                            AppColors.greenSoft,
                                          EarningsState.qualityHold ||
                                          EarningsState.returnedForCorrection =>
                                            AppColors.redSoft,
                                          EarningsState.unpostedSubmission =>
                                            AppColors.background,
                                          _ => AppColors.orangeSoft,
                                        },
                                        icon: switch (job.earningsState) {
                                          EarningsState.approved ||
                                          EarningsState.adjusted ||
                                          EarningsState.periodLocked =>
                                            Icons.check_circle_outline,
                                          EarningsState.qualityHold =>
                                            Icons.pause_circle_outline,
                                          EarningsState.returnedForCorrection =>
                                            Icons.undo,
                                          EarningsState.unpostedSubmission =>
                                            Icons.info_outline,
                                          _ => Icons.hourglass_top,
                                        },
                                      ),
                                      if (job.isGroup && member != null)
                                        StatusPill(
                                          label:
                                              '${s.group} ${AppFormatters.percentageFromBps(member.percentageBps)}',
                                          color: AppColors.blue,
                                          icon: Icons.groups_outlined,
                                        ),
                                    ],
                                  ),
                                  const SizedBox(height: 5),
                                  Text(
                                    '${AppFormatters.dateIst(job.shiftDate)} • ${job.displayBatchNumber} • Qty: ${job.totalQty} (Rej ${job.rejectedQty}, Rework ${job.reworkQty} @ ₹0) × ${AppFormatters.inrFromPaise(job.ratePaiseSnapshot)}',
                                    style: const TextStyle(
                                      fontSize: 12.5,
                                      color: AppColors.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 12),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(
                                  AppFormatters.inrFromPaise(myShare),
                                  style: const TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w800,
                                    color: AppColors.navy,
                                    fontFeatures: [
                                      FontFeature.tabularFigures()
                                    ],
                                  ),
                                ),
                                Text(
                                  job.earningsState.label,
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    );
                  }),
                  const SizedBox(height: 10),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
