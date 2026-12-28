// =============================================================================
// VMIPL ProTrack — Edge Function: mgmt-username-auth (Stage 3.1)
//
// Lets Management users sign in with Username + Password (NO email exposed!).
// - Username matching is case-insensitive & trims accidental spaces.
// - Password verification is strict, case-sensitive, native Supabase Auth.
// - Internal auth email aliases are never returned to the client UI.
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
    const rawUsername = String(body.username ?? "").trim();
    const password = String(body.password ?? ""); // Case-sensitive! NEVER trim password!

    if (!rawUsername || !password) {
      return json(400, { error: "Username and password are required" });
    }

    // 1. Resolve username -> internal Supabase Auth email (service_role only!)
    const { data: rows, error: resolveErr } = await admin.rpc(
      "srv_resolve_management_username",
      { p_username: rawUsername },
    );
    const profile = Array.isArray(rows) ? rows[0] : null;
    if (resolveErr || !profile || !profile.is_active) {
      // Generic message avoids username enumeration
      return json(401, { error: "Invalid username or password" });
    }

    // 2. Authenticate strictly via native Supabase Auth (case-sensitive password!)
    const { data: signedIn, error: signErr } = await authClient.auth.signInWithPassword({
      email: profile.email,
      password,
    });
    if (signErr || !signedIn?.session?.access_token) {
      return json(401, { error: "Invalid username or password" });
    }

    // 3. Load role & authorized BU scope (never returns internal email!)
    const { data: ubuRows } = await admin
      .from("user_business_units")
      .select("business_unit_id, roles(code), business_units(name)")
      .eq("user_id", profile.user_id)
      .eq("is_active", true);

    const first = Array.isArray(ubuRows) ? ubuRows[0] : null;
    if (!first) {
      return json(403, { error: "No active role assigned to this account" });
    }

    await admin.from("audit_events").insert({
      actor_user_id: profile.user_id,
      actor_role: first.roles?.code ?? "management",
      action: "auth.management_username_login",
      entity_type: "management_profiles",
      entity_id: String(profile.user_id),
    });

    return json(200, {
      access_token: signedIn.session.access_token,
      refresh_token: signedIn.session.refresh_token,
      expires_at: signedIn.session.expires_at,
      user_id: profile.user_id,
      username: profile.username ?? profile.full_name,
      full_name: profile.full_name,
      designation: profile.designation,
      role_code: first.roles?.code,
      business_unit_id: first.business_unit_id,
      business_unit_name: first.business_units?.name ?? null,
    });
  } catch (_err) {
    return json(500, { error: "Unexpected authentication error" });
  }
});
