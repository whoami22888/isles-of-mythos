import { describe, expect, it } from "vitest";
import { DEFAULT_GAME_SETTINGS, validateGameSettings } from "./game-settings.js";
import { happinessScore, HAPPINESS_WEIGHTS } from "./stats.js";
import { setupTokenMatches } from "./admin-store.js";

describe("admin game settings validation", () => {
  it("merges a partial patch over the base and keeps other values", () => {
    const r = validateGameSettings({ ai: { creatureAggroMultiplier: 1.5 } });
    expect(r.ok).toBe(true);
    if (!r.ok) return;
    expect(r.settings.ai.creatureAggroMultiplier).toBe(1.5);
    expect(r.settings.ai.creatureAttackMultiplier).toBe(1);
    expect(r.settings.worldEvents).toEqual(DEFAULT_GAME_SETTINGS.worldEvents);
  });

  it("rejects unknown keys, prototype keys, wrong types and out-of-range values", () => {
    const bad = validateGameSettings(JSON.parse('{"__proto__":{"x":1},"economy":{"gatherYieldMultiplier":99,"bogus":1},"maintenanceMode":"yes","ai":{"creatureAggroMultiplier":"2"}}'));
    expect(bad.ok).toBe(false);
    if (bad.ok) return;
    expect(bad.errors).toEqual(expect.arrayContaining([
      "unknown setting __proto__",
      "economy.gatherYieldMultiplier must be between 0.5 and 5",
      "unknown setting economy.bogus",
      "maintenanceMode must be true or false",
      "ai.creatureAggroMultiplier must be a number",
    ]));
    expect(validateGameSettings([]).ok).toBe(false);
    expect(validateGameSettings({ worldEvents: { spawnIntervalMinutes: Number.NaN } }).ok).toBe(false);
  });

  it("does not mutate the defaults", () => {
    validateGameSettings({ economy: { gatherYieldMultiplier: 3 } });
    expect(DEFAULT_GAME_SETTINGS.economy.gatherYieldMultiplier).toBe(1);
  });
});

describe("happiness score", () => {
  const base = {
    d1: { cohort: 100, retained: 40, rate: 0.4 }, d7: { cohort: 100, retained: 15, rate: 0.15 },
    medianSessionMinutes: 15, dau: 20, mau: 100,
    churn: { priorActive: 100, churned: 0, rate: 0 }, http: { total: 1000, serverErrors: 0 },
  };
  it("is 100 when every component hits target", () => {
    expect(happinessScore(base).score).toBe(100);
  });
  it("weights components as documented", () => {
    expect(Object.values(HAPPINESS_WEIGHTS).reduce((a, b) => a + b, 0)).toBeCloseTo(1);
    // D1 at half target drops 0.25 * 0.5 = 12.5 points.
    expect(happinessScore({ ...base, d1: { cohort: 100, retained: 20, rate: 0.2 } }).score).toBe(87.5);
    // 5% server errors zeroes stability (10 points).
    expect(happinessScore({ ...base, http: { total: 100, serverErrors: 5 } }).score).toBe(90);
  });
  it("skips small samples and renormalises; null when nothing is usable", () => {
    const sparse = happinessScore({ ...base, d1: { cohort: 3, retained: 0, rate: 0 }, d7: { cohort: 0, retained: 0, rate: null } });
    expect(sparse.components.d1).toBeNull();
    expect(sparse.score).toBe(100);
    const none = happinessScore({ d1: { cohort: 0, retained: 0, rate: null }, d7: { cohort: 0, retained: 0, rate: null }, medianSessionMinutes: null, dau: 0, mau: 0, churn: { priorActive: 0, churned: 0, rate: null }, http: { total: 0, serverErrors: 0 } });
    expect(none.score).toBeNull();
  });
});

describe("setup token comparison", () => {
  it("only matches the exact configured token and never matches when unset", () => {
    const token = "x".repeat(40);
    expect(setupTokenMatches(token, token)).toBe(true);
    expect(setupTokenMatches(token + "y", token)).toBe(false);
    expect(setupTokenMatches("", null)).toBe(false);
    expect(setupTokenMatches(token, null)).toBe(false);
  });
});
