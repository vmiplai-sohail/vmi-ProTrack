/// Stage 3.2D — Comprehensive Production Management Dashboard.
///
/// Serves Plant Head, Operational Head, and Production Supervisor cleanly:
///  - 9 clickable KPI cards that switch tabs & filter records
///  - 6 tabs: Live | Pending Approval | Completed | Quality Hold | Returned | History
///  - Search + machine/employee/shift filters + Clear All
///  - Detail modal with AsyncActionButton Approve / Return for Correction
///  - STRICT ZERO financial leakage when [showFinancialEstimate] is false!
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/config/app_config.dart';
import '../../core/security/rbac.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/async_action_button.dart';
import '../../core/widgets/industrial_widgets.dart';
import '../../data/demo/demo_state.dart';
import '../../data/live/live_sync_service.dart';
import '../../domain/entities/entities.dart';
import '../masters/master_data_service.dart';
import 'management_shell.dart';

class ProductionManagementDashboard extends ConsumerStatefulWidget {
  const ProductionManagementDashboard({
    super.key,
    required this.activeRoute,
    required this.title,
    required this.showFinancialEstimate,
    this.initialTab = 0,
  });

  final String activeRoute;
  final String title;
  final bool showFinancialEstimate;
  final int initialTab;

  @override
  ConsumerState<ProductionManagementDashboard> createState() =>
      _ProductionManagementDashboardState();
}

class _ProductionManagementDashboardState
    extends ConsumerState<ProductionManagementDashboard>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs;
  final _searchCtrl = TextEditingController();
  String? _machineFilter;
  String? _employeeFilter;
  String? _shiftFilter;
  bool _showFilters = false;

  static const _tabLabels = [
    'Live',
    'Pending Approval',
    'Completed',
    'Quality Hold',
    'Returned',
    'History',
  ];

  @override
  void initState() {
    super.initState();
    _tabs = TabController(
      length: _tabLabels.length,
      vsync: this,
      initialIndex: widget.initialTab.clamp(0, _tabLabels.length - 1),
    );
    _tabs.addListener(() {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tabs.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  void _clearFilters() {
    setState(() {
      _searchCtrl.clear();
      _machineFilter = null;
      _employeeFilter = null;
      _shiftFilter = null;
    });
  }

  bool _matchesCommon(ProductionJob j) {
    final q = _searchCtrl.text.trim().toLowerCase();
    if (q.isNotEmpty) {
      final hit = j.jobCode.toLowerCase().contains(q) ||
          j.displayBatchNumber.toLowerCase().contains(q) ||
          j.partNumber.toLowerCase().contains(q) ||
          j.partName.toLowerCase().contains(q) ||
          j.machineNumber.toLowerCase().contains(q) ||
          j.employeeName.toLowerCase().contains(q) ||
          j.operationName.toLowerCase().contains(q);
      if (!hit) return false;
    }
    if (_machineFilter != null && j.machineNumber != _machineFilter) {
      return false;
    }
    if (_employeeFilter != null && j.employeeName != _employeeFilter) {
      return false;
    }
    if (_shiftFilter != null && j.shiftType.label != _shiftFilter) {
      return false;
    }
    return true;
  }

  List<ProductionJob> _jobsForTab(List<ProductionJob> all, int tabIndex) {
    return all.where((j) {
      if (!_matchesCommon(j)) return false;
      return switch (tabIndex) {
        0 => j.status == JobStatus.active,
        1 => j.status == JobStatus.submitted ||
            j.earningsState == EarningsState.pendingProductionApproval ||
            j.earningsState == EarningsState.pendingBothApprovals,
        2 => j.status == JobStatus.approved &&
            j.earningsState != EarningsState.pendingProductionApproval &&
            j.earningsState != EarningsState.pendingBothApprovals,
        3 => j.fpiStatus == FpiStatus.qualityHold ||
            j.status == JobStatus.onHold,
        4 => j.status == JobStatus.returned,
        _ => true,
      };
    }).toList();
  }

  Future<void> _openJobDetail(
    BuildContext context,
    ProductionJob job,
    bool canApprove,
  ) async {
    final showFin = widget.showFinancialEstimate;
    final reasonCtrl = TextEditingController();
    final verifiedQtyCtrl = TextEditingController(text: '${job.totalQty}');
    final rejQtyCtrl = TextEditingController(text: '${job.rejectedQty}');
    final rwQtyCtrl = TextEditingController(text: '${job.reworkQty}');
    final rejReasonCtrl = TextEditingController();
    final isHold = job.fpiStatus == FpiStatus.qualityHold ||
        job.status == JobStatus.onHold;
    final isPending = job.status == JobStatus.submitted;

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            Expanded(
              child: Text(
                '${job.machineNumber} • ${job.partNumber}',
                style: const TextStyle(
                    fontWeight: FontWeight.w800, color: AppColors.navy),
              ),
            ),
            StatusPill.job(job.status),
          ],
        ),
        content: SizedBox(
          width: 520,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    StatusPill.fpi(job.fpiStatus),
                    Chip(
                      visualDensity: VisualDensity.compact,
                      label: Text('Batch: ${job.displayBatchNumber}',
                          style: const TextStyle(fontSize: 11.5)),
                    ),
                    Chip(
                      visualDensity: VisualDensity.compact,
                      label: Text(job.isGroup ? 'Group Job' : 'Individual Job',
                          style: const TextStyle(fontSize: 11.5)),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                _detailRow('Job Code', job.jobCode),
                _detailRow('Part', '${job.partNumber} — ${job.partName}'),
                _detailRow('Customer', job.customerName),
                _detailRow('Operation', job.operationName),
                _detailRow('Operator', '${job.employeeName} (${job.employeeCode})'),
                _detailRow('Shift', '${job.shiftType.label} • ${AppFormatters.dateIst(job.shiftDate)}'),
                _detailRow('Started', AppFormatters.dateTimeIst(job.startedAt)),
                const Divider(height: 20),
                Row(
                  children: [
                    _qtyMini('Total', job.totalQty, AppColors.navy),
                    _qtyMini('Accepted', job.acceptedQty, AppColors.green),
                    _qtyMini('Rejected', job.rejectedQty, AppColors.red),
                    _qtyMini('Rework', job.reworkQty, AppColors.orange),
                  ],
                ),
                if (showFin) ...[
                  const Divider(height: 20),
                  _detailRow(
                    'Piece Rate',
                    '${AppFormatters.inrFromPaise(job.ratePaiseSnapshot)} / Nos',
                  ),
                  _detailRow(
                    'Gross Earnings',
                    AppFormatters.inrFromPaise(job.grossEarningsPaise),
                    boldValue: true,
                    valueColor: AppColors.green,
                  ),
                ],
                if (job.remarks != null && job.remarks!.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  InfoNoticeBar(
                    message: 'Remarks: ${job.remarks}',
                    color: AppColors.navy,
                    backgroundColor: AppColors.background,
                  ),
                ],
                if (isHold) ...[
                  const SizedBox(height: 10),
                  const InfoNoticeBar(
                    message:
                        'Quality Hold active. Quality Supervisor must clear inspection before quantity approval.',
                    color: AppColors.red,
                    backgroundColor: AppColors.redSoft,
                    icon: Icons.gpp_maybe_outlined,
                  ),
                ],
                if (canApprove && isPending && !isHold) ...[
                  const SizedBox(height: 14),
                  const Text(
                    'Supervisor Quantity Verification (Employee-entered qty preserved read-only)',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: AppColors.navy,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: verifiedQtyCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Verified Qty *',
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: rejQtyCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Rejection Qty',
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: rwQtyCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Rework Qty',
                            isDense: true,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: rejReasonCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Rejection Reason (required if Rejection > 0)',
                      hintText: 'e.g. Dimension variation',
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: reasonCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Correction Remarks / Reason',
                      hintText: 'Required if verified qty differs or when returning',
                      isDense: true,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Close'),
          ),
          if ((job.status == JobStatus.active) &&
              (ref.read(demoAppProvider).session?.role == UserRole.plantHead ||
                  ref.read(demoAppProvider).session?.role == UserRole.productionSupervisor) &&
              !isHold)
            OutlinedButton.icon(
              icon: const Icon(Icons.emergency_outlined, size: 17, color: AppColors.red),
              label: const Text('Emergency Release', style: TextStyle(color: AppColors.red)),
              onPressed: () async {
                final relReasonCtrl = TextEditingController();
                final qtyCtrl = TextEditingController();
                var relAction = 'cancel';
                final confirmed = await showDialog<bool>(
                  context: ctx,
                  builder: (dctx) => StatefulBuilder(
                    builder: (dctx, setD) => AlertDialog(
                      title: Text('Emergency Machine Release — ${job.machineNumber}'),
                      content: SizedBox(
                        width: 400,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text('Job: ${job.jobCode} • ${job.employeeName} • ${job.partNumber}',
                                style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                            const SizedBox(height: 10),
                            DropdownButtonFormField<String>(
                              initialValue: relAction,
                              decoration: const InputDecoration(labelText: 'Action', isDense: true),
                              items: const [
                                DropdownMenuItem(value: 'cancel', child: Text('Cancel mistakenly started job')),
                                DropdownMenuItem(value: 'close', child: Text('Close with actual qty (needs approval)')),
                              ],
                              onChanged: (v) => setD(() => relAction = v ?? 'cancel'),
                            ),
                            if (relAction == 'close') ...[
                              const SizedBox(height: 10),
                              TextField(
                                controller: qtyCtrl,
                                keyboardType: TextInputType.number,
                                decoration: const InputDecoration(labelText: 'Actual Completed Qty (Nos)', isDense: true),
                              ),
                            ],
                            const SizedBox(height: 10),
                            TextField(
                              controller: relReasonCtrl,
                              maxLines: 2,
                              decoration: const InputDecoration(labelText: 'Mandatory Reason (min 5 chars) *', isDense: true),
                            ),
                          ],
                        ),
                      ),
                      actions: [
                        TextButton(onPressed: () => Navigator.pop(dctx, false), child: const Text('Cancel')),
                        FilledButton(
                          style: FilledButton.styleFrom(backgroundColor: AppColors.red),
                          onPressed: () => Navigator.pop(dctx, true),
                          child: const Text('Release Machine'),
                        ),
                      ],
                    ),
                  ),
                );
                final reason = relReasonCtrl.text.trim();
                final qty = int.tryParse(qtyCtrl.text.trim());
                relReasonCtrl.dispose();
                qtyCtrl.dispose();
                if (confirmed != true || !ctx.mounted) return;
                if (reason.length < 5) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Please enter a reason (min 5 characters).'), backgroundColor: AppColors.red),
                  );
                  return;
                }
                final err = await ref.read(stage3MasterProvider.notifier).emergencyReleaseMachine(
                      machineId: job.machineId,
                      action: relAction,
                      reason: reason,
                      actualQty: relAction == 'close' ? qty : null,
                    );
                if (err == null && !AppConfig.isDemo) {
                  await ref.read(demoAppProvider.notifier).refreshLive();
                }
                if (!context.mounted) return;
                if (err == null && ctx.mounted) Navigator.of(ctx).pop();
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(err ?? 'Machine ${job.machineNumber} released cleanly.'),
                    backgroundColor: err != null ? AppColors.red : AppColors.green,
                  ),
                );
              },
            ),
          if (canApprove && isPending && !isHold) ...[
            AsyncActionButton(
              outlined: true,
              label: 'Return',
              loadingLabel: 'Returning...',
              foregroundColor: AppColors.red,
              onPressed: () async {
                final r = reasonCtrl.text.trim();
                if (r.isEmpty) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Please enter a correction reason first.'),
                    ),
                  );
                  return false;
                }
                final notifier = ref.read(demoAppProvider.notifier);
                String? err;
                if (!AppConfig.isDemo) {
                  err = await notifier.returnProductionJobLive(job.id, r);
                } else {
                  notifier.returnProductionJob(job, r);
                }
                if (!context.mounted) return false;
                if (err != null) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(friendlyErrorMessage(err))),
                  );
                  return false;
                }
                Navigator.of(ctx).pop();
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('${job.jobCode} returned for correction.')),
                );
                return true;
              },
            ),
            AsyncActionButton(
              backgroundColor: AppColors.green,
              label: 'Approve Production',
              loadingLabel: 'Approving...',
              onPressed: () async {
                final vQty = int.tryParse(verifiedQtyCtrl.text.trim()) ?? -1;
                final rQty = int.tryParse(rejQtyCtrl.text.trim()) ?? 0;
                final rwQty = int.tryParse(rwQtyCtrl.text.trim()) ?? 0;
                final rejReason = rejReasonCtrl.text.trim();
                final remarks = reasonCtrl.text.trim();
                if (vQty <= 0 || rQty < 0 || rwQty < 0 || (rQty + rwQty) > vQty) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Invalid quantities. Rejection + Rework cannot exceed Verified Qty.'),
                      backgroundColor: AppColors.red,
                    ),
                  );
                  return false;
                }
                if (vQty != job.totalQty && remarks.isEmpty) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Correction remarks are mandatory when verified qty differs.'),
                      backgroundColor: AppColors.red,
                    ),
                  );
                  return false;
                }
                if (rQty > 0 && rejReason.isEmpty) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Rejection reason is mandatory when Rejection Qty > 0.'),
                      backgroundColor: AppColors.red,
                    ),
                  );
                  return false;
                }
                final notifier = ref.read(demoAppProvider.notifier);
                String? err;
                if (!AppConfig.isDemo) {
                  final live = ref.read(liveBackendServiceProvider);
                  final subId = live.submissionIdByJobId[job.id];
                  if (subId != null && subId.isNotEmpty) {
                    final out = await live.verifyAndDecideProduction(
                      submissionId: subId,
                      verifiedQty: vQty,
                      rejectedQty: rQty,
                      reworkQty: rwQty,
                      rejectionReason: rejReason,
                      remarks: remarks,
                      decision: 'approved',
                    );
                    err = out.error;
                    if (err == null) await notifier.refreshLive();
                  } else {
                    err = await notifier.approveProductionJobLive(job.id);
                  }
                } else {
                  notifier.approveProductionJob(job);
                }
                if (!context.mounted) return false;
                if (err != null) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(friendlyErrorMessage(err))),
                  );
                  return false;
                }
                Navigator.of(ctx).pop();
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text('${job.jobCode} verified ($vQty Nos) & processed.'),
                    backgroundColor: AppColors.green,
                  ),
                );
                return true;
              },
            ),
          ],
        ],
      ),
    );
    reasonCtrl.dispose();
    verifiedQtyCtrl.dispose();
    rejQtyCtrl.dispose();
    rwQtyCtrl.dispose();
    rejReasonCtrl.dispose();
  }

  Widget _detailRow(String label, String value,
      {bool boldValue = false, Color? valueColor}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 110,
            child: Text(label,
                style: const TextStyle(
                    fontSize: 12.5, color: AppColors.textSecondary)),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(
                fontSize: 13,
                fontWeight: boldValue ? FontWeight.w800 : FontWeight.w600,
                color: valueColor ?? AppColors.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _qtyMini(String label, int val, Color color) => Expanded(
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 3),
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Column(
            children: [
              Text(
                AppFormatters.quantity(val),
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: color,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              Text(label,
                  style: const TextStyle(
                      fontSize: 11, color: AppColors.textSecondary)),
            ],
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(demoAppProvider.select((s) => s.session));
    final scopedJobs = ref.watch(scopedJobsProvider);
    final canApprove =
        PermissionService.has(session, AppPermission.approveProductionQuantity);
    final showFin = widget.showFinancialEstimate &&
        PermissionService.canViewCompanyFinancials(session);

    final activeJobs = scopedJobs.where((j) => j.status == JobStatus.active).length;
    final activeMachines = scopedJobs
        .where((j) => j.status == JobStatus.active)
        .map((j) => j.machineId)
        .toSet()
        .length;
    final totalQty = scopedJobs.fold<int>(0, (a, b) => a + b.totalQty);
    final accQty = scopedJobs.fold<int>(0, (a, b) => a + b.acceptedQty);
    final rejQty = scopedJobs.fold<int>(0, (a, b) => a + b.rejectedQty);
    final rwQty = scopedJobs.fold<int>(0, (a, b) => a + b.reworkQty);
    final pendingCount =
        scopedJobs.where((j) => j.status == JobStatus.submitted).length;
    final holdCount = scopedJobs
        .where((j) =>
            j.fpiStatus == FpiStatus.qualityHold ||
            j.status == JobStatus.onHold)
        .length;
    final returnedCount =
        scopedJobs.where((j) => j.status == JobStatus.returned).length;

    final machines = scopedJobs.map((j) => j.machineNumber).toSet().toList()..sort();
    final employees = scopedJobs.map((j) => j.employeeName).toSet().toList()..sort();
    final filtered = _jobsForTab(scopedJobs, _tabs.index);

    return ManagementScaffold(
      pageTitle: widget.title,
      activeRoute: widget.activeRoute,
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // 9 Clickable KPI Cards
                LayoutBuilder(
                  builder: (context, c) {
                    final cols = c.maxWidth >= 1150
                        ? 5
                        : c.maxWidth >= 780
                            ? 3
                            : 2;
                    final w = (c.maxWidth - (cols - 1) * 10) / cols;
                    Widget tile(String t, String v, IconData icon, Color accent,
                            int tab) =>
                        SizedBox(
                          width: w,
                          child: InkWell(
                            borderRadius: BorderRadius.circular(10),
                            onTap: () => _tabs.animateTo(tab),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 10),
                              decoration: BoxDecoration(
                                color: AppColors.card,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: _tabs.index == tab
                                      ? accent
                                      : AppColors.border,
                                  width: _tabs.index == tab ? 1.6 : 1,
                                ),
                              ),
                              child: Row(
                                children: [
                                  Icon(icon, size: 19, color: accent),
                                  const SizedBox(width: 9),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(t,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                                fontSize: 11,
                                                color: AppColors.textSecondary,
                                                fontWeight: FontWeight.w600)),
                                        Text(v,
                                            style: TextStyle(
                                              fontSize: 17,
                                              fontWeight: FontWeight.w800,
                                              color: accent,
                                              fontFeatures: const [
                                                FontFeature.tabularFigures()
                                              ],
                                            )),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                    return Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        tile('Active Jobs', '$activeJobs',
                            Icons.play_circle_outline, AppColors.blue, 0),
                        tile('Active Machines', '$activeMachines',
                            Icons.precision_manufacturing_outlined, AppColors.navy, 0),
                        tile('Total Production', AppFormatters.quantity(totalQty),
                            Icons.inventory_2_outlined, AppColors.navy, 5),
                        tile('Accepted Qty', AppFormatters.quantity(accQty),
                            Icons.check_circle_outline, AppColors.green, 2),
                        tile('Rejected Qty', AppFormatters.quantity(rejQty),
                            Icons.cancel_outlined, AppColors.red, 5),
                        tile('Rework Qty', AppFormatters.quantity(rwQty),
                            Icons.build_circle_outlined, AppColors.orange, 5),
                        tile('Pending Approval', '$pendingCount',
                            Icons.pending_actions, const Color(0xFFB45309), 1),
                        tile('Quality Hold', '$holdCount',
                            Icons.pause_circle_outline, AppColors.red, 3),
                        tile('Returned', '$returnedCount',
                            Icons.undo, AppColors.red, 4),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 12),
                // Search & Filter Bar
                Row(
                  children: [
                    Expanded(
                      child: SizedBox(
                        height: 42,
                        child: TextField(
                          controller: _searchCtrl,
                          onChanged: (_) => setState(() {}),
                          decoration: InputDecoration(
                            isDense: true,
                            hintText:
                                'Search part, batch, machine, employee, job code...',
                            prefixIcon: const Icon(Icons.search, size: 19),
                            suffixIcon: _searchCtrl.text.isNotEmpty
                                ? IconButton(
                                    icon: const Icon(Icons.close, size: 17),
                                    onPressed: () {
                                      _searchCtrl.clear();
                                      setState(() {});
                                    },
                                  )
                                : null,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      onPressed: () =>
                          setState(() => _showFilters = !_showFilters),
                      icon: const Icon(Icons.filter_list, size: 18),
                      label: Text(_showFilters ? 'Hide Filters' : 'More Filters'),
                    ),
                    const SizedBox(width: 6),
                    TextButton(
                      onPressed: _clearFilters,
                      child: const Text('Clear All'),
                    ),
                  ],
                ),
                if (_showFilters) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    children: [
                      SizedBox(
                        width: 180,
                        child: DropdownButtonFormField<String?>(
                          initialValue: _machineFilter,
                          isDense: true,
                          decoration: const InputDecoration(
                              labelText: 'Machine', isDense: true),
                          items: [
                            const DropdownMenuItem(
                                value: null, child: Text('All Machines')),
                            ...machines.map((m) =>
                                DropdownMenuItem(value: m, child: Text(m))),
                          ],
                          onChanged: (v) => setState(() => _machineFilter = v),
                        ),
                      ),
                      SizedBox(
                        width: 200,
                        child: DropdownButtonFormField<String?>(
                          initialValue: _employeeFilter,
                          isDense: true,
                          decoration: const InputDecoration(
                              labelText: 'Employee', isDense: true),
                          items: [
                            const DropdownMenuItem(
                                value: null, child: Text('All Employees')),
                            ...employees.map((e) =>
                                DropdownMenuItem(value: e, child: Text(e))),
                          ],
                          onChanged: (v) => setState(() => _employeeFilter = v),
                        ),
                      ),
                      SizedBox(
                        width: 160,
                        child: DropdownButtonFormField<String?>(
                          initialValue: _shiftFilter,
                          isDense: true,
                          decoration: const InputDecoration(
                              labelText: 'Shift', isDense: true),
                          items: const [
                            DropdownMenuItem(
                                value: null, child: Text('All Shifts')),
                            DropdownMenuItem(
                                value: 'Day Shift', child: Text('Day Shift')),
                            DropdownMenuItem(
                                value: 'Night Shift',
                                child: Text('Night Shift')),
                          ],
                          onChanged: (v) => setState(() => _shiftFilter = v),
                        ),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 8),
                Container(
                  decoration: BoxDecoration(
                    color: AppColors.card,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: TabBar(
                    controller: _tabs,
                    isScrollable: true,
                    tabAlignment: TabAlignment.start,
                    tabs: [
                      for (var i = 0; i < _tabLabels.length; i++)
                        Tab(
                          text:
                              '${_tabLabels[i]} (${_jobsForTab(scopedJobs, i).length})',
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          // Table Area
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 16),
              child: Card(
                clipBehavior: Clip.antiAlias,
                child: filtered.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(28),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.inbox_outlined,
                                  size: 40, color: AppColors.textMuted),
                              const SizedBox(height: 8),
                              Text(
                                'No records in ${_tabLabels[_tabs.index]}',
                                style: const TextStyle(
                                    fontWeight: FontWeight.w700, fontSize: 15),
                              ),
                              const SizedBox(height: 4),
                              const Text(
                                'Adjust filters or switch tabs to view other jobs.',
                                style: TextStyle(
                                    color: AppColors.textSecondary,
                                    fontSize: 12.5),
                              ),
                            ],
                          ),
                        ),
                      )
                    : SingleChildScrollView(
                        scrollDirection: Axis.vertical,
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: DataTable(
                            headingRowColor:
                                WidgetStateProperty.all(AppColors.background),
                            columnSpacing: 18,
                            columns: [
                              const DataColumn(label: Text('Job / Batch')),
                              const DataColumn(label: Text('Machine')),
                              const DataColumn(label: Text('Part')),
                              const DataColumn(label: Text('Operation')),
                              const DataColumn(label: Text('Operator')),
                              const DataColumn(
                                  label: Text('Total'), numeric: true),
                              const DataColumn(
                                  label: Text('Acc / Rej / RW'), numeric: true),
                              const DataColumn(label: Text('FPI')),
                              const DataColumn(label: Text('Status')),
                              if (showFin)
                                const DataColumn(
                                    label: Text('Earnings'), numeric: true),
                              const DataColumn(label: Text('Action')),
                            ],
                            rows: filtered.map((j) {
                              return DataRow(
                                cells: [
                                  DataCell(Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Text(j.jobCode,
                                          style: const TextStyle(
                                              fontWeight: FontWeight.w700,
                                              fontSize: 12.5)),
                                      Text(j.displayBatchNumber,
                                          style: const TextStyle(
                                              fontSize: 11,
                                              color: AppColors.textSecondary)),
                                    ],
                                  )),
                                  DataCell(Text(j.machineNumber,
                                      style: const TextStyle(
                                          fontWeight: FontWeight.w700))),
                                  DataCell(Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Text(j.partNumber,
                                          style: const TextStyle(
                                              fontWeight: FontWeight.w700,
                                              fontSize: 12.5)),
                                      Text(j.partName,
                                          style: const TextStyle(
                                              fontSize: 11,
                                              color: AppColors.textSecondary)),
                                    ],
                                  )),
                                  DataCell(Text(j.operationName)),
                                  DataCell(Text(
                                      '${j.employeeName} (${j.employeeCode})')),
                                  DataCell(Text('${j.totalQty}',
                                      style: const TextStyle(
                                          fontWeight: FontWeight.w700))),
                                  DataCell(Text(
                                      '${j.acceptedQty} / ${j.rejectedQty} / ${j.reworkQty}')),
                                  DataCell(StatusPill.fpi(j.fpiStatus)),
                                  DataCell(StatusPill.job(j.status)),
                                  if (showFin)
                                    DataCell(Text(
                                      AppFormatters.inrFromPaise(
                                          j.grossEarningsPaise),
                                      style: const TextStyle(
                                          fontWeight: FontWeight.w700,
                                          color: AppColors.green),
                                    )),
                                  DataCell(
                                    TextButton(
                                      onPressed: () =>
                                          _openJobDetail(context, j, canApprove),
                                      child: Text(canApprove &&
                                              j.status == JobStatus.submitted
                                          ? 'Review'
                                          : 'Details'),
                                    ),
                                  ),
                                ],
                              );
                            }).toList(),
                          ),
                        ),
                      ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
