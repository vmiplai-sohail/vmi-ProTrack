// =============================================================================
// VMIPL ProTrack — Edge Function: employee-pin-auth (v3 — Native Supabase JWT)
//
// Zero email/phone required for shop-floor employees.
// Mints a REAL Supabase-signed JWT (compatible with HS256, ES256 & RS256)
// carrying server-only `app_metadata` claims verified by PostgreSQL RLS AND
// cross-checked against app_private.employee_sessions on every single request.
// =============================================================================

import { createClient } from "npm:@supabase/supabase-js@2.45.4";

const CORS_HEADERS = {
  "Access-Control-Allow-Origin": Deno.env.get("ALLOWED_ORIGIN") ?? "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type, x-device-id, x-device-secret",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function json(status: number, body: Record<string, unknown>) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...CORS_HEADERS, "Content-Type": "application/json" },
  });
}

function timingSafeEqual(a: Uint8Array, b: Uint8Array): boolean {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a[i] ^ b[i];
  return diff === 0;
}

function toHex(buf: Uint8Array): string {
  return Array.from(buf).map((b) => b.toString(16).padStart(2, "0")).join("");
}

function fromHex(hex: string): Uint8Array {
  const bytes = new Uint8Array(hex.length / 2);
  for (let i = 0; i < bytes.length; i++) {
    bytes[i] = parseInt(hex.substring(i * 2, i * 2 + 2), 16);
  }
  return bytes;
}

async function sha256Hex(value: string): Promise<string> {
  const hash = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(value));
  return toHex(new Uint8Array(hash));
}

const PBKDF2_ITERATIONS = 210_000;

async function hashPin(pin: string): Promise<string> {
  const salt = crypto.getRandomValues(new Uint8Array(16));
  const key = await crypto.subtle.importKey(
    "raw",
    new TextEncoder().encode(pin),
    "PBKDF2",
    false,
    ["deriveBits"],
  );
  const derived = new Uint8Array(
    await crypto.subtle.deriveBits(
      { name: "PBKDF2", salt, iterations: PBKDF2_ITERATIONS, hash: "SHA-256" },
      key,
      256,
    ),
  );
  return `pbkdf2_sha256$${PBKDF2_ITERATIONS}$${toHex(salt)}$${toHex(derived)}`;
}

/**
 * Default 4-digit PIN derived from employee code, zero-padded to 4 digits.
 * Examples: "3" -> "0003", "870" -> "0870", "001" -> "0001", "12345" -> "2345".
 * Used ONLY until the employee has a persisted PBKDF2 hash in
 * app_private.employee_authentication (no permanent backdoor after reset!).
 */
function defaultPinFromCode(code: string): string | null {
  const digits = code.replace(/\D/g, "");
  if (digits.length === 0) return null;
  if (digits.length <= 4) return digits.padStart(4, "0");
  return digits.slice(-4);
}

async function verifyPbkdf2(pin: string, stored: string): Promise<boolean> {
  const parts = stored.split("$");
  if (parts.length !== 4 || parts[0] !== "pbkdf2_sha256") return false;
  const iterations = Number(parts[1]);
  const salt = fromHex(parts[2]);
  const expected = fromHex(parts[3]);
  if (!iterations || salt.length === 0 || expected.length === 0) return false;
  const key = await crypto.subtle.importKey(
    "raw",
    new TextEncoder().encode(pin),
    "PBKDF2",
    false,
    ["deriveBits"],
  );
  const derived = new Uint8Array(
    await crypto.subtle.deriveBits(
      { name: "PBKDF2", salt, iterations, hash: "SHA-256" },
      key,
      expected.length * 8,
    ),
  );
  return timingSafeEqual(derived, expected);
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS_HEADERS });
  if (req.method !== "POST") return json(405, { error: "Method not allowed" });

  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY");
  if (!supabaseUrl || !serviceRoleKey || !anonKey) {
    return json(500, { error: "Server authentication configuration incomplete" });
  }

  const admin = createClient(supabaseUrl, serviceRoleKey, {
    auth: { persistSession: false, autoRefreshToken: false },
  });
  const authClient = createClient(supabaseUrl, anonKey, {
    auth: { persistSession: false, autoRefreshToken: false },
  });

  try {
    const body = await req.json();
    const action = String(body.action ?? "login");
    const deviceId = String(req.headers.get("x-device-id") ?? body.device_id ?? "").trim();
    const deviceSecret = String(req.headers.get("x-device-secret") ?? body.device_secret ?? "").trim();

    if (!deviceId || !deviceSecret) {
      return json(401, { error: "Authorized tablet credentials are required" });
    }

    // 1. Validate enrolled device + hashed credential via sealed service_role RPC
    const { data: credRows, error: credErr } = await admin.rpc("srv_get_device_credential", {
      p_device_id: deviceId,
    });
    const device = Array.isArray(credRows) ? credRows[0] : null;
    if (credErr || !device || device.status !== "authorized" || device.device_revoked_at || device.cred_revoked_at || !device.secret_hash) {
      return json(403, { error: "This tablet is not authorized for employee access" });
    }

    const providedHash = await sha256Hex(deviceSecret);
    if (providedHash.length !== device.secret_hash.length || !timingSafeEqual(fromHex(providedHash), fromHex(device.secret_hash))) {
      return json(403, { error: "Invalid device credential" });
    }

    // 2. Logout action
    if (action === "logout") {
      const sessionId = String(body.session_id ?? "").trim();
      if (sessionId) {
        await admin.rpc("srv_end_employee_session", {
          p_session_id: sessionId,
          p_device_id: deviceId,
          p_reason: String(body.reason ?? "manual_logout"),
        });
      }
      return json(200, { ok: true });
    }

    const employeeCode = String(body.employee_code ?? "").trim(); // Preserves leading zeros!
    if (!employeeCode) return json(400, { error: "Employee code is required" });

    // 3. Tablet-scoped employee name + photo + BU lookup (short-lived signed URL!)
    if (action === "lookup") {
      const { data: emp } = await admin
        .from("employees")
        .select("id, employee_code, full_name, designation, is_active, profile_photo_url")
        .eq("employee_code", employeeCode)
        .maybeSingle();

      if (!emp || !emp.is_active) {
        return json(404, { error: "Employee not found or inactive" });
      }

      const todayIst = new Intl.DateTimeFormat("en-CA", { timeZone: "Asia/Kolkata" }).format(new Date());
      const { data: buRows } = await admin
        .from("employee_business_units")
        .select("business_units(name)")
        .eq("employee_id", emp.id)
        .eq("is_active", true)
        .lte("effective_from", todayIst)
        .or(`effective_until.is.null,effective_until.gte.${todayIst}`);
      const buNames = (buRows ?? [])
        .map((r: { business_units?: { name?: string } | null }) => r.business_units?.name)
        .filter((x: string | undefined): x is string => Boolean(x));

      let photoUrl: string | null = null;
      if (emp.profile_photo_url) {
        const { data: signed } = await admin.storage
          .from("employee-photos")
          .createSignedUrl(emp.profile_photo_url, 300);
        photoUrl = signed?.signedUrl ?? null;
      }

      return json(200, {
        employee_code: emp.employee_code,
        full_name: emp.full_name,
        designation: emp.designation,
        assigned_bu_names: buNames,
        has_bu_assigned: buNames.length > 0,
        photo_url: photoUrl,
      });
    }

    // 4. Shared employee + BU + auth-record resolution for `login` and `change_pin`
    if (action !== "login" && action !== "change_pin") {
      return json(400, { error: "Unsupported action" });
    }

    const { data: org } = await admin
      .from("organization_settings")
      .select("pin_max_failed_attempts, pin_lockout_minutes, employee_idle_timeout_seconds, offline_auth_hours")
      .limit(1)
      .maybeSingle();

    const maxAttempts = org?.pin_max_failed_attempts ?? 5;
    const lockoutMinutes = org?.pin_lockout_minutes ?? 15;
    const idleTimeoutSec = org?.employee_idle_timeout_seconds ?? 60;
    const offlineHours = org?.offline_auth_hours ?? 12;

    const windowStart = new Date(Date.now() - lockoutMinutes * 60_000).toISOString();
    const { data: deviceFailures } = await admin.rpc("srv_count_device_failures", {
      p_device_id: deviceId,
      p_since: windowStart,
    });
    if ((Number(deviceFailures) || 0) >= maxAttempts * 4) {
      return json(429, { error: "Too many failed attempts on this tablet. Try again later." });
    }

    const { data: employee } = await admin
      .from("employees")
      .select("id, employee_code, full_name, designation, is_active, default_bu_id, profile_photo_url")
      .eq("employee_code", employeeCode)
      .maybeSingle();

    const genericFail = async (reason: string) => {
      await admin.rpc("srv_record_auth_attempt", {
        p_employee_code: employeeCode,
        p_device_id: deviceId,
        p_succeeded: false,
        p_reason: reason,
      });
      return json(401, { error: "Invalid employee code or PIN" });
    };

    if (!employee || !employee.is_active) {
      return await genericFail("employee_missing_or_inactive");
    }

    const todayIst = new Intl.DateTimeFormat("en-CA", { timeZone: "Asia/Kolkata" }).format(new Date());
    const { data: allBuRows } = await admin
      .from("employee_business_units")
      .select("business_unit_id, business_units!inner(is_active, name)")
      .eq("employee_id", employee.id)
      .eq("is_active", true)
      .lte("effective_from", todayIst)
      .or(`effective_until.is.null,effective_until.gte.${todayIst}`);

    const hasAnyBu = Array.isArray(allBuRows) && allBuRows.length > 0;
    const buAuth = (allBuRows ?? []).filter((r: { business_unit_id: string }) => r.business_unit_id === device.business_unit_id);

    // Clear friendly message when employee has no BU assigned yet!
    if (!hasAnyBu) {
      return json(403, { error: "Your business unit has not been assigned. Please contact your supervisor." });
    }
    if (buAuth.length === 0) {
      return await genericFail("unauthorized_bu");
    }

    const { data: authRows } = await admin.rpc("srv_get_employee_auth", {
      p_employee_id: employee.id,
    });
    const authRec = Array.isArray(authRows) ? authRows[0] : null;
    if (authRec?.locked_until && new Date(authRec.locked_until).getTime() > Date.now()) {
      return json(423, { error: "Account temporarily locked due to repeated failed PIN attempts" });
    }

    // Verify candidate PIN against persisted PBKDF2 hash, OR (only when no PIN
    // record exists yet) against zero-padded Employee ID default PIN.
    const verifyCandidatePin = async (candidate: string): Promise<{ ok: boolean; usedDefault: boolean }> => {
      if (authRec) {
        return { ok: await verifyPbkdf2(candidate, authRec.pin_hash), usedDefault: false };
      }
      const fallback = defaultPinFromCode(employee.employee_code);
      if (!fallback) return { ok: false, usedDefault: false };
      const enc = new TextEncoder();
      return { ok: timingSafeEqual(enc.encode(candidate), enc.encode(fallback)), usedDefault: true };
    };

    const recordMismatch = async () => {
      if (authRec) {
        const nextFailed = (authRec.failed_attempts ?? 0) + 1;
        const lockedUntil = nextFailed >= maxAttempts
          ? new Date(Date.now() + lockoutMinutes * 60_000).toISOString()
          : null;
        await admin.rpc("srv_update_employee_failures", {
          p_employee_id: employee.id,
          p_failed_attempts: nextFailed,
          p_locked_until: lockedUntil,
        });
        return await genericFail(lockedUntil ? "pin_mismatch_locked" : "pin_mismatch");
      }
      return await genericFail("default_pin_mismatch");
    };

    // 4a. Self-service employee PIN reset/change (requires current PIN or first-time default ID PIN)
    if (action === "change_pin") {
      const currentPin = String(body.current_pin ?? "").trim();
      const newPin = String(body.new_pin ?? "").trim();
      if (!/^\d{4}$/.test(currentPin) || !/^\d{4}$/.test(newPin)) {
        return json(400, { error: "Both current PIN and new PIN must be 4 digits." });
      }
      if (newPin === currentPin) {
        return json(400, { error: "New PIN must be different from your current PIN." });
      }
      const check = await verifyCandidatePin(currentPin);
      if (!check.ok) {
        if (!authRec && !defaultPinFromCode(employee.employee_code)) {
          return await genericFail("pin_not_configured");
        }
        return await recordMismatch();
      }
      const newHash = await hashPin(newPin);
      const { error: upErr } = await admin.rpc("srv_upsert_employee_auth", {
        p_employee_id: employee.id,
        p_pin_hash: newHash,
        p_failed_attempts: 0,
        p_locked_until: null,
        p_updated_by: null,
      });
      if (upErr) {
        return json(500, { error: "Could not update your PIN. Please try again." });
      }
      await admin.rpc("srv_end_all_employee_sessions", {
        p_employee_id: employee.id,
        p_reason: "self_pin_change",
      });
      await admin.rpc("srv_record_auth_attempt", {
        p_employee_code: employeeCode,
        p_device_id: deviceId,
        p_succeeded: true,
        p_reason: "self_pin_change",
      });
      await admin.from("audit_events").insert({
        actor_employee_id: employee.id,
        actor_role: "employee",
        action: "employee.pin_changed_self",
        entity_type: "employees",
        entity_id: employee.id,
        device_id: deviceId,
        revised_value: { employee_code: employee.employee_code, sessions_invalidated: true },
      });
      return json(200, { ok: true, message: "PIN updated successfully." });
    }

    // 4b. Full PIN login
    const pin = String(body.pin ?? "").trim();
    if (!/^\d{4}$/.test(pin)) {
      return json(400, { error: "Valid 4-digit numeric PIN is required" });
    }

    const check = await verifyCandidatePin(pin);
    if (!check.ok) {
      if (!authRec && !defaultPinFromCode(employee.employee_code)) {
        return await genericFail("pin_not_configured");
      }
      return await recordMismatch();
    }

    // First successful login with default Employee ID PIN: immediately hash & persist
    // so the employee now has a real PBKDF2-SHA256 credential row with full lockout protection!
    if (check.usedDefault) {
      const initialHash = await hashPin(pin);
      await admin.rpc("srv_upsert_employee_auth", {
        p_employee_id: employee.id,
        p_pin_hash: initialHash,
        p_failed_attempts: 0,
        p_locked_until: null,
        p_updated_by: null,
      });
    } else {
      await admin.rpc("srv_update_employee_failures", {
        p_employee_id: employee.id,
        p_failed_attempts: 0,
        p_locked_until: null,
      });
    }
    await admin.rpc("srv_record_auth_attempt", {
      p_employee_code: employeeCode,
      p_device_id: deviceId,
      p_succeeded: true,
      p_reason: null,
    });

    const sessionTokenHash = await sha256Hex(toHex(crypto.getRandomValues(new Uint8Array(24))));
    const nowMs = Date.now();
    const expiresAt = new Date(nowMs + 8 * 3600_000);
    const offlineExpiresAt = new Date(nowMs + offlineHours * 3600_000);

    const { data: sessionId, error: sessErr } = await admin.rpc("srv_create_employee_session", {
      p_employee_id: employee.id,
      p_device_id: deviceId,
      p_token_hash: sessionTokenHash,
      p_expires_at: expiresAt.toISOString(),
      p_offline_expires_at: offlineExpiresAt.toISOString(),
    });
    if (sessErr || !sessionId) {
      return json(500, { error: "Could not initialize employee session" });
    }

    // Mint a native Supabase Auth JWT using a non-personal internal shadow identity.
    // Employees never need or see an email or password; random secret rotated every login!
    const internalEmail = `emp.${employee.id}@kiosk.vmipl.invalid`;
    const ephemeralSecret = "EK#" + toHex(crypto.getRandomValues(new Uint8Array(24)));
    const appMeta = {
      app_role: "employee",
      employee_id: employee.id,
      device_id: deviceId,
      session_id: String(sessionId),
    };

    const { error: createErr } = await admin.auth.admin.createUser({
      email: internalEmail,
      password: ephemeralSecret,
      email_confirm: true,
      app_metadata: appMeta,
      user_metadata: { employee_code: employee.employee_code },
    });

    if (createErr) {
      // User already exists — look up & rotate password + app_metadata claims
      const { data: listed } = await admin.auth.admin.listUsers({ page: 1, perPage: 200 });
      const existing = listed?.users?.find((u) => u.email?.toLowerCase() === internalEmail.toLowerCase());
      if (!existing) {
        return json(500, { error: "Could not resolve internal kiosk session identity" });
      }
      const { error: updErr } = await admin.auth.admin.updateUserById(existing.id, {
        password: ephemeralSecret,
        email_confirm: true,
        app_metadata: appMeta,
      });
      if (updErr) return json(500, { error: "Could not refresh kiosk session claims" });
    }

    const { data: signedIn, error: signErr } = await authClient.auth.signInWithPassword({
      email: internalEmail,
      password: ephemeralSecret,
    });
    if (signErr || !signedIn?.session?.access_token) {
      return json(500, { error: "Could not issue employee access token" });
    }

    await admin.from("registered_devices").update({ last_active_at: new Date().toISOString() }).eq("id", deviceId);

    await admin.from("audit_events").insert({
      actor_employee_id: employee.id,
      actor_role: "employee",
      action: "auth.employee_login",
      entity_type: "employee_sessions",
      entity_id: String(sessionId),
      device_id: deviceId,
    });

    let loginPhotoUrl: string | null = null;
    if (employee.profile_photo_url) {
      const { data: signed } = await admin.storage
        .from("employee-photos")
        .createSignedUrl(employee.profile_photo_url, 1800);
      loginPhotoUrl = signed?.signedUrl ?? null;
    }

    return json(200, {
      access_token: signedIn.session.access_token,
      session_id: sessionId,
      expires_at: expiresAt.toISOString(),
      idle_timeout_seconds: idleTimeoutSec,
      employee: {
        id: employee.id,
        employee_code: employee.employee_code,
        full_name: employee.full_name,
        designation: employee.designation,
        business_unit_id: device.business_unit_id,
        photo_url: loginPhotoUrl,
      },
      device: {
        id: device.device_id,
        device_name: device.device_name,
      },
    });
  } catch (_err) {
    return json(500, { error: "Unexpected authentication error" });
  }
});
