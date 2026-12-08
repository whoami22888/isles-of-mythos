import { randomUUID } from "node:crypto";
import { afterAll, beforeAll, describe, expect, it } from "vitest";
import type { FastifyInstance } from "fastify";
import type { Pool } from "pg";
import { buildApp } from "../app.js";
import { createDbPool } from "../db.js";
import { PlayerStore } from "../player.js";
import { Warden } from "./warden.js";
import { LIMITS } from "./rules.js";

const PASSWORD = "Warden-Test-Passphrase-2026";
const unique = () => randomUUID().replace(/-/g, "").slice(0, 20);
const auth = (token: string) => ({ authorization: "Bearer " + token });

let db: Pool;
let app: FastifyInstance;
let adminId: string;
let adminToken: string;

async function register(a: FastifyInstance, database: Pool) {
  const u = unique();
  const r = await a.inject({ method: "POST", url: "/auth/register", payload: { username: "w_" + u, email: "w_" + u + "@example.test", password: PASSWORD } });
  expect(r.statusCode).toBe(201);
  const body = r.json<{ user: { id: string; username: string }; accessToken: string }>();
  await new PlayerStore(database).loadOrCreate(body.user.id);
  return { id: body.user.id, username: body.user.username, token: body.accessToken };
}

beforeAll(async () => {
  db = createDbPool();
  // The admin is an env-allowlisted account created for this run only.
  const boot = await buildApp({ db: createDbPool() });
  const admin = await register(boot, db);
  await boot.close();
  adminId = admin.id;
  app = await buildApp({ db, adminUserIds: new Set([adminId]) });
  const login = await app.inject({ method: "POST", url: "/auth/admin/login", payload: { identifier: admin.username, password: PASSWORD } });
  expect(login.statusCode).toBe(200);
  adminToken = login.json<{ accessToken: string }>().accessToken;
});

afterAll(async () => { await app.close(); await db.end(); });

describe("AI Warden", () => {
  it("quarantines a modded client on attestation and hides its board records", async () => {
    const p = await register(app, db);
    await db.query("INSERT INTO survival_voyage_records(user_id,voyage_id,week_start,best_seconds,stars) VALUES($1,'gull_rock','2026-12-07',50,3)", [p.id]);
    const ok = await app.inject({ method: "POST", url: "/warden/attest", headers: auth(p.token), payload: { buildId: "1.0.0", packageName: "com.whoami22888.islesofmythos", platform: "android" } });
    expect(ok.json()).toEqual({ verdict: "unverified" });
    const modded = await app.inject({ method: "POST", url: "/warden/attest", headers: auth(p.token), payload: { buildId: "1.0.0", packageName: "com.cheats.isles", platform: "android" } });
    expect(modded.json()).toEqual({ verdict: "mismatch" });
    const w = await db.query<{ status: string; score: number }>("SELECT status, score FROM warden_players WHERE user_id=$1", [p.id]);
    expect(w.rows[0].status).toBe("quarantined");
    expect((await db.query<{ hidden: boolean }>("SELECT hidden FROM survival_voyage_records WHERE user_id=$1", [p.id])).rows[0].hidden).toBe(true);
    const log = await db.query("SELECT actor, action FROM warden_actions WHERE user_id=$1", [p.id]);
    expect(log.rows).toContainEqual({ actor: "warden", action: "auto_quarantined" });
    // Same report again the same day is not double-counted.
    await app.inject({ method: "POST", url: "/warden/attest", headers: auth(p.token), payload: { buildId: "1.0.0", packageName: "com.cheats.isles", platform: "android" } });
    expect((await db.query<{ n: number }>("SELECT count(*)::int AS n FROM warden_signals WHERE user_id=$1", [p.id])).rows[0].n).toBe(1);
    // A colon-separated certificate fingerprint is stored as the 64-hex digest.
    const colon = Array.from({ length: 32 }, () => "AB").join(":");
    const cert = await app.inject({ method: "POST", url: "/warden/attest", headers: auth(p.token), payload: { buildId: "1.0.0", packageName: "com.whoami22888.islesofmythos", platform: "android", signingCertSha256: colon } });
    expect(cert.statusCode).toBe(200);
    const stored = await db.query<{ c: string }>("SELECT signing_cert_sha256 AS c FROM client_attestations WHERE user_id=$1 AND signing_cert_sha256 IS NOT NULL", [p.id]);
    expect(stored.rows[0].c).toBe("ab".repeat(32));
    // New records of a restricted player stay off the board too.
    const week = new Date(); week.setUTCDate(week.getUTCDate() - ((week.getUTCDay() + 6) % 7));
    await db.query("INSERT INTO survival_voyage_records(user_id,voyage_id,week_start,best_seconds,stars) VALUES($1,'gull_rock',$2,46,3) ON CONFLICT DO NOTHING", [p.id, week.toISOString().slice(0, 10)]);
    const board = await app.inject({ method: "GET", url: "/survival/voyage/board?voyageId=gull_rock", headers: auth(p.token) });
    expect(board.json<{ entries: { name: string }[] }>().entries.map((e) => e.name)).not.toContain(p.username);
    expect((await app.inject({ method: "POST", url: "/warden/attest", payload: { buildId: "1", packageName: "x", platform: "android" } })).statusCode).toBe(401);
  });

  it("scores gain rate, hoarding and speed evidence from a scan; admin rolls back with a log", async () => {
    const p = await register(app, db);
    const warden = new Warden(db, { packageName: "com.whoami22888.islesofmythos", certs: new Set(), buildHashes: new Map() });
    const t0 = new Date();
    await db.query("UPDATE player_profiles SET gold=1000, inventory='{\"resource.wood\": 12}'::jsonb WHERE user_id=$1", [p.id]);
    expect(await warden.scan(t0, { userIds: [p.id] })).toMatchObject({ players: 1, findings: 0 });
    const snap = (await db.query<{ id: string }>("SELECT id FROM warden_snapshots WHERE user_id=$1 ORDER BY taken_at", [p.id])).rows[0];
    // An hour later: half a million gold and a 60k wood stack (duplication), plus teleports.
    await db.query("UPDATE player_profiles SET gold=$2, xp=$4, inventory=$3::jsonb, updated_at=CURRENT_TIMESTAMP WHERE user_id=$1",
      [p.id, 501_000, JSON.stringify({ "resource.wood": LIMITS.itemQuantity + 10_000 }), LIMITS.xpPerHour + 5_000]);
    const t1 = new Date(t0.getTime() + 3_600_000);
    for (let i = 0; i < 3; i++) {
      await db.query("INSERT INTO anti_cheat_evidence(user_id,event_type,severity,suspicion,evidence,occurred_at) VALUES($1,'IMPOSSIBLE_MOVEMENT','HIGH',10,'{}'::jsonb,$2)", [p.id, new Date(t0.getTime() + (i + 1) * 60_000)]);
    }
    const result = await warden.scan(t1, { userIds: [p.id] });
    expect(result.findings).toBe(4);
    const rules = (await db.query<{ rule: string }>("SELECT rule FROM warden_signals WHERE user_id=$1 ORDER BY rule", [p.id])).rows.map((r) => r.rule);
    // XP cannot be traded (hard cap); the gold jump is a review flag only.
    expect(rules).toEqual(["GAIN_RATE_CAP", "GAIN_RATE_OUTLIER", "HOARD_CAP", "SPEED_TELEPORT"]);
    const cases = await app.inject({ method: "GET", url: "/admin/api/warden/cases", headers: auth(adminToken) });
    const mine = cases.json<{ cases: { userId: string; status: string; score: number }[] }>().cases.find((c) => c.userId === p.id);
    expect(mine).toMatchObject({ status: "quarantined" });
    expect(mine!.score).toBeGreaterThanOrEqual(85);
    // Re-scanning the same hour adds nothing new (deduplicated evidence).
    expect((await warden.scan(new Date(t1.getTime() + 60_000), { userIds: [p.id] })).findings).toBe(0);
    const detail = await app.inject({ method: "GET", url: `/admin/api/warden/cases/${p.id}`, headers: auth(adminToken) });
    expect(detail.json<{ signals: unknown[]; snapshots: unknown[] }>().signals).toHaveLength(4);
    const rb = await app.inject({ method: "POST", url: `/admin/api/warden/cases/${p.id}/rollback`, headers: auth(adminToken), payload: { snapshotId: Number(snap.id), reason: "wood duplication exploit" } });
    expect(rb.statusCode).toBe(200);
    const prof = (await db.query<{ gold: string; inventory: Record<string, number> }>("SELECT gold, inventory FROM player_profiles WHERE user_id=$1", [p.id])).rows[0];
    expect(String(prof.gold)).toBe("1000");
    expect(prof.inventory).toEqual({ "resource.wood": 12 });
    const action = (await db.query<{ actor: string; details: { before: { gold: string } } }>("SELECT actor, details FROM warden_actions WHERE user_id=$1 AND action='rollback'", [p.id])).rows[0];
    expect(action.actor).toBe(adminId);
    expect(action.details.before.gold).toBe("501000");
    expect((await db.query("SELECT 1 FROM economy_transactions WHERE user_id=$1 AND operation='warden.rollback'", [p.id])).rowCount).toBe(1);
    expect((await app.inject({ method: "POST", url: `/admin/api/warden/cases/${p.id}/rollback`, headers: auth(adminToken), payload: { snapshotId: 2_000_000_000, reason: "unknown snapshot" } })).statusCode).toBe(404);
  });

  it("admin ban blocks gameplay writes and the socket; clear restores; players cannot use the console", async () => {
    const p = await register(app, db);
    const write = () => app.inject({ method: "POST", url: "/survival/chapter/step", headers: auth(p.token), payload: { stepId: "wreck" } });
    expect((await app.inject({ method: "GET", url: "/admin/api/warden/cases", headers: auth(p.token) })).statusCode).toBe(403);
    expect((await app.inject({ method: "POST", url: `/admin/api/warden/cases/${p.id}/action`, headers: auth(p.token), payload: { action: "clear", reason: "self clear" } })).statusCode).toBe(403);
    const ban = await app.inject({ method: "POST", url: `/admin/api/warden/cases/${p.id}/action`, headers: auth(adminToken), payload: { action: "ban", reason: "speed hack confirmed", banHours: 24 } });
    expect(ban.json()).toMatchObject({ status: "banned" });
    const blocked = await write();
    expect(blocked.statusCode).toBe(403);
    expect(blocked.json()).toMatchObject({ error: "ACCOUNT_SUSPENDED" });
    // Reads still work so the client can show the suspension.
    expect((await app.inject({ method: "GET", url: "/survival/progress", headers: auth(p.token) })).statusCode).toBe(200);
    const clear = await app.inject({ method: "POST", url: `/admin/api/warden/cases/${p.id}/action`, headers: auth(adminToken), payload: { action: "clear", reason: "appeal accepted" } });
    expect(clear.json()).toMatchObject({ status: "clear" });
    expect((await write()).statusCode).toBe(200);
    const actions = await app.inject({ method: "GET", url: "/admin/api/warden/actions?limit=50", headers: auth(adminToken) });
    const mine = actions.json<{ actions: { user_id: string; action: string }[] }>().actions.filter((a) => a.user_id === p.id).map((a) => a.action);
    expect(mine).toEqual(["clear", "ban"]);
    // A timed ban lapses to quarantine rather than a silent full clear.
    const warden = new Warden(db, { packageName: "x", certs: new Set(), buildHashes: new Map() });
    await warden.act(p.id, adminId, "ban", "temp ban", 1);
    // A warning on a timed ban keeps its deadline (it does not become permanent).
    const warned = await warden.act(p.id, adminId, "warn", "second notice");
    expect(warned.status).toBe("banned");
    expect(warned.banUntil).not.toBeNull();
    expect(await warden.statusOf(p.id, Date.now() + 2 * 3_600_000)).toBe("quarantined");
  });

  it("scripted voyage runs count once per new run, not every scan, and respect an admin clear", async () => {
    const p = await register(app, db);
    const warden = new Warden(db, { packageName: "x", certs: new Set(), buildHashes: new Map() });
    const t0 = new Date();
    for (let i = 0; i < 4; i++) {
      await db.query("INSERT INTO survival_voyage_runs(user_id,voyage_id,seconds,stars,created_at) VALUES($1,'gull_rock',50,3,$2)", [p.id, new Date(t0.getTime() - (10 - i) * 60_000)]);
    }
    const count = async () => (await db.query<{ n: number }>("SELECT count(*)::int AS n FROM warden_signals WHERE user_id=$1 AND rule='VOYAGE_SCRIPTED'", [p.id])).rows[0].n;
    await warden.scan(t0, { userIds: [p.id] });
    await warden.scan(new Date(t0.getTime() + 2 * 3_600_000), { userIds: [p.id] });
    await warden.scan(new Date(t0.getTime() + 5 * 3_600_000), { userIds: [p.id] });
    expect(await count()).toBe(1);
    await warden.act(p.id, adminId, "clear", "reviewed: fast but legit", undefined, new Date(t0.getTime() + 6 * 3_600_000));
    await warden.scan(new Date(t0.getTime() + 7 * 3_600_000), { userIds: [p.id] });
    expect(await count()).toBe(1);
  });
});
