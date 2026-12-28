# SUPABASE_SETUP.md — VMIPL ProTrack

> **Company:** Vijaya Manohar Industries Pvt. Ltd.  
> **Stage:** 2 — Database Foundation, Authentication, Authorization & Transaction Integrity

> [!IMPORTANT]
> Local Docker, Supabase CLI, `psql`, and Deno are **not installed** in the current development workstation. No live or production Supabase project has been connected. Follow the steps below on a workstation with Docker & Supabase CLI (or a dedicated VMIPL Supabase dev project). Never reuse unrelated projects (e.g., Executive AI).

## 1. Prerequisites

- Docker Desktop (running) — for local Supabase stack
- Supabase CLI (`npm install -g supabase` or Scoop/Winget)
- `psql` (PostgreSQL 15+ client) — for running SQL test suite
- Deno 1.40+ — for local Edge Function serving/testing

## 2. Local Development Setup

```powershell
# 1. Start local Supabase PostgreSQL, Auth, Storage, Studio, and Edge Runtime
supabase start

# 2. Apply migrations 001 through 006 cleanly
supabase db reset

# 3. Initialize clean base org/BU/shift/role metadata
psql "$env:LOCAL_DB_URL" -v ON_ERROR_STOP=1 -f supabase/seeds/prod_init.sql

# 4. Seed synthetic development dataset (70 employees, 5 BUs — DEV ONLY!)
psql "$env:LOCAL_DB_URL" -v ON_ERROR_STOP=1 -f supabase/seeds/dev_seed.sql

# 5. Run automated SQL security & integrity tests (ends in ROLLBACK)
psql "$env:LOCAL_DB_URL" -v ON_ERROR_STOP=1 -f supabase/tests/db_security_and_integrity_tests.sql

# 6. Serve Edge Functions locally
supabase functions serve employee-pin-auth device-enroll admin-reset-pin --env-file supabase/.env.local
```

Default local ports configured in [`supabase/config.toml`](file:///c:/Nexora%20Growth/APP%20Data/VMIPL-ProTrack/supabase/config.toml):
- API / PostgREST: `54321`
- PostgreSQL: `54322`
- Studio: `54323`

## 3. Dedicated Production Project Checklist (Future — Do NOT Run Unapproved)

1. Create a **dedicated** Supabase project for Vijaya Manohar Industries Pvt. Ltd. (recommended region: `ap-south-1` Mumbai for `Asia/Kolkata` latency and residency).
2. Disable public Auth signups (`enable_signup = false`).
3. Enable MFA for privileged management accounts (`plant_head`, `operational_head`).
4. Push migrations `001`–`006` using `supabase db push`.
5. Run **only** [`supabase/seeds/prod_init.sql`](file:///c:/Nexora%20Growth/APP%20Data/VMIPL-ProTrack/supabase/seeds/prod_init.sql) — **never** run `dev_seed.sql`.
6. Manually bootstrap the first Plant Head user (instructions inside `prod_init.sql` header).
7. Deploy Edge Functions (`employee-pin-auth`, `device-enroll`, `admin-reset-pin`) with server-only secrets (`SUPABASE_URL`, `SUPABASE_SERVICE_ROLE_KEY`, `SUPABASE_ANON_KEY`, `SUPABASE_JWT_SECRET`, `ALLOWED_ORIGIN`).
8. Verify private storage buckets exist: `engineering-drawings`, `sop-documents` (zero photo buckets).
9. Supply **only** `SUPABASE_URL` and `SUPABASE_ANON_KEY` to Flutter via `--dart-define`. Never supply `SUPABASE_SERVICE_ROLE_KEY`.

## 4. Required Secrets (Edge Functions Only)

| Secret Name | Purpose | Exposed to Flutter? |
|---|---|---|
| `SUPABASE_URL` | Project API base URL | Yes (public) |
| `SUPABASE_ANON_KEY` | Public anon key (enforced by RLS) | Yes (public) |
| `SUPABASE_SERVICE_ROLE_KEY` | Admin DB access inside Edge Functions | **NEVER** |
| `SUPABASE_JWT_SECRET` | HS256 signing key for scoped employee JWTs | **NEVER** |
| `ALLOWED_ORIGIN` | CORS origin allow-list for web portal | Server only |
