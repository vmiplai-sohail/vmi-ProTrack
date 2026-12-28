# DATABASE_ER_DIAGRAM.md — VMIPL ProTrack

Entity-relationship overview of the **63 PostgreSQL tables** (59 `public` + 4 `app_private`) implemented in Migrations `001`–`004`.

## 1. Organization, RBAC, Devices & Auth

```mermaid
erDiagram
    business_units ||--o{ employees : "default_bu_id"
    contractors ||--o{ employees : "contractor_id"
    employees ||--o{ employee_business_units : "authorized"
    business_units ||--o{ employee_business_units : "scoped"
    roles ||--o{ role_permissions : "grants"
    permissions ||--o{ role_permissions : "mapped"
    management_profiles ||--o{ user_business_units : "assigned"
    roles ||--o{ user_business_units : "role"
    business_units ||--o{ user_business_units : "scope"
    business_units ||--o{ registered_devices : "assigned"
    registered_devices ||--o| device_credentials : "app_private"
    registered_devices ||--o{ device_revocations : "revoked"
    employees ||--o| employee_authentication : "app_private"
    employees ||--o{ employee_sessions : "app_private"
    registered_devices ||--o{ employee_sessions : "bound_to"
```

## 2. Manufacturing Masters, Piece Rates, Groups & FPI Templates

```mermaid
erDiagram
    customers ||--o{ parts : "owns"
    engineering_documents ||--o{ parts : "drawing_or_sop"
    parts ||--o{ part_revisions : "revisions"
    business_units ||--o{ operations : "defines"
    parts ||--o{ part_operations : "mapped"
    operations ||--o{ part_operations : "mapped"
    business_units ||--o{ machines : "hosts"
    machines ||--o{ machine_operations : "supports"
    operations ||--o{ machine_operations : "supported"
    part_operations ||--|| piece_rates : "has"
    piece_rates ||--o{ piece_rate_revisions : "effective_dated"
    production_groups ||--o{ group_revisions : "versioned"
    group_revisions ||--o{ group_members : "sums_to_10000_bps"
    part_operations ||--o{ inspection_templates : "uses"
    inspection_templates ||--o{ inspection_template_revisions : "versioned"
    inspection_template_revisions ||--o{ inspection_parameters : "specs"
```

## 3. Batches, Production, Quality Control & Financial Ledger

```mermaid
erDiagram
    machine_setups ||--o{ production_batches : "setup_id"
    production_batches ||--o{ production_jobs : "batch_id"
    production_batches ||--o{ inspection_reports : "batch_id"
    inspection_reports ||--o{ inspection_observations : "frozen_snapshot"
    inspection_reports ||--o| inspection_approvals : "qc_decision"
    inspection_reports ||--o{ quality_holds : "triggers"
    quality_holds ||--o{ quality_dispositions : "resolves"
    production_jobs ||--o{ production_job_members : "frozen_group_bps"
    production_jobs ||--o{ production_handovers : "handover"
    production_jobs ||--o{ production_submissions : "versioned"
    production_submissions ||--o| production_approvals : "sup_decision"
    production_submissions ||--o{ production_corrections : "returned"
    production_submissions ||--o{ earnings_transactions : "immutable_ledger"
    earning_periods ||--o{ earnings_transactions : "period_id"
    earning_periods ||--o{ earning_period_closures : "audit"
    earnings_transactions ||--o{ earnings_adjustments : "delta_only"
```

> **Note:** `production_jobs` enforces a partial unique index `uq_active_machine_job` on `(machine_id) WHERE status IN ('active', 'on_hold')` so two conflicting physical jobs can never run simultaneously on the same machine.
