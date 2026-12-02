import { describe, expect, it } from "vitest";
import { evaluateSeaRaider } from "./anti_hoard_engine.js";

describe("anti-hoard sea raider", () => {
  it("triggers a non-destructive raid after 73 hours at 90% storage without an upgrade", () => {
    const start = 0;
    const event = evaluateSeaRaider({
      stored: 90,
      capacity: 100,
      hoardStartedAtMs: start,
      lastUpgradeAtMs: start - 1,
    }, start + 73 * 3_600_000);
    expect(event.triggered).toBe(true);
    expect(event.utilization).toBeCloseTo(0.9);
    expect(event.seized).toBeCloseTo((90 - 85) * 0.05);
    expect(event.storedAfter).toBeCloseTo(90 - event.seized);
  });

  it("does not raid if the player started an upgrade during the hoard window", () => {
    const start = 0;
    const event = evaluateSeaRaider({
      stored: 90,
      capacity: 100,
      hoardStartedAtMs: start,
      lastUpgradeAtMs: start + 10 * 3_600_000,
    }, start + 73 * 3_600_000);
    expect(event.triggered).toBe(false);
    expect(event.seized).toBe(0);
  });

  it("returns the effective hoard start so the 72h clock can be persisted", () => {
    const now = 10 * 3_600_000;
    const first = evaluateSeaRaider({ stored: 90, capacity: 100, hoardStartedAtMs: null, lastUpgradeAtMs: null }, now);
    expect(first.hoardStartedAtMs).toBe(now);
    expect(first.triggered).toBe(false);
    const later = now + 73 * 3_600_000;
    const second = evaluateSeaRaider({ stored: 90, capacity: 100, hoardStartedAtMs: first.hoardStartedAtMs, lastUpgradeAtMs: null }, later);
    expect(second.triggered).toBe(true);
    expect(evaluateSeaRaider({ stored: 10, capacity: 100, hoardStartedAtMs: 5, lastUpgradeAtMs: null }, later).hoardStartedAtMs).toBeNull();
  });

  it("treats a null lastUpgradeAtMs as never upgraded, even for a hoard started at epoch 0", () => {
    const event = evaluateSeaRaider({ stored: 90, capacity: 100, hoardStartedAtMs: 0, lastUpgradeAtMs: null }, 73 * 3_600_000);
    expect(event.triggered).toBe(true);
    const upgraded = evaluateSeaRaider({ stored: 90, capacity: 100, hoardStartedAtMs: 0, lastUpgradeAtMs: 1 }, 73 * 3_600_000);
    expect(upgraded.triggered).toBe(false);
  });
});
