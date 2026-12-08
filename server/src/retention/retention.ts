import type { FastifyInstance, FastifyRequest } from "fastify";
import type { Pool } from "pg";
import { isGameplayAccessToken } from "../auth.js";
import type { PlayerStore } from "../player.js";
import { PASS_XP } from "../storefront/catalog.js";
import { StoreError, Storefront, grantRewardInTx, inTx } from "../storefront/store.js";
import type { PassReward } from "../storefront/catalog.js";

/**
 * Seven-day login calendar. One claim per UTC day; a missed day never resets
 * progress (no streak-loss pressure). After day 7 the calendar starts again.
 */
export const LOGIN_REWARDS: readonly PassReward[] = [
  { gold: 100 },
  { boost: "pass_xp" },
  { pearls: 20 },
  { gold: 250 },
  { boost: "haul_double" },
  { pearls: 40 },
  { cosmetic: "sail.tidewatch", pearls: 60 },
];

/** Story choices the server records (once each). */
export const STORY_CHOICES: Record<string, readonly string[]> = {
  wreck_crystal: ["shatter", "keep"],
  rescue_first: ["wren", "tobias"],
};

export function utcDay(now = new Date()): string {
  return now.toISOString().slice(0, 10);
}

export class Retention {
  constructor(private readonly db: Pool, private readonly store: Storefront) {}

  async calendar(userId: string, now = new Date()) {
    const { rows } = await this.db.query<{ days_claimed: number; last_claim_day: string | null }>(
      "SELECT days_claimed, to_char(last_claim_day,'YYYY-MM-DD') AS last_claim_day FROM login_calendar WHERE user_id=$1", [userId],
    );
    const daysClaimed = rows[0]?.days_claimed ?? 0;
    const claimedToday = rows[0]?.last_claim_day === utcDay(now);
    // Next day to claim (1..7); while today's claim is done, it shows the day just claimed.
    const day = claimedToday ? ((daysClaimed - 1) % 7) + 1 : (daysClaimed % 7) + 1;
    return { day, claimedToday, daysClaimed, cycle: Math.floor(Math.max(0, daysClaimed - (claimedToday ? 1 : 0)) / 7) + 1, rewards: LOGIN_REWARDS };
  }

  async claimLogin(userId: string, now = new Date()): Promise<{ day: number; reward: PassReward; passXp: number }> {
    const today = utcDay(now);
    return inTx(this.db, async (tx) => {
      const lock = await tx.query("SELECT 1 FROM player_profiles WHERE user_id=$1 FOR UPDATE", [userId]);
      if (!lock.rows[0]) throw new StoreError("PLAYER_NOT_FOUND", 404);
      const ins = await tx.query<{ calendar_day: number }>(
        "INSERT INTO login_calendar_claims(user_id,claim_day,calendar_day) SELECT $1,$2::date,(COALESCE((SELECT days_claimed FROM login_calendar WHERE user_id=$1),0) % 7) + 1 ON CONFLICT DO NOTHING RETURNING calendar_day",
        [userId, today],
      );
      const day = ins.rows[0]?.calendar_day;
      if (!day) throw new StoreError("ALREADY_CLAIMED_TODAY", 409);
      await tx.query(
        "INSERT INTO login_calendar(user_id,days_claimed,last_claim_day) VALUES($1,1,$2::date) ON CONFLICT (user_id) DO UPDATE SET days_claimed=login_calendar.days_claimed+1, last_claim_day=$2::date",
        [userId, today],
      );
      const reward = LOGIN_REWARDS[day - 1];
      await grantRewardInTx(tx, userId, reward, `login.day${day}`);
      const xp = await this.store.addPassXp(userId, `login:${today}`, PASS_XP.loginDay, tx);
      return { day, reward, passXp: xp.added };
    });
  }

  async choices(userId: string): Promise<Record<string, string>> {
    const { rows } = await this.db.query<{ choice_id: string; value: string }>("SELECT choice_id, value FROM player_story_choices WHERE user_id=$1", [userId]);
    return Object.fromEntries(rows.map((r) => [r.choice_id, r.value]));
  }

  /** Records a story choice once; a repeat with the same value is a no-op, a different value is refused. */
  async choose(userId: string, choiceId: string, value: string): Promise<{ choiceId: string; value: string; replayed: boolean }> {
    if (!STORY_CHOICES[choiceId]?.includes(value)) throw new StoreError("INVALID_CHOICE", 400);
    const ins = await this.db.query("INSERT INTO player_story_choices(user_id,choice_id,value) VALUES($1,$2,$3) ON CONFLICT DO NOTHING", [userId, choiceId, value]);
    if ((ins.rowCount ?? 0) > 0) return { choiceId, value, replayed: false };
    const prior = (await this.choices(userId))[choiceId];
    if (prior !== value) throw new StoreError("CHOICE_ALREADY_MADE", 409);
    return { choiceId, value, replayed: true };
  }

  async registerPush(userId: string, platform: string, token: string): Promise<void> {
    await this.db.query(
      "INSERT INTO push_tokens(user_id,platform,token) VALUES($1,$2,$3) ON CONFLICT (user_id,platform) DO UPDATE SET token=EXCLUDED.token, updated_at=CURRENT_TIMESTAMP",
      [userId, platform, token],
    );
  }
}

/**
 * Push reminders (stub). Nothing is sent until Shane sets up Firebase Cloud
 * Messaging; `plannedReminders` says what a sender would schedule.
 */
export interface PushSender { send(userId: string, title: string, body: string): Promise<void> }
export class LogPushSender implements PushSender {
  readonly sent: { userId: string; title: string; body: string }[] = [];
  send(userId: string, title: string, body: string): Promise<void> { this.sent.push({ userId, title, body }); return Promise.resolve(); }
}
export function plannedReminders(state: { claimedToday: boolean; boostsExpiringSoon: string[] }): { id: string; title: string; body: string }[] {
  const out: { id: string; title: string; body: string }[] = [];
  if (!state.claimedToday) out.push({ id: "login", title: "Your daily chest is ready", body: "Tide-Puck found something on the beach." });
  for (const b of state.boostsExpiringSoon) out.push({ id: `boost.${b}`, title: "Boost ending soon", body: "Your boost runs out in 10 minutes." });
  return out;
}

async function verifyPlayer(request: FastifyRequest): Promise<string | null> {
  try { await request.jwtVerify(); } catch { return null; }
  const userId = request.user.sub;
  return isGameplayAccessToken(request.user) && typeof userId === "string" && userId.length > 0 ? userId : null;
}

export function registerRetentionRoutes(app: FastifyInstance, db: Pool, players: PlayerStore, store: Storefront, onEconomyChanged?: (userId: string) => void): Retention {
  const retention = new Retention(db, store);
  const auth = { tags: ["retention"], security: [{ bearerAuth: [] }] };
  const fail = (reply: { code: (n: number) => { send: (b: unknown) => unknown } }, error: unknown) => {
    if (error instanceof StoreError) return reply.code(error.httpStatus).send({ error: error.code });
    throw error;
  };

  app.get("/login-calendar", { schema: auth, config: { rateLimit: { max: 60, timeWindow: "1 minute" } } }, async (request, reply) => {
    const userId = await verifyPlayer(request);
    if (!userId) return reply.code(401).send({ error: "UNAUTHORIZED" });
    await players.ensureProfile(userId);
    return retention.calendar(userId);
  });

  app.post("/login-calendar/claim", { schema: auth, config: { rateLimit: { max: 20, timeWindow: "1 minute" } } }, async (request, reply) => {
    const userId = await verifyPlayer(request);
    if (!userId) return reply.code(401).send({ error: "UNAUTHORIZED" });
    try {
      await players.ensureProfile(userId);
      // Reload and notify inside the exclusive section so a later craft or
      // purchase cannot be overwritten by this claim's stale SELECT.
      return await players.runExclusive(userId, async () => {
        const result = await retention.claimLogin(userId);
        if (players.get(userId)) { await players.reloadEconomy(userId); onEconomyChanged?.(userId); }
        return result;
      });
    } catch (error) { return fail(reply, error); }
  });

  app.get("/story/choices", { schema: auth, config: { rateLimit: { max: 60, timeWindow: "1 minute" } } }, async (request, reply) => {
    const userId = await verifyPlayer(request);
    if (!userId) return reply.code(401).send({ error: "UNAUTHORIZED" });
    await players.ensureProfile(userId);
    return { choices: await retention.choices(userId) };
  });

  app.post<{ Body: { choiceId: string; value: string } }>("/story/choice", {
    schema: { ...auth, body: { type: "object", additionalProperties: false, required: ["choiceId", "value"], properties: { choiceId: { type: "string", pattern: "^[a-z_]{1,48}$" }, value: { type: "string", pattern: "^[a-z_]{1,32}$" } } } },
    config: { rateLimit: { max: 20, timeWindow: "1 minute" } },
  }, async (request, reply) => {
    const userId = await verifyPlayer(request);
    if (!userId) return reply.code(401).send({ error: "UNAUTHORIZED" });
    try {
      await players.ensureProfile(userId);
      return await retention.choose(userId, request.body.choiceId, request.body.value);
    } catch (error) { return fail(reply, error); }
  });

  app.post<{ Body: { platform: "android"; token: string } }>("/push/register", {
    schema: { ...auth, body: { type: "object", additionalProperties: false, required: ["platform", "token"], properties: { platform: { type: "string", enum: ["android"] }, token: { type: "string", minLength: 16, maxLength: 4096 } } } },
    config: { rateLimit: { max: 10, timeWindow: "1 minute" } },
  }, async (request, reply) => {
    const userId = await verifyPlayer(request);
    if (!userId) return reply.code(401).send({ error: "UNAUTHORIZED" });
    await players.ensureProfile(userId);
    await retention.registerPush(userId, request.body.platform, request.body.token);
    return { ok: true };
  });

  return retention;
}
