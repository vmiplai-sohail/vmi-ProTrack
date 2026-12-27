// =============================================================================
// VMIPL ProTrack — Edge Function: admin-reset-pin (v2 — uses sealed srv_* RPCs)
// Audited Plant Head-only employee PIN setup/reset endpoint.
// Never exposes app_private schema; never logs plaintext PIN or hash.
// =============================================================================

import { createClient } from "npm:@supabase/supabase-js@2.45.4";

const PBKDF2_ITERATIONS = 210_000;

const CORS_HEADERS = {
  "Access-Control-Allow-Origin": Deno.env.get("ALLOWED_ORIGIN") ?? "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function json(status: number, body: Record<string, unknown>) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...CORS_HEADERS, "Content-Type": "application/json" },
  });
}

function toHex(buf: Uint8Array): string {
  return Array.from(buf).map((b) => b.toString(16).padStart(2, "0")).join("");
}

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

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS_HEADERS });
  if (req.method !== "POST") return json(405, { error: "Method not allowed" });

  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY");
  if (!supabaseUrl || !serviceRoleKey || !anonKey) {
    return json(500, { error: "Server configuration incomplete" });
  }

  const authHeader = req.headers.get("authorization") ?? "";
  if (!authHeader.startsWith("Bearer ")) return json(401, { error: "Missing bearer token" });

  const caller = createClient(supabaseUrl, anonKey, {
    global: { headers: { Authorization: authHeader } },
    auth: { persistSession: false, autoRefreshToken: false },
  });
  const { data: userData, error: userErr } = await caller.auth.getUser();
  if (userErr || !userData?.user) return json(401, { error: "Invalid session token" });

  const admin = createClient(supabaseUrl, serviceRoleKey, {
    auth: { persistSession: false, autoRefreshToken: false },
  });

  const { data: profile } = await admin
    .from("management_profiles")
    .select("id, is_active")
    .eq("id", userData.user.id)
    .maybeSingle();

  const { data: roleRows } = await admin
    .from("user_business_units")
    .select("id, roles!inner(code)")
    .eq("user_id", userData.user.id)
    .eq("is_active", true)
    .eq("roles.code", "plant_head");

  if (!profile?.is_active || !roleRows || roleRows.length === 0) {
    return json(403, { error: "Only the Plant Head can set or reset employee PINs" });
  }

  try {
    const body = await req.json();
    const employeeId = String(body.employee_id ?? "").trim();
    const newPin = String(body.new_pin ?? "").trim();
    const reason = String(body.reason ?? "").trim();

    if (!employeeId || !/^\d{4}$/.test(newPin) || reason.length < 3) {
      return json(400, { error: "employee_id, 4-digit numeric new_pin, and reason are required" });
    }

    const { data: emp } = await admin
      .from("employees")
      .select("id, employee_code")
      .eq("id", employeeId)
      .maybeSingle();
    if (!emp) return json(404, { error: "Employee not found" });

    const pinHash = await hashPin(newPin);
    const { error: upErr } = await admin.rpc("srv_upsert_employee_auth", {
      p_employee_id: employeeId,
      p_pin_hash: pinHash,
      p_failed_attempts: 0,
      p_locked_until: null,
      p_updated_by: profile.id,
    });
    if (upErr) return json(500, { error: "Could not update PIN credential" });

    await admin.rpc("srv_end_all_employee_sessions", {
      p_employee_id: employeeId,
      p_reason: "pin_reset",
    });

    await admin.from("audit_events").insert({
      actor_user_id: profile.id,
      actor_role: "plant_head",
      action: "employee.pin_reset",
      entity_type: "employees",
      entity_id: employeeId,
      revised_value: { employee_code: emp.employee_code, sessions_invalidated: true },
      reason,
    });

    return json(200, { ok: true, employee_id: employeeId });
  } catch (_err) {
    return json(500, { error: "Unexpected PIN reset error" });
  }
});
