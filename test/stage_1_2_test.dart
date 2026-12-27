import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vmipl_protrack/app.dart';
import 'package:vmipl_protrack/core/localization/app_strings.dart';
import 'package:vmipl_protrack/core/router/app_router.dart';
import 'package:vmipl_protrack/data/demo/demo_seed.dart';
import 'package:vmipl_protrack/data/demo/demo_state.dart';
import 'package:vmipl_protrack/domain/entities/entities.dart';
import 'package:vmipl_protrack/domain/rules/business_rules.dart';
import 'package:vmipl_protrack/domain/services/batch_service.dart';
import 'package:vmipl_protrack/domain/services/earnings_aggregation_service.dart';
import 'package:vmipl_protrack/features/employee/part_selector_sheet.dart';

void main() {
  // Deterministic controllable clock: 22 Dec 2026 02:30 PM IST (09:00 UTC)
  final fixedNow = DateTime.utc(2026, 12, 22, 9, 0);
  final fixedClock = FixedBusinessClock(fixedNow);

  ProviderContainer makeContainer() {
    final c = ProviderContainer(
      overrides: [businessClockProvider.overrideWithValue(fixedClock)],
    );
    addTearDown(c.dispose);
    return c;
  }

  group('Stage 1.2 Batch & FPI Traceability Rules (01–12)', () {
    test('01 & 02. New batch ALWAYS requires fresh FPI even with same part/machine/setup', () {
      final c = makeContainer();
      final n = c.read(demoAppProvider.notifier);
      n.loginEmployee('00101', '1234');
      final s0 = c.read(demoAppProvider);
      // Complete active job-101 on CNC-01 first so machine is legitimately free!
      final j101 = s0.jobs.firstWhere((j) => j.id == 'job-101');
      expect(
        n.submitProductionCompletion(
          job: j101,
          totalQty: 100,
          rejectedQty: 0,
          reworkQty: 0,
          closeBatch: false,
        ),
        isNull,
      );
      final s = c.read(demoAppProvider);
      final bu = s.activeBusinessUnits.first;
      final part = s.parts.first; // VM-4021-A
      final op = s.operations.first; // OP-10 (FPI required)
      final mc = s.machines.first; // CNC-01 (same approved STP-2401!)

      final job = n.startProductionJob(
        bu: bu,
        part: part,
        operation: op,
        machine: mc,
        isGroup: false,
        isNewBatch: true,
        isNewSetup: false, // SAME setup!
      );
      expect(job.fpiStatus, FpiStatus.notSubmitted);
      expect(job.displayBatchNumber, startsWith('B-20261222-'));
    });

    test('03, 04, 05. Existing approved batch continues across shift/operator without fresh FPI', () {
      final c = makeContainer();
      final n = c.read(demoAppProvider.notifier);
      // Employee 1 finishes their job leaving batch OPEN for handover!
      n.loginEmployee('00101', '1234');
      final j101 = c.read(demoAppProvider).jobs.firstWhere((j) => j.id == 'job-101');
      expect(
        n.submitProductionCompletion(
          job: j101,
          totalQty: 120,
          rejectedQty: 0,
          reworkQty: 0,
          closeBatch: false,
        ),
        isNull,
      );
      n.loginEmployee('00102', '1234'); // DIFFERENT employee!
      final s = c.read(demoAppProvider);
      final existing = s.batches.firstWhere((b) => b.id == 'batch-uuid-0001');
      expect(existing.inspectionStatus, FpiStatus.approved);

      final job = n.startProductionJob(
        bu: s.activeBusinessUnits.first,
        part: s.parts.firstWhere((p) => p.id == existing.partId),
        operation: s.operations.firstWhere((o) => o.id == existing.operationId),
        machine: s.machines.firstWhere((m) => m.id == existing.machineId),
        isGroup: false,
        isNewBatch: false,
        existingBatch: existing,
        isNewSetup: false,
      );
      expect(job.fpiStatus, FpiStatus.approved);
      expect(job.batchId, existing.id);
    });

    test('06, 07, 08, 11. Setup/machine change, closed or incompatible batch blocked', () {
      final c = makeContainer();
      final s = c.read(demoAppProvider);
      final closedBatch = s.batches.firstWhere((b) => b.status == BatchStatus.closed);
      final openBatch = s.batches.firstWhere((b) => b.id == 'batch-uuid-0001');

      expect(
        BatchService.isCompatibleForContinuation(
          batch: closedBatch,
          buId: closedBatch.buId,
          machineId: closedBatch.machineId,
          partId: closedBatch.partId,
          operationId: closedBatch.operationId,
          drawingRevision: closedBatch.drawingRevision,
        ),
        isFalse,
      );
      // Different machine -> incompatible!
      expect(
        BatchService.isCompatibleForContinuation(
          batch: openBatch,
          buId: openBatch.buId,
          machineId: 'mc-02',
          partId: openBatch.partId,
          operationId: openBatch.operationId,
          drawingRevision: openBatch.drawingRevision,
        ),
        isFalse,
      );
      // Different setup -> incompatible!
      expect(
        BatchService.isCompatibleForContinuation(
          batch: openBatch,
          buId: openBatch.buId,
          machineId: openBatch.machineId,
          partId: openBatch.partId,
          operationId: openBatch.operationId,
          drawingRevision: openBatch.drawingRevision,
          setupCode: 'STP-DIFFERENT',
        ),
        isFalse,
      );
      // New batch always requires fresh FPI even if old setup approved
      expect(
        BatchService.initialFpiStatusForJob(
          isNewBatch: true,
          operationRequiresInspection: true,
          existingBatch: openBatch,
        ),
        FpiStatus.notSubmitted,
      );
    });

    test('09 & 10. Quality Hold blocks replacement batch bypass on same setup', () {
      final c = makeContainer();
      final n = c.read(demoAppProvider.notifier);
      n.loginEmployee('00104', '1234');
      final s = c.read(demoAppProvider);
      final mcHold = s.machines.firstWhere((m) => m.id == 'mc-06'); // VMC-03 STP-2408 hold!

      expect(
        () => n.startProductionJob(
          bu: s.activeBusinessUnits.first,
          part: s.parts.firstWhere((p) => p.id == 'part-07'),
          operation: s.operations.firstWhere((o) => o.id == 'op-02'),
          machine: mcHold,
          isGroup: false,
          isNewBatch: true,
          isNewSetup: false,
        ),
        throwsStateError,
      );
    });

    test('12. Multiple batch creations produce globally unique internal IDs', () {
      final ids = List.generate(
        50,
        (_) => BatchService.generateInternalBatchId(),
      ).toSet();
      expect(ids.length, 50);
    });

    test('Batch closure blocked while another active job depends on it', () {
      final c = makeContainer();
      final s = c.read(demoAppProvider);
      final batch = s.batches.firstWhere((b) => b.id == 'batch-uuid-0001');
      final err = BatchService.validateBatchClosure(
        batch: batch,
        allJobs: s.jobs,
        closingJobId: 'some-other-job',
      );
      expect(err, isNotNull);
    });
  });

  group('Stage 1.2 Quality Safeguards & Immutability (13–20)', () {
    test('13, 14, 15, 16. Mandatory NG disables & rejects direct approval; exact 55.20 passes', () {
      final c = makeContainer();
      final n = c.read(demoAppProvider.notifier);
      final qcAcct = DemoSeed.managementAccounts()
          .firstWhere((a) => a.role == UserRole.qualitySupervisor);
      n.loginManagementSession(qcAcct);

      final ngReport = c
          .read(demoAppProvider)
          .inspections
          .firstWhere((r) => r.id == 'fpi-03'); // 55.26 mm > 55.20 mm!
      expect(BusinessRules.validateFpiApproval(ngReport), isNotNull);
      expect(
        n.decideInspection(
          report: ngReport,
          decision: FpiStatus.approved,
          remarks: 'Force approve attempt',
        ),
        isFalse,
      );
      // 55.26 fails, 55.20 exact upper limit passes!
      expect(
        BusinessRules.evaluateNumericTolerance(
          nominal: 55.10,
          lowerTolerance: -0.10,
          upperTolerance: 0.10,
          actual: 55.26,
        ),
        isFalse,
      );
      expect(
        BusinessRules.evaluateNumericTolerance(
          nominal: 55.10,
          lowerTolerance: -0.10,
          upperTolerance: 0.10,
          actual: 55.20,
        ),
        isTrue,
      );
      // Deviation calculation exact
      expect(
        ngReport.failedObservations.first.deviationFromLimit,
        closeTo(0.06, 1e-6),
      );
    });

    test('17, 18, 19, 20. Incomplete blocked, approved read-only, reinspect preserves history, no double approve', () {
      final c = makeContainer();
      final n = c.read(demoAppProvider.notifier);
      n.loginEmployee('00101', '1234');
      final job = c.read(demoAppProvider).jobs.firstWhere((j) => j.id == 'job-102');
      final params = DemoSeed.defaultFpiParameters();

      // Incomplete draft saved
      n.saveOrSubmitFpi(
        job: job,
        isDraft: true,
        observations: [
          InspectionObservation(param: params[0], numericValue: 55.10, isOk: true),
          InspectionObservation(param: params[1]), // missing!
          InspectionObservation(param: params[2]),
          InspectionObservation(param: params[3]),
        ],
      );
      final draft = c
          .read(demoAppProvider)
          .inspections
          .firstWhere((r) => r.status == FpiStatus.draft);
      expect(BusinessRules.validateFpiApproval(draft), isNotNull);

      // Reinspection creates a linked new attempt keeping old attempt intact
      final oldReport = c
          .read(demoAppProvider)
          .inspections
          .firstWhere((r) => r.id == 'fpi-01');
      n.saveOrSubmitFpi(
        job: job,
        isDraft: false,
        previousAttemptId: oldReport.id,
        observations: [
          InspectionObservation(param: params[0], numericValue: 55.10, isOk: true),
          InspectionObservation(param: params[1], numericValue: 82.00, isOk: true),
          InspectionObservation(param: params[2], numericValue: 24.50, isOk: true),
          InspectionObservation(param: params[3], choiceValue: 'OK', isOk: true),
        ],
      );
      expect(
        c.read(demoAppProvider).inspections.any((r) => r.id == oldReport.id),
        isTrue,
      );

      // QC approves once; second approve rejected; approved cannot be rejected
      final qcAcct = DemoSeed.managementAccounts()
          .firstWhere((a) => a.role == UserRole.qualitySupervisor);
      n.loginManagementSession(qcAcct);
      final latestAttempt = c.read(demoAppProvider).inspections.first;
      expect(
        n.decideInspection(
          report: latestAttempt,
          decision: FpiStatus.approved,
          remarks: 'Approved',
        ),
        isTrue,
      );
      expect(
        n.decideInspection(
          report: latestAttempt,
          decision: FpiStatus.approved,
          remarks: 'Duplicate attempt',
        ),
        isFalse,
      );
      expect(
        n.decideInspection(
          report: latestAttempt,
          decision: FpiStatus.rejected,
          remarks: 'Cannot overwrite approved',
        ),
        isFalse,
      );
    });
  });

  group('Stage 1.2 Centralized Earnings Date-Scope Regression (21–33)', () {
    test('21–25. EXACT Regression: 22 Dec Today=₹1,800 (400 Nos), Month=₹4,800, Returned=₹900 (1), Pending=₹0', () {
      final c = makeContainer();
      final s = c.read(demoAppProvider);
      final opToday = EarningsAggregationService.currentOperationalDate(fixedClock);

      final todaySum = EarningsAggregationService.today(
        jobs: s.jobs,
        operationalToday: opToday,
        employeeId: 'emp-01', // Rajesh Patil
      );
      final monthSum = EarningsAggregationService.currentMonth(
        jobs: s.jobs,
        operationalToday: opToday,
        employeeId: 'emp-01',
      );

      expect(todaySum.approvedEarningsPaise, 180000); // ₹1,800.00!
      expect(todaySum.submittedOriginalQty, 400); // 400 Nos!
      expect(todaySum.pendingEarningsPaise, 0); // ₹0.00!
      expect(monthSum.approvedEarningsPaise, 480000); // ₹4,800.00!
      expect(monthSum.returnedEarningsPaise, 90000); // ₹900.00!
      expect(monthSum.returnedCount, 1);
      expect(monthSum.pendingEarningsPaise, 0); // Returned NOT in pending!
    });

    test('26, 27, 28. Midnight, month-boundary & year-boundary night-shift dates', () {
      // 01 Jan 2027 02:00 AM IST == 31 Dec 2026 20:30 UTC -> operational date 31 Dec 2026!
      final yearEnd = DateTime.utc(2026, 12, 31, 20, 30);
      final rYear = BusinessRules.resolveIstShift(yearEnd);
      expect(rYear.shift, ShiftType.night);
      expect(rYear.operationalDate, DateTime(2026, 12, 31));

      // 01 Dec 2026 03:00 AM IST == 30 Nov 2026 21:30 UTC -> operational date 30 Nov 2026!
      final monthEnd = DateTime.utc(2026, 11, 30, 21, 30);
      final rMonth = BusinessRules.resolveIstShift(monthEnd);
      expect(rMonth.shift, ShiftType.night);
      expect(rMonth.operationalDate, DateTime(2026, 11, 30));
    });

    test('29–33. Returned resubmission does not duplicate earnings; group & rate snapshots preserved', () {
      final c = makeContainer();
      final n = c.read(demoAppProvider.notifier);
      n.loginEmployee('00101', '1234');
      final returned = c.read(demoAppProvider).jobs.firstWhere((j) => j.id == 'job-108');
      final err = n.resubmitReturnedJob(
        job: returned,
        totalQty: 175,
        rejectedQty: 10,
        reworkQty: 3,
      );
      expect(err, isNull);
      final matching = c.read(demoAppProvider).jobs.where((j) => j.id == 'job-108').toList();
      expect(matching.length, 1); // Single record — no duplicate earnings!
      expect(matching.first.previousSubmittedQty, 180);
      expect(matching.first.submissionVersion, 2);
      expect(matching.first.totalQty, 175);
      // Group job physical qty never multiplied by member count
      final groupJob = c.read(demoAppProvider).jobs.firstWhere((j) => j.id == 'job-105');
      expect(BusinessRules.aggregatePhysicalProduction([groupJob]), 500);
    });
  });

  group('Stage 1.2 Scale, Localization, Offline Banner & UI (34–45)', () {
    test('36. Searchable part selector filters 2,000 parts instantaneously', () {
      final catalog = List.generate(
        2000,
        (i) => PartItem(
          id: 'p-$i',
          partNumber: 'VM-${1000 + i}-A',
          partName: i == 1542 ? 'Special Flange XYZ' : 'Standard Ring $i',
          customerId: 'c1',
          customerName: i == 1542 ? 'Precision Motors' : 'Bharat Forge',
          drawingNumber: 'DWG-$i',
          drawingRevision: 'R01',
          isActive: true,
        ),
      );
      final byNum = filterPartsCatalog(allParts: catalog, query: 'vm-2542');
      expect(byNum.length, 1);
      final byDesc = filterPartsCatalog(allParts: catalog, query: 'special flange');
      expect(byDesc.length, 1);
      final byCust = filterPartsCatalog(allParts: catalog, query: 'precision motors');
      expect(byCust.length, 1);
    });

    test('37, 38, 44. Hindi & Marathi translations cover batch, FPI actions & offline strings', () {
      for (final lang in [AppLanguage.hi, AppLanguage.mr]) {
        final s = AppStrings(lang);
        expect(s.newBatchLabel, isNot(AppStrings(AppLanguage.en).newBatchLabel));
        expect(s.batchContinuesOption, isNot(AppStrings(AppLanguage.en).batchContinuesOption));
        expect(s.bannerOffline, isNot(AppStrings(AppLanguage.en).bannerOffline));
        expect(s.fpiActionLabel('start_fpi'), isNot(AppStrings(AppLanguage.en).fpiActionLabel('start_fpi')));
        expect(s.fpiActionLabel('view_approved_fpi'), isNot(AppStrings(AppLanguage.en).fpiActionLabel('view_approved_fpi')));
        expect(s.viewAll, isNot(AppStrings(AppLanguage.en).viewAll));
      }
    });

    testWidgets('34, 35, 43. Employee dashboard (landscape/portrait) shows exact today ₹1,800 & offline banner', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final c = makeContainer();
      await tester.pumpWidget(
        UncontrolledProviderScope(container: c, child: const VmiplProTrackApp()),
      );
      c.read(demoAppProvider.notifier).loginEmployee('00101', '1234');
      c.read(demoAppProvider.notifier).setConnectionMode(ConnectionMode.offline);
      c.read(appRouterProvider).go('/employee/dashboard');
      await tester.pumpAndSettle();

      expect(find.text('₹1,800.00'), findsOneWidget); // Today's approved!
      expect(find.text('₹4,800.00'), findsOneWidget); // This month approved!
      expect(find.text('400 Nos'), findsOneWidget); // Today's production!
      expect(find.textContaining('Offline — Changes will sync'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Portrait tablet check
      tester.view.physicalSize = const Size(800, 1280);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('42. Session switch clears previous employee data & recent parts', (tester) async {
      final c = makeContainer();
      c.read(demoAppProvider.notifier).loginEmployee('00101', '1234');
      c.read(demoAppProvider.notifier).recordRecentPart('part-01');
      expect(c.read(demoAppProvider).recentPartIds, contains('part-01'));

      c.read(demoAppProvider.notifier).logoutEmployee();
      expect(c.read(demoAppProvider).recentPartIds, isEmpty);
      expect(c.read(employeeOwnJobsProvider), isEmpty);
    });
  });
}
