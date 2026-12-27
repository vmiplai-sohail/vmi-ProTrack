import '../entities/entities.dart';
import '../rules/business_rules.dart';

/// Immutable earnings & production summary for a specific operational scope.
/// Every category is mutually exclusive — zero double counting across states.
class EarningsSummary {
  const EarningsSummary({
    required this.submittedOriginalQty,
    required this.approvedQty,
    required this.approvedEarningsPaise,
    required this.pendingEarningsPaise,
    required this.qualityHoldEarningsPaise,
    required this.returnedEarningsPaise,
    required this.returnedCount,
    required this.pendingCount,
    required this.holdCount,
    required this.approvedCount,
    this.unpostedEstimatePaise = 0,
    this.unpostedCount = 0,
  });

  static const empty = EarningsSummary(
    submittedOriginalQty: 0,
    approvedQty: 0,
    approvedEarningsPaise: 0,
    pendingEarningsPaise: 0,
    qualityHoldEarningsPaise: 0,
    returnedEarningsPaise: 0,
    returnedCount: 0,
    pendingCount: 0,
    holdCount: 0,
    approvedCount: 0,
    unpostedEstimatePaise: 0,
    unpostedCount: 0,
  );

  final int submittedOriginalQty;
  final int approvedQty;
  final int approvedEarningsPaise;
  final int pendingEarningsPaise;
  final int qualityHoldEarningsPaise;
  final int returnedEarningsPaise;
  final int returnedCount;
  final int pendingCount;
  final int holdCount;
  final int approvedCount;
  /// Unposted legacy/incomplete submissions without a ledger row.
  /// STRICTLY excluded from Approved, Pending Approval, and payable totals.
  final int unpostedEstimatePaise;
  final int unpostedCount;

  /// Explicit combined outstanding total (Pending Approval + Quality Hold ONLY).
  /// Excludes Returned for Correction (always kept separate).
  int get combinedPendingAndHoldPaise =>
      pendingEarningsPaise + qualityHoldEarningsPaise;
}

/// SINGLE centralized earnings & operational-date aggregation service.
/// Used identically by Employee Dashboard, My Earnings, Production History,
/// Plant Head Dashboard, Operational Head Dashboard, Reports & HR Export.
class EarningsAggregationService {
  const EarningsAggregationService._();

  /// Compute an employee's exact share of a job in paise (deterministic largest remainder).
  /// If [employeeId] is null, returns total company gross job amount (never multiplied by group size!).
  static int sharePaiseForJob(ProductionJob job, {String? employeeId}) {
    if (employeeId == null) return job.grossEarningsPaise;
    if (!job.isGroup) {
      return job.employeeId == employeeId ? job.grossEarningsPaise : 0;
    }
    // Confidentiality-isolated employee view (e.g. Supabase v_employee_own_production):
    // contains ONLY the authenticated employee's own membership row with frozen percentageBps.
    if (job.groupMembers.length == 1 &&
        job.groupMembers.first.employeeId == employeeId &&
        job.groupMembers.first.percentageBps < 10000) {
      if (job.grossEarningsPaiseOverride != null) {
        return job.grossEarningsPaiseOverride!;
      }
      return (job.grossEarningsPaise * job.groupMembers.first.percentageBps) ~/
          10000;
    }
    final shares = BusinessRules.distributeGroupEarningsPaise(
      totalEarningsPaise: job.grossEarningsPaise,
      members: job.groupMembers,
    );
    return shares[employeeId] ?? 0;
  }

  static bool jobBelongsToEmployee(ProductionJob job, String employeeId) =>
      job.employeeId == employeeId ||
      job.groupMembers.any((m) => m.employeeId == employeeId);

  /// Operational date (IST shift-start date) for the given clock instant.
  static DateTime currentOperationalDate(BusinessClock clock) =>
      BusinessRules.resolveIstShift(clock.now()).operationalDate;

  /// Aggregate jobs within an exact inclusive operational date range `[from, to]`.
  static EarningsSummary summarize({
    required Iterable<ProductionJob> jobs,
    String? employeeId,
    DateTime? fromDate,
    DateTime? toDate,
  }) {
    final from = fromDate != null ? BusinessRules.dateOnly(fromDate) : null;
    final to = toDate != null ? BusinessRules.dateOnly(toDate) : null;

    var submittedQty = 0;
    var approvedQty = 0;
    var approvedPaise = 0;
    var pendingPaise = 0;
    var holdPaise = 0;
    var returnedPaise = 0;
    var returnedCount = 0;
    var pendingCount = 0;
    var holdCount = 0;
    var approvedCount = 0;
    var unpostedPaise = 0;
    var unpostedCount = 0;

    for (final job in jobs) {
      if (employeeId != null && !jobBelongsToEmployee(job, employeeId)) {
        continue;
      }
      final opDate = BusinessRules.dateOnly(job.shiftDate);
      if (from != null && opDate.isBefore(from)) continue;
      if (to != null && opDate.isAfter(to)) continue;
      if (job.totalQty <= 0) continue; // Draft / active without submission

      final amount = sharePaiseForJob(job, employeeId: employeeId);
      final state = job.earningsState;

      // Submitted physical qty (only count group job once for company totals)
      submittedQty += job.totalQty;

      switch (state) {
        case EarningsState.approved:
        case EarningsState.adjusted:
        case EarningsState.periodLocked:
          approvedPaise += amount;
          approvedQty += job.totalQty;
          approvedCount++;
        case EarningsState.pendingQualityApproval:
        case EarningsState.pendingProductionApproval:
        case EarningsState.pendingBothApprovals:
          pendingPaise += amount;
          pendingCount++;
        case EarningsState.qualityHold:
          holdPaise += amount;
          holdCount++;
        case EarningsState.returnedForCorrection:
          returnedPaise += amount;
          returnedCount++;
        case EarningsState.unpostedSubmission:
          // Strictly excluded from ledger-backed Pending / Approved totals!
          unpostedPaise += amount;
          unpostedCount++;
        case EarningsState.draft:
          break;
      }
    }

    return EarningsSummary(
      submittedOriginalQty: submittedQty,
      approvedQty: approvedQty,
      approvedEarningsPaise: approvedPaise,
      pendingEarningsPaise: pendingPaise,
      qualityHoldEarningsPaise: holdPaise,
      returnedEarningsPaise: returnedPaise,
      returnedCount: returnedCount,
      pendingCount: pendingCount,
      holdCount: holdCount,
      approvedCount: approvedCount,
      unpostedEstimatePaise: unpostedPaise,
      unpostedCount: unpostedCount,
    );
  }

  /// Convenience selector: Today's operational date summary.
  static EarningsSummary today({
    required Iterable<ProductionJob> jobs,
    required DateTime operationalToday,
    String? employeeId,
  }) =>
      summarize(
        jobs: jobs,
        employeeId: employeeId,
        fromDate: operationalToday,
        toDate: operationalToday,
      );

  /// Convenience selector: Yesterday's operational date summary.
  static EarningsSummary yesterday({
    required Iterable<ProductionJob> jobs,
    required DateTime operationalToday,
    String? employeeId,
  }) {
    final y = operationalToday.subtract(const Duration(days: 1));
    return summarize(
      jobs: jobs,
      employeeId: employeeId,
      fromDate: y,
      toDate: y,
    );
  }

  /// Convenience selector: Current operational month summary.
  static EarningsSummary currentMonth({
    required Iterable<ProductionJob> jobs,
    required DateTime operationalToday,
    String? employeeId,
  }) {
    final start = DateTime(operationalToday.year, operationalToday.month, 1);
    final end = DateTime(operationalToday.year, operationalToday.month + 1, 0);
    return summarize(
      jobs: jobs,
      employeeId: employeeId,
      fromDate: start,
      toDate: end,
    );
  }

  /// Convenience selector: Previous operational month summary.
  static EarningsSummary previousMonth({
    required Iterable<ProductionJob> jobs,
    required DateTime operationalToday,
    String? employeeId,
  }) {
    final start = DateTime(operationalToday.year, operationalToday.month - 1, 1);
    final end = DateTime(operationalToday.year, operationalToday.month, 0);
    return summarize(
      jobs: jobs,
      employeeId: employeeId,
      fromDate: start,
      toDate: end,
    );
  }

  /// Convenience selector: Cumulative (all-time) summary.
  static EarningsSummary cumulative({
    required Iterable<ProductionJob> jobs,
    String? employeeId,
  }) =>
      summarize(jobs: jobs, employeeId: employeeId);
}
