import { randomUUID } from "node:crypto";
import { describe, expect, it } from "vitest";
import { buildApp } from "../app.js";
import { createDbPool } from "../db.js";
import { PlayerStore } from "../player.js";
import { PASS_XP_PER_TIER, PREMIUM_PASS_PEARLS } from "./catalog.js";
import { Storefront } from "./store.js";

interface RouteBody {
  error?: string;
  mode?: string;
  products?: { productId: string }[];
  consume?: boolean;
  store?: { owned?: string[]; oneTimeOwned?: string[] };
  equipped?: Record<string, string>;
  admin?: boolean;
  reward?: unknown;
  owned?: string[];
  boosts?: { boostId: string }[];
  [key: string]: unknown;
}

async function setup() {
  const db = createDbPool();
  const app = await buildApp({ db });
  const unique = randomUUID().replace(/-/g, "").slice(0, 20);
  const res = await app.inject({ method: "POST", url: "/auth/register", payload: { username: `store_${unique}`, email: `store_${unique}@example.com`, password: "Correct-Horse-Battery-9" } });
  expect(res.statusCode).toBe(201);
  const body = JSON.parse(res.body) as { user: { id: string }; accessToken: string };
  const userId = body.user.id;
  await new PlayerStore(db).loadOrCreate(userId);
  const headers = { authorization: `Bearer ${body.accessToken}` };
  const call = async (method: "GET" | "POST", url: string, payload?: object) => {
    const r = await app.inject({ method, url, headers, ...(payload ? { payload } : {}) });
    return { status: r.statusCode, body: JSON.parse(r.body || "{}") as RouteBody };
  };
  const pearls = async () => (await db.query<{ pearls: string }>("SELECT pearls FROM player_profiles WHERE user_id=$1", [userId])).rows[0].pearls;
  const close = async () => { await app.close(); await db.end(); };
  return { db, app, userId, call, pearls, close, tag: unique };
}

describe("storefront (fake store mode)", () => {
  it("serves a fixed-price catalogue with no random rewards", async () => {
    const t = await setup();
    try {
      const r = await t.call("GET", "/store/catalog");
      expect(r.status).toBe(200);
      expect(r.body.mode).toBe("fake");
      expect(r.body.products?.map((p: { productId: string }) => p.productId)).toContain("iom_starter_pack");
      expect(JSON.stringify(r.body)).not.toMatch(/gacha|loot|random|chance/i);
    } finally { await t.close(); }
  });

  it("verifies and fulfils a pearl pack once per purchase token", async () => {
    const t = await setup();
    try {
      const ok = await t.call("POST", "/store/play/fulfill", { productId: "iom_pearls_650", purchaseToken: `fake:order-${t.tag}` });
      expect(ok.status).toBe(200);
      expect(ok.body).toMatchObject({ pearls: 650, consume: true });
      expect(await t.pearls()).toBe("650");
      const replay = await t.call("POST", "/store/play/fulfill", { productId: "iom_pearls_650", purchaseToken: `fake:order-${t.tag}` });
      expect(replay).toMatchObject({ status: 400, body: { error: "PURCHASE_TOKEN_ALREADY_CONSUMED" } });
      const bad = await t.call("POST", "/store/play/fulfill", { productId: "iom_pearls_650", purchaseToken: "not-a-real-token" });
      expect(bad).toMatchObject({ status: 400, body: { error: "INVALID_PURCHASE_TOKEN" } });
      expect(await t.pearls()).toBe("650");
    } finally { await t.close(); }
  });

  it("starter pack grants pearls, gold and cosmetics, and only once", async () => {
    const t = await setup();
    try {
      const goldBefore = BigInt((await t.db.query<{ gold: string }>("SELECT gold FROM player_profiles WHERE user_id=$1", [t.userId])).rows[0].gold);
      const r = await t.call("POST", "/store/play/fulfill", { productId: "iom_starter_pack", purchaseToken: `fake:starter1-${t.tag}` });
      expect(r.status).toBe(200);
      expect(r.body.consume).toBe(false);
      expect(r.body.store?.owned).toEqual(expect.arrayContaining(["outfit.captain", "skin.tidepuck.coral"]));
      expect(r.body.store?.oneTimeOwned).toEqual(["iom_starter_pack"]);
      const gold = BigInt((await t.db.query<{ gold: string }>("SELECT gold FROM player_profiles WHERE user_id=$1", [t.userId])).rows[0].gold);
      expect(gold - goldBefore).toBe(500n);
      const again = await t.call("POST", "/store/play/fulfill", { productId: "iom_starter_pack", purchaseToken: `fake:starter2-${t.tag}` });
      expect(again).toMatchObject({ status: 409, body: { error: "ALREADY_OWNED" } });
      expect(await t.pearls()).toBe("300");
    } finally { await t.close(); }
  });

  it("buys, refuses and equips cosmetics with pearls", async () => {
    const t = await setup();
    try {
      expect((await t.call("POST", "/store/cosmetics/buy", { itemId: "sail.crimson" }))).toMatchObject({ status: 409, body: { error: "INSUFFICIENT_PEARLS" } });
      expect((await t.call("POST", "/store/cosmetics/equip", { itemId: "sail.crimson" }))).toMatchObject({ status: 409, body: { error: "NOT_OWNED" } });
      await t.db.query("UPDATE player_profiles SET pearls=500 WHERE user_id=$1", [t.userId]);
      const buy = await t.call("POST", "/store/cosmetics/buy", { itemId: "sail.crimson" });
      expect(buy).toMatchObject({ status: 200, body: { pearlsSpent: 200, adminFree: false } });
      expect(await t.pearls()).toBe("300");
      expect((await t.call("POST", "/store/cosmetics/buy", { itemId: "sail.crimson" }))).toMatchObject({ status: 409, body: { error: "ALREADY_OWNED" } });
      expect((await t.call("POST", "/store/cosmetics/buy", { itemId: "skin.tidepuck.golden" }))).toMatchObject({ status: 409, body: { error: "NOT_FOR_SALE" } });
      const eq = await t.call("POST", "/store/cosmetics/equip", { itemId: "sail.crimson" });
      expect(eq.body.equipped).toMatchObject({ sail: "sail.crimson", outfit: "outfit.castaway" });
      expect((await t.call("GET", "/store/me")).body.equipped?.sail).toBe("sail.crimson");
    } finally { await t.close(); }
  });

  it("admin free shop: pearl prices are waived and audited", async () => {
    const t = await setup();
    try {
      await t.db.query("INSERT INTO admin_accounts(user_id,created_via) VALUES($1,'test')", [t.userId]);
      const buy = await t.call("POST", "/store/cosmetics/buy", { itemId: "skin.tidepuck.abyss" });
      expect(buy).toMatchObject({ status: 200, body: { pearlsSpent: 0, adminFree: true } });
      const pass = await t.call("POST", "/store/cosmetics/buy", { itemId: "pass.premium" });
      expect(pass).toMatchObject({ status: 200, body: { pearlsSpent: 0, adminFree: true } });
      expect(await t.pearls()).toBe("0");
      const audit = await t.db.query("SELECT 1 FROM admin_audit_log WHERE admin_user_id=$1 AND action='store.free_purchase'", [t.userId]);
      expect(audit.rowCount).toBe(2);
      expect((await t.call("GET", "/store/me")).body.admin).toBe(true);
    } finally { await t.close(); }
  });

  it("Isles Pass: XP is idempotent, tiers unlock, premium track needs premium", async () => {
    const t = await setup();
    try {
      const store = new Storefront(t.db);
      expect((await store.addPassXp(t.userId, "test:a", 150)).added).toBe(150);
      expect((await store.addPassXp(t.userId, "test:a", 150)).added).toBe(0);
      const view = await t.call("GET", "/pass");
      expect(view.body).toMatchObject({ xp: 150, tier: 1, premium: false, xpPerTier: PASS_XP_PER_TIER });
      expect((await t.call("POST", "/pass/claim", { tier: 2, track: "free" }))).toMatchObject({ status: 409, body: { error: "TIER_LOCKED" } });
      expect((await t.call("POST", "/pass/claim", { tier: 1, track: "free" })).status).toBe(200);
      expect((await t.call("POST", "/pass/claim", { tier: 1, track: "free" }))).toMatchObject({ status: 409, body: { error: "ALREADY_CLAIMED" } });
      expect((await t.call("POST", "/pass/claim", { tier: 1, track: "premium" }))).toMatchObject({ status: 409, body: { error: "PREMIUM_REQUIRED" } });
      await t.db.query("UPDATE player_profiles SET pearls=$2 WHERE user_id=$1", [t.userId, PREMIUM_PASS_PEARLS]);
      expect((await t.call("POST", "/store/cosmetics/buy", { itemId: "pass.premium" })).status).toBe(200);
      expect((await t.call("POST", "/pass/claim", { tier: 1, track: "premium" })).status).toBe(200);
      await store.addPassXp(t.userId, "test:b", 700);
      const tier8 = await t.call("POST", "/pass/claim", { tier: 8, track: "premium" });
      expect(tier8.body.reward).toEqual({ cosmetic: "skin.tidepuck.golden" });
      expect((await t.call("GET", "/store/me")).body.owned).toContain("skin.tidepuck.golden");
    } finally { await t.close(); }
  });

  it("rewarded ads grant boosts once per request with a daily cap", async () => {
    const t = await setup();
    try {
      const first = await t.call("POST", "/ads/reward", { placement: "boost.haul", requestId: "req-000001" });
      expect(first).toMatchObject({ status: 200, body: { boostId: "haul_double", adsToday: 1, replayed: false } });
      const replay = await t.call("POST", "/ads/reward", { placement: "boost.haul", requestId: "req-000001" });
      expect(replay.body).toMatchObject({ replayed: true, adsToday: 1 });
      for (let i = 2; i <= 5; i += 1) expect((await t.call("POST", "/ads/reward", { placement: "boost.pass_xp", requestId: `req-00000${i}` })).status).toBe(200);
      expect((await t.call("POST", "/ads/reward", { placement: "boost.pass_xp", requestId: "req-000006" }))).toMatchObject({ status: 429, body: { error: "AD_DAILY_CAP" } });
      const store = new Storefront(t.db);
      expect((await store.addPassXp(t.userId, "test:boosted", 100)).added).toBe(150);
      expect(((await t.call("GET", "/store/me")).body.boosts ?? []).map((b: { boostId: string }) => b.boostId).sort()).toEqual(["haul_double", "pass_xp"]);
      const unsigned = await t.app.inject({ method: "GET", url: "/ads/admob-ssv?user_id=x&custom_data=y" });
      expect(unsigned.statusCode).toBe(400);
    } finally { await t.close(); }
  });

  it("requires auth", async () => {
    const t = await setup();
    try {
      for (const [method, url] of [["GET", "/store/me"], ["GET", "/pass"], ["POST", "/store/cosmetics/buy"], ["POST", "/ads/reward"]] as const) {
        expect((await t.app.inject({ method, url, payload: method === "POST" ? { itemId: "sail.crimson", placement: "boost.haul", requestId: "req-000009" } : undefined })).statusCode).toBe(401);
      }
    } finally { await t.close(); }
  });
});
