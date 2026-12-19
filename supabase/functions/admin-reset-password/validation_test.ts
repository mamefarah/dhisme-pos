import {
  checkResetAuthorization,
  extractBearerToken,
  hasMfaAssurance,
  parseResetPayload,
  type ProfileRow,
  validatePasswordPolicy,
} from "./validation.ts";

function assertEquals<T>(actual: T, expected: T, message?: string): void {
  if (JSON.stringify(actual) !== JSON.stringify(expected)) {
    throw new Error(
      `${message ?? "Assertion failed"}: expected ${JSON.stringify(expected)}, got ${JSON.stringify(actual)}`,
    );
  }
}

const VALID_UUID = "11111111-1111-4111-8111-111111111111";
const OTHER_UUID = "22222222-2222-4222-8222-222222222222";
const STORE_A = "aaaa0000-0000-0000-0000-000000000001";
const STORE_B = "bbbb0000-0000-0000-0000-000000000002";

const superAdmin: ProfileRow = {
  id: VALID_UUID,
  store_id: STORE_A,
  role: "super_admin",
  is_active: true,
};

const peerSuperAdmin: ProfileRow = {
  id: OTHER_UUID,
  store_id: STORE_A,
  role: "super_admin",
  is_active: true,
};

const ownerOtherStore: ProfileRow = {
  id: OTHER_UUID,
  store_id: STORE_B,
  role: "owner",
  is_active: true,
};

Deno.test("validatePasswordPolicy matches password_policy.dart", () => {
  assertEquals(validatePasswordPolicy("DhismePilot#2026"), null);
  assertEquals(validatePasswordPolicy("Short#2Aa"), "tooShort");
  assertEquals(validatePasswordPolicy("dhismepilot#2026"), "missingUppercase");
  assertEquals(validatePasswordPolicy("DHISMEPILOT#2026"), "missingLowercase");
  assertEquals(validatePasswordPolicy("DhismePilot#Pass"), "missingDigit");
  assertEquals(validatePasswordPolicy("DhismePilot2026"), "missingSymbol");
  assertEquals(validatePasswordPolicy("A1a!" + "x".repeat(70)), "tooLong");
});

Deno.test("parseResetPayload enforces strict schema and UUID", () => {
  const valid = parseResetPayload({
    target_user_id: VALID_UUID.toUpperCase(),
    new_password: "DhismePilot#2026",
  });
  assertEquals(valid.ok, true);
  if (valid.ok) {
    assertEquals(valid.value.target_user_id, VALID_UUID);
  }

  const badField = parseResetPayload({
    target_user_id: VALID_UUID,
    new_password: "DhismePilot#2026",
    extra: true,
  });
  assertEquals(badField.ok, false);
  if (!badField.ok) assertEquals(badField.code, "unexpected_field");

  const badUuid = parseResetPayload({
    target_user_id: "not-a-uuid",
    new_password: "DhismePilot#2026",
  });
  assertEquals(badUuid.ok, false);
  if (!badUuid.ok) assertEquals(badUuid.code, "invalid_target_user_id");

  const weakPwd = parseResetPayload({
    target_user_id: VALID_UUID,
    new_password: "weak",
  });
  assertEquals(weakPwd.ok, false);
  if (!weakPwd.ok) assertEquals(weakPwd.code, "password_tooShort");
});

Deno.test("checkResetAuthorization enforces role, cross-store, and peer rules", () => {
  // Active super_admin resetting self -> allowed.
  assertEquals(checkResetAuthorization(superAdmin, superAdmin), {
    ok: true,
    isSelfReset: true,
  });

  // Active super_admin resetting owner in another store -> allowed.
  assertEquals(checkResetAuthorization(superAdmin, ownerOtherStore), {
    ok: true,
    isSelfReset: false,
  });

  // Active super_admin resetting peer super_admin -> forbidden.
  const peer = checkResetAuthorization(superAdmin, peerSuperAdmin);
  assertEquals(peer.ok, false);
  if (!peer.ok) {
    assertEquals(peer.status, 403);
    assertEquals(peer.code, "peer_super_admin_forbidden");
  }

  // Inactive super_admin -> forbidden.
  const inactive = checkResetAuthorization(
    { ...superAdmin, is_active: false },
    ownerOtherStore,
  );
  assertEquals(inactive.ok, false);
  if (!inactive.ok) assertEquals(inactive.status, 403);

  // Store owner -> forbidden.
  const ownerCaller = checkResetAuthorization(ownerOtherStore, superAdmin);
  assertEquals(ownerCaller.ok, false);
  if (!ownerCaller.ok) assertEquals(ownerCaller.status, 403);

  // Missing target -> 404.
  const missing = checkResetAuthorization(superAdmin, null);
  assertEquals(missing.ok, false);
  if (!missing.ok) assertEquals(missing.status, 404);
});

Deno.test("extractBearerToken parses Bearer headers", () => {
  assertEquals(extractBearerToken("Bearer abc.def.ghi"), "abc.def.ghi");
  assertEquals(extractBearerToken("bearer  tok  "), "tok");
  assertEquals(extractBearerToken("Basic xyz"), null);
  assertEquals(extractBearerToken("Bearer   "), null);
  assertEquals(extractBearerToken(null), null);
});

Deno.test("hasMfaAssurance requires a signed-session aal2 claim", () => {
  const payload = btoa(JSON.stringify({ aal: "aal2" }))
    .replace(/\+/g, "-")
    .replace(/\//g, "_")
    .replace(/=+$/, "");
  assertEquals(hasMfaAssurance(`header.${payload}.signature`), true);
  const aal1 = btoa(JSON.stringify({ aal: "aal1" }))
    .replace(/\+/g, "-")
    .replace(/\//g, "_")
    .replace(/=+$/, "");
  assertEquals(hasMfaAssurance(`header.${aal1}.signature`), false);
  assertEquals(hasMfaAssurance("not-a-jwt"), false);
});
