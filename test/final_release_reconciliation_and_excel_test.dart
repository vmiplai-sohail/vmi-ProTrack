import 'package:flutter_test/flutter_test.dart';
import 'package:vmipl_protrack/domain/entities/entities.dart';
import 'package:vmipl_protrack/domain/services/earnings_aggregation_service.dart';
import 'package:vmipl_protrack/features/masters/final_master_excel.dart';
import 'package:vmipl_protrack/features/masters/master_data_service.dart';
import 'package:vmipl_protrack/features/masters/xlsx_engine.dart';

ProductionJob _job({
  required String id,
  required String empId,
  required int qty,
  required int ratePaise,
  required JobStatus status,
  required FpiStatus fpiStatus,
  EarningsState? override,
  int? grossOverride,
}) =>
    ProductionJob(
      id: id,
      jobCode: id,
      buId: 'BU-MAC',
      batchId: 'B-$id',
      displayBatchNumber: 'B-$id',
      employeeId: empId,
      employeeCode: '001',
      employeeName: 'Ramkumar',
      machineId: 'M1',
      machineNumber: 'CNC-01',
      partId: 'P1',
      partNumber: 'VM-4021-A',
      partName: 'Shaft',
      customerName: 'OEM',
      operationId: 'OP1',
      operationName: 'CNC Turning',
      drawingNumber: 'DRG-1',
      drawingRevision: 'R01',
      ratePaiseSnapshot: ratePaise,
      rateRevisionNo: 1,
      setupCode: 'S1',
      isNewSetup: false,
      shiftType: ShiftType.day,
      shiftDate: DateTime(2026, 12, 24),
      startedAt: DateTime(2026, 12, 24, 9),
      isGroup: false,
      status: status,
      fpiStatus: fpiStatus,
      totalQty: qty,
      earningsStateOverride: override,
      grossEarningsPaiseOverride: grossOverride,
    );

void main() {
  group('₹14,300 financial reconciliation regression', () {
    test('unposted submitted jobs never inflate ledger-backed pending totals', () {
      final jobs = [
        // Authoritative ledger-backed records matching VMIPL-ProTrack-Dev baseline
        _job(
          id: 'APP-1',
          empId: 'E1',
          qty: 1000,
          ratePaise: 1580,
          status: JobStatus.approved,
          fpiStatus: FpiStatus.approved,
          override: EarningsState.approved,
          grossOverride: 1580000, // ₹15,800
        ),
        _job(
          id: 'PSUP-1',
          empId: 'E1',
          qty: 250,
          ratePaise: 450,
          status: JobStatus.submitted,
          fpiStatus: FpiStatus.approved,
          override: EarningsState.pendingProductionApproval,
          grossOverride: 112500, // ₹1,125 (Ramkumar)
        ),
        _job(
          id: 'PSUP-2',
          empId: 'E4',
          qty: 246,
          ratePaise: 450,
          status: JobStatus.submitted,
          fpiStatus: FpiStatus.approved,
          override: EarningsState.pendingProductionApproval,
          grossOverride: 110700, // ₹1,107 (Sunil)
        ),
        _job(
          id: 'PQC-1',
          empId: 'E2',
          qty: 360,
          ratePaise: 450,
          status: JobStatus.submitted,
          fpiStatus: FpiStatus.pendingQualityApproval,
          override: EarningsState.pendingQualityApproval,
          grossOverride: 162000, // ₹1,620
        ),
        _job(
          id: 'HOLD-1',
          empId: 'E3',
          qty: 100,
          ratePaise: 780,
          status: JobStatus.onHold,
          fpiStatus: FpiStatus.qualityHold,
          override: EarningsState.qualityHold,
          grossOverride: 78000, // ₹780
        ),
        _job(
          id: 'RET-1',
          empId: 'E2',
          qty: 200,
          ratePaise: 450,
          status: JobStatus.returned,
          fpiStatus: FpiStatus.approved,
          override: EarningsState.returnedForCorrection,
          grossOverride: 90000, // ₹900
        ),
        // The exact 5 unposted submitted jobs summing to ₹14,300
        _job(
          id: 'JOB-20261224-3ed653',
          empId: 'E1',
          qty: 600,
          ratePaise: 525,
          status: JobStatus.submitted,
          fpiStatus: FpiStatus.notSubmitted,
          override: EarningsState.unpostedSubmission,
        ),
        _job(
          id: 'JOB-20261224-4893d2',
          empId: 'E1',
          qty: 200,
          ratePaise: 775,
          status: JobStatus.submitted,
          fpiStatus: FpiStatus.notSubmitted,
          override: EarningsState.unpostedSubmission,
        ),
        _job(
          id: 'JOB-20261224-abc006',
          empId: 'E1',
          qty: 700,
          ratePaise: 450,
          status: JobStatus.submitted,
          fpiStatus: FpiStatus.notSubmitted,
          override: EarningsState.unpostedSubmission,
        ),
        _job(
          id: 'JOB-20261224-0978b0',
          empId: 'E1',
          qty: 500,
          ratePaise: 1200,
          status: JobStatus.submitted,
          fpiStatus: FpiStatus.notSubmitted,
          override: EarningsState.unpostedSubmission,
        ),
        _job(
          id: 'DEMO-JOB-008',
          empId: 'E1',
          qty: 100,
          ratePaise: 450,
          status: JobStatus.submitted,
          fpiStatus: FpiStatus.approved,
          override: EarningsState.unpostedSubmission,
        ),
      ];

      final plant = EarningsAggregationService.summarize(jobs: jobs);
      expect(plant.approvedEarningsPaise, 1580000); // ₹15,800
      expect(plant.pendingEarningsPaise, 385200); // ₹3,852 (NOT ₹18,152!)
      expect(plant.qualityHoldEarningsPaise, 78000); // ₹780
      expect(plant.returnedEarningsPaise, 90000); // ₹900
      expect(plant.unpostedEstimatePaise, 1430000); // ₹14,300 isolated!
      expect(plant.unpostedCount, 5);
      expect(EarningsState.unpostedSubmission.isPending, isFalse);

      final ramkumar =
          EarningsAggregationService.summarize(jobs: jobs, employeeId: 'E1');
      expect(ramkumar.pendingEarningsPaise, 112500); // ₹1,125 (NOT ₹15,425!)
      expect(ramkumar.unpostedEstimatePaise, 1430000); // ₹14,300 isolated!
    });
  });

  group('Final 7-sheet master Excel workbook', () {
    const expectedSheets = [
      'Employees',
      'Machines',
      'Parts',
      'Operations_Rates',
      'FPI',
      'Management_Users',
      'Rejection_Reasons',
    ];

    test('blank template has exact 7 sheets and zero demo rows', () {
      final bytes = FinalSevenSheetExcel.buildBlankTemplate();
      final parsed = XlsxEngine.parseXlsx(bytes);
      expect(parsed.sheetNames, expectedSheets);
      for (final sh in parsed.sheets) {
        final nonEmptyDataRows =
            sh.rows.skip(1).where((r) => r.any((c) => c.trim().isNotEmpty));
        expect(nonEmptyDataRows, isEmpty, reason: 'Blank sheet ${sh.name} must have 0 data rows');
      }
    });

    test('sample workbook has exact 7 sheets and passes validation', () {
      final bytes = FinalSevenSheetExcel.buildSampleWorkbook();
      final parsed = XlsxEngine.parseXlsx(bytes);
      expect(parsed.sheetNames, expectedSheets);
      final res = FinalSevenSheetExcel.validate(
        workbook: parsed,
        existing: const Stage3MasterState(),
        filename: 'VMI_ProTrack_Master_Data_Sample.xlsx',
      );
      expect(res.issues, isEmpty);
      expect(res.canImport, isTrue);
      expect(res.newCount, greaterThan(0));
    });
  });
}
