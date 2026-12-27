// =============================================================================
// VMI ProTrack — Edge Function: admin-manage-user
// Plant Head-only endpoint to create/update management user accounts,
// assign role + Business Unit scope, toggle active status, and reset password.
// Never logs passwords or secrets; strictly audited in public.audit_events.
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

function slugUsername(raw: string): string {
  return raw
    .trim()
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, ".")
    .replace(/^\.+|\.+$/g, "");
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
  if (!authHeader.startsWith("Bearer ")) {
    return json(401, { error: "Missing bearer token" });
  }

  const caller = createClient(supabaseUrl, anonKey, {
    global: { headers: { Authorization: authHeader } },
    auth: { persistSession: false, autoRefreshToken: false },
  });
  const { data: userData, error: userErr } = await caller.auth.getUser();
  if (userErr || !userData?.user) {
    return json(401, { error: "Invalid session token" });
  }

  const admin = createClient(supabaseUrl, serviceRoleKey, {
    auth: { persistSession: false, autoRefreshToken: false },
  });

  // Strict Plant Head check
  const { data: actorProf } = await admin
    .from("management_profiles")
    .select("id, is_active")
    .eq("id", userData.user.id)
    .maybeSingle();

  const { data: actorRoles } = await admin
    .from("user_business_units")
    .select("id, roles!inner(code)")
    .eq("user_id", userData.user.id)
    .eq("is_active", true)
    .eq("roles.code", "plant_head");

  if (!actorProf?.is_active || !actorRoles || actorRoles.length === 0) {
    return json(403, { error: "Only the Plant Head can manage user accounts" });
  }

  try {
    const body = await req.json();
    const action = String(body.action ?? "").trim();

    // Load roles lookup
    const { data: allRoles } = await admin.from("roles").select("id, code, name");
    const roleByCode = new Map<string, { id: string; code: string; name: string }>();
    for (const r of allRoles ?? []) {
      roleByCode.set(String(r.code), r);
    }

    if (action === "create") {
      const fullName = String(body.full_name ?? "").trim();
      const username = String(body.username ?? "").trim();
      const designation = String(body.designation ?? "").trim() || "Manager";
      const roleCode = String(body.role_code ?? "").trim();
      const buId = body.business_unit_id ? String(body.business_unit_id).trim() : null;
      const buIdsRaw = Array.isArray(body.business_unit_ids)
        ? body.business_unit_ids.map((x: unknown) => String(x).trim()).filter(Boolean)
        : (buId ? [buId] : []);
      const allLocations = body.all_plant_locations === true ||
        roleCode === "plant_head" ||
        roleCode === "operational_head" ||
        buIdsRaw.length === 0;
      const rawEmail = String(body.email ?? "").trim();
      const password = String(body.password ?? "");

      if (!fullName || !username || !roleCode || password.length < 8) {
        return json(400, {
          error: "Full name, username, role, and a password of at least 8 characters are required.",
        });
      }
      const role = roleByCode.get(roleCode);
      if (!role || roleCode === "employee") {
        return json(400, { error: "Invalid management role selected." });
      }
      // Production Supervisor needs assigned BU(s) unless explicitly All Plant Locations.
      // Quality Supervisor & In-Process Inspector default to All Plant Locations (NULL BU)!
      if (roleCode === "production_supervisor" && !body.all_plant_locations && buIdsRaw.length === 0) {
        return json(400, { error: "Select at least one Business Unit or All Plant Locations for Production Supervisor." });
      }

      const email = rawEmail && rawEmail.includes("@")
        ? rawEmail.toLowerCase()
        : `${slugUsername(username)}.${Date.now().toString(36)}@users.vmiprotrack.internal`;

      const { data: created, error: createErr } = await admin.auth.admin.createUser({
        email,
        password,
        email_confirm: true,
        app_metadata: { role: roleCode },
        user_metadata: { full_name: fullName, username },
      });
      if (createErr || !created?.user) {
        return json(400, { error: createErr?.message ?? "Unable to create user account." });
      }

      const uid = created.user.id;
      const { error: profErr } = await admin.from("management_profiles").insert({
        id: uid,
        email,
        username,
        full_name: fullName,
        designation,
        is_active: true,
        created_by: actorProf.id,
      });
      if (profErr) {
        await admin.auth.admin.deleteUser(uid);
        return json(400, { error: profErr.message });
      }

      const ubuRowsToInsert = allLocations
        ? [{
            user_id: uid,
            role_id: role.id,
            business_unit_id: null,
            is_active: true,
            granted_by: actorProf.id,
          }]
        : buIdsRaw.map((bid: string) => ({
            user_id: uid,
            role_id: role.id,
            business_unit_id: bid,
            is_active: true,
            granted_by: actorProf.id,
          }));
      const { error: ubuErr } = await admin.from("user_business_units").insert(ubuRowsToInsert);
      if (ubuErr) {
        return json(400, { error: ubuErr.message });
      }

      await admin.from("audit_events").insert({
        actor_user_id: actorProf.id,
        actor_role: "plant_head",
        action: "user.created",
        entity_type: "management_profiles",
        entity_id: uid,
        revised_value: { full_name: fullName, username, role_code: roleCode, all_plant_locations: allLocations, business_unit_ids: allLocations ? [] : buIdsRaw },
      });

      return json(200, { user_id: uid, status: "created" });
    }

    if (action === "update") {
      const targetId = String(body.user_id ?? "").trim();
      const fullName = body.full_name !== undefined ? String(body.full_name).trim() : undefined;
      const username = body.username !== undefined ? String(body.username).trim() : undefined;
      const designation = body.designation !== undefined ? String(body.designation).trim() : undefined;
      const roleCode = body.role_code ? String(body.role_code).trim() : undefined;
      const buId = body.business_unit_id !== undefined
        ? (body.business_unit_id ? String(body.business_unit_id).trim() : null)
        : undefined;
      const isActive = typeof body.is_active === "boolean" ? body.is_active : undefined;
      const newPassword = body.new_password ? String(body.new_password) : undefined;

      if (!targetId) return json(400, { error: "user_id is required." });
      if (targetId === actorProf.id && isActive === false) {
        return json(400, { error: "You cannot deactivate your own active account." });
      }
      if (isActive === false) {
        const { count: activeAdmins } = await admin
          .from("user_business_units")
          .select("user_id", { count: "exact", head: true })
          .eq("is_active", true)
          .neq("user_id", targetId)
          .eq("role_id", roleByCode.get("plant_head")?.id ?? "");
        const { data: targetIsAdmin } = await admin
          .from("user_business_units")
          .select("id")
          .eq("user_id", targetId)
          .eq("is_active", true)
          .eq("role_id", roleByCode.get("plant_head")?.id ?? "")
          .limit(1);
        if (targetIsAdmin && targetIsAdmin.length > 0 && (activeAdmins ?? 0) === 0) {
          return json(400, { error: "Cannot deactivate the last active Master Admin account." });
        }
      }
      if (newPassword !== undefined && newPassword.length < 8) {
        return json(400, { error: "New password must be at least 8 characters." });
      }

      const profPatch: Record<string, unknown> = { updated_at: new Date().toISOString() };
      if (fullName) profPatch.full_name = fullName;
      if (username) profPatch.username = username;
      if (designation) profPatch.designation = designation;
      if (isActive !== undefined) profPatch.is_active = isActive;

      const { error: pErr } = await admin
        .from("management_profiles")
        .update(profPatch)
        .eq("id", targetId);
      if (pErr) return json(400, { error: pErr.message });

      if (roleCode) {
        const role = roleByCode.get(roleCode);
        if (!role || roleCode === "employee") {
          return json(400, { error: "Invalid role selected." });
        }
        const buIdsRaw = Array.isArray(body.business_unit_ids)
          ? body.business_unit_ids.map((x: unknown) => String(x).trim()).filter(Boolean)
          : (buId ? [buId] : []);
        const allLocations = body.all_plant_locations === true ||
          roleCode === "plant_head" ||
          roleCode === "operational_head" ||
          buIdsRaw.length === 0;
        await admin.from("user_business_units").delete().eq("user_id", targetId);
        const rows = allLocations
          ? [{
              user_id: targetId,
              role_id: role.id,
              business_unit_id: null,
              is_active: isActive ?? true,
              granted_by: actorProf.id,
            }]
          : buIdsRaw.map((bid: string) => ({
              user_id: targetId,
              role_id: role.id,
              business_unit_id: bid,
              is_active: isActive ?? true,
              granted_by: actorProf.id,
            }));
        const { error: uErr } = await admin.from("user_business_units").insert(rows);
        if (uErr) return json(400, { error: uErr.message });
      }

      if (newPassword) {
        const { error: pwErr } = await admin.auth.admin.updateUserById(targetId, {
          password: newPassword,
        });
        if (pwErr) return json(400, { error: pwErr.message });
      }

      await admin.from("audit_events").insert({
        actor_user_id: actorProf.id,
        actor_role: "plant_head",
        action: "user.updated",
        entity_type: "management_profiles",
        entity_id: targetId,
        revised_value: {
          ...profPatch,
          role_code: roleCode,
          business_unit_id: buId,
          password_reset: Boolean(newPassword),
        },
      });

      return json(200, { user_id: targetId, status: "updated" });
    }

    if (action === "delete") {
      const targetId = String(body.user_id ?? "").trim();
      if (!targetId) return json(400, { error: "user_id is required." });
      if (targetId === actorProf.id) {
        return json(400, { error: "You cannot delete your own active account." });
      }
      // Block delete if user recorded approvals, inspections, or audit entries
      const [{ count: ipiCnt }, { count: appCnt }, { count: inspAppCnt }] = await Promise.all([
        admin.from("in_process_inspections").select("id", { count: "exact", head: true }).eq("inspected_by_user_id", targetId),
        admin.from("production_approvals").select("id", { count: "exact", head: true }).eq("decided_by_user_id", targetId),
        admin.from("inspection_approvals").select("id", { count: "exact", head: true }).eq("decided_by_user_id", targetId),
      ]);
      if ((ipiCnt ?? 0) > 0 || (appCnt ?? 0) > 0 || (inspAppCnt ?? 0) > 0) {
        return json(409, {
          error: "Cannot delete this user because they have recorded approvals or inspections. Deactivate instead.",
        });
      }
      await admin.from("user_business_units").delete().eq("user_id", targetId);
      const { error: delProfErr } = await admin.from("management_profiles").delete().eq("id", targetId);
      if (delProfErr) return json(400, { error: delProfErr.message });
      await admin.auth.admin.deleteUser(targetId);
      await admin.from("audit_events").insert({
        actor_user_id: actorProf.id,
        actor_role: "plant_head",
        action: "user.deleted",
        entity_type: "management_profiles",
        entity_id: targetId,
      });
      return json(200, { user_id: targetId, status: "deleted" });
    }

    return json(400, { error: "Unsupported action" });
  } catch (_err) {
    return json(500, { error: "Unexpected error managing user account" });
  }
});
