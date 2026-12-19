// Pure validation and authorization helpers for admin-reset-password.
// Keep password policy rules strictly in sync with:
//   lib/core/utils/password_policy.dart

export const MINIMUM_PASSWORD_LENGTH = 12;
export const MAXIMUM_PASSWORD_BYTES = 72; // bcrypt truncates input beyond 72 bytes.

export type PasswordPolicyIssue =
  | "tooShort"
  | "tooLong"
  | "missingUppercase"
  | "missingLowercase"
  | "missingDigit"
  | "missingSymbol";

export interface ResetPasswordPayload {
  target_user_id: string;
  new_password: string;
}

export interface ProfileRow {
  id: string;
  store_id: string;
  role: string;
  is_active: boolean;
}

const UUID_REGEX =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

const ALLOWED_KEYS = new Set(["target_user_id", "new_password"]);

const PASSWORD_ISSUE_MESSAGES: Record<PasswordPolicyIssue, string> = {
  tooShort:
    "Password policy requires at least 12 characters with uppercase, lowercase, a number, and a symbol.",
  tooLong: "Password must be at most 72 bytes.",
  missingUppercase:
    "Password policy requires at least 12 characters with uppercase, lowercase, a number, and a symbol.",
  missingLowercase:
    "Password policy requires at least 12 characters with uppercase, lowercase, a number, and a symbol.",
  missingDigit:
    "Password policy requires at least 12 characters with uppercase, lowercase, a number, and a symbol.",
  missingSymbol:
    "Password policy requires at least 12 characters with uppercase, lowercase, a number, and a symbol.",
};

export function validatePasswordPolicy(
  value: string,
): PasswordPolicyIssue | null {
  if (value.length < MINIMUM_PASSWORD_LENGTH) return "tooShort";
  if (new TextEncoder().encode(value).length > MAXIMUM_PASSWORD_BYTES) {
    return "tooLong";
  }
  if (!/[A-Z]/.test(value)) return "missingUppercase";
  if (!/[a-z]/.test(value)) return "missingLowercase";
  if (!/[0-9]/.test(value)) return "missingDigit";
  if (!/[^A-Za-z0-9]/.test(value)) return "missingSymbol";
  return null;
}

export function passwordIssueMessage(issue: PasswordPolicyIssue): string {
  return PASSWORD_ISSUE_MESSAGES[issue];
}

export function parseResetPayload(
  raw: unknown,
):
  | { ok: true; value: ResetPasswordPayload }
  | { ok: false; error: string; code: string } {
  if (raw === null || typeof raw !== "object" || Array.isArray(raw)) {
    return {
      ok: false,
      code: "invalid_payload",
      error: "Request body must be a JSON object.",
    };
  }

  const record = raw as Record<string, unknown>;
  for (const key of Object.keys(record)) {
    if (!ALLOWED_KEYS.has(key)) {
      return {
        ok: false,
        code: "unexpected_field",
        error: `Unexpected field: ${key}`,
      };
    }
  }

  const targetUserId = record.target_user_id;
  const newPassword = record.new_password;

  if (typeof targetUserId !== "string" || !UUID_REGEX.test(targetUserId)) {
    return {
      ok: false,
      code: "invalid_target_user_id",
      error: "target_user_id must be a valid UUID.",
    };
  }

  if (typeof newPassword !== "string") {
    return {
      ok: false,
      code: "invalid_password",
      error: "new_password must be a string.",
    };
  }

  const policyIssue = validatePasswordPolicy(newPassword);
  if (policyIssue !== null) {
    return {
      ok: false,
      code: `password_${policyIssue}`,
      error: passwordIssueMessage(policyIssue),
    };
  }

  return {
    ok: true,
    value: {
      target_user_id: targetUserId.toLowerCase(),
      new_password: newPassword,
    },
  };
}

export function checkResetAuthorization(
  caller: ProfileRow | null,
  target: ProfileRow | null,
):
  | { ok: true; isSelfReset: boolean }
  | { ok: false; status: number; code: string; error: string } {
  if (!caller || !caller.is_active || caller.role !== "super_admin") {
    return {
      ok: false,
      status: 403,
      code: "forbidden",
      error: "Only active super_admin accounts can reset passwords.",
    };
  }

  if (!target) {
    return {
      ok: false,
      status: 404,
      code: "target_not_found",
      error: "Target user profile was not found.",
    };
  }

  const isSelfReset = caller.id.toLowerCase() === target.id.toLowerCase();

  // Peer super_admin resets are forbidden: only self-reset or non-super_admin.
  if (target.role === "super_admin" && !isSelfReset) {
    return {
      ok: false,
      status: 403,
      code: "peer_super_admin_forbidden",
      error: "Cannot reset another super_admin account's password.",
    };
  }

  return { ok: true, isSelfReset };
}

export function extractBearerToken(authHeader: string | null): string | null {
  if (!authHeader) return null;
  const match = authHeader.match(/^Bearer\s+(.+)$/i);
  if (!match) return null;
  const token = match[1].trim();
  return token.length > 0 ? token : null;
}

/** Supabase includes the authenticated assurance level in the signed JWT. */
export function hasMfaAssurance(token: string): boolean {
  try {
    const encoded = token.split(".")[1];
    if (!encoded) return false;
    const normalized = encoded.replace(/-/g, "+").replace(/_/g, "/").padEnd(
      Math.ceil(encoded.length / 4) * 4,
      "=",
    );
    const payload = JSON.parse(atob(normalized)) as Record<string, unknown>;
    return payload.aal === "aal2";
  } catch {
    return false;
  }
}
