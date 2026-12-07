import { parseRealmAiIntervalMs } from "./realm-ai-scheduler.js";

const DEFAULT_PORT = 3000;
const DEFAULT_CORS_ORIGIN = "http://localhost:5173";
const DEFAULT_DATABASE_POOL_MAX = 50;

function parsePort(value: string | undefined): number {
  if (value === undefined || value.trim() === "") return DEFAULT_PORT;
  const port = Number(value);
  if (!Number.isInteger(port) || port < 1 || port > 65535) {
    throw new Error("SERVER_PORT must be an integer between 1 and 65535");
  }
  return port;
}

function parseAdminSetupToken(value: string | undefined): string | null {
  const token = value?.trim() ?? "";
  return token.length >= 32 ? token : null;
}

function parseDatabasePoolMax(value: string | undefined): number {
  if (value === undefined || value.trim() === "") return DEFAULT_DATABASE_POOL_MAX;
  const max = Number(value);
  if (!Number.isInteger(max) || max < 1 || max > 100) {
    throw new Error("DB_POOL_MAX must be an integer between 1 and 100");
  }
  return max;
}

function parseEnvironment(
  value: string | undefined,
  nodeEnv: string | undefined,
): "development" | "test" | "production" {
  const explicit = value?.trim();
  // The runtime image sets NODE_ENV=production. If ENVIRONMENT is forgotten there, silently
  // falling back to "development" would accept the built-in JWT secret and default database URL.
  if (!explicit && nodeEnv === "production") {
    throw new Error("ENVIRONMENT must be set explicitly when NODE_ENV=production");
  }
  const environment = explicit || "development";
  if (environment === "development" || environment === "test" || environment === "production") {
    return environment;
  }
  throw new Error("ENVIRONMENT must be development, test, or production");
}

function parseCorsOrigin(value: string | undefined, environment: "development" | "test" | "production"): string {
  if (value && value.trim() !== "") return value.trim();
  if (environment === "production") {
    throw new Error("CORS_ORIGIN is required in production");
  }
  return DEFAULT_CORS_ORIGIN;
}

/**
 * The separate admin credential (Phase 3): a login name and an Argon2id hash,
 * from env / secrets only, bound to one existing user id. Incomplete or
 * malformed values disable it (the DB admin flow still works).
 */
export interface AdminCredential { login: string; passwordHash: string; userId: string }
function parseAdminCredential(login: string | undefined, hash: string | undefined, userId: string | undefined): AdminCredential | null {
  const name = (login ?? "").trim().toLowerCase();
  const id = (userId ?? "").trim().toLowerCase();
  if (!name || !hash || !id) return null;
  if (!/^[a-z0-9_.@-]{3,64}$/.test(name) || !hash.startsWith("$argon2id$") || !/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/.test(id)) {
    throw new Error("IOM_ADMIN_LOGIN / IOM_ADMIN_PASSWORD_HASH (argon2id) / IOM_ADMIN_USER_ID are malformed");
  }
  return { login: name, passwordHash: hash, userId: id };
}

function parseAdminUserIds(value: string | undefined): ReadonlySet<string> {
  const ids = new Set<string>();
  for (const raw of (value ?? "").split(",")) {
    const id = raw.trim().toLowerCase();
    if (!id) continue;
    if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/.test(id)) {
      throw new Error("ADMIN_USER_IDS must contain only comma-separated UUIDs");
    }
    ids.add(id);
  }
  return ids;
}

const environment = parseEnvironment(process.env.ENVIRONMENT, process.env.NODE_ENV);

const databaseUrl = process.env.DATABASE_URL?.trim() ?? "";
const jwtSecret = process.env.JWT_SECRET ?? "";

if (environment === "production" && !databaseUrl) {
  throw new Error("DATABASE_URL is required in production");
}
if (environment === "production" && jwtSecret.length < 32) {
  throw new Error("JWT_SECRET must be at least 32 characters in production");
}
// Without Redis, anti-cheat detection state and the session buffer are process-local only (#225).
if (environment === "production" && !process.env.REDIS_URL?.trim()) {
  throw new Error("REDIS_URL is required in production");
}

export const config = {
  host: process.env.SERVER_HOST ?? "0.0.0.0",
  port: parsePort(process.env.SERVER_PORT),
  environment,
  databaseUrl: databaseUrl || "postgres://postgres:postgres@localhost:5432/isles",
  redisUrl: process.env.REDIS_URL ?? "redis://localhost:6379",
  realmAiTickMs: parseRealmAiIntervalMs(process.env.REALM_AI_TICK_MS),
  jwtSecret: jwtSecret || "development-only-secret-change-me",
  corsOrigin: parseCorsOrigin(process.env.CORS_ORIGIN, environment),
  databasePoolMax: parseDatabasePoolMax(process.env.DB_POOL_MAX),
  websocketMaxPayloadBytes: 64 * 1024,
  adminUserIds: new Set([
    ...parseAdminUserIds(process.env.ADMIN_USER_IDS),
    ...(process.env.IOM_ADMIN_USER_ID ? parseAdminUserIds(process.env.IOM_ADMIN_USER_ID) : []),
  ]) as ReadonlySet<string>,
  adminCredential: parseAdminCredential(process.env.IOM_ADMIN_LOGIN, process.env.IOM_ADMIN_PASSWORD_HASH, process.env.IOM_ADMIN_USER_ID),
  // One-time admin setup secret (t275u). Never has a default; unset or shorter than
  // 32 characters disables POST /admin/setup entirely.
  adminSetupToken: parseAdminSetupToken(process.env.ADMIN_SETUP_TOKEN),
  // AI Warden client-integrity policy (public values, not secrets): the Android
  // package, the release signing certificate SHA-256 list and buildId=contentHash pairs.
  wardenPackageName: process.env.WARDEN_PACKAGE_NAME ?? "com.whoami22888.islesofmythos",
  wardenSigningCerts: process.env.WARDEN_SIGNING_CERT_SHA256,
  wardenBuildHashes: process.env.WARDEN_BUILD_HASHES,
  // Minutes between Warden scans; 0 disables the timer (tests, single-shot jobs).
  wardenScanMinutes: Math.max(0, Number.parseInt(process.env.WARDEN_SCAN_MINUTES ?? (environment === "test" ? "0" : "30"), 10) || 0),
} as const;
