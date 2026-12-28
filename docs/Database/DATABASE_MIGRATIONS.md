# DATABASE_MIGRATIONS.md — VMIPL ProTrack

Version-controlled PostgreSQL migrations located in `supabase/migrations/`.

| Order | Migration File | Purpose | Key Objects |
|---|---|---|---|
| 001 | [`20261222000100_foundation_and_auth.sql`](file:///c:/Nexora%20Growth/APP%20Data/VMIPL-ProTrack/supabase/migrations/20261222000100_foundation_and_auth.sql) | Extensions, sealed `app_private` schema, org, 5 BUs, contractors, employees, RBAC, registered devices, credentials & sessions | `pgcrypto`, `btree_gist`, 13 `public` tables + 4 `app_private` tables |
| 002 | [`20261222000200_manufacturing_masters.sql`](file:///c:/Nexora%20Growth/APP%20Data/VMIPL-ProTrack/supabase/migrations/20261222000200_manufacturing_masters.sql) | Customers, engineering docs (no photos), parts, operations, mappings, machines, shifts, effective-dated piece rates, groups, QC masters & FPI templates | 20 `public` tables, GiST non-overlap constraint, deferred `fn_check_group_sum()` trigger |
| 003 | [`20261222000300_batches_production_qc.sql`](file:///c:/Nexora%20Growth/APP%20Data/VMIPL-ProTrack/supabase/migrations/20261222000300_batches_production_qc.sql) | Machine setups, internal production batches, single physical jobs, frozen group members, submissions, approvals, inspections, observations, holds & dispositions | 15 `public` tables, `uq_active_machine_job`, `accepted_qty` generated column |
| 004 | [`20261222000400_financial_audit_system.sql`](file:///c:/Nexora%20Growth/APP%20Data/VMIPL-ProTrack/supabase/migrations/20261222000400_financial_audit_system.sql) | Earning periods, immutable earnings ledger (`NUMERIC(14,2)`), adjustments, notifications, append-only audit log, Excel import & offline sync scaffolds | 11 `public` tables, `fn_block_audit_mutation()`, `fn_block_closed_period_earnings()` |
| 005 | [`20261222000500_rls_and_restricted_views.sql`](file:///c:/Nexora%20Growth/APP%20Data/VMIPL-ProTrack/supabase/migrations/20261222000500_rls_and_restricted_views.sql) | Deny-by-default RLS on all **59 `public` tables** (100% coverage), JWT & session helpers, 6 restricted role-specific views, private storage bucket policies, explicit revokes | 11 `app_private` helpers, 6 views, RLS policies, revoked financial tables |
| 006 | [`20261222000600_atomic_rpcs.sql`](file:///c:/Nexora%20Growth/APP%20Data/VMIPL-ProTrack/supabase/migrations/20261222000600_atomic_rpcs.sql) | Atomic transactional RPCs with `FOR UPDATE` locking, idempotency keys, IST shift date resolution, largest-remainder paise distribution & secret-safe audit writer | 4 `app_private` helpers, 15 `public` RPCs |

## Execution Policy

- All migrations are **forward-only** in staging/production.
- **Never** edit an already-applied migration; author a new timestamped file.
- Local verification command: `supabase db reset` followed by `supabase/tests/db_security_and_integrity_tests.sql`.
- **Current status:** Authored and reviewed structurally; **not yet executed** against live PostgreSQL because Docker/Supabase CLI/`psql` are unavailable locally.
