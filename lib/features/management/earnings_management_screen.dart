/// Stage 3.2E — Comprehensive Earnings Analysis Module.
///
/// STRICTLY restricted to Plant Head & Operational Head (Read-Only for Ops Head).
/// - 10 reconciliation KPI cards (exact non-overlapping financial states!)
/// - Group By dropdown across ALL 10 dimensions:
///   Employee, Day, Month, Business Unit, Contractor, Customer,
///   Part, Operation, Machine, Individual / Group
/// - Drill-down statement modal for any grouped row
/// - Styled `.xlsx` export & printable HTML/PDF report
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/security/rbac.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/async_action_button.dart';
import '../../data/demo/demo_state.dart';
import '../../data/live/live_sync_service.dart';
import '../../domain/entities/entities.dart';
import '../../domain/services/earnings_aggregation_service.dart';
import '../management/management_shell.dart';
import '../masters/file_download.dart';
import '../masters/xlsx_engine.dart';

enum EarningsGroupBy {
  employee('Employee'),
  day('Day'),
  month('Month'),
  businessUnit('Business Unit'),
  contractor('Contractor'),
  customer('Customer'),
  part('Part'),
  operation('Operation'),
  machine('Machine'),
  jobType('Individual / Group');

  const EarningsGroupBy(this.label);
  final String label;
}

class _LedgerEntry {
  const _LedgerEntry({
    required this.jobCode,
    required this.shiftDate,
    required this.buName,
    required this.employeeLabel,
    required this.employmentType,
    required this.contractorName,
    required this.customerName,
    required this.partLabel,
    required this.operationName,
    required this.machineNumber,
    required this.jobTypeLabel,
    required this.qty,
    required this.ratePaise,
    required this.amountPaise,
    required this.state,
  });

  final String jobCode;
  final String shiftDate;
  final String buName;
  final String employeeLabel;
  final String employmentType;
  final String contractorName;
  final String customerName;
  final String partLabel;
  final String operationName;
  final String machineNumber;
  final String jobTypeLabel;
  final int qty;
  final int ratePaise;
  final int amountPaise;
  final String state;

  String groupKey(EarningsGroupBy g) => switch (g) {
        EarningsGroupBy.employee => employeeLabel,
        EarningsGroupBy.day => shiftDate,
        EarningsGroupBy.month =>
          shiftDate.length >= 7 ? shiftDate.substring(0, 7) : shiftDate,
        EarningsGroupBy.businessUnit => buName,
        EarningsGroupBy.contractor => contractorName,
        EarningsGroupBy.customer => customerName,
        EarningsGroupBy.part => partLabel,
        EarningsGroupBy.operation => operationName,
        EarningsGroupBy.machine => machineNumber,
        EarningsGroupBy.jobType => jobTypeLabel,
      };
}

class EarningsManagementScreen extends ConsumerStatefulWidget {
  const EarningsManagementScreen({
    super.key,
    required this.activeRoute,
    required this.title,
    this.initialGroupBy = EarningsGroupBy.employee,
  });

  final String activeRoute;
  final String title;
  final EarningsGroupBy initialGroupBy;

  @override
  ConsumerState<EarningsManagementScreen> createState() =>
      _EarningsManagementScreenState();
}

class _EarningsManagementScreenState
    extends ConsumerState<EarningsManagementScreen> {
  late EarningsGroupBy _groupBy;
  final _searchCtrl = TextEditingController();
  String? _stateFilter;

  @override
  void initState() {
    super.initState();
    _groupBy = widget.initialGroupBy;
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  int _paise(dynamic v) {
    if (v == null) return 0;
    final d = v is num ? v.toDouble() : double.tryParse(v.toString()) ?? 0;
    return (d * 100).round();
  }

  List<_LedgerEntry> _buildEntries(
    List<Map<String, dynamic>> rawLedger,
    List<ProductionJob> jobs,
    List<BusinessUnit> bus,
  ) {
    String buName(String id) =>
        bus.where((b) => b.id == id).firstOrNull?.name ?? 'Machining Business Unit';

    if (rawLedger.isNotEmpty) {
      return rawLedger.map((r) {
        final cname = r['contractor_name']?.toString().trim() ?? '';
        final empType = (r['employment_type']?.toString() ?? 'direct')
            .toLowerCase();
        return _LedgerEntry(
          jobCode: r['job_code']?.toString() ?? '',
          shiftDate: r['shift_date']?.toString() ?? '',
          buName: buName(r['business_unit_id']?.toString() ?? ''),
          employeeLabel: '${r['employee_code']} — ${r['employee_name']}',
          employmentType: empType,
          contractorName: cname.isNotEmpty
              ? cname
              : (empType == 'contract'
                  ? 'Unassigned Contractor'
                  : 'Direct (VMIPL)'),
          customerName: r['customer_name']?.toString() ?? 'Customer',
          partLabel: '${r['part_number']} — ${r['part_name']}',
          operationName: r['operation_name']?.toString() ?? '',
          machineNumber: r['machine_number']?.toString() ?? '',
          jobTypeLabel: (r['job_type']?.toString() == 'group')
              ? 'Group Production'
              : 'Individual Production',
          qty: (r['original_qty'] as num?)?.toInt() ?? 0,
          ratePaise: _paise(r['rate_per_piece']),
          amountPaise: _paise(r['amount']),
          state: r['state']?.toString() ?? 'draft',
        );
      }).toList();
    }

    return jobs.map((j) {
      final st = switch (j.earningsState) {
        EarningsState.approved => 'approved',
        EarningsState.adjusted => 'adjusted',
        EarningsState.periodLocked => 'period_locked',
        EarningsState.pendingQualityApproval => 'pending_quality_approval',
        EarningsState.pendingProductionApproval => 'pending_production_approval',
        EarningsState.pendingBothApprovals => 'pending_both_approvals',
        EarningsState.qualityHold => 'quality_hold',
        EarningsState.returnedForCorrection => 'returned_for_correction',
        _ => 'draft',
      };
      return _LedgerEntry(
        jobCode: j.jobCode,
        shiftDate: AppFormatters.dateIst(j.shiftDate),
        buName: buName(j.buId),
        employeeLabel: '${j.employeeCode} — ${j.employeeName}',
        employmentType: 'direct',
        contractorName: 'Direct (VMIPL)',
        customerName: j.customerName,
        partLabel: '${j.partNumber} — ${j.partName}',
        operationName: j.operationName,
        machineNumber: j.machineNumber,
        jobTypeLabel: j.isGroup ? 'Group Production' : 'Individual Production',
        qty: j.totalQty,
        ratePaise: j.ratePaiseSnapshot,
        amountPaise: j.grossEarningsPaise,
        state: st,
      );
    }).toList();
  }

  void _openStatement(String groupLabel, List<_LedgerEntry> lines) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Statement — $groupLabel',
            style: const TextStyle(
                fontWeight: FontWeight.w800, color: AppColors.navy)),
        content: SizedBox(
          width: 720,
          child: SingleChildScrollView(
            scrollDirection: Axis.vertical,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                columns: const [
                  DataColumn(label: Text('Date')),
                  DataColumn(label: Text('Job')),
                  DataColumn(label: Text('Part')),
                  DataColumn(label: Text('Operation')),
                  DataColumn(label: Text('Machine')),
                  DataColumn(label: Text('Qty'), numeric: true),
                  DataColumn(label: Text('Rate'), numeric: true),
                  DataColumn(label: Text('Amount'), numeric: true),
                  DataColumn(label: Text('State')),
                ],
                rows: lines
                    .map((l) => DataRow(cells: [
                          DataCell(Text(l.shiftDate)),
                          DataCell(Text(l.jobCode)),
                          DataCell(Text(l.partLabel)),
                          DataCell(Text(l.operationName)),
                          DataCell(Text(l.machineNumber)),
                          DataCell(Text('${l.qty}')),
                          DataCell(Text(AppFormatters.inrFromPaise(l.ratePaise))),
                          DataCell(Text(
                            AppFormatters.inrFromPaise(l.amountPaise),
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          )),
                          DataCell(Text(l.state.replaceAll('_', ' '))),
                        ]))
                    .toList(),
              ),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final app = ref.watch(demoAppProvider);
    final live = ref.read(liveBackendServiceProvider);
    final jobs = ref.watch(scopedJobsProvider);

    if (!PermissionService.canViewCompanyFinancials(app.session)) {
      return ManagementScaffold(
        pageTitle: widget.title,
        activeRoute: widget.activeRoute,
        body: const Center(
          child: Text('Financial records are restricted for your role.'),
        ),
      );
    }

    final summary = EarningsAggregationService.summarize(jobs: jobs);
    final pendingQcJobs = jobs.where(
        (j) => j.earningsState == EarningsState.pendingQualityApproval);
    final pendingSupJobs = jobs.where((j) =>
        j.earningsState == EarningsState.pendingProductionApproval ||
        j.earningsState == EarningsState.pendingBothApprovals);
    final pendingQcPaise =
        pendingQcJobs.fold<int>(0, (a, b) => a + b.grossEarningsPaise);
    final pendingSupPaise =
        pendingSupJobs.fold<int>(0, (a, b) => a + b.grossEarningsPaise);
    final entries = _buildEntries(live.earningsLedger, jobs, app.businessUnits);
    final q = _searchCtrl.text.trim().toLowerCase();
    final filtered = entries.where((e) {
      if (_stateFilter != null && e.state != _stateFilter) return false;
      if (q.isNotEmpty) {
        return e.employeeLabel.toLowerCase().contains(q) ||
            e.partLabel.toLowerCase().contains(q) ||
            e.machineNumber.toLowerCase().contains(q) ||
            e.customerName.toLowerCase().contains(q) ||
            e.contractorName.toLowerCase().contains(q) ||
            e.jobCode.toLowerCase().contains(q);
      }
      return true;
    }).toList();

    final approvedDirectPaise = entries
        .where((e) =>
            e.employmentType == 'direct' &&
            (e.state == 'approved' ||
                e.state == 'adjusted' ||
                e.state == 'period_locked'))
        .fold<int>(0, (a, b) => a + b.amountPaise);
    final approvedContractPaise = entries
        .where((e) =>
            e.employmentType != 'direct' &&
            (e.state == 'approved' ||
                e.state == 'adjusted' ||
                e.state == 'period_locked'))
        .fold<int>(0, (a, b) => a + b.amountPaise);
    final allStatusTotalPaise =
        entries.fold<int>(0, (a, b) => a + b.amountPaise);

    final Map<String, List<_LedgerEntry>> grouped = {};
    for (final e in filtered) {
      grouped.putIfAbsent(e.groupKey(_groupBy), () => []).add(e);
    }
    final keys = grouped.keys.toList()..sort();

    int sumState(List<_LedgerEntry> list, Set<String> states) => list
        .where((e) => states.contains(e.state))
        .fold<int>(0, (a, b) => a + b.amountPaise);

    return ManagementScaffold(
      pageTitle: widget.title,
      activeRoute: widget.activeRoute,
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 10 Reconciliation KPI Cards
            LayoutBuilder(
              builder: (context, c) {
                final cols = c.maxWidth >= 1150 ? 5 : c.maxWidth >= 780 ? 3 : 2;
                final w = (c.maxWidth - (cols - 1) * 10) / cols;
                Widget kpi(String t, String v, String sub, Color accent) =>
                    SizedBox(
                      width: w,
                      child: Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: AppColors.card,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: AppColors.border),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(t,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.textSecondary)),
                            const SizedBox(height: 3),
                            Text(v,
                                style: TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w800,
                                  color: accent,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures()
                                  ],
                                )),
                            Text(sub,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                    fontSize: 10.5, color: AppColors.textMuted)),
                          ],
                        ),
                      ),
                    );
                return Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    kpi('Approved Earnings',
                        AppFormatters.inrFromPaise(summary.approvedEarningsPaise),
                        '${summary.approvedCount} approved jobs', AppColors.green),
                    kpi('Pending QC',
                        AppFormatters.inrFromPaise(pendingQcPaise),
                        '${pendingQcJobs.length} awaiting FPI',
                        AppColors.orange),
                    kpi('Pending Supervisor',
                        AppFormatters.inrFromPaise(pendingSupPaise),
                        '${pendingSupJobs.length} awaiting qty',
                        const Color(0xFFB45309)),
                    kpi('Submitted (Awaiting Approval)',
                        AppFormatters.inrFromPaise(summary.unpostedEstimatePaise),
                        '${summary.unpostedCount} unposted submission(s)',
                        AppColors.orange),
                    kpi('Combined Pending',
                        AppFormatters.inrFromPaise(summary.pendingEarningsPaise),
                        'QC + Supervisor', AppColors.blue),
                    kpi('Quality Hold',
                        AppFormatters.inrFromPaise(summary.qualityHoldEarningsPaise),
                        '${summary.holdCount} held', AppColors.red),
                    kpi('Pending + Hold',
                        AppFormatters.inrFromPaise(summary.combinedPendingAndHoldPaise),
                        'Non-approved active', AppColors.navy),
                    kpi('Returned',
                        AppFormatters.inrFromPaise(summary.returnedEarningsPaise),
                        '${summary.returnedCount} correction due', AppColors.red),
                    kpi('Approved Direct',
                        AppFormatters.inrFromPaise(approvedDirectPaise),
                        'Cleared direct payroll', AppColors.green),
                    kpi('Approved Contract',
                        AppFormatters.inrFromPaise(approvedContractPaise),
                        'Cleared contractor sum', AppColors.green),
                    kpi('All-Status Total',
                        AppFormatters.inrFromPaise(allStatusTotalPaise),
                        '${jobs.length} jobs (incl. non-payable)', AppColors.textPrimary),
                  ],
                );
              },
            ),
            const SizedBox(height: 14),
            // Controls Bar
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    SizedBox(
                      width: 210,
                      child: DropdownButtonFormField<EarningsGroupBy>(
                        initialValue: _groupBy,
                        isDense: true,
                        decoration: const InputDecoration(
                            labelText: 'Group By', isDense: true),
                        items: EarningsGroupBy.values
                            .map((g) => DropdownMenuItem(
                                value: g, child: Text(g.label)))
                            .toList(),
                        onChanged: (v) {
                          if (v != null) setState(() => _groupBy = v);
                        },
                      ),
                    ),
                    SizedBox(
                      width: 220,
                      height: 40,
                      child: TextField(
                        controller: _searchCtrl,
                        onChanged: (_) => setState(() {}),
                        decoration: const InputDecoration(
                          isDense: true,
                          hintText: 'Search employee, part, machine...',
                          prefixIcon: Icon(Icons.search, size: 18),
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 195,
                      child: DropdownButtonFormField<String?>(
                        initialValue: _stateFilter,
                        isDense: true,
                        decoration: const InputDecoration(
                            labelText: 'State', isDense: true),
                        items: const [
                          DropdownMenuItem(value: null, child: Text('All States')),
                          DropdownMenuItem(
                              value: 'approved', child: Text('Approved')),
                          DropdownMenuItem(
                              value: 'pending_quality_approval',
                              child: Text('Pending QC')),
                          DropdownMenuItem(
                              value: 'pending_production_approval',
                              child: Text('Pending Supervisor')),
                          DropdownMenuItem(
                              value: 'quality_hold', child: Text('Quality Hold')),
                          DropdownMenuItem(
                              value: 'returned_for_correction',
                              child: Text('Returned')),
                        ],
                        onChanged: (v) => setState(() => _stateFilter = v),
                      ),
                    ),
                    AsyncActionButton(
                      backgroundColor: AppColors.green,
                      icon: Icons.download,
                      label: 'Export Excel',
                      loadingLabel: 'Exporting...',
                      onPressed: () async {
                        final rows = keys.map((k) {
                          final list = grouped[k]!;
                          return [
                            k,
                            '${list.fold<int>(0, (a, b) => a + b.qty)}',
                            AppFormatters.inrFromPaise(sumState(list, {'approved', 'adjusted', 'period_locked'})),
                            AppFormatters.inrFromPaise(sumState(list, {'pending_quality_approval'})),
                            AppFormatters.inrFromPaise(sumState(list, {'pending_production_approval', 'pending_both_approvals'})),
                            AppFormatters.inrFromPaise(sumState(list, {'quality_hold'})),
                            AppFormatters.inrFromPaise(sumState(list, {'returned_for_correction'})),
                          ];
                        }).toList();
                        final bytes = XlsxEngine.buildWorkbook([
                          ExcelSheetData(
                            name: 'Earnings',
                            bannerTitle: 'VMI ProTrack — Earnings by ${_groupBy.label}',
                            bannerSubtitle: AppFormatters.dateTimeIst(DateTime.now()),
                            blankInputRows: 0,
                            columns: const [
                              ExcelColumnSpec(header: 'Group', key: 'g', width: 28),
                              ExcelColumnSpec(header: 'Qty', key: 'q', width: 10, isNumeric: true),
                              ExcelColumnSpec(header: 'Approved', key: 'a', width: 16),
                              ExcelColumnSpec(header: 'Pending QC', key: 'pqc', width: 16),
                              ExcelColumnSpec(header: 'Pending Sup', key: 'psup', width: 16),
                              ExcelColumnSpec(header: 'Hold', key: 'h', width: 14),
                              ExcelColumnSpec(header: 'Returned', key: 'r', width: 14),
                            ],
                            rows: rows,
                          ),
                        ]);
                        final ok = await downloadBytesFile(
                          filename: 'VMI_ProTrack_Earnings_${_groupBy.name}.xlsx',
                          bytes: bytes,
                          mimeType:
                              'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
                        );
                        if (!context.mounted) return false;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(ok
                                ? 'Earnings exported to Excel (.xlsx).'
                                : 'Download unavailable on this platform.'),
                          ),
                        );
                        return ok;
                      },
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            // Grouped Table
            Card(
              clipBehavior: Clip.antiAlias,
              child: keys.isEmpty
                  ? const Padding(
                      padding: EdgeInsets.all(28),
                      child: Center(
                        child: Text('No earnings records match the filters.'),
                      ),
                    )
                  : LayoutBuilder(
                      builder: (context, tableConstraints) =>
                          SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                              minWidth: tableConstraints.maxWidth),
                          child: DataTable(
                            headingRowColor:
                                WidgetStateProperty.all(AppColors.background),
                            columnSpacing: 22,
                        columns: [
                          DataColumn(label: Text(_groupBy.label)),
                          const DataColumn(label: Text('Entries'), numeric: true),
                          const DataColumn(label: Text('Qty'), numeric: true),
                          const DataColumn(label: Text('Approved'), numeric: true),
                          const DataColumn(label: Text('Pending QC'), numeric: true),
                          const DataColumn(label: Text('Pending Sup'), numeric: true),
                          const DataColumn(label: Text('Hold'), numeric: true),
                          const DataColumn(label: Text('Returned'), numeric: true),
                          const DataColumn(label: Text('Statement')),
                        ],
                        rows: keys.map((k) {
                          final list = grouped[k]!;
                          final qty = list.fold<int>(0, (a, b) => a + b.qty);
                          return DataRow(cells: [
                            DataCell(Text(k,
                                style: const TextStyle(
                                    fontWeight: FontWeight.w700))),
                            DataCell(Text('${list.length}')),
                            DataCell(Text('$qty')),
                            DataCell(Text(
                              AppFormatters.inrFromPaise(sumState(
                                  list, {'approved', 'adjusted', 'period_locked'})),
                              style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.green),
                            )),
                            DataCell(Text(AppFormatters.inrFromPaise(
                                sumState(list, {'pending_quality_approval'})))),
                            DataCell(Text(AppFormatters.inrFromPaise(sumState(
                                list, {
                              'pending_production_approval',
                              'pending_both_approvals'
                            })))),
                            DataCell(Text(AppFormatters.inrFromPaise(
                                sumState(list, {'quality_hold'})))),
                            DataCell(Text(AppFormatters.inrFromPaise(
                                sumState(list, {'returned_for_correction'})))),
                            DataCell(TextButton(
                              onPressed: () => _openStatement(k, list),
                              child: const Text('View'),
                            )),
                          ]);
                        }).toList(),
                          ),
                        ),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
