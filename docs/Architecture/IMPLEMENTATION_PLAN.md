# VMIPL ProTrack — Implementation Plan (Stages 0–11)

| Stage | Title | Scope Summary | Status |
|---|---|---|---|
| **Stage 0** | Inspection, Architecture & Docs | Workspace check, 12 documentation files, ER plan, navigation, role matrix, roadmap | **Completed** |
| **Stage 1** | Foundation & UI Preview | Flutter architecture, design system, EN/HI/MR i18n, GoRouter, Riverpod demo store, preview views, local web preview & core tests | **Completed** |
| **Stage 1.1** | Role-Based Separation | Centralized RBAC (`AppPermission`, `RouteAccessGuard`), 4 separate management dashboards, BU isolation fixture, 13 RBAC tests | **Completed** |
| **Stage 1.2** | Logic, QC, Earnings & UI | Automatic batch FPI mandate, NG approval lockout, `EarningsAggregationService`, Production History, searchable 2,000-part picker, full EN/HI/MR employee UI, 48/48 tests, 30-screen review pack | **Completed (Checkpoint)** |
| **Stage 2** | DB, Auth & Device Control | Supabase PostgreSQL migrations (55 tables), RLS, atomic RPCs, Edge Function PIN auth, MFA, enrolled device tokens | Pending (Checkpoint) |
| **Stage 3** | Master Data & Excel Wizard | CRUD for 21 masters, BU activation closure guard, real XLSX/CSV parser, mapping templates, dry-run validation & batch audit | Pending |
| **Stage 4** | Employee Production Workflow | Full persistent job start/stop, simultaneous multi-machine enforcement, kiosk 60s timeout, draft safety | Pending |
| **Stage 5** | Machine Setup & FPI Quality | Setup lifecycle, dynamic FPI templates, drawing/photo uploads, atomic Quality Supervisor approval & Quality Hold engine | Pending |
| **Stage 6** | Submission, Groups & Approval | Group distribution revisions, supervisor approval queue, returns/corrections, backend earnings ledger | Pending |
| **Stage 7** | Earnings History & Closing | Employee calendar/history, contractor reporting, monthly closing checklist & audited reopen | Pending |
| **Stage 8** | Dashboards, Analytics & Reports | Full 27 reports, interactive charts, drill-downs, formula-safe Excel & printable PDF FPI/HR exports | Pending |
| **Stage 9** | Offline Sync & Conflicts | Drift IndexedDB/SQLite outbox queue, idempotent replay, conflict resolution workbench, retry recovery | Pending |
| **Stage 10** | i18n, Usability, Security & Scale | Bundled Devanagari fonts, complete translation audit, tablet portrait/landscape pass, security audit, 100k-record scale benchmark | Pending |
| **Stage 11** | E2E Testing & Pilot Readiness | Full 45 mandatory test suite verification, production readiness checklist, pilot rollout & runbook | Pending |

## Checkpoint Gate
Development stops after **Stage 0 + Stage 1** for design and workflow review prior to connecting Supabase or provisioning external infrastructure.
