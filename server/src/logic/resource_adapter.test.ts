import { describe, expect, it } from "vitest";
import { MAX_WOOD_SPAWN_BONUS, resourceRatios, woodSpawnBonus } from "./resource_adapter.js";

describe("dynamic resource adapter", () => {
  it("boosts wood node spawns by up to 35% when steel is 90% and wood is 2%", () => {
    const bonus = woodSpawnBonus({ wood: 2, steel: 90, other: 8 });
    expect(bonus).toBeGreaterThan(0);
    expect(bonus).toBeLessThanOrEqual(MAX_WOOD_SPAWN_BONUS);
    expect(bonus).toBeCloseTo(MAX_WOOD_SPAWN_BONUS * ((0.05 - 0.02) / 0.05));
  });

  it("does not boost a balanced inventory", () => {
    expect(woodSpawnBonus({ wood: 40, steel: 40, other: 20 })).toBe(0);
  });

  it("derives ratios from clamped counts so negative inputs cannot produce negative ratios", () => {
    expect(resourceRatios({ wood: -10, steel: 90, other: 10 })).toEqual({ wood: 0, steel: 0.9, total: 100 });
    expect(resourceRatios({ wood: 50, steel: -50 })).toEqual({ wood: 1, steel: 0, total: 50 });
    expect(resourceRatios({ wood: -1, steel: -1 })).toEqual({ wood: 0, steel: 0, total: 0 });
  });
});
