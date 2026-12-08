import { randomUUID } from "node:crypto";
import { describe, expect, it } from "vitest";
import { buildApp } from "../app.js";
import { createDbPool } from "../db.js";
import { PlayerStore } from "../player.js";
import { Storefront } from "../storefront/store.js";
import { CAMP_RECIPES, FIBRE, HAUL, LIVE_VICTORY_REWARD_ENABLED, MIN_BATTLE_SECONDS, STONE, Survival, VOYAGES, WOOD, buildCost, voyageStars, weekStart } from "./survival.js";

interface RouteBody {
  error?: string;
  steps?: string[];
  companion?: { bonded: boolean };
  raftCost?: Record<string, number>;
  camp?: { structureId: string }[];
  cost?: Record<string, number>;
  choice?: string | null;
  [key: string]: unknown;
}

async function setup() {
  const db = createDbPool();
  const app = await buildApp({ db });
  const unique = randomUUID().replace(/-/g, "").slice(0, 20);
  const res = await app.inject({ method: "POST", url: "/auth/register", payload: { username: `srv_${unique}`, email: `srv_${unique}@example.com`, password: "Correct-Horse-Battery-9" } });
  expect(res.statusCode).toBe(201);
  const body = JSON.parse(res.body) as { user: { id: string }; accessToken: string };
  const userId = body.user.id;
  await new PlayerStore(db).loadOrCreate(userId);
  const headers = { authorization: `Bearer ${body.accessToken}` };
  const call = async (method: "GET" | "POST", url: string, payload?: object) => {
    const r = await app.inject({ method, url, headers, ...(payload ? { payload } : {}) });
    return { status: r.statusCode, body: JSON.parse(r.body || "{}") as RouteBody };
  };
  const give = async (items: Record<string, number>) => {
    await db.query("UPDATE player_profiles SET inventory = inventory || $2::jsonb WHERE user_id=$1", [userId, JSON.stringify(items)]);
  };
  const inventory = async () => (await db.query<{ inventory: Record<string, number> }>("SELECT inventory FROM player_profiles WHERE user_id=$1", [userId])).rows[0].inventory;
  const survival = new Survival(db, new Storefront(db));
  const close = async () => { await app.close(); await db.end(); };
  return { db, app, userId, call, give, inventory, survival, close };
}

describe("live survival progress", () => {
  it("enforces chapter order and records the crystal only after the choice", async () => {
    const t = await setup();
    try {
      expect((await t.call("POST", "/survival/chapter/step", { stepId: "feed" }))).toMatchObject({ status: 409, body: { error: "STEP_OUT_OF_ORDER" } });
      expect((await t.call("POST", "/survival/chapter/step", { stepId: "campfire" }))).toMatchObject({ status: 400, body: { error: "UNKNOWN_STEP" } });
      expect((await t.call("POST", "/survival/chapter/step", { stepId: "wreck" })).body).toMatchObject({ replayed: false, passXp: 30 });
      expect((await t.call("POST", "/survival/chapter/step", { stepId: "wreck" })).body).toMatchObject({ replayed: true, passXp: 0 });
      expect((await t.call("POST", "/survival/chapter/step", { stepId: "feed" })).status).toBe(200);
      expect((await t.call("POST", "/survival/chapter/step", { stepId: "crystal" }))).toMatchObject({ status: 409, body: { error: "CHOICE_REQUIRED" } });
      expect((await t.call("POST", "/story/choice", { choiceId: "wreck_crystal", value: "keep" })).status).toBe(200);
      expect((await t.call("POST", "/survival/chapter/step", { stepId: "crystal" })).status).toBe(200);
      const progress = (await t.call("GET", "/survival/progress")).body;
      expect(progress.steps).toEqual(["wreck", "feed", "crystal"]);
      expect(progress.companion?.bonded).toBe(true);
      expect(progress.raftCost).toEqual({ [WOOD]: 10, [FIBRE]: 4 });
    } finally { await t.close(); }
  });

  it("builds the camp from the server inventory, once", async () => {
    const t = await setup();
    try {
      expect((await t.call("POST", "/survival/camp/build", { structureId: "campfire", x: -0.4, z: 2.6 }))).toMatchObject({ status: 409, body: { error: "INSUFFICIENT_INVENTORY" } });
      await t.give({ [WOOD]: 10, [STONE]: 2, [FIBRE]: 2 });
      const fire = await t.call("POST", "/survival/camp/build", { structureId: "campfire", x: -0.4, z: 2.6, yaw: 0 });
      expect(fire.body).toMatchObject({ structureId: "campfire", passXp: 30 });
      expect((await t.call("POST", "/survival/camp/build", { structureId: "campfire", x: 0, z: 0 }))).toMatchObject({ status: 409, body: { error: "ALREADY_BUILT" } });
      expect((await t.call("POST", "/survival/camp/build", { structureId: "lean_to", x: -1.4, z: 4.4, yaw: 0.3 })).status).toBe(200);
      const inv = await t.inventory();
      expect(inv[WOOD]).toBe(10 - CAMP_RECIPES.campfire[WOOD] - CAMP_RECIPES.lean_to[WOOD]);
      expect(inv[STONE]).toBe(0);
      expect(inv[FIBRE]).toBe(0);
      const progress = (await t.call("GET", "/survival/progress")).body;
      expect(progress.camp?.map((c: { structureId: string }) => c.structureId)).toEqual(["campfire", "lean_to"]);
      expect(progress.steps).toEqual(expect.arrayContaining(["campfire", "lean_to"]));
      // Camp builds count toward the daily "Build or craft" objective.
      const daily = (await t.call("GET", "/daily-objectives")).body as { objectives?: { objectiveId: string; progress: number }[] };
      expect(daily.objectives?.find((o) => o.objectiveId === "craft.any")?.progress).toBe(2);
      expect((await t.call("POST", "/survival/camp/build", { structureId: "palace", x: 0, z: 0 })).status).toBe(400);
      for (const inherited of ["constructor", "__proto__", "toString"]) {
        await expect(t.survival.build(t.userId, inherited, 0, 0, 0)).rejects.toThrow("UNKNOWN_STRUCTURE");
        await expect(t.survival.completeStep(t.userId, inherited)).rejects.toThrow("UNKNOWN_STEP");
      }
    } finally { await t.close(); }
  });

  it("times the companion's hauls on the server and doubles them with the boost", async () => {
    const t = await setup();
    try {
      const t0 = new Date(Date.UTC(2026, 11, 7, 10));
      await expect(t.survival.haul(t.userId, t0)).rejects.toThrow("NOT_BONDED");
      await t.survival.completeStep(t.userId, "wreck", t0);
      await t.survival.completeStep(t.userId, "feed", t0);
      expect(await t.survival.haul(t.userId, t0)).toMatchObject({ itemId: WOOD, quantity: HAUL.quantity, boosted: false });
      await expect(t.survival.haul(t.userId, new Date(t0.getTime() + 5_000))).rejects.toThrow("HAUL_COOLDOWN");
      await t.db.query("INSERT INTO player_boosts(user_id,boost_id,expires_at) VALUES($1,'haul_double',$2)", [t.userId, new Date(t0.getTime() + 3_600_000)]);
      const boosted = await t.survival.haul(t.userId, new Date(t0.getTime() + HAUL.cooldownSeconds * 1000));
      expect(boosted).toMatchObject({ quantity: HAUL.quantity * 2, boosted: true });
      expect((await t.inventory())[WOOD]).toBe(HAUL.quantity * 3);
    } finally { await t.close(); }
  });

  it("runs Chapter 2-3: raft priced by the choice; the client-run battle pays no live currency and is not too fast", async () => {
    const t = await setup();
    try {
      const at = (s: number) => new Date(Date.UTC(2026, 11, 7, 11) + s * 1000);
      await t.give({ [WOOD]: 20, [STONE]: 2, [FIBRE]: 6 });
      for (const step of ["wreck", "feed"]) await t.survival.completeStep(t.userId, step, at(0));
      await t.call("POST", "/story/choice", { choiceId: "wreck_crystal", value: "shatter" });
      await t.survival.completeStep(t.userId, "crystal", at(0));
      await expect(t.survival.completeStep(t.userId, "smoke", at(1))).rejects.toThrow("STEP_OUT_OF_ORDER");
      await t.survival.build(t.userId, "campfire", 0, 0, 0, at(2));
      await t.survival.build(t.userId, "lean_to", 1, 1, 0, at(3));
      await t.survival.completeStep(t.userId, "smoke", at(4));
      await expect(t.survival.deliverRaft(t.userId, at(5))).rejects.toThrow("STEP_OUT_OF_ORDER");
      await t.survival.completeStep(t.userId, "talk", at(6));
      const raft = await t.call("POST", "/survival/raft/deliver");
      expect(raft.body.cost).toEqual({ [WOOD]: 6, [FIBRE]: 4 });
      expect((await t.inventory())[WOOD]).toBe(20 - 3 - 6 - 6);
      expect((await t.call("POST", "/survival/raft/deliver"))).toMatchObject({ status: 409, body: { error: "ALREADY_DELIVERED" } });
      await t.survival.completeStep(t.userId, "launch", at(10));
      await t.survival.completeStep(t.userId, "reef", at(20));
      await expect(t.survival.completeStep(t.userId, "privateer", at(20 + MIN_BATTLE_SECONDS - 5))).rejects.toThrow("BATTLE_TOO_SHORT");
      const goldBefore = BigInt((await t.db.query<{ gold: string }>("SELECT gold FROM player_profiles WHERE user_id=$1", [t.userId])).rows[0].gold);
      const win = await t.survival.completeStep(t.userId, "privateer", at(20 + MIN_BATTLE_SECONDS + 40));
      // No server-validated battle yet: only the step's own XP, no currency.
      expect(LIVE_VICTORY_REWARD_ENABLED).toBe(false);
      expect(win).toMatchObject({ replayed: false, passXp: 30 });
      expect(win.reward).toBeUndefined();
      const again = await t.survival.completeStep(t.userId, "privateer", at(200));
      expect(again).toMatchObject({ replayed: true, passXp: 0 });
      const goldAfter = BigInt((await t.db.query<{ gold: string }>("SELECT gold FROM player_profiles WHERE user_id=$1", [t.userId])).rows[0].gold);
      expect(goldAfter - goldBefore).toBe(0n);
      const progress = (await t.call("GET", "/survival/progress")).body;
      expect(progress.choice).toBe("shatter");
      expect((await t.app.inject({ method: "GET", url: "/survival/progress" })).statusCode).toBe(401);
    } finally { await t.close(); }
  });

  it("runs Chapter 4: the rescue choice gates the step, prices the outpost and times the rescue", async () => {
    const t = await setup();
    try {
      const at = (s: number) => new Date(Date.UTC(2026, 11, 8, 1) + s * 1000);
      // Chapters 1-3 done (covered above).
      for (const step of ["wreck", "feed", "crystal", "campfire", "lean_to", "smoke", "talk", "deliver", "launch", "reef", "privateer"]) {
        await t.db.query("INSERT INTO survival_chapter_steps(user_id,step_id,completed_at) VALUES($1,$2,$3)", [t.userId, step, at(0)]);
      }
      await t.give({ [WOOD]: 30, [STONE]: 12, [FIBRE]: 4 });
      await expect(t.survival.completeStep(t.userId, "rescue_first", at(1))).rejects.toThrow("STEP_OUT_OF_ORDER");
      await expect(t.survival.build(t.userId, "dock", 0, 0, 0, at(1))).rejects.toThrow("STEP_OUT_OF_ORDER");
      await t.survival.completeStep(t.userId, "bottle", at(2));
      await expect(t.survival.completeStep(t.userId, "rescue_first", at(3))).rejects.toThrow("CHOICE_REQUIRED");
      expect((await t.call("POST", "/story/choice", { choiceId: "rescue_first", value: "pirate" })).status).toBe(400);
      expect((await t.call("POST", "/story/choice", { choiceId: "rescue_first", value: "tobias" })).status).toBe(200);
      await t.survival.completeStep(t.userId, "rescue_first", at(4));
      // Tobias the shipwright saves a quarter of the outpost timber.
      expect(buildCost("dock", "tobias")).toEqual({ [WOOD]: 8, [STONE]: 4 });
      expect(buildCost("dock", "wren")).toEqual(CAMP_RECIPES.dock);
      expect(buildCost("campfire", "tobias")).toEqual(CAMP_RECIPES.campfire);
      await t.survival.build(t.userId, "dock", 2, 2, 0, at(10));
      expect((await t.inventory())[WOOD]).toBe(30 - 8);
      await expect(t.survival.completeStep(t.userId, "castaways", at(10 + 30))).rejects.toThrow("RESCUE_TOO_SHORT");
      await t.survival.completeStep(t.userId, "castaways", at(10 + 60));
      await expect(t.survival.completeStep(t.userId, "gull_rock", at(70 + 5))).rejects.toThrow("BATTLE_TOO_SHORT");
      await t.survival.completeStep(t.userId, "gull_rock", at(70 + 40));
      await expect(t.survival.build(t.userId, "watchtower", 3, 3, 0, at(120))).rejects.toThrow("STEP_OUT_OF_ORDER");
      await t.survival.completeStep(t.userId, "muster", at(121));
      await t.survival.build(t.userId, "watchtower", 3, 3, 0, at(122));
      const inv = await t.inventory();
      expect(inv[WOOD]).toBe(30 - 8 - 9);
      expect(inv[STONE]).toBe(12 - 4 - 6);
      const progress = (await t.call("GET", "/survival/progress")).body;
      expect(progress.steps).toEqual(expect.arrayContaining(["bottle", "rescue_first", "dock", "castaways", "gull_rock", "muster", "watchtower"]));
    } finally { await t.close(); }
  });

  it("records Gull Rock voyages: server-started single-use runs, server stars, a floor, a weekly board and the 3-star sail once", async () => {
    const t = await setup();
    const u = await setup();
    try {
      const now = new Date(Date.UTC(2026, 11, 9, 3));
      const at = (s: number) => new Date(now.getTime() + s * 1000);
      expect(weekStart(now)).toBe("2026-12-07");
      expect([voyageStars("gull_rock", 60), voyageStars("gull_rock", 120), voyageStars("gull_rock", 200)]).toEqual([3, 2, 1]);
      await expect(t.survival.startVoyage(t.userId, "gull_rock", now)).rejects.toThrow("STEP_OUT_OF_ORDER");
      // First voyage: casting off needs only the dock; the result needs the castaways.
      await t.db.query("INSERT INTO survival_chapter_steps(user_id,step_id,completed_at) VALUES($1,'dock',$2)", [t.userId, now]);
      const early = (await t.survival.startVoyage(t.userId, "gull_rock", now)).runId;
      await expect(t.survival.recordVoyage(t.userId, "gull_rock", 80, early, new Date(now.getTime() + 200_000))).rejects.toThrow("STEP_OUT_OF_ORDER");
      await u.db.query("INSERT INTO survival_chapter_steps(user_id,step_id,completed_at) VALUES($1,'dock',$2)", [u.userId, now]);
      for (const p of [t, u]) {
        await p.db.query("INSERT INTO survival_chapter_steps(user_id,step_id,completed_at) VALUES($1,'castaways',$2)", [p.userId, now]);
      }
      await expect(t.survival.startVoyage(t.userId, "kraken", now)).rejects.toThrow("UNKNOWN_VOYAGE");
      const sail = async (start: Date) => (await t.survival.startVoyage(t.userId, "gull_rock", start)).runId;
      // No run id from the server, or someone else's: refused.
      await expect(t.survival.recordVoyage(t.userId, "gull_rock", 100, "00000000-0000-4000-8000-000000000000", at(200))).rejects.toThrow("RUN_NOT_STARTED");
      const theirs = (await u.survival.startVoyage(u.userId, "gull_rock", now)).runId;
      await expect(t.survival.recordVoyage(t.userId, "gull_rock", 100, theirs, at(200))).rejects.toThrow("RUN_NOT_STARTED");
      // The claimed rescue time plus the brig fight must fit the server's clock.
      const quick = await sail(now);
      await expect(t.survival.recordVoyage(t.userId, "gull_rock", VOYAGES.gull_rock.minSeconds - 1, quick, at(200))).rejects.toThrow("RUN_TOO_FAST");
      await expect(t.survival.recordVoyage(t.userId, "gull_rock", 50, quick, at(50))).rejects.toThrow("RUN_TOO_FAST");
      // The client cannot claim stars: the server derives them from the time.
      const first = await sail(new Date(Date.now() - 200_000));
      const slow = await t.call("POST", "/survival/voyage", { voyageId: "gull_rock", seconds: 140, stars: 3, runId: first });
      expect(slow.status).toBe(200);
      expect(slow.body).toMatchObject({ stars: 2, cosmeticGranted: false });
      // Single use: the same run cannot be submitted again.
      const replay = await t.call("POST", "/survival/voyage", { voyageId: "gull_rock", seconds: 60, runId: first });
      expect(replay.status).toBe(409);
      const viaRoute = await t.call("POST", "/survival/voyage/start", { voyageId: "gull_rock" });
      expect(viaRoute.status).toBe(200);
      expect(viaRoute.body).toMatchObject({ voyageId: "gull_rock" });
      const fast = await t.survival.recordVoyage(t.userId, "gull_rock", 80, quick, at(120));
      expect(fast).toMatchObject({ stars: 3, cosmeticGranted: true, best: { seconds: 80, stars: 3 } });
      const again = await t.survival.recordVoyage(t.userId, "gull_rock", 70, await sail(at(2000)), at(2100));
      expect(again).toMatchObject({ cosmeticGranted: false, best: { seconds: 70, runs: 3 } });
      // A run left open past its window expires.
      const stale = await sail(at(3000));
      await expect(t.survival.recordVoyage(t.userId, "gull_rock", 70, stale, at(3000 + 3601))).rejects.toThrow("RUN_NOT_STARTED");
      const owned = await t.db.query("SELECT 1 FROM player_cosmetics WHERE user_id=$1 AND item_id='sail.gullrock_gold'", [t.userId]);
      expect(owned.rowCount).toBe(1);
      const runs = await t.db.query("SELECT seconds FROM survival_voyage_runs WHERE user_id=$1", [t.userId]);
      expect(runs.rowCount).toBe(3);
      await u.survival.recordVoyage(u.userId, "gull_rock", 100, theirs, at(150));
      const board = await t.survival.voyageBoard("gull_rock", now, 500);
      const mine = board.entries.findIndex((e) => e.seconds === 70);
      const theirsRank = board.entries.findIndex((e) => e.seconds === 100);
      expect(mine).toBeGreaterThanOrEqual(0);
      expect(theirsRank).toBeGreaterThan(mine);
      // A hidden (Warden-flagged) record stays as evidence but leaves the board.
      await t.db.query("UPDATE survival_voyage_records SET hidden=true WHERE user_id=$1", [t.userId]);
      const after = await t.survival.voyageBoard("gull_rock", now, 500);
      expect(after.entries.length).toBe(board.entries.length - 1);
    } finally { await t.close(); await u.close(); }
  });
});
