import type { FastifyInstance, FastifyRequest } from "fastify";
import type { Pool, PoolClient } from "pg";
import { isGameplayAccessToken } from "../auth.js";
import { applyInventoryDelta, runEconomyMutation, type Inventory } from "../economy.js";
import type { PlayerStore } from "../player.js";
import { PASS_XP, type PassReward } from "../storefront/catalog.js";
import { StoreError, Storefront, grantRewardInTx, inTx } from "../storefront/store.js";

/**
 * Live-mode survival loop (Chapters 1-3). The client plays the scenes; the
 * server owns what has economic or story weight: resources spent on the camp
 * and the raft, the companion's hauls (server-timed), and the chapter
 * milestones with their one-time rewards.
 */
export const WOOD = "resource.wood";
export const STONE = "resource.stone";
export const FIBRE = "resource.herb"; // shown as "fibre" in the survival HUD

export const CAMP_RECIPES: Record<string, Inventory> = {
  campfire: { [WOOD]: 3, [STONE]: 2 },
  lean_to: { [WOOD]: 6, [FIBRE]: 2 },
};

/** Raft price follows the wreck-crystal choice (Silas's trust). */
export function raftCost(choice: string | undefined): Inventory {
  const wood = choice === "shatter" ? 6 : choice === "keep" ? 10 : 8;
  return { [WOOD]: wood, [FIBRE]: 4 };
}

/** Milestones in order; each lists what must be done first. */
export const CHAPTER_STEPS: Record<string, { after: string[]; via: "client" | "camp" | "raft" }> = {
  wreck: { after: [], via: "client" },
  feed: { after: ["wreck"], via: "client" },
  crystal: { after: ["feed"], via: "client" },
  campfire: { after: [], via: "camp" },
  lean_to: { after: [], via: "camp" },
  smoke: { after: ["lean_to"], via: "client" },
  talk: { after: ["smoke"], via: "client" },
  deliver: { after: ["talk"], via: "raft" },
  launch: { after: ["deliver"], via: "client" },
  reef: { after: ["launch"], via: "client" },
  privateer: { after: ["reef"], via: "client" },
};

/** The sea battle cannot be "won" faster than this after reaching the reef. */
export const MIN_BATTLE_SECONDS = 20;
/**
 * The battle runs on the client, so the server cannot yet prove a victory.
 * Until it can (server-simulated broadsides), the live privateer milestone
 * pays only its normal step XP: no gold, pearls or victory bonus.
 */
export const LIVE_VICTORY_REWARD_ENABLED = false;
export const VICTORY_REWARD: PassReward = { gold: 300, pearls: 30 };
export const VICTORY_PASS_XP = 120;
export const HAUL = { itemId: WOOD, quantity: 2, cooldownSeconds: 20 };

type Tx = PoolClient;

export class Survival {
  constructor(private readonly db: Pool, private readonly store: Storefront) {}

  async progress(userId: string, now = new Date()) {
    const [steps, camp, companion, choice] = await Promise.all([
      this.db.query<{ step_id: string }>("SELECT step_id FROM survival_chapter_steps WHERE user_id=$1 ORDER BY completed_at, step_id", [userId]),
      this.db.query<{ structure_id: string; x: number; z: number; yaw: number }>("SELECT structure_id,x,z,yaw FROM survival_camp_structures WHERE user_id=$1 ORDER BY built_at", [userId]),
      this.db.query<{ last_haul_at: Date | null; hauls_total: number }>("SELECT last_haul_at,hauls_total FROM survival_companion WHERE user_id=$1", [userId]),
      this.choice(this.db, userId),
    ]);
    const last = companion.rows[0]?.last_haul_at ?? null;
    const nextHaulAt = last ? new Date(Math.max(now.getTime(), last.getTime() + HAUL.cooldownSeconds * 1000)) : now;
    return {
      steps: steps.rows.map((r) => r.step_id),
      camp: camp.rows.map((r) => ({ structureId: r.structure_id, x: r.x, z: r.z, yaw: r.yaw })),
      companion: { bonded: companion.rows.length > 0, haulsTotal: companion.rows[0]?.hauls_total ?? 0, nextHaulAt: nextHaulAt.toISOString() },
      raftCost: raftCost(choice),
      choice: choice ?? null,
    };
  }

  /** Client-reported milestones, checked against order (and timing for the battle). */
  async completeStep(userId: string, stepId: string, now = new Date()): Promise<{ stepId: string; replayed: boolean; passXp: number; reward?: PassReward }> {
    const rule = Object.hasOwn(CHAPTER_STEPS, stepId) ? CHAPTER_STEPS[stepId] : undefined;
    if (!rule || rule.via !== "client") throw new StoreError("UNKNOWN_STEP", 400);
    return inTx(this.db, async (tx) => {
      await this.lock(tx, userId);
      const done = await this.doneSteps(tx, userId);
      if (done.has(stepId)) return { stepId, replayed: true, passXp: 0 };
      this.requireAfter(done, rule.after);
      if (stepId === "crystal" && !(await this.choice(tx, userId))) throw new StoreError("CHOICE_REQUIRED", 409);
      if (stepId === "privateer") {
        const reef = await tx.query<{ completed_at: Date }>("SELECT completed_at FROM survival_chapter_steps WHERE user_id=$1 AND step_id='reef'", [userId]);
        const seconds = (now.getTime() - reef.rows[0].completed_at.getTime()) / 1000;
        if (seconds < MIN_BATTLE_SECONDS) throw new StoreError("BATTLE_TOO_SHORT", 409);
      }
      if (stepId === "feed") {
        await tx.query("INSERT INTO survival_companion(user_id) VALUES($1) ON CONFLICT DO NOTHING", [userId]);
      }
      const passXp = await this.record(tx, userId, stepId, now);
      if (stepId !== "privateer" || !LIVE_VICTORY_REWARD_ENABLED) return { stepId, replayed: false, passXp };
      await grantRewardInTx(tx, userId, VICTORY_REWARD, "chapter3.victory");
      const bonus = await this.store.addPassXp(userId, "chapter3:victory", VICTORY_PASS_XP, tx);
      return { stepId, replayed: false, passXp: passXp + bonus.added, reward: VICTORY_REWARD };
    });
  }

  /** Builds a camp structure: spends its recipe from the server inventory. */
  async build(userId: string, structureId: string, x: number, z: number, yaw: number, now = new Date()) {
    // Own properties only: "constructor" / "__proto__" are not recipes.
    const recipe = Object.hasOwn(CAMP_RECIPES, structureId) ? CAMP_RECIPES[structureId] : undefined;
    if (!recipe) throw new StoreError("UNKNOWN_STRUCTURE", 400);
    return inTx(this.db, async (tx) => {
      await this.lock(tx, userId);
      const exists = await tx.query("SELECT 1 FROM survival_camp_structures WHERE user_id=$1 AND structure_id=$2", [userId, structureId]);
      if (exists.rows[0]) throw new StoreError("ALREADY_BUILT", 409);
      const inventory = await this.spend(tx, userId, recipe, `survival.build.${structureId}`);
      await tx.query("INSERT INTO survival_camp_structures(user_id,structure_id,x,z,yaw) VALUES($1,$2,$3,$4,$5)", [userId, structureId, x, z, yaw]);
      const passXp = await this.record(tx, userId, structureId, now);
      return { structureId, inventory, passXp };
    });
  }

  /** Hands the raft supplies to Silas (price depends on the crystal choice). */
  async deliverRaft(userId: string, now = new Date()) {
    return inTx(this.db, async (tx) => {
      await this.lock(tx, userId);
      const done = await this.doneSteps(tx, userId);
      if (done.has("deliver")) throw new StoreError("ALREADY_DELIVERED", 409);
      this.requireAfter(done, CHAPTER_STEPS.deliver.after);
      const cost = raftCost(await this.choice(tx, userId));
      const inventory = await this.spend(tx, userId, cost, "survival.raft");
      const passXp = await this.record(tx, userId, "deliver", now);
      return { cost, inventory, passXp };
    });
  }

  /** The bonded companion's haul: server-timed, doubled by the haul boost. */
  async haul(userId: string, now = new Date()) {
    return inTx(this.db, async (tx) => {
      // Same lock order as every other mutation: player_profiles first.
      await this.lock(tx, userId);
      const row = await tx.query<{ last_haul_at: Date | null }>("SELECT last_haul_at FROM survival_companion WHERE user_id=$1 FOR UPDATE", [userId]);
      if (!row.rows[0]) throw new StoreError("NOT_BONDED", 409);
      const last = row.rows[0].last_haul_at;
      if (last && now.getTime() - last.getTime() < HAUL.cooldownSeconds * 1000) {
        throw new StoreError("HAUL_COOLDOWN", 409);
      }
      const boost = await tx.query("SELECT 1 FROM player_boosts WHERE user_id=$1 AND boost_id='haul_double' AND expires_at > $2", [userId, now]);
      const quantity = HAUL.quantity * (boost.rows[0] ? 2 : 1);
      const inventory = await runEconomyMutation(tx, userId, (draft) => {
        const next = applyInventoryDelta(draft.inventory, HAUL.itemId, quantity);
        return { gold: draft.gold, inventory: next, value: next };
      }, "survival.companion_haul");
      await tx.query("UPDATE survival_companion SET last_haul_at=$2, hauls_total=hauls_total+1 WHERE user_id=$1", [userId, now]);
      return { itemId: HAUL.itemId, quantity, boosted: Boolean(boost.rows[0]), inventory, nextHaulAt: new Date(now.getTime() + HAUL.cooldownSeconds * 1000).toISOString() };
    });
  }

  private async lock(tx: Tx, userId: string): Promise<void> {
    const r = await tx.query("SELECT 1 FROM player_profiles WHERE user_id=$1 FOR UPDATE", [userId]);
    if (!r.rows[0]) throw new StoreError("PLAYER_NOT_FOUND", 404);
  }

  private async doneSteps(tx: Tx, userId: string): Promise<Set<string>> {
    const r = await tx.query<{ step_id: string }>("SELECT step_id FROM survival_chapter_steps WHERE user_id=$1", [userId]);
    return new Set(r.rows.map((x) => x.step_id));
  }

  private requireAfter(done: Set<string>, after: string[]): void {
    const missing = after.filter((s) => !done.has(s));
    if (missing.length > 0) throw new StoreError("STEP_OUT_OF_ORDER", 409);
  }

  private async choice(q: Pool | Tx, userId: string): Promise<string | undefined> {
    const r = await q.query<{ value: string }>("SELECT value FROM player_story_choices WHERE user_id=$1 AND choice_id='wreck_crystal'", [userId]);
    return r.rows[0]?.value;
  }

  private async spend(tx: Tx, userId: string, cost: Inventory, operation: string): Promise<Inventory> {
    try {
      return await runEconomyMutation(tx, userId, (draft) => {
        let next = draft.inventory;
        for (const [item, qty] of Object.entries(cost)) next = applyInventoryDelta(next, item, -qty);
        return { gold: draft.gold, inventory: next, value: next };
      }, operation);
    } catch (error) {
      if (error instanceof Error && error.message === "INSUFFICIENT_INVENTORY") throw new StoreError("INSUFFICIENT_INVENTORY", 409);
      throw error;
    }
  }

  /** Records a milestone (once) and its Isles Pass XP; returns the XP added. */
  private async record(tx: Tx, userId: string, stepId: string, now: Date): Promise<number> {
    await tx.query("INSERT INTO survival_chapter_steps(user_id,step_id,completed_at) VALUES($1,$2,$3) ON CONFLICT DO NOTHING", [userId, stepId, now]);
    const xp = await this.store.addPassXp(userId, `chapter:${stepId}`, PASS_XP.chapterStep, tx);
    return xp.added;
  }
}

async function verifyPlayer(request: FastifyRequest): Promise<string | null> {
  try { await request.jwtVerify(); } catch { return null; }
  const userId = request.user.sub;
  return isGameplayAccessToken(request.user) && typeof userId === "string" && userId.length > 0 ? userId : null;
}

export function registerSurvivalRoutes(app: FastifyInstance, db: Pool, players: PlayerStore, store: Storefront, onEconomyChanged?: (userId: string) => void): Survival {
  const survival = new Survival(db, store);
  const auth = { tags: ["survival"], security: [{ bearerAuth: [] }] };
  const run = async <T>(request: FastifyRequest, reply: { code: (n: number) => { send: (b: unknown) => unknown } }, work: (userId: string) => Promise<T>, economy = false) => {
    const userId = await verifyPlayer(request);
    if (!userId) return reply.code(401).send({ error: "UNAUTHORIZED" });
    try {
      await players.ensureProfile(userId);
      // Mutation, economy reload and state push share one exclusive section so
      // an overlapping craft or purchase cannot be overwritten by a stale reload.
      return await players.runExclusive(userId, async () => {
        const result = await work(userId);
        if (economy && players.get(userId)) { await players.reloadEconomy(userId); onEconomyChanged?.(userId); }
        return result;
      });
    } catch (error) {
      if (error instanceof StoreError) return reply.code(error.httpStatus).send({ error: error.code });
      throw error;
    }
  };

  app.get("/survival/progress", { schema: auth, config: { rateLimit: { max: 60, timeWindow: "1 minute" } } }, (request, reply) => run(request, reply, (u) => survival.progress(u)));

  app.post<{ Body: { stepId: string } }>("/survival/chapter/step", {
    schema: { ...auth, body: { type: "object", additionalProperties: false, required: ["stepId"], properties: { stepId: { type: "string", pattern: "^[a-z_]{1,32}$" } } } },
    config: { rateLimit: { max: 30, timeWindow: "1 minute" } },
  }, (request, reply) => run(request, reply, (u) => survival.completeStep(u, request.body.stepId), true));

  app.post<{ Body: { structureId: string; x: number; z: number; yaw?: number } }>("/survival/camp/build", {
    schema: { ...auth, body: { type: "object", additionalProperties: false, required: ["structureId", "x", "z"], properties: { structureId: { type: "string", pattern: "^[a-z_]{1,32}$" }, x: { type: "number", minimum: -500, maximum: 500 }, z: { type: "number", minimum: -500, maximum: 500 }, yaw: { type: "number", minimum: -10, maximum: 10 } } } },
    config: { rateLimit: { max: 20, timeWindow: "1 minute" } },
  }, (request, reply) => run(request, reply, (u) => survival.build(u, request.body.structureId, request.body.x, request.body.z, request.body.yaw ?? 0), true));

  app.post("/survival/raft/deliver", { schema: auth, config: { rateLimit: { max: 10, timeWindow: "1 minute" } } }, (request, reply) => run(request, reply, (u) => survival.deliverRaft(u), true));

  app.post("/survival/companion/haul", { schema: auth, config: { rateLimit: { max: 20, timeWindow: "1 minute" } } }, (request, reply) => run(request, reply, (u) => survival.haul(u), true));

  return survival;
}
