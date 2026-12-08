/**
 * AI Warden detection rules (pure functions, no I/O).
 *
 * Two kinds of evidence feed a player's score:
 * - rule-based: hard limits no honest player can reach (speed/teleport evidence,
 *   duplicate requests, impossible voyage times, tampered or modded clients,
 *   wallet/inventory above absolute caps);
 * - statistical: robust z-scores (median / MAD) of gain rates and holdings
 *   against the live population, so the bar moves with the economy.
 *
 * Each signal has a weight; the score is the time-decayed sum (half-life 24 h),
 * capped at 100. Thresholds map the score to a status. The Warden only applies
 * the reversible mitigations automatically (watch, shadow-limit, quarantine);
 * bans and rollbacks are admin decisions.
 */

export type Severity = "LOW" | "MEDIUM" | "HIGH" | "CRITICAL";
export type WardenStatus = "clear" | "watch" | "shadow_limited" | "quarantined" | "banned";

export const RULES = {
  GAIN_RATE_CAP: { severity: "HIGH", weight: 35, note: "Currency or XP gained faster than any legitimate source allows" },
  GAIN_RATE_OUTLIER: { severity: "MEDIUM", weight: 20, note: "Gain rate is a statistical outlier against the population" },
  HOARD_CAP: { severity: "HIGH", weight: 30, note: "Holdings above the absolute cap" },
  HOARD_OUTLIER: { severity: "LOW", weight: 10, note: "Holdings are a statistical outlier against the population" },
  SPEED_TELEPORT: { severity: "HIGH", weight: 25, note: "Server rejected impossible movement (speed hack / teleport)" },
  DUPLICATE_EXPLOIT: { severity: "HIGH", weight: 30, note: "Repeated duplicate or rejected inventory mutations" },
  VOYAGE_SCRIPTED: { severity: "MEDIUM", weight: 20, note: "Timed runs are machine-identical or pinned to the floor" },
  CLIENT_TAMPER: { severity: "CRITICAL", weight: 60, note: "Client build hash does not match a released build" },
  MODDED_CLIENT: { severity: "CRITICAL", weight: 60, note: "Client package or signing certificate is not ours" },
  DEBUGGER_ATTACHED: { severity: "MEDIUM", weight: 15, note: "Release client reported a debugger" },
} as const satisfies Record<string, { severity: Severity; weight: number; note: string }>;
export type RuleId = keyof typeof RULES;

/** Absolute limits (per hour for rates). Tuned above the best honest play in the live economy. */
export const LIMITS = {
  goldPerHour: 60_000,
  pearlsPerHour: 1_500,
  xpPerHour: 40_000,
  gold: 5_000_000,
  itemQuantity: 50_000,
  /** Robust z above which a rate / holding is an outlier. */
  rateZ: 8,
  holdZ: 10,
  /** Statistics need a real population. */
  minPopulation: 20,
  /** Snapshots closer than this are not used for rates. */
  minIntervalMinutes: 10,
};

export const THRESHOLDS = { watch: 30, shadow: 60, quarantine: 85 };
export const HALF_LIFE_HOURS = 24;

export function median(values: number[]): number {
  if (values.length === 0) return 0;
  const s = [...values].sort((a, b) => a - b);
  const m = Math.floor(s.length / 2);
  return s.length % 2 ? s[m] : (s[m - 1] + s[m]) / 2;
}

/** Robust z-score: (x - median) / (1.4826 * MAD). Infinity when the population has no spread and x is above it. */
export function robustZ(population: number[], x: number): number {
  const med = median(population);
  const mad = median(population.map((v) => Math.abs(v - med))) * 1.4826;
  if (mad === 0) return x > med ? Number.POSITIVE_INFINITY : 0;
  return (x - med) / mad;
}

export interface Signal { rule: RuleId; weight: number; createdAt: Date }

/** Time-decayed score, 0..100. */
export function score(signals: Signal[], now: Date): number {
  let total = 0;
  for (const s of signals) {
    const ageHours = Math.max(0, (now.getTime() - s.createdAt.getTime()) / 3_600_000);
    total += s.weight * 0.5 ** (ageHours / HALF_LIFE_HOURS);
  }
  return Math.min(100, Math.round(total * 10) / 10);
}

const ORDER: WardenStatus[] = ["clear", "watch", "shadow_limited", "quarantined", "banned"];

/**
 * Status the Warden may set on its own. It only escalates the reversible
 * mitigations; it never bans, and it only lowers "watch" back to "clear"
 * (shadow-limit and quarantine are cleared by an admin after review).
 */
export function autoStatus(current: WardenStatus, value: number, critical: boolean): WardenStatus {
  if (current === "banned") return current;
  let target: WardenStatus = "clear";
  if (value >= THRESHOLDS.quarantine || critical) target = "quarantined";
  else if (value >= THRESHOLDS.shadow) target = "shadow_limited";
  else if (value >= THRESHOLDS.watch) target = "watch";
  if (ORDER.indexOf(target) > ORDER.indexOf(current)) return target;
  if (current === "watch" && target === "clear") return "clear";
  return current;
}

export interface Snapshot { gold: number; pearls: number; xp: number; items: number; takenAt: Date }

/** Per-hour gains between two snapshots; null when they are too close together. */
export function gainRates(prev: Snapshot, next: Snapshot, purchasedPearls = 0): { gold: number; pearls: number; xp: number; hours: number } | null {
  const hours = (next.takenAt.getTime() - prev.takenAt.getTime()) / 3_600_000;
  if (hours * 60 < LIMITS.minIntervalMinutes) return null;
  return {
    gold: Math.max(0, next.gold - prev.gold) / hours,
    pearls: Math.max(0, next.pearls - prev.pearls - purchasedPearls) / hours,
    xp: Math.max(0, next.xp - prev.xp) / hours,
    hours,
  };
}

/** `daily`: state-like evidence (balances, holdings) counts once per day, not per scan. */
export interface Finding { rule: RuleId; evidence: Record<string, number | string | boolean>; dedupe?: string; daily?: boolean }

/** Bigint column text to a float for statistics only (never written back to balances). */
export function toStat(value: string | number | null | undefined): number {
  const n = typeof value === "number" ? value : Number.parseFloat(String(value ?? "0"));
  return Number.isFinite(n) ? n : 0;
}

/** Rate rules for one player against the population's rates. */
export function rateFindings(rate: { gold: number; pearls: number; xp: number; hours: number }, population: { gold: number[]; pearls: number[]; xp: number[] }): Finding[] {
  const out: Finding[] = [];
  const caps = { gold: LIMITS.goldPerHour, pearls: LIMITS.pearlsPerHour, xp: LIMITS.xpPerHour } as const;
  for (const key of ["gold", "pearls", "xp"] as const) {
    const value = Math.round(rate[key]);
    // Gold moves between players (trades, auctions, guild bank, mail), so a
    // gold jump is only a daily review flag, never an automatic escalation.
    if (key === "gold" && value > caps.gold) {
      out.push({ rule: "GAIN_RATE_OUTLIER", daily: true, evidence: { metric: key, perHour: value, cap: caps[key], transferable: true, hours: Math.round(rate.hours * 100) / 100 } });
      continue;
    }
    if (value > caps[key]) {
      out.push({ rule: "GAIN_RATE_CAP", evidence: { metric: key, perHour: value, cap: caps[key], hours: Math.round(rate.hours * 100) / 100 } });
      continue;
    }
    if (population[key].length >= LIMITS.minPopulation && value > 0) {
      const z = robustZ(population[key], value);
      if (z > LIMITS.rateZ) out.push({ rule: "GAIN_RATE_OUTLIER", daily: key === "gold", evidence: { metric: key, perHour: value, z: Number.isFinite(z) ? Math.round(z * 10) / 10 : "inf", median: median(population[key]) } });
    }
  }
  return out;
}

/** Holding rules: absolute caps, then population outliers. */
export function hoardFindings(holding: { gold: number; items: number; inventory: Record<string, number> }, population: { gold: number[]; items: number[] }): Finding[] {
  const out: Finding[] = [];
  if (holding.gold > LIMITS.gold) out.push({ rule: "HOARD_CAP", daily: true, evidence: { metric: "gold", value: holding.gold, cap: LIMITS.gold } });
  for (const [item, qty] of Object.entries(holding.inventory)) {
    if (qty > LIMITS.itemQuantity) out.push({ rule: "HOARD_CAP", daily: true, evidence: { metric: "item", item: item.slice(0, 64), value: qty, cap: LIMITS.itemQuantity } });
    if (qty < 0) out.push({ rule: "DUPLICATE_EXPLOIT", evidence: { metric: "negative_item", item: item.slice(0, 64), value: qty } });
  }
  if (out.length === 0 && population.gold.length >= LIMITS.minPopulation) {
    for (const key of ["gold", "items"] as const) {
      const z = robustZ(population[key], holding[key]);
      if (z > LIMITS.holdZ && holding[key] > 10 * Math.max(1, median(population[key]))) {
        out.push({ rule: "HOARD_OUTLIER", daily: true, evidence: { metric: key, value: holding[key], z: Number.isFinite(z) ? Math.round(z * 10) / 10 : "inf" } });
      }
    }
  }
  return out;
}

/** Timed runs: at least 4 runs that are identical to 10 ms, or all within 1 s of the floor. */
export function voyageFindings(runs: number[], floor: number): Finding[] {
  if (runs.length < 4) return [];
  const rounded = new Map<number, number>();
  for (const r of runs) rounded.set(Math.round(r * 100), (rounded.get(Math.round(r * 100)) ?? 0) + 1);
  const repeats = Math.max(...rounded.values());
  if (repeats >= 4) return [{ rule: "VOYAGE_SCRIPTED", evidence: { runs: runs.length, identical: repeats } }];
  if (runs.every((r) => r - floor < 1)) return [{ rule: "VOYAGE_SCRIPTED", evidence: { runs: runs.length, atFloor: true, floor } }];
  return [];
}

/** Anti-cheat evidence counts (since the last scan) mapped to Warden rules. */
export function evidenceFindings(counts: Record<string, number>): Finding[] {
  const out: Finding[] = [];
  const movement = (counts.IMPOSSIBLE_MOVEMENT ?? 0) + (counts.MOVEMENT_RATE_LIMIT ?? 0);
  if (movement >= 3) out.push({ rule: "SPEED_TELEPORT", evidence: { events: movement } });
  const dupes = (counts.REQUEST_DUPLICATION ?? 0) + (counts.INVENTORY_MUTATION_REJECTED ?? 0);
  if (dupes >= 3) out.push({ rule: "DUPLICATE_EXPLOIT", evidence: { events: dupes } });
  return out;
}

export interface Attestation { buildId: string; packageName: string; platform: string; contentHash?: string; signingCertSha256?: string; debugger?: boolean }
export interface IntegrityPolicy { packageName: string; buildHashes: Map<string, string>; certs: Set<string> }

/**
 * Compares what the client reported with the release manifest. Empty policy
 * parts mean "not configured" (verdict "unverified", no signal). A determined
 * modder can lie in this report; it catches repackaged / patched APKs that do
 * not, and Play Integrity verdicts can be added to the same rules later.
 */
export function attestationFindings(a: Attestation, policy: IntegrityPolicy): { verdict: "ok" | "unverified" | "mismatch"; findings: Finding[] } {
  const findings: Finding[] = [];
  if (a.platform === "android" && a.packageName !== policy.packageName) {
    findings.push({ rule: "MODDED_CLIENT", evidence: { packageName: a.packageName.slice(0, 128) } });
  }
  if (policy.certs.size > 0 && a.platform === "android") {
    if (!a.signingCertSha256 || !policy.certs.has(a.signingCertSha256.toLowerCase().replace(/:/g, ""))) {
      findings.push({ rule: "MODDED_CLIENT", evidence: { signingCert: (a.signingCertSha256 ?? "missing").slice(0, 64) } });
    }
  }
  let checked = policy.certs.size > 0;
  const expected = policy.buildHashes.get(a.buildId);
  if (expected) {
    checked = true;
    if ((a.contentHash ?? "").toLowerCase() !== expected) findings.push({ rule: "CLIENT_TAMPER", evidence: { buildId: a.buildId.slice(0, 64), contentHash: (a.contentHash ?? "missing").slice(0, 64) } });
  } else if (policy.buildHashes.size > 0) {
    checked = true;
    findings.push({ rule: "CLIENT_TAMPER", evidence: { buildId: a.buildId.slice(0, 64), unknownBuild: true } });
  }
  if (a.debugger) findings.push({ rule: "DEBUGGER_ATTACHED", evidence: { buildId: a.buildId.slice(0, 64) } });
  const verdict = findings.some((f) => f.rule !== "DEBUGGER_ATTACHED") ? "mismatch" : checked ? "ok" : "unverified";
  return { verdict, findings };
}

/** Parses WARDEN_BUILD_HASHES ("buildId=sha256,buildId=sha256"). */
export function parseBuildHashes(raw: string | undefined): Map<string, string> {
  const out = new Map<string, string>();
  for (const part of (raw ?? "").split(",")) {
    const [id, hash] = part.split("=").map((s) => s.trim());
    if (id && /^[0-9a-f]{64}$/i.test(hash ?? "")) out.set(id, hash.toLowerCase());
  }
  return out;
}

export function parseCerts(raw: string | undefined): Set<string> {
  return new Set((raw ?? "").split(",").map((s) => s.trim().toLowerCase().replace(/:/g, "")).filter((s) => /^[0-9a-f]{64}$/.test(s)));
}
