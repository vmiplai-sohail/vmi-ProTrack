/// Abstract repository contracts separating Flutter UI from persistence.
///
/// Implementations live in `lib/data/repositories/`:
/// - `demo_repositories.dart`: In-memory adapter wrapping Stage 1.3 DemoState.
/// - `supabase_repositories.dart`: PostgreSQL / PostgREST / RPC / Edge Function adapters.
library;

import '../entities/entities.dart';
import '../models/scoped_views.dart';
import '../../data/demo/demo_state.dart';

class RepositoryFailure implements Exception {
  const RepositoryFailure(this.message, {this.code});
  final String message;
  final String? code;

  @override
  String toString() =>
      code == null ? 'RepositoryFailure: $message' : 'RepositoryFailure($code): $message';
}

abstract class AuthRepository {
  Future<void> signOut({String? sessionId, String reason});
  Future<Map<String, dynamic>> employeePinLogin({
    required String employeeCode,
    required String pin,
    required String deviceId,
    required String deviceSecret,
  });
  Future<void> adminResetEmployeePin({
    required String employeeId,
    required String newPin,
    required String reason,
  });
}

abstract class EmployeeRepository {
  Future<List<Employee>> listEmployees({String? businessUnitId});
  Future<Employee?> findById(String employeeId);
}

abstract class BusinessUnitRepository {
  Future<List<BusinessUnit>> listBusinessUnits({bool activeOnly = false});
  Future<void> setBusinessUnitActive({
    required String businessUnitId,
    required bool isActive,
    required String reason,
  });
}

abstract class MasterDataRepository {
  Future<List<Customer>> listCustomers();
  Future<List<PartItem>> listParts({String? searchQuery});
  Future<List<OperationItem>> listOperations({String? businessUnitId});
  Future<List<ProductionGroup>> listGroups({String? businessUnitId});
}

abstract class MachineRepository {
  Future<List<MachineItem>> listMachines({String? businessUnitId});
}

abstract class BatchRepository {
  Future<List<ProductionBatch>> listOpenCompatibleBatches({
    required String businessUnitId,
    required String machineId,
    required String partId,
    required String operationId,
  });
  Future<void> closeBatch(String batchId);
}

abstract class ProductionRepository {
  Future<List<QuantityOnlyJobView>> listSupervisorJobs({
    required String businessUnitId,
  });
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
  });
  Future<Map<String, dynamic>> submitProduction({
    required String idempotencyKey,
    required String jobId,
    required int totalQty,
    required int rejectedQty,
    required int reworkQty,
    String? remarks,
    bool closeBatch = false,
  });
  Future<Map<String, dynamic>> resubmitProduction({
    required String idempotencyKey,
    required String previousSubmissionId,
    required int totalQty,
    required int rejectedQty,
    required int reworkQty,
    String? remarks,
  });
  Future<void> performHandover({
    required String jobId,
    required String toEmployeeId,
    String? notes,
  });
}

abstract class InspectionRepository {
  Future<List<QualityInspectionView>> listQualityQueue({
    String? businessUnitId,
  });
  Future<Map<String, dynamic>> saveOrSubmitFpi({
    required String idempotencyKey,
    required String batchId,
    required String jobId,
    required bool submit,
    required List<Map<String, dynamic>> observations,
  });
  Future<Map<String, dynamic>> decideFpi({
    required String inspectionReportId,
    required String decision,
    String? remarks,
  });
  Future<void> recordQualityDisposition({
    required String qualityHoldId,
    required String disposition,
    required int affectedQty,
    required String remarks,
  });
  Future<void> releaseQualityHold({
    required String qualityHoldId,
    required String remarks,
  });
}

abstract class ApprovalRepository {
  Future<Map<String, dynamic>> approveProduction({
    required String submissionId,
    String? remarks,
  });
  Future<Map<String, dynamic>> returnProduction({
    required String submissionId,
    required String remarks,
  });
}

abstract class EarningsRepository {
  Future<List<Map<String, dynamic>>> fetchOwnEarnings();
  Future<List<Map<String, dynamic>>> fetchOperationalFinancialSummary({
    String? businessUnitId,
    DateTime? shiftDate,
  });
  Future<Map<String, dynamic>> closeEarningPeriod({
    required int year,
    required int month,
    required String reason,
  });
  Future<Map<String, dynamic>> reopenEarningPeriod({
    required int year,
    required int month,
    required String reason,
  });
  Future<Map<String, dynamic>> postAdjustment({
    required String originalTransactionId,
    required String adjustmentAmountRupees,
    required String reason,
  });
}

abstract class DeviceRepository {
  Future<List<RegisteredDevice>> listDevices();
  Future<Map<String, dynamic>> enrollDevice({
    required String inviteToken,
    required String appVersion,
  });
}

abstract class AuditRepository {
  Future<List<AuditEntry>> listAuditEntries({int limit = 100});
}
