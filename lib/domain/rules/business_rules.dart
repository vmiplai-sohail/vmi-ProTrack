import '../../core/utils/formatters.dart';
import '../entities/entities.dart';

/// Pure deterministic domain business rules for VMIPL ProTrack (Stage 1.2).
/// Mirrors planned PostgreSQL server-side atomic RPC logic.
class BusinessRules {
  const BusinessRules._();

  /// Validate production submission quantities.
  /// Returns null if valid, or a clear error message if invalid.
  static String? validateQuantities({
    required int totalQty,
    required int rejectedQty,
    required int reworkQty,
  }) {
    if (totalQty < 0 || rejectedQty < 0 || reworkQty < 0) {
      return 'Quantities cannot be negative.';
    }
    if (totalQty == 0) {
      return 'Total processed quantity must be greater than zero.';
    }
    if (rejectedQty + reworkQty > totalQty) {
      return 'Rejected + Rework ($rejectedQty + $reworkQty = ${rejectedQty + reworkQty}) cannot exceed Total Processed ($totalQty).';
    }
    return null;
  }

  /// Accepted = Total processed - Rejected - Rework (mutually exclusive).
  static int calculateAcceptedQty({
    required int totalQty,
    required int rejectedQty,
    required int reworkQty,
  }) {
    final err = validateQuantities(
      totalQty: totalQty,
      rejectedQty: rejectedQty,
      reworkQty: reworkQty,
    );
    if (err != null) throw ArgumentError(err);
    return totalQty - rejectedQty - reworkQty;
  }

  /// Individual piece-rate earnings in paise.
  /// Paid on TOTAL ORIGINAL PRODUCTION (including rejected qty).
  /// Additional rework piece-rate earnings = 0 INR.
  static int calculatePieceRateEarningsPaise({
    required int totalOriginalQty,
    required int ratePerPiecePaise,
    int reworkQty = 0,
  }) {
    if (totalOriginalQty < 0) {
      throw ArgumentError('Total original quantity cannot be negative.');
    }
    if (ratePerPiecePaise <= 0) {
      throw ArgumentError('Piece rate must be greater than zero.');
    }
    if (reworkQty < 0) {
      throw ArgumentError('Rework quantity cannot be negative.');
    }
    return totalOriginalQty * ratePerPiecePaise;
  }

  /// Validate group member percentage distribution (must equal exactly 100%).
  static String? validateGroupDistribution(
    List<GroupMemberAllocation> members,
  ) {
    if (members.isEmpty) {
      return 'Group must contain at least one employee.';
    }
    final seen = <String>{};
    var sumBps = 0;
    for (final m in members) {
      if (m.percentageBps <= 0 || m.percentageBps > 10000) {
        return 'Invalid percentage for ${m.employeeName}.';
      }
      if (!seen.add(m.employeeId)) {
        return 'Duplicate employee ${m.employeeCode} in group revision.';
      }
      sumBps += m.percentageBps;
    }
    if (sumBps != 10000) {
      return 'Group percentages must total exactly 100% (currently ${AppFormatters.percentageFromBps(sumBps)}).';
    }
    return null;
  }

  /// Deterministic largest-remainder paise distribution for group earnings.
  static Map<String, int> distributeGroupEarningsPaise({
    required int totalEarningsPaise,
    required List<GroupMemberAllocation> members,
  }) {
    final err = validateGroupDistribution(members);
    if (err != null) throw ArgumentError(err);

    final sorted = [...members]
      ..sort((a, b) => a.employeeCode.compareTo(b.employeeCode));

    final floors = <String, int>{};
    final remainders = <({String id, String code, int rem})>[];
    var floorSum = 0;

    for (final m in sorted) {
      final rawNumerator = totalEarningsPaise * m.percentageBps;
      final floorShare = rawNumerator ~/ 10000;
      final rem = rawNumerator % 10000;
      floors[m.employeeId] = floorShare;
      remainders.add((id: m.employeeId, code: m.employeeCode, rem: rem));
      floorSum += floorShare;
    }

    final leftover = totalEarningsPaise - floorSum;
    remainders.sort((a, b) {
      final byRem = b.rem.compareTo(a.rem);
      if (byRem != 0) return byRem;
      return a.code.compareTo(b.code);
    });

    for (var i = 0; i < leftover; i++) {
      final id = remainders[i].id;
      floors[id] = floors[id]! + 1;
    }

    return floors;
  }

  /// Inclusive numeric tolerance evaluation (default FPI rule).
  static bool evaluateNumericTolerance({
    required double nominal,
    required double lowerTolerance,
    required double upperTolerance,
    required double actual,
    bool inclusiveBounds = true,
  }) {
    const eps = 1e-9;
    final minVal = nominal + lowerTolerance;
    final maxVal = nominal + upperTolerance;
    if (inclusiveBounds) {
      return actual >= minVal - eps && actual <= maxVal + eps;
    }
    return actual > minVal + eps && actual < maxVal - eps;
  }

  /// Strict FPI approval gate (Stage 1.2).
  /// Returns null if the inspection CAN be approved, or a clear refusal reason.
  static String? validateFpiApproval(InspectionReport report) {
    if (report.status == FpiStatus.approved) {
      return 'Inspection attempt is already approved (duplicate approval prevented).';
    }
    if (report.status == FpiStatus.rejected) {
      return 'Rejected inspection attempt cannot be approved; perform reinspection instead.';
    }
    if (report.batchId.isEmpty || report.setupCode.isEmpty) {
      return 'Valid batch and setup references are required before approval.';
    }
    if (report.templateRevision.isEmpty) {
      return 'Applicable FPI template revision is required.';
    }
    if (!report.isComplete) {
      return 'Cannot approve an incomplete inspection — complete all mandatory observations.';
    }
    if (report.hasMandatoryNg) {
      final failed = report.failedObservations.first;
      return 'Cannot approve FPI: mandatory parameter "${failed.param.name}" is NG.';
    }
    if (report.status != FpiStatus.pendingQualityApproval) {
      return 'Only a valid pending inspection can be approved (current: ${report.status.label}).';
    }
    return null;
  }

  /// Determine IST ShiftType and operational shift-start DateTime (midnight normalized).
  /// Day Shift: 08:00 AM – 07:59:59 PM IST.
  /// Night Shift: 08:00 PM – 07:59:59 AM next day IST (dated to shift start day).
  static ({ShiftType shift, DateTime operationalDate}) resolveIstShift(
    DateTime instant,
  ) {
    final ist = AppFormatters.toIstWallClock(instant);
    final hour = ist.hour;
    if (hour >= 8 && hour < 20) {
      return (
        shift: ShiftType.day,
        operationalDate: DateTime(ist.year, ist.month, ist.day),
      );
    }
    final opDate = hour >= 20
        ? DateTime(ist.year, ist.month, ist.day)
        : DateTime(ist.year, ist.month, ist.day - 1);
    return (shift: ShiftType.night, operationalDate: opDate);
  }

  /// Normalize any DateTime to pure calendar date (year, month, day).
  static DateTime dateOnly(DateTime dt) => DateTime(dt.year, dt.month, dt.day);

  /// Determine if a job can legally finalize earnings to Approved.
  static bool canFinalizeEarnings({
    required bool supervisorApproved,
    required bool qualityCleared,
    required bool hasQualityHold,
    required bool hasValidRate,
    required bool hasValidGroup,
    required bool hasSyncConflict,
    required bool isPeriodOpen,
  }) =>
      supervisorApproved &&
      qualityCleared &&
      !hasQualityHold &&
      hasValidRate &&
      hasValidGroup &&
      !hasSyncConflict &&
      isPeriodOpen;

  static bool canStartJobOnBusinessUnit(BusinessUnit bu) => bu.isActive;

  /// Machine-level production ownership check (Stage 1.3).
  /// One physical machine activity must have ONE authoritative active job.
  /// Different machines operated simultaneously by the same employee are allowed.
  static ProductionJob? findConflictingActiveJobOnMachine({
    required Iterable<ProductionJob> allJobs,
    required String machineId,
  }) =>
      allJobs
          .where((j) =>
              j.machineId == machineId &&
              (j.status == JobStatus.active || j.status == JobStatus.onHold))
          .firstOrNull;

  /// Count unique active individual workers across active jobs.
  /// Group jobs contribute all their member employee IDs (never counted as 1 person).
  static int countUniqueActiveWorkers(Iterable<ProductionJob> jobs) {
    final ids = <String>{};
    for (final j in jobs) {
      if (j.status != JobStatus.active && j.status != JobStatus.onHold) {
        continue;
      }
      if (j.isGroup && j.groupMembers.isNotEmpty) {
        for (final m in j.groupMembers) {
          ids.add(m.employeeId);
        }
      } else {
        ids.add(j.employeeId);
      }
    }
    return ids.length;
  }

  /// Physical production total (never multiply by group member count).
  static int aggregatePhysicalProduction(Iterable<ProductionJob> jobs) =>
      jobs.fold<int>(0, (sum, j) => sum + j.totalQty);
}
