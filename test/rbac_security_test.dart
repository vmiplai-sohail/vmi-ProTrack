import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vmipl_protrack/app.dart';
import 'package:vmipl_protrack/core/router/app_router.dart';
import 'package:vmipl_protrack/core/security/rbac.dart';
import 'package:vmipl_protrack/data/demo/demo_seed.dart';
import 'package:vmipl_protrack/data/demo/demo_state.dart';
import 'package:vmipl_protrack/domain/entities/entities.dart';

void main() {
  AuthenticatedSession acct(UserRole role) =>
      DemoSeed.managementAccounts().firstWhere((a) => a.role == role);

  group('Stage 1.1 RBAC Permission & Navigation Matrix', () {
    test('01. Plant Head sees all 7 simplified main navigation categories', () {
      final ph = acct(UserRole.plantHead);
      final nav = RoleNavigationConfiguration.itemsFor(ph)
          .map((e) => e.label)
          .toList();
      expect(nav.length, 7);
      expect(nav, containsAll([
        'Dashboard',
        'Production',
        'Quality',
        'Earnings',
        'Master Data',
        'Reports',
        'Settings',
      ]));
      // Underlying routes & permissions remain strictly intact!
      expect(RouteAccessGuard.canAccess(session: ph, path: '/management/devices'), isTrue);
      expect(RouteAccessGuard.canAccess(session: ph, path: '/management/audit-logs'), isTrue);
      expect(RouteAccessGuard.canAccess(session: ph, path: '/management/excel-import'), isTrue);
      // Mandatory Quality FPI approval workflow is preserved!
      expect(PermissionService.has(ph, AppPermission.approveFpi), isFalse);
    });

    test('02 & 03. Operational Head cannot edit piece rates or manage users', () {
      final oh = acct(UserRole.operationalHead);
      expect(PermissionService.has(oh, AppPermission.managePieceRates), isFalse);
      expect(PermissionService.has(oh, AppPermission.manageUsers), isFalse);
      expect(PermissionService.has(oh, AppPermission.manageDevices), isFalse);
      expect(PermissionService.has(oh, AppPermission.manageBusinessUnits), isFalse);
      expect(PermissionService.has(oh, AppPermission.manageExcelImport), isFalse);
      expect(PermissionService.has(oh, AppPermission.manageMonthlyClosing), isFalse);
      expect(PermissionService.has(oh, AppPermission.viewAuditLogs), isFalse);
      expect(PermissionService.has(oh, AppPermission.managePins), isFalse);
      final nav = RoleNavigationConfiguration.itemsFor(oh).map((e) => e.route).toSet();
      expect(nav.contains('/management/masters'), isFalse);
      expect(nav.contains('/management/users'), isFalse);
      expect(nav.contains('/management/devices'), isFalse);
      expect(nav.contains('/management/business-units'), isFalse);
      expect(nav.contains('/management/excel-import'), isFalse);
      expect(nav.contains('/management/audit-logs'), isFalse);
      expect(nav.contains('/management/monthly-closing'), isFalse);
    });

    test('04, 05, 07, 08. Production Supervisor: no earnings/rates, qty approve OK, FPI approve blocked', () {
      final ps = acct(UserRole.productionSupervisor);
      expect(PermissionService.has(ps, AppPermission.viewAllEmployeeEarnings), isFalse);
      expect(PermissionService.has(ps, AppPermission.viewPieceRates), isFalse);
      expect(PermissionService.has(ps, AppPermission.viewLabourCostAnalysis), isFalse);
      expect(PermissionService.has(ps, AppPermission.viewContractorEarnings), isFalse);
      expect(PermissionService.has(ps, AppPermission.manageGroupPercentages), isFalse);
      expect(PermissionService.has(ps, AppPermission.approveProductionQuantity), isTrue);
      expect(PermissionService.has(ps, AppPermission.returnProductionQuantity), isTrue);
      expect(PermissionService.has(ps, AppPermission.approveFpi), isFalse);
      expect(PermissionService.canViewCompanyFinancials(ps), isFalse);
    });

    test('06. Production Supervisor (Machining) CANNOT see Cutting BU fixture', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      container
          .read(demoAppProvider.notifier)
          .loginManagementSession(acct(UserRole.productionSupervisor));

      final qtyJobs = container.read(quantityOnlyJobsProvider);
      expect(qtyJobs, isNotEmpty);
      expect(qtyJobs.any((j) => j.buId == DemoSeed.cuttingBuId), isFalse);
      expect(qtyJobs.every((j) => j.buId == DemoSeed.machiningBuId), isTrue);

      // Even Plant Head sees the historical Cutting fixture (proving it exists!).
      container
          .read(demoAppProvider.notifier)
          .loginManagementSession(acct(UserRole.plantHead));
      final allJobs = container.read(companyFinancialJobsProvider);
      expect(allJobs.any((j) => j.buId == DemoSeed.cuttingBuId), isTrue);
    });

    test('09, 10, 11. Quality Supervisor: no financials, FPI approve OK, qty approve blocked', () {
      final qs = acct(UserRole.qualitySupervisor);
      expect(PermissionService.canViewCompanyFinancials(qs), isFalse);
      expect(PermissionService.has(qs, AppPermission.viewPieceRates), isFalse);
      expect(PermissionService.has(qs, AppPermission.viewAllEmployeeEarnings), isFalse);
      expect(PermissionService.has(qs, AppPermission.approveFpi), isTrue);
      expect(PermissionService.has(qs, AppPermission.rejectFpi), isTrue);
      expect(PermissionService.has(qs, AppPermission.requestReinspection), isTrue);
      expect(PermissionService.has(qs, AppPermission.manageQualityHolds), isTrue);
      expect(PermissionService.has(qs, AppPermission.approveProductionQuantity), isFalse);
    });

    test('12 & 14. Direct unauthorized URL access denied by RouteAccessGuard', () {
      final ps = acct(UserRole.productionSupervisor);
      final qs = acct(UserRole.qualitySupervisor);
      final oh = acct(UserRole.operationalHead);
      const emp = AuthenticatedSession(
        userId: 'emp-01',
        fullName: 'Rajesh Patil',
        designation: 'CNC Operator',
        emailOrCode: '00101',
        role: UserRole.employee,
        employeeId: 'emp-01',
        buScope: BusinessUnitScope.assigned(
          buIds: {DemoSeed.machiningBuId},
          label: 'Machining Business Unit',
        ),
      );

      // Employees cannot hit any management route
      expect(RouteAccessGuard.canAccess(session: emp, path: '/management/plant-head'), isFalse);
      expect(RouteAccessGuard.canAccess(session: emp, path: '/management/production-supervisor'), isFalse);
      // Production Supervisor cannot hit Plant Head, QC, Admin or Financial URLs
      expect(RouteAccessGuard.canAccess(session: ps, path: '/management/plant-head'), isFalse);
      expect(RouteAccessGuard.canAccess(session: ps, path: '/management/employee-earnings'), isFalse);
      expect(RouteAccessGuard.canAccess(session: ps, path: '/management/masters'), isFalse);
      expect(RouteAccessGuard.canAccess(session: ps, path: '/management/business-units'), isFalse);
      expect(RouteAccessGuard.canAccess(session: ps, path: '/management/quality-supervisor'), isFalse);
      // Quality Supervisor cannot hit financial or production approval URLs
      expect(RouteAccessGuard.canAccess(session: qs, path: '/management/employee-earnings'), isFalse);
      expect(RouteAccessGuard.canAccess(session: qs, path: '/management/prod/approvals'), isFalse);
      expect(RouteAccessGuard.canAccess(session: qs, path: '/management/plant-head'), isFalse);
      // Operational Head cannot hit admin routes
      expect(RouteAccessGuard.canAccess(session: oh, path: '/management/users'), isFalse);
      expect(RouteAccessGuard.canAccess(session: oh, path: '/management/business-units'), isFalse);
      expect(RouteAccessGuard.canAccess(session: oh, path: '/management/audit-logs'), isFalse);
      // Unauthenticated user bounced to login
      expect(RouteAccessGuard.evaluate(session: null, path: '/management/plant-head'), '/management/login');
      expect(RouteAccessGuard.evaluate(session: null, path: '/employee/dashboard'), '/employee/login');
    });

    test('13. Employee cannot access another employee\'s earnings', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      expect(container.read(demoAppProvider.notifier).loginEmployee('00102', '1234'), isTrue);
      final emp2Jobs = container.read(employeeOwnJobsProvider);
      // Job-106 belongs exclusively to 00101 (Rajesh Patil) — MUST NOT appear for 00102!
      expect(emp2Jobs.any((j) => j.id == 'job-106'), isFalse);
      // Company-wide financial selector MUST be empty for employees!
      expect(container.read(companyFinancialJobsProvider), isEmpty);
    });

    test('15 & 16. Logout & role switch clear financial UI state completely', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      // Login as Plant Head -> sees financial jobs & audit logs
      container.read(demoAppProvider.notifier).loginManagementSession(acct(UserRole.plantHead));
      expect(container.read(companyFinancialJobsProvider), isNotEmpty);
      expect(container.read(auditLogsProvider), isNotEmpty);

      // Logout -> wiped!
      container.read(demoAppProvider.notifier).logoutManagement();
      expect(container.read(demoAppProvider).session, isNull);
      expect(container.read(companyFinancialJobsProvider), isEmpty);
      expect(container.read(auditLogsProvider), isEmpty);
      expect(container.read(quantityOnlyJobsProvider), isEmpty);

      // Switch to Production Supervisor -> zero financial data or audit logs!
      container.read(demoAppProvider.notifier).loginManagementSession(acct(UserRole.productionSupervisor));
      expect(container.read(companyFinancialJobsProvider), isEmpty);
      expect(container.read(auditLogsProvider), isEmpty);
    });

    test('19. Quantity & Quality export models contain ZERO financial keys', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      container.read(demoAppProvider.notifier).loginManagementSession(acct(UserRole.productionSupervisor));
      final qtyRow = container.read(quantityOnlyJobsProvider).first.toSafeExportRow();
      for (final forbidden in ['rate', 'earning', 'amount', 'cost', 'percentage', 'inr']) {
        expect(qtyRow.keys.any((k) => k.toLowerCase().contains(forbidden)), isFalse);
      }

      container.read(demoAppProvider.notifier).loginManagementSession(acct(UserRole.qualitySupervisor));
      final qcRow = container.read(qualityOnlyInspectionsProvider).first.toSafeExportRow();
      for (final forbidden in ['rate', 'earning', 'amount', 'cost', 'percentage', 'inr']) {
        expect(qcRow.keys.any((k) => k.toLowerCase().contains(forbidden)), isFalse);
      }
    });

    test('07/08 & 10/11 runtime mutation guards reject unauthorized actions', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final notifier = container.read(demoAppProvider.notifier);
      final state = container.read(demoAppProvider);

      final pendingFpi = state.inspections.firstWhere((r) => r.status == FpiStatus.pendingQualityApproval);
      final pendingJob = state.jobs.firstWhere((j) => j.id == 'job-103'); // FPI approved

      // Production Supervisor CANNOT approve FPI
      notifier.loginManagementSession(acct(UserRole.productionSupervisor));
      expect(notifier.decideInspection(report: pendingFpi, decision: FpiStatus.approved, remarks: 'x'), isFalse);

      // Quality Supervisor CANNOT approve production quantity
      notifier.loginManagementSession(acct(UserRole.qualitySupervisor));
      expect(notifier.approveProductionJob(pendingJob), isFalse);
      // Quality Supervisor CAN approve FPI
      expect(notifier.decideInspection(report: pendingFpi, decision: FpiStatus.approved, remarks: 'Verified OK'), isTrue);

      // Production Supervisor CAN approve quantity on FPI-cleared job
      notifier.loginManagementSession(acct(UserRole.productionSupervisor));
      expect(notifier.approveProductionJob(pendingJob), isTrue);

      // Operational Head CANNOT toggle Business Units or Devices
      notifier.loginManagementSession(acct(UserRole.operationalHead));
      expect(notifier.toggleBusinessUnit(state.businessUnits.first, activate: true), isFalse);
      expect(notifier.setDeviceStatus(state.devices.first, 'revoked'), isFalse);
    });
  });

  group('Stage 1.1 Widget & Navigation Separation Tests', () {
    testWidgets('17. Logout clears session & redirects away from protected screen', (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final container = ProviderContainer();
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const VmiplProTrackApp(),
        ),
      );
      await tester.pumpAndSettle();

      container.read(demoAppProvider.notifier).loginManagementSession(acct(UserRole.plantHead));
      container.read(appRouterProvider).go('/management/plant-head');
      await tester.pumpAndSettle();
      expect(find.text('Plant Overview'), findsWidgets);

      // Attempt logout -> GoRouter redirects immediately to login; session null.
      container.read(demoAppProvider.notifier).logoutManagement();
      await tester.pumpAndSettle();
      expect(find.text('Admin Login'), findsWidgets);

      // Attempt manual protected URL -> stays blocked at login!
      container.read(appRouterProvider).go('/management/plant-head');
      await tester.pumpAndSettle();
      expect(find.text('Admin Login'), findsWidgets);
      expect(find.text('Plant Overview'), findsNothing);
    });

    testWidgets('18 & 20. Production Supervisor mobile drawer hides ALL admin & financial modules', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final container = ProviderContainer();
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const VmiplProTrackApp(),
        ),
      );
      container.read(demoAppProvider.notifier).loginManagementSession(acct(UserRole.productionSupervisor));
      container.read(appRouterProvider).go('/management/production-supervisor');
      await tester.pumpAndSettle();

      expect(find.text('Production Control'), findsOneWidget);
      expect(find.textContaining('₹'), findsNothing); // ZERO rupee values anywhere!
      expect(tester.takeException(), isNull);

      // Open mobile drawer and verify forbidden modules are absent
      final scaffoldState = tester.firstState<ScaffoldState>(find.byType(Scaffold));
      scaffoldState.openDrawer();
      await tester.pumpAndSettle();

      expect(find.text('Approve Production'), findsOneWidget);
      expect(find.text('Master Data'), findsNothing);
      expect(find.text('Employee Earnings'), findsNothing);
      expect(find.text('Contractor Earnings'), findsNothing);
      expect(find.text('Business Unit Management'), findsNothing);
      expect(find.text('Device Management'), findsNothing);
      expect(find.text('Audit Logs'), findsNothing);
      expect(find.text('Excel Import'), findsNothing);
    });

    testWidgets('Quality Supervisor dashboard displays ZERO financial figures', (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final container = ProviderContainer();
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const VmiplProTrackApp(),
        ),
      );
      container.read(demoAppProvider.notifier).loginManagementSession(acct(UserRole.qualitySupervisor));
      container.read(appRouterProvider).go('/management/quality-supervisor');
      await tester.pumpAndSettle();

      expect(find.text('Quality Control'), findsWidgets);
      expect(find.textContaining('₹'), findsNothing); // ZERO rupee symbols!
      expect(find.text('Approve Quantity'), findsNothing);
      expect(find.text('Master Data'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });
}
