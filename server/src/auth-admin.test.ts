import Fastify from "fastify";
import argon2 from "argon2";
import { describe, expect, it } from "vitest";
import { readFileSync } from "node:fs";
import type { Pool } from "pg";
import { isGameplayAccessToken, registerAuthRoutes } from "./auth.js";

const ADMIN_ID = "e3057a50-9771-41ca-ac06-f2445ea77111";
const PLAYER_ID = "fc461aaf-9fe0-4f94-b090-0a6d72441711";
const PASSWORD = "Passphrase-For-Test-2026";

interface RefreshTokenRow { jti: string; userId: string; familyId: string; expiresAtMs: number; consumed: boolean; revoked: boolean }

async function fixture(refreshTokens: RefreshTokenRow[] = []) {
  const secret = await argon2.hash(PASSWORD, { type: argon2.argon2id });
  const users = [
    { id: ADMIN_ID, username: "approved_operator", email: "operator@example.test", password_hash: secret },
    { id: PLAYER_ID, username: "normal_player", email: "player@example.test", password_hash: secret },
  ];
  const query = (sql: string, values: unknown[]) => {
    if (sql.startsWith("SELECT id, username, email, password_hash")) {
      const user = users.find(u => u.username === values[0] || u.email === values[0]);
      return Promise.resolve({ rows: user ? [user] : [], rowCount: user ? 1 : 0 });
    }
    if (sql.startsWith("SELECT id, username, email FROM users WHERE id")) {
      const user = users.find(u => u.id === values[0]);
      return Promise.resolve({ rows: user ? [{ id: user.id, username: user.username, email: user.email }] : [], rowCount: user ? 1 : 0 });
    }
    if (sql.startsWith("SELECT id FROM users WHERE username")) {
      return Promise.resolve({ rows: [], rowCount: 0 });
    }
    if (sql.startsWith("INSERT INTO users")) {
      const user = { id: "a7c054b6-e5b7-4d4b-9d31-3d75f64286ce", username: values[0] as string, email: values[1] as string, password_hash: values[2] as string };
      users.push(user);
      return Promise.resolve({ rows: [{ id: user.id, username: user.username, email: user.email }], rowCount: 1 });
    }
    if (sql.startsWith("INSERT INTO auth_refresh_tokens")) {
      const [jti, userId, familyId, ttlSeconds] = values as [string, string, string, number];
      if (refreshTokens.some(t => t.familyId === familyId && t.revoked)) return Promise.resolve({ rows: [], rowCount: 0 });
      refreshTokens.push({ jti, userId, familyId, expiresAtMs: Date.now() + ttlSeconds * 1000, consumed: false, revoked: false });
      return Promise.resolve({ rows: [], rowCount: 1 });
    }
    if (sql.startsWith("UPDATE auth_refresh_tokens SET consumed_at")) {
      const token = refreshTokens.find(t => t.jti === values[0] && t.userId === values[1]
        && !t.consumed && !t.revoked && t.expiresAtMs > Date.now());
      if (!token) return Promise.resolve({ rows: [], rowCount: 0 });
      token.consumed = true;
      return Promise.resolve({ rows: [{ family_id: token.familyId }], rowCount: 1 });
    }
    if (sql.startsWith("UPDATE auth_refresh_tokens SET revoked_at")) {
      const families = new Set(refreshTokens.filter(t => t.jti === values[0] && t.userId === values[1]).map(t => t.familyId));
      const revoked = refreshTokens.filter(t => families.has(t.familyId));
      for (const token of revoked) token.revoked = true;
      return Promise.resolve({ rows: [], rowCount: revoked.length });
    }
    throw new Error("Unexpected SQL in auth fixture: " + sql);
  };
  const app = Fastify();
  await registerAuthRoutes(app, { query } as unknown as Pool, { adminUserIds: new Set([ADMIN_ID]) });
  return app;
}

describe("scoped player registration and admin authentication", () => {
  it("registers new players without elevating user-supplied roles", async () => {
    const app = await fixture();
    try {
      const attempt = await app.inject({ method: "POST", url: "/auth/register", payload: {
        username: "role_attack", email: "role_attack@example.test", password: PASSWORD, role: "admin",
      } });
      // Fastify's Ajv removes unrecognised fields by design. Acceptance is
      // safe only if an injected 'role' cannot make the new user an admin.
      expect(attempt.statusCode).toBe(201);
      const attempted = attempt.json<{ accessToken: string; user: { id: string; username: string; email: string } }>();
      expect(attempted.user).not.toHaveProperty("role");
      const injectedRoleAccess = await app.inject({
        method: "GET", url: "/auth/admin/me",
        headers: { authorization: "Bearer " + attempted.accessToken },
      });
      expect(injectedRoleAccess.statusCode).toBe(401);
      const created = await app.inject({ method: "POST", url: "/auth/register", payload: {
        username: "new_player", email: "new_player@example.test", password: PASSWORD,
      } });
      expect(created.statusCode).toBe(201);
      const token = created.json<{ accessToken: string }>().accessToken;
      expect(token).toBeTruthy();
      const adminMe = await app.inject({ method: "GET", url: "/auth/admin/me", headers: { authorization: "Bearer " + token } });
      expect(adminMe.statusCode).toBe(401);
    } finally { await app.close(); }
  });

  it("rejects ordinary players and bad passwords on the admin-only login", async () => {
    const app = await fixture();
    try {
      const user = await app.inject({ method: "POST", url: "/auth/admin/login", payload: { identifier: "normal_player", password: PASSWORD } });
      expect(user.statusCode).toBe(401);
      const wrong = await app.inject({ method: "POST", url: "/auth/admin/login", payload: { identifier: "approved_operator", password: "wrong" } });
      expect(wrong.statusCode).toBe(401);
      expect(user.json()).toMatchObject({ error: "UNAUTHORIZED" });
      expect(wrong.json()).toMatchObject({ error: "UNAUTHORIZED" });
    } finally { await app.close(); }
  });

  it("requires an admin-scoped JWT AND configured user UUID for admin access", async () => {
    const app = await fixture();
    try {
      const playerMode = await app.inject({ method: "POST", url: "/auth/login", payload: { identifier: "approved_operator", password: PASSWORD } });
      expect(playerMode.statusCode).toBe(200);
      const playerToken = playerMode.json<{ accessToken: string }>().accessToken;
      const playerMe = await app.inject({ method: "GET", url: "/auth/admin/me", headers: { authorization: "Bearer " + playerToken } });
      expect(playerMe.statusCode).toBe(401);

      const login = await app.inject({ method: "POST", url: "/auth/admin/login", payload: { identifier: "approved_operator", password: PASSWORD } });
      expect(login.statusCode).toBe(200);
      expect(login.json<{ role: string }>().role).toBe("admin");
      const adminToken = login.json<{ accessToken: string }>().accessToken;
      const adminMe = await app.inject({ method: "GET", url: "/auth/admin/me", headers: { authorization: "Bearer " + adminToken } });
      expect(adminMe.statusCode).toBe(200);
      expect(adminMe.json()).toMatchObject({ role: "admin", user: { id: ADMIN_ID } });
    } finally { await app.close(); }
  });

  it("refreshes a player session and rejects admin or access tokens", async () => {
    const app = await fixture();
    try {
      const login = await app.inject({ method: "POST", url: "/auth/login", payload: { identifier: "normal_player", password: PASSWORD } });
      expect(login.statusCode).toBe(200);
      const session = login.json<{ accessToken: string; refreshToken: string }>();
      expect(session.refreshToken).toBeTruthy();
      const refreshed = await app.inject({ method: "POST", url: "/auth/refresh", payload: { refreshToken: session.refreshToken } });
      expect(refreshed.statusCode).toBe(200);
      const next = refreshed.json<{ accessToken: string; refreshToken: string }>();
      expect(next.accessToken).toBeTruthy();
      expect(next.refreshToken).not.toBe(session.refreshToken);
      const accessAsRefresh = await app.inject({ method: "POST", url: "/auth/refresh", payload: { refreshToken: session.accessToken } });
      expect(accessAsRefresh.statusCode).toBe(401);
      const admin = await app.inject({ method: "POST", url: "/auth/admin/login", payload: { identifier: "approved_operator", password: PASSWORD } });
      expect(admin.json()).not.toHaveProperty("refreshToken");
      const adminAsRefresh = await app.inject({ method: "POST", url: "/auth/refresh", payload: { refreshToken: admin.json<{ accessToken: string }>().accessToken } });
      expect(adminAsRefresh.statusCode).toBe(401);
      expect(isGameplayAccessToken({ role: "player", typ: "access" })).toBe(true);
      expect(isGameplayAccessToken({ role: "admin", typ: "access" })).toBe(false);
      expect(isGameplayAccessToken({ role: "player", typ: "refresh" })).toBe(false);
      expect(isGameplayAccessToken({})).toBe(true);
    } finally { await app.close(); }
  });

  it("makes refresh tokens single use and revokes the family on replay (issue #255)", async () => {
    const tokens: RefreshTokenRow[] = [];
    const app = await fixture(tokens);
    try {
      const login = await app.inject({ method: "POST", url: "/auth/login", payload: { identifier: "normal_player", password: PASSWORD } });
      const first = login.json<{ refreshToken: string }>().refreshToken;
      expect(tokens).toHaveLength(1);
      const rotated = await app.inject({ method: "POST", url: "/auth/refresh", payload: { refreshToken: first } });
      expect(rotated.statusCode).toBe(200);
      const second = rotated.json<{ refreshToken: string }>().refreshToken;
      expect(tokens).toHaveLength(2);
      expect(tokens[1].familyId).toBe(tokens[0].familyId);

      // Replaying the consumed token is rejected and revokes the descendant as well.
      const replay = await app.inject({ method: "POST", url: "/auth/refresh", payload: { refreshToken: first } });
      expect(replay.statusCode).toBe(401);
      expect(tokens.every(t => t.revoked)).toBe(true);
      const afterRevoke = await app.inject({ method: "POST", url: "/auth/refresh", payload: { refreshToken: second } });
      expect(afterRevoke.statusCode).toBe(401);

      // A fresh sign-in starts a new, independent family.
      const relogin = await app.inject({ method: "POST", url: "/auth/login", payload: { identifier: "normal_player", password: PASSWORD } });
      const fresh = await app.inject({ method: "POST", url: "/auth/refresh", payload: { refreshToken: relogin.json<{ refreshToken: string }>().refreshToken } });
      expect(fresh.statusCode).toBe(200);
    } finally { await app.close(); }
  });

  it("rejects refresh JWTs with no recorded jti and refresh tokens on /auth/me", async () => {
    const tokens: RefreshTokenRow[] = [];
    const app = await fixture(tokens);
    try {
      const unrecorded = app.jwt.sign({ sub: PLAYER_ID, username: "normal_player", role: "player", typ: "refresh", jti: "0b7c8f8e-8d0e-4c43-9f4b-0b5a7f1c2d3e" });
      expect((await app.inject({ method: "POST", url: "/auth/refresh", payload: { refreshToken: unrecorded } })).statusCode).toBe(401);
      const noJti = app.jwt.sign({ sub: PLAYER_ID, username: "normal_player", role: "player", typ: "refresh" });
      expect((await app.inject({ method: "POST", url: "/auth/refresh", payload: { refreshToken: noJti } })).statusCode).toBe(401);

      const login = await app.inject({ method: "POST", url: "/auth/login", payload: { identifier: "normal_player", password: PASSWORD } });
      const session = login.json<{ accessToken: string; refreshToken: string }>();
      const viaRefresh = await app.inject({ method: "GET", url: "/auth/me", headers: { authorization: "Bearer " + session.refreshToken } });
      expect(viaRefresh.statusCode).toBe(401);
      const viaAccess = await app.inject({ method: "GET", url: "/auth/me", headers: { authorization: "Bearer " + session.accessToken } });
      expect(viaAccess.statusCode).toBe(200);
    } finally { await app.close(); }
  });

  it("declares refreshToken as required in the registration response", async () => {
    const app = await fixture();
    try {
      const created = await app.inject({ method: "POST", url: "/auth/register", payload: {
        username: "schema_player", email: "schema_player@example.test", password: PASSWORD,
      } });
      expect(created.statusCode).toBe(201);
      expect(typeof created.json<{ refreshToken?: unknown }>().refreshToken).toBe("string");
    } finally { await app.close(); }
  });

  it("fails closed when no administrator IDs are provisioned", async () => {
    const app = Fastify();
    const secret = await argon2.hash(PASSWORD);
    const query = () => Promise.resolve({ rows: [{ id: ADMIN_ID, username: "approved_operator", email: "operator@example.test", password_hash: secret }], rowCount: 1 });
    try {
      await registerAuthRoutes(app, { query } as unknown as Pool, { adminUserIds: new Set() });
      const result = await app.inject({ method: "POST", url: "/auth/admin/login", payload: { identifier: "approved_operator", password: PASSWORD } });
      expect(result.statusCode).toBe(401);
    } finally { await app.close(); }
  });
});

describe("deployment wiring for the administrator allowlist", () => {
  it("forwards ADMIN_USER_IDS into the server container with an empty default", () => {
    const compose = readFileSync(new URL("../../docker-compose.yml", import.meta.url), "utf8");
    const serverBlock = compose.split(/^ {2}server:\s*$/m)[1]?.split(/^ {2}\S/m)[0] ?? "";
    expect(serverBlock).toContain("environment:");
    // Pass-through with an empty default: no admin exists unless an operator sets it.
    expect(serverBlock).toMatch(/^\s+ADMIN_USER_IDS: \$\{ADMIN_USER_IDS:-\}\s*$/m);
  });
});
