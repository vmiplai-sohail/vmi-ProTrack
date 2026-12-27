/// Stage 3.2F — Full 32-Report Engine for VMI ProTrack.
///
/// Categories:
///   - Production (10 reports)
///   - Quality (7 reports)
///   - Financial (10 reports) — STRICTLY hidden from Production & Quality Supervisors!
///   - Management (5 reports) — STRICTLY Plant Head & Operational Head only!
///
/// Exports:
///   - Styled OOXML `.xlsx` via [XlsxEngine] (freeze panes, auto-filter,
///     formula-injection guard, leading-zero preservation as TEXT).
///   - Printable A4 HTML document with company header, IST timestamp,
///     totals row, and print-ready CSS (`Print / Save as PDF`).
library;

import 'dart:convert';
import 'dart:typed_data';

import '../../core/security/rbac.dart';
import '../../core/utils/formatters.dart';
import '../../data/demo/demo_state.dart';
import '../../domain/entities/entities.dart';
import '../../domain/services/earnings_aggregation_service.dart';
import '../masters/xlsx_engine.dart';

enum ReportCategory {
  production('Production'),
  quality('Quality'),
  financial('Financial'),
  management('Management');

  const ReportCategory(this.label);
  final String label;
}

class ReportDefinition {
  const ReportDefinition({
    required this.id,
    required this.code,
    required this.title,
    required this.description,
    required this.category,
    required this.requiredPermission,
    this.financial = false,
  });

  final String id;
  final String code;
  final String title;
  final String description;
  final ReportCategory category;
  final AppPermission requiredPermission;
  final bool financial;
}

class ReportFilter {
  const ReportFilter({
    this.search = '',
    this.machine,
    this.employee,
    this.shift,
    this.status,
  });

  final String search;
  final String? machine;
  final String? employee;
  final String? shift;
  final String? status;
}

class GeneratedReport {
  const GeneratedReport({
    required this.definition,
    required this.headers,
    required this.rows,
    required this.numericColumns,
    this.totalsRow,
    required this.subtitle,
  });

  final ReportDefinition definition;
  final List<String> headers;
  final List<List<String>> rows;
  final Set<int> numericColumns;
  final List<String>? totalsRow;
  final String subtitle;

  bool get isEmpty => rows.isEmpty;
}

class ReportEngine {
  const ReportEngine._();

  /// Complete approved Stage 3.2 catalogue of 32 reports.
  static const List<ReportDefinition> catalogue = [
    // -------- PRODUCTION (10) --------
    ReportDefinition(
      id: 'prod_daily',
      code: 'RPT-P01',
      title: 'Daily Production Report',
      description: 'All production jobs with total, accepted, rejected, and rework quantities.',
      category: ReportCategory.production,
      requiredPermission: AppPermission.viewProductionReports,
    ),
    ReportDefinition(
      id: 'prod_shift',
      code: 'RPT-P02',
      title: 'Shift-Wise Production Summary',
      description: 'Day Shift vs Night Shift output breakdown.',
      category: ReportCategory.production,
      requiredPermission: AppPermission.viewProductionReports,
    ),
    ReportDefinition(
      id: 'prod_machine',
      code: 'RPT-P03',
      title: 'Machine-Wise Production',
      description: 'Aggregated quantities and job counts per machine.',
      category: ReportCategory.production,
      requiredPermission: AppPermission.viewProductionReports,
    ),
    ReportDefinition(
      id: 'prod_part',
      code: 'RPT-P04',
      title: 'Part-Wise Production',
      description: 'Component output, rejections, and rework counts by part number.',
      category: ReportCategory.production,
      requiredPermission: AppPermission.viewProductionReports,
    ),
    ReportDefinition(
      id: 'prod_operation',
      code: 'RPT-P05',
      title: 'Operation-Wise Production',
      description: 'Output grouped by manufacturing operation.',
      category: ReportCategory.production,
      requiredPermission: AppPermission.viewProductionReports,
    ),
    ReportDefinition(
      id: 'prod_employee',
      code: 'RPT-P06',
      title: 'Employee Production Output',
      description: 'Operator-wise production quantities (no financial columns).',
      category: ReportCategory.production,
      requiredPermission: AppPermission.viewProductionReports,
    ),
    ReportDefinition(
      id: 'prod_group',
      code: 'RPT-P07',
      title: 'Group Production Jobs',
      description: 'Shared group jobs and member participation summary.',
      category: ReportCategory.production,
      requiredPermission: AppPermission.viewProductionReports,
    ),
    ReportDefinition(
      id: 'prod_batch',
      code: 'RPT-P08',
      title: 'Production Batch Register',
      description: 'Batch numbers, drawing revisions, setup, and FPI status.',
      category: ReportCategory.production,
      requiredPermission: AppPermission.viewProductionReports,
    ),
    ReportDefinition(
      id: 'prod_pending',
      code: 'RPT-P09',
      title: 'Pending Quantity Approvals',
      description: 'Submitted jobs awaiting Production Supervisor verification.',
      category: ReportCategory.production,
      requiredPermission: AppPermission.viewProductionReports,
    ),
    ReportDefinition(
      id: 'prod_returned',
      code: 'RPT-P10',
      title: 'Returned for Correction Log',
      description: 'Jobs returned to operators with remarks and revision version.',
      category: ReportCategory.production,
      requiredPermission: AppPermission.viewProductionReports,
    ),

    // -------- QUALITY (7) --------
    ReportDefinition(
      id: 'qc_register',
      code: 'RPT-Q01',
      title: 'First Piece Inspection Register',
      description: 'Complete FPI log with attempts, status, and submitted timestamps.',
      category: ReportCategory.quality,
      requiredPermission: AppPermission.viewQualityReports,
    ),
    ReportDefinition(
      id: 'qc_pending',
      code: 'RPT-Q02',
      title: 'Pending FPI Queue',
      description: 'Inspections awaiting Quality Supervisor clearance.',
      category: ReportCategory.quality,
      requiredPermission: AppPermission.viewQualityReports,
    ),
    ReportDefinition(
      id: 'qc_approved',
      code: 'RPT-Q03',
      title: 'Approved FPI Reports',
      description: 'Cleared inspections linked to production batches.',
      category: ReportCategory.quality,
      requiredPermission: AppPermission.viewQualityReports,
    ),
    ReportDefinition(
      id: 'qc_rejected',
      code: 'RPT-Q04',
      title: 'Rejected & NG Observations',
      description: 'Out-of-tolerance measurements with deviation details.',
      category: ReportCategory.quality,
      requiredPermission: AppPermission.viewQualityReports,
    ),
    ReportDefinition(
      id: 'qc_holds',
      code: 'RPT-Q05',
      title: 'Quality Hold Register',
      description: 'Batches and jobs currently blocked under quality hold.',
      category: ReportCategory.quality,
      requiredPermission: AppPermission.viewQualityReports,
    ),
    ReportDefinition(
      id: 'qc_rej_part',
      code: 'RPT-Q06',
      title: 'Part-Wise Rejection Analysis',
      description: 'Rejection percentage and rework counts by component.',
      category: ReportCategory.quality,
      requiredPermission: AppPermission.viewQualityReports,
    ),
    ReportDefinition(
      id: 'qc_rej_machine',
      code: 'RPT-Q07',
      title: 'Machine-Wise Rejection Analysis',
      description: 'Rejection percentage and rework counts by machine.',
      category: ReportCategory.quality,
      requiredPermission: AppPermission.viewQualityReports,
    ),

    // -------- FINANCIAL (10 — STRICTLY Plant Head & Operational Head) --------
    ReportDefinition(
      id: 'fin_emp_summary',
      code: 'RPT-F01',
      title: 'Employee Earnings Summary',
      description: 'Approved, pending, hold, and returned piece-rate earnings per employee.',
      category: ReportCategory.financial,
      requiredPermission: AppPermission.viewAllEmployeeEarnings,
      financial: true,
    ),
    ReportDefinition(
      id: 'fin_monthly_register',
      code: 'RPT-F02',
      title: 'Monthly Earnings Register',
      description: 'HR-ready piece-rate register separating approved from pending amounts.',
      category: ReportCategory.financial,
      requiredPermission: AppPermission.viewAllEmployeeEarnings,
      financial: true,
    ),
    ReportDefinition(
      id: 'fin_daily',
      code: 'RPT-F03',
      title: 'Day-Wise Earnings Summary',
      description: 'Daily approved and pending piece-rate cost totals.',
      category: ReportCategory.financial,
      requiredPermission: AppPermission.viewAllEmployeeEarnings,
      financial: true,
    ),
    ReportDefinition(
      id: 'fin_bu',
      code: 'RPT-F04',
      title: 'Business Unit Labour Cost',
      description: 'Earnings cost allocated across business units.',
      category: ReportCategory.financial,
      requiredPermission: AppPermission.viewLabourCostAnalysis,
      financial: true,
    ),
    ReportDefinition(
      id: 'fin_contractor',
      code: 'RPT-F05',
      title: 'Contractor Earnings Summary',
      description: 'Contract labour earnings grouped by contractor.',
      category: ReportCategory.financial,
      requiredPermission: AppPermission.viewAllEmployeeEarnings,
      financial: true,
    ),
    ReportDefinition(
      id: 'fin_customer',
      code: 'RPT-F06',
      title: 'Customer-Wise Labour Cost',
      description: 'Total piece-rate cost incurred per customer.',
      category: ReportCategory.financial,
      requiredPermission: AppPermission.viewLabourCostAnalysis,
      financial: true,
    ),
    ReportDefinition(
      id: 'fin_part',
      code: 'RPT-F07',
      title: 'Part-Wise Earnings Cost',
      description: 'Piece-rate cost per component across jobs.',
      category: ReportCategory.financial,
      requiredPermission: AppPermission.viewLabourCostAnalysis,
      financial: true,
    ),
    ReportDefinition(
      id: 'fin_operation',
      code: 'RPT-F08',
      title: 'Operation-Wise Earnings Cost',
      description: 'Piece-rate labour cost by manufacturing operation.',
      category: ReportCategory.financial,
      requiredPermission: AppPermission.viewLabourCostAnalysis,
      financial: true,
    ),
    ReportDefinition(
      id: 'fin_machine',
      code: 'RPT-F09',
      title: 'Machine-Wise Earnings Cost',
      description: 'Piece-rate labour value generated per machine.',
      category: ReportCategory.financial,
      requiredPermission: AppPermission.viewLabourCostAnalysis,
      financial: true,
    ),
    ReportDefinition(
      id: 'fin_reconciliation',
      code: 'RPT-F10',
      title: 'Earnings State Reconciliation',
      description: 'Exact non-overlapping split: Approved, Pending QC, Pending Sup, Hold, Returned.',
      category: ReportCategory.financial,
      requiredPermission: AppPermission.viewAllEmployeeEarnings,
      financial: true,
    ),

    // -------- MANAGEMENT (5) --------
    ReportDefinition(
      id: 'mgmt_exec',
      code: 'RPT-M01',
      title: 'Executive Plant Summary',
      description: 'One-page overview of output, quality status, and piece-rate totals.',
      category: ReportCategory.management,
      requiredPermission: AppPermission.viewOperationalReports,
      financial: true,
    ),
    ReportDefinition(
      id: 'mgmt_bu_perf',
      code: 'RPT-M02',
      title: 'Business Unit Performance',
      description: 'Throughput, rejection %, and hold counts across active units.',
      category: ReportCategory.management,
      requiredPermission: AppPermission.viewBuPerformance,
    ),
    ReportDefinition(
      id: 'mgmt_exceptions',
      code: 'RPT-M03',
      title: 'Exceptions & Action Queue',
      description: 'All pending approvals, quality holds, and returned jobs requiring attention.',
      category: ReportCategory.management,
      requiredPermission: AppPermission.viewAlertsAndExceptions,
    ),
    ReportDefinition(
      id: 'mgmt_master_summary',
      code: 'RPT-M04',
      title: 'Master Data Completeness Summary',
      description: 'Counts of active business units, employees, parts, machines, and operations.',
      category: ReportCategory.management,
      requiredPermission: AppPermission.manageMasterData,
    ),
    ReportDefinition(
      id: 'mgmt_audit',
      code: 'RPT-M05',
      title: 'Audit Trail Summary',
      description: 'Recent administrative, quality, and approval audit events.',
      category: ReportCategory.management,
      requiredPermission: AppPermission.viewAuditLogs,
    ),
  ];

  /// Returns ONLY reports permitted for the authenticated session.
  /// Production Supervisor & Quality Supervisor NEVER receive financial reports.
  static List<ReportDefinition> visibleFor(AuthenticatedSession? session) {
    if (session == null) return const [];
    final canFin = PermissionService.canViewCompanyFinancials(session);
    return catalogue.where((r) {
      if (r.financial && !canFin) return false;
      return PermissionService.has(session, r.requiredPermission);
    }).toList(growable: false);
  }

  static GeneratedReport generate({
    required ReportDefinition def,
    required List<ProductionJob> jobs,
    required List<InspectionReport> inspections,
    required List<ProductionBatch> batches,
    required List<Employee> employees,
    required List<BusinessUnit> businessUnits,
    required List<PartItem> parts,
    required List<MachineItem> machines,
    required List<OperationItem> operations,
    required List<AuditEntry> auditLogs,
    required List<Map<String, dynamic>> earningsLedger,
    required ReportFilter filter,
  }) {
    final q = filter.search.trim().toLowerCase();
    final filteredJobs = jobs.where((j) {
      if (filter.machine != null && j.machineNumber != filter.machine) {
        return false;
      }
      if (filter.employee != null && j.employeeName != filter.employee) {
        return false;
      }
      if (filter.shift != null && j.shiftType.label != filter.shift) return false;
      if (filter.status != null && j.status.label != filter.status) {
        return false;
      }
      if (q.isNotEmpty) {
        final hit = j.jobCode.toLowerCase().contains(q) ||
            j.partNumber.toLowerCase().contains(q) ||
            j.machineNumber.toLowerCase().contains(q) ||
            j.employeeName.toLowerCase().contains(q) ||
            j.displayBatchNumber.toLowerCase().contains(q);
        if (!hit) return false;
      }
      return true;
    }).toList();

    final filteredInsp = inspections.where((r) {
      if (filter.machine != null && r.machineNumber != filter.machine) {
        return false;
      }
      if (filter.employee != null && r.employeeName != filter.employee) {
        return false;
      }
      if (q.isNotEmpty) {
        final hit = r.reportCode.toLowerCase().contains(q) ||
            r.partNumber.toLowerCase().contains(q) ||
            r.machineNumber.toLowerCase().contains(q) ||
            r.employeeName.toLowerCase().contains(q);
        if (!hit) return false;
      }
      return true;
    }).toList();

    final nowStr = AppFormatters.dateTimeIst(DateTime.now());
    final sub = 'Generated $nowStr • Vijaya Manohar Industries Pvt. Ltd.';

    switch (def.id) {
      case 'prod_daily':
      case 'prod_pending':
      case 'prod_returned':
        final subset = def.id == 'prod_pending'
            ? filteredJobs.where((j) => j.status == JobStatus.submitted).toList()
            : def.id == 'prod_returned'
                ? filteredJobs
                    .where((j) => j.status == JobStatus.returned)
                    .toList()
                : filteredJobs;
        final tot = subset.fold<int>(0, (a, b) => a + b.totalQty);
        final acc = subset.fold<int>(0, (a, b) => a + b.acceptedQty);
        final rej = subset.fold<int>(0, (a, b) => a + b.rejectedQty);
        final rw = subset.fold<int>(0, (a, b) => a + b.reworkQty);
        return GeneratedReport(
          definition: def,
          subtitle: sub,
          headers: const [
            'Job Code',
            'Batch',
            'Date',
            'Shift',
            'Machine',
            'Part',
            'Operation',
            'Operator',
            'Total',
            'Accepted',
            'Rejected',
            'Rework',
            'Status',
          ],
          numericColumns: const {8, 9, 10, 11},
          rows: subset
              .map((j) => [
                    j.jobCode,
                    j.displayBatchNumber,
                    AppFormatters.dateIst(j.shiftDate),
                    j.shiftType == ShiftType.day ? 'Day' : 'Night',
                    j.machineNumber,
                    j.partNumber,
                    j.operationName,
                    j.employeeName,
                    '${j.totalQty}',
                    '${j.acceptedQty}',
                    '${j.rejectedQty}',
                    '${j.reworkQty}',
                    j.status.label,
                  ])
              .toList(),
          totalsRow: subset.isEmpty
              ? null
              : ['TOTAL', '${subset.length} jobs', '', '', '', '', '', '', '$tot', '$acc', '$rej', '$rw', ''],
        );

      case 'prod_shift':
      case 'prod_machine':
      case 'prod_part':
      case 'prod_operation':
      case 'prod_employee':
      case 'qc_rej_part':
      case 'qc_rej_machine':
        final Map<String, List<ProductionJob>> groups = {};
        for (final j in filteredJobs) {
          final k = switch (def.id) {
            'prod_shift' => j.shiftType.label,
            'prod_machine' || 'qc_rej_machine' => j.machineNumber,
            'prod_part' || 'qc_rej_part' => '${j.partNumber} — ${j.partName}',
            'prod_operation' => j.operationName,
            _ => '${j.employeeCode} — ${j.employeeName}',
          };
          groups.putIfAbsent(k, () => []).add(j);
        }
        final rows = <List<String>>[];
        int sumT = 0, sumA = 0, sumR = 0, sumW = 0;
        final sortedKeys = groups.keys.toList()..sort();
        for (final k in sortedKeys) {
          final list = groups[k]!;
          final t = list.fold<int>(0, (a, b) => a + b.totalQty);
          final a = list.fold<int>(0, (x, b) => x + b.acceptedQty);
          final r = list.fold<int>(0, (x, b) => x + b.rejectedQty);
          final w = list.fold<int>(0, (x, b) => x + b.reworkQty);
          sumT += t;
          sumA += a;
          sumR += r;
          sumW += w;
          final pct = t == 0 ? 0.0 : (r * 100.0 / t);
          rows.add([k, '${list.length}', '$t', '$a', '$r', '$w', '${pct.toStringAsFixed(2)}%']);
        }
        final totPct = sumT == 0 ? 0.0 : (sumR * 100.0 / sumT);
        return GeneratedReport(
          definition: def,
          subtitle: sub,
          headers: const ['Dimension', 'Jobs', 'Total', 'Accepted', 'Rejected', 'Rework', 'Rej %'],
          numericColumns: const {1, 2, 3, 4, 5},
          rows: rows,
          totalsRow: rows.isEmpty
              ? null
              : ['TOTAL', '${filteredJobs.length}', '$sumT', '$sumA', '$sumR', '$sumW', '${totPct.toStringAsFixed(2)}%'],
        );

      case 'prod_group':
        final subset = filteredJobs.where((j) => j.isGroup).toList();
        return GeneratedReport(
          definition: def,
          subtitle: sub,
          headers: const ['Job Code', 'Group', 'Machine', 'Part', 'Lead/Member', 'Total', 'Accepted', 'Rejected', 'Status'],
          numericColumns: const {5, 6, 7},
          rows: subset
              .map((j) => [
                    j.jobCode,
                    j.groupName ?? 'Group',
                    j.machineNumber,
                    j.partNumber,
                    j.employeeName,
                    '${j.totalQty}',
                    '${j.acceptedQty}',
                    '${j.rejectedQty}',
                    j.status.label,
                  ])
              .toList(),
        );

      case 'prod_batch':
        return GeneratedReport(
          definition: def,
          subtitle: sub,
          headers: const ['Batch No', 'Machine', 'Part', 'Drawing Rev', 'Setup', 'Status', 'FPI Status'],
          numericColumns: const {},
          rows: batches
              .map((b) => [
                    b.displayBatchNumber,
                    b.machineNumber,
                    b.partNumber,
                    b.drawingRevision,
                    b.setupCode,
                    b.status.label,
                    b.inspectionStatus.label,
                  ])
              .toList(),
        );

      case 'qc_register':
      case 'qc_pending':
      case 'qc_approved':
      case 'qc_holds':
        final subset = switch (def.id) {
          'qc_pending' => filteredInsp
              .where((r) => r.status == FpiStatus.pendingQualityApproval)
              .toList(),
          'qc_approved' =>
            filteredInsp.where((r) => r.status == FpiStatus.approved).toList(),
          'qc_holds' => filteredInsp
              .where((r) => r.status == FpiStatus.qualityHold)
              .toList(),
          _ => filteredInsp,
        };
        return GeneratedReport(
          definition: def,
          subtitle: sub,
          headers: const ['Report', 'Attempt', 'Batch', 'Machine', 'Part', 'Operator', 'Status', 'Submitted'],
          numericColumns: const {1},
          rows: subset
              .map((r) => [
                    r.reportCode,
                    '${r.attemptNo}',
                    r.displayBatchNumber,
                    r.machineNumber,
                    r.partNumber,
                    r.employeeName,
                    r.status.label,
                    AppFormatters.dateTimeIst(r.submittedAt),
                  ])
              .toList(),
        );

      case 'qc_rejected':
        final rows = <List<String>>[];
        for (final r in filteredInsp) {
          for (final o in r.observations.where((x) => x.isOk == false)) {
            rows.add([
              r.reportCode,
              r.partNumber,
              r.machineNumber,
              o.param.name,
              o.param.minValue?.toStringAsFixed(2) ?? '—',
              o.param.maxValue?.toStringAsFixed(2) ?? '—',
              o.numericValue?.toStringAsFixed(2) ?? (o.choiceValue ?? 'NG'),
              r.status.label,
            ]);
          }
        }
        return GeneratedReport(
          definition: def,
          subtitle: sub,
          headers: const ['Report', 'Part', 'Machine', 'Parameter', 'Min', 'Max', 'Actual', 'Status'],
          numericColumns: const {},
          rows: rows,
        );

      case 'fin_reconciliation':
        final sum = EarningsAggregationService.summarize(jobs: filteredJobs);
        final pqc = filteredJobs
            .where((j) => j.earningsState == EarningsState.pendingQualityApproval)
            .toList();
        final psup = filteredJobs
            .where((j) =>
                j.earningsState == EarningsState.pendingProductionApproval ||
                j.earningsState == EarningsState.pendingBothApprovals)
            .toList();
        final pqcAmt = pqc.fold<int>(0, (a, b) => a + b.grossEarningsPaise);
        final psupAmt = psup.fold<int>(0, (a, b) => a + b.grossEarningsPaise);
        return GeneratedReport(
          definition: def,
          subtitle: sub,
          headers: const ['Classification', 'Job Count', 'Amount (INR)'],
          numericColumns: const {1},
          rows: [
            ['Approved Earnings', '${sum.approvedCount}', AppFormatters.inrFromPaise(sum.approvedEarningsPaise)],
            ['Pending Quality Approval', '${pqc.length}', AppFormatters.inrFromPaise(pqcAmt)],
            ['Pending Production Approval', '${psup.length}', AppFormatters.inrFromPaise(psupAmt)],
            ['Combined Pending (QC + Sup)', '${pqc.length + psup.length}', AppFormatters.inrFromPaise(sum.pendingEarningsPaise)],
            ['Quality Hold', '${sum.holdCount}', AppFormatters.inrFromPaise(sum.qualityHoldEarningsPaise)],
            ['Combined Pending + Hold', '${pqc.length + psup.length + sum.holdCount}', AppFormatters.inrFromPaise(sum.combinedPendingAndHoldPaise)],
            ['Returned for Correction', '${sum.returnedCount}', AppFormatters.inrFromPaise(sum.returnedEarningsPaise)],
            if (sum.unpostedCount > 0)
              ['Unposted Submissions (Excluded)', '${sum.unpostedCount}', AppFormatters.inrFromPaise(sum.unpostedEstimatePaise)],
          ],
        );

      case 'fin_emp_summary':
      case 'fin_monthly_register':
      case 'fin_daily':
      case 'fin_bu':
      case 'fin_contractor':
      case 'fin_customer':
      case 'fin_part':
      case 'fin_operation':
      case 'fin_machine':
        final Map<String, Map<String, int>> buckets = {};
        int paiseOf(dynamic v) {
          if (v == null) return 0;
          final d = v is num ? v.toDouble() : double.tryParse(v.toString()) ?? 0;
          return (d * 100).round();
        }
        void addRow(String key, String state, int amountPaise, int qty) {
          final b = buckets.putIfAbsent(key, () => {'app': 0, 'pqc': 0, 'psup': 0, 'hold': 0, 'ret': 0, 'qty': 0});
          b['qty'] = (b['qty'] ?? 0) + qty;
          switch (state) {
            case 'approved':
            case 'adjusted':
            case 'period_locked':
              b['app'] = (b['app'] ?? 0) + amountPaise;
            case 'pending_quality_approval':
              b['pqc'] = (b['pqc'] ?? 0) + amountPaise;
            case 'pending_production_approval':
            case 'pending_both_approvals':
              b['psup'] = (b['psup'] ?? 0) + amountPaise;
            case 'quality_hold':
              b['hold'] = (b['hold'] ?? 0) + amountPaise;
            case 'returned_for_correction':
              b['ret'] = (b['ret'] ?? 0) + amountPaise;
          }
        }

        if (earningsLedger.isNotEmpty) {
          for (final row in earningsLedger) {
            final key = switch (def.id) {
              'fin_daily' => row['shift_date']?.toString() ?? 'Unknown',
              'fin_bu' => businessUnits
                      .where((b) => b.id == row['business_unit_id'])
                      .firstOrNull
                      ?.name ??
                  'Business Unit',
              'fin_contractor' =>
                (row['contractor_name']?.toString().trim().isNotEmpty == true)
                    ? row['contractor_name'].toString().trim()
                    : ((row['employment_type']?.toString().toLowerCase() == 'contract')
                        ? 'Unassigned Contractor'
                        : 'Direct (VMIPL)'),
              'fin_customer' => row['customer_name']?.toString() ?? 'Customer',
              'fin_part' => '${row['part_number']} — ${row['part_name']}',
              'fin_operation' => row['operation_name']?.toString() ?? 'Operation',
              'fin_machine' => row['machine_number']?.toString() ?? 'Machine',
              _ => '${row['employee_code']} — ${row['employee_name']}',
            };
            addRow(
              key,
              row['state']?.toString() ?? '',
              paiseOf(row['amount']),
              (row['original_qty'] as num?)?.toInt() ?? 0,
            );
          }
        } else {
          for (final j in filteredJobs) {
            final key = switch (def.id) {
              'fin_daily' => AppFormatters.dateIst(j.shiftDate),
              'fin_bu' => businessUnits
                      .where((b) => b.id == j.buId)
                      .firstOrNull
                      ?.name ??
                  'Business Unit',
              'fin_contractor' => 'Direct / Contract',
              'fin_customer' => j.customerName,
              'fin_part' => '${j.partNumber} — ${j.partName}',
              'fin_operation' => j.operationName,
              'fin_machine' => j.machineNumber,
              _ => '${j.employeeCode} — ${j.employeeName}',
            };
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
            addRow(key, st, j.grossEarningsPaise, j.totalQty);
          }
        }

        int tApp = 0, tPqc = 0, tPsup = 0, tHold = 0, tRet = 0;
        final sorted = buckets.keys.toList()..sort();
        final rows = <List<String>>[];
        for (final k in sorted) {
          final b = buckets[k]!;
          tApp += b['app']!;
          tPqc += b['pqc']!;
          tPsup += b['psup']!;
          tHold += b['hold']!;
          tRet += b['ret']!;
          rows.add([
            k,
            '${b['qty']}',
            AppFormatters.inrFromPaise(b['app']!),
            AppFormatters.inrFromPaise(b['pqc']!),
            AppFormatters.inrFromPaise(b['psup']!),
            AppFormatters.inrFromPaise(b['hold']!),
            AppFormatters.inrFromPaise(b['ret']!),
          ]);
        }
        return GeneratedReport(
          definition: def,
          subtitle: sub,
          headers: const ['Dimension', 'Qty', 'Approved', 'Pending QC', 'Pending Sup', 'Hold', 'Returned'],
          numericColumns: const {1},
          rows: rows,
          totalsRow: rows.isEmpty
              ? null
              : [
                  'TOTAL',
                  '',
                  AppFormatters.inrFromPaise(tApp),
                  AppFormatters.inrFromPaise(tPqc),
                  AppFormatters.inrFromPaise(tPsup),
                  AppFormatters.inrFromPaise(tHold),
                  AppFormatters.inrFromPaise(tRet),
                ],
        );

      case 'mgmt_exec':
        final sum = EarningsAggregationService.summarize(jobs: filteredJobs);
        final pqcAmt = filteredJobs
            .where((j) => j.earningsState == EarningsState.pendingQualityApproval)
            .fold<int>(0, (a, b) => a + b.grossEarningsPaise);
        final psupAmt = filteredJobs
            .where((j) =>
                j.earningsState == EarningsState.pendingProductionApproval ||
                j.earningsState == EarningsState.pendingBothApprovals)
            .fold<int>(0, (a, b) => a + b.grossEarningsPaise);
        return GeneratedReport(
          definition: def,
          subtitle: sub,
          headers: const ['Metric', 'Value'],
          numericColumns: const {},
          rows: [
            ['Active Business Units', '${businessUnits.where((b) => b.isActive).length} of ${businessUnits.length}'],
            ['Total Jobs Tracked', '${filteredJobs.length}'],
            ['Total Output Qty', AppFormatters.quantity(filteredJobs.fold<int>(0, (a, b) => a + b.totalQty))],
            ['Approved Earnings', AppFormatters.inrFromPaise(sum.approvedEarningsPaise)],
            ['Pending QC Approval', AppFormatters.inrFromPaise(pqcAmt)],
            ['Pending Supervisor Approval', AppFormatters.inrFromPaise(psupAmt)],
            ['Quality Hold', AppFormatters.inrFromPaise(sum.qualityHoldEarningsPaise)],
            ['Returned for Correction', AppFormatters.inrFromPaise(sum.returnedEarningsPaise)],
          ],
        );

      case 'mgmt_bu_perf':
        return GeneratedReport(
          definition: def,
          subtitle: sub,
          headers: const ['Business Unit', 'Active', 'Jobs', 'Total Qty', 'Rejected', 'Holds'],
          numericColumns: const {2, 3, 4, 5},
          rows: businessUnits.map((bu) {
            final bj = filteredJobs.where((j) => j.buId == bu.id).toList();
            return [
              bu.name,
              bu.isActive ? 'Yes' : 'No',
              '${bj.length}',
              '${bj.fold<int>(0, (a, b) => a + b.totalQty)}',
              '${bj.fold<int>(0, (a, b) => a + b.rejectedQty)}',
              '${bj.where((j) => j.fpiStatus == FpiStatus.qualityHold).length}',
            ];
          }).toList(),
        );

      case 'mgmt_exceptions':
        final exc = filteredJobs
            .where((j) =>
                j.status == JobStatus.submitted ||
                j.status == JobStatus.returned ||
                j.fpiStatus == FpiStatus.qualityHold ||
                j.fpiStatus == FpiStatus.pendingQualityApproval)
            .toList();
        return GeneratedReport(
          definition: def,
          subtitle: sub,
          headers: const ['Job Code', 'Machine', 'Part', 'Operator', 'FPI Status', 'Job Status', 'Remarks'],
          numericColumns: const {},
          rows: exc
              .map((j) => [
                    j.jobCode,
                    j.machineNumber,
                    j.partNumber,
                    j.employeeName,
                    j.fpiStatus.label,
                    j.status.label,
                    j.remarks ?? j.returnReason ?? '—',
                  ])
              .toList(),
        );

      case 'mgmt_master_summary':
        return GeneratedReport(
          definition: def,
          subtitle: sub,
          headers: const ['Master Module', 'Active', 'Total'],
          numericColumns: const {1, 2},
          rows: [
            ['Business Units', '${businessUnits.where((b) => b.isActive).length}', '${businessUnits.length}'],
            ['Employees', '${employees.where((e) => e.isActive).length}', '${employees.length}'],
            ['Parts', '${parts.where((p) => p.isActive).length}', '${parts.length}'],
            ['Machines', '${machines.where((m) => m.isActive).length}', '${machines.length}'],
            ['Operations', '${operations.length}', '${operations.length}'],
          ],
        );

      case 'mgmt_audit':
      default:
        return GeneratedReport(
          definition: def,
          subtitle: sub,
          headers: const ['Timestamp', 'Actor', 'Action', 'Details'],
          numericColumns: const {},
          rows: auditLogs
              .take(200)
              .map((a) => [
                    AppFormatters.dateTimeIst(a.timestamp),
                    a.actor,
                    a.action,
                    a.detail,
                  ])
              .toList(),
        );
    }
  }

  /// Generates a real styled `.xlsx` workbook via [XlsxEngine].
  static Uint8List toXlsxBytes(GeneratedReport report) {
    final cols = [
      for (var i = 0; i < report.headers.length; i++)
        ExcelColumnSpec(
          header: report.headers[i],
          key: 'c$i',
          width: i == 0 ? 22 : 16,
          isNumeric: report.numericColumns.contains(i),
        ),
    ];
    final safeRows = [
      for (final r in report.rows)
        [for (final cell in r) XlsxEngine.sanitizeForExport(cell)],
      if (report.totalsRow != null)
        [for (final cell in report.totalsRow!) XlsxEngine.sanitizeForExport(cell)],
    ];
    return XlsxEngine.buildWorkbook([
      ExcelSheetData(
        name: report.definition.code,
        bannerTitle: 'VMI ProTrack — ${report.definition.title}',
        bannerSubtitle: report.subtitle,
        columns: cols,
        rows: safeRows,
        blankInputRows: 0,
      ),
    ]);
  }

  /// Generates a clean printable A4 HTML document (open & Print / Save as PDF).
  static Uint8List toPrintableHtmlBytes(GeneratedReport report) {
    String esc(String s) => s
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;');
    final buf = StringBuffer()
      ..writeln('<!DOCTYPE html><html><head><meta charset="utf-8">')
      ..writeln('<title>VMI ProTrack — ${esc(report.definition.title)}</title>')
      ..writeln('<style>')
      ..writeln('body{font-family:Arial,Helvetica,sans-serif;margin:24px;color:#0F172A;font-size:11px}')
      ..writeln('h1{margin:0;color:#142B49;font-size:18px}')
      ..writeln('.sub{color:#475569;margin:4px 0 14px;font-size:11px}')
      ..writeln('table{width:100%;border-collapse:collapse;margin-top:8px}')
      ..writeln('th{background:#142B49;color:#fff;padding:6px 8px;text-align:left;font-size:10.5px}')
      ..writeln('td{border:1px solid #CBD5E1;padding:5px 8px}')
      ..writeln('tr:nth-child(even) td{background:#F8FAFC}')
      ..writeln('tr.tot td{background:#E2E8F0;font-weight:bold}')
      ..writeln('.num{text-align:right}')
      ..writeln('@media print{.noprint{display:none}}')
      ..writeln('</style></head><body>')
      ..writeln('<div class="noprint" style="margin-bottom:12px"><button onclick="window.print()">Print / Save as PDF</button></div>')
      ..writeln('<h1>VMI ProTrack — ${esc(report.definition.title)} (${esc(report.definition.code)})</h1>')
      ..writeln('<div class="sub">${esc(report.subtitle)}</div>')
      ..writeln('<table><thead><tr>');
    for (var i = 0; i < report.headers.length; i++) {
      final cls = report.numericColumns.contains(i) ? ' class="num"' : '';
      buf.writeln('<th$cls>${esc(report.headers[i])}</th>');
    }
    buf.writeln('</tr></thead><tbody>');
    if (report.rows.isEmpty) {
      buf.writeln('<tr><td colspan="${report.headers.length}" style="text-align:center;padding:18px">No records found for the selected filters.</td></tr>');
    } else {
      for (final r in report.rows) {
        buf.writeln('<tr>');
        for (var i = 0; i < r.length; i++) {
          final cls = report.numericColumns.contains(i) ? ' class="num"' : '';
          buf.writeln('<td$cls>${esc(r[i])}</td>');
        }
        buf.writeln('</tr>');
      }
      if (report.totalsRow != null) {
        buf.writeln('<tr class="tot">');
        for (var i = 0; i < report.totalsRow!.length; i++) {
          final cls = report.numericColumns.contains(i) ? ' class="num"' : '';
          buf.writeln('<td$cls>${esc(report.totalsRow![i])}</td>');
        }
        buf.writeln('</tr>');
      }
    }
    buf.writeln('</tbody></table></body></html>');
    return Uint8List.fromList(utf8.encode(buf.toString()));
  }
}
