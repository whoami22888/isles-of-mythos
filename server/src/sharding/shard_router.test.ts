import { describe, expect, it } from "vitest";
import { GLOBAL_CURRENCY_LEDGER, ShardRouter } from "./shard_router.js";

const SECRET = "test-shard-secret-0123456789abcdef";

describe("shard router", () => {
  it("routes an AU player to the AU spatial shard and issues a verifiable session token", () => {
    const router = new ShardRouter(SECRET);
    const session = router.route({
      userId: "player-au-1",
      country: "AU",
      pingMs: { AU: 28, US: 180, EU: 240 },
    }, 1_700_000_000_000);
    expect(session.region).toBe("AU");
    expect(session.spatialNode).toContain("au-east");
    expect(session.currencyLedger).toBe(GLOBAL_CURRENCY_LEDGER);
    const verified = router.verify(session.sessionToken);
    expect(verified).toEqual({ userId: "player-au-1", region: "AU", issuedAtMs: 1_700_000_000_000 });
  });

  it("falls back to the lowest ping when no geo hint is provided", () => {
    const session = new ShardRouter(SECRET).route({ userId: "ping-eu", pingMs: { AU: 300, US: 120, EU: 40 } });
    expect(session.region).toBe("EU");
  });

  it("requires an explicit token secret instead of a publicly known default", () => {
    expect(() => new (ShardRouter as unknown as new () => ShardRouter)()).toThrow("SHARD_TOKEN_SECRET_REQUIRED");
    expect(() => new ShardRouter("dev-shard-router")).toThrow("SHARD_TOKEN_SECRET_REQUIRED");
  });

  it("rejects tokens signed with another key or with a tampered signature", () => {
    const router = new ShardRouter(SECRET);
    const forged = new ShardRouter("another-shard-secret-0123456789ab").route({ userId: "victim", country: "AU" }, 1);
    expect(router.verify(forged.sessionToken)).toBeNull();
    const genuine = router.route({ userId: "victim", country: "AU" }, 1).sessionToken;
    const last = genuine.at(-1) === "A" ? "B" : "A";
    expect(router.verify(`${genuine.slice(0, -1)}${last}`)).toBeNull();
    expect(router.verify(`${genuine}A`)).toBeNull();
    expect(router.verify(genuine.slice(0, -2))).toBeNull();
  });

  it("refuses user ids containing the token field delimiter", () => {
    const router = new ShardRouter(SECRET);
    // Before the fix this issued a validly signed token that verified as userId "victim", region "EU".
    expect(() => router.route({ userId: "victim:EU:1", country: "US" }, 2)).toThrow("INVALID_USER_ID");
    expect(() => router.route({ userId: "", country: "US" }, 2)).toThrow("INVALID_USER_ID");
  });
});
