import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/industrial_widgets.dart';
import '../../data/demo/demo_state.dart';
import '../../domain/entities/entities.dart';
import 'management_shell.dart';
import 'production_supervisor_views.dart';
import 'quality_supervisor_views.dart';

/// Role-scoped Production Approval Queue (Plant Head & Ops Head read+approve,
/// Production Supervisor strictly quantity-only via [quantityOnlyJobsProvider]).
class ProductionApprovalQueueScreen extends ConsumerWidget {
  const ProductionApprovalQueueScreen({
    super.key,
    required this.activeRoute,
    required this.title,
    this.showFinancialEstimate = false,
  });

  final String activeRoute;
  final String title;
  final bool showFinancialEstimate;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final qtyJobs = ref.watch(quantityOnlyJobsProvider);
    final finJobs = showFinancialEstimate
        ? ref.watch(companyFinancialJobsProvider)
        : const <ProductionJob>[];
    final pending = qtyJobs
        .where((j) =>
            j.status == JobStatus.submitted ||
            j.status == JobStatus.onHold ||
            j.status == JobStatus.returned)
        .toList();

    return ManagementScaffold(
      pageTitle: title,
      activeRoute: activeRoute,
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            InfoNoticeBar(
              message: showFinancialEstimate
                  ? 'Financial estimate shown (authorized role). Mandatory FPI Quality Gate remains enforced.'
                  : 'Quantity verification only — zero piece rates, earnings or group % displayed for Production Supervisor.',
              color: showFinancialEstimate ? AppColors.blue : AppColors.green,
              backgroundColor: showFinancialEstimate
                  ? AppColors.blueSoft
                  : AppColors.greenSoft,
            ),
            const SizedBox(height: 16),
            for (final job in pending) ...[
              ProductionApprovalCard(job: job),
              if (showFinancialEstimate) ...[
                Builder(builder: (context) {
                  final match =
                      finJobs.where((f) => f.id == job.jobId).firstOrNull;
                  if (match == null) return const SizedBox.shrink();
                  return Padding(
                    padding: const EdgeInsets.only(top: 4, left: 8, bottom: 8),
                    child: Text(
                      'Est. Piece-Rate Earnings (Read-Only): ${AppFormatters.inrFromPaise(match.grossEarningsPaise)} @ ${AppFormatters.inrFromPaise(match.ratePaiseSnapshot)} / Nos',
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.navy,
                      ),
                    ),
                  );
                }),
              ] else
                const SizedBox(height: 12),
            ],
          ],
        ),
      ),
    );
  }
}

/// Role-scoped Quality Listing Screen (QC Supervisor sees actions; Plant/Ops/Prod view-only).
class ScopedQualityListScreen extends ConsumerWidget {
  const ScopedQualityListScreen({
    super.key,
    required this.activeRoute,
    required this.title,
    required this.allowActions,
    this.filterStatuses,
  });

  final String activeRoute;
  final String title;
  final bool allowActions;
  final Set<FpiStatus>? filterStatuses;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final all = ref.watch(qualityOnlyInspectionsProvider);
    final items = filterStatuses == null
        ? all
        : all.where((i) => filterStatuses!.contains(i.report.status)).toList();

    return ManagementScaffold(
      pageTitle: title,
      activeRoute: activeRoute,
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!allowActions)
              const Padding(
                padding: EdgeInsets.only(bottom: 14),
                child: InfoNoticeBar(
                  message:
                      'Read-only inspection monitoring. FPI approval/rejection is performed strictly by an authorized Quality Supervisor.',
                  color: AppColors.navy,
                  backgroundColor: AppColors.card,
                ),
              ),
            if (items.isEmpty)
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(
                    child: Text('No inspection records in this view.'),
                  ),
                ),
              )
            else
              for (final item in items) ...[
                QualityInspectionCard(item: item, allowActions: allowActions),
                const SizedBox(height: 12),
              ],
          ],
        ),
      ),
    );
  }
}

/// Role-scoped Quantity-Only Production List Screen (ZERO financials).
class QuantityJobsListScreen extends ConsumerWidget {
  const QuantityJobsListScreen({
    super.key,
    required this.activeRoute,
    required this.title,
    this.filterStatuses,
  });

  final String activeRoute;
  final String title;
  final Set<JobStatus>? filterStatuses;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final all = ref.watch(quantityOnlyJobsProvider);
    final items = filterStatuses == null
        ? all
        : all.where((j) => filterStatuses!.contains(j.status)).toList();

    return ManagementScaffold(
      pageTitle: title,
      activeRoute: activeRoute,
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                columns: const [
                  DataColumn(label: Text('Job Code')),
                  DataColumn(label: Text('Machine')),
                  DataColumn(label: Text('Part')),
                  DataColumn(label: Text('Employee')),
                  DataColumn(label: Text('Total')),
                  DataColumn(label: Text('Accepted')),
                  DataColumn(label: Text('Rejected')),
                  DataColumn(label: Text('Rework')),
                  DataColumn(label: Text('Status')),
                  DataColumn(label: Text('FPI')),
                ],
                rows: items
                    .map(
                      (j) => DataRow(cells: [
                        DataCell(Text(j.jobCode)),
                        DataCell(Text(j.machineNumber,
                            style: const TextStyle(fontWeight: FontWeight.w700))),
                        DataCell(Text(j.partNumber)),
                        DataCell(Text('${j.employeeName} (${j.employeeCode})')),
                        DataCell(Text('${j.totalQty}')),
                        DataCell(Text('${j.acceptedQty}')),
                        DataCell(Text('${j.rejectedQty}')),
                        DataCell(Text('${j.reworkQty}')),
                        DataCell(StatusPill.job(j.status)),
                        DataCell(StatusPill.fpi(j.fpiStatus)),
                      ]),
                    )
                    .toList(),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Authorized Financial Earnings Summary (Plant Head & Read-Only Ops Head ONLY).
class FinancialEarningsView extends ConsumerWidget {
  const FinancialEarningsView({
    super.key,
    required this.activeRoute,
    required this.title,
    this.contractorOnly = false,
  });

  final String activeRoute;
  final String title;
  final bool contractorOnly;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final app = ref.watch(demoAppProvider);
    final jobs = ref.watch(companyFinancialJobsProvider);
    final contractEmpIds =
        app.employees.where((e) => e.isContract).map((e) => e.id).toSet();
    final scoped = contractorOnly
        ? jobs.where((j) => contractEmpIds.contains(j.employeeId)).toList()
        : jobs;

    return ManagementScaffold(
      pageTitle: title,
      activeRoute: activeRoute,
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                columns: const [
                  DataColumn(label: Text('Job')),
                  DataColumn(label: Text('Employee')),
                  DataColumn(label: Text('Type')),
                  DataColumn(label: Text('Original Qty')),
                  DataColumn(label: Text('Rate (INR)')),
                  DataColumn(label: Text('Earnings (INR)')),
                  DataColumn(label: Text('State')),
                ],
                rows: scoped
                    .where((j) => j.totalQty > 0)
                    .map(
                      (j) => DataRow(cells: [
                        DataCell(Text(j.jobCode)),
                        DataCell(Text('${j.employeeName} (${j.employeeCode})')),
                        DataCell(Text(contractEmpIds.contains(j.employeeId)
                            ? 'Contract'
                            : 'Direct')),
                        DataCell(Text('${j.totalQty}')),
                        DataCell(Text(
                            AppFormatters.inrFromPaise(j.ratePaiseSnapshot))),
                        DataCell(Text(
                          AppFormatters.inrFromPaise(j.grossEarningsPaise),
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        )),
                        DataCell(Text(j.earningsState.label)),
                      ]),
                    )
                    .toList(),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Standalone Audit Log Screen (Plant Head ONLY).
class AuditLogsScreen extends ConsumerWidget {
  const AuditLogsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final logs = ref.watch(auditLogsProvider);
    return ManagementScaffold(
      pageTitle: 'Audit Logs (Immutable)',
      activeRoute: '/management/audit-logs',
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const InfoNoticeBar(
                  message:
                      'Append-only audit trail. PINs, passwords and secrets are never logged. Deletion is prohibited in PostgreSQL (Stage 2).',
                  color: AppColors.navy,
                  backgroundColor: AppColors.background,
                ),
                const SizedBox(height: 12),
                for (final e in logs) ...[
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.history, color: AppColors.navy),
                    title: Text(e.action,
                        style: const TextStyle(fontWeight: FontWeight.w700)),
                    subtitle: Text(
                      '${e.detail}\nActor: ${e.actor} • ${AppFormatters.dateTimeIst(e.timestamp)}',
                    ),
                    isThreeLine: true,
                  ),
                  const Divider(),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Clean placeholder screen for secondary role navigation tabs (Stage 3–8 depth).
class RoleModuleInfoScreen extends ConsumerWidget {
  const RoleModuleInfoScreen({
    super.key,
    required this.activeRoute,
    required this.title,
    required this.description,
    required this.targetStage,
  });

  final String activeRoute;
  final String title;
  final String description;
  final String targetStage;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ManagementScaffold(
      pageTitle: title,
      activeRoute: activeRoute,
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                StatusPill(
                  label: 'Authorized Module • Full Backend in $targetStage',
                  color: AppColors.blue,
                  backgroundColor: AppColors.blueSoft,
                  icon: Icons.verified_user_outlined,
                ),
                const SizedBox(height: 14),
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    color: AppColors.navy,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  description,
                  style: const TextStyle(
                    fontSize: 14,
                    color: AppColors.textSecondary,
                    height: 1.5,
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
