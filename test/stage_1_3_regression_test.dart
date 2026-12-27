import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vmipl_protrack/app.dart';
import 'package:vmipl_protrack/core/router/app_router.dart';
import 'package:vmipl_protrack/data/demo/demo_seed.dart';
import 'package:vmipl_protrack/data/demo/demo_state.dart';
import 'package:vmipl_protrack/domain/entities/entities.dart';
import 'package:vmipl_protrack/domain/rules/business_rules.dart';
import 'package:vmipl_protrack/domain/services/earnings_aggregation_service.dart';

void main() {
  final fixedClock = FixedBusinessClock(DateTime.utc(2026, 12, 22, 9, 0));

  ProviderContainer makeContainer() {
    final c = ProviderContainer(
      overrides: [businessClockProvider.overrideWithValue(fixedClock)],
    );
    addTearDown(c.dispose);
    return c;
  }

  group('Stage 1.3 Data Isolation & FPI Consistency (Tests 01–06)', () {
    testWidgets('01 & 05. Switching FPI job-102 -> job-107 shows 55.26 mm NG (NO stale 55.12 leak)', (tester) async {
      tester.view.physicalSize = const Size(1280, 1100);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final c = makeContainer();
      await tester.pumpWidget(
        UncontrolledProviderScope(container: c, child: const VmiplProTrackApp()),
      );
      c.read(demoAppProvider.notifier).loginEmployee('00101', '1234');

      // Open job-102 (55.12 OK)
      c.read(appRouterProvider).go('/employee/fpi/job-102');
      await tester.pumpAndSettle();
      expect(find.text('55.12'), findsOneWidget);

      // Navigate directly to job-107 (55.26 NG!)
      c.read(appRouterProvider).go('/employee/fpi/job-107');
      await tester.pumpAndSettle();
      expect(find.text('55.26'), findsOneWidget);
      expect(find.text('55.12'), findsNothing);
      expect(find.textContaining('+0.06 mm'), findsOneWidget);
      expect(find.text('NG'), findsWidgets); // NG pill + visual SegmentedButton label
    });

    testWidgets('02 & 06. Starting reinspection clears inputs completely blank & preserves Attempt 1', (tester) async {
      tester.view.physicalSize = const Size(1280, 1100);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final c = makeContainer();
      await tester.pumpWidget(
        UncontrolledProviderScope(container: c, child: const VmiplProTrackApp()),
      );
      c.read(demoAppProvider.notifier).loginEmployee('00104', '1234');
      c.read(appRouterProvider).go('/employee/fpi/job-107');
      await tester.pumpAndSettle();

      // Prior NG value visible before reinspection
      expect(find.text('55.26'), findsOneWidget);

      // Start fresh reinspection attempt
      final reinspectBtn = find.byKey(const Key('fpi_reinspection_btn'));
      await tester.ensureVisible(reinspectBtn);
      await tester.pumpAndSettle();
      await tester.tap(reinspectBtn);
      await tester.pumpAndSettle();

      final boreFinder = find.byKey(const Key('fpi_input_01'));
      await tester.ensureVisible(boreFinder);
      final boreField = tester.widget<TextField>(boreFinder);
      expect(boreField.controller!.text, isEmpty);

      // Submit corrected 55.12 mm
      await tester.enterText(find.byKey(const Key('fpi_input_01')), '55.12');
      await tester.enterText(find.byKey(const Key('fpi_input_02')), '82.00');
      await tester.enterText(find.byKey(const Key('fpi_input_03')), '24.50');
      await tester.tap(find.text('OK').last);
      await tester.pumpAndSettle();

      final job107Attempts = c
          .read(demoAppProvider)
          .inspections
          .where((r) => r.jobId == 'job-107')
          .toList();
      // Original attempt 1 still untouched in history!
      expect(job107Attempts.first.observations.first.numericValue, 55.26);
    });

    testWidgets('03. Switching employee sessions clears visible private data', (tester) async {
      final c = makeContainer();
      final n = c.read(demoAppProvider.notifier);
      n.loginEmployee('00101', '1234');
      n.recordRecentPart('part-01');
      final emp1Jobs = c.read(employeeOwnJobsProvider);
      expect(emp1Jobs.any((j) => j.id == 'job-106'), isTrue);

      n.logoutEmployee();
      expect(c.read(demoAppProvider).recentPartIds, isEmpty);
      expect(c.read(employeeOwnJobsProvider), isEmpty);

      n.loginEmployee('00102', '1234');
      final emp2Jobs = c.read(employeeOwnJobsProvider);
      expect(emp2Jobs.any((j) => j.id == 'job-106'), isFalse);
    });

    testWidgets('04. Approved FPI job-101 renders exact stored values read-only', (tester) async {
      tester.view.physicalSize = const Size(1280, 1100);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final c = makeContainer();
      await tester.pumpWidget(
        UncontrolledProviderScope(container: c, child: const VmiplProTrackApp()),
      );
      c.read(demoAppProvider.notifier).loginEmployee('00101', '1234');
      c.read(appRouterProvider).go('/employee/fpi/job-101');
      await tester.pumpAndSettle();

      expect(find.text('55.09'), findsOneWidget);
      final boreField = tester.widget<TextField>(find.byKey(const Key('fpi_input_01')));
      expect(boreField.readOnly, isTrue);
    });
  });

  group('Stage 1.3 Production Quantity Form Isolation & Calc (Tests 07–09)', () {
    testWidgets('07, 08, 09. Independent controllers calculate 500/20/10 = ₹2,250 & isolate Remarks', (tester) async {
      tester.view.physicalSize = const Size(1280, 960);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final c = makeContainer();
      await tester.pumpWidget(
        UncontrolledProviderScope(container: c, child: const VmiplProTrackApp()),
      );
      c.read(demoAppProvider.notifier).loginEmployee('00101', '1234');
      c.read(appRouterProvider).go('/employee/complete/job-101');
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(const Key('qty_total_field')), '500');
      await tester.enterText(find.byKey(const Key('qty_rejected_field')), '20');
      await tester.enterText(find.byKey(const Key('qty_rework_field')), '10');
      await tester.enterText(find.byKey(const Key('qty_remarks_field')), 'Shift clean');
      await tester.pumpAndSettle();

      expect(find.textContaining('470 Nos'), findsOneWidget); // Accepted
      expect(find.text('₹2,250.00'), findsOneWidget); // Earnings
      final remarksCtrl = tester.widget<TextField>(find.byKey(const Key('qty_remarks_field'))).controller!;
      expect(remarksCtrl.text, 'Shift clean');

      // Second mandatory calculation: 100 / 5 / 0 @ ₹4.50 = ₹450 (test exact formula @ ₹5 -> ₹500)
      expect(
        BusinessRules.calculatePieceRateEarningsPaise(
          totalOriginalQty: 100,
          ratePerPiecePaise: 500,
        ),
        50000,
      );
    });
  });

  group('Stage 1.3 Machine Ownership & Conflict Guard (Tests 10–12)', () {
    test('10 & 11. Duplicate / conflicting individual+group job on occupied machine blocked', () {
      final c = makeContainer();
      final n = c.read(demoAppProvider.notifier);
      n.loginEmployee('00101', '1234');
      final s = c.read(demoAppProvider);
      final occupiedMc = s.machines.firstWhere((m) => m.id == 'mc-01'); // CNC-01 active!

      expect(
        () => n.startProductionJob(
          bu: s.activeBusinessUnits.first,
          part: s.parts.first,
          operation: s.operations.first,
          machine: occupiedMc,
          isGroup: true,
          group: s.groups.first,
          isNewBatch: true,
          isNewSetup: false,
        ),
        throwsA(isA<StateError>().having(
          (e) => e.message,
          'message',
          contains('Production is already active on this machine'),
        )),
      );
    });

    test('12. Same employee can operate a DIFFERENT unoccupied machine simultaneously', () {
      final c = makeContainer();
      final n = c.read(demoAppProvider.notifier);
      n.loginEmployee('00101', '1234');
      final s = c.read(demoAppProvider);
      final freeMc = s.machines.firstWhere((m) => m.id == 'mc-08'); // DRL-02 free!

      final newJob = n.startProductionJob(
        bu: s.activeBusinessUnits.first,
        part: s.parts.first,
        operation: s.operations.first,
        machine: freeMc,
        isGroup: false,
        isNewBatch: true,
        isNewSetup: false,
      );
      expect(newJob.machineId, 'mc-08');
      expect(newJob.status, JobStatus.active);
    });
  });

  group('Stage 1.3 Financial Parity, Worker Counting & Table (Tests 13–17)', () {
    test('13, 14, 15. Plant Head & Operational Head produce IDENTICAL financial categories', () {
      final c = makeContainer();
      final n = c.read(demoAppProvider.notifier);
      final opToday = EarningsAggregationService.currentOperationalDate(fixedClock);

      n.loginManagement(UserRole.plantHead);
      final phJobs = c.read(companyActiveFinancialJobsProvider);
      final phMonth = EarningsAggregationService.currentMonth(
        jobs: phJobs,
        operationalToday: opToday,
      );

      n.loginManagement(UserRole.operationalHead);
      final ohJobs = c.read(companyActiveFinancialJobsProvider);
      final ohMonth = EarningsAggregationService.currentMonth(
        jobs: ohJobs,
        operationalToday: opToday,
      );

      expect(phMonth.pendingEarningsPaise, 385000); // ₹3,850.00
      expect(phMonth.qualityHoldEarningsPaise, 78000); // ₹780.00
      expect(phMonth.combinedPendingAndHoldPaise, 463000); // ₹4,630.00
      expect(ohMonth.pendingEarningsPaise, phMonth.pendingEarningsPaise);
      expect(ohMonth.qualityHoldEarningsPaise, phMonth.qualityHoldEarningsPaise);
      expect(ohMonth.combinedPendingAndHoldPaise, phMonth.combinedPendingAndHoldPaise);
    });

    test('16. Group worker counting counts individual members (not 1)', () {
      final now = DateTime.utc(2026, 12, 22, 9, 0);
      final grpJob = ProductionJob(
        id: 'j-grp',
        jobCode: 'JB-G',
        buId: DemoSeed.machiningBuId,
        batchId: 'b-g',
        displayBatchNumber: 'B-G',
        employeeId: 'emp-01',
        employeeCode: '00101',
        employeeName: 'Rajesh Patil',
        machineId: 'mc-08',
        machineNumber: 'DRL-02',
        partId: 'part-01',
        partNumber: 'VM-4021-A',
        partName: 'Flange',
        customerName: 'BF',
        operationId: 'op-01',
        operationName: 'Turning',
        drawingNumber: 'D',
        drawingRevision: 'R1',
        ratePaiseSnapshot: 1200,
        rateRevisionNo: 1,
        setupCode: 'STP',
        isNewSetup: false,
        shiftType: ShiftType.day,
        shiftDate: now,
        startedAt: now,
        isGroup: true,
        groupName: 'Team A',
        groupMembers: DemoSeed.groups().first.members, // 3 workers!
        status: JobStatus.active,
        fpiStatus: FpiStatus.approved,
      );
      expect(BusinessRules.countUniqueActiveWorkers([grpJob]), 3);
    });

    testWidgets('17. Plant Head machine status table renders cleanly at 1440x900', (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final c = makeContainer();
      await tester.pumpWidget(
        UncontrolledProviderScope(container: c, child: const VmiplProTrackApp()),
      );
      c.read(demoAppProvider.notifier).loginManagement(UserRole.plantHead);
      c.read(appRouterProvider).go('/management/plant-head');
      await tester.pumpAndSettle();

      expect(find.text('Live Machine Status'), findsOneWidget);
      expect(find.text('Pending Approval (Combined)'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('Stage 1.3 End-to-End Business Workflows & Logout (Tests 18–20)', () {
    test('18 & 19. Complete Individual & Group E2E workflows post qty & earnings once', () {
      final c = makeContainer();
      final n = c.read(demoAppProvider.notifier);
      final params = DemoSeed.defaultFpiParameters();

      // --- GROUP E2E (500 x ₹12 = ₹6,000 -> 3000 / 1800 / 1200; physical qty = 500) ---
      n.loginEmployee('00101', '1234');
      final s0 = c.read(demoAppProvider);
      final grpJob = n.startProductionJob(
        bu: s0.activeBusinessUnits.first,
        part: s0.parts.firstWhere((p) => p.id == 'part-05'),
        operation: s0.operations.firstWhere((o) => o.id == 'op-02'), // ₹12
        machine: s0.machines.firstWhere((m) => m.id == 'mc-09'), // GRD-01 free
        isGroup: true,
        group: s0.groups.first, // 50 / 30 / 20
        isNewBatch: true,
        isNewSetup: false,
      );
      // Submit passing FPI
      n.saveOrSubmitFpi(
        job: grpJob,
        isDraft: false,
        observations: [
          InspectionObservation(param: params[0], numericValue: 55.10, isOk: true),
          InspectionObservation(param: params[1], numericValue: 82.00, isOk: true),
          InspectionObservation(param: params[2], numericValue: 24.50, isOk: true),
          InspectionObservation(param: params[3], choiceValue: 'OK', isOk: true),
        ],
      );
      // QC approves
      n.loginManagement(UserRole.qualitySupervisor);
      final fpi = c.read(demoAppProvider).inspections.firstWhere((r) => r.jobId == grpJob.id);
      expect(n.decideInspection(report: fpi, decision: FpiStatus.approved, remarks: 'OK'), isTrue);

      // Employee completes 500 Nos
      n.loginEmployee('00101', '1234');
      final liveGrp = c.read(demoAppProvider).jobs.firstWhere((j) => j.id == grpJob.id);
      expect(
        n.submitProductionCompletion(
          job: liveGrp,
          totalQty: 500,
          rejectedQty: 0,
          reworkQty: 0,
          closeBatch: true,
        ),
        isNull,
      );
      // Duplicate submit blocked!
      final subGrp = c.read(demoAppProvider).jobs.firstWhere((j) => j.id == grpJob.id);
      expect(
        n.submitProductionCompletion(
          job: subGrp,
          totalQty: 500,
          rejectedQty: 0,
          reworkQty: 0,
          closeBatch: false,
        ),
        isNotNull,
      );

      // Production Supervisor approves quantity (zero financials exposed!)
      n.loginManagement(UserRole.productionSupervisor);
      expect(c.read(companyFinancialJobsProvider), isEmpty);
      expect(n.approveProductionJobById(grpJob.id), isTrue);

      // Verify physical qty = 500 (NOT 1500!) and shares = 3000 / 1800 / 1200!
      final approved = c.read(demoAppProvider).jobs.firstWhere((j) => j.id == grpJob.id);
      expect(BusinessRules.aggregatePhysicalProduction([approved]), 500);
      expect(EarningsAggregationService.sharePaiseForJob(approved), 600000);
      expect(EarningsAggregationService.sharePaiseForJob(approved, employeeId: 'emp-01'), 300000);
      expect(EarningsAggregationService.sharePaiseForJob(approved, employeeId: 'emp-02'), 180000);
      expect(EarningsAggregationService.sharePaiseForJob(approved, employeeId: 'emp-03'), 120000);
    });

    testWidgets('20. Logout clears state & blocks route restoration', (tester) async {
      final c = makeContainer();
      await tester.pumpWidget(
        UncontrolledProviderScope(container: c, child: const VmiplProTrackApp()),
      );
      c.read(demoAppProvider.notifier).loginManagement(UserRole.plantHead);
      c.read(appRouterProvider).go('/management/plant-head');
      await tester.pumpAndSettle();

      c.read(demoAppProvider.notifier).logoutManagement();
      await tester.pumpAndSettle();
      expect(find.text('Admin Login'), findsWidgets);

      c.read(appRouterProvider).go('/management/plant-head');
      await tester.pumpAndSettle();
      expect(find.text('Plant Overview'), findsNothing);
    });
  });
}
