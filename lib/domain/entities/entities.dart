/// Core immutable domain entities for VMIPL ProTrack (Stage 1.2).
/// Monetary amounts use integer **paise** (1 INR = 100 paise).
/// Percentages use integer **basis points** (100 bps = 1%, 10000 bps = 100%).
/// Zero photography fields are required in Phase 1.
library;

enum UserRole {
  plantHead('Plant Head'),
  operationalHead('Operational Head'),
  productionSupervisor('Production Supervisor'),
  qualitySupervisor('Quality Supervisor'),
  inProcessInspection('In-Process Inspection'),
  employee('Employee');

  const UserRole(this.label);
  final String label;
}

enum ConnectionMode { online, offline, synchronizing, syncAttention }

enum ShiftType {
  day('DAY', 'Day Shift (08:00 AM – 08:00 PM)'),
  night('NIGHT', 'Night Shift (08:00 PM – 08:00 AM)');

  const ShiftType(this.code, this.label);
  final String code;
  final String label;
}

enum BatchStatus {
  open('open', 'Open'),
  qualityHold('quality_hold', 'Quality Hold'),
  closed('closed', 'Closed');

  const BatchStatus(this.key, this.label);
  final String key;
  final String label;
}

enum FpiStatus {
  notSubmitted('not_submitted', 'Not Started'),
  draft('draft', 'Draft'),
  pendingQualityApproval('pending_quality', 'Pending Approval'),
  approved('approved', 'Approved'),
  rejected('rejected', 'Rejected'),
  reinspectionRequired('reinspection_required', 'Reinspection Required'),
  qualityHold('quality_hold', 'Quality Hold');

  const FpiStatus(this.key, this.label);
  final String key;
  final String label;

  /// Status-dependent action label key for Employee UI.
  String get actionKey => switch (this) {
        FpiStatus.notSubmitted => 'start_fpi',
        FpiStatus.draft => 'continue_fpi',
        FpiStatus.pendingQualityApproval => 'view_submitted_fpi',
        FpiStatus.approved => 'view_approved_fpi',
        FpiStatus.rejected => 'view_rejection_reinspect',
        FpiStatus.reinspectionRequired => 'perform_reinspection',
        FpiStatus.qualityHold => 'view_quality_hold',
      };
}

enum JobStatus {
  active('active', 'Active'),
  submitted('submitted', 'Pending Approval'),
  returned('returned', 'Returned for Correction'),
  approved('approved', 'Approved'),
  onHold('quality_hold', 'Quality Hold');

  const JobStatus(this.key, this.label);
  final String key;
  final String label;
}

/// Unambiguous mutually exclusive reporting category for piece-rate earnings.
enum EarningsState {
  draft('Draft'),
  unpostedSubmission('Awaiting Verification (Unposted)'),
  pendingQualityApproval('Pending Quality Approval'),
  pendingProductionApproval('Pending Production Approval'),
  pendingBothApprovals('Pending Both Approvals'),
  qualityHold('Quality Hold'),
  returnedForCorrection('Returned for Correction'),
  approved('Approved'),
  adjusted('Adjusted'),
  periodLocked('Period Locked');

  const EarningsState(this.label);
  final String label;

  bool get isPending =>
      this == EarningsState.pendingQualityApproval ||
      this == EarningsState.pendingProductionApproval ||
      this == EarningsState.pendingBothApprovals;
}

/// Controllable business clock (injectable in automated tests; never hardcoded dates).
abstract class BusinessClock {
  DateTime now();
}

class SystemBusinessClock implements BusinessClock {
  const SystemBusinessClock();
  @override
  DateTime now() => DateTime.now();
}

class FixedBusinessClock implements BusinessClock {
  const FixedBusinessClock(this._fixed);
  final DateTime _fixed;
  @override
  DateTime now() => _fixed;
}

/// Lightweight internal production batch for quality inspection traceability.
/// Not an inventory or WIP tracking entity.
class ProductionBatch {
  const ProductionBatch({
    required this.id, // globally unique UUIDv4 (collision-safe offline)
    required this.displayBatchNumber, // e.g., B-20261222-0001
    required this.buId,
    required this.machineId,
    required this.machineNumber,
    required this.partId,
    required this.partNumber,
    required this.operationId,
    required this.operationName,
    required this.setupCode,
    required this.drawingRevision,
    required this.templateRevision,
    required this.createdAt,
    required this.createdByEmployeeId,
    required this.createdByName,
    required this.status,
    required this.inspectionStatus,
    this.associatedJobIds = const [],
    this.closedAt,
    this.closedBy,
  });

  final String id;
  final String displayBatchNumber;
  final String buId;
  final String machineId;
  final String machineNumber;
  final String partId;
  final String partNumber;
  final String operationId;
  final String operationName;
  final String setupCode;
  final String drawingRevision;
  final String templateRevision;
  final DateTime createdAt;
  final String createdByEmployeeId;
  final String createdByName;
  final BatchStatus status;
  final FpiStatus inspectionStatus;
  final List<String> associatedJobIds;
  final DateTime? closedAt;
  final String? closedBy;

  ProductionBatch copyWith({
    BatchStatus? status,
    FpiStatus? inspectionStatus,
    List<String>? associatedJobIds,
    DateTime? closedAt,
    String? closedBy,
  }) =>
      ProductionBatch(
        id: id,
        displayBatchNumber: displayBatchNumber,
        buId: buId,
        machineId: machineId,
        machineNumber: machineNumber,
        partId: partId,
        partNumber: partNumber,
        operationId: operationId,
        operationName: operationName,
        setupCode: setupCode,
        drawingRevision: drawingRevision,
        templateRevision: templateRevision,
        createdAt: createdAt,
        createdByEmployeeId: createdByEmployeeId,
        createdByName: createdByName,
        status: status ?? this.status,
        inspectionStatus: inspectionStatus ?? this.inspectionStatus,
        associatedJobIds: associatedJobIds ?? this.associatedJobIds,
        closedAt: closedAt ?? this.closedAt,
        closedBy: closedBy ?? this.closedBy,
      );
}

class BusinessUnit {
  const BusinessUnit({
    required this.id,
    required this.code,
    required this.name,
    required this.isActive,
    required this.openJobsCount,
    this.lastUpdatedLabel = 'Baseline Phase 1',
  });

  final String id;
  final String code;
  final String name;
  final bool isActive;
  final int openJobsCount;
  final String lastUpdatedLabel;

  BusinessUnit copyWith({
    bool? isActive,
    int? openJobsCount,
    String? lastUpdatedLabel,
  }) =>
      BusinessUnit(
        id: id,
        code: code,
        name: name,
        isActive: isActive ?? this.isActive,
        openJobsCount: openJobsCount ?? this.openJobsCount,
        lastUpdatedLabel: lastUpdatedLabel ?? this.lastUpdatedLabel,
      );
}

class Contractor {
  const Contractor({
    required this.id,
    required this.code,
    required this.name,
    required this.contactPerson,
    required this.isActive,
  });

  final String id;
  final String code;
  final String name;
  final String contactPerson;
  final bool isActive;
}

class Employee {
  const Employee({
    required this.id,
    required this.code,
    required this.name,
    required this.designation,
    required this.isContract,
    this.contractorId,
    required this.defaultBuId,
    required this.authorizedBuIds,
    required this.isActive,
  });

  final String id;
  final String code; // TEXT to preserve leading zeros
  final String name;
  final String designation;
  final bool isContract;
  final String? contractorId;
  final String defaultBuId;
  final List<String> authorizedBuIds;
  final bool isActive;
}

class Customer {
  const Customer({
    required this.id,
    required this.code,
    required this.name,
  });

  final String id;
  final String code;
  final String name;
}

class PartItem {
  const PartItem({
    required this.id,
    required this.partNumber,
    required this.partName,
    required this.customerId,
    required this.customerName,
    required this.drawingNumber,
    required this.drawingRevision,
    required this.isActive,
  });

  final String id;
  final String partNumber;
  final String partName;
  final String customerId;
  final String customerName;
  final String drawingNumber;
  final String drawingRevision;
  final bool isActive;
}

class OperationItem {
  const OperationItem({
    required this.id,
    required this.code,
    required this.name,
    required this.buId,
    required this.ratePaise,
    required this.rateRevisionNo,
    required this.inspectionRequired,
    this.standardCycleSec,
  });

  final String id;
  final String code;
  final String name;
  final String buId;
  final int ratePaise;
  final int rateRevisionNo;
  final bool inspectionRequired;
  final int? standardCycleSec;
}

class MachineItem {
  const MachineItem({
    required this.id,
    required this.machineNumber,
    required this.name,
    required this.buId,
    required this.machineType,
    required this.isActive,
    this.activeSetupCode,
    this.activeSetupPartId,
    this.activeSetupOpId,
    this.activeSetupApproved = false,
  });

  final String id;
  final String machineNumber;
  final String name;
  final String buId;
  final String machineType;
  final bool isActive;
  final String? activeSetupCode;
  final String? activeSetupPartId;
  final String? activeSetupOpId;
  final bool activeSetupApproved;
}

class GroupMemberAllocation {
  const GroupMemberAllocation({
    required this.employeeId,
    required this.employeeCode,
    required this.employeeName,
    required this.percentageBps,
  });

  final String employeeId;
  final String employeeCode;
  final String employeeName;
  final int percentageBps; // e.g., 5000 = 50.00%
}

class ProductionGroup {
  const ProductionGroup({
    required this.id,
    required this.code,
    required this.name,
    required this.buId,
    required this.members,
    required this.submitterEmployeeId,
    required this.isActive,
  });

  final String id;
  final String code;
  final String name;
  final String buId;
  final List<GroupMemberAllocation> members;
  final String submitterEmployeeId;
  final bool isActive;
}

class InspectionParamSpec {
  const InspectionParamSpec({
    required this.paramNo,
    required this.name,
    required this.observationType, // 'numeric' | 'ok_ng' | 'visual'
    this.balloonNo,
    this.nominal,
    this.lowerTol,
    this.upperTol,
    this.unit = 'mm',
    this.instrument = 'Digital Vernier',
    this.isCtq = false,
    this.isMandatory = true,
    this.decimalPrecision = 2,
  });

  final String paramNo;
  final String name;
  final String observationType;
  final String? balloonNo;
  final double? nominal;
  final double? lowerTol;
  final double? upperTol;
  final String unit;
  final String instrument;
  final bool isCtq;
  final bool isMandatory;
  final int decimalPrecision;

  double? get minValue =>
      (nominal != null && lowerTol != null) ? nominal! + lowerTol! : null;
  double? get maxValue =>
      (nominal != null && upperTol != null) ? nominal! + upperTol! : null;
}

class InspectionObservation {
  const InspectionObservation({
    required this.param,
    this.numericValue,
    this.choiceValue,
    this.isOk,
  });

  final InspectionParamSpec param;
  final double? numericValue;
  final String? choiceValue; // 'OK' | 'NG'
  final bool? isOk;

  bool get isCompleted => param.observationType == 'numeric'
      ? numericValue != null
      : choiceValue != null;

  /// Exact deviation from the nearest violated tolerance bound (null if OK).
  double? get deviationFromLimit {
    if (param.observationType != 'numeric' || numericValue == null) return null;
    final minV = param.minValue;
    final maxV = param.maxValue;
    if (minV != null && numericValue! < minV - 1e-9) {
      return numericValue! - minV; // negative -> undersize
    }
    if (maxV != null && numericValue! > maxV + 1e-9) {
      return numericValue! - maxV; // positive -> oversize
    }
    return null;
  }
}

class InspectionReport {
  const InspectionReport({
    required this.id,
    required this.reportCode,
    required this.jobId,
    required this.jobCode,
    required this.batchId,
    required this.displayBatchNumber,
    required this.setupCode,
    required this.employeeName,
    required this.employeeCode,
    required this.buId,
    required this.machineNumber,
    required this.partNumber,
    required this.partName,
    required this.customerName,
    required this.operationName,
    required this.drawingNumber,
    required this.drawingRevision,
    required this.templateRevision,
    required this.status,
    required this.observations,
    required this.submittedAt,
    this.hasNg = false,
    this.remarks,
    this.attemptNo = 1,
    this.previousAttemptId,
    this.decidedBy,
    this.decidedAt,
  });

  final String id;
  final String reportCode;
  final String jobId;
  final String jobCode;
  final String batchId;
  final String displayBatchNumber;
  final String setupCode;
  final String employeeName;
  final String employeeCode;
  final String buId;
  final String machineNumber;
  final String partNumber;
  final String partName;
  final String customerName;
  final String operationName;
  final String drawingNumber;
  final String drawingRevision;
  final String templateRevision;
  final FpiStatus status;
  final List<InspectionObservation> observations;
  final DateTime submittedAt;
  final bool hasNg;
  final String? remarks;
  final int attemptNo;
  final String? previousAttemptId;
  final String? decidedBy;
  final DateTime? decidedAt;

  bool get isApprovedReadOnly => status == FpiStatus.approved;
  bool get hasMandatoryNg => observations.any(
        (o) => o.param.isMandatory && o.isOk == false,
      );
  bool get isComplete => observations.every(
        (o) => !o.param.isMandatory || o.isCompleted,
      );
  List<InspectionObservation> get failedObservations =>
      observations.where((o) => o.isOk == false).toList();

  InspectionReport copyWith({
    FpiStatus? status,
    List<InspectionObservation>? observations,
    String? remarks,
    String? decidedBy,
    DateTime? decidedAt,
    bool? hasNg,
  }) =>
      InspectionReport(
        id: id,
        reportCode: reportCode,
        jobId: jobId,
        jobCode: jobCode,
        batchId: batchId,
        displayBatchNumber: displayBatchNumber,
        setupCode: setupCode,
        employeeName: employeeName,
        employeeCode: employeeCode,
        buId: buId,
        machineNumber: machineNumber,
        partNumber: partNumber,
        partName: partName,
        customerName: customerName,
        operationName: operationName,
        drawingNumber: drawingNumber,
        drawingRevision: drawingRevision,
        templateRevision: templateRevision,
        status: status ?? this.status,
        observations: observations ?? this.observations,
        submittedAt: submittedAt,
        hasNg: hasNg ?? this.hasNg,
        remarks: remarks ?? this.remarks,
        attemptNo: attemptNo,
        previousAttemptId: previousAttemptId,
        decidedBy: decidedBy ?? this.decidedBy,
        decidedAt: decidedAt ?? this.decidedAt,
      );
}

class ProductionJob {
  const ProductionJob({
    required this.id,
    required this.jobCode,
    required this.buId,
    required this.batchId,
    required this.displayBatchNumber,
    required this.employeeId,
    required this.employeeCode,
    required this.employeeName,
    required this.machineId,
    required this.machineNumber,
    required this.partId,
    required this.partNumber,
    required this.partName,
    required this.customerName,
    required this.operationId,
    required this.operationName,
    required this.drawingNumber,
    required this.drawingRevision,
    required this.ratePaiseSnapshot,
    required this.rateRevisionNo,
    required this.setupCode,
    required this.isNewSetup,
    required this.shiftType,
    required this.shiftDate,
    required this.startedAt,
    required this.isGroup,
    this.groupName,
    this.groupMembers = const [],
    required this.status,
    required this.fpiStatus,
    this.totalQty = 0,
    this.rejectedQty = 0,
    this.reworkQty = 0,
    this.submittedAt,
    this.remarks,
    this.returnReason,
    this.previousSubmittedQty,
    this.submissionVersion = 1,
    this.rejectionReason,
    this.exceptionFlags = const [],
    this.isOfflinePending = false,
    this.isPeriodLocked = false,
    this.isAdjusted = false,
    this.earningsStateOverride,
    this.grossEarningsPaiseOverride,
  });

  final String id;
  final String jobCode;
  final String buId;
  final String batchId;
  final String displayBatchNumber;
  final String employeeId;
  final String employeeCode;
  final String employeeName;
  final String machineId;
  final String machineNumber;
  final String partId;
  final String partNumber;
  final String partName;
  final String customerName;
  final String operationId;
  final String operationName;
  final String drawingNumber;
  final String drawingRevision;
  final int ratePaiseSnapshot;
  final int rateRevisionNo;
  final String setupCode;
  final bool isNewSetup;
  final ShiftType shiftType;
  final DateTime shiftDate; // Operational date (IST shift start date, normalized midnight)
  final DateTime startedAt;
  final bool isGroup;
  final String? groupName;
  final List<GroupMemberAllocation> groupMembers;
  final JobStatus status;
  final FpiStatus fpiStatus;
  final int totalQty;
  final int rejectedQty;
  final int reworkQty;
  final DateTime? submittedAt;
  final String? remarks;
  final String? returnReason;
  final int? previousSubmittedQty;
  final int submissionVersion;
  final String? rejectionReason;
  final List<String> exceptionFlags;
  final bool isOfflinePending;
  final bool isPeriodLocked;
  final bool isAdjusted;
  final EarningsState? earningsStateOverride;
  final int? grossEarningsPaiseOverride;

  int get acceptedQty => totalQty - rejectedQty - reworkQty;
  int get grossEarningsPaise =>
      grossEarningsPaiseOverride ?? (totalQty * ratePaiseSnapshot);

  bool get supervisorApproved => status == JobStatus.approved;
  bool get qualityCleared => fpiStatus == FpiStatus.approved;

  /// Single unambiguous mutually-exclusive reporting category.
  EarningsState get earningsState {
    if (earningsStateOverride != null) return earningsStateOverride!;
    if (isPeriodLocked) return EarningsState.periodLocked;
    if (status == JobStatus.returned) return EarningsState.returnedForCorrection;
    if (status == JobStatus.onHold ||
        fpiStatus == FpiStatus.rejected ||
        fpiStatus == FpiStatus.qualityHold) {
      return EarningsState.qualityHold;
    }
    if (status == JobStatus.approved && fpiStatus == FpiStatus.approved) {
      return isAdjusted ? EarningsState.adjusted : EarningsState.approved;
    }
    if (status == JobStatus.active) {
      return EarningsState.draft;
    }
    // Submitted / awaiting one or both approvals
    final needsSup = status == JobStatus.submitted;
    final needsQc = fpiStatus != FpiStatus.approved;
    if (needsSup && needsQc) return EarningsState.pendingBothApprovals;
    if (needsQc) return EarningsState.pendingQualityApproval;
    return EarningsState.pendingProductionApproval;
  }

  ProductionJob copyWith({
    JobStatus? status,
    FpiStatus? fpiStatus,
    int? totalQty,
    int? rejectedQty,
    int? reworkQty,
    DateTime? submittedAt,
    String? remarks,
    String? returnReason,
    int? previousSubmittedQty,
    int? submissionVersion,
    String? rejectionReason,
    List<String>? exceptionFlags,
    bool? isOfflinePending,
  }) =>
      ProductionJob(
        id: id,
        jobCode: jobCode,
        buId: buId,
        batchId: batchId,
        displayBatchNumber: displayBatchNumber,
        employeeId: employeeId,
        employeeCode: employeeCode,
        employeeName: employeeName,
        machineId: machineId,
        machineNumber: machineNumber,
        partId: partId,
        partNumber: partNumber,
        partName: partName,
        customerName: customerName,
        operationId: operationId,
        operationName: operationName,
        drawingNumber: drawingNumber,
        drawingRevision: drawingRevision,
        ratePaiseSnapshot: ratePaiseSnapshot,
        rateRevisionNo: rateRevisionNo,
        setupCode: setupCode,
        isNewSetup: isNewSetup,
        shiftType: shiftType,
        shiftDate: shiftDate,
        startedAt: startedAt,
        isGroup: isGroup,
        groupName: groupName,
        groupMembers: groupMembers,
        status: status ?? this.status,
        fpiStatus: fpiStatus ?? this.fpiStatus,
        totalQty: totalQty ?? this.totalQty,
        rejectedQty: rejectedQty ?? this.rejectedQty,
        reworkQty: reworkQty ?? this.reworkQty,
        submittedAt: submittedAt ?? this.submittedAt,
        remarks: remarks ?? this.remarks,
        returnReason: returnReason ?? this.returnReason,
        previousSubmittedQty: previousSubmittedQty ?? this.previousSubmittedQty,
        submissionVersion: submissionVersion ?? this.submissionVersion,
        rejectionReason: rejectionReason ?? this.rejectionReason,
        exceptionFlags: exceptionFlags ?? this.exceptionFlags,
        isOfflinePending: isOfflinePending ?? this.isOfflinePending,
        isPeriodLocked: isPeriodLocked,
        isAdjusted: isAdjusted,
      );
}

class RegisteredDevice {
  const RegisteredDevice({
    required this.id,
    required this.deviceCode,
    required this.deviceName,
    required this.buName,
    required this.status, // 'authorized' | 'pending' | 'revoked'
    required this.lastSyncLabel,
    required this.lastActiveLabel,
    required this.pendingSyncCount,
    required this.appVersion,
  });

  final String id;
  final String deviceCode;
  final String deviceName;
  final String buName;
  final String status;
  final String lastSyncLabel;
  final String lastActiveLabel;
  final int pendingSyncCount;
  final String appVersion;

  RegisteredDevice copyWith({String? status}) => RegisteredDevice(
        id: id,
        deviceCode: deviceCode,
        deviceName: deviceName,
        buName: buName,
        status: status ?? this.status,
        lastSyncLabel: lastSyncLabel,
        lastActiveLabel: lastActiveLabel,
        pendingSyncCount: pendingSyncCount,
        appVersion: appVersion,
      );
}
