import { describe, expect, it } from "vitest";
import {
  GooglePlayBilling,
  INVALID_PURCHASE_TOKEN,
  PURCHASE_TOKEN_CONSUMED,
  PURCHASE_TOKEN_CONSUMED_MESSAGE,
  httpStatusForBilling,
} from "./google_play_billing.js";

describe("Google Play billing fulfillment", () => {
  it("credits pearls once and rejects a duplicate token with HTTP 400", async () => {
    const tokens = new Set<string>();
    const billing = new GooglePlayBilling(
      { verify: () => Promise.resolve({ ok: true, pearls: 120 }) },
      {
        findToken: (token) => Promise.resolve(tokens.has(token) ? { purchaseToken: token } : null),
        fulfill: (purchase) => {
          tokens.add(purchase.purchaseToken);
          return Promise.resolve();
        },
      },
    );
    await expect(billing.fulfillPurchase({
      purchaseToken: "tok-1",
      productId: "pearls_120",
      userId: "user-1",
    })).resolves.toEqual({ pearls: 120 });
    try {
      await billing.fulfillPurchase({
        purchaseToken: "tok-1",
        productId: "pearls_120",
        userId: "user-1",
      });
      throw new Error("expected duplicate token to fail");
    } catch (error) {
      const billed = error as Error & { code: string; httpStatus: number };
      expect(billed.message).toBe(PURCHASE_TOKEN_CONSUMED_MESSAGE);
      expect(billed.code).toBe(PURCHASE_TOKEN_CONSUMED);
      expect(httpStatusForBilling(billed)).toBe(400);
    }
  });

  it("maps a token rejected by Google Play to HTTP 400, not 500", async () => {
    const billing = new GooglePlayBilling(
      { verify: () => Promise.resolve({ ok: false, pearls: 0 }) },
      { findToken: () => Promise.resolve(null), fulfill: () => Promise.reject(new Error("must not fulfil")) },
    );
    const error = await billing.fulfillPurchase({ purchaseToken: "bad", productId: "pearls_120", userId: "user-1" })
      .then(() => null, (caught: unknown) => caught as Error & { code: string; httpStatus?: number });
    expect(error?.code).toBe(INVALID_PURCHASE_TOKEN);
    expect(httpStatusForBilling(error ?? {})).toBe(400);
    expect(httpStatusForBilling({ code: INVALID_PURCHASE_TOKEN })).toBe(400);
    expect(httpStatusForBilling({ code: "SOMETHING_ELSE" })).toBe(500);
  });
});
