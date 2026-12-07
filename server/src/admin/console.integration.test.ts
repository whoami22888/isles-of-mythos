import { randomUUID } from "node:crypto";
import argon2 from "argon2";
import { afterAll, beforeAll, describe, expect, it } from "vitest";
import type { FastifyInstance } from "fastify";
import type { Pool } from "pg";
import { buildApp } from "../app.js";
import { createDbPool } from "../db.js";
import { PlayerStore } from "../player.js";
import { Storefront } from "../storefront/store.js";
import { DEFAULT_GAME_SETTINGS, applyGameSettings, resetGameSettingsForTests } from "./game-settings.js";

// Test-only values generated per run; never real credentials.
const PLAYER_PASSWORD = "Player-Pass-" + randomUUID();
const ADMIN_PASSWORD = "Admin-Separate-" + randomUUID();
const unique = () => randomUUID().replace(/-/g, "").slice(0, 20);
const auth = (token: string) => ({ authorization: "Bearer " + token });

let db: Pool;
let app: FastifyInstance;
let admin: { id: string; username: string };
let adminLogin: string;
let adminToken: string;

async function register(a: FastifyInstance) {
  const u = unique();
  const r = await a.inject({ method: "POST", url: "/auth/register", payload: { username: "c_" + u, email: "c_" + u + "@example.test", password: PLAYER_PASSWORD } });
  expect(r.statusCode).toBe(201);
  const body = r.json<{ user: { id: string; username: string }; accessToken: string }>();
  await new PlayerStore(db).loadOrCreate(body.user.id);
  return { id: body.user.id, username: body.user.username, token: body.accessToken };
}

beforeAll(async () => {
  db = createDbPool();
  const boot = await buildApp({ db: createDbPool() });
  admin = await register(boot);
  await boot.close();
  adminLogin = "warden_" + unique().slice(0, 8);
  const passwordHash = await argon2.hash(ADMIN_PASSWORD, { type: argon2.argon2id });
  app = await buildApp({ db, adminUserIds: new Set([admin.id]), adminCredential: { login: adminLogin, passwordHash, userId: admin.id } });
  const r = await app.inject({ method: "POST", url: "/auth/admin/login", payload: { identifier: adminLogin, password: ADMIN_PASSWORD } });
  expect(r.statusCode).toBe(200);
  adminToken = r.json<{ accessToken: string }>().accessToken;
});

afterAll(async () => { resetGameSettingsForTests(); await app.close(); await db.end(); });

describe("separate admin login with remembered devices", () => {
  it("refuses the admin account's player password and wrong admin passwords", async () => {
    expect((await app.inject({ method: "POST", url: "/auth/admin/login", payload: { identifier: admin.username, password: PLAYER_PASSWORD } })).statusCode).toBe(401);
    expect((await app.inject({ method: "POST", url: "/auth/admin/login", payload: { identifier: adminLogin, password: PLAYER_PASSWORD } })).statusCode).toBe(401);
    // The same account still plays normally with its player password.
    expect((await app.inject({ method: "POST", url: "/auth/login", payload: { identifier: admin.username, password: PLAYER_PASSWORD } })).statusCode).toBe(200);
  });

  it("remembers a device with a rotating token, opens a player session, and can be revoked", async () => {
    const r = await app.inject({ method: "POST", url: "/auth/admin/login", payload: { identifier: adminLogin, password: ADMIN_PASSWORD, rememberDevice: true, deviceLabel: "Shane S23", withPlayerSession: true } });
    expect(r.statusCode).toBe(200);
    const body = r.json<{ deviceToken: string; deviceDays: number; player: { accessToken: string; refreshToken: string } }>();
    expect(body.deviceToken).toMatch(/^[A-Za-z0-9_-]{43}$/);
    expect(body.deviceDays).toBe(30);
    expect((await app.inject({ method: "GET", url: "/survival/progress", headers: auth(body.player.accessToken) })).statusCode).toBe(200);
    // Only the hash is stored.
    const stored = await db.query<{ token_hash: string }>("SELECT token_hash FROM admin_devices WHERE admin_user_id=$1", [admin.id]);
    expect(stored.rows.some((d) => d.token_hash.includes(body.deviceToken))).toBe(false);
    const auto = await app.inject({ method: "POST", url: "/auth/admin/device-login", payload: { deviceToken: body.deviceToken, withPlayerSession: true } });
    expect(auto.statusCode).toBe(200);
    const next = auto.json<{ accessToken: string; deviceToken: string; role: string }>();
    expect(next.role).toBe("admin");
    expect(next.deviceToken).not.toBe(body.deviceToken);
    expect((await app.inject({ method: "POST", url: "/auth/admin/device-login", payload: { deviceToken: body.deviceToken } })).statusCode).toBe(401);
    const devices = await app.inject({ method: "GET", url: "/admin/api/devices", headers: auth(next.accessToken) });
    const mine = devices.json<{ devices: { id: string; label: string; revoked: boolean }[] }>().devices.find((d) => d.label === "Shane S23");
    expect(mine?.revoked).toBe(false);
    expect((await app.inject({ method: "POST", url: `/admin/api/devices/${mine!.id}/revoke`, headers: auth(adminToken) })).statusCode).toBe(200);
    expect((await app.inject({ method: "POST", url: "/auth/admin/device-login", payload: { deviceToken: next.deviceToken } })).statusCode).toBe(401);
  });
});

describe("admin console", () => {
  it("looks up and edits a player with an audit trail; players cannot use it", async () => {
    const p = await register(app);
    expect((await app.inject({ method: "GET", url: "/admin/api/players?q=x", headers: auth(p.token) })).statusCode).toBe(403);
    const found = await app.inject({ method: "GET", url: `/admin/api/players?q=${p.username}`, headers: auth(adminToken) });
    expect(found.json<{ players: { id: string }[] }>().players.map((x) => x.id)).toContain(p.id);
    const edit = await app.inject({ method: "POST", url: `/admin/api/players/${p.id}/edit`, headers: auth(adminToken), payload: {
      edit: { gold: 500, pearls: 20, items: { "resource.wood": 5 }, cosmetic: "sail.gullrock_gold", level: 7, passXp: 120 }, reason: "support compensation" } });
    expect(edit.statusCode).toBe(200);
    const detail = (await app.inject({ method: "GET", url: `/admin/api/players/${p.id}`, headers: auth(adminToken) })).json<{ profile: { gold: string; pearls: string; level: number; inventory: Record<string, number> }; cosmetics: string[]; pass: { xp: number } }>();
    expect(Number(detail.profile.pearls)).toBeGreaterThanOrEqual(20);
    expect(detail.profile.level).toBe(7);
    expect(detail.profile.inventory["resource.wood"]).toBeGreaterThanOrEqual(5);
    expect(detail.cosmetics).toContain("sail.gullrock_gold");
    expect(detail.pass.xp).toBe(120);
    expect((await app.inject({ method: "POST", url: `/admin/api/players/${p.id}/edit`, headers: auth(adminToken), payload: { edit: { pearls: -99_999 }, reason: "too much" } })).json()).toEqual({ error: "INSUFFICIENT_PEARLS" });
    expect((await app.inject({ method: "POST", url: `/admin/api/players/${p.id}/edit`, headers: auth(adminToken), payload: { edit: { cosmetic: "hat.nope" }, reason: "bad" } })).statusCode).toBe(400);
    const audit = await db.query("SELECT 1 FROM admin_audit_log WHERE admin_user_id=$1 AND action='player.edit'", [admin.id]);
    expect(audit.rowCount).toBeGreaterThanOrEqual(1);
  });

  it("skips a player's story forward and back", async () => {
    const p = await register(app);
    const skip = (stepId: string | null) => app.inject({ method: "POST", url: `/admin/api/players/${p.id}/story`, headers: auth(adminToken), payload: { stepId } });
    expect((await skip("bogus")).statusCode).toBe(400);
    await app.inject({ method: "POST", url: "/story/choice", headers: auth(p.token), payload: { choiceId: "wreck_crystal", value: "keep" } });
    expect((await skip("privateer")).json()).toMatchObject({ next: "bottle" });
    const progress = (await app.inject({ method: "GET", url: "/survival/progress", headers: auth(p.token) })).json<{ steps: string[]; camp: { structureId: string }[] }>();
    expect(progress.steps).toEqual(expect.arrayContaining(["wreck", "crystal", "campfire", "lean_to", "deliver", "privateer"]));
    expect(progress.camp.map((c) => c.structureId)).toEqual(expect.arrayContaining(["campfire", "lean_to"]));
    // The player can carry on from there under the normal rules.
    expect((await app.inject({ method: "POST", url: "/survival/chapter/step", headers: auth(p.token), payload: { stepId: "bottle" } })).statusCode).toBe(200);
    expect((await skip("feed")).json()).toMatchObject({ next: "crystal" });
    const back = (await app.inject({ method: "GET", url: "/survival/progress", headers: auth(p.token) })).json<{ steps: string[]; choice: string | null }>();
    expect(back.steps.sort()).toEqual(["feed", "wreck"]);
    expect(back.choice ?? null).toBeNull();
    expect((await skip(null)).json()).toMatchObject({ next: "wreck" });
  });

  it("mails a gift once and broadcasts to everyone", async () => {
    const p = await register(app);
    const q = await register(app);
    const gift = await app.inject({ method: "POST", url: "/admin/api/mail", headers: auth(adminToken), payload: { to: p.id, subject: "Sorry for the storm", body: "Server outage compensation.", attachments: { gold: 100, items: { "resource.wood": 3 }, cosmetic: "sail.wake_tattered" } } });
    expect(gift.statusCode).toBe(200);
    const mailId = gift.json<{ mailId: number }>().mailId;
    const cast = await app.inject({ method: "POST", url: "/admin/api/mail", headers: auth(adminToken), payload: { subject: "Gull Rock week", body: "Double pass XP this weekend!", expiresDays: 7 } });
    const castId = cast.json<{ mailId: number }>().mailId;
    const inbox = (await app.inject({ method: "GET", url: "/mail", headers: auth(p.token) })).json<{ mail: { id: number; claimed: boolean }[] }>().mail.map((m) => m.id);
    expect(inbox).toEqual(expect.arrayContaining([mailId, castId]));
    const other = (await app.inject({ method: "GET", url: "/mail", headers: auth(q.token) })).json<{ mail: { id: number }[] }>().mail.map((m) => m.id);
    expect(other).toContain(castId);
    expect(other).not.toContain(mailId);
    const gold = async () => BigInt((await db.query<{ gold: string }>("SELECT gold FROM player_profiles WHERE user_id=$1", [p.id])).rows[0].gold);
    const before = await gold();
    expect((await app.inject({ method: "POST", url: `/mail/${mailId}/claim`, headers: auth(p.token) })).statusCode).toBe(200);
    expect(await gold() - before).toBe(100n);
    expect((await app.inject({ method: "POST", url: `/mail/${mailId}/claim`, headers: auth(p.token) })).json()).toEqual({ error: "ALREADY_CLAIMED" });
    expect((await app.inject({ method: "POST", url: `/mail/${mailId}/claim`, headers: auth(q.token) })).statusCode).toBe(404);
    expect((await app.inject({ method: "POST", url: "/admin/api/mail", headers: auth(adminToken), payload: { subject: "x", body: "y", attachments: { cosmetic: "hat.fake" } } })).statusCode).toBe(400);
  });

  it("store and pass controls change live behaviour; economy dashboard reports totals", async () => {
    const p = await register(app);
    try {
      applyGameSettings({ ...structuredClone(DEFAULT_GAME_SETTINGS), store: { passXpMultiplier: 2, adRewardsEnabled: false, featuredOffersEnabled: false } }, 0);
      const catalog = (await app.inject({ method: "GET", url: "/store/catalog" })).json<{ products: { productId: string }[] }>().products.map((x) => x.productId);
      expect(catalog).not.toContain("iom_starter_pack");
      expect(catalog).toEqual(expect.arrayContaining(["iom_pearls_120", "iom_pass_s1_premium"]));
      expect((await app.inject({ method: "POST", url: "/ads/reward", headers: auth(p.token), payload: { placement: "boost.pass_xp", requestId: "req_" + unique() } })).json()).toEqual({ error: "AD_REWARDS_PAUSED" });
      const xp = await new Storefront(db).addPassXp(p.id, "test:" + unique(), 30);
      expect(xp.added).toBe(60);
    } finally { resetGameSettingsForTests(); }
    expect((await app.inject({ method: "GET", url: "/store/catalog" })).json<{ products: { productId: string }[] }>().products.map((x) => x.productId)).toContain("iom_starter_pack");
    const eco = (await app.inject({ method: "GET", url: "/admin/api/economy", headers: auth(adminToken) })).json<{ totals: { players: string }; topHolders: unknown[] }>();
    expect(Number(eco.totals.players)).toBeGreaterThan(0);
    expect(eco.topHolders.length).toBeGreaterThan(0);
  });
});
