import { AD_DAILY_CAP, AD_PLACEMENTS, BOOSTS, COSMETICS, DEFAULT_EQUIPPED, PASS_SEASON, PASS_TIERS, PASS_XP, PASS_XP_PER_TIER, PLAY_PRODUCTS, PREMIUM_PASS_PEARLS } from "./catalog.js";

/** Canonical JSON the Godot client ships (client-godot/data/store_catalog.json). */
export function storeCatalogJson(): string {
  return `${JSON.stringify({
    products: PLAY_PRODUCTS, cosmetics: COSMETICS, defaultEquipped: DEFAULT_EQUIPPED, premiumPassPearls: PREMIUM_PASS_PEARLS,
    pass: { season: PASS_SEASON, xpPerTier: PASS_XP_PER_TIER, xp: PASS_XP, tiers: PASS_TIERS },
    boosts: BOOSTS, adPlacements: AD_PLACEMENTS, adDailyCap: AD_DAILY_CAP,
  }, null, 1)}\n`;
}
