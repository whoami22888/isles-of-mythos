import { gameSettings } from "../admin/game-settings.js";
import type { FastifyInstance, FastifyReply, FastifyRequest } from "fastify";
import type { Pool } from "pg";
import { isGameplayAccessToken } from "../auth.js";
import { GooglePlayBilling, httpStatusForBilling } from "../economy/google_play_billing.js";
import type { AdminStore } from "../admin/admin-store.js";
import type { PlayerStore } from "../player.js";
import { AD_DAILY_CAP, AD_PLACEMENTS, BOOSTS, PLAY_PRODUCTS, playProduct } from "./catalog.js";
import { DbBillingStore, StoreError, Storefront, catalogView } from "./store.js";
import { AdMobSsvVerifier, playVerifierFor, storeMode, type StoreMode } from "./verifiers.js";

async function verifyPlayer(request: FastifyRequest): Promise<string | null> {
  try { await request.jwtVerify(); } catch { return null; }
  const userId = request.user.sub;
  return isGameplayAccessToken(request.user) && typeof userId === "string" && userId.length > 0 ? userId : null;
}

function sendStoreError(reply: FastifyReply, error: unknown) {
  if (error instanceof StoreError) return reply.code(error.httpStatus).send({ error: error.code });
  const e = error as { code?: string; httpStatus?: number };
  if (e?.code === "PURCHASE_TOKEN_ALREADY_CONSUMED" || e?.code === "INVALID_PURCHASE_TOKEN") return reply.code(httpStatusForBilling(e)).send({ error: e.code });
  throw error;
}

const ID = { type: "string", minLength: 1, maxLength: 64, pattern: "^[a-z0-9_.]+$" } as const;

export interface StorefrontOptions {
  mode?: StoreMode;
  ssv?: AdMobSsvVerifier;
  onEconomyChanged?: (userId: string) => void;
}

/**
 * Phase 2 monetisation routes. Fixed-price items only, no random rewards.
 * Admin accounts get every pearl price for free (audited as store.free_purchase),
 * mirroring the gold shop's admin free mode.
 */
export function registerStorefrontRoutes(app: FastifyInstance, db: Pool, players: PlayerStore, admin: AdminStore, options: StorefrontOptions = {}): Storefront {
  const mode = options.mode ?? storeMode();
  const store = new Storefront(db);
  const verifier = playVerifierFor(mode);
  const billing = verifier ? new GooglePlayBilling(verifier, new DbBillingStore(db, mode)) : null;
  const ssv = options.ssv ?? new AdMobSsvVerifier();
  const auth = { tags: ["store"], security: [{ bearerAuth: [] }] };
  const refresh = async (userId: string) => {
    if (players.get(userId)) { await players.reloadEconomy(userId); options.onEconomyChanged?.(userId); }
  };

  app.get("/store/catalog", { schema: { tags: ["store"] }, config: { rateLimit: { max: 60, timeWindow: "1 minute" } } }, () => ({
    mode,
    // Admin console store.featuredOffersEnabled hides the one-time bundles (never the pass or pearls).
    products: PLAY_PRODUCTS.filter((p) => gameSettings().store.featuredOffersEnabled || p.kind !== "one_time" || p.premiumPass).map(({ productId, name, kind, audListPrice, pearls, cosmetics, premiumPass, gold }) => ({ productId, name, kind, audListPrice, pearls, cosmetics, premiumPass: !!premiumPass, gold: gold ?? 0 })),
    ...catalogView(),
    ads: { placements: Object.entries(AD_PLACEMENTS).map(([placement, boostId]) => ({ placement, boostId, ...BOOSTS[boostId] })), dailyCap: AD_DAILY_CAP },
  }));

  app.get("/store/me", { schema: auth, config: { rateLimit: { max: 60, timeWindow: "1 minute" } } }, async (request, reply) => {
    const userId = await verifyPlayer(request);
    if (!userId) return reply.code(401).send({ error: "UNAUTHORIZED" });
    await players.ensureProfile(userId);
    return { ...(await store.view(userId)), admin: await admin.isAdmin(userId) };
  });

  app.post<{ Body: { productId: string; purchaseToken: string } }>("/store/play/fulfill", {
    schema: { ...auth, body: { type: "object", additionalProperties: false, required: ["productId", "purchaseToken"], properties: { productId: ID, purchaseToken: { type: "string", minLength: 8, maxLength: 512 } } } },
    config: { rateLimit: { max: 20, timeWindow: "1 minute" } },
  }, async (request, reply) => {
    const userId = await verifyPlayer(request);
    if (!userId) return reply.code(401).send({ error: "UNAUTHORIZED" });
    if (!billing) return reply.code(503).send({ error: "STORE_NOT_CONFIGURED" });
    const product = playProduct(request.body.productId);
    if (!product) return reply.code(404).send({ error: "PRODUCT_NOT_FOUND" });
    try {
      await players.ensureProfile(userId);
      // Reload inside the exclusive section so a concurrent mutation cannot be rolled back.
      const result = await players.runExclusive(userId, async () => {
        const fulfilled = await billing.fulfillPurchase({ ...request.body, userId });
        await refresh(userId);
        return fulfilled;
      });
      // The client must then consume (consumables) or acknowledge (one-time) the purchase with Play.
      return { productId: request.body.productId, pearls: result.pearls, consume: product.kind === "consumable", store: await store.view(userId) };
    } catch (error) { return sendStoreError(reply, error); }
  });

  app.post<{ Body: { itemId: string } }>("/store/cosmetics/buy", {
    schema: { ...auth, body: { type: "object", additionalProperties: false, required: ["itemId"], properties: { itemId: ID } } },
    config: { rateLimit: { max: 30, timeWindow: "1 minute" } },
  }, async (request, reply) => {
    const userId = await verifyPlayer(request);
    if (!userId) return reply.code(401).send({ error: "UNAUTHORIZED" });
    try {
      await players.ensureProfile(userId);
      const adminFree = await admin.isAdmin(userId);
      const result = await store.buyWithPearls(userId, request.body.itemId, adminFree);
      if (adminFree) await admin.audit(userId, "store.free_purchase", { itemId: request.body.itemId });
      return { ...result, store: await store.view(userId) };
    } catch (error) { return sendStoreError(reply, error); }
  });

  app.post<{ Body: { itemId: string } }>("/store/cosmetics/equip", {
    schema: { ...auth, body: { type: "object", additionalProperties: false, required: ["itemId"], properties: { itemId: ID } } },
    config: { rateLimit: { max: 60, timeWindow: "1 minute" } },
  }, async (request, reply) => {
    const userId = await verifyPlayer(request);
    if (!userId) return reply.code(401).send({ error: "UNAUTHORIZED" });
    try {
      await players.ensureProfile(userId);
      return { equipped: await store.equip(userId, request.body.itemId) };
    } catch (error) { return sendStoreError(reply, error); }
  });

  app.get("/pass", { schema: auth, config: { rateLimit: { max: 60, timeWindow: "1 minute" } } }, async (request, reply) => {
    const userId = await verifyPlayer(request);
    if (!userId) return reply.code(401).send({ error: "UNAUTHORIZED" });
    await players.ensureProfile(userId);
    return store.pass(userId);
  });

  app.post<{ Body: { tier: number; track: "free" | "premium" } }>("/pass/claim", {
    schema: { ...auth, body: { type: "object", additionalProperties: false, required: ["tier", "track"], properties: { tier: { type: "integer", minimum: 1, maximum: 100 }, track: { type: "string", enum: ["free", "premium"] } } } },
    config: { rateLimit: { max: 30, timeWindow: "1 minute" } },
  }, async (request, reply) => {
    const userId = await verifyPlayer(request);
    if (!userId) return reply.code(401).send({ error: "UNAUTHORIZED" });
    try {
      await players.ensureProfile(userId);
      const result = await players.runExclusive(userId, async () => {
        const claimed = await store.claimPassTier(userId, request.body.tier, request.body.track);
        await refresh(userId);
        return claimed;
      });
      return result;
    } catch (error) { return sendStoreError(reply, error); }
  });

  // Test-store only: the client reports a finished rewarded ad. Live builds use the
  // AdMob SSV callback below instead, so a client cannot mint boosts on its own.
  app.post<{ Body: { placement: string; requestId: string } }>("/ads/reward", {
    schema: { ...auth, body: { type: "object", additionalProperties: false, required: ["placement", "requestId"], properties: { placement: ID, requestId: { type: "string", minLength: 8, maxLength: 128, pattern: "^[A-Za-z0-9_-]+$" } } } },
    config: { rateLimit: { max: 20, timeWindow: "1 minute" } },
  }, async (request, reply) => {
    const userId = await verifyPlayer(request);
    if (!userId) return reply.code(401).send({ error: "UNAUTHORIZED" });
    if (!gameSettings().store.adRewardsEnabled) return reply.code(503).send({ error: "AD_REWARDS_PAUSED" });
    if (mode !== "fake") return reply.code(403).send({ error: "AD_SSV_REQUIRED" });
    try {
      await players.ensureProfile(userId);
      return await store.rewardAd(userId, request.body.placement, request.body.requestId, "fake");
    } catch (error) { return sendStoreError(reply, error); }
  });

  // AdMob SSV callback. The app sets user_id = player id and custom_data = "<placement>|<requestId>".
  app.get("/ads/admob-ssv", { schema: { tags: ["store"] }, config: { rateLimit: { max: 120, timeWindow: "1 minute" } } }, async (request, reply) => {
    const raw = request.raw.url ?? "";
    const query = raw.includes("?") ? raw.slice(raw.indexOf("?") + 1) : "";
    let params: URLSearchParams | null;
    try { params = await ssv.verify(query); } catch { return reply.code(503).send({ error: "ADMOB_KEYS_UNAVAILABLE" }); }
    if (!params) return reply.code(400).send({ error: "INVALID_SIGNATURE" });
    // A verified callback while paused is acknowledged but grants nothing (AdMob does not retry 200s).
    if (!gameSettings().store.adRewardsEnabled) return { ok: false, paused: true };
    const userId = params.get("user_id") ?? "";
    const [placement = "", requestId = ""] = (params.get("custom_data") ?? "").split("|");
    if (!/^[0-9a-f-]{36}$/.test(userId) || !requestId) return reply.code(400).send({ error: "INVALID_CALLBACK" });
    try {
      await store.rewardAd(userId, placement, requestId, "admob_ssv");
    } catch (error) {
      // AdMob retries non-200 responses; a capped or unknown reward is final, so acknowledge it.
      if (error instanceof StoreError) return { ok: false, error: error.code };
      throw error;
    }
    return { ok: true };
  });

  return store;
}
