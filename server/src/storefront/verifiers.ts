import { createSign, createVerify, createPublicKey } from "node:crypto";
import type { PlayVerifier } from "../economy/google_play_billing.js";
import { playProduct } from "./catalog.js";

export type StoreMode = "fake" | "play" | "off";

/**
 * STORE_MODE=fake  -> test store: tokens "fake:<id>" are accepted (never in production).
 * STORE_MODE=play  -> receipts checked with the Google Play Developer API; needs
 *                     GOOGLE_PLAY_PACKAGE_NAME + GOOGLE_PLAY_SERVICE_ACCOUNT_JSON.
 * otherwise        -> real-money purchases are refused (pearl cosmetics still work).
 */
export function storeMode(env: NodeJS.ProcessEnv = process.env): StoreMode {
  // Same normalisation as config.ts::parseEnvironment, so " production " is production.
  const production = (env.ENVIRONMENT ?? "").trim().toLowerCase() === "production";
  const mode = env.STORE_MODE?.trim().toLowerCase() || (production ? "off" : "fake");
  if (mode === "fake" && production) return "off";
  if (mode === "play" && (!env.GOOGLE_PLAY_PACKAGE_NAME || !env.GOOGLE_PLAY_SERVICE_ACCOUNT_JSON)) return "off";
  return mode === "fake" || mode === "play" ? mode : "off";
}

export class FakePlayVerifier implements PlayVerifier {
  verify(purchaseToken: string, productId: string): Promise<{ ok: boolean; pearls: number }> {
    const product = playProduct(productId);
    return Promise.resolve({ ok: !!product && /^fake:[A-Za-z0-9_.-]{4,96}$/.test(purchaseToken), pearls: product?.pearls ?? 0 });
  }
}

type Fetch = typeof fetch;
interface ServiceAccount { client_email: string; private_key: string; token_uri?: string }

function b64url(input: Buffer | string): string {
  return Buffer.from(input).toString("base64").replace(/=+$/, "").replace(/\+/g, "-").replace(/\//g, "_");
}

/** Google Play Developer API v3: purchases.products.get. */
export class AndroidPublisherVerifier implements PlayVerifier {
  private token: { value: string; expires: number } | null = null;
  private readonly account: ServiceAccount;
  constructor(private readonly packageName: string, serviceAccountJson: string, private readonly fetcher: Fetch = fetch) {
    this.account = JSON.parse(serviceAccountJson) as ServiceAccount;
  }

  private async accessToken(): Promise<string> {
    const now = Math.floor(Date.now() / 1000);
    if (this.token && this.token.expires - 60 > now) return this.token.value;
    const tokenUri = this.account.token_uri ?? "https://oauth2.googleapis.com/token";
    const header = b64url(JSON.stringify({ alg: "RS256", typ: "JWT" }));
    const claims = b64url(JSON.stringify({ iss: this.account.client_email, scope: "https://www.googleapis.com/auth/androidpublisher", aud: tokenUri, iat: now, exp: now + 3600 }));
    const signer = createSign("RSA-SHA256");
    signer.update(`${header}.${claims}`);
    const assertion = `${header}.${claims}.${b64url(signer.sign(this.account.private_key))}`;
    const res = await this.fetcher(tokenUri, {
      method: "POST",
      headers: { "content-type": "application/x-www-form-urlencoded" },
      body: new URLSearchParams({ grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer", assertion }).toString(),
    });
    if (!res.ok) throw new Error("PLAY_AUTH_FAILED");
    const body = await res.json() as { access_token: string; expires_in: number };
    this.token = { value: body.access_token, expires: now + body.expires_in };
    return body.access_token;
  }

  async verify(purchaseToken: string, productId: string): Promise<{ ok: boolean; pearls: number }> {
    const product = playProduct(productId);
    if (!product) return { ok: false, pearls: 0 };
    const url = `https://androidpublisher.googleapis.com/androidpublisher/v3/applications/${encodeURIComponent(this.packageName)}/purchases/products/${encodeURIComponent(productId)}/tokens/${encodeURIComponent(purchaseToken)}`;
    const res = await this.fetcher(url, { headers: { authorization: `Bearer ${await this.accessToken()}` } });
    if (res.status === 400 || res.status === 404 || res.status === 410) return { ok: false, pearls: 0 };
    if (!res.ok) throw new Error("PLAY_VERIFY_UNAVAILABLE");
    const body = await res.json() as { purchaseState?: number };
    // purchaseState 0 = purchased (1 cancelled, 2 pending).
    return { ok: body.purchaseState === 0, pearls: product.pearls };
  }
}

export function playVerifierFor(mode: StoreMode, env: NodeJS.ProcessEnv = process.env): PlayVerifier | null {
  if (mode === "fake") return new FakePlayVerifier();
  if (mode === "play") return new AndroidPublisherVerifier(env.GOOGLE_PLAY_PACKAGE_NAME!, env.GOOGLE_PLAY_SERVICE_ACCOUNT_JSON!);
  return null;
}

/**
 * AdMob rewarded-ad server-side verification (SSV). AdMob calls our callback URL;
 * the signed content is the query string before "&signature=", ECDSA/SHA-256,
 * keys published at https://www.gstatic.com/admob/reward/verifier-keys.json.
 */
export const ADMOB_KEYS_URL = "https://www.gstatic.com/admob/reward/verifier-keys.json";

export class AdMobSsvVerifier {
  private keys: Map<string, string> | null = null;
  private fetchedAt = 0;
  constructor(private readonly fetcher: Fetch = fetch, private readonly keysUrl = ADMOB_KEYS_URL) {}

  private async keyPem(keyId: string): Promise<string | undefined> {
    if (!this.keys || Date.now() - this.fetchedAt > 24 * 3600_000 || !this.keys.has(keyId)) {
      const res = await this.fetcher(this.keysUrl);
      if (!res.ok) throw new Error("ADMOB_KEYS_UNAVAILABLE");
      const body = await res.json() as { keys: { keyId: number | string; pem: string }[] };
      this.keys = new Map(body.keys.map((k) => [String(k.keyId), k.pem]));
      this.fetchedAt = Date.now();
    }
    return this.keys.get(keyId);
  }

  /** rawQuery is the URL query string without the leading "?". */
  async verify(rawQuery: string): Promise<URLSearchParams | null> {
    const at = rawQuery.indexOf("&signature=");
    if (at < 0) return null;
    const content = rawQuery.slice(0, at);
    // AdMob puts signature and key_id last. Anything else after the signed
    // content is unsigned, so the callback is refused rather than trusted.
    const tail = new URLSearchParams(rawQuery.slice(at + 1));
    if ([...tail.keys()].some((k) => k !== "signature" && k !== "key_id")) return null;
    const signature = tail.get("signature");
    const keyId = tail.get("key_id");
    if (!signature || !keyId) return null;
    const pem = await this.keyPem(keyId);
    if (!pem) return null;
    const verifier = createVerify("SHA256");
    verifier.update(content);
    const sig = Buffer.from(signature.replace(/-/g, "+").replace(/_/g, "/"), "base64");
    // Reward fields come only from the signed content.
    return verifier.verify(createPublicKey(pem), sig) ? new URLSearchParams(content) : null;
  }
}
