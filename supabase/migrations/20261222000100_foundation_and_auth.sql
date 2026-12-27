-- =============================================================================
-- VMIPL ProTrack — Migration 001: Foundation, Organization, RBAC, Devices & Auth
-- Company: Vijaya Manohar Industries Pvt. Ltd.
-- Target: PostgreSQL 15+ (Supabase)
-- =============================================================================

CREATE EXTENSION IF NOT EXISTS pgcrypto;
CREATE EXTENSION IF NOT EXISTS btree_gist;

-- Restricted server-only schema (NEVER exposed via PostgREST/anon!)
CREATE SCHEMA IF NOT EXISTS app_private;
REVOKE ALL ON SCHEMA app_private FROM PUBLIC, anon, authenticated;

-- -----------------------------------------------------------------------------
-- 1. Organization & Business Units
-- -----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.organization_settings (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  company_name TEXT NOT NULL DEFAULT 'Vijaya Manohar Industries Pvt. Ltd.',
  app_name TEXT NOT NULL DEFAULT 'VMIPL ProTrack',
  timezone TEXT NOT NULL DEFAULT 'Asia/Kolkata',
  currency_code TEXT NOT NULL DEFAULT 'INR',
  employee_idle_timeout_seconds INT NOT NULL DEFAULT 60 CHECK (employee_idle_timeout_seconds BETWEEN 30 AND 600),
  pin_max_failed_attempts INT NOT NULL DEFAULT 5 CHECK (pin_max_failed_attempts BETWEEN 3 AND 10),
  pin_lockout_minutes INT NOT NULL DEFAULT 15 CHECK (pin_lockout_minutes BETWEEN 1 AND 120),
  offline_auth_hours INT NOT NULL DEFAULT 12 CHECK (offline_auth_hours BETWEEN 1 AND 72),
  updated_by UUID,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.business_units (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  code TEXT UNIQUE, -- Preserved verbatim if supplied by company Excel; NULL if unset (never invented permanently)
  name TEXT NOT NULL UNIQUE,
  is_active BOOLEAN NOT NULL DEFAULT false,
  activated_at TIMESTAMPTZ,
  deactivated_at TIMESTAMPTZ,
  updated_by UUID,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- -----------------------------------------------------------------------------
-- 2. Contractors & Employees (TEXT codes preserve leading zeros!)
-- -----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.contractors (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  code TEXT NOT NULL UNIQUE,
  name TEXT NOT NULL,
  contact_person TEXT,
  phone TEXT,
  is_active BOOLEAN NOT NULL DEFAULT true,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.employees (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  employee_code TEXT NOT NULL UNIQUE CHECK (length(trim(employee_code)) > 0),
  full_name TEXT NOT NULL,
  category TEXT,
  employment_type TEXT NOT NULL CHECK (employment_type IN ('direct', 'contract')),
  contractor_id UUID REFERENCES public.contractors(id) ON DELETE RESTRICT,
  default_bu_id UUID NOT NULL REFERENCES public.business_units(id) ON DELETE RESTRICT,
  designation TEXT,
  is_active BOOLEAN NOT NULL DEFAULT true,
  joining_date DATE,
  created_by UUID,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  CONSTRAINT chk_contract_requires_contractor
    CHECK ((employment_type = 'contract' AND contractor_id IS NOT NULL)
        OR (employment_type = 'direct' AND contractor_id IS NULL))
);

CREATE INDEX IF NOT EXISTS idx_employees_default_bu ON public.employees(default_bu_id);
CREATE INDEX IF NOT EXISTS idx_employees_active ON public.employees(is_active);

CREATE TABLE IF NOT EXISTS public.employee_business_units (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  employee_id UUID NOT NULL REFERENCES public.employees(id) ON DELETE CASCADE,
  business_unit_id UUID NOT NULL REFERENCES public.business_units(id) ON DELETE RESTRICT,
  effective_from DATE NOT NULL DEFAULT CURRENT_DATE,
  effective_until DATE,
  is_active BOOLEAN NOT NULL DEFAULT true,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  CHECK (effective_until IS NULL OR effective_until >= effective_from),
  UNIQUE (employee_id, business_unit_id, effective_from)
);

CREATE INDEX IF NOT EXISTS idx_ebu_employee ON public.employee_business_units(employee_id) WHERE is_active;

-- -----------------------------------------------------------------------------
-- 3. Management Profiles & RBAC
-- -----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.roles (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  code TEXT NOT NULL UNIQUE CHECK (code IN (
    'plant_head',
    'operational_head',
    'production_supervisor',
    'quality_supervisor',
    'employee'
  )),
  name TEXT NOT NULL,
  description TEXT
);

CREATE TABLE IF NOT EXISTS public.permissions (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  code TEXT NOT NULL UNIQUE,
  module TEXT NOT NULL,
  description TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS public.role_permissions (
  role_id UUID NOT NULL REFERENCES public.roles(id) ON DELETE CASCADE,
  permission_id UUID NOT NULL REFERENCES public.permissions(id) ON DELETE CASCADE,
  PRIMARY KEY (role_id, permission_id)
);

CREATE TABLE IF NOT EXISTS public.management_profiles (
  id UUID PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  email TEXT NOT NULL UNIQUE,
  username TEXT UNIQUE,
  full_name TEXT NOT NULL,
  designation TEXT NOT NULL,
  is_active BOOLEAN NOT NULL DEFAULT true,
  mfa_required BOOLEAN NOT NULL DEFAULT false,
  created_by UUID,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.user_business_units (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id UUID NOT NULL REFERENCES public.management_profiles(id) ON DELETE CASCADE,
  role_id UUID NOT NULL REFERENCES public.roles(id) ON DELETE RESTRICT,
  business_unit_id UUID REFERENCES public.business_units(id) ON DELETE RESTRICT, -- NULL = all BUs (Plant Head / Ops Head)
  is_active BOOLEAN NOT NULL DEFAULT true,
  granted_by UUID REFERENCES public.management_profiles(id),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (user_id, role_id, business_unit_id)
);

CREATE INDEX IF NOT EXISTS idx_ubu_user ON public.user_business_units(user_id) WHERE is_active;

-- -----------------------------------------------------------------------------
-- 4. Registered Devices & Enrollment
-- -----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.registered_devices (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  device_code TEXT NOT NULL UNIQUE,
  device_name TEXT NOT NULL,
  business_unit_id UUID NOT NULL REFERENCES public.business_units(id) ON DELETE RESTRICT,
  status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'authorized', 'suspended', 'revoked')),
  app_version TEXT,
  enrolled_by UUID REFERENCES public.management_profiles(id),
  enrolled_at TIMESTAMPTZ,
  last_active_at TIMESTAMPTZ,
  last_sync_at TIMESTAMPTZ,
  revoked_at TIMESTAMPTZ,
  revocation_reason TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.device_enrollments (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  token_hash TEXT NOT NULL UNIQUE, -- SHA-256 of short-lived one-time enrollment invite
  business_unit_id UUID NOT NULL REFERENCES public.business_units(id) ON DELETE RESTRICT,
  device_label TEXT NOT NULL,
  created_by UUID NOT NULL REFERENCES public.management_profiles(id),
  expires_at TIMESTAMPTZ NOT NULL,
  used_at TIMESTAMPTZ,
  resulting_device_id UUID REFERENCES public.registered_devices(id),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.device_revocations (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  device_id UUID NOT NULL REFERENCES public.registered_devices(id) ON DELETE RESTRICT,
  revoked_by UUID NOT NULL REFERENCES public.management_profiles(id),
  reason TEXT NOT NULL,
  revoked_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- -----------------------------------------------------------------------------
-- 5. Server-Only Credentials & Sessions (in restricted app_private schema!)
-- -----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS app_private.device_credentials (
  device_id UUID PRIMARY KEY REFERENCES public.registered_devices(id) ON DELETE CASCADE,
  secret_hash TEXT NOT NULL, -- Hashed device-bound secret rotated on enrollment
  issued_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  rotated_at TIMESTAMPTZ,
  expires_at TIMESTAMPTZ,
  revoked_at TIMESTAMPTZ
);

CREATE TABLE IF NOT EXISTS app_private.employee_authentication (
  employee_id UUID PRIMARY KEY REFERENCES public.employees(id) ON DELETE CASCADE,
  pin_hash TEXT NOT NULL, -- Argon2id / scrypt hash produced strictly by Edge Function
  failed_attempts INT NOT NULL DEFAULT 0 CHECK (failed_attempts >= 0),
  locked_until TIMESTAMPTZ,
  pin_updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  pin_updated_by UUID REFERENCES public.management_profiles(id)
);

CREATE TABLE IF NOT EXISTS app_private.employee_sessions (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  employee_id UUID NOT NULL REFERENCES public.employees(id) ON DELETE CASCADE,
  device_id UUID NOT NULL REFERENCES public.registered_devices(id) ON DELETE RESTRICT,
  session_token_hash TEXT NOT NULL UNIQUE,
  started_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  last_activity_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  expires_at TIMESTAMPTZ NOT NULL,
  offline_expires_at TIMESTAMPTZ,
  ended_at TIMESTAMPTZ,
  end_reason TEXT
);

CREATE INDEX IF NOT EXISTS idx_emp_sessions_active
  ON app_private.employee_sessions(employee_id, device_id) WHERE ended_at IS NULL;

CREATE TABLE IF NOT EXISTS app_private.auth_attempts (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  employee_code TEXT,
  device_id UUID REFERENCES public.registered_devices(id),
  succeeded BOOLEAN NOT NULL,
  failure_reason TEXT,
  ip_inet INET,
  attempted_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_auth_attempts_lookup
  ON app_private.auth_attempts(employee_code, device_id, attempted_at DESC);
