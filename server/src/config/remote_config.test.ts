import { describe, expect, it } from "vitest";
import { decodeMsgpack, encodeMsgpack } from "./msgpack.js";
import { RemoteConfig } from "./remote_config.js";

describe("remote MessagePack config", () => {
  it("hot-patches drop rates and serves the new versioned sheet to a subsequent fetch", () => {
    const config = new RemoteConfig();
    config.publish({ dropRates: { wood: 0.2 }, prices: { crate: 10 }, events: {} });
    const updated = config.publish({ dropRates: { wood: 0.35 }, prices: { crate: 8 }, events: { weekend_boost: true } });
    expect(updated.version).toBe(2);
    expect(RemoteConfig.fromPayload(config.payload())).toEqual({
      version: 2,
      dropRates: { wood: 0.35 },
      prices: { crate: 8 },
      events: { weekend_boost: true },
    });
  });

  it("does not let callers mutate the published sheet without publish()", () => {
    const config = new RemoteConfig();
    const input = { dropRates: { wood: 0.2 }, prices: {}, events: {} };
    const published = config.publish(input);
    input.dropRates.wood = 9;
    published.dropRates.wood = 8;
    config.current().dropRates.wood = 7;
    expect(config.current()).toEqual({ version: 1, dropRates: { wood: 0.2 }, prices: {}, events: {} });
    expect(RemoteConfig.fromPayload(config.payload())).toEqual(config.current());
  });

  it("rejects truncated, trailing or hostile MessagePack instead of decoding garbage", () => {
    const valid = encodeMsgpack({ name: "crate", rate: 0.5, tags: ["a", "b"] });
    expect(decodeMsgpack(valid)).toEqual({ name: "crate", rate: 0.5, tags: ["a", "b"] });
    for (let cut = 1; cut < valid.length; cut += 1) {
      expect(() => decodeMsgpack(valid.subarray(0, cut))).toThrow(/Malformed MessagePack/);
    }
    expect(() => decodeMsgpack(Uint8Array.from([...valid, 0xc0]))).toThrow(/trailing/);
    expect(() => decodeMsgpack(new Uint8Array(0))).toThrow(/truncated/);
    expect(() => decodeMsgpack(Uint8Array.from([0xdc, 0xff, 0xff]))).toThrow(/exceeds input/);
    expect(() => decodeMsgpack(Uint8Array.from(Array.from({ length: 70 }, () => 0x91).concat([0xc0])))).toThrow(/too deep/);
    const polluted = decodeMsgpack(Uint8Array.from([0x81, 0xa9, ...new TextEncoder().encode("__proto__"), 0x81, 0xa1, 0x78, 0xc3])) as Record<string, unknown>;
    expect(Object.getPrototypeOf(polluted)).toBe(Object.prototype);
    expect(({} as Record<string, unknown>).x).toBeUndefined();
    expect(Object.keys(polluted)).toEqual(["__proto__"]);
  });
});
