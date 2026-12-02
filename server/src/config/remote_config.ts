import { decodeMsgpack, encodeMsgpack } from "./msgpack.js";

export interface BalanceSheet {
  version: number;
  dropRates: Record<string, number>;
  prices: Record<string, number>;
  events: Record<string, unknown>;
}

export class RemoteConfig {
  private version = 0;
  private sheet: BalanceSheet = { version: 0, dropRates: {}, prices: {}, events: {} };

  // The sheet is stored and handed out as deep copies so callers cannot mutate the
  // published configuration without going through publish() (which bumps the version).
  publish(next: Omit<BalanceSheet, "version">): BalanceSheet {
    this.version += 1;
    this.sheet = structuredClone({ version: this.version, dropRates: next.dropRates, prices: next.prices, events: next.events });
    return structuredClone(this.sheet);
  }

  current(): BalanceSheet {
    return structuredClone(this.sheet);
  }

  payload(): Uint8Array {
    return encodeMsgpack(this.sheet);
  }

  static fromPayload(payload: Uint8Array): BalanceSheet {
    return decodeMsgpack(payload) as BalanceSheet;
  }
}
