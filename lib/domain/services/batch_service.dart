import 'package:uuid/uuid.dart';

import '../../core/utils/formatters.dart';
import '../entities/entities.dart';

/// Batch creation, compatibility validation, and closure rules (Stage 1.2).
///
/// UPDATED PHASE 1 REQUIREMENT:
/// Every NEW production batch ALWAYS requires a fresh First Piece Inspection,
/// even when the machine setup remains unchanged.
class BatchService {
  const BatchService._();

  static const _uuid = Uuid();

  /// Generate a globally unique internal batch ID (collision-safe offline).
  static String generateInternalBatchId() => _uuid.v4();

  /// Generate a human-readable display batch number (e.g., B-20261222-0001).
  static String formatDisplayBatchNumber({
    required DateTime operationalDate,
    required int sequenceNumber,
  }) {
    final y = operationalDate.year.toString();
    final m = operationalDate.month.toString().padLeft(2, '0');
    final d = operationalDate.day.toString().padLeft(2, '0');
    final seq = sequenceNumber.toString().padLeft(4, '0');
    return 'B-$y$m$d-$seq';
  }

  /// Create a new batch record. ALWAYS sets inspectionStatus = notSubmitted
  /// because every new batch mandates a fresh FPI.
  static ProductionBatch createNewBatch({
    required DateTime now,
    required DateTime operationalDate,
    required int sequenceNumber,
    required BusinessUnit bu,
    required MachineItem machine,
    required PartItem part,
    required OperationItem operation,
    required String setupCode,
    required String templateRevision,
    required Employee createdBy,
    String? customDisplayNumber,
  }) {
    return ProductionBatch(
      id: generateInternalBatchId(),
      displayBatchNumber: customDisplayNumber ??
          formatDisplayBatchNumber(
            operationalDate: operationalDate,
            sequenceNumber: sequenceNumber,
          ),
      buId: bu.id,
      machineId: machine.id,
      machineNumber: machine.machineNumber,
      partId: part.id,
      partNumber: part.partNumber,
      operationId: operation.id,
      operationName: operation.name,
      setupCode: setupCode,
      drawingRevision: part.drawingRevision,
      templateRevision: templateRevision,
      createdAt: now,
      createdByEmployeeId: createdBy.id,
      createdByName: createdBy.name,
      status: BatchStatus.open,
      inspectionStatus: FpiStatus.notSubmitted, // Fresh FPI ALWAYS required!
    );
  }

  /// Check whether an existing batch is compatible to continue for the selected
  /// BU, machine, part, operation, drawing revision, and setup.
  static bool isCompatibleForContinuation({
    required ProductionBatch batch,
    required String buId,
    required String machineId,
    required String partId,
    required String operationId,
    required String drawingRevision,
    String? setupCode,
  }) {
    if (batch.status == BatchStatus.closed) return false;
    if (batch.buId != buId) return false;
    if (batch.machineId != machineId) return false;
    if (batch.partId != partId) return false;
    if (batch.operationId != operationId) return false;
    if (batch.drawingRevision != drawingRevision) return false;
    if (setupCode != null && batch.setupCode != setupCode) return false;
    return true;
  }

  /// Filter only eligible existing batches for continuation.
  static List<ProductionBatch> eligibleBatches({
    required Iterable<ProductionBatch> allBatches,
    required String buId,
    required String machineId,
    required String partId,
    required String operationId,
    required String drawingRevision,
    String? setupCode,
  }) =>
      allBatches
          .where((b) => isCompatibleForContinuation(
                batch: b,
                buId: buId,
                machineId: machineId,
                partId: partId,
                operationId: operationId,
                drawingRevision: drawingRevision,
                setupCode: setupCode,
              ))
          .toList(growable: false);

  /// Determine if starting a NEW batch on this setup should be blocked due to
  /// an unresolved Quality Hold on the same affected setup (anti-bypass rule).
  static ProductionBatch? findUnresolvedHoldOnSetup({
    required Iterable<ProductionBatch> allBatches,
    required String machineId,
    required String setupCode,
  }) =>
      allBatches
          .where((b) =>
              b.machineId == machineId &&
              b.setupCode == setupCode &&
              (b.status == BatchStatus.qualityHold ||
                  b.inspectionStatus == FpiStatus.qualityHold ||
                  b.inspectionStatus == FpiStatus.rejected))
          .firstOrNull;

  /// Determine FPI status required when starting a production job.
  /// - New Batch -> ALWAYS `FpiStatus.notSubmitted` (fresh FPI required!).
  /// - Existing Batch -> preserves its current inspection status (so shift or
  ///   operator change on an approved batch does NOT repeat FPI).
  static FpiStatus initialFpiStatusForJob({
    required bool isNewBatch,
    required bool operationRequiresInspection,
    ProductionBatch? existingBatch,
  }) {
    if (!operationRequiresInspection) return FpiStatus.approved;
    if (isNewBatch) return FpiStatus.notSubmitted;
    return existingBatch?.inspectionStatus ?? FpiStatus.notSubmitted;
  }

  /// Validate whether a batch can be closed.
  /// Blocks closure if any other active production job still depends on it.
  static String? validateBatchClosure({
    required ProductionBatch batch,
    required Iterable<ProductionJob> allJobs,
    required String closingJobId,
  }) {
    if (batch.status == BatchStatus.closed) {
      return 'Batch ${batch.displayBatchNumber} is already closed.';
    }
    final otherActive = allJobs.where((j) =>
        j.batchId == batch.id &&
        j.id != closingJobId &&
        j.status == JobStatus.active);
    if (otherActive.isNotEmpty) {
      final machines = otherActive.map((j) => j.machineNumber).join(', ');
      return 'Cannot close batch ${batch.displayBatchNumber}: another active job is still running ($machines). Complete or hand over active jobs first.';
    }
    return null;
  }

  /// Human-readable timestamp helper for batch audit displays.
  static String formatBatchCreatedAt(DateTime dt) =>
      AppFormatters.dateTimeIst(dt);
}
