# VMIPL ProTrack — System Architecture

**Application:** VMIPL ProTrack (Flutter Web + Future Android APK)  
**Backend Target:** Supabase (PostgreSQL, Auth, Storage, Realtime, Edge Functions)  
**Local Database Target:** Drift (IndexedDB/WASM on Web, SQLite on Android)

---

## 1. High-Level Architecture Diagram

```mermaid
flowchart TB
  subgraph Client["Flutter Application (Web PWA / Future Android APK)"]
    UI["Presentation Layer<br/>(Employee Portal & Management Portal)"]
    State["Riverpod State & Controllers"]
    Domain["Domain Layer<br/>(Entities, Value Objects, Business Rules Engine)"]
    Data["Data Layer<br/>(Repositories & Mappers)"]
    LocalDB["Local Persistence<br/>(Drift / IndexedDB on Web, SQLite on Android)"]
    Sync["Sync Engine & Outbox Queue<br/>(Idempotent Event Replay)"]
  end

  subgraph Backend["Supabase Cloud / Self-Hosted (Stage 2+)"]
    Auth["Supabase Auth + Custom Employee PIN Edge Function"]
    API["PostgREST / RPC Atomic Transactions"]
    PG["PostgreSQL + RLS + Audit Triggers"]
    Storage["Private Storage Buckets<br/>(Drawings, Photos, SOPs)"]
    RT["Supabase Realtime<br/>(FPI Queue, Approvals, Holds)"]
  end

  UI --> State
  State --> Domain
  State --> Data
  Data --> LocalDB
  Data --> Sync
  Sync <--> API
  UI -.->|Online only| RT
  Data --> Auth
  Data --> Storage
  API --> PG
  RT --> PG
```

---

## 2. Clean Feature-Based Modular Folder Structure (Updated Stage 1.2)
- Added `lib/core/security/rbac.dart` (centralized RBAC, BU scope, route guard).
- Added `lib/domain/models/scoped_views.dart` (quantity-only & quality-only projections).
- Added `lib/domain/services/batch_service.dart` (UUIDv4 batches, compatibility & closure rules).
- Added `lib/domain/services/earnings_aggregation_service.dart` (single IST shift-date aggregation engine).
- Added `lib/features/employee/part_selector_sheet.dart` (bounded searchable catalog picker for 2,000+ parts).
- Added `/employee/history` (`EmployeeProductionHistoryScreen`).

```text
lib/
├── main.dart                     # App entrypoint, ProviderScope, locale/theme bootstrap
├── app.dart                      # MaterialApp.router configuration & global observers
├── core/
│   ├── config/                   # AppConfig (env vars, demo vs supabase flag)
│   ├── constants/                # AppConstants, BusinessUnits defaults, Shift rules
│   ├── theme/                    # AppColors, AppTypography, AppTheme (Material 3)
│   ├── localization/             # English, Hindi, Marathi AppLocalizations + controller
│   ├── router/                   # GoRouter routes, role & portal guards
│   ├── utils/                    # Money/paise helpers, IST shift date calculator, formatters
│   └── widgets/                  # Reusable industrial UI components (KPI cards, badges, keypad)
├── domain/
│   ├── entities/                 # Typed immutable domain models
│   ├── rules/                    # Pure Dart business rules engine (earnings, tolerances, shifts, groups)
│   └── repositories/             # Abstract repository interfaces
├── data/
│   ├── demo/                     # Isolated synthetic DEMO dataset & in-memory state store
│   ├── local/                    # (Stage 2/9) Drift schema, DAOs, encrypted/scoped cache
│   └── remote/                   # (Stage 2+) Supabase repository implementations
└── features/
    ├── auth/                     # Portal selection, Employee Tablet Login, Management Login
    ├── employee/                 # Dashboard, Start Production, Active Jobs, Completion, Earnings
    ├── quality/                  # FPI Entry, Quality Supervisor Dashboard & Inspection Review
    ├── supervisor/               # Production Supervisor Dashboard & Approval Queue
    ├── management/               # Plant Head & Operational Head Dashboards
    ├── masters/                  # 21 Master Data Modules Hub & BU Activation
    ├── devices/                  # Registered Tablet Management & Enrollment Preview
    ├── excel_import/             # Flexible Excel/CSV Import & Column Mapping Wizard
    └── reports/                  # (Stage 8) 27 Reports, HR Export, Excel/PDF generators
```

---

## 3. Environment Separation

| Mode | Flag | Data Source | Auth Behavior | Banner |
|---|---|---|---|---|
| **Demo (Stage 1)** | `APP_ENV=demo` | Isolated in-memory synthetic store | Local demo PIN/role switchers (no real credentials) | Prominent `DEMO` badge in header |
| **Development** | `APP_ENV=dev` | Supabase Dev Project | Full Auth + Edge Function PIN + Device Tokens | `DEV` indicator |
| **Staging / Pilot** | `APP_ENV=staging` | Supabase Staging Project | Enforced RLS, MFA, registered devices | `PILOT` indicator |
| **Production** | `APP_ENV=prod` | Supabase Production Project | Full security, backups, audit immutability | Clean production UI |

Switching from Demo to Supabase only swaps the Riverpod repository providers inside `AppConfig` — domain rules and presentation screens stay unchanged.

---

## 4. Navigation Structure

```mermaid
flowchart LR
  Root["/ (Portal Entry)"]
  Root --> EmpLogin["/employee/login"]
  Root --> MgmtLogin["/management/login"]

  EmpLogin --> EmpDash["/employee/dashboard"]
  EmpDash --> StartProd["/employee/start-production"]
  EmpDash --> ActiveProd["/employee/active-jobs"]
  ActiveProd --> FPI["/employee/fpi/:jobId"]
  ActiveProd --> Complete["/employee/complete/:jobId"]
  EmpDash --> EmpEarn["/employee/earnings"]

  MgmtLogin --> PlantDash["/management/plant-head"]
  MgmtLogin --> OpsDash["/management/operational-head"]
  MgmtLogin --> ProdSup["/management/production-supervisor"]
  MgmtLogin --> QualSup["/management/quality-supervisor"]

  PlantDash --> Masters["/management/masters"]
  PlantDash --> BU["/management/business-units"]
  PlantDash --> Devices["/management/devices"]
  PlantDash --> Excel["/management/excel-import"]
```

---

## 5. Offline Synchronization Strategy

1. **Outbox Pattern:** Every shop-floor write generates a UUIDv4 `idempotency_key`, captures `device_id`, `employee_id`, `local_created_at`, `server_sync_watermark`, and `master_revision_refs`.
2. **Dependency-Ordered Replay:** `machine_setups` → `production_jobs` → `inspection_reports` → `production_submissions` → `rejection/rework_records`.
3. **Server Authority:** Server RPC checks device authorization, employee active status, master revision conflicts, and idempotency keys before recalculating money in PostgreSQL `NUMERIC`.
4. **Conflict Quarantine:** Any conflict (changed rate, revoked device, deactivated employee, duplicate machine job) is routed to `synchronization_conflicts` for management review — never silently overwritten or discarded.

### Documented Browser Storage Limitations (Web Portal)
- Browser IndexedDB / LocalStorage can be cleared by the user or OS storage pressure.
- A revoked tablet operating offline cannot know it is revoked until it next reaches the server.
- Browser user-agent / client flags cannot prove hardware identity; Stage 2 uses server-issued rotating device-bound credentials stored in secure storage (and Android Keystore when released as an APK).
- Time-limited offline auth tokens reduce blast radius on lost/stolen tablets.

---

## 6. Key Technical Risks & Mitigations

| Risk | Impact | Mitigation |
|---|---|---|
| Floating-point rounding drift in money | High | Use integer **paise** in Dart (`int`) and `NUMERIC(14,2)` in PostgreSQL; deterministic largest-remainder paise split for groups |
| Duplicate earnings on network retry | Critical | Unique `idempotency_key` + atomic PostgreSQL transactions + row locks (`SELECT ... FOR UPDATE`) |
| Concurrent dual approvals (Quality/Supervisor) | High | Atomic state-transition RPC checking current status before updating |
| Web device spoofing | High | Enrolled device secret tokens validated server-side on every employee API call; Android APK Keystore later |
| Browser data wipe during offline shift | High | Persistent IndexedDB + clear orange/red unsynced banner + recommended periodic sync + future Android APK |
| Devanagari rendering offline | Medium | Bundle Noto Sans & Noto Sans Devanagari fonts inside app assets (Stage 10 check; clean font fallbacks in Stage 1) |
| Excel formula injection | Medium | Sanitize exported cells starting with `=`, `+`, `-`, `@`, `\t`, `\r` |
| Unauthorized BU / role escalation | Critical | Enforce PostgreSQL Row Level Security (RLS) on every table — never rely on hidden UI buttons |
