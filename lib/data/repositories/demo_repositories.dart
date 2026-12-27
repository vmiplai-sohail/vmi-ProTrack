/// In-memory Demo repository adapters wrapping Stage 1.3 [DemoAppState].
/// Preserves 100% of existing demonstration workflows and 60 automated tests.
library;

import '../../domain/entities/entities.dart';
import '../../domain/models/scoped_views.dart';
import '../../domain/repositories/repositories.dart';
import '../../domain/rules/business_rules.dart';
import '../demo/demo_state.dart';

class DemoAuthRepository implements AuthRepository {
  DemoAuthRepository(this._readState, this._notifier);
  final DemoAppState Function() _readState;
  final DemoAppNotifier _notifier;

  @override
  Future<void> signOut({String? sessionId, String reason = 'manual_logout'}) async {
    final s = _readState().session;
    if (s != null && s.isManagement) {
      _notifier.logoutManagement();
    } else {
      _notifier.logoutEmployee();
    }
  }

  @override
  Future<Map<String, dynamic>> employeePinLogin({
    required String employeeCode,
    required String pin,
    required String deviceId,
    required String deviceSecret,
  }) async {
    final ok = _notifier.loginEmployee(employeeCode, pin);
    if (!ok) {
      throw const RepositoryFailure('Invalid employee code or PIN', code: '401');
    }
    final emp = _readState().activeEmployee!;
    return {
      'mode': 'demo',
      'employee_id': emp.id,
      'employee_code': emp.code,
      'full_name': emp.name,
    };
  }

  @override
  Future<void> adminResetEmployeePin({
    required String employeeId,
    required String newPin,
    required String reason,
  }) async {
    if (newPin.length != 4 || reason.trim().isEmpty) {
      throw const RepositoryFailure('4-digit PIN and reason are required');
    }
  }
}

class DemoEmployeeRepository implements EmployeeRepository {
  DemoEmployeeRepository(this._readState);
  final DemoAppState Function() _readState;

  @override
  Future<List<Employee>> listEmployees({String? businessUnitId}) async {
    final all = _readState().employees;
    if (businessUnitId == null) return all;
    return all
        .where((e) => e.authorizedBuIds.contains(businessUnitId))
        .toList();
  }

  @override
  Future<Employee?> findById(String employeeId) async {
    return _readState()
        .employees
        .where((e) => e.id == employeeId)
        .firstOrNull;
  }
}

class DemoBusinessUnitRepository implements BusinessUnitRepository {
  DemoBusinessUnitRepository(this._readState, this._notifier);
  final DemoAppState Function() _readState;
  final DemoAppNotifier _notifier;

  @override
  Future<List<BusinessUnit>> listBusinessUnits({bool activeOnly = false}) async {
    final all = _readState().businessUnits;
    return activeOnly ? all.where((b) => b.isActive).toList() : all;
  }

  @override
  Future<void> setBusinessUnitActive({
    required String businessUnitId,
    required bool isActive,
    required String reason,
  }) async {
    final bu = _readState().buById(businessUnitId);
    if (bu == null) throw const RepositoryFailure('Business unit not found');
    final ok = _notifier.toggleBusinessUnit(bu, activate: isActive);
    if (!ok) {
      throw const RepositoryFailure('Cannot change business unit status');
    }
  }
}

class DemoMasterDataRepository implements MasterDataRepository {
  DemoMasterDataRepository(this._readState);
  final DemoAppState Function() _readState;

  @override
  Future<List<Customer>> listCustomers() async => _readState().customers;

  @override
  Future<List<PartItem>> listParts({String? searchQuery}) async {
    final all = _readState().parts;
    final q = (searchQuery ?? '').trim().toLowerCase();
    if (q.isEmpty) return all;
    return all
        .where((p) =>
            p.partNumber.toLowerCase().contains(q) ||
            p.partName.toLowerCase().contains(q) ||
            p.customerName.toLowerCase().contains(q))
        .toList();
  }

  @override
  Future<List<OperationItem>> listOperations({String? businessUnitId}) async {
    final all = _readState().operations;
    if (businessUnitId == null) return all;
    return all.where((o) => o.buId == businessUnitId).toList();
  }

  @override
  Future<List<ProductionGroup>> listGroups({String? businessUnitId}) async {
    final all = _readState().groups;
    if (businessUnitId == null) return all;
    return all.where((g) => g.buId == businessUnitId).toList();
  }
}

class DemoMachineRepository implements MachineRepository {
  DemoMachineRepository(this._readState);
  final DemoAppState Function() _readState;

  @override
  Future<List<MachineItem>> listMachines({String? businessUnitId}) async {
    final all = _readState().machines;
    if (businessUnitId == null) return all;
    return all.where((m) => m.buId == businessUnitId).toList();
  }
}

class DemoBatchRepository implements BatchRepository {
  DemoBatchRepository(this._readState);
  final DemoAppState Function() _readState;

  @override
  Future<List<ProductionBatch>> listOpenCompatibleBatches({
    required String businessUnitId,
    required String machineId,
    required String partId,
    required String operationId,
  }) async {
    return _readState()
        .batches
        .where((b) =>
            b.buId == businessUnitId &&
            b.machineId == machineId &&
            b.partId == partId &&
            b.operationId == operationId &&
            b.status != BatchStatus.closed)
        .toList();
  }

  @override
  Future<void> closeBatch(String batchId) async {
    throw const RepositoryFailure(
      'Standalone batch closure RPC requires Supabase backend mode; in DEMO close via production completion.',
    );
  }
}

class DemoProductionRepository implements ProductionRepository {
  DemoProductionRepository(this._readState, this._notifier);
  final DemoAppState Function() _readState;
  final DemoAppNotifier _notifier;

  @override
  Future<List<QuantityOnlyJobView>> listSupervisorJobs({
    required String businessUnitId,
  }) async {
    return _readState()
        .jobs
        .where((j) => j.buId == businessUnitId)
        .map(QuantityOnlyJobView.fromJob)
        .toList();
  }

  @override
  Future<Map<String, dynamic>> startProductionJob({
    required String idempotencyKey,
    required String businessUnitId,
    required String machineId,
    required String partId,
    required String operationId,
    required String jobType,
    required String batchMode,
    required String clientBatchId,
    String? groupId,
    String? setupId,
    String? newSetupReason,
  }) async {
    final s = _readState();
    final bu = s.buById(businessUnitId);
    final part = s.parts.where((p) => p.id == partId).firstOrNull;
    final op = s.operations.where((o) => o.id == operationId).firstOrNull;
    final machine = s.machines.where((m) => m.id == machineId).firstOrNull;
    if (bu == null || part == null || op == null || machine == null) {
      throw const RepositoryFailure('Invalid BU, part, operation, or machine');
    }
    final group = groupId == null
        ? null
        : s.groups.where((g) => g.id == groupId).firstOrNull;
    final existingBatch = batchMode == 'continue_batch'
        ? s.batches.where((b) => b.id == clientBatchId).firstOrNull
        : null;
    try {
      final job = _notifier.startProductionJob(
        bu: bu,
        part: part,
        operation: op,
        machine: machine,
        isGroup: jobType == 'group',
        group: group,
        isNewBatch: batchMode == 'new_batch',
        existingBatch: existingBatch,
        isNewSetup: newSetupReason != null,
      );
      return {
        'job_id': job.id,
        'job_code': job.jobCode,
        'batch_id': job.batchId,
        'mode': 'demo',
        'idempotency_key': idempotencyKey,
      };
    } catch (e) {
      throw RepositoryFailure(e.toString());
    }
  }

  @override
  Future<Map<String, dynamic>> submitProduction({
    required String idempotencyKey,
    required String jobId,
    required int totalQty,
    required int rejectedQty,
    required int reworkQty,
    String? remarks,
    bool closeBatch = false,
  }) async {
    final job = _readState().jobs.where((j) => j.id == jobId).firstOrNull;
    if (job == null) throw const RepositoryFailure('Job not found');
    final err = _notifier.submitProductionCompletion(
      job: job,
      totalQty: totalQty,
      rejectedQty: rejectedQty,
      reworkQty: reworkQty,
      closeBatch: closeBatch,
      remarks: remarks,
    );
    if (err != null) throw RepositoryFailure(err);
    return {'status': 'submitted', 'mode': 'demo', 'idempotency_key': idempotencyKey};
  }

  @override
  Future<Map<String, dynamic>> resubmitProduction({
    required String idempotencyKey,
    required String previousSubmissionId,
    required int totalQty,
    required int rejectedQty,
    required int reworkQty,
    String? remarks,
  }) =>
      submitProduction(
        idempotencyKey: idempotencyKey,
        jobId: previousSubmissionId,
        totalQty: totalQty,
        rejectedQty: rejectedQty,
        reworkQty: reworkQty,
        remarks: remarks,
      );

  @override
  Future<void> performHandover({
    required String jobId,
    required String toEmployeeId,
    String? notes,
  }) async {
    throw const RepositoryFailure(
      'Shift handover RPC requires Supabase backend mode (Stage 2+).',
    );
  }
}

class DemoInspectionRepository implements InspectionRepository {
  DemoInspectionRepository(this._readState, this._notifier);
  final DemoAppState Function() _readState;
  final DemoAppNotifier _notifier;

  @override
  Future<List<QualityInspectionView>> listQualityQueue({
    String? businessUnitId,
  }) async {
    final s = _readState();
    return s.inspections
        .where((i) => businessUnitId == null || i.buId == businessUnitId)
        .map((i) {
      final job = s.jobs.where((j) => j.id == i.jobId).firstOrNull;
      return QualityInspectionView(
        report: i,
        waitingMinutes: DateTime.now().difference(i.submittedAt).inMinutes,
        ctqFailureCount: i.observations.where((o) => o.param.isCtq && o.isOk == false).length,
        affectedQty: job?.totalQty ?? 0,
        rejectedQty: job?.rejectedQty ?? 0,
        reworkQty: job?.reworkQty ?? 0,
      );
    }).toList();
  }

  @override
  Future<Map<String, dynamic>> saveOrSubmitFpi({
    required String idempotencyKey,
    required String batchId,
    required String jobId,
    required bool submit,
    required List<Map<String, dynamic>> observations,
  }) async {
    return {'status': submit ? 'submitted' : 'draft', 'mode': 'demo'};
  }

  @override
  Future<Map<String, dynamic>> decideFpi({
    required String inspectionReportId,
    required String decision,
    String? remarks,
  }) async {
    final report = _readState()
        .inspections
        .where((r) => r.id == inspectionReportId)
        .firstOrNull;
    if (report == null) throw const RepositoryFailure('Inspection not found');
    final fpiDecision = switch (decision) {
      'approved' => FpiStatus.approved,
      'rejected' => FpiStatus.rejected,
      _ => FpiStatus.reinspectionRequired,
    };
    final ok = _notifier.decideInspection(
      report: report,
      decision: fpiDecision,
      remarks: remarks ?? '',
    );
    if (!ok) {
      throw const RepositoryFailure('Inspection decision blocked by business rule or permission');
    }
    return {'decision': decision, 'mode': 'demo'};
  }

  @override
  Future<void> recordQualityDisposition({
    required String qualityHoldId,
    required String disposition,
    required int affectedQty,
    required String remarks,
  }) async {}

  @override
  Future<void> releaseQualityHold({
    required String qualityHoldId,
    required String remarks,
  }) async {}
}

class DemoApprovalRepository implements ApprovalRepository {
  DemoApprovalRepository(this._notifier);
  final DemoAppNotifier _notifier;

  @override
  Future<Map<String, dynamic>> approveProduction({
    required String submissionId,
    String? remarks,
  }) async {
    final ok = _notifier.approveProductionJobById(submissionId);
    if (!ok) throw const RepositoryFailure('Production approval denied or already decided');
    return {'decision': 'approved', 'mode': 'demo'};
  }

  @override
  Future<Map<String, dynamic>> returnProduction({
    required String submissionId,
    required String remarks,
  }) async {
    final ok = _notifier.returnProductionJobById(submissionId, remarks);
    if (!ok) throw const RepositoryFailure('Production return denied or remarks missing');
    return {'decision': 'returned', 'mode': 'demo'};
  }
}

class DemoEarningsRepository implements EarningsRepository {
  DemoEarningsRepository(this._readState);
  final DemoAppState Function() _readState;

  @override
  Future<List<Map<String, dynamic>>> fetchOwnEarnings() async {
    final s = _readState();
    final emp = s.activeEmployee;
    if (emp == null) return const [];
    return s.jobs
        .where((j) =>
            j.employeeId == emp.id ||
            j.groupMembers.any((m) => m.employeeId == emp.id))
        .map((j) {
      final sharePaise = j.isGroup && j.groupMembers.isNotEmpty
          ? (BusinessRules.distributeGroupEarningsPaise(
              totalEarningsPaise: j.grossEarningsPaise,
              members: j.groupMembers,
            )[emp.id] ??
              0)
          : j.grossEarningsPaise;
      return {
        'job_id': j.id,
        'shift_date': j.shiftDate.toIso8601String(),
        'earnings_state': j.earningsState.name,
        'amount_paise': sharePaise,
      };
    }).toList();
  }

  @override
  Future<List<Map<String, dynamic>>> fetchOperationalFinancialSummary({
    String? businessUnitId,
    DateTime? shiftDate,
  }) async =>
      const [];

  @override
  Future<Map<String, dynamic>> closeEarningPeriod({
    required int year,
    required int month,
    required String reason,
  }) async =>
      {'mode': 'demo', 'status': 'simulated'};

  @override
  Future<Map<String, dynamic>> reopenEarningPeriod({
    required int year,
    required int month,
    required String reason,
  }) async =>
      {'mode': 'demo', 'status': 'simulated'};

  @override
  Future<Map<String, dynamic>> postAdjustment({
    required String originalTransactionId,
    required String adjustmentAmountRupees,
    required String reason,
  }) async =>
      {'mode': 'demo', 'status': 'simulated'};
}

class DemoDeviceRepository implements DeviceRepository {
  DemoDeviceRepository(this._readState);
  final DemoAppState Function() _readState;

  @override
  Future<List<RegisteredDevice>> listDevices() async => _readState().devices;

  @override
  Future<Map<String, dynamic>> enrollDevice({
    required String inviteToken,
    required String appVersion,
  }) async =>
      {'mode': 'demo', 'status': 'simulated'};
}

class DemoAuditRepository implements AuditRepository {
  DemoAuditRepository(this._readState);
  final DemoAppState Function() _readState;

  @override
  Future<List<AuditEntry>> listAuditEntries({int limit = 100}) async {
    return _readState().auditLog.take(limit).toList();
  }
}
