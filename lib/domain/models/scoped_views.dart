/// Role-scoped read-only projection models (Stage 1.2).
///
/// Ensures Production Supervisors and Quality Supervisors NEVER receive
/// financial fields (piece rates, INR earnings, group %, labour cost) inside
/// their dashboard datasets, reports, batches, or exports.
library;

import '../../domain/entities/entities.dart';

/// Quantity-only production job view for Production Supervisors.
/// Intentionally contains ZERO monetary fields, rate snapshots, or group %.
class QuantityOnlyJobView {
  const QuantityOnlyJobView({
    required this.jobId,
    required this.jobCode,
    required this.buId,
    required this.batchId,
    required this.displayBatchNumber,
    required this.employeeCode,
    required this.employeeName,
    required this.machineNumber,
    required this.partNumber,
    required this.partName,
    required this.operationName,
    required this.setupCode,
    required this.shiftType,
    required this.shiftDate,
    required this.startedAt,
    required this.isGroup,
    required this.status,
    required this.fpiStatus,
    required this.totalQty,
    required this.rejectedQty,
    required this.reworkQty,
    required this.acceptedQty,
    this.remarks,
    this.returnReason,
    this.exceptionFlags = const [],
  });

  factory QuantityOnlyJobView.fromJob(ProductionJob job) => QuantityOnlyJobView(
        jobId: job.id,
        jobCode: job.jobCode,
        buId: job.buId,
        batchId: job.batchId,
        displayBatchNumber: job.displayBatchNumber,
        employeeCode: job.employeeCode,
        employeeName: job.employeeName,
        machineNumber: job.machineNumber,
        partNumber: job.partNumber,
        partName: job.partName,
        operationName: job.operationName,
        setupCode: job.setupCode,
        shiftType: job.shiftType,
        shiftDate: job.shiftDate,
        startedAt: job.startedAt,
        isGroup: job.isGroup,
        status: job.status,
        fpiStatus: job.fpiStatus,
        totalQty: job.totalQty,
        rejectedQty: job.rejectedQty,
        reworkQty: job.reworkQty,
        acceptedQty: job.acceptedQty,
        remarks: job.remarks,
        returnReason: job.returnReason,
        exceptionFlags: job.exceptionFlags,
      );

  final String jobId;
  final String jobCode;
  final String buId;
  final String batchId;
  final String displayBatchNumber;
  final String employeeCode;
  final String employeeName;
  final String machineNumber;
  final String partNumber;
  final String partName;
  final String operationName;
  final String setupCode;
  final ShiftType shiftType;
  final DateTime shiftDate;
  final DateTime startedAt;
  final bool isGroup;
  final JobStatus status;
  final FpiStatus fpiStatus;
  final int totalQty;
  final int rejectedQty;
  final int reworkQty;
  final int acceptedQty;
  final String? remarks;
  final String? returnReason;
  final List<String> exceptionFlags;

  /// Safe CSV/export row containing zero financial columns.
  Map<String, Object?> toSafeExportRow() => {
        'job_code': jobCode,
        'batch_number': displayBatchNumber,
        'employee_code': employeeCode,
        'employee_name': employeeName,
        'machine': machineNumber,
        'part_number': partNumber,
        'operation': operationName,
        'total_qty': totalQty,
        'accepted_qty': acceptedQty,
        'rejected_qty': rejectedQty,
        'rework_qty': reworkQty,
        'status': status.label,
        'fpi_status': fpiStatus.label,
      };
}

/// Quality-only inspection view for Quality Supervisors.
/// Intentionally contains ZERO monetary fields, rates, or qty-approval flags.
class QualityInspectionView {
  const QualityInspectionView({
    required this.report,
    required this.waitingMinutes,
    required this.ctqFailureCount,
    required this.affectedQty,
    required this.rejectedQty,
    required this.reworkQty,
    this.previousAttempts = const [],
  });

  final InspectionReport report;
  final int waitingMinutes;
  final int ctqFailureCount;
  final int affectedQty;
  final int rejectedQty;
  final int reworkQty;
  final List<InspectionReport> previousAttempts;

  /// Safe CSV/export row containing zero financial columns.
  Map<String, Object?> toSafeExportRow() => {
        'report_code': report.reportCode,
        'batch_number': report.displayBatchNumber,
        'attempt_no': report.attemptNo,
        'machine': report.machineNumber,
        'part_number': report.partNumber,
        'operation': report.operationName,
        'setup_code': report.setupCode,
        'drawing_revision': report.drawingRevision,
        'status': report.status.label,
        'has_ng': report.hasNg,
        'ctq_failures': ctqFailureCount,
        'affected_qty': affectedQty,
      };
}
