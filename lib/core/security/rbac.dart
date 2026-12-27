/// Centralized Role-Based Access Control (RBAC) architecture for VMIPL ProTrack.
///
/// NOTE: Stage 1.1 enforces these rules in the Flutter demo client to eliminate
/// cross-role UI leakage. Production security MUST mirror every rule in
/// PostgreSQL Row Level Security (RLS), restricted views, and server-side RPCs
/// during Stage 2.
library;

import '../../domain/entities/entities.dart';

/// Granular deny-by-default permissions across navigation, data and actions.
enum AppPermission {
  // Financial & earnings visibility
  viewAllEmployeeEarnings,
  viewContractorEarnings,
  viewLabourCostAnalysis,
  viewOwnEarnings,
  viewPieceRates,
  managePieceRates,
  manageGroupPercentages,
  manageMonthlyClosing,

  // Production monitoring & approvals
  viewAllActiveBuProduction,
  viewAssignedBuProduction,
  viewOwnProduction,
  startProduction,
  submitProductionQuantity,
  approveProductionQuantity,
  returnProductionQuantity,
  viewProductionReports,

  // Quality & FPI
  submitFpiObservations,
  viewQualityStatus,
  approveFpi,
  rejectFpi,
  requestReinspection,
  manageQualityHolds,
  viewQualityReports,
  viewDrawingsAndSops,
  manageFpiTemplates,

  // Operational & exceptions
  viewBuPerformance,
  viewEmployeeProductivity,
  viewAlertsAndExceptions,
  viewOperationalReports,

  // Administration (Plant Head only by default)
  manageMasterData,
  manageEmployees,
  manageContractors,
  manageExcelImport,
  manageUsers,
  managePins,
  manageDevices,
  manageBusinessUnits,
  viewAuditLogs,
  manageSystemSettings,
  viewReportsAndAnalytics,
}

/// Authorized Business Unit scope. Immutable once assigned to a session.
class BusinessUnitScope {
  const BusinessUnitScope._({
    required this.includeAll,
    required this.activeOnly,
    required this.assignedBuIds,
    required this.label,
  });

  /// Full access including inactive business units (Plant Head only).
  const BusinessUnitScope.all()
      : this._(
          includeAll: true,
          activeOnly: false,
          assignedBuIds: const {},
          label: 'All Business Units (Incl. Inactive)',
        );

  /// Access across all currently active business units (Operational Head).
  const BusinessUnitScope.allActive()
      : this._(
          includeAll: true,
          activeOnly: true,
          assignedBuIds: const {},
          label: 'All Active Business Units',
        );

  /// Restricted strictly to specific assigned business units.
  const BusinessUnitScope.assigned({
    required Set<String> buIds,
    required String label,
  }) : this._(
          includeAll: false,
          activeOnly: true,
          assignedBuIds: buIds,
          label: label,
        );

  final bool includeAll;
  final bool activeOnly;
  final Set<String> assignedBuIds;
  final String label;

  bool allows(BusinessUnit bu) {
    if (activeOnly && !bu.isActive) return false;
    if (includeAll) return true;
    return assignedBuIds.contains(bu.id);
  }

  bool allowsBuId(String buId, {required bool buIsActive}) {
    if (activeOnly && !buIsActive) return false;
    if (includeAll) return true;
    return assignedBuIds.contains(buId);
  }
}

/// Authenticated user session bound to a single role and immutable BU scope.
class AuthenticatedSession {
  const AuthenticatedSession({
    required this.userId,
    required this.fullName,
    required this.designation,
    required this.emailOrCode,
    required this.role,
    required this.buScope,
    this.employeeId,
  });

  final String userId;
  final String fullName;
  final String designation;
  final String emailOrCode;
  final UserRole role;
  final BusinessUnitScope buScope;
  final String? employeeId;

  bool get isEmployee => role == UserRole.employee;
  bool get isManagement => !isEmployee;
}

/// Deny-by-default centralized permission resolver.
class PermissionService {
  const PermissionService._();

  static const Set<AppPermission> _plantHeadPermissions = {
    // Full administrative, financial, operational and quality visibility
    AppPermission.viewAllEmployeeEarnings,
    AppPermission.viewContractorEarnings,
    AppPermission.viewLabourCostAnalysis,
    AppPermission.viewPieceRates,
    AppPermission.managePieceRates,
    AppPermission.manageGroupPercentages,
    AppPermission.manageMonthlyClosing,
    AppPermission.viewAllActiveBuProduction,
    AppPermission.viewAssignedBuProduction,
    AppPermission.approveProductionQuantity,
    AppPermission.returnProductionQuantity,
    AppPermission.viewProductionReports,
    AppPermission.viewQualityStatus,
    AppPermission.viewQualityReports,
    AppPermission.viewDrawingsAndSops,
    AppPermission.manageFpiTemplates,
    AppPermission.viewBuPerformance,
    AppPermission.viewEmployeeProductivity,
    AppPermission.viewAlertsAndExceptions,
    AppPermission.viewOperationalReports,
    AppPermission.manageMasterData,
    AppPermission.manageEmployees,
    AppPermission.manageContractors,
    AppPermission.manageExcelImport,
    AppPermission.manageUsers,
    AppPermission.managePins,
    AppPermission.manageDevices,
    AppPermission.manageBusinessUnits,
    AppPermission.viewAuditLogs,
    AppPermission.manageSystemSettings,
    AppPermission.viewReportsAndAnalytics,
    // NOTE: Mandatory Quality Supervisor FPI approval workflow is preserved!
    // Plant Head does NOT automatically bypass FPI approval.
  };

  static const Set<AppPermission> _operationalHeadPermissions = {
    // Operational monitoring across all active BUs + READ-ONLY financials
    AppPermission.viewAllActiveBuProduction,
    AppPermission.viewBuPerformance,
    AppPermission.approveProductionQuantity,
    AppPermission.returnProductionQuantity,
    AppPermission.viewQualityStatus,
    AppPermission.viewEmployeeProductivity,
    AppPermission.viewAllEmployeeEarnings, // Read-only
    AppPermission.viewLabourCostAnalysis, // Read-only
    AppPermission.viewOperationalReports,
    AppPermission.viewAlertsAndExceptions,
    AppPermission.viewProductionReports,
    AppPermission.viewQualityReports,
    AppPermission.viewDrawingsAndSops,
    // Explicitly NO: managePieceRates, manageEmployees, manageContractors,
    // manageGroupPercentages, manageFpiTemplates, manageExcelImport,
    // manageUsers, manageDevices, manageBusinessUnits, manageSystemSettings,
    // viewAuditLogs, manageMonthlyClosing, managePins, approveFpi.
  };

  static const Set<AppPermission> _productionSupervisorPermissions = {
    // Assigned BU production quantity & status ONLY — ZERO financial permissions!
    AppPermission.viewAssignedBuProduction,
    AppPermission.approveProductionQuantity,
    AppPermission.returnProductionQuantity,
    AppPermission.viewQualityStatus,
    AppPermission.viewProductionReports,
    // Explicitly NO financial permissions, NO FPI approval, NO admin permissions!
  };

  static const Set<AppPermission> _qualitySupervisorPermissions = {
    // Authorized BU quality & FPI workflow ONLY — ZERO financial or qty approval!
    AppPermission.viewQualityStatus,
    AppPermission.approveFpi,
    AppPermission.rejectFpi,
    AppPermission.requestReinspection,
    AppPermission.manageQualityHolds,
    AppPermission.viewQualityReports,
    AppPermission.viewDrawingsAndSops,
    // Explicitly NO financial permissions, NO qty approval, NO admin permissions!
  };

  static const Set<AppPermission> _inProcessInspectionPermissions = {
    // Primary FPI approver + active in-process checks, holds & drawings — ZERO financials, NO master editing!
    AppPermission.viewQualityStatus,
    AppPermission.approveFpi,
    AppPermission.rejectFpi,
    AppPermission.requestReinspection,
    AppPermission.manageQualityHolds,
    AppPermission.viewQualityReports,
    AppPermission.viewDrawingsAndSops,
  };

  static const Set<AppPermission> _employeePermissions = {
    AppPermission.viewOwnProduction,
    AppPermission.startProduction,
    AppPermission.submitProductionQuantity,
    AppPermission.submitFpiObservations,
    AppPermission.viewOwnEarnings,
    AppPermission.viewPieceRates, // Own applicable rate on start screen
  };

  static Set<AppPermission> permissionsFor(UserRole role) => switch (role) {
        UserRole.plantHead => _plantHeadPermissions,
        UserRole.operationalHead => _operationalHeadPermissions,
        UserRole.productionSupervisor => _productionSupervisorPermissions,
        UserRole.qualitySupervisor => _qualitySupervisorPermissions,
        UserRole.inProcessInspection => _inProcessInspectionPermissions,
        UserRole.employee => _employeePermissions,
      };

  static bool has(AuthenticatedSession? session, AppPermission permission) {
    if (session == null) return false;
    return permissionsFor(session.role).contains(permission);
  }

  /// Helper: returns true only if role may view monetary values across employees.
  static bool canViewCompanyFinancials(AuthenticatedSession? session) =>
      has(session, AppPermission.viewAllEmployeeEarnings) ||
      has(session, AppPermission.viewLabourCostAnalysis);
}

class RoleDashboardConfig {
  const RoleDashboardConfig({
    required this.title,
    required this.homeRoute,
    required this.subtitle,
  });

  final String title;
  final String homeRoute;
  final String subtitle;

  static RoleDashboardConfig forRole(UserRole role) => switch (role) {
        UserRole.plantHead => const RoleDashboardConfig(
            title: 'Plant Overview',
            homeRoute: '/management/plant-head',
            subtitle: 'Executive Administration & Financial Control',
          ),
        UserRole.operationalHead => const RoleDashboardConfig(
            title: 'Operations Overview',
            homeRoute: '/management/operational-head',
            subtitle: 'Active Business Units • Read-Only Financials',
          ),
        UserRole.productionSupervisor => const RoleDashboardConfig(
            title: 'Production Control',
            homeRoute: '/management/production-supervisor',
            subtitle: 'Quantity Verification & Shop-Floor Tracking (No Financials)',
          ),
        UserRole.qualitySupervisor => const RoleDashboardConfig(
            title: 'Quality Control',
            homeRoute: '/management/quality-supervisor',
            subtitle: 'FPI Clearance, Holds & Rejections (No Financials)',
          ),
        UserRole.inProcessInspection => const RoleDashboardConfig(
            title: 'In-Process Inspection',
            homeRoute: '/management/in-process-inspection',
            subtitle: 'Live Process Checks, Holds & Drawing Reference (No Financials)',
          ),
        UserRole.employee => const RoleDashboardConfig(
            title: 'My Production',
            homeRoute: '/employee/dashboard',
            subtitle: 'Personal Jobs & Piece-Rate Earnings',
          ),
      };
}

class RoleNavItem {
  const RoleNavItem({
    required this.label,
    required this.route,
    required this.iconName,
    required this.requiredPermission,
  });

  final String label;
  final String route;
  final String iconName;
  final AppPermission requiredPermission;
}

/// Strictly role-specific navigation menus.
/// Every item also declares a required [AppPermission] checked at render time.
class RoleNavigationConfiguration {
  const RoleNavigationConfiguration._();

  static List<RoleNavItem> itemsFor(AuthenticatedSession? session) {
    if (session == null) return const [];
    final raw = switch (session.role) {
      UserRole.plantHead => _plantHeadNav,
      UserRole.operationalHead => _operationalHeadNav,
      UserRole.productionSupervisor => _productionSupervisorNav,
      UserRole.qualitySupervisor => _qualitySupervisorNav,
      UserRole.inProcessInspection => _inProcessInspectionNav,
      UserRole.employee => const <RoleNavItem>[],
    };
    return raw
        .where((item) => PermissionService.has(session, item.requiredPermission))
        .toList(growable: false);
  }

  static const _plantHeadNav = <RoleNavItem>[
    RoleNavItem(label: 'Dashboard', route: '/management/plant-head', iconName: 'dashboard', requiredPermission: AppPermission.viewAllEmployeeEarnings),
    RoleNavItem(label: 'Production', route: '/management/production-approvals', iconName: 'fact_check', requiredPermission: AppPermission.approveProductionQuantity),
    RoleNavItem(label: 'Quality', route: '/management/quality-management', iconName: 'verified', requiredPermission: AppPermission.viewQualityStatus),
    RoleNavItem(label: 'Earnings', route: '/management/employee-earnings', iconName: 'rupee', requiredPermission: AppPermission.viewAllEmployeeEarnings),
    RoleNavItem(label: 'Master Data', route: '/management/masters', iconName: 'dataset', requiredPermission: AppPermission.manageMasterData),
    RoleNavItem(label: 'Reports', route: '/management/reports', iconName: 'assessment', requiredPermission: AppPermission.viewReportsAndAnalytics),
    RoleNavItem(label: 'Settings', route: '/management/settings', iconName: 'settings', requiredPermission: AppPermission.manageSystemSettings),
  ];

  static const _operationalHeadNav = <RoleNavItem>[
    RoleNavItem(label: 'Dashboard', route: '/management/operational-head', iconName: 'dashboard', requiredPermission: AppPermission.viewBuPerformance),
    RoleNavItem(label: 'Production', route: '/management/ops/approvals', iconName: 'fact_check', requiredPermission: AppPermission.approveProductionQuantity),
    RoleNavItem(label: 'Quality', route: '/management/ops/quality', iconName: 'verified', requiredPermission: AppPermission.viewQualityStatus),
    RoleNavItem(label: 'Earnings', route: '/management/ops/earnings', iconName: 'rupee', requiredPermission: AppPermission.viewAllEmployeeEarnings),
    RoleNavItem(label: 'Reports', route: '/management/ops/reports', iconName: 'assessment', requiredPermission: AppPermission.viewOperationalReports),
  ];

  static const _productionSupervisorNav = <RoleNavItem>[
    RoleNavItem(label: 'Dashboard', route: '/management/production-supervisor', iconName: 'dashboard', requiredPermission: AppPermission.viewAssignedBuProduction),
    RoleNavItem(label: 'Active Jobs', route: '/management/prod/active', iconName: 'precision', requiredPermission: AppPermission.viewAssignedBuProduction),
    RoleNavItem(label: 'Approve Production', route: '/management/prod/approvals', iconName: 'fact_check', requiredPermission: AppPermission.approveProductionQuantity),
    RoleNavItem(label: 'Completed Production', route: '/management/prod/completed', iconName: 'check_circle', requiredPermission: AppPermission.viewAssignedBuProduction),
    RoleNavItem(label: 'Quality Status', route: '/management/prod/quality', iconName: 'verified', requiredPermission: AppPermission.viewQualityStatus),
    RoleNavItem(label: 'Reports', route: '/management/prod/report', iconName: 'assessment', requiredPermission: AppPermission.viewProductionReports),
  ];

  static const _qualitySupervisorNav = <RoleNavItem>[
    RoleNavItem(label: 'Dashboard', route: '/management/quality-supervisor', iconName: 'dashboard', requiredPermission: AppPermission.viewQualityStatus),
    RoleNavItem(label: 'Pending Inspection', route: '/management/qc/pending', iconName: 'hourglass', requiredPermission: AppPermission.approveFpi),
    RoleNavItem(label: 'Approved Inspection', route: '/management/qc/approved', iconName: 'check_circle', requiredPermission: AppPermission.viewQualityStatus),
    RoleNavItem(label: 'Reinspection', route: '/management/qc/reinspection', iconName: 'refresh', requiredPermission: AppPermission.requestReinspection),
    RoleNavItem(label: 'Quality Hold', route: '/management/qc/holds', iconName: 'pause', requiredPermission: AppPermission.manageQualityHolds),
    RoleNavItem(label: 'Inspection History', route: '/management/qc/history', iconName: 'history', requiredPermission: AppPermission.viewQualityStatus),
    RoleNavItem(label: 'Reports', route: '/management/qc/reports', iconName: 'assessment', requiredPermission: AppPermission.viewQualityReports),
  ];

  static const _inProcessInspectionNav = <RoleNavItem>[
    RoleNavItem(label: 'In-Process Dashboard', route: '/management/in-process-inspection', iconName: 'dashboard', requiredPermission: AppPermission.viewQualityStatus),
    RoleNavItem(label: 'Pending FPI', route: '/management/qc/pending', iconName: 'hourglass', requiredPermission: AppPermission.approveFpi),
    RoleNavItem(label: 'Quality Holds', route: '/management/qc/holds', iconName: 'pause', requiredPermission: AppPermission.manageQualityHolds),
    RoleNavItem(label: 'Drawings & SOPs', route: '/management/qc/drawings', iconName: 'description', requiredPermission: AppPermission.viewDrawingsAndSops),
    RoleNavItem(label: 'Quality Reports', route: '/management/qc/reports', iconName: 'assessment', requiredPermission: AppPermission.viewQualityReports),
  ];
}

/// Centralized deny-by-default route access guard.
/// Prevents unauthorized deep links, manual URL edits and back-button access.
class RouteAccessGuard {
  const RouteAccessGuard._();

  static const Set<String> _publicRoutes = {
    '/',
    '/employee/login',
    '/management/login',
    '/reset-password',
  };

  /// Returns null if allowed, or the redirect path if denied.
  static String? evaluate({
    required AuthenticatedSession? session,
    required String path,
  }) {
    if (_publicRoutes.contains(path)) return null;

    // Unauthenticated users are strictly bounced to the matching login screen.
    if (session == null) {
      if (path.startsWith('/employee')) return '/employee/login';
      return '/management/login';
    }

    // Employee routes are ONLY for Employee role.
    if (path.startsWith('/employee')) {
      if (!session.isEmployee) {
        return RoleDashboardConfig.forRole(session.role).homeRoute;
      }
      return null;
    }

    // Management routes are strictly forbidden for Employees.
    if (path.startsWith('/management')) {
      if (session.isEmployee) {
        return '/employee/dashboard';
      }
      final allowedRoutes = RoleNavigationConfiguration.itemsFor(session)
          .map((e) => e.route)
          .toSet();
      final roleAllowedExtra = switch (session.role) {
        UserRole.plantHead => const {
            '/management/live-production',
            '/management/labour-cost',
            '/management/contractor-earnings',
            '/management/excel-import',
            '/management/users',
            '/management/devices',
            '/management/business-units',
            '/management/monthly-closing',
            '/management/audit-logs',
            '/management/settings/google-sheets',
          },
        UserRole.operationalHead => const {
            '/management/ops/live-production',
            '/management/ops/bu-performance',
            '/management/ops/productivity',
            '/management/ops/labour-cost',
            '/management/ops/alerts',
          },
        UserRole.productionSupervisor => const {
            '/management/prod/employees',
            '/management/prod/machines',
            '/management/prod/rejections',
            '/management/prod/report',
          },
        UserRole.qualitySupervisor => const {
            '/management/qc/rejected',
            '/management/qc/rejections',
            '/management/qc/reports',
            '/management/qc/drawings',
          },
        UserRole.inProcessInspection => const {
            '/management/qc/pending',
            '/management/qc/reinspection',
            '/management/qc/holds',
            '/management/qc/reports',
            '/management/qc/drawings',
          },
        UserRole.employee => const <String>{},
      };
      final isMasterSubRoute = path.startsWith('/management/masters/') &&
          PermissionService.has(session, AppPermission.manageMasterData);
      final isSetupSubRoute = path.startsWith('/management/excel-import/') &&
          PermissionService.has(session, AppPermission.manageExcelImport);
      final isQcDrawingSubRoute = path.startsWith('/management/qc/drawings/') &&
          PermissionService.has(session, AppPermission.viewDrawingsAndSops);
      if (!allowedRoutes.contains(path) &&
          !roleAllowedExtra.contains(path) &&
          !isMasterSubRoute &&
          !isSetupSubRoute &&
          !isQcDrawingSubRoute) {
        return RoleDashboardConfig.forRole(session.role).homeRoute;
      }
      return null;
    }

    // Unknown route -> fail closed to role home.
    return RoleDashboardConfig.forRole(session.role).homeRoute;
  }

  /// Helper check for unit tests & UI assertions.
  static bool canAccess({
    required AuthenticatedSession? session,
    required String path,
  }) =>
      evaluate(session: session, path: path) == null;
}
