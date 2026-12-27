import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../data/demo/demo_state.dart';
import '../../features/auth/password_recovery_state.dart';
import '../../features/auth/reset_password_screen.dart';
import '../../features/auth/vmi_login_screen.dart';
import '../../features/employee/employee_dashboard_screen.dart';
import '../../features/employee/employee_workflow_screens.dart';
import '../../features/management/admin_preview_screens.dart';
import '../../features/management/earnings_management_screen.dart';
import '../../features/management/in_process_inspection_screen.dart';
import '../../features/management/monthly_closing_screen.dart';
import '../../features/management/operational_head_views.dart';
import '../../features/management/plant_head_views.dart';
import '../../features/management/production_management_dashboard.dart';
import '../../features/management/production_supervisor_views.dart';
import '../../features/management/quality_management_dashboard.dart';
import '../../features/management/quality_supervisor_views.dart';
import '../../features/management/role_section_views.dart';
import '../../features/reports/report_centre_screen.dart';
import '../../features/reports/report_engine.dart';
import '../../features/masters/drawing_and_balloon_screens.dart';
import '../../features/masters/excel_setup_center_screen.dart';
import '../../features/masters/google_sheets_settings_screen.dart';
import '../../features/masters/master_crud_screens.dart';
import '../../features/masters/master_hub_screen.dart';
import '../../features/masters/part_master_screen.dart';
import '../../features/masters/settings_console_screen.dart';
import '../security/rbac.dart';

/// Listenable bridge so GoRouter re-evaluates [RouteAccessGuard] immediately
/// whenever a user logs in, switches roles, or logs out.
class _SessionRefreshNotifier extends ChangeNotifier {
  _SessionRefreshNotifier(Ref ref) {
    ref.listen<int>(
      demoAppProvider.select((s) => s.sessionEpoch),
      (_, _) => notifyListeners(),
    );
    ref.listen<bool>(
      passwordRecoveryProvider.select((s) => s.isActive),
      (_, _) => notifyListeners(),
    );
  }
}

final appRouterProvider = Provider<GoRouter>((ref) {
  final refresh = _SessionRefreshNotifier(ref);
  ref.onDispose(refresh.dispose);
  final initialRecoveryActive = ref.read(passwordRecoveryProvider).isActive;

  return GoRouter(
    initialLocation: initialRecoveryActive ? '/reset-password' : '/',
    refreshListenable: refresh,
    redirect: (_, state) {
      final recoveryActive = ref.read(passwordRecoveryProvider).isActive;
      if (recoveryActive) {
        return state.uri.path == '/reset-password' ? null : '/reset-password';
      }
      final session = ref.read(demoAppProvider).session;
      return RouteAccessGuard.evaluate(
        session: session,
        path: state.uri.path,
      );
    },
    routes: [
      GoRoute(
        path: '/',
        builder: (_, _) => const VmiUnifiedLoginScreen(),
      ),
      GoRoute(
        path: '/reset-password',
        builder: (_, _) => const ResetPasswordScreen(),
      ),
      // ------------------ Employee Tablet Portal ------------------
      GoRoute(
        path: '/employee/login',
        builder: (_, _) => const VmiUnifiedLoginScreen(),
      ),
      GoRoute(
        path: '/employee/dashboard',
        builder: (_, _) => const EmployeeDashboardScreen(),
      ),
      GoRoute(
        path: '/employee/start-production',
        builder: (_, _) => const StartProductionScreen(),
      ),
      GoRoute(
        path: '/employee/active-jobs',
        builder: (_, _) => const ActiveProductionScreen(),
      ),
      GoRoute(
        path: '/employee/fpi/:jobId',
        builder: (_, state) {
          final jobId = state.pathParameters['jobId']!;
          final sessionId = ref.read(demoAppProvider).session?.userId ?? 'anon';
          return FpiEntryScreen(
            key: ValueKey('fpi_${sessionId}_$jobId'),
            jobId: jobId,
          );
        },
      ),
      GoRoute(
        path: '/employee/complete/:jobId',
        builder: (_, state) {
          final jobId = state.pathParameters['jobId']!;
          final sessionId = ref.read(demoAppProvider).session?.userId ?? 'anon';
          return ProductionCompletionScreen(
            key: ValueKey('complete_${sessionId}_$jobId'),
            jobId: jobId,
          );
        },
      ),
      GoRoute(
        path: '/employee/history',
        builder: (_, _) => const EmployeeProductionHistoryScreen(),
      ),
      GoRoute(
        path: '/employee/earnings',
        builder: (_, _) => const EmployeeEarningsScreen(),
      ),

      // ------------------ Management Portal Login ------------------
      GoRoute(
        path: '/management/login',
        builder: (_, _) => const VmiUnifiedLoginScreen(openAdminOnLoad: true),
      ),

      // ------------------ Plant Head Routes ------------------
      GoRoute(
        path: '/management/plant-head',
        builder: (_, _) => const PlantHeadDashboardScreen(),
      ),
      GoRoute(
        path: '/management/live-production',
        builder: (_, _) => const ProductionManagementDashboard(
          activeRoute: '/management/live-production',
          title: 'Live Production',
          showFinancialEstimate: true,
          initialTab: 0,
        ),
      ),
      GoRoute(
        path: '/management/production-approvals',
        builder: (_, _) => const ProductionManagementDashboard(
          activeRoute: '/management/production-approvals',
          title: 'Production Management',
          showFinancialEstimate: true,
          initialTab: 1,
        ),
      ),
      GoRoute(
        path: '/management/quality-management',
        builder: (_, _) => const QualityManagementDashboard(
          activeRoute: '/management/quality-management',
          title: 'Quality Management (Read-Only)',
          allowActions: false,
          initialTab: 0,
        ),
      ),
      GoRoute(
        path: '/management/employee-earnings',
        builder: (_, _) => const EarningsManagementScreen(
          activeRoute: '/management/employee-earnings',
          title: 'Earnings Analysis',
          initialGroupBy: EarningsGroupBy.employee,
        ),
      ),
      GoRoute(
        path: '/management/labour-cost',
        builder: (_, _) => const EarningsManagementScreen(
          activeRoute: '/management/labour-cost',
          title: 'Labour Cost Analysis',
          initialGroupBy: EarningsGroupBy.businessUnit,
        ),
      ),
      GoRoute(
        path: '/management/contractor-earnings',
        builder: (_, _) => const EarningsManagementScreen(
          activeRoute: '/management/contractor-earnings',
          title: 'Contractor Earnings',
          initialGroupBy: EarningsGroupBy.contractor,
        ),
      ),
      GoRoute(
        path: '/management/masters',
        builder: (_, _) => const MasterDataHubScreenV2(),
      ),
      GoRoute(
        path: '/management/masters/readiness',
        builder: (_, _) => const MasterReadinessDashboardScreen(),
      ),
      GoRoute(
        path: '/management/masters/employees',
        builder: (_, _) => const EmployeeMasterScreen(),
      ),
      GoRoute(
        path: '/management/masters/contractors',
        builder: (_, _) => const ContractorMasterScreen(),
      ),
      GoRoute(
        path: '/management/masters/customers',
        builder: (_, _) => const CustomerMasterScreen(),
      ),
      GoRoute(
        path: '/management/masters/shifts',
        builder: (_, _) => const ShiftMasterScreen(),
      ),
      GoRoute(
        path: '/management/masters/operations',
        builder: (_, _) => const OperationMasterScreen(),
      ),
      GoRoute(
        path: '/management/masters/machines',
        builder: (_, _) => const MachineMasterScreen(),
      ),
      GoRoute(
        path: '/management/masters/part-operations',
        builder: (_, _) => const PartOperationMappingScreen(),
      ),
      GoRoute(
        path: '/management/masters/parts',
        builder: (_, _) => const PartMasterListScreen(),
      ),
      GoRoute(
        path: '/management/masters/parts/:partId',
        builder: (_, state) =>
            PartDetailScreen(partId: state.pathParameters['partId']!),
      ),
      GoRoute(
        path: '/management/masters/piece-rates',
        builder: (_, _) => const PieceRateMasterScreen(),
      ),
      GoRoute(
        path: '/management/masters/groups',
        builder: (_, _) => const GroupMasterScreen(),
      ),
      GoRoute(
        path: '/management/masters/fpi-templates',
        builder: (_, _) => const FpiTemplateMasterScreen(),
      ),
      GoRoute(
        path: '/management/masters/instruments',
        builder: (_, _) => const InstrumentMasterScreen(),
      ),
      GoRoute(
        path: '/management/masters/rejection-reasons',
        builder: (_, _) => const ReasonMasterScreen(isRework: false),
      ),
      GoRoute(
        path: '/management/masters/rework-reasons',
        builder: (_, _) => const ReasonMasterScreen(isRework: true),
      ),
      GoRoute(
        path: '/management/masters/drawings',
        builder: (_, _) => const EngineeringDocumentMasterScreen(),
      ),
      GoRoute(
        path: '/management/masters/drawings/view/:docId',
        builder: (_, state) =>
            DrawingViewerScreen(docId: state.pathParameters['docId']!),
      ),
      GoRoute(
        path: '/management/masters/balloon-editor/:docId',
        builder: (_, state) => InteractiveBalloonEditorScreen(
            docId: state.pathParameters['docId']!),
      ),
      GoRoute(
        path: '/management/masters/user-roles',
        builder: (_, _) => const UserRoleMasterScreen(),
      ),
      GoRoute(
        path: '/management/masters/settings',
        builder: (_, _) => const ApplicationSettingsScreen(),
      ),
      GoRoute(
        path: '/management/excel-import',
        builder: (_, _) => const ExcelSetupCenterScreen(),
      ),
      GoRoute(
        path: '/management/reports',
        builder: (_, _) => const ReportCentreScreen(
          activeRoute: '/management/reports',
          title: 'Reports & Analytics',
        ),
      ),
      GoRoute(
        path: '/management/users',
        builder: (_, _) => const UserManagementScreen(),
      ),
      GoRoute(
        path: '/management/devices',
        builder: (_, _) => const RegisteredTabletsScreen(),
      ),
      GoRoute(
        path: '/management/business-units',
        builder: (_, _) => const BusinessUnitSettingsScreen(),
      ),
      GoRoute(
        path: '/management/monthly-closing',
        builder: (_, _) => const MonthlyClosingScreen(),
      ),
      GoRoute(
        path: '/management/audit-logs',
        builder: (_, _) => const AuditLogsScreen(),
      ),
      GoRoute(
        path: '/management/settings',
        builder: (_, _) => const SettingsHubScreen(),
      ),

      // ------------------ Operational Head Routes ------------------
      GoRoute(
        path: '/management/operational-head',
        builder: (_, _) => const OperationalHeadDashboardScreen(),
      ),
      GoRoute(
        path: '/management/ops/live-production',
        builder: (_, _) => const ProductionManagementDashboard(
          activeRoute: '/management/ops/live-production',
          title: 'Live Production (Active BUs)',
          showFinancialEstimate: true,
          initialTab: 0,
        ),
      ),
      GoRoute(
        path: '/management/ops/bu-performance',
        builder: (_, _) => const ReportCentreScreen(
          activeRoute: '/management/ops/bu-performance',
          title: 'Business Unit Performance',
          initialCategory: ReportCategory.management,
        ),
      ),
      GoRoute(
        path: '/management/ops/approvals',
        builder: (_, _) => const ProductionManagementDashboard(
          activeRoute: '/management/ops/approvals',
          title: 'Production Management',
          showFinancialEstimate: true,
          initialTab: 1,
        ),
      ),
      GoRoute(
        path: '/management/ops/quality',
        builder: (_, _) => const QualityManagementDashboard(
          activeRoute: '/management/ops/quality',
          title: 'Quality Monitoring (Read-Only)',
          allowActions: false,
          initialTab: 0,
        ),
      ),
      GoRoute(
        path: '/management/ops/productivity',
        builder: (_, _) => const ProductionManagementDashboard(
          activeRoute: '/management/ops/productivity',
          title: 'Employee Productivity',
          showFinancialEstimate: true,
          initialTab: 5,
        ),
      ),
      GoRoute(
        path: '/management/ops/earnings',
        builder: (_, _) => const EarningsManagementScreen(
          activeRoute: '/management/ops/earnings',
          title: 'Employee Earnings (Read-Only)',
          initialGroupBy: EarningsGroupBy.employee,
        ),
      ),
      GoRoute(
        path: '/management/ops/labour-cost',
        builder: (_, _) => const EarningsManagementScreen(
          activeRoute: '/management/ops/labour-cost',
          title: 'Labour Cost Analysis (Read-Only)',
          initialGroupBy: EarningsGroupBy.businessUnit,
        ),
      ),
      GoRoute(
        path: '/management/ops/reports',
        builder: (_, _) => const ReportCentreScreen(
          activeRoute: '/management/ops/reports',
          title: 'Operational Reports',
        ),
      ),
      GoRoute(
        path: '/management/ops/alerts',
        builder: (_, _) => const ProductionManagementDashboard(
          activeRoute: '/management/ops/alerts',
          title: 'Alerts and Exceptions',
          showFinancialEstimate: true,
          initialTab: 3,
        ),
      ),

      // -------- Production Supervisor Routes (ZERO Financials!) --------
      GoRoute(
        path: '/management/production-supervisor',
        builder: (_, _) => const ProductionSupervisorDashboardScreen(),
      ),
      GoRoute(
        path: '/management/prod/active',
        builder: (_, _) => const ProductionManagementDashboard(
          activeRoute: '/management/prod/active',
          title: 'Active Jobs',
          showFinancialEstimate: false,
          initialTab: 0,
        ),
      ),
      GoRoute(
        path: '/management/prod/approvals',
        builder: (_, _) => const ProductionManagementDashboard(
          activeRoute: '/management/prod/approvals',
          title: 'Approve Production',
          showFinancialEstimate: false,
          initialTab: 1,
        ),
      ),
      GoRoute(
        path: '/management/prod/completed',
        builder: (_, _) => const ProductionManagementDashboard(
          activeRoute: '/management/prod/completed',
          title: 'Completed Production',
          showFinancialEstimate: false,
          initialTab: 2,
        ),
      ),
      GoRoute(
        path: '/management/prod/employees',
        builder: (_, _) => const ProductionManagementDashboard(
          activeRoute: '/management/prod/employees',
          title: 'Employee Production',
          showFinancialEstimate: false,
          initialTab: 5,
        ),
      ),
      GoRoute(
        path: '/management/prod/machines',
        builder: (_, _) => const ReportCentreScreen(
          activeRoute: '/management/prod/machines',
          title: 'Machine Status Report',
          initialCategory: ReportCategory.production,
        ),
      ),
      GoRoute(
        path: '/management/prod/quality',
        builder: (_, _) => const QualityManagementDashboard(
          activeRoute: '/management/prod/quality',
          title: 'Quality Status (Read-Only)',
          allowActions: false,
          initialTab: 0,
        ),
      ),
      GoRoute(
        path: '/management/prod/rejections',
        builder: (_, _) => const ProductionManagementDashboard(
          activeRoute: '/management/prod/rejections',
          title: 'Rejection and Rework',
          showFinancialEstimate: false,
          initialTab: 5,
        ),
      ),
      GoRoute(
        path: '/management/prod/report',
        builder: (_, _) => const ReportCentreScreen(
          activeRoute: '/management/prod/report',
          title: 'Daily Production Report',
          initialCategory: ReportCategory.production,
        ),
      ),

      // -------- Quality Supervisor Routes (ZERO Financials / No Qty Approve!) --------
      GoRoute(
        path: '/management/quality-supervisor',
        builder: (_, _) => const QualitySupervisorDashboardScreen(),
      ),
      GoRoute(
        path: '/management/qc/pending',
        builder: (_, _) => const QualityManagementDashboard(
          activeRoute: '/management/qc/pending',
          title: 'Pending Inspection',
          allowActions: true,
          initialTab: 0,
        ),
      ),
      GoRoute(
        path: '/management/qc/approved',
        builder: (_, _) => const QualityManagementDashboard(
          activeRoute: '/management/qc/approved',
          title: 'Approved Inspection',
          allowActions: false,
          initialTab: 1,
        ),
      ),
      GoRoute(
        path: '/management/qc/rejected',
        builder: (_, _) => const QualityManagementDashboard(
          activeRoute: '/management/qc/rejected',
          title: 'Rejected FPI Reports',
          allowActions: false,
          initialTab: 2,
        ),
      ),
      GoRoute(
        path: '/management/qc/reinspection',
        builder: (_, _) => const QualityManagementDashboard(
          activeRoute: '/management/qc/reinspection',
          title: 'Reinspection Queue',
          allowActions: true,
          initialTab: 3,
        ),
      ),
      GoRoute(
        path: '/management/qc/holds',
        builder: (_, _) => const QualityManagementDashboard(
          activeRoute: '/management/qc/holds',
          title: 'Quality Hold',
          allowActions: true,
          initialTab: 4,
        ),
      ),
      GoRoute(
        path: '/management/qc/history',
        builder: (_, _) => const QualityManagementDashboard(
          activeRoute: '/management/qc/history',
          title: 'Inspection History',
          allowActions: false,
          initialTab: 5,
        ),
      ),
      GoRoute(
        path: '/management/qc/rejections',
        builder: (_, _) => const ReportCentreScreen(
          activeRoute: '/management/qc/rejections',
          title: 'Rejection Analysis',
          initialCategory: ReportCategory.quality,
        ),
      ),
      GoRoute(
        path: '/management/qc/reports',
        builder: (_, _) => const ReportCentreScreen(
          activeRoute: '/management/qc/reports',
          title: 'Inspection Reports',
          initialCategory: ReportCategory.quality,
        ),
      ),
      GoRoute(
        path: '/management/qc/drawings',
        builder: (_, _) =>
            const EngineeringDocumentMasterScreen(readOnlyQc: true),
      ),
      GoRoute(
        path: '/management/qc/drawings/view/:docId',
        builder: (_, state) => DrawingViewerScreen(
          docId: state.pathParameters['docId']!,
          readOnlyQc: true,
        ),
      ),

      // -------- In-Process Inspection Role (ZERO Financials!) --------
      GoRoute(
        path: '/management/in-process-inspection',
        builder: (_, _) => const InProcessInspectionDashboardScreen(),
      ),
      GoRoute(
        path: '/management/settings/google-sheets',
        builder: (_, _) => const GoogleSheetsSettingsScreen(),
      ),
    ],
  );
});
