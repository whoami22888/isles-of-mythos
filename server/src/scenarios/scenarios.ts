/**
 * B-014 scenario library runtime contract.
 *
 * Owner decisions (2026-12-06, docs/content/B014_CONTRACT_DECISIONS.md):
 *  1. Item keys are canonical ResourceIds; there is no separate scenario item catalogue.
 *  2. Weather is the WEATHER_STATES enum; night is a DAY_PHASES value, not weather.
 *     weatherFor() is the deterministic server-side source both triggers and clients read.
 *  3. Unresolved next_event links are null until the follow-up scenario is authored.
 *  4. Debits fail, never clamp: a choice is unavailable unless the player holds the largest
 *     debit of every resource any of its outcomes can take, and applyOutcome() never goes negative.
 *
 * This module is pure (no I/O, no Math.random); callers pass state and a seeded roll in [0, 1).
 */
import rawLibrary from "./b014-scenario-library.json" with { type: "json" };
import { isResourceId, type ResourceId } from "../resource.js";

export const WEATHER_STATES = Object.freeze(["clear", "calm", "rain", "wind", "storm"] as const);
export type WeatherState = (typeof WEATHER_STATES)[number];
export const DAY_PHASES = Object.freeze(["day", "night"] as const);
export type DayPhase = (typeof DAY_PHASES)[number];
export const SCENARIO_ZONES = Object.freeze(["beach", "jungle", "cliff", "reef", "cave", "outpost", "sea", "isle"] as const);
export type ScenarioZone = (typeof SCENARIO_ZONES)[number];

export type ResourceDeltas = Partial<Record<ResourceId, number>>;

export interface ScenarioEffects {
  readonly items: ResourceDeltas;
  readonly hp: number;
  readonly morale: number;
  readonly rep: { readonly utc: number; readonly tideborn: number; readonly free: number };
  readonly pet_xp: number;
  readonly next_event: string | null;
}

export interface ScenarioOutcome { readonly chance: number; readonly text: string; readonly effects: ScenarioEffects }
export interface ScenarioChoice { readonly label: string; readonly outcomes: readonly ScenarioOutcome[] }
export interface ScenarioTrigger {
  readonly type: "random" | "time" | "location" | "action";
  readonly chance: number;
  readonly min_day: number;
  readonly camp_level: number;
  readonly needs_item: ResourceId | null;
  readonly weather: WeatherState | null;
  readonly phase: DayPhase | null;
}
export interface Scenario {
  readonly id: string;
  readonly category: string;
  readonly title: string;
  readonly zones: readonly ScenarioZone[];
  readonly trigger: ScenarioTrigger;
  readonly weight: number;
  readonly cooldown_s: number;
  readonly intro_lines: readonly string[];
  readonly choices: readonly ScenarioChoice[];
}

function fail(message: string): never {
  throw new Error(`B014_LIBRARY_INVALID: ${message}`);
}

function isOneOf<T extends string>(values: readonly T[], value: unknown): value is T {
  return typeof value === "string" && (values as readonly string[]).includes(value);
}

/** Parses and checks the library against decisions 1-4; throws on any contract violation. */
export function parseScenarioLibrary(input: unknown): readonly Scenario[] {
  if (!Array.isArray(input) || input.length === 0) fail("library must be a non-empty array");
  const ids = new Set<string>();
  for (const entry of input as Array<{ id?: unknown }>) {
    if (typeof entry?.id !== "string" || ids.has(entry.id)) fail(`missing or duplicate id ${String(entry?.id)}`);
    ids.add(entry.id);
  }
  return Object.freeze((input as Scenario[]).map((scenario) => {
    const { trigger } = scenario;
    if (trigger.weather !== null && !isOneOf(WEATHER_STATES, trigger.weather)) fail(`${scenario.id} weather ${String(trigger.weather)}`);
    if (trigger.phase !== null && !isOneOf(DAY_PHASES, trigger.phase)) fail(`${scenario.id} phase ${String(trigger.phase)}`);
    if (trigger.needs_item !== null && !isResourceId(trigger.needs_item)) fail(`${scenario.id} needs_item ${String(trigger.needs_item)}`);
    if (!scenario.zones.every((zone) => isOneOf(SCENARIO_ZONES, zone))) fail(`${scenario.id} zones`);
    for (const choice of scenario.choices) {
      const total = choice.outcomes.reduce((sum, outcome) => sum + outcome.chance, 0);
      if (Math.abs(total - 1) > 1e-9) fail(`${scenario.id} outcome chances sum to ${total}`);
      for (const outcome of choice.outcomes) {
        for (const [key, delta] of Object.entries(outcome.effects.items)) {
          if (!isResourceId(key)) fail(`${scenario.id} item ${key} is not a ResourceId`);
          if (!Number.isInteger(delta) || delta === 0) fail(`${scenario.id} item ${key} delta ${String(delta)}`);
        }
        const next = outcome.effects.next_event;
        if (next !== null && !ids.has(next)) fail(`${scenario.id} next_event ${next} does not resolve`);
      }
    }
    return scenario;
  }));
}

export const SCENARIO_LIBRARY: readonly Scenario[] = parseScenarioLibrary(rawLibrary);
const SCENARIO_BY_ID = new Map(SCENARIO_LIBRARY.map((scenario) => [scenario.id, scenario]));

export function getScenario(id: string): Scenario | undefined {
  return SCENARIO_BY_ID.get(id);
}

/** FNV-1a 32-bit; deterministic so every server instance agrees on a player's weather. */
function hash32(text: string): number {
  let hash = 0x811c9dc5;
  for (let index = 0; index < text.length; index += 1) {
    hash ^= text.charCodeAt(index);
    hash = Math.imul(hash, 0x01000193) >>> 0;
  }
  return hash >>> 0;
}

export const WEATHER_WINDOW_MS = 30 * 60 * 1000;
const WEATHER_WEIGHTS: ReadonlyArray<readonly [WeatherState, number]> = [["clear", 40], ["calm", 20], ["rain", 20], ["wind", 14], ["storm", 6]];

/** Weather for a world seed at a time; constant inside each 30-minute window. */
export function weatherFor(worldSeed: string, atMs: number): WeatherState {
  const window = Math.floor(atMs / WEATHER_WINDOW_MS);
  let roll = hash32(`${worldSeed}:${window}`) % 100;
  for (const [state, weight] of WEATHER_WEIGHTS) {
    if (roll < weight) return state;
    roll -= weight;
  }
  return "clear";
}

export interface ScenarioContext {
  readonly zone: ScenarioZone;
  readonly day: number;
  readonly campLevel: number;
  readonly weather: WeatherState;
  readonly phase: DayPhase;
  readonly inventory: ResourceDeltas;
  readonly nowMs: number;
  /** Last time each scenario id was offered to this player (epoch ms). */
  readonly lastSeenMs: Readonly<Record<string, number>>;
}

export function isScenarioEligible(scenario: Scenario, context: ScenarioContext): boolean {
  const { trigger } = scenario;
  if (!scenario.zones.includes(context.zone)) return false;
  if (context.day < trigger.min_day || context.campLevel < trigger.camp_level) return false;
  if (trigger.weather !== null && trigger.weather !== context.weather) return false;
  if (trigger.phase !== null && trigger.phase !== context.phase) return false;
  if (trigger.needs_item !== null && (context.inventory[trigger.needs_item] ?? 0) <= 0) return false;
  const last = context.lastSeenMs[scenario.id];
  return last === undefined || context.nowMs - last >= scenario.cooldown_s * 1000;
}

/** Weighted pick (weight x trigger chance) among eligible scenarios; roll in [0, 1). */
export function pickScenario(context: ScenarioContext, roll: number, library: readonly Scenario[] = SCENARIO_LIBRARY): Scenario | null {
  if (!(roll >= 0 && roll < 1)) throw new RangeError("roll must be in [0, 1)");
  const eligible = library.filter((scenario) => isScenarioEligible(scenario, context));
  const total = eligible.reduce((sum, scenario) => sum + scenario.weight * scenario.trigger.chance, 0);
  if (total <= 0) return null;
  let target = roll * total;
  for (const scenario of eligible) {
    target -= scenario.weight * scenario.trigger.chance;
    if (target < 0) return scenario;
  }
  return eligible[eligible.length - 1] ?? null;
}

/** Largest amount of each resource any outcome of the choice can debit (decision 4). */
export function choiceCost(choice: ScenarioChoice): ResourceDeltas {
  const cost: ResourceDeltas = {};
  for (const outcome of choice.outcomes) {
    for (const [key, delta] of Object.entries(outcome.effects.items) as Array<[ResourceId, number]>) {
      if (delta < 0) cost[key] = Math.max(cost[key] ?? 0, -delta);
    }
  }
  return cost;
}

export function isChoiceAvailable(choice: ScenarioChoice, inventory: ResourceDeltas): boolean {
  return (Object.entries(choiceCost(choice)) as Array<[ResourceId, number]>).every(([key, need]) => (inventory[key] ?? 0) >= need);
}

export function pickOutcome(choice: ScenarioChoice, roll: number): ScenarioOutcome {
  if (!(roll >= 0 && roll < 1)) throw new RangeError("roll must be in [0, 1)");
  let target = roll;
  for (const outcome of choice.outcomes) {
    target -= outcome.chance;
    if (target < 0) return outcome;
  }
  return choice.outcomes[choice.outcomes.length - 1];
}

/** Applies outcome resource deltas; throws SCENARIO_INSUFFICIENT_RESOURCES instead of clamping. */
export function applyOutcome(inventory: ResourceDeltas, effects: ScenarioEffects): ResourceDeltas {
  const next: ResourceDeltas = { ...inventory };
  for (const [key, delta] of Object.entries(effects.items) as Array<[ResourceId, number]>) {
    const value = (next[key] ?? 0) + delta;
    if (value < 0) throw new Error("SCENARIO_INSUFFICIENT_RESOURCES");
    next[key] = value;
  }
  return next;
}
