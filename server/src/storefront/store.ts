import { gameSettings } from "../admin/game-settings.js";
import type { Pool, PoolClient } from "pg";
import { addGoldDoubloons, runEconomyMutation } from "../economy.js";
import { PURCHASE_TOKEN_CONSUMED, PURCHASE_TOKEN_CONSUMED_MESSAGE, type BillingStore, type PlayPurchase } from "../economy/google_play_billing.js";
import {
  AD_DAILY_CAP, AD_PLACEMENTS, BOOSTS, COSMETICS, DEFAULT_EQUIPPED, PASS_SEASON, PASS_TIERS, PASS_XP_PER_TIER,
  PREMIUM_PASS_PEARLS, cosmetic, passTier, playProduct, type BoostId, type CosmeticSlot, type PassReward,
} from "./catalog.js";

export class StoreError extends Error {
  constructor(public readonly code: string, public readonly httpStatus: number) { super(code); }
}

export type Tx = PoolClient;

export async function inTx<T>(db: Pool, work: (tx: Tx) => Promise<T>): Promise<T> {
  const client = await db.connect();
  try {
    await client.query("BEGIN");
    const value = await work(client);
    await client.query("COMMIT");
    return value;
  } catch (error) {
    await client.query("ROLLBACK").catch(() => undefined);
    throw error;
  } finally {
    client.release();
  }
}

async function lockPlayer(tx: Tx, userId: string): Promise<{ pearls: bigint }> {
  const { rows } = await tx.query<{ pearls: string }>("SELECT pearls FROM player_profiles WHERE user_id=$1 FOR UPDATE", [userId]);
  if (!rows[0]) throw new StoreError("PLAYER_NOT_FOUND", 404);
  return { pearls: BigInt(rows[0].pearls) };
}

async function addPearls(tx: Tx, userId: string, delta: number): Promise<void> {
  if (delta) await tx.query("UPDATE player_profiles SET pearls=pearls+$2 WHERE user_id=$1", [userId, delta]);
}

async function grantCosmetic(tx: Tx, userId: string, itemId: string, source: string, pearlsSpent = 0): Promise<boolean> {
  const res = await tx.query(
    "INSERT INTO player_cosmetics(user_id,item_id,source,pearls_spent) VALUES($1,$2,$3,$4) ON CONFLICT DO NOTHING",
    [userId, itemId, source, pearlsSpent],
  );
  return (res.rowCount ?? 0) > 0;
}

async function grantGold(tx: Tx, userId: string, gold: number, operation: string): Promise<void> {
  if (gold <= 0) return;
  await runEconomyMutation(tx, userId, (draft) => ({ gold: addGoldDoubloons(draft.gold, BigInt(gold)), inventory: draft.inventory, value: null }), operation);
}

async function setPremium(tx: Tx, userId: string): Promise<void> {
  await tx.query(
    "INSERT INTO pass_progress(user_id,season_id,premium) VALUES($1,$2,true) ON CONFLICT (user_id,season_id) DO UPDATE SET premium=true",
    [userId, PASS_SEASON],
  );
}

export async function grantBoost(tx: Tx, userId: string, boost: BoostId): Promise<string> {
  const { rows } = await tx.query<{ expires_at: Date }>(
    `INSERT INTO player_boosts(user_id,boost_id,expires_at) VALUES($1,$2,CURRENT_TIMESTAMP + make_interval(mins => $3))
     ON CONFLICT (user_id,boost_id) DO UPDATE SET expires_at=GREATEST(player_boosts.expires_at, CURRENT_TIMESTAMP) + make_interval(mins => $3)
     RETURNING expires_at`,
    [userId, boost, BOOSTS[boost].minutes],
  );
  return rows[0].expires_at.toISOString();
}

export async function grantRewardInTx(tx: Tx, userId: string, reward: PassReward, source: string): Promise<void> {
  if (reward.gold) await grantGold(tx, userId, reward.gold, source);
  if (reward.pearls) await addPearls(tx, userId, reward.pearls);
  if (reward.cosmetic) await grantCosmetic(tx, userId, reward.cosmetic, source);
  if (reward.boost) await grantBoost(tx, userId, reward.boost);
}

/** google_play_purchases-backed BillingStore: one row per token, grants inside one transaction. */
export class DbBillingStore implements BillingStore {
  constructor(private readonly db: Pool, private readonly mode: string) {}

  async findToken(purchaseToken: string): Promise<{ purchaseToken: string } | null> {
    const { rows } = await this.db.query<{ purchase_token: string }>("SELECT purchase_token FROM google_play_purchases WHERE purchase_token=$1", [purchaseToken]);
    return rows[0] ? { purchaseToken: rows[0].purchase_token } : null;
  }

  async fulfill(purchase: PlayPurchase): Promise<void> {
    const product = playProduct(purchase.productId);
    if (!product) throw new StoreError("PRODUCT_NOT_FOUND", 404);
    await inTx(this.db, async (tx) => {
      await lockPlayer(tx, purchase.userId);
      const inserted = await tx.query(
        "INSERT INTO google_play_purchases(purchase_token,user_id,product_id,pearls_credited,verification_mode) VALUES($1,$2,$3,$4,$5) ON CONFLICT DO NOTHING",
        [purchase.purchaseToken, purchase.userId, purchase.productId, purchase.pearls, this.mode],
      );
      if ((inserted.rowCount ?? 0) === 0) {
        const error = new Error(PURCHASE_TOKEN_CONSUMED_MESSAGE) as Error & { code: string; httpStatus: number };
        error.code = PURCHASE_TOKEN_CONSUMED; error.httpStatus = 400;
        throw error;
      }
      if (product.kind === "one_time") {
        const prior = await tx.query("SELECT 1 FROM google_play_purchases WHERE user_id=$1 AND product_id=$2 AND purchase_token<>$3", [purchase.userId, product.productId, purchase.purchaseToken]);
        if (prior.rows[0]) throw new StoreError("ALREADY_OWNED", 409);
      }
      await addPearls(tx, purchase.userId, purchase.pearls);
      await grantGold(tx, purchase.userId, product.gold ?? 0, `store.${product.productId}`);
      for (const item of product.cosmetics) await grantCosmetic(tx, purchase.userId, item, product.productId);
      if (product.premiumPass) await setPremium(tx, purchase.userId);
    });
  }
}

export interface StoreView {
  pearls: string;
  owned: string[];
  equipped: Record<CosmeticSlot, string>;
  oneTimeOwned: string[];
  boosts: { boostId: string; expiresAt: string }[];
  adsToday: number;
}

export class Storefront {
  constructor(private readonly db: Pool) {}

  async view(userId: string): Promise<StoreView> {
    const [profile, owned, equipped, oneTime, boosts, ads] = await Promise.all([
      this.db.query<{ pearls: string }>("SELECT pearls FROM player_profiles WHERE user_id=$1", [userId]),
      this.db.query<{ item_id: string }>("SELECT item_id FROM player_cosmetics WHERE user_id=$1 ORDER BY item_id", [userId]),
      this.db.query<{ slot: CosmeticSlot; item_id: string }>("SELECT slot,item_id FROM player_equipped WHERE user_id=$1", [userId]),
      this.db.query<{ product_id: string }>("SELECT DISTINCT product_id FROM google_play_purchases WHERE user_id=$1", [userId]),
      this.db.query<{ boost_id: string; expires_at: Date }>("SELECT boost_id,expires_at FROM player_boosts WHERE user_id=$1 AND expires_at>CURRENT_TIMESTAMP", [userId]),
      this.adsToday(this.db, userId),
    ]);
    const defaults = Object.values(DEFAULT_EQUIPPED);
    return {
      pearls: profile.rows[0]?.pearls ?? "0",
      owned: [...new Set([...defaults, ...owned.rows.map((r) => r.item_id)])],
      equipped: { ...DEFAULT_EQUIPPED, ...Object.fromEntries(equipped.rows.map((r) => [r.slot, r.item_id])) },
      oneTimeOwned: oneTime.rows.map((r) => r.product_id).filter((id) => playProduct(id)?.kind === "one_time"),
      boosts: boosts.rows.map((r) => ({ boostId: r.boost_id, expiresAt: r.expires_at.toISOString() })),
      adsToday: ads,
    };
  }

  private async adsToday(db: Pool | Tx, userId: string): Promise<number> {
    const { rows } = await db.query<{ n: string }>(
      "SELECT COUNT(*)::int AS n FROM ad_rewards WHERE user_id=$1 AND granted_at >= date_trunc('day', CURRENT_TIMESTAMP AT TIME ZONE 'UTC') AT TIME ZONE 'UTC'",
      [userId],
    );
    return Number(rows[0]?.n ?? 0);
  }

  /** Pearl purchase of a cosmetic or the premium pass. Admins pay nothing. */
  async buyWithPearls(userId: string, itemId: string, adminFree: boolean): Promise<{ itemId: string; pearlsSpent: number; adminFree: boolean }> {
    return inTx(this.db, async (tx) => {
      const { pearls } = await lockPlayer(tx, userId);
      let price: number;
      if (itemId === "pass.premium") {
        const p = await tx.query<{ premium: boolean }>("SELECT premium FROM pass_progress WHERE user_id=$1 AND season_id=$2", [userId, PASS_SEASON]);
        if (p.rows[0]?.premium) throw new StoreError("ALREADY_OWNED", 409);
        price = PREMIUM_PASS_PEARLS;
      } else {
        const item = cosmetic(itemId);
        if (!item) throw new StoreError("ITEM_NOT_FOUND", 404);
        if (item.exclusive && !adminFree) throw new StoreError("NOT_FOR_SALE", 409);
        if (Object.values(DEFAULT_EQUIPPED).includes(itemId)) throw new StoreError("ALREADY_OWNED", 409);
        const owned = await tx.query("SELECT 1 FROM player_cosmetics WHERE user_id=$1 AND item_id=$2", [userId, itemId]);
        if (owned.rows[0]) throw new StoreError("ALREADY_OWNED", 409);
        price = item.pearls;
      }
      const spent = adminFree ? 0 : price;
      if (pearls < BigInt(spent)) throw new StoreError("INSUFFICIENT_PEARLS", 409);
      await addPearls(tx, userId, -spent);
      if (itemId === "pass.premium") await setPremium(tx, userId);
      else await grantCosmetic(tx, userId, itemId, adminFree ? "admin_free" : "pearls", spent);
      return { itemId, pearlsSpent: spent, adminFree };
    });
  }

  async equip(userId: string, itemId: string): Promise<Record<CosmeticSlot, string>> {
    const item = cosmetic(itemId);
    if (!item) throw new StoreError("ITEM_NOT_FOUND", 404);
    const isDefault = DEFAULT_EQUIPPED[item.slot] === itemId;
    if (!isDefault) {
      const owned = await this.db.query("SELECT 1 FROM player_cosmetics WHERE user_id=$1 AND item_id=$2", [userId, itemId]);
      if (!owned.rows[0]) throw new StoreError("NOT_OWNED", 409);
    }
    await this.db.query(
      "INSERT INTO player_equipped(user_id,slot,item_id) VALUES($1,$2,$3) ON CONFLICT (user_id,slot) DO UPDATE SET item_id=EXCLUDED.item_id",
      [userId, item.slot, itemId],
    );
    return (await this.view(userId)).equipped;
  }

  async pass(userId: string): Promise<{ seasonId: string; xp: number; tier: number; premium: boolean; xpPerTier: number; claimed: { tier: number; track: string }[]; tiers: typeof PASS_TIERS }> {
    const [p, c] = await Promise.all([
      this.db.query<{ xp: number; premium: boolean }>("SELECT xp,premium FROM pass_progress WHERE user_id=$1 AND season_id=$2", [userId, PASS_SEASON]),
      this.db.query<{ tier: number; track: string }>("SELECT tier,track FROM pass_claims WHERE user_id=$1 AND season_id=$2 ORDER BY tier,track", [userId, PASS_SEASON]),
    ]);
    const xp = p.rows[0]?.xp ?? 0;
    return { seasonId: PASS_SEASON, xp, tier: passTier(xp), premium: p.rows[0]?.premium ?? false, xpPerTier: PASS_XP_PER_TIER, claimed: c.rows, tiers: PASS_TIERS };
  }

  /** Idempotent per source key (e.g. "daily:2026-12-07:gather.wood"). Pass-XP boost adds 50%. */
  async addPassXp(userId: string, sourceKey: string, xp: number, tx?: Tx): Promise<{ added: number; xp: number }> {
    const run = async (t: Tx) => {
      const boosted = await t.query("SELECT 1 FROM player_boosts WHERE user_id=$1 AND boost_id='pass_xp' AND expires_at>CURRENT_TIMESTAMP", [userId]);
      // Live pass-XP events (admin console store.passXpMultiplier) stack with the boost.
      const amount = Math.round(xp * (boosted.rows[0] ? 1.5 : 1) * gameSettings().store.passXpMultiplier);
      const ins = await t.query("INSERT INTO pass_xp_events(user_id,season_id,source_key,xp) VALUES($1,$2,$3,$4) ON CONFLICT DO NOTHING", [userId, PASS_SEASON, sourceKey, amount]);
      const added = (ins.rowCount ?? 0) > 0 ? amount : 0;
      const { rows } = await t.query<{ xp: number }>(
        "INSERT INTO pass_progress(user_id,season_id,xp) VALUES($1,$2,$3) ON CONFLICT (user_id,season_id) DO UPDATE SET xp=pass_progress.xp+EXCLUDED.xp RETURNING xp",
        [userId, PASS_SEASON, added],
      );
      return { added, xp: rows[0].xp };
    };
    return tx ? run(tx) : inTx(this.db, run);
  }

  async claimPassTier(userId: string, tier: number, track: "free" | "premium"): Promise<{ tier: number; track: string; reward: PassReward }> {
    const def = PASS_TIERS.find((t) => t.tier === tier);
    if (!def) throw new StoreError("TIER_NOT_FOUND", 404);
    return inTx(this.db, async (tx) => {
      await lockPlayer(tx, userId);
      const p = await tx.query<{ xp: number; premium: boolean }>("SELECT xp,premium FROM pass_progress WHERE user_id=$1 AND season_id=$2", [userId, PASS_SEASON]);
      const xp = p.rows[0]?.xp ?? 0;
      if (passTier(xp) < tier) throw new StoreError("TIER_LOCKED", 409);
      if (track === "premium" && !p.rows[0]?.premium) throw new StoreError("PREMIUM_REQUIRED", 409);
      const ins = await tx.query("INSERT INTO pass_claims(user_id,season_id,tier,track) VALUES($1,$2,$3,$4) ON CONFLICT DO NOTHING", [userId, PASS_SEASON, tier, track]);
      if ((ins.rowCount ?? 0) === 0) throw new StoreError("ALREADY_CLAIMED", 409);
      const reward = track === "free" ? def.free : def.premium;
      await grantRewardInTx(tx, userId, reward, `pass.${PASS_SEASON}.${tier}.${track}`);
      return { tier, track, reward };
    });
  }

  /** Grants an ad boost once per requestId, max AD_DAILY_CAP per UTC day. */
  async rewardAd(userId: string, placement: string, requestId: string, mode: string): Promise<{ boostId: BoostId; expiresAt: string; adsToday: number; replayed: boolean }> {
    const boostId = AD_PLACEMENTS[placement];
    if (!boostId) throw new StoreError("PLACEMENT_NOT_FOUND", 404);
    return inTx(this.db, async (tx) => {
      await lockPlayer(tx, userId);
      const prior = await tx.query("SELECT 1 FROM ad_rewards WHERE user_id=$1 AND request_id=$2", [userId, requestId]);
      if (prior.rows[0]) {
        const b = await tx.query<{ expires_at: Date }>("SELECT expires_at FROM player_boosts WHERE user_id=$1 AND boost_id=$2", [userId, boostId]);
        return { boostId, expiresAt: b.rows[0]?.expires_at.toISOString() ?? new Date().toISOString(), adsToday: await this.adsToday(tx, userId), replayed: true };
      }
      if (await this.adsToday(tx, userId) >= AD_DAILY_CAP) throw new StoreError("AD_DAILY_CAP", 429);
      await tx.query("INSERT INTO ad_rewards(user_id,request_id,placement,verification_mode) VALUES($1,$2,$3,$4)", [userId, requestId, placement, mode]);
      const expiresAt = await grantBoost(tx, userId, boostId);
      return { boostId, expiresAt, adsToday: await this.adsToday(tx, userId), replayed: false };
    });
  }
}

export function catalogView() {
  return { cosmetics: COSMETICS, premiumPassPearls: PREMIUM_PASS_PEARLS };
}
