import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vmipl_protrack/core/security/rbac.dart';
import 'package:vmipl_protrack/core/widgets/async_action_button.dart';
import 'package:vmipl_protrack/data/demo/demo_seed.dart';
import 'package:vmipl_protrack/domain/entities/entities.dart';
import 'package:vmipl_protrack/domain/services/earnings_aggregation_service.dart';
import 'package:vmipl_protrack/features/reports/report_engine.dart';

void main() {
  group('Stage 3.2 — Error Sanitization & AsyncActionButton', () {
    test('friendlyErrorMessage blocks raw DB/JSON/SQL jargon', () {
      expect(
        friendlyErrorMessage('PostgrestException: {"code":"23505","message":"duplicate key uq_active_machine_job"}'),
        'Production is already active on this machine.',
      );
      expect(
        friendlyErrorMessage('operation not mapped to this part'),
        'This operation is unavailable for the selected part.',
      );
      expect(
        friendlyErrorMessage('HTTP 500 internal postgresql failure'),
        'Unable to save. Please try again.',
      );
      expect(
        friendlyErrorMessage('Mandatory NG measurement blocks approval'),
        'Cannot approve an inspection with failed (NG) measurements.',
      );
    });

    testWidgets('AsyncActionButton prevents double-click during async action', (tester) async {
      var calls = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AsyncActionButton(
              label: 'Save Test',
              loadingLabel: 'Saving...',
              onPressed: () async {
                calls++;
                await Future<void>.delayed(const Duration(milliseconds: 200));
                return true;
              },
            ),
          ),
        ),
      );
      await tester.tap(find.text('Save Test'));
      await tester.pump();
      await tester.tap(find.text('Saving...'), warnIfMissed: false);
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pump(const Duration(milliseconds: 1500));
      expect(calls, 1);
    });
  });

  group('Stage 3.2 — 32-Report Catalogue & Strict RBAC', () {
    test('catalogue contains exact 32 reports (10P / 7Q / 10F / 5M)', () {
      expect(ReportEngine.catalogue.length, 32);
      expect(ReportEngine.catalogue.where((r) => r.category == ReportCategory.production).length, 10);
      expect(ReportEngine.catalogue.where((r) => r.category == ReportCategory.quality).length, 7);
      expect(ReportEngine.catalogue.where((r) => r.category == ReportCategory.financial).length, 10);
      expect(ReportEngine.catalogue.where((r) => r.category == ReportCategory.management).length, 5);
    });

    test('Production Supervisor & Quality Supervisor see ZERO financial reports', () {
      const prodSup = AuthenticatedSession(
        userId: 'u-ps',
        fullName: 'Ajay',
        designation: 'Production Supervisor',
        emailOrCode: 'ajay',
        role: UserRole.productionSupervisor,
        buScope: BusinessUnitScope.assigned(buIds: {'bu-mach'}, label: 'Machining'),
      );
      const qcSup = AuthenticatedSession(
        userId: 'u-qc',
        fullName: 'Lovesh',
        designation: 'Quality Supervisor',
        emailOrCode: 'lovesh',
        role: UserRole.qualitySupervisor,
        buScope: BusinessUnitScope.allActive(),
      );
      const opsHead = AuthenticatedSession(
        userId: 'u-ops',
        fullName: 'Naveen Singh',
        designation: 'Operational Head',
        emailOrCode: 'naveen',
        role: UserRole.operationalHead,
        buScope: BusinessUnitScope.allActive(),
      );
      const plantHead = AuthenticatedSession(
        userId: 'u-ph',
        fullName: 'Vivek Mittal',
        designation: 'Plant Head',
        emailOrCode: 'vivek',
        role: UserRole.plantHead,
        buScope: BusinessUnitScope.all(),
      );

      final psReports = ReportEngine.visibleFor(prodSup);
      final qcReports = ReportEngine.visibleFor(qcSup);
      final opsReports = ReportEngine.visibleFor(opsHead);
      final phReports = ReportEngine.visibleFor(plantHead);

      expect(psReports.where((r) => r.financial), isEmpty);
      expect(qcReports.where((r) => r.financial), isEmpty);
      expect(opsReports.any((r) => r.id == 'mgmt_master_summary'), isFalse);
      expect(opsReports.any((r) => r.id == 'mgmt_audit'), isFalse);
      expect(phReports.length, 32);
    });

    test('exports produce valid non-empty XLSX and VMI ProTrack HTML', () {
      final bus = DemoSeed.businessUnits();
      final emps = DemoSeed.employees();
      final parts = DemoSeed.parts();
      final ops = DemoSeed.operations();
      final machs = DemoSeed.machines();
      final now = DateTime(2026, 12, 22, 10, 0);
      final opToday = DateTime(2026, 12, 22);
      final batches = DemoSeed.batches(now, opToday);
      final jobs = DemoSeed.jobs(now, opToday);
      final insp = DemoSeed.inspections(now, opToday);
      final def = ReportEngine.catalogue.firstWhere((r) => r.id == 'prod_daily');
      final rpt = ReportEngine.generate(
        def: def,
        jobs: jobs,
        inspections: insp,
        batches: batches,
        employees: emps,
        businessUnits: bus,
        parts: parts,
        machines: machs,
        operations: ops,
        auditLogs: const [],
        earningsLedger: const [],
        filter: const ReportFilter(),
      );
      final xlsx = ReportEngine.toXlsxBytes(rpt);
      final html = String.fromCharCodes(ReportEngine.toPrintableHtmlBytes(rpt));
      expect(xlsx.length, greaterThan(500));
      expect(xlsx[0], 0x50); // PK zip magic
      expect(xlsx[1], 0x4B);
      expect(html, contains('VMI ProTrack'));
      expect(html, contains('Vijaya Manohar Industries Pvt. Ltd.'));
    });
  });

  group('Stage 3.2 — Exact Earnings Override Reconciliation', () {
    test('earningsStateOverride separates Pending QC from Pending Sup accurately', () {
      final now = DateTime(2026, 12, 23, 10, 0);
      ProductionJob mk(String id, int paise, EarningsState st) => ProductionJob(
            id: id,
            jobCode: id,
            buId: 'bu-mach',
            batchId: 'b-$id',
            displayBatchNumber: 'B-$id',
            setupCode: 'S1',
            isNewSetup: false,
            employeeId: 'e1',
            employeeName: 'Ramkumar',
            employeeCode: '001',
            partId: 'p1',
            partNumber: 'VM-4021-A',
            partName: 'Housing Flange',
            customerName: 'Apex',
            operationId: 'op1',
            operationName: 'CNC Turning',
            machineId: 'm1',
            machineNumber: 'CNC-01',
            drawingNumber: 'DRG-1',
            drawingRevision: 'R01',
            shiftType: ShiftType.day,
            shiftDate: DateTime(2026, 12, 23),
            isGroup: false,
            ratePaiseSnapshot: 450,
            rateRevisionNo: 1,
            startedAt: now,
            status: JobStatus.approved,
            fpiStatus: FpiStatus.approved,
            totalQty: 100,
            rejectedQty: 0,
            reworkQty: 0,
            earningsStateOverride: st,
            grossEarningsPaiseOverride: paise,
          );

      final jobs = [
        mk('APP', 1580000, EarningsState.approved),
        mk('PQC', 162000, EarningsState.pendingQualityApproval),
        mk('PSUP', 223200, EarningsState.pendingProductionApproval),
        mk('HOLD', 78000, EarningsState.qualityHold),
        mk('RET', 90000, EarningsState.returnedForCorrection),
      ];

      final sum = EarningsAggregationService.summarize(jobs: jobs);
      expect(sum.approvedEarningsPaise, 1580000);
      expect(sum.pendingEarningsPaise, 385200);
      expect(sum.qualityHoldEarningsPaise, 78000);
      expect(sum.combinedPendingAndHoldPaise, 463200);
      expect(sum.returnedEarningsPaise, 90000);

      final pqcOnly = jobs
          .where((j) => j.earningsState == EarningsState.pendingQualityApproval)
          .fold<int>(0, (a, b) => a + b.grossEarningsPaise);
      final psupOnly = jobs
          .where((j) => j.earningsState == EarningsState.pendingProductionApproval)
          .fold<int>(0, (a, b) => a + b.grossEarningsPaise);
      expect(pqcOnly, 162000);
      expect(psupOnly, 223200);
    });
  });
}
