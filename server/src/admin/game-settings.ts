import { RemoteConfig } from "../config/remote_config.js";

/**
 * Live-tunable game settings (t275u). Every knob here is read by real server code:
 *  - maintenanceMode            -> app.ts gameplay gate (non-admin gameplay writes + socket auth)
 *  - economy.gatherYieldMultiplier -> resource-gathering.ts RESOURCE_YIELDS quantity
 *  - worldEvents.enabled / spawnIntervalMinutes -> world-events.ts spawn loop
 *  - ai.creatureAggroMultiplier / creatureAttackMultiplier -> combat.ts createCombatTarget
 *  - ai.invasionAggroMultiplier -> invasion.ts wave aggro_range
 *  - store.passXpMultiplier      -> storefront/store.ts addPassXp (live pass-XP event)
 *  - store.adRewardsEnabled      -> storefront/routes.ts /ads/reward + AdMob SSV grant
 *  - store.featuredOffersEnabled -> storefront/routes.ts /store/catalog lists the one-time bundles
 *  - scenarioDirector.*         -> STORED ONLY: the B-014 scenario director is not wired
 *                                  into live play yet; the panel labels it inactive.
 */
export interface GameSettings {
  maintenanceMode: boolean;
  economy: { gatherYieldMultiplier: number };
  worldEvents: { enabled: boolean; spawnIntervalMinutes: number };
  ai: { creatureAggroMultiplier: number; creatureAttackMultiplier: number; invasionAggroMultiplier: number };
  scenarioDirector: { enabled: boolean; frequencyMultiplier: number };
  store: { passXpMultiplier: number; adRewardsEnabled: boolean; featuredOffersEnabled: boolean };
}

export const DEFAULT_GAME_SETTINGS: GameSettings = Object.freeze({
  maintenanceMode: false,
  economy: { gatherYieldMultiplier: 1 },
  worldEvents: { enabled: true, spawnIntervalMinutes: 10 },
  ai: { creatureAggroMultiplier: 1, creatureAttackMultiplier: 1, invasionAggroMultiplier: 1 },
  scenarioDirector: { enabled: false, frequencyMultiplier: 1 },
  store: { passXpMultiplier: 1, adRewardsEnabled: true, featuredOffersEnabled: true },
});

type Rule = { kind: "boolean" } | { kind: "number"; min: number; max: number };
/** Per-group validation rules; top-level maintenanceMode is a plain boolean. */
export const GAME_SETTING_RULES: Record<string, Record<string, Rule>> = {
  economy: { gatherYieldMultiplier: { kind: "number", min: 0.5, max: 5 } },
  worldEvents: { enabled: { kind: "boolean" }, spawnIntervalMinutes: { kind: "number", min: 1, max: 240 } },
  ai: {
    creatureAggroMultiplier: { kind: "number", min: 0.25, max: 3 },
    creatureAttackMultiplier: { kind: "number", min: 0.25, max: 3 },
    invasionAggroMultiplier: { kind: "number", min: 0.25, max: 3 },
  },
  scenarioDirector: { enabled: { kind: "boolean" }, frequencyMultiplier: { kind: "number", min: 0, max: 5 } },
  store: { passXpMultiplier: { kind: "number", min: 1, max: 3 }, adRewardsEnabled: { kind: "boolean" }, featuredOffersEnabled: { kind: "boolean" } },
};

function checkValue(path: string, rule: Rule, value: unknown, errors: string[]): void {
  if (rule.kind === "boolean") {
    if (typeof value !== "boolean") errors.push(path + " must be true or false");
    return;
  }
  if (typeof value !== "number" || !Number.isFinite(value)) errors.push(path + " must be a number");
  else if (value < rule.min || value > rule.max) errors.push(path + " must be between " + rule.min + " and " + rule.max);
}

/** Merge a partial patch over `base` and validate strictly (unknown keys rejected). */
export function validateGameSettings(patch: unknown, base: GameSettings = DEFAULT_GAME_SETTINGS):
  { ok: true; settings: GameSettings } | { ok: false; errors: string[] } {
  const errors: string[] = [];
  if (typeof patch !== "object" || patch === null || Array.isArray(patch)) return { ok: false, errors: ["settings must be an object"] };
  const next = structuredClone(base) as unknown as Record<string, unknown>;
  for (const [key, value] of Object.entries(patch as Record<string, unknown>)) {
    if (key === "maintenanceMode") {
      checkValue(key, { kind: "boolean" }, value, errors);
      next[key] = value;
      continue;
    }
    const group = Object.hasOwn(GAME_SETTING_RULES, key) ? GAME_SETTING_RULES[key] : undefined;
    if (!group) { errors.push("unknown setting " + key); continue; }
    if (typeof value !== "object" || value === null || Array.isArray(value)) { errors.push(key + " must be an object"); continue; }
    const target = next[key] as Record<string, unknown>;
    for (const [field, fieldValue] of Object.entries(value as Record<string, unknown>)) {
      const rule = Object.hasOwn(group, field) ? group[field] : undefined;
      if (!rule) { errors.push("unknown setting " + key + "." + field); continue; }
      checkValue(key + "." + field, rule, fieldValue, errors);
      target[field] = fieldValue;
    }
  }
  return errors.length ? { ok: false, errors } : { ok: true, settings: next as unknown as GameSettings };
}

// Process-wide live settings, held in the existing RemoteConfig balance sheet so
// every change bumps its version and callers only ever see deep copies.
const remote = new RemoteConfig();
let cached: GameSettings = structuredClone(DEFAULT_GAME_SETTINGS);
let dbVersion = 0;

function toSheet(s: GameSettings) {
  return {
    dropRates: { gatherYield: s.economy.gatherYieldMultiplier },
    prices: {},
    events: { maintenanceMode: s.maintenanceMode, worldEvents: s.worldEvents, ai: s.ai, scenarioDirector: s.scenarioDirector, store: s.store },
  };
}

/** Apply settings in this process. `version` is the game_config_versions row (0 = defaults). */
export function applyGameSettings(settings: GameSettings, version: number): void {
  remote.publish(toSheet(settings));
  cached = structuredClone(settings);
  dbVersion = version;
}

/** Synchronous read for hot paths; returns a frozen-by-convention copy reference (do not mutate). */
export function gameSettings(): Readonly<GameSettings> {
  return cached;
}

export function gameSettingsVersion(): { version: number; sheetVersion: number } {
  return { version: dbVersion, sheetVersion: remote.current().version };
}

export function resetGameSettingsForTests(): void {
  applyGameSettings(structuredClone(DEFAULT_GAME_SETTINGS), 0);
}
