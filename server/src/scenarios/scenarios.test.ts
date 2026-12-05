import { describe, expect, it } from "vitest";
import {
  SCENARIO_LIBRARY, WEATHER_STATES, applyOutcome, choiceCost, getScenario, isChoiceAvailable,
  isScenarioEligible, parseScenarioLibrary, pickOutcome, pickScenario, weatherFor,
  type ScenarioContext,
} from "./scenarios.js";
import { isResourceId } from "../resource.js";

const base: ScenarioContext = {
  zone: "beach", day: 200, campLevel: 10, weather: "clear", phase: "day",
  inventory: {}, nowMs: 1_000_000_000, lastSeenMs: {},
};

describe("B-014 scenario library contract", () => {
  it("loads all 150 scenarios with canonical ResourceIds only (decision 1)", () => {
    expect(SCENARIO_LIBRARY).toHaveLength(150);
    for (const scenario of SCENARIO_LIBRARY) {
      for (const choice of scenario.choices) {
        for (const outcome of choice.outcomes) {
          for (const key of Object.keys(outcome.effects.items)) expect(isResourceId(key), `${scenario.id} ${key}`).toBe(true);
        }
      }
    }
  });

  it("uses only approved weather and phase values (decision 2)", () => {
    for (const scenario of SCENARIO_LIBRARY) {
      if (scenario.trigger.weather !== null) expect(WEATHER_STATES).toContain(scenario.trigger.weather);
      if (scenario.trigger.phase !== null) expect(["day", "night"]).toContain(scenario.trigger.phase);
    }
    expect(SCENARIO_LIBRARY.some((scenario) => scenario.trigger.phase === "night")).toBe(true);
  });

  it("has no dangling next_event links (decision 3)", () => {
    for (const scenario of SCENARIO_LIBRARY) {
      for (const choice of scenario.choices) {
        for (const outcome of choice.outcomes) {
          const next = outcome.effects.next_event;
          if (next !== null) expect(getScenario(next), `${scenario.id} -> ${next}`).toBeDefined();
        }
      }
    }
  });

  it("rejects libraries that break the contract instead of aliasing", () => {
    const bad = structuredClone(SCENARIO_LIBRARY[0]) as unknown as { choices: Array<{ outcomes: Array<{ effects: { items: Record<string, number>; next_event: string | null } }> }>; trigger: { weather: string | null } };
    bad.choices[0].outcomes[0].effects.items = { timber: 2 };
    expect(() => parseScenarioLibrary([bad])).toThrow(/timber is not a ResourceId/);
    const badWeather = structuredClone(SCENARIO_LIBRARY[0]) as unknown as { trigger: { weather: string } };
    badWeather.trigger.weather = "hail";
    expect(() => parseScenarioLibrary([badWeather])).toThrow(/weather hail/);
    const dangling = structuredClone(SCENARIO_LIBRARY[0]) as unknown as typeof bad;
    dangling.choices[0].outcomes[0].effects.next_event = "rescue_contact";
    expect(() => parseScenarioLibrary([dangling])).toThrow(/does not resolve/);
  });
});

describe("B-014 debit semantics (decision 4: fail, never clamp)", () => {
  const debitChoice = SCENARIO_LIBRARY.flatMap((scenario) => scenario.choices)
    .find((choice) => Object.keys(choiceCost(choice)).length > 0)!;

  it("computes the worst-case debit across outcomes and hides the choice when short", () => {
    expect(debitChoice).toBeDefined();
    const cost = choiceCost(debitChoice);
    const [key, need] = Object.entries(cost)[0] as [keyof typeof cost, number];
    expect(need).toBeGreaterThan(0);
    expect(isChoiceAvailable(debitChoice, { [key]: need - 1 })).toBe(false);
    expect(isChoiceAvailable(debitChoice, { ...cost })).toBe(true);
  });

  it("never drives a resource negative", () => {
    const effects = { items: { "resource.wood": -3 }, hp: 0, morale: 0, rep: { utc: 0, tideborn: 0, free: 0 }, pet_xp: 0, next_event: null };
    expect(() => applyOutcome({ "resource.wood": 2 }, effects)).toThrow("SCENARIO_INSUFFICIENT_RESOURCES");
    expect(applyOutcome({ "resource.wood": 3, "resource.food": 1 }, effects)).toEqual({ "resource.wood": 0, "resource.food": 1 });
  });

  it("every outcome of an available choice can be applied", () => {
    for (const scenario of SCENARIO_LIBRARY) {
      for (const choice of scenario.choices) {
        const inventory = choiceCost(choice);
        for (const outcome of choice.outcomes) expect(() => applyOutcome(inventory, outcome.effects)).not.toThrow();
      }
    }
  });
});

describe("B-014 selection", () => {
  it("weather is deterministic per world seed and window and covers the enum", () => {
    expect(weatherFor("seed-a", 12345)).toBe(weatherFor("seed-a", 12345));
    const seen = new Set(Array.from({ length: 500 }, (_, index) => weatherFor("seed-a", index * 30 * 60 * 1000)));
    expect([...seen].sort()).toEqual([...WEATHER_STATES].sort());
  });

  it("filters by zone, day, camp level, weather, phase and cooldown", () => {
    const stormy = SCENARIO_LIBRARY.find((scenario) => scenario.trigger.weather === "storm")!;
    const context: ScenarioContext = { ...base, zone: stormy.zones[0], weather: "storm" };
    expect(isScenarioEligible(stormy, context)).toBe(true);
    expect(isScenarioEligible(stormy, { ...context, weather: "clear" })).toBe(false);
    expect(isScenarioEligible(stormy, { ...context, day: stormy.trigger.min_day - 1 })).toBe(false);
    expect(isScenarioEligible(stormy, { ...context, lastSeenMs: { [stormy.id]: context.nowMs - 1000 } })).toBe(false);
    const night = SCENARIO_LIBRARY.find((scenario) => scenario.trigger.phase === "night")!;
    expect(isScenarioEligible(night, { ...base, zone: night.zones[0], weather: night.trigger.weather ?? "clear", phase: "day" })).toBe(false);
  });

  it("picks deterministically from a roll and returns null when nothing is eligible", () => {
    const first = pickScenario(base, 0.25);
    expect(first).not.toBeNull();
    expect(pickScenario(base, 0.25)).toBe(first);
    expect(pickScenario({ ...base, day: 0 }, 0.5)).toBeNull();
    expect(() => pickScenario(base, 1)).toThrow(RangeError);
  });

  it("picks outcomes by cumulative chance", () => {
    const choice = (SCENARIO_LIBRARY[0]).choices[0];
    expect(pickOutcome(choice, 0)).toBe(choice.outcomes[0]);
    expect(pickOutcome(choice, 0.999999)).toBe(choice.outcomes[choice.outcomes.length - 1]);
  });
});
