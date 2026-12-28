# BACKUP_RECOVERY.md — VMIPL ProTrack

> **Note:** No production database exists yet. This runbook defines the backup, retention, and recovery plan to be activated when a dedicated VMIPL Supabase production project is provisioned.

## 1. Recovery Objectives (Proposed Baseline)

- **RPO (Recovery Point Objective):** ≤ 15 minutes (Supabase Pro Point-in-Time Recovery / WAL archiving) or daily automated snapshot minimum.
- **RTO (Recovery Time Objective):** ≤ 2 hours for full production restore.

## 2. Backup Layers

1. **Automated Database Backups:** Supabase daily encrypted backups + Point-in-Time Recovery (PITR) once on Pro plan.
2. **Scheduled Logical Exports (`pg_dump`):** Weekly encrypted logical dump stored in off-account cold storage (restricting `app_private` access to DBA only).
3. **Private Document Storage:** Periodic replication of `engineering-drawings` and `sop-documents` buckets (zero photo buckets in Phase 1).
4. **Schema & Migrations:** Version-controlled inside Git (`supabase/migrations/001`–`006`).

## 3. Verification & Restore Drill (Quarterly)

```powershell
# Restore into an ISOLATED staging/local PostgreSQL database (never production!)
pg_restore --clean --if-exists --no-owner -d "$env:RESTORE_TEST_DB_URL" backup.dump

# Run integrity checks & reconciliation
psql "$env:RESTORE_TEST_DB_URL" -v ON_ERROR_STOP=1 -f supabase/tests/db_security_and_integrity_tests.sql
```

Confirm after restore:
- All 5 exact Business Units intact.
- `SUM(earnings_transactions.amount)` matches pre-backup checksum for closed periods.
- `audit_events` row count matches pre-backup count and UPDATE/DELETE trigger remains enabled.
- Re-enroll or validate active Edge Function secrets (`SUPABASE_JWT_SECRET`).

> **Current Status:** Runbook authored; restore drill **not executed** locally because `psql`/`pg_restore` and Docker are unavailable.
