# VMIPL ProTrack — User Roles & Permission Matrix (Stage 1.1)

**Authorization Policy:** Deny by default. Unauthorized modules are **completely hidden** (never merely disabled) and blocked by centralized `RouteAccessGuard` + role-scoped providers.

> **Important Security Notice:** Stage 1.1 enforces these rules in the Flutter **demo client** (`lib/core/security/rbac.dart`). Client-side checks alone are NOT production security. Stage 2 **must** enforce every permission identically in PostgreSQL Row Level Security (RLS), restricted views, and atomic server-side RPCs.

---

## 1. Centralized RBAC Components
- `UserRole` — 5 roles (`plantHead`, `operationalHead`, `productionSupervisor`, `qualitySupervisor`, `employee`)
- `AppPermission` — 36 granular capabilities separating **financial**, **production quantity**, **quality/FPI**, and **administrative** access
- `BusinessUnitScope` — immutable session scope (`all`, `allActive`, or `assigned(buIds)`)
- `PermissionService` — deny-by-default resolver
- `RoleNavigationConfiguration` — exact role-specific navigation menus (desktop sidebar & mobile drawer)
- `RoleDashboardConfig` — role-specific titles (`Plant Overview`, `Operations Overview`, `Production Control`, `Quality Control`, `My Production`)
- `RouteAccessGuard` — GoRouter `redirect` guard preventing unauthorized URLs, deep links, and back-button restoration after logout

---

## 2. Dashboard Navigation Menus by Role

| Role | Dashboard Title | Menu Count | Key Included Modules | Strictly Excluded |
|---|---|:---:|---|---|
| **Plant Head** (`V. Manohar`) | **Plant Overview** | 16 | Dashboard, Live Production, Production Approvals, Quality Management, Employee Earnings, Labour Cost Analysis, Contractor Earnings, Master Data, Excel Import, Reports & Analytics, User Management, Device Management, Business Unit Management, Monthly Closing, Audit Logs, System Settings | *Direct FPI approval bypass prohibited — QC workflow preserved* |
| **Operational Head** (`A. Deshpande`) | **Operations Overview** | 10 | Dashboard, Live Production, Business Unit Performance, Production Approvals, Quality Monitoring, Employee Productivity, Employee Earnings *(RO)*, Labour Cost Analysis *(RO)*, Operational Reports, Alerts & Exceptions | Master Data, Piece Rate edits, Group %, FPI Templates, Excel Import, Users, PINs, Devices, BU Activation, Settings, Audit Logs, Monthly Closing |
| **Production Supervisor** (`M. Joshi` — Machining BU) | **Production Control** | 9 | Dashboard, Active Production, Pending Approvals, Completed Production, Employee Production, Machine Status, Quality Status, Rejection & Rework, Daily Production Report | **ALL financial data** (rates, earnings, group %, labour cost, contractor payments), other BUs, FPI approval, ALL admin modules |
| **Quality Supervisor** (`Q. Kulkarni`, `R. Deshmukh` — Machining BU) | **Quality Control** | 10 | Dashboard, Pending FPI, Approved FPI, Rejected FPI, Reinspection, Quality Hold, Inspection History, Rejection Analysis, Inspection Reports, Drawing & SOP Reference | **ALL financial data**, Production qty approvals, ALL admin modules |
| **Employee** (e.g., `00101` Rajesh Patil) | **My Production** | Tablet Kiosk | Own dashboard, Start Production, Active Jobs, FPI Entry, Completion, Own Earnings | All management routes, other employees' earnings |

---

## 3. Data Projection Separation
- **`QuantityOnlyJobView`** (`quantityOnlyJobsProvider`) — contains **zero** monetary columns, rate snapshots, or group percentages. Used exclusively by Production Supervisors.
- **`QualityInspectionView`** (`qualityOnlyInspectionsProvider`) — contains **zero** monetary columns or quantity approval flags. Used exclusively by Quality Supervisors.
- **`companyFinancialJobsProvider`** — returns `const []` immediately for any role lacking financial permission.
- **`employeeOwnJobsProvider`** — strictly filters by authenticated `employeeId`.
- **`auditLogsProvider`** — returns `const []` unless role has `viewAuditLogs` (Plant Head only).
