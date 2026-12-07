import type { Pool } from "pg";
import { applyInventoryDelta, runEconomyMutation, validateItemId } from "../economy.js";
import { COSMETICS, PASS_SEASON, cosmetic, type PassReward } from "../storefront/catalog.js";
import { StoreError, grantRewardInTx, inTx, type Tx } from "../storefront/store.js";
import { CHAPTER_STEPS } from "../survival/survival.js";
import type { AdminStore } from "./admin-store.js";

/** Story order of the live chapters (insertion order of CHAPTER_STEPS). */
export const STORY_STEPS: readonly string[] = Object.keys(CHAPTER_STEPS);
/** Choice made inside a step: rewinding before the step clears the choice. */
const STEP_CHOICES: Record<string, string> = { crystal: "wreck_crystal", rescue_first: "rescue_first" };
/** Default camp spots (bay-local) used when an admin skips over a build. */
const DEFAULT_SPOTS: Record<string, [number, number]> = { campfire: [-0.4, 2.6], lean_to: [-1.4, 4.4], dock: [3.0, -6.0], watchtower: [-4.0, 5.0] };
/** Value an admin may add or remove in one edit. */
const MAX_EDIT = { gold: 10_000_000, pearls: 100_000, xp: 10_000_000, item: 100_000 };

export interface Attachments { gold?: number; pearls?: number; items?: Record<string, number>; cosmetic?: string }
export interface PlayerEdit { gold?: number; pearls?: number; xp?: number; level?: number; items?: Record<string, number>; cosmetic?: string; passXp?: number }

const lock = async (tx: Tx, userId: string) => {
  const r = await tx.query("SELECT 1 FROM player_profiles WHERE user_id=$1 FOR UPDATE", [userId]);
  if (!r.rows[0]) throw new StoreError("PLAYER_NOT_FOUND", 404);
};

function checkAttachments(a: Attachments): void {
  if (a.cosmetic !== undefined && !cosmetic(a.cosmetic)) throw new StoreError("UNKNOWN_COSMETIC", 400);
  for (const [item, qty] of Object.entries(a.items ?? {})) {
    try { validateItemId(item); } catch { throw new StoreError("INVALID_ITEM", 400); }
    if (!Number.isSafeInteger(qty) || qty <= 0 || qty > MAX_EDIT.item) throw new StoreError("INVALID_QUANTITY", 400);
  }
}

/** Grants gold, pearls, items and a cosmetic inside the caller's transaction. */
async function grantInTx(tx: Tx, userId: string, a: Attachments, source: string): Promise<void> {
  const reward: PassReward = {};
  if (a.pearls) reward.pearls = a.pearls;
  if (a.cosmetic) reward.cosmetic = a.cosmetic;
  if (a.gold || Object.keys(a.items ?? {}).length > 0) {
    await runEconomyMutation(tx, userId, (draft) => {
      let inventory = draft.inventory;
      for (const [item, qty] of Object.entries(a.items ?? {})) inventory = applyInventoryDelta(inventory, item, qty);
      return { gold: draft.gold + BigInt(a.gold ?? 0), inventory, value: null };
    }, source);
  }
  await grantRewardInTx(tx, userId, reward, source);
}

/**
 * Admin console operations on players (lookup, edit, grants, chapter skip),
 * mail, devices and the economy dashboard. Every write is audited with the
 * admin's id in admin_audit_log.
 */
export class AdminConsole {
  constructor(private readonly db: Pool, private readonly store: AdminStore) {}

  async searchPlayers(query: string, limit = 25) {
    const q = query.trim();
    const r = await this.db.query<{ id: string; username: string; email: string; created_at: Date; gold: string | null; pearls: string | null; level: number | null; status: string | null; last_online_at: Date | null }>(
      `SELECT u.id, u.username, u.email, u.created_at, p.gold, p.pearls, p.level, p.last_online_at, w.status FROM users u
       LEFT JOIN player_profiles p ON p.user_id=u.id LEFT JOIN warden_players w ON w.user_id=u.id
       WHERE u.id::text = $1 OR lower(u.username) LIKE lower($2) OR lower(u.email) = lower($1)
       ORDER BY u.created_at DESC LIMIT $3`, [q, q.replace(/[%_\\]/g, "\\$&") + "%", limit]);
    return r.rows.map((x) => ({ id: x.id, username: x.username, email: x.email, createdAt: x.created_at.toISOString(), gold: x.gold ?? "0", pearls: x.pearls ?? "0", level: x.level ?? 1, lastOnlineAt: x.last_online_at?.toISOString() ?? null, wardenStatus: x.status ?? "clear" }));
  }

  async player(userId: string) {
    const [user, profile, steps, choices, pass, cosmetics, ledger] = await Promise.all([
      this.db.query<{ id: string; username: string; email: string; created_at: Date }>("SELECT id, username, email, created_at FROM users WHERE id=$1", [userId]),
      this.db.query<{ gold: string; pearls: string; xp: string; level: number; inventory: Record<string, number> }>("SELECT gold, COALESCE(pearls,0) AS pearls, xp, level, inventory FROM player_profiles WHERE user_id=$1", [userId]),
      this.db.query<{ step_id: string; completed_at: Date }>("SELECT step_id, completed_at FROM survival_chapter_steps WHERE user_id=$1 ORDER BY completed_at", [userId]),
      this.db.query<{ choice_id: string; value: string }>("SELECT choice_id, value FROM player_story_choices WHERE user_id=$1", [userId]),
      this.db.query<{ xp: number; premium: boolean }>("SELECT xp, premium FROM pass_progress WHERE user_id=$1 AND season_id=$2", [userId, PASS_SEASON]),
      this.db.query<{ item_id: string }>("SELECT item_id FROM player_cosmetics WHERE user_id=$1", [userId]),
      this.db.query("SELECT operation, gold_before, gold_after, created_at FROM economy_transactions WHERE user_id=$1 ORDER BY created_at DESC LIMIT 20", [userId]),
    ]);
    if (!user.rows[0]) throw new StoreError("PLAYER_NOT_FOUND", 404);
    const done = new Set(steps.rows.map((s) => s.step_id));
    return {
      user: { ...user.rows[0], created_at: user.rows[0].created_at.toISOString() },
      profile: profile.rows[0] ?? null,
      story: { steps: steps.rows.map((s) => s.step_id), next: STORY_STEPS.find((s) => !done.has(s)) ?? null, order: STORY_STEPS, choices: Object.fromEntries(choices.rows.map((c) => [c.choice_id, c.value])) },
      pass: pass.rows[0] ?? { xp: 0, premium: false },
      cosmetics: cosmetics.rows.map((c) => c.item_id),
      ledger: ledger.rows,
    };
  }

  /**
   * Edits a player: signed deltas for gold / pearls / XP / items / pass XP,
   * an absolute level, and a cosmetic to grant. One transaction, one audit row.
   */
  async editPlayer(userId: string, adminId: string, edit: PlayerEdit, reason: string) {
    for (const [key, cap] of [["gold", MAX_EDIT.gold], ["pearls", MAX_EDIT.pearls], ["xp", MAX_EDIT.xp], ["passXp", MAX_EDIT.xp]] as const) {
      const v = edit[key];
      if (v !== undefined && (!Number.isSafeInteger(v) || Math.abs(v) > cap)) throw new StoreError("INVALID_QUANTITY", 400);
    }
    if (edit.cosmetic !== undefined && !cosmetic(edit.cosmetic)) throw new StoreError("UNKNOWN_COSMETIC", 400);
    for (const [item, qty] of Object.entries(edit.items ?? {})) {
      try { validateItemId(item); } catch { throw new StoreError("INVALID_ITEM", 400); }
      if (!Number.isSafeInteger(qty) || Math.abs(qty) > MAX_EDIT.item) throw new StoreError("INVALID_QUANTITY", 400);
    }
    const result = await inTx(this.db, async (tx) => {
      await lock(tx, userId);
      if (edit.gold || Object.keys(edit.items ?? {}).length > 0) {
        try {
          await runEconomyMutation(tx, userId, (draft) => {
            let inventory = draft.inventory;
            for (const [item, qty] of Object.entries(edit.items ?? {})) inventory = applyInventoryDelta(inventory, item, qty);
            const gold = draft.gold + BigInt(edit.gold ?? 0);
            if (gold < 0n) throw new Error("INSUFFICIENT_GOLD");
            return { gold, inventory, value: null };
          }, "admin.edit");
        } catch (error) {
          if (error instanceof Error && ["INSUFFICIENT_INVENTORY", "INSUFFICIENT_GOLD", "INVENTORY_LIMIT"].includes(error.message)) throw new StoreError(error.message, 409);
          throw error;
        }
      }
      if (edit.pearls) {
        const r = await tx.query("UPDATE player_profiles SET pearls=pearls+$2 WHERE user_id=$1 AND pearls+$2 >= 0", [userId, edit.pearls]);
        if (!r.rowCount) throw new StoreError("INSUFFICIENT_PEARLS", 409);
      }
      if (edit.xp) await tx.query("UPDATE player_profiles SET xp=GREATEST(0, xp+$2) WHERE user_id=$1", [userId, edit.xp]);
      if (edit.level !== undefined) {
        if (!Number.isSafeInteger(edit.level) || edit.level < 1 || edit.level > 200) throw new StoreError("INVALID_LEVEL", 400);
        await tx.query("UPDATE player_profiles SET level=$2 WHERE user_id=$1", [userId, edit.level]);
      }
      if (edit.passXp) {
        await tx.query(`INSERT INTO pass_progress(user_id,season_id,xp) VALUES($1,$2,GREATEST(0,$3))
          ON CONFLICT (user_id,season_id) DO UPDATE SET xp=GREATEST(0, pass_progress.xp+$3)`, [userId, PASS_SEASON, edit.passXp]);
      }
      if (edit.cosmetic) await grantRewardInTx(tx, userId, { cosmetic: edit.cosmetic }, "admin.edit");
      const p = await tx.query<{ gold: string; pearls: string; xp: string; level: number }>("SELECT gold, pearls, xp, level FROM player_profiles WHERE user_id=$1", [userId]);
      return p.rows[0];
    });
    await this.store.audit(adminId, "player.edit", { userId, edit, reason: reason.slice(0, 200) });
    return result;
  }

  /**
   * Moves a player's story to just after `stepId` (skip forward or back).
   * Forward: marks the earlier steps done (no rewards paid) and places skipped
   * builds at default camp spots. Back: removes later steps, their builds and
   * the choices made in them, so they can be replayed.
   */
  async setStory(userId: string, adminId: string, stepId: string | null, now = new Date()) {
    const index = stepId === null ? -1 : STORY_STEPS.indexOf(stepId);
    if (stepId !== null && index < 0) throw new StoreError("UNKNOWN_STEP", 400);
    const keep = STORY_STEPS.slice(0, index + 1);
    const drop = STORY_STEPS.slice(index + 1);
    await inTx(this.db, async (tx) => {
      await lock(tx, userId);
      for (const [i, step] of keep.entries()) {
        await tx.query("INSERT INTO survival_chapter_steps(user_id,step_id,completed_at) VALUES($1,$2,$3) ON CONFLICT DO NOTHING", [userId, step, new Date(now.getTime() - (keep.length - i) * 1000)]);
        if (CHAPTER_STEPS[step].via === "camp" && DEFAULT_SPOTS[step]) {
          await tx.query("INSERT INTO survival_camp_structures(user_id,structure_id,x,z,yaw) VALUES($1,$2,$3,$4,0) ON CONFLICT DO NOTHING", [userId, step, ...DEFAULT_SPOTS[step]]);
        }
        if (step === "feed") await tx.query("INSERT INTO survival_companion(user_id) VALUES($1) ON CONFLICT DO NOTHING", [userId]);
      }
      if (drop.length > 0) {
        await tx.query("DELETE FROM survival_chapter_steps WHERE user_id=$1 AND step_id = ANY($2)", [userId, drop]);
        await tx.query("DELETE FROM survival_camp_structures WHERE user_id=$1 AND structure_id = ANY($2)", [userId, drop]);
        const choices = drop.filter((s) => STEP_CHOICES[s]).map((s) => STEP_CHOICES[s]);
        if (choices.length) await tx.query("DELETE FROM player_story_choices WHERE user_id=$1 AND choice_id = ANY($2)", [userId, choices]);
        if (drop.includes("feed")) await tx.query("DELETE FROM survival_companion WHERE user_id=$1", [userId]);
      }
    });
    await this.store.audit(adminId, "player.story", { userId, stepId });
    return { userId, steps: keep, next: drop[0] ?? null };
  }

  // ---- mail & grants -----------------------------------------------------------------------

  async sendMail(adminId: string, to: string | null, subject: string, body: string, attachments: Attachments, expiresDays?: number) {
    checkAttachments(attachments);
    if ((attachments.gold ?? 0) < 0 || (attachments.gold ?? 0) > MAX_EDIT.gold || (attachments.pearls ?? 0) < 0 || (attachments.pearls ?? 0) > MAX_EDIT.pearls) throw new StoreError("INVALID_QUANTITY", 400);
    if (to) {
      const u = await this.db.query("SELECT 1 FROM users WHERE id=$1", [to]);
      if (!u.rows[0]) throw new StoreError("PLAYER_NOT_FOUND", 404);
    }
    const r = await this.db.query<{ id: string }>(
      "INSERT INTO player_mail(user_id,subject,body,attachments,created_by,expires_at) VALUES($1,$2,$3,$4::jsonb,$5, CASE WHEN $6::int IS NULL THEN NULL ELSE CURRENT_TIMESTAMP + make_interval(days => $6::int) END) RETURNING id",
      [to, subject, body, JSON.stringify(attachments), adminId, expiresDays ?? null]);
    await this.store.audit(adminId, to ? "mail.send" : "mail.broadcast", { mailId: r.rows[0].id, to, subject, attachments });
    return { mailId: Number(r.rows[0].id) };
  }

  async inbox(userId: string) {
    const r = await this.db.query<{ id: string; subject: string; body: string; attachments: Attachments; created_at: Date; claimed_at: Date | null }>(
      `SELECT m.id, m.subject, m.body, m.attachments, m.created_at, c.claimed_at FROM player_mail m
       LEFT JOIN player_mail_claims c ON c.mail_id=m.id AND c.user_id=$1
       WHERE (m.user_id=$1 OR m.user_id IS NULL) AND (m.expires_at IS NULL OR m.expires_at > CURRENT_TIMESTAMP)
       ORDER BY m.created_at DESC LIMIT 50`, [userId]);
    return r.rows.map((m) => ({ id: Number(m.id), subject: m.subject, body: m.body, attachments: m.attachments, sentAt: m.created_at.toISOString(), claimed: m.claimed_at !== null }));
  }

  /** Claims a mail's attachments once (also marks it read). */
  async claimMail(userId: string, mailId: number) {
    return inTx(this.db, async (tx) => {
      await lock(tx, userId);
      const m = await tx.query<{ attachments: Attachments }>(
        "SELECT attachments FROM player_mail WHERE id=$1 AND (user_id=$2 OR user_id IS NULL) AND (expires_at IS NULL OR expires_at > CURRENT_TIMESTAMP)", [mailId, userId]);
      if (!m.rows[0]) throw new StoreError("MAIL_NOT_FOUND", 404);
      const claimed = await tx.query("INSERT INTO player_mail_claims(mail_id,user_id) VALUES($1,$2) ON CONFLICT DO NOTHING", [mailId, userId]);
      if (!claimed.rowCount) throw new StoreError("ALREADY_CLAIMED", 409);
      await grantInTx(tx, userId, m.rows[0].attachments, `mail.${mailId}`);
      return { mailId, granted: m.rows[0].attachments };
    });
  }

  // ---- devices ------------------------------------------------------------------------------

  async devices(adminId: string) {
    const r = await this.db.query<{ id: string; label: string; created_at: Date; last_used_at: Date | null; expires_at: Date; revoked_at: Date | null }>(
      "SELECT id, label, created_at, last_used_at, expires_at, revoked_at FROM admin_devices WHERE admin_user_id=$1 ORDER BY created_at DESC LIMIT 50", [adminId]);
    return r.rows.map((d) => ({ id: d.id, label: d.label, createdAt: d.created_at.toISOString(), lastUsedAt: d.last_used_at?.toISOString() ?? null, expiresAt: d.expires_at.toISOString(), revoked: d.revoked_at !== null }));
  }

  async revokeDevice(adminId: string, deviceId: string) {
    const r = await this.db.query("UPDATE admin_devices SET revoked_at=CURRENT_TIMESTAMP WHERE id=$1 AND admin_user_id=$2 AND revoked_at IS NULL", [deviceId, adminId]);
    if (!r.rowCount) throw new StoreError("DEVICE_NOT_FOUND", 404);
    await this.store.audit(adminId, "device.revoke", { deviceId });
    return { revoked: true };
  }

  // ---- economy dashboard --------------------------------------------------------------------

  async economy() {
    const one = async <T>(sql: string, params: unknown[] = []) => (await this.db.query<T & Record<string, unknown>>(sql, params)).rows;
    const [totals, top, ops, purchases, ads, mail] = await Promise.all([
      one<{ players: string; gold: string; pearls: string }>("SELECT count(*) AS players, COALESCE(sum(gold),0) AS gold, COALESCE(sum(pearls),0) AS pearls FROM player_profiles"),
      one<{ username: string; gold: string; pearls: string }>("SELECT u.username, p.gold, p.pearls FROM player_profiles p JOIN users u ON u.id=p.user_id ORDER BY p.gold DESC LIMIT 10"),
      one<{ operation: string; n: string; gold_delta: string }>("SELECT operation, count(*) AS n, sum(gold_after-gold_before) AS gold_delta FROM economy_transactions WHERE created_at > CURRENT_TIMESTAMP - interval '24 hours' GROUP BY operation ORDER BY count(*) DESC LIMIT 25"),
      one<{ product_id: string; n: string; pearls: string }>("SELECT product_id, count(*) AS n, COALESCE(sum(pearls_credited),0) AS pearls FROM google_play_purchases WHERE fulfilled_at > CURRENT_TIMESTAMP - interval '7 days' GROUP BY product_id"),
      one<{ placement: string; n: string }>("SELECT placement, count(*) AS n FROM ad_rewards WHERE granted_at > CURRENT_TIMESTAMP - interval '7 days' GROUP BY placement"),
      one<{ n: string }>("SELECT count(*) AS n FROM player_mail_claims WHERE claimed_at > CURRENT_TIMESTAMP - interval '7 days'"),
    ]);
    return { totals: totals[0], topHolders: top, operations24h: ops, purchases7d: purchases, adRewards7d: ads, mailClaims7d: Number(mail[0]?.n ?? 0), cosmetics: COSMETICS.map((c) => c.id) };
  }
}
