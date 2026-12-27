// =============================================================================
// VMI ProTrack — Edge Function: google-sheets-sync
// Server-side ONE-WAY synchronization from durable PostgreSQL outbox
// (`public.google_sheets_sync_outbox`) to the central Google Spreadsheet:
//   "VMI ProTrack – Central Production Database" (20 tabs)
//
// Security:
//   - Google Service Account JSON stays strictly in Edge Function secret
//     (`GOOGLE_SERVICE_ACCOUNT_JSON`). NEVER exposed to Flutter, browser, or Git!
//   - Plant Head session required for manual test/sync actions.
//   - Zero passwords, PINs, tokens, or private URLs are ever written to Sheets.
//   - Fails gracefully if secrets are not configured yet.
// =============================================================================

import { createClient } from "npm:@supabase/supabase-js@2.45.4";

const CORS_HEADERS = {
  "Access-Control-Allow-Origin": Deno.env.get("ALLOWED_ORIGIN") ?? "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

const REQUIRED_TABS = [
  "Live Production",
  "Production History",
  "FPI Records",
  "FPI Measurements",
  "Quality Approvals",
  "In-Process Inspection",
  "Supervisor Approvals",
  "Rejection Register",
  "Rework Register",
  "Employee Earnings",
  "Historical Group Earnings",
  "Monthly Earnings",
  "Machine History",
  "Employee Master",
  "Part Master",
  "Machine Master",
  "Operations and Rates",
  "FPI Master",
  "Audit History",
  "Synchronization Status",
];

function json(status: number, body: Record<string, unknown>) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...CORS_HEADERS, "Content-Type": "application/json" },
  });
}

function sanitizeCell(raw: unknown): string {
  if (raw === null || raw === undefined) return "";
  const s = String(raw);
  // Prevent spreadsheet formula injection
  if (/^[=+\-@\t\r]/.test(s) && !/^-\d+(\.\d+)?$/.test(s)) {
    return "'" + s;
  }
  return s;
}

function b64url(input: string | Uint8Array): string {
  const bytes = typeof input === "string" ? new TextEncoder().encode(input) : input;
  let bin = "";
  for (let i = 0; i < bytes.length; i++) bin += String.fromCharCode(bytes[i]);
  return btoa(bin).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

async function getGoogleAccessToken(sa: { client_email: string; private_key: string }): Promise<string> {
  const now = Math.floor(Date.now() / 1000);
  const header = b64url(JSON.stringify({ alg: "RS256", typ: "JWT" }));
  const claim = b64url(JSON.stringify({
    iss: sa.client_email,
    scope: "https://www.googleapis.com/auth/spreadsheets",
    aud: "https://oauth2.googleapis.com/token",
    iat: now,
    exp: now + 3600,
  }));
  const signingInput = `${header}.${claim}`;
  const pem = sa.private_key
    .replace(/-----BEGIN PRIVATE KEY-----/g, "")
    .replace(/-----END PRIVATE KEY-----/g, "")
    .replace(/\s+/g, "");
  const der = Uint8Array.from(atob(pem), (c) => c.charCodeAt(0));
  const key = await crypto.subtle.importKey(
    "pkcs8",
    der,
    { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const sig = new Uint8Array(
    await crypto.subtle.sign("RSASSA-PKCS1-v1_5", key, new TextEncoder().encode(signingInput)),
  );
  const jwt = `${signingInput}.${b64url(sig)}`;
  const res = await fetch("https://oauth2.googleapis.com/token", {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion: jwt,
    }),
  });
  const data = await res.json();
  if (!res.ok || !data.access_token) {
    throw new Error(`Google OAuth failed (${res.status}): ${data.error_description ?? data.error ?? "unknown"}`);
  }
  return String(data.access_token);
}

async function ensureTabsExist(token: string, spreadsheetId: string): Promise<string[]> {
  const metaRes = await fetch(
    `https://sheets.googleapis.com/v4/spreadsheets/${spreadsheetId}?fields=sheets.properties.title`,
    { headers: { Authorization: `Bearer ${token}` } },
  );
  if (!metaRes.ok) {
    throw new Error(`Cannot access spreadsheet (${metaRes.status}). Verify the sheet is shared with the service account email as Editor.`);
  }
  const meta = await metaRes.json();
  const existing = new Set<string>(
    (meta.sheets ?? []).map((s: { properties?: { title?: string } }) => String(s.properties?.title ?? "")),
  );
  const missing = REQUIRED_TABS.filter((t) => !existing.has(t));
  if (missing.length > 0) {
    const batchRes = await fetch(
      `https://sheets.googleapis.com/v4/spreadsheets/${spreadsheetId}:batchUpdate`,
      {
        method: "POST",
        headers: { Authorization: `Bearer ${token}`, "Content-Type": "application/json" },
        body: JSON.stringify({
          requests: missing.map((title) => ({ addSheet: { properties: { title } } })),
        }),
      },
    );
    if (!batchRes.ok) {
      throw new Error(`Failed creating missing tabs (${batchRes.status})`);
    }
  }
  return missing;
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS_HEADERS });
  if (req.method !== "POST") return json(405, { error: "Method not allowed" });

  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY");
  const saJson = Deno.env.get("GOOGLE_SERVICE_ACCOUNT_JSON");

  if (!supabaseUrl || !serviceRoleKey || !anonKey) {
    return json(500, { error: "Server configuration incomplete" });
  }

  const authHeader = req.headers.get("authorization") ?? "";
  if (!authHeader.startsWith("Bearer ")) {
    return json(401, { error: "Missing bearer token" });
  }

  const caller = createClient(supabaseUrl, anonKey, {
    global: { headers: { Authorization: authHeader } },
    auth: { persistSession: false, autoRefreshToken: false },
  });
  const { data: userData, error: userErr } = await caller.auth.getUser();
  if (userErr || !userData?.user) return json(401, { error: "Invalid session" });

  const admin = createClient(supabaseUrl, serviceRoleKey, {
    auth: { persistSession: false, autoRefreshToken: false },
  });

  // Strict Plant Head check
  const { data: phRows } = await admin
    .from("user_business_units")
    .select("id, roles!inner(code)")
    .eq("user_id", userData.user.id)
    .eq("is_active", true)
    .eq("roles.code", "plant_head");
  if (!phRows || phRows.length === 0) {
    return json(403, { error: "Only Plant Head can manage Google Sheets synchronization." });
  }

  const body = await req.json().catch(() => ({}));
  const action = String(body.action ?? "sync");

  const { data: cfg } = await admin.from("google_sheets_config").select("*").limit(1).maybeSingle();
  if (!cfg?.spreadsheet_id) {
    return json(400, { error: "Spreadsheet ID is not configured yet. Save the Google Sheet URL/ID first." });
  }
  if (!saJson) {
    await admin.from("google_sheets_config").update({
      connection_status: "pending_auth",
      last_error: "GOOGLE_SERVICE_ACCOUNT_JSON secret is not yet configured in Supabase Edge Function secrets.",
      updated_at: new Date().toISOString(),
    }).eq("id", cfg.id);
    return json(400, {
      error: "Google Service Account credential is not configured yet. Follow GOOGLE_SHEETS_SETUP_GUIDE.md to set the GOOGLE_SERVICE_ACCOUNT_JSON secret in Supabase.",
      pending_setup: true,
    });
  }

  let sa: { client_email: string; private_key: string };
  try {
    sa = JSON.parse(saJson);
    if (!sa.client_email || !sa.private_key) throw new Error("Missing client_email or private_key");
  } catch {
    return json(500, { error: "GOOGLE_SERVICE_ACCOUNT_JSON is invalid JSON." });
  }

  try {
    const token = await getGoogleAccessToken(sa);
    const createdTabs = await ensureTabsExist(token, cfg.spreadsheet_id);

    if (action === "test") {
      await admin.from("google_sheets_config").update({
        connection_status: "connected",
        service_account_email: sa.client_email,
        last_error: null,
        updated_at: new Date().toISOString(),
      }).eq("id", cfg.id);
      return json(200, { ok: true, status: "connected", created_tabs: createdTabs, total_tabs: REQUIRED_TABS.length });
    }

    // Drain up to 50 pending outbox rows idempotently
    const { data: pending } = await admin
      .from("google_sheets_sync_outbox")
      .select("*")
      .eq("status", "pending")
      .lte("next_retry_at", new Date().toISOString())
      .order("created_at", { ascending: true })
      .limit(50);

    let synced = 0;
    let failed = 0;
    const byTab = new Map<string, typeof pending>();
    for (const row of pending ?? []) {
      const list = byTab.get(row.tab_name) ?? [];
      list.push(row);
      byTab.set(row.tab_name, list);
    }

    for (const [tabName, rows] of byTab.entries()) {
      if (!rows || rows.length === 0) continue;
      // Read existing header + record IDs (column A) for duplicate-safe upsert
      const encTab = encodeURIComponent(`'${tabName}'!A:ZZ`);
      const existingRes = await fetch(
        `https://sheets.googleapis.com/v4/spreadsheets/${cfg.spreadsheet_id}/values/${encTab}`,
        { headers: { Authorization: `Bearer ${token}` } },
      );
      const existingJson = existingRes.ok ? await existingRes.json() : { values: [] };
      const existingRows: string[][] = existingJson.values ?? [];
      const rowIndexById = new Map<string, number>();
      let headers: string[] = existingRows[0] ?? [];

      for (let i = 1; i < existingRows.length; i++) {
        const rid = existingRows[i]?.[0];
        if (rid) rowIndexById.set(String(rid), i + 1);
      }

      const keySet = new Set<string>(headers);
      for (const r of rows) {
        const p = (r.payload ?? {}) as Record<string, unknown>;
        for (const k of Object.keys(p)) keySet.add(k);
      }
      if (headers.length === 0) {
        headers = ["record_id", ...[...keySet].filter((k) => k !== "record_id"), "last_synced_at"];
        await fetch(
          `https://sheets.googleapis.com/v4/spreadsheets/${cfg.spreadsheet_id}/values/${encodeURIComponent(`'${tabName}'!A1`)}?valueInputOption=USER_ENTERED`,
          {
            method: "PUT",
            headers: { Authorization: `Bearer ${token}`, "Content-Type": "application/json" },
            body: JSON.stringify({ values: [headers] }),
          },
        );
      }

      for (const r of rows) {
        try {
          const p = (r.payload ?? {}) as Record<string, unknown>;
          const nowIso = new Date().toISOString();
          const vals = headers.map((h) => {
            if (h === "record_id") return sanitizeCell(r.record_id);
            if (h === "last_synced_at") return nowIso;
            return sanitizeCell(p[h]);
          });
          const targetRow = rowIndexById.get(String(r.record_id));
          if (targetRow) {
            await fetch(
              `https://sheets.googleapis.com/v4/spreadsheets/${cfg.spreadsheet_id}/values/${encodeURIComponent(`'${tabName}'!A${targetRow}`)}?valueInputOption=RAW`,
              {
                method: "PUT",
                headers: { Authorization: `Bearer ${token}`, "Content-Type": "application/json" },
                body: JSON.stringify({ values: [vals] }),
              },
            );
          } else {
            await fetch(
              `https://sheets.googleapis.com/v4/spreadsheets/${cfg.spreadsheet_id}/values/${encodeURIComponent(`'${tabName}'!A:A`)}:append?valueInputOption=RAW&insertDataOption=INSERT_ROWS`,
              {
                method: "POST",
                headers: { Authorization: `Bearer ${token}`, "Content-Type": "application/json" },
                body: JSON.stringify({ values: [vals] }),
              },
            );
          }
          await admin.from("google_sheets_sync_outbox").update({
            status: "synced", synced_at: nowIso, last_error: null, updated_at: nowIso,
          }).eq("id", r.id);
          synced++;
        } catch (err) {
          const msg = err instanceof Error ? err.message : String(err);
          const nextRetry = new Date(Date.now() + Math.min(60, Math.pow(2, (r.retry_count ?? 0) + 1)) * 1000).toISOString();
          await admin.from("google_sheets_sync_outbox").update({
            status: "failed",
            retry_count: (r.retry_count ?? 0) + 1,
            next_retry_at: nextRetry,
            last_error: msg,
            updated_at: new Date().toISOString(),
          }).eq("id", r.id);
          failed++;
        }
      }
    }

    await admin.from("google_sheets_config").update({
      connection_status: failed > 0 && synced === 0 ? "error" : "connected",
      service_account_email: sa.client_email,
      last_sync_at: new Date().toISOString(),
      last_error: failed > 0 ? `${failed} record(s) failed sync.` : null,
      updated_at: new Date().toISOString(),
    }).eq("id", cfg.id);

    return json(200, { ok: true, synced, failed, created_tabs: createdTabs });
  } catch (err) {
    const msg = err instanceof Error ? err.message : String(err);
    await admin.from("google_sheets_config").update({
      connection_status: "error",
      last_error: msg,
      updated_at: new Date().toISOString(),
    }).eq("id", cfg.id);
    return json(502, { error: msg });
  }
});
