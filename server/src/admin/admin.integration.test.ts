import { randomUUID } from "node:crypto";
import { afterAll, beforeAll, describe, expect, it } from "vitest";
import type { FastifyInstance } from "fastify";
import type { Pool } from "pg";
import { buildApp } from "../app.js";
import { createDbPool } from "../db.js";
import { PlayerStore } from "../player.js";
import { getShopItem } from "../shop.js";
import { gameSettings, resetGameSettingsForTests } from "./game-settings.js";
import { createCombatTarget } from "../combat.js";

// Test-only value generated per run; never a real credential.
const SETUP_TOKEN = "test-setup-" + randomUUID() + randomUUID();
const PASSWORD = "Admin-Test-Passphrase-2026";
const unique = () => randomUUID().replace(/-/g, "").slice(0, 20);

let db: Pool;
let app: FastifyInstance;
let adminUsername: string;
let adminId: string;
let adminToken: string;

async function register(a: FastifyInstance) {
  const u = unique();
  const r = await a.inject({ method: "POST", url: "/auth/register", payload: { username: "p_" + u, email: "p_" + u + "@example.test", password: PASSWORD } });
  expect(r.statusCode).toBe(201);
  const body = r.json<{ user: { id: string; email: string }; accessToken: string; refreshToken: string }>();
  await new PlayerStore(db).loadOrCreate(body.user.id);
  return { id: body.user.id, email: body.user.email, token: body.accessToken, refreshToken: body.refreshToken };
}

async function waitFor<T>(fn: () => Promise<T | null | undefined>, ms = 3000): Promise<T> {
  const until = Date.now() + ms;
  for (;;) {
    const v = await fn();
    if (v) return v;
    if (Date.now() > until) throw new Error("timed out");
    await new Promise(r => setTimeout(r, 50));
  }
}

const auth = (token: string) => ({ authorization: "Bearer " + token });

beforeAll(async () => {
  db = createDbPool();
  // Isolated test database: start from "no admin has been set up yet".
  await db.query("DELETE FROM admin_accounts");
  await db.query("DELETE FROM game_config_versions");
  resetGameSettingsForTests();
  app = await buildApp({ db, adminSetupToken: SETUP_TOKEN, adminUserIds: new Set() });
});

afterAll(async () => {
  resetGameSettingsForTests();
  await app.close();
  await db.end();
});

describe("admin setup (one-time token)", () => {
  it("is disabled entirely when no setup token is configured", async () => {
    const other = await buildApp({ db, adminSetupToken: null, adminUserIds: new Set() });
    try {
      expect((await other.inject({ method: "GET", url: "/admin/setup/status" })).json()).toEqual({ setupAvailable: false });
      const r = await other.inject({ method: "POST", url: "/admin/setup", payload: { setupToken: SETUP_TOKEN, username: "x_" + unique(), email: unique() + "@example.test", password: PASSWORD } });
      expect(r.statusCode).toBe(404);
    } finally {
      await other.close();
    }
  });

  it("rejects a wrong token and weak passwords, then creates exactly one admin", async () => {
    expect((await app.inject({ method: "GET", url: "/admin/setup/status" })).json()).toEqual({ setupAvailable: true });
    adminUsername = "admin_" + unique();
    const payload = { setupToken: SETUP_TOKEN, username: adminUsername, email: adminUsername + "@example.test", password: PASSWORD };
    expect((await app.inject({ method: "POST", url: "/admin/setup", payload: { ...payload, setupToken: SETUP_TOKEN + "x" } })).statusCode).toBe(401);
    expect((await app.inject({ method: "POST", url: "/admin/setup", payload: { ...payload, password: "short" } })).statusCode).toBe(400);
    const created = await app.inject({ method: "POST", url: "/admin/setup", payload });
    expect(created.statusCode).toBe(201);
    adminId = created.json<{ user: { id: string } }>().user.id;
    const stored = await db.query<{ password_hash: string }>("SELECT password_hash FROM users WHERE id=$1", [adminId]);
    expect(stored.rows[0].password_hash.startsWith("$argon2id$")).toBe(true);
    // A second attempt (even with the right token) is refused.
    const again = await app.inject({ method: "POST", url: "/admin/setup", payload: { ...payload, username: "admin_" + unique(), email: unique() + "@example.test" } });
    expect(again.statusCode).toBe(409);
    expect((await app.inject({ method: "GET", url: "/admin/setup/status" })).json()).toEqual({ setupAvailable: false });
    const audit = await db.query("SELECT 1 FROM admin_audit_log WHERE action='admin.setup' AND admin_user_id=$1", [adminId]);
    expect(audit.rowCount).toBe(1);
  });

  it("lets the new admin sign in with an admin-scoped token", async () => {
    const r = await app.inject({ method: "POST", url: "/auth/admin/login", payload: { identifier: adminUsername, password: PASSWORD } });
    expect(r.statusCode).toBe(200);
    adminToken = r.json<{ accessToken: string }>().accessToken;
    expect((await app.inject({ method: "GET", url: "/auth/admin/me", headers: auth(adminToken) })).statusCode).toBe(200);
    expect((await app.inject({ method: "GET", url: "/admin/api/settings", headers: auth(adminToken) })).statusCode).toBe(200);
  });
});

describe("admin role enforcement", () => {
  it("blocks normal players from every admin route and from admin login", async () => {
    const player = await register(app);
    expect((await app.inject({ method: "POST", url: "/auth/admin/login", payload: { identifier: player.email, password: PASSWORD } })).statusCode).toBe(401);
    const routes: Array<{ method: "GET" | "PUT" | "POST"; url: string; payload?: unknown }> = [
      { method: "GET", url: "/admin/api/settings" },
      { method: "PUT", url: "/admin/api/settings", payload: { settings: { maintenanceMode: true } } },
      { method: "GET", url: "/admin/api/settings/history" },
      { method: "POST", url: "/admin/api/settings/rollback", payload: { version: 0 } },
      { method: "GET", url: "/admin/api/stats" },
      { method: "GET", url: "/admin/api/audit" },
    ];
    // A role:"admin" claim on a non-admin account (as if a token were forged) is still refused.
    const forged = app.jwt.sign({ sub: player.id, username: "p", role: "admin", typ: "access" });
    const adminRefreshShaped = app.jwt.sign({ sub: adminId, username: adminUsername, role: "admin", typ: "refresh" });
    for (const route of routes) {
      expect((await app.inject({ ...route, payload: route.payload as never })).statusCode, route.url + " anon").toBe(401);
      expect((await app.inject({ ...route, payload: route.payload as never, headers: auth(player.token) })).statusCode, route.url + " player").toBe(403);
      expect((await app.inject({ ...route, payload: route.payload as never, headers: auth(forged) })).statusCode, route.url + " forged").toBe(403);
      expect((await app.inject({ ...route, payload: route.payload as never, headers: auth(adminRefreshShaped) })).statusCode, route.url + " refresh").toBe(403);
    }
    expect(gameSettings().maintenanceMode).toBe(false);
  });

  it("rejects admin tokens on gameplay routes", async () => {
    const r = await app.inject({ method: "POST", url: "/shop/purchase", headers: auth(adminToken), payload: { requestId: randomUUID(), itemId: "defence.cannon", quantity: 1 } });
    expect(r.statusCode).toBe(401);
  });

  it("locks admin login after 5 failures, even for the right password, then recovers", async () => {
    // Separate app instances so the per-IP route rate limit (5/min) is not what trips;
    // the lockout itself is shared through the database, as across real instances.
    const attacker = await buildApp({ db, adminSetupToken: null, adminUserIds: new Set() });
    const checker = await buildApp({ db, adminSetupToken: null, adminUserIds: new Set() });
    try {
      for (let i = 0; i < 5; i += 1) {
        const r = await attacker.inject({ method: "POST", url: "/auth/admin/login", payload: { identifier: adminUsername, password: "wrong-password-" + i } });
        expect(r.statusCode).toBe(401);
      }
      const locked = await checker.inject({ method: "POST", url: "/auth/admin/login", payload: { identifier: adminUsername, password: PASSWORD } });
      expect(locked.statusCode).toBe(429);
      expect(locked.json<{ error: string }>().error).toBe("ADMIN_LOCKED");
      const failures = await db.query("SELECT details FROM admin_audit_log WHERE action='admin.login_failed' ORDER BY id DESC LIMIT 1");
      expect(JSON.stringify(failures.rows[0])).not.toContain(adminUsername);
      await db.query("UPDATE admin_login_lockouts SET locked_until = CURRENT_TIMESTAMP - interval '1 second' WHERE identifier=$1", [adminUsername]);
      const ok = await checker.inject({ method: "POST", url: "/auth/admin/login", payload: { identifier: adminUsername, password: PASSWORD } });
      expect(ok.statusCode).toBe(200);
      adminToken = ok.json<{ accessToken: string }>().accessToken;
      expect((await db.query("SELECT 1 FROM admin_login_lockouts WHERE identifier=$1", [adminUsername])).rowCount).toBe(0);
    } finally {
      await attacker.close();
      await checker.close();
    }
  }, 30_000);
});

describe("admin free shop", () => {
  const item = getShopItem("defence.cannon")!;

  it("charges admins 0 gold server-side and audits it", async () => {
    const login = await app.inject({ method: "POST", url: "/auth/login", payload: { identifier: adminUsername, password: PASSWORD } });
    expect(login.statusCode).toBe(200);
    const gameplayToken = login.json<{ accessToken: string }>().accessToken;
    await new PlayerStore(db).loadOrCreate(adminId);
    await db.query("UPDATE player_profiles SET gold=0, inventory='{}'::jsonb WHERE user_id=$1", [adminId]);
    const r = await app.inject({ method: "POST", url: "/shop/purchase", headers: auth(gameplayToken), payload: { requestId: randomUUID(), itemId: item.id, quantity: 2 } });
    expect(r.statusCode).toBe(200);
    const body = r.json<{ totalGold: string; adminFree?: boolean; transactionId: string }>();
    expect(body.totalGold).toBe("0");
    expect(body.adminFree).toBe(true);
    const profile = await db.query<{ gold: string; inventory: Record<string, number> }>("SELECT gold, inventory FROM player_profiles WHERE user_id=$1", [adminId]);
    expect(profile.rows[0].gold).toBe("0");
    expect(profile.rows[0].inventory[item.id]).toBe(2);
    const audit = await waitFor(async () => (await db.query<{ details: { transactionId: string; listGold: string } }>("SELECT details FROM admin_audit_log WHERE action='shop.free_purchase' AND admin_user_id=$1", [adminId])).rows[0]);
    expect(audit.details.transactionId).toBe(body.transactionId);
    expect(audit.details.listGold).toBe((item.priceGold * 2n).toString());
  });

  it("never gives normal players a free purchase, whatever the client sends", async () => {
    const player = await register(app);
    await db.query("UPDATE player_profiles SET gold=0 WHERE user_id=$1", [player.id]);
    const normal = await app.inject({ method: "POST", url: "/shop/purchase", headers: auth(player.token), payload: { requestId: randomUUID(), itemId: item.id, quantity: 1 } });
    expect(normal.statusCode).toBe(409);
    expect(normal.json<{ error: string }>().error).toBe("INSUFFICIENT_GOLD");
    const spoof = await app.inject({ method: "POST", url: "/shop/purchase", headers: auth(player.token), payload: { requestId: randomUUID(), itemId: item.id, quantity: 1, adminFree: true, totalGold: "0" } });
    // Unknown body fields are stripped by the schema; the price is still computed server-side.
    expect(spoof.statusCode).toBe(409);
    expect(spoof.json<{ error: string }>().error).toBe("INSUFFICIENT_GOLD");
    await db.query("UPDATE player_profiles SET gold=$2 WHERE user_id=$1", [player.id, item.priceGold.toString()]);
    const paid = await app.inject({ method: "POST", url: "/shop/purchase", headers: auth(player.token), payload: { requestId: randomUUID(), itemId: item.id, quantity: 1 } });
    expect(paid.statusCode).toBe(200);
    expect(paid.json<{ totalGold: string; adminFree?: boolean }>()).toMatchObject({ totalGold: item.priceGold.toString() });
    expect(paid.json<{ adminFree?: boolean }>().adminFree).toBeUndefined();
    const audit = await db.query("SELECT 1 FROM admin_audit_log WHERE action='shop.free_purchase' AND admin_user_id=$1", [player.id]);
    expect(audit.rowCount).toBe(0);
  });

  it("also honours the ADMIN_USER_IDS env allowlist", async () => {
    const seed = await register(app);
    const allowApp = await buildApp({ db, adminSetupToken: null, adminUserIds: new Set([seed.id]) });
    try {
      await db.query("UPDATE player_profiles SET gold=0 WHERE user_id=$1", [seed.id]);
      const r = await allowApp.inject({ method: "POST", url: "/shop/purchase", headers: auth(seed.token), payload: { requestId: randomUUID(), itemId: item.id, quantity: 1 } });
      expect(r.statusCode).toBe(200);
      expect(r.json<{ totalGold: string }>().totalGold).toBe("0");
    } finally {
      await allowApp.close();
    }
  });
});

describe("live game settings, AI knobs and rollback", () => {
  it("validates, publishes, applies and rolls back", async () => {
    const bad = await app.inject({ method: "PUT", url: "/admin/api/settings", headers: auth(adminToken), payload: { settings: { ai: { creatureAggroMultiplier: 10 } } } });
    expect(bad.statusCode).toBe(400);
    const pub = await app.inject({ method: "PUT", url: "/admin/api/settings", headers: auth(adminToken), payload: { settings: { ai: { creatureAggroMultiplier: 2, creatureAttackMultiplier: 1.5 }, economy: { gatherYieldMultiplier: 2 } }, note: "test tune" } });
    expect(pub.statusCode).toBe(200);
    const v1 = pub.json<{ version: number }>().version;
    expect(gameSettings().ai.creatureAggroMultiplier).toBe(2);
    const base = createCombatTarget("t", "boar", 0, 0, 1);
    expect(base.aggroRange).toBe(12);
    expect(base.attack).toBe(17); // round(11 * 1.5)
    const pub2 = await app.inject({ method: "PUT", url: "/admin/api/settings", headers: auth(adminToken), payload: { settings: { worldEvents: { enabled: false } } } });
    expect(pub2.statusCode).toBe(200);
    expect(gameSettings().ai.creatureAggroMultiplier).toBe(2);
    expect(gameSettings().worldEvents.enabled).toBe(false);
    const history = (await app.inject({ method: "GET", url: "/admin/api/settings/history", headers: auth(adminToken) })).json<{ versions: Array<{ version: number; createdBy: string }> }>();
    expect(history.versions[0].version).toBeGreaterThan(v1);
    expect(history.versions[0].createdBy).toBe(adminUsername);
    const rb = await app.inject({ method: "POST", url: "/admin/api/settings/rollback", headers: auth(adminToken), payload: { version: v1 } });
    expect(rb.statusCode).toBe(200);
    expect(gameSettings().worldEvents.enabled).toBe(true);
    expect(gameSettings().ai.creatureAggroMultiplier).toBe(2);
    expect((await app.inject({ method: "POST", url: "/admin/api/settings/rollback", headers: auth(adminToken), payload: { version: 999999 } })).statusCode).toBe(404);
    await app.inject({ method: "POST", url: "/admin/api/settings/rollback", headers: auth(adminToken), payload: { version: 0 } });
    expect(gameSettings().ai.creatureAggroMultiplier).toBe(1);
    expect(createCombatTarget("t", "boar", 0, 0, 1).aggroRange).toBe(6);
    const actions = (await db.query<{ action: string }>("SELECT action FROM admin_audit_log WHERE admin_user_id=$1", [adminId])).rows.map(r => r.action);
    expect(actions).toEqual(expect.arrayContaining(["settings.publish", "settings.rollback", "admin.login"]));
  });

  it("maintenance mode blocks normal players' gameplay writes but not admins", async () => {
    const player = await register(app);
    await app.inject({ method: "PUT", url: "/admin/api/settings", headers: auth(adminToken), payload: { settings: { maintenanceMode: true } } });
    try {
      const blocked = await app.inject({ method: "POST", url: "/shop/purchase", headers: auth(player.token), payload: { requestId: randomUUID(), itemId: "defence.cannon", quantity: 1 } });
      expect(blocked.statusCode).toBe(503);
      const login = await app.inject({ method: "POST", url: "/auth/login", payload: { identifier: adminUsername, password: PASSWORD } });
      const adminGameplay = login.json<{ accessToken: string }>().accessToken;
      const allowed = await app.inject({ method: "POST", url: "/shop/purchase", headers: auth(adminGameplay), payload: { requestId: randomUUID(), itemId: "defence.cannon", quantity: 1 } });
      expect(allowed.statusCode).toBe(200);
    } finally {
      await app.inject({ method: "PUT", url: "/admin/api/settings", headers: auth(adminToken), payload: { settings: { maintenanceMode: false } } });
    }
    expect(gameSettings().maintenanceMode).toBe(false);
  });
});

describe("player stats dashboard", () => {
  it("returns aggregates only, with a happiness block", async () => {
    const player = await register(app);
    await db.query("INSERT INTO player_sessions (user_id, started_at, ended_at) VALUES ($1, CURRENT_TIMESTAMP - interval '20 minutes', CURRENT_TIMESTAMP)", [player.id]);
    const r = await app.inject({ method: "GET", url: "/admin/api/stats", headers: auth(adminToken) });
    expect(r.statusCode).toBe(200);
    const s = r.json<{ activity: { dau: number; mau: number }; sessions: { medianMinutes: number | null }; happiness: { score: number | null }; retention: { d1: { cohort: number } } }>();
    expect(s.activity.dau).toBeGreaterThanOrEqual(1);
    expect(s.sessions.medianMinutes).not.toBeNull();
    expect(s.happiness).toHaveProperty("score");
    expect(r.body).not.toContain(player.email);
    expect(r.body).not.toContain(player.id);
  });

  it("serves the admin page with a strict CSP and no secrets", async () => {
    const page = await app.inject({ method: "GET", url: "/admin" });
    expect(page.statusCode).toBe(200);
    expect(page.headers["content-security-policy"]).toContain("script-src 'self'");
    expect(page.body).not.toContain(SETUP_TOKEN);
    expect((await app.inject({ method: "GET", url: "/admin/admin.js" })).statusCode).toBe(200);
  });
});
