# AUTHENTICATION_FLOW.md — VMIPL ProTrack

## 1. Management Authentication (Plant Head, Operational Head, Supervisors)

- Uses **Supabase Auth** (`auth.users`) with individual private email/password accounts.
- Public self-registration is **disabled** (`enable_signup = false`).
- Privileged roles (`plant_head`, `operational_head`) have `mfa_required = true`.
- Management accounts may access the web portal from any authorized internet-connected device.
- First Plant Head is bootstrapped manually via Supabase Dashboard (documented in [`supabase/seeds/prod_init.sql`](file:///c:/Nexora%20Growth/APP%20Data/VMIPL-ProTrack/supabase/seeds/prod_init.sql)); no arbitrary first user gets admin rights.
- Role & BU scopes are read from `public.user_business_units` joined to `public.management_profiles` where `is_active = true`.

## 2. Employee Tablet Authentication (Zero Email / Zero Mobile Needed)

```mermaid
sequenceDiagram
    participant T as Authorized Tablet
    participant EF as Edge Fn: employee-pin-auth
    participant DB as PostgreSQL (app_private)
    participant API as PostgREST / RPCs

    T->>EF: POST { employee_code, pin } + x-device-id + x-device-secret
    EF->>DB: Verify registered_devices.status = 'authorized' & device_credentials hash
    EF->>DB: Check auth_attempts device rate limit
    EF->>DB: Lookup employees by TEXT employee_code (preserves leading zeros)
    EF->>DB: Verify active BU assignment in employee_business_units
    EF->>DB: Verify PBKDF2-SHA256 (210k iters) PIN hash + lockout
    EF->>DB: Create app_private.employee_sessions row (expires 8h)
    EF->>DB: Write audit_events ('auth.employee_login', NO PIN/hash)
    EF-->>T: Short-lived HS256 JWT { app_role:'employee', employee_id, device_id, session_id }
    T->>API: Authorization: Bearer <JWT>
    API->>DB: RLS checks app_private.is_employee_session() (open + unexpired + device authorized)
```

## 3. Session Expiry, Idle Logout & PIN Reset

- **Idle timeout:** Configurable (default `60s`) client timer warns operator, clears private UI state, and calls `logout` on `employee-pin-auth` (sets `ended_at` in `app_private.employee_sessions`). Production jobs remain active!
- **Failed attempts:** Configurable lockout (default `5` consecutive failures → `15 min` lock per employee; `20` failures → device throttle).
- **Generic errors:** Always returns `"Invalid employee code or PIN"` to prevent employee directory enumeration.
- **Admin PIN reset:** Only active Plant Head may invoke `admin-reset-pin`, which hashes the new PIN, resets lockout, invalidates all open employee sessions immediately, and appends a secret-free audit log.
