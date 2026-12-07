import { randomUUID } from "node:crypto";
import { describe, expect, it } from "vitest";
import { buildApp } from "../app.js";
import { createDbPool } from "../db.js";
import { PlayerStore } from "../player.js";
import { Storefront } from "../storefront/store.js";
import { LOGIN_REWARDS, LogPushSender, Retention, plannedReminders } from "./retention.js";

async function setup() {
  const db = createDbPool();
  const app = await buildApp({ db });
  const unique = randomUUID().replace(/-/g, "").slice(0, 20);
  const res = await app.inject({ method: "POST", url: "/auth/register", payload: { username: `ret_${unique}`, email: `ret_${unique}@example.com`, password: "Correct-Horse-Battery-9" } });
  expect(res.statusCode).toBe(201);
  const body = JSON.parse(res.body) as { user: { id: string }; accessToken: string };
  const userId = body.user.id;
  await new PlayerStore(db).loadOrCreate(userId);
  const headers = { authorization: `Bearer ${body.accessToken}` };
  const call = async (method: "GET" | "POST", url: string, payload?: object) => {
    const r = await app.inject({ method, url, headers, ...(payload ? { payload } : {}) });
    return { status: r.statusCode, body: JSON.parse(r.body || "{}") as Record<string, unknown> };
  };
  const retention = new Retention(db, new Storefront(db));
  const close = async () => { await app.close(); await db.end(); };
  return { db, app, userId, headers, call, retention, close };
}

const day = (d: number) => new Date(Date.UTC(2026, 11, d, 9));

describe("7-day login calendar", () => {
  it("accepts the client's body-less POST shape ({} sent as JSON) and reports daysClaimed", async () => {
    const t = await setup();
    try {
      const json = { ...t.headers, "content-type": "application/json" };
      const empty = await t.app.inject({ method: "POST", url: "/login-calendar/claim", headers: json, payload: "" });
      expect(empty.statusCode).toBe(400);
      const ok = await t.app.inject({ method: "POST", url: "/login-calendar/claim", headers: json, payload: "{}" });
      expect(ok.statusCode).toBe(200);
      expect((await t.call("GET", "/login-calendar")).body).toMatchObject({ claimedToday: true, daysClaimed: 1 });
    } finally { await t.close(); }
  });

  it("claims once per UTC day, never resets on a missed day, and cycles after day 7", async () => {
    const t = await setup();
    try {
      expect(await t.retention.calendar(t.userId, day(1))).toMatchObject({ day: 1, claimedToday: false, cycle: 1 });
      expect((await t.retention.claimLogin(t.userId, day(1))).day).toBe(1);
      await expect(t.retention.claimLogin(t.userId, day(1))).rejects.toThrow("ALREADY_CLAIMED_TODAY");
      expect(await t.retention.calendar(t.userId, day(1))).toMatchObject({ day: 1, claimedToday: true });
      // Skip two days: progress continues at day 2.
      expect((await t.retention.claimLogin(t.userId, day(4))).day).toBe(2);
      for (let d = 5; d <= 9; d += 1) await t.retention.claimLogin(t.userId, day(d));
      const seventh = await t.db.query<{ item_id: string }>("SELECT item_id FROM player_cosmetics WHERE user_id=$1", [t.userId]);
      expect(seventh.rows.map((r) => r.item_id)).toContain("sail.tidewatch");
      expect(await t.retention.calendar(t.userId, day(10))).toMatchObject({ day: 1, claimedToday: false, cycle: 2 });
      const pearls = (await t.db.query<{ pearls: string }>("SELECT pearls FROM player_profiles WHERE user_id=$1", [t.userId])).rows[0].pearls;
      expect(pearls).toBe(String(LOGIN_REWARDS.reduce((n, r) => n + (r.pearls ?? 0), 0)));
      // Each login day also gives Isles Pass XP; day 2's boost raises day 3+ XP while active.
      const pass = await new Storefront(t.db).pass(t.userId);
      expect(pass.xp).toBeGreaterThanOrEqual(7 * 20);
    } finally { await t.close(); }
  });

  it("serves the calendar and claim over HTTP", async () => {
    const t = await setup();
    try {
      expect((await t.call("GET", "/login-calendar")).body).toMatchObject({ day: 1, claimedToday: false });
      expect((await t.call("POST", "/login-calendar/claim")).body).toMatchObject({ day: 1, reward: { gold: 100 }, passXp: 20 });
      expect((await t.call("POST", "/login-calendar/claim"))).toMatchObject({ status: 409, body: { error: "ALREADY_CLAIMED_TODAY" } });
      expect((await t.app.inject({ method: "GET", url: "/login-calendar" })).statusCode).toBe(401);
    } finally { await t.close(); }
  });
});

describe("story choices and push stub", () => {
  it("records the wreck crystal choice once", async () => {
    const t = await setup();
    try {
      expect((await t.call("POST", "/story/choice", { choiceId: "wreck_crystal", value: "maybe" })).status).toBe(400);
      expect((await t.call("POST", "/story/choice", { choiceId: "wreck_crystal", value: "shatter" })).body).toMatchObject({ replayed: false });
      expect((await t.call("POST", "/story/choice", { choiceId: "wreck_crystal", value: "shatter" })).body).toMatchObject({ replayed: true });
      expect((await t.call("POST", "/story/choice", { choiceId: "wreck_crystal", value: "keep" }))).toMatchObject({ status: 409, body: { error: "CHOICE_ALREADY_MADE" } });
      expect((await t.call("GET", "/story/choices")).body).toEqual({ choices: { wreck_crystal: "shatter" } });
    } finally { await t.close(); }
  });

  it("stores push tokens and plans reminders without sending", async () => {
    const t = await setup();
    try {
      expect((await t.call("POST", "/push/register", { platform: "android", token: "fcm-token-0123456789" })).status).toBe(200);
      expect((await t.call("POST", "/push/register", { platform: "android", token: "fcm-token-replaced-0001" })).status).toBe(200);
      const rows = await t.db.query("SELECT token FROM push_tokens WHERE user_id=$1", [t.userId]);
      expect(rows.rows).toEqual([{ token: "fcm-token-replaced-0001" }]);
      expect(plannedReminders({ claimedToday: false, boostsExpiringSoon: ["haul_double"] }).map((r) => r.id)).toEqual(["login", "boost.haul_double"]);
      const sender = new LogPushSender();
      await sender.send(t.userId, "t", "b");
      expect(sender.sent).toHaveLength(1);
    } finally { await t.close(); }
  });

  it("daily quest claims add Isles Pass XP once", async () => {
    const t = await setup();
    try {
      for (let i = 0; i < 2; i += 1) {
        await t.db.query("INSERT INTO resource_gather_requests(user_id,request_id,fingerprint,node_id,item_id,quantity,respawns_at) VALUES($1,$2,'seed','seed-node','resource.wood',10,CURRENT_TIMESTAMP)", [t.userId, randomUUID()]);
      }
      expect((await t.call("POST", "/daily-objectives/claim", { objectiveId: "gather.wood" })).status).toBe(200);
      expect((await t.call("POST", "/daily-objectives/claim", { objectiveId: "gather.wood" })).status).toBe(200);
      expect((await t.call("GET", "/pass")).body.xp).toBe(40);
    } finally { await t.close(); }
  });
});
