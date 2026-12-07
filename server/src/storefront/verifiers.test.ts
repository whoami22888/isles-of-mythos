import { generateKeyPairSync, createSign } from "node:crypto";
import { describe, expect, it } from "vitest";
import { AdMobSsvVerifier, AndroidPublisherVerifier, FakePlayVerifier, storeMode } from "./verifiers.js";

const jsonResponse = (body: unknown, status = 200) => new Response(JSON.stringify(body), { status, headers: { "content-type": "application/json" } });

describe("store mode", () => {
  it("never allows the fake store in production and needs Play config for play mode", () => {
    expect(storeMode({ ENVIRONMENT: "test" })).toBe("fake");
    expect(storeMode({ ENVIRONMENT: "production" })).toBe("off");
    expect(storeMode({ ENVIRONMENT: "production", STORE_MODE: "fake" })).toBe("off");
    expect(storeMode({ ENVIRONMENT: " Production ", NODE_ENV: "production" })).toBe("off");
    expect(storeMode({ ENVIRONMENT: " production ", STORE_MODE: " fake " })).toBe("off");
    expect(storeMode({ ENVIRONMENT: "production", STORE_MODE: "play" })).toBe("off");
    expect(storeMode({ ENVIRONMENT: "production", STORE_MODE: "play", GOOGLE_PLAY_PACKAGE_NAME: "com.example", GOOGLE_PLAY_SERVICE_ACCOUNT_JSON: "{}" })).toBe("play");
  });

  it("fake verifier only accepts fake: tokens for known products", async () => {
    const v = new FakePlayVerifier();
    expect(await v.verify("fake:abcd", "iom_pearls_120")).toEqual({ ok: true, pearls: 120 });
    expect((await v.verify("real-token", "iom_pearls_120")).ok).toBe(false);
    expect((await v.verify("fake:abcd", "unknown")).ok).toBe(false);
  });
});

describe("AndroidPublisherVerifier", () => {
  it("gets an OAuth token with a signed JWT and checks purchaseState", async () => {
    const { privateKey } = generateKeyPairSync("rsa", { modulusLength: 2048 });
    const sa = JSON.stringify({ client_email: "svc@example.iam.gserviceaccount.com", private_key: privateKey.export({ type: "pkcs8", format: "pem" }) });
    const calls: string[] = [];
    const fetcher = ((url: string, init?: RequestInit) => {
      calls.push(url);
      if (url.startsWith("https://oauth2.googleapis.com/token")) {
        expect(String(init?.body as string)).toContain("grant_type=urn%3Aietf%3Aparams%3Aoauth%3Agrant-type%3Ajwt-bearer");
        return Promise.resolve(jsonResponse({ access_token: "at", expires_in: 3600 }));
      }
      expect((init?.headers as Record<string, string>).authorization).toBe("Bearer at");
      return Promise.resolve(url.includes("/tokens/good") ? jsonResponse({ purchaseState: 0 }) : url.includes("/tokens/pending") ? jsonResponse({ purchaseState: 2 }) : jsonResponse({}, 400));
    }) as typeof fetch;
    const v = new AndroidPublisherVerifier("com.isles.game", sa, fetcher);
    expect(await v.verify("good", "iom_pearls_650")).toEqual({ ok: true, pearls: 650 });
    expect((await v.verify("pending", "iom_pearls_650")).ok).toBe(false);
    expect((await v.verify("bad", "iom_pearls_650")).ok).toBe(false);
    expect(calls.filter((c) => c.includes("oauth2")).length).toBe(1);
    expect(calls[1]).toBe("https://androidpublisher.googleapis.com/androidpublisher/v3/applications/com.isles.game/purchases/products/iom_pearls_650/tokens/good");
  });
});

describe("AdMobSsvVerifier", () => {
  it("accepts a correctly signed callback and rejects tampering", async () => {
    const { privateKey, publicKey } = generateKeyPairSync("ec", { namedCurve: "prime256v1" });
    const pem = publicKey.export({ type: "spki", format: "pem" }).toString();
    const fetcher = (() => Promise.resolve(jsonResponse({ keys: [{ keyId: 1234, pem, base64: "" }] }))) as unknown as typeof fetch;
    const content = "ad_network=5450213213286189855&ad_unit=1234567890&custom_data=boost.haul%7Creq-1&reward_amount=1&reward_item=Boost&timestamp=1700000000000&transaction_id=abc&user_id=00000000-0000-0000-0000-000000000001";
    const signer = createSign("SHA256");
    signer.update(content);
    const sig = signer.sign(privateKey).toString("base64").replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
    const v = new AdMobSsvVerifier(fetcher);
    const ok = await v.verify(`${content}&signature=${sig}&key_id=1234`);
    expect(ok?.get("custom_data")).toBe("boost.haul|req-1");
    expect(await v.verify(`${content.replace("reward_amount=1", "reward_amount=9")}&signature=${sig}&key_id=1234`)).toBeNull();
    expect(await v.verify(`${content}&signature=${sig}&key_id=999`)).toBeNull();
    // Unsigned fields after the signature are refused, and fields come only from the signed part.
    const unsignedUser = "ad_network=5450213213286189855&reward_amount=1&transaction_id=abc";
    const signer2 = createSign("SHA256");
    signer2.update(unsignedUser);
    const sig2 = signer2.sign(privateKey).toString("base64").replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
    expect((await v.verify(`${unsignedUser}&signature=${sig2}&key_id=1234`))?.get("user_id")).toBeNull();
    expect(await v.verify(`${unsignedUser}&signature=${sig2}&key_id=1234&user_id=evil&custom_data=boost.haul%7Cforged-1`)).toBeNull();
  });
});
