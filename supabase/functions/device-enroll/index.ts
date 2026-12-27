// =============================================================================
// VMIPL ProTrack — Edge Function: device-enroll (v2 — uses sealed srv_* RPCs)
// Actions:
//   - "create_invite": Plant Head only -> creates one-time SHA-256 enrollment token
//   - "enroll" (default): consumes invite token -> registers tablet & returns raw secret ONCE
// =============================================================================

import { createClient } from "npm:@supabase/supabase-js@2.45.4";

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

async function sha256Hex(value: string): Promise<string> {
  const hash = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(value));
  return toHex(new Uint8Array(hash));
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

  const admin = createClient(supabaseUrl, serviceRoleKey, {
    auth: { persistSession: false, autoRefreshToken: false },
  });

  try {
    const body = await req.json();
    const action = String(body.action ?? "enroll");

    // 1. Plant Head creates a short-lived one-time invite token
    if (action === "create_invite") {
      const authHeader = req.headers.get("authorization") ?? "";
      if (!authHeader.startsWith("Bearer ")) return json(401, { error: "Missing bearer token" });

      const caller = createClient(supabaseUrl, anonKey, {
        global: { headers: { Authorization: authHeader } },
        auth: { persistSession: false, autoRefreshToken: false },
      });
      const { data: userData, error: userErr } = await caller.auth.getUser();
      if (userErr || !userData?.user) return json(401, { error: "Invalid session token" });

      const { data: roleRows } = await admin
        .from("user_business_units")
        .select("id, roles!inner(code)")
        .eq("user_id", userData.user.id)
        .eq("is_active", true)
        .eq("roles.code", "plant_head");

      if (!roleRows || roleRows.length === 0) {
        return json(403, { error: "Only Plant Head can generate tablet enrollment invitations" });
      }

      const businessUnitId = String(body.business_unit_id ?? "").trim();
      const deviceLabel = String(body.device_label ?? "").trim();
      const validMinutes = Math.min(Math.max(Number(body.valid_minutes ?? 30), 5), 1440);
      if (!businessUnitId || deviceLabel.length < 3) {
        return json(400, { error: "business_unit_id and device_label are required" });
      }

      const rawToken = toHex(crypto.getRandomValues(new Uint8Array(16)));
      const tokenHash = await sha256Hex(rawToken);
      const expiresAt = new Date(Date.now() + validMinutes * 60_000).toISOString();

      const { data: inv, error: invErr } = await admin
        .from("device_enrollments")
        .insert({
          token_hash: tokenHash,
          business_unit_id: businessUnitId,
          device_label: deviceLabel,
          created_by: userData.user.id,
          expires_at: expiresAt,
        })
        .select("id, expires_at")
        .single();

      if (invErr || !inv) return json(500, { error: "Could not create enrollment invite" });

      await admin.from("audit_events").insert({
        actor_user_id: userData.user.id,
        actor_role: "plant_head",
        action: "device.invite_created",
        entity_type: "device_enrollments",
        entity_id: inv.id,
        revised_value: { device_label: deviceLabel, business_unit_id: businessUnitId, expires_at: expiresAt },
      });

      return json(201, {
        enrollment_id: inv.id,
        invite_token: rawToken, // Displayed ONCE to Plant Head
        expires_at: inv.expires_at,
      });
    }

    // 2. Tablet consumes invite token -> receives device_secret ONCE
    const inviteToken = String(body.invite_token ?? "").trim();
    const appVersion = String(body.app_version ?? "0.2.3-dev").trim();
    if (!inviteToken || inviteToken.length < 16) {
      return json(400, { error: "Valid enrollment invite token is required" });
    }

    const tokenHash = await sha256Hex(inviteToken);
    const { data: invite } = await admin
      .from("device_enrollments")
      .select("id, business_unit_id, device_label, created_by, expires_at, used_at")
      .eq("token_hash", tokenHash)
      .maybeSingle();

    if (!invite) return json(404, { error: "Invalid enrollment token" });
    if (invite.used_at) return json(409, { error: "Enrollment token has already been used" });
    if (new Date(invite.expires_at).getTime() <= Date.now()) {
      return json(410, { error: "Enrollment token has expired" });
    }

    const deviceCode = `DEV-TAB-${new Date().getUTCFullYear()}-${crypto.randomUUID().slice(0, 6).toUpperCase()}`;
    const { data: device, error: devErr } = await admin
      .from("registered_devices")
      .insert({
        device_code: deviceCode,
        device_name: invite.device_label,
        business_unit_id: invite.business_unit_id,
        status: "authorized",
        app_version: appVersion,
        enrolled_by: invite.created_by,
        enrolled_at: new Date().toISOString(),
        last_active_at: new Date().toISOString(),
      })
      .select("id, device_code, device_name, business_unit_id")
      .single();

    if (devErr || !device) return json(500, { error: "Could not register device" });

    const rawSecret = toHex(crypto.getRandomValues(new Uint8Array(32)));
    const secretHash = await sha256Hex(rawSecret);
    const { error: credErr } = await admin.rpc("srv_store_device_credential", {
      p_device_id: device.id,
      p_secret_hash: secretHash,
    });
    if (credErr) return json(500, { error: "Could not store device credential" });

    await admin.from("device_enrollments").update({
      used_at: new Date().toISOString(),
      resulting_device_id: device.id,
    }).eq("id", invite.id);

    await admin.from("audit_events").insert({
      actor_user_id: invite.created_by,
      actor_role: "plant_head",
      action: "device.enrolled",
      entity_type: "registered_devices",
      entity_id: device.id,
      revised_value: { device_code: device.device_code, device_name: device.device_name, business_unit_id: device.business_unit_id },
      device_id: device.id,
    });

    return json(201, {
      device_id: device.id,
      device_code: device.device_code,
      device_name: device.device_name,
      business_unit_id: device.business_unit_id,
      device_secret: rawSecret,
    });
  } catch (_err) {
    return json(500, { error: "Unexpected device enrollment error" });
  }
});
