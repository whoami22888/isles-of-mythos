/**
 * Isles of Mythos storefront catalogue. Every item is a direct, fixed-price
 * purchase: no random rewards of any kind (keeps the AU classification risk
 * of paid loot boxes off the table). Real-money products are sold by Google
 * Play (the price the player sees comes from Play in their local currency;
 * the AUD figures below are the intended Play Console list prices).
 */
export type CosmeticSlot = "outfit" | "sail" | "companion_skin";

export interface Cosmetic {
  id: string;
  slot: CosmeticSlot;
  name: string;
  pearls: number;
  /** RGB tint the client applies to the base model (0..1). */
  tint: [number, number, number];
  /** Not sold for pearls: only from the pass or a pack. */
  exclusive?: "pass_free" | "pass_premium" | "starter_pack" | "login_calendar" | "crew_bundle" | "voyage_three_star";
}

export const COSMETICS: readonly Cosmetic[] = [
  { id: "outfit.castaway", slot: "outfit", name: "Castaway Linens", pearls: 0, tint: [1, 1, 1] },
  { id: "outfit.corsair", slot: "outfit", name: "Corsair Crimson", pearls: 300, tint: [0.78, 0.22, 0.2] },
  { id: "outfit.navigator", slot: "outfit", name: "Navigator Blue", pearls: 300, tint: [0.25, 0.42, 0.78] },
  { id: "outfit.tidecaller", slot: "outfit", name: "Tidecaller Teal", pearls: 0, tint: [0.2, 0.7, 0.66], exclusive: "pass_premium" },
  { id: "outfit.wake_bosun", slot: "outfit", name: "Wake Bosun's Coat", pearls: 0, tint: [0.2, 0.3, 0.42], exclusive: "pass_premium" },
  { id: "outfit.captain", slot: "outfit", name: "Captain's Coat", pearls: 0, tint: [0.32, 0.2, 0.14], exclusive: "starter_pack" },
  { id: "sail.canvas", slot: "sail", name: "Patched Canvas", pearls: 0, tint: [0.92, 0.88, 0.78] },
  { id: "sail.crimson", slot: "sail", name: "Crimson Sails", pearls: 200, tint: [0.7, 0.14, 0.14] },
  { id: "sail.midnight", slot: "sail", name: "Midnight Sails", pearls: 200, tint: [0.12, 0.14, 0.28] },
  { id: "sail.sunburst", slot: "sail", name: "Sunburst Sails", pearls: 0, tint: [0.96, 0.7, 0.2], exclusive: "pass_free" },
  { id: "sail.gullrock_gold", slot: "sail", name: "Gull Rock Gold", pearls: 0, tint: [0.95, 0.78, 0.3], exclusive: "voyage_three_star" },
  { id: "sail.wake_tattered", slot: "sail", name: "Mythos Wake Sails", pearls: 0, tint: [0.62, 0.66, 0.72], exclusive: "crew_bundle" },
  { id: "sail.tidewatch", slot: "sail", name: "Tidewatch Sails", pearls: 0, tint: [0.22, 0.56, 0.62], exclusive: "login_calendar" },
  { id: "skin.tidepuck.reef", slot: "companion_skin", name: "Reef Tide-Puck", pearls: 0, tint: [1, 1, 1] },
  { id: "skin.tidepuck.coral", slot: "companion_skin", name: "Coral Tide-Puck", pearls: 250, tint: [1, 0.55, 0.5] },
  { id: "skin.tidepuck.abyss", slot: "companion_skin", name: "Abyss Tide-Puck", pearls: 400, tint: [0.3, 0.3, 0.62] },
  { id: "skin.tidepuck.golden", slot: "companion_skin", name: "Golden Tide-Puck", pearls: 0, tint: [1, 0.82, 0.32], exclusive: "pass_premium" },
];

export const DEFAULT_EQUIPPED: Record<CosmeticSlot, string> = {
  outfit: "outfit.castaway",
  sail: "sail.canvas",
  companion_skin: "skin.tidepuck.reef",
};

export interface PlayProduct {
  /** Google Play Console in-app product id (Shane step: create these). */
  productId: string;
  name: string;
  kind: "consumable" | "one_time";
  audListPrice: string;
  pearls: number;
  cosmetics: string[];
  premiumPass?: boolean;
  gold?: number;
}

export const PASS_SEASON = "s1";

export const PLAY_PRODUCTS: readonly PlayProduct[] = [
  { productId: "iom_pearls_120", name: "Pouch of Pearls", kind: "consumable", audListPrice: "1.99", pearls: 120, cosmetics: [] },
  { productId: "iom_pearls_650", name: "Chest of Pearls", kind: "consumable", audListPrice: "9.99", pearls: 650, cosmetics: [] },
  { productId: "iom_pearls_1400", name: "Hoard of Pearls", kind: "consumable", audListPrice: "19.99", pearls: 1400, cosmetics: [] },
  { productId: "iom_starter_pack", name: "Castaway Starter Pack", kind: "one_time", audListPrice: "4.99", pearls: 300, cosmetics: ["outfit.captain", "skin.tidepuck.coral"], gold: 500 },
  { productId: "iom_scattered_crew_bundle", name: "Scattered Crew Bundle", kind: "one_time", audListPrice: "7.99", pearls: 250, cosmetics: ["outfit.wake_bosun", "sail.wake_tattered"] },
  { productId: "iom_pass_s1_premium", name: "Isles Pass: Season 1 Premium", kind: "one_time", audListPrice: "7.99", pearls: 0, cosmetics: [], premiumPass: true },
];

/** The premium track can also be unlocked for pearls. */
export const PREMIUM_PASS_PEARLS = 800;

export interface PassReward { gold?: number; pearls?: number; cosmetic?: string; boost?: BoostId }
export interface PassTier { tier: number; free: PassReward; premium: PassReward }

export const PASS_XP_PER_TIER = 100;
export const PASS_TIERS: readonly PassTier[] = Array.from({ length: 20 }, (_, i) => {
  const tier = i + 1;
  const free: PassReward = tier === 10 ? { cosmetic: "sail.sunburst" } : tier % 5 === 0 ? { boost: "haul_double" } : { gold: 40 + tier * 10 };
  const premium: PassReward = tier === 8 ? { cosmetic: "skin.tidepuck.golden" }
    : tier === 20 ? { cosmetic: "outfit.tidecaller" }
    : tier === 12 ? { cosmetic: "outfit.wake_bosun" }
    : tier % 4 === 0 ? { pearls: 60 } : { gold: 80 + tier * 20 };
  return { tier, free, premium };
});

/** Pass XP sources. Keys are idempotent per player and season. */
export const PASS_XP = { dailyObjective: 40, chapterStep: 30, loginDay: 20 } as const;

export type BoostId = "haul_double" | "pass_xp";
export const BOOSTS: Record<BoostId, { name: string; minutes: number }> = {
  haul_double: { name: "Double companion hauls", minutes: 20 },
  pass_xp: { name: "+50% Isles Pass XP", minutes: 30 },
};
export const AD_PLACEMENTS: Record<string, BoostId> = { "boost.haul": "haul_double", "boost.pass_xp": "pass_xp" };
export const AD_DAILY_CAP = 5;

export function cosmetic(id: string): Cosmetic | undefined {
  return COSMETICS.find((c) => c.id === id);
}
export function playProduct(id: string): PlayProduct | undefined {
  return PLAY_PRODUCTS.find((p) => p.productId === id);
}
export function passTier(xp: number): number {
  return Math.min(PASS_TIERS.length, Math.floor(Math.max(0, xp) / PASS_XP_PER_TIER));
}
