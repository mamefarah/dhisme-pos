import { createClient } from "jsr:@supabase/supabase-js@2";
import {
  checkResetAuthorization,
  extractBearerToken,
  hasMfaAssurance,
  parseResetPayload,
  type ProfileRow,
} from "./validation.ts";

const CORS_HEADERS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function jsonResponse(body: Record<string, unknown>, status: number): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: {
      ...CORS_HEADERS,
      "Content-Type": "application/json",
    },
  });
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: CORS_HEADERS });
  }

  if (req.method !== "POST") {
    return jsonResponse(
      { ok: false, code: "method_not_allowed", error: "Use POST." },
      405,
    );
  }

  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const supabaseAnonKey = Deno.env.get("SUPABASE_ANON_KEY");
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");

  if (!supabaseUrl || !supabaseAnonKey || !serviceRoleKey) {
    return jsonResponse(
      {
        ok: false,
        code: "server_misconfigured",
        error: "Required server environment variables are missing.",
      },
      500,
    );
  }

  const callerJwt = extractBearerToken(req.headers.get("Authorization"));
  if (!callerJwt) {
    return jsonResponse(
      {
        ok: false,
        code: "missing_authorization",
        error: "Authorization bearer token is required.",
      },
      401,
    );
  }

  if (!hasMfaAssurance(callerJwt)) {
    return jsonResponse(
      {
        ok: false,
        code: "mfa_required",
        error: "Administrator password resets require an MFA-authenticated session.",
      },
      403,
    );
  }

  // 1. Validate caller JWT using the user-scoped anon client.
  const userClient = createClient(supabaseUrl, supabaseAnonKey, {
    auth: { persistSession: false, autoRefreshToken: false },
    global: { headers: { Authorization: `Bearer ${callerJwt}` } },
  });

  const { data: userData, error: userError } = await userClient.auth.getUser();
  if (userError || !userData?.user) {
    return jsonResponse(
      {
        ok: false,
        code: "invalid_jwt",
        error: "Invalid or expired session token.",
      },
      401,
    );
  }

  const callerId = userData.user.id;

  // 2. Strictly parse and validate request body + password policy.
  let rawBody: unknown;
  try {
    rawBody = await req.json();
  } catch {
    return jsonResponse(
      {
        ok: false,
        code: "invalid_json",
        error: "Request body must be valid JSON.",
      },
      400,
    );
  }

  const parsed = parseResetPayload(rawBody);
  if (!parsed.ok) {
    return jsonResponse(
      { ok: false, code: parsed.code, error: parsed.error },
      400,
    );
  }

  const { target_user_id: targetUserId, new_password: newPassword } =
    parsed.value;

  // 3. Privileged client (server-side only; never exposed to Flutter).
  const adminClient = createClient(supabaseUrl, serviceRoleKey, {
    auth: { persistSession: false, autoRefreshToken: false },
  });

  // 4. Verify caller's active super_admin role & load target profile.
  const { data: callerProfile, error: callerError } = await adminClient
    .from("profiles")
    .select("id, store_id, role, is_active")
    .eq("id", callerId)
    .maybeSingle<ProfileRow>();

  if (callerError) {
    return jsonResponse(
      {
        ok: false,
        code: "profile_lookup_failed",
        error: "Failed to verify caller permissions.",
      },
      500,
    );
  }

  const { data: targetProfile, error: targetError } = await adminClient
    .from("profiles")
    .select("id, store_id, role, is_active")
    .eq("id", targetUserId)
    .maybeSingle<ProfileRow>();

  if (targetError) {
    return jsonResponse(
      {
        ok: false,
        code: "target_lookup_failed",
        error: "Failed to look up target user.",
      },
      500,
    );
  }

  const authCheck = checkResetAuthorization(callerProfile, targetProfile);
  if (!authCheck.ok) {
    return jsonResponse(
      { ok: false, code: authCheck.code, error: authCheck.error },
      authCheck.status,
    );
  }

  // 5. Update password via Supabase Admin API (never log or return password).
  const { error: updateError } = await adminClient.auth.admin.updateUserById(
    targetUserId,
    { password: newPassword },
  );

  if (updateError) {
    return jsonResponse(
      {
        ok: false,
        code: "password_update_failed",
        error: updateError.message || "Could not update user password.",
      },
      500,
    );
  }

  // 6. Revoke existing sessions for the target user (best-effort after update).
  let sessionsRevoked = false;
  let revokedCount = 0;

  if (authCheck.isSelfReset) {
    try {
      const { error: signOutError } = await adminClient.auth.admin.signOut(
        callerJwt,
        "global",
      );
      if (!signOutError) {
        sessionsRevoked = true;
      }
    } catch {
      // Fall through to revoke_user_sessions RPC.
    }
  }

  try {
    const { data: rpcCount, error: rpcError } = await adminClient.rpc(
      "revoke_user_sessions",
      { p_user_id: targetUserId },
    );
    if (!rpcError) {
      revokedCount = typeof rpcCount === "number" ? rpcCount : 0;
      sessionsRevoked = true;
    }
  } catch {
    // Do not fail password reset if session cleanup fails.
  }

  // 7. Record immutable audit log entry (NEVER include password material).
  try {
    await adminClient.from("audit_logs").insert({
      store_id: targetProfile!.store_id,
      user_id: callerProfile!.id,
      action: "admin_reset_password",
      table_name: "profiles",
      record_id: targetUserId,
      old_data: null,
      new_data: {
        target_user_id: targetUserId,
        target_role: targetProfile!.role,
        is_self_reset: authCheck.isSelfReset,
        sessions_revoked: sessionsRevoked,
        revoked_session_count: revokedCount,
      },
    });
  } catch {
    // Audit logging failure must not hide a completed password reset,
    // though operators should monitor edge function logs if this occurs.
    console.error("Failed to insert admin_reset_password audit log");
  }

  return jsonResponse(
    {
      ok: true,
      target_user_id: targetUserId,
      is_self_reset: authCheck.isSelfReset,
      sessions_revoked: sessionsRevoked,
    },
    200,
  );
});
