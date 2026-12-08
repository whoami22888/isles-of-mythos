import { describe, expect, it } from "vitest";
import {
  LIMITS, THRESHOLDS, attestationFindings, autoStatus, evidenceFindings, gainRates, hoardFindings, median, parseBuildHashes, parseCerts,
  rateFindings, robustZ, score, voyageFindings,
} from "./rules.js";

const H = 3_600_000;
const t0 = new Date(Date.UTC(2026, 11, 8, 0));
const at = (hours: number) => new Date(t0.getTime() + hours * H);
const population = (n: number, base: number, spread: number) => Array.from({ length: n }, (_, i) => base + (i % 7) * spread);

describe("Warden statistics", () => {
  it("uses median / MAD so one whale does not move the bar", () => {
    expect(median([5, 1, 3])).toBe(3);
    expect(median([4, 1, 3, 2])).toBe(2.5);
    const pop = population(40, 1000, 50);
    expect(robustZ(pop, 1100)).toBeLessThan(2);
    expect(robustZ([...pop, 10_000_000], 50_000)).toBeGreaterThan(LIMITS.rateZ);
    expect(robustZ([7, 7, 7], 7)).toBe(0);
    expect(robustZ([7, 7, 7], 8)).toBe(Number.POSITIVE_INFINITY);
  });

  it("decays the score with a 24 h half-life and caps it at 100", () => {
    expect(score([{ rule: "SPEED_TELEPORT", weight: 40, createdAt: t0 }], t0)).toBe(40);
    expect(score([{ rule: "SPEED_TELEPORT", weight: 40, createdAt: t0 }], at(24))).toBe(20);
    expect(score(Array.from({ length: 5 }, () => ({ rule: "CLIENT_TAMPER" as const, weight: 60, createdAt: t0 })), t0)).toBe(100);
  });

  it("only escalates on its own; never bans; clears watch when evidence decays", () => {
    expect(autoStatus("clear", THRESHOLDS.watch, false)).toBe("watch");
    expect(autoStatus("clear", THRESHOLDS.shadow, false)).toBe("shadow_limited");
    expect(autoStatus("watch", THRESHOLDS.quarantine, false)).toBe("quarantined");
    expect(autoStatus("clear", 5, true)).toBe("quarantined");
    expect(autoStatus("quarantined", 0, false)).toBe("quarantined");
    expect(autoStatus("shadow_limited", 0, false)).toBe("shadow_limited");
    expect(autoStatus("watch", 0, false)).toBe("clear");
    expect(autoStatus("banned", 0, false)).toBe("banned");
    expect(autoStatus("clear", 100, true)).not.toBe("banned");
  });
});

describe("Warden rules", () => {
  it("flags gain rates over the cap and population outliers, net of bought pearls", () => {
    const prev = { gold: 0, pearls: 0, xp: 0, items: 0, takenAt: t0 };
    expect(gainRates(prev, { ...prev, takenAt: new Date(t0.getTime() + 5 * 60_000) })).toBeNull();
    const rate = gainRates(prev, { gold: 200_000, pearls: 3_000, xp: 100, items: 0, takenAt: at(2) }, 2_000)!;
    expect(rate).toMatchObject({ gold: 100_000, pearls: 500, hours: 2 });
    const pop = { gold: population(30, 2_000, 300), pearls: population(30, 10, 2), xp: population(30, 500, 40) };
    const found = rateFindings(rate, pop);
    // Gold is transferable (trades, auctions, mail): a daily review flag, never the hard cap.
    expect(found.find((f) => f.evidence.metric === "gold")).toMatchObject({ rule: "GAIN_RATE_OUTLIER", daily: true, evidence: { transferable: true } });
    expect(rateFindings({ gold: 0, pearls: 0, xp: LIMITS.xpPerHour + 1, hours: 1 }, pop)[0].rule).toBe("GAIN_RATE_CAP");
    expect(found.find((f) => f.evidence.metric === "pearls")?.rule).toBe("GAIN_RATE_OUTLIER");
    expect(found.find((f) => f.evidence.metric === "xp")).toBeUndefined();
    // Too few players: no statistics, only caps.
    expect(rateFindings({ gold: 10, pearls: 500, xp: 0, hours: 1 }, { gold: [1], pearls: [1], xp: [1] })).toEqual([]);
  });

  it("flags hoarding (caps, negative stacks, outliers)", () => {
    const pop = { gold: population(30, 5_000, 500), items: population(30, 200, 20) };
    expect(hoardFindings({ gold: 6_000, items: 210, inventory: { wood: 210 } }, pop)).toEqual([]);
    expect(hoardFindings({ gold: LIMITS.gold + 1, items: 1, inventory: {} }, pop)[0].rule).toBe("HOARD_CAP");
    expect(hoardFindings({ gold: 1, items: 60_000, inventory: { wood: 60_000 } }, pop)[0]).toMatchObject({ rule: "HOARD_CAP", evidence: { item: "wood" } });
    expect(hoardFindings({ gold: 1, items: 0, inventory: { wood: -5 } }, pop)[0].rule).toBe("DUPLICATE_EXPLOIT");
    expect(hoardFindings({ gold: 900_000, items: 210, inventory: {} }, pop)[0]).toMatchObject({ rule: "HOARD_OUTLIER", evidence: { metric: "gold" } });
  });

  it("maps anti-cheat evidence and scripted runs", () => {
    expect(evidenceFindings({ IMPOSSIBLE_MOVEMENT: 2, MOVEMENT_RATE_LIMIT: 1 })[0].rule).toBe("SPEED_TELEPORT");
    expect(evidenceFindings({ REQUEST_DUPLICATION: 3 })[0].rule).toBe("DUPLICATE_EXPLOIT");
    expect(evidenceFindings({ IMPOSSIBLE_MOVEMENT: 1 })).toEqual([]);
    expect(voyageFindings([61.23, 61.23, 61.231, 61.229], 45)[0].evidence.identical).toBe(4);
    expect(voyageFindings([45.2, 45.5, 45.1, 45.9], 45)[0].evidence.atFloor).toBe(true);
    expect(voyageFindings([60, 75, 88, 130], 45)).toEqual([]);
    expect(voyageFindings([45, 45, 45], 45)).toEqual([]);
  });

  it("checks the client build: package, signing cert, content hash, unknown build, debugger", () => {
    const hash = "a".repeat(64);
    const cert = "AB:".repeat(31) + "AB";
    const policy = { packageName: "com.whoami22888.islesofmythos", certs: parseCerts(cert), buildHashes: parseBuildHashes(`1.4.0=${hash}, bad=xyz`) };
    expect(policy.buildHashes.size).toBe(1);
    expect(policy.certs.has("ab".repeat(32))).toBe(true);
    const good = { buildId: "1.4.0", packageName: policy.packageName, platform: "android", contentHash: hash, signingCertSha256: cert };
    expect(attestationFindings(good, policy)).toEqual({ verdict: "ok", findings: [] });
    expect(attestationFindings({ ...good, contentHash: "b".repeat(64) }, policy).findings[0].rule).toBe("CLIENT_TAMPER");
    expect(attestationFindings({ ...good, buildId: "9.9.9" }, policy).findings[0].evidence.unknownBuild).toBe(true);
    expect(attestationFindings({ ...good, packageName: "com.modder.free" }, policy).findings[0].rule).toBe("MODDED_CLIENT");
    expect(attestationFindings({ ...good, signingCertSha256: "cd".repeat(32) }, policy).findings[0].rule).toBe("MODDED_CLIENT");
    const dbg = attestationFindings({ ...good, debugger: true }, policy);
    expect(dbg.verdict).toBe("ok");
    expect(dbg.findings[0].rule).toBe("DEBUGGER_ATTACHED");
    // Nothing configured: unverified, no signal (except a foreign package).
    const open = { packageName: policy.packageName, certs: new Set<string>(), buildHashes: new Map<string, string>() };
    expect(attestationFindings({ ...good, contentHash: undefined }, open)).toEqual({ verdict: "unverified", findings: [] });
  });
});
