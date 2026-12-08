import { createHash, randomBytes, randomUUID } from "node:crypto";
import argon2 from "argon2";
import type { FastifyInstance, FastifyReply, FastifyRequest } from "fastify";
import type { Pool } from "pg";
import { config, type AdminCredential } from "./config.js";

interface RegisterBody {
  username: string;
  email: string;
  password: string;
}

interface LoginBody {
  identifier: string;
  password: string;
}

interface AdminLoginBody extends LoginBody {
  /** Issue a rotating device token for password-less sign-in on this device. */
  rememberDevice?: boolean;
  deviceLabel?: string;
  /** Also open a normal player session (the in-game admin mode plays as this account). */
  withPlayerSession?: boolean;
}

/** Remembered admin devices stay signed in for 30 days from the last use. */
export const ADMIN_DEVICE_DAYS = 30;
export const hashDeviceToken = (token: string): string => createHash("sha256").update(token).digest("hex");

interface UserRow {
  id: string;
  username: string;
  email: string;
  password_hash: string;
}

const credentialsSchema = {
  type: "object",
  additionalProperties: false,
  required: ["username", "email", "password"],
  properties: {
    username: { type: "string", minLength: 3, maxLength: 32, pattern: "^[A-Za-z0-9_]+$" },
    email: { type: "string", minLength: 5, maxLength: 254, format: "email" },
    password: { type: "string", minLength: 12, maxLength: 128 },
  },
} as const;

function normalizeUsername(username: string): string {
  return username.trim().toLowerCase();
}

function normalizeEmail(email: string): string {
  return email.trim().toLowerCase();
}

function invalidCredentials(reply: FastifyReply) {
  return reply.code(401).send({
    error: "UNAUTHORIZED",
    message: "Invalid credentials",
  });
}

const ACCESS_TOKEN_TTL = "15m";
const REFRESH_TOKEN_TTL = "7d";

async function signAccessToken(
  reply: FastifyReply,
  user: Pick<UserRow, "id" | "username">,
  role: "player" | "admin" = "player",
): Promise<string> {
  return reply.jwtSign(
    { sub: user.id, username: user.username, role, typ: "access" },
    { expiresIn: ACCESS_TOKEN_TTL },
  );
}

const REFRESH_TOKEN_TTL_SECONDS = 7 * 24 * 60 * 60;
const UUID_PATTERN = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

/**
 * Issue a player refresh JWT and record its jti in `auth_refresh_tokens` (issue #255).
 * A new sign-in starts a new rotation family; /auth/refresh passes the existing family.
 * Returns null when the family has been revoked (reuse detected), so a concurrent
 * replay cannot mint a surviving token after revocation.
 */
async function signPlayerRefreshToken(
  reply: FastifyReply,
  db: Pool,
  user: Pick<UserRow, "id" | "username">,
  familyId: string = randomUUID(),
): Promise<string | null> {
  const jti = randomUUID();
  const recorded = await db.query(
    `INSERT INTO auth_refresh_tokens (jti, user_id, family_id, expires_at)
     SELECT $1, $2, $3, CURRENT_TIMESTAMP + make_interval(secs => $4)
     WHERE NOT EXISTS (SELECT 1 FROM auth_refresh_tokens WHERE family_id = $3 AND revoked_at IS NOT NULL)`,
    [jti, user.id, familyId, REFRESH_TOKEN_TTL_SECONDS],
  );
  if (recorded.rowCount !== 1) return null;
  return reply.jwtSign(
    { sub: user.id, username: user.username, role: "player", typ: "refresh", jti },
    { expiresIn: REFRESH_TOKEN_TTL },
  );
}

/**
 * Atomically consume a refresh jti. Returns its family when the token was live and
 * unused. Otherwise (already consumed, revoked, expired or unknown) the whole family
 * is revoked and null is returned.
 */
async function consumeRefreshToken(db: Pool, jti: string, userId: string): Promise<string | null> {
  const consumed = await db.query<{ family_id: string }>(
    `UPDATE auth_refresh_tokens SET consumed_at = CURRENT_TIMESTAMP
     WHERE jti = $1 AND user_id = $2 AND consumed_at IS NULL AND revoked_at IS NULL
       AND expires_at > CURRENT_TIMESTAMP
     RETURNING family_id`,
    [jti, userId],
  );
  if (consumed.rows[0]) return consumed.rows[0].family_id;
  await db.query(
    `UPDATE auth_refresh_tokens SET revoked_at = COALESCE(revoked_at, CURRENT_TIMESTAMP)
     WHERE family_id IN (SELECT family_id FROM auth_refresh_tokens WHERE jti = $1 AND user_id = $2)`,
    [jti, userId],
  );
  return null;
}

/**
 * Player REST guard: verifies the JWT signature and, like the WebSocket gate,
 * accepts only player access tokens. Admin and refresh JWTs are rejected.
 */
export async function verifyGameplayRequest(request: FastifyRequest): Promise<boolean> {
  try {
    await request.jwtVerify();
  } catch {
    return false;
  }
  return isGameplayAccessToken(request.user);
}

/** Gameplay sockets accept player access tokens only. Admin and refresh JWTs are not sessions. */
export function isGameplayAccessToken(payload: { role?: unknown; typ?: unknown }): boolean {
  if (payload.role === "admin" || payload.typ === "refresh") return false;
  if (payload.role !== undefined && payload.role !== "player") return false;
  if (payload.typ !== undefined && payload.typ !== "access") return false;
  return true;
}

/**
 * Server-side admin membership + login lockout/audit hooks (t275u). app.ts injects the
 * DB-backed AdminStore; the default is the ADMIN_USER_IDS env allowlist with no lockout.
 */
export interface AdminGuard {
  isAdmin(userId: string): Promise<boolean>;
  lockoutRemaining(identifier: string): Promise<number>;
  recordLoginFailure(identifier: string): Promise<void>;
  recordLoginSuccess(identifier: string, userId: string): Promise<void>;
}

export async function registerAuthRoutes(
  app: FastifyInstance,
  db: Pool,
  options: { adminUserIds?: ReadonlySet<string>; adminGuard?: AdminGuard; adminCredential?: AdminCredential | null } = {},
): Promise<void> {
  const adminCredential = options.adminCredential === undefined ? config.adminCredential : options.adminCredential;
  const adminUserIds = options.adminUserIds ?? config.adminUserIds;
  // Admin membership is provisioned server-side, bound to immutable user UUIDs.
  // Player registration and client JWT claims NEVER grant administrator status.
  const guard: AdminGuard = options.adminGuard ?? {
    isAdmin: (id: string) => Promise.resolve(adminUserIds.has(id.toLowerCase())),
    lockoutRemaining: () => Promise.resolve(0),
    recordLoginFailure: () => Promise.resolve(),
    recordLoginSuccess: () => Promise.resolve(),
  };
  await app.register(import("@fastify/jwt"), {
    secret: config.jwtSecret,
    sign: {
      algorithm: "HS256",
      expiresIn: "15m",
    },
    verify: {
      algorithms: ["HS256"],
    },
  });

  app.post<{ Body: RegisterBody }>(
    "/auth/register",
    {
      config: {
        rateLimit: {
          max: 10,
          timeWindow: "1 minute",
        },
      },
      schema: {
        tags: ["authentication"],
        body: credentialsSchema,
        response: {
          201: {
            type: "object",
            required: ["accessToken", "refreshToken", "user"],
            properties: {
              accessToken: { type: "string" },
              refreshToken: { type: "string" },
              user: {
                type: "object",
                required: ["id", "username", "email"],
                properties: {
                  id: { type: "string", format: "uuid" },
                  username: { type: "string" },
                  email: { type: "string", format: "email" },
                },
              },
            },
          },
        },
      },
    },
    async (request, reply) => {
      const username = normalizeUsername(request.body.username);
      const email = normalizeEmail(request.body.email);

      const existing = await db.query<{ id: string }>(
        "SELECT id FROM users WHERE username = $1 OR email = $2 LIMIT 1",
        [username, email],
      );

      if (existing.rowCount !== 0) {
        return reply.code(409).send({
          error: "CONFLICT",
          message: "Username or email is already registered",
        });
      }

      const passwordHash = await argon2.hash(request.body.password, {
        type: argon2.argon2id,
      });

      try {
        const result = await db.query<Pick<UserRow, "id" | "username" | "email">>(
          "INSERT INTO users (username, email, password_hash) VALUES ($1, $2, $3) RETURNING id, username, email",
          [username, email, passwordHash],
        );

        const user = result.rows[0];
        const accessToken = await signAccessToken(reply, user);
        const refreshToken = await signPlayerRefreshToken(reply, db, user);
        if (!refreshToken) throw new Error("REFRESH_TOKEN_ISSUE_FAILED");

        return reply.code(201).send({ accessToken, refreshToken, user });
      } catch (error) {
        if (isUniqueViolation(error)) {
          return reply.code(409).send({
            error: "CONFLICT",
            message: "Username or email is already registered",
          });
        }
        throw error;
      }
    },
  );

  app.post<{ Body: LoginBody }>(
    "/auth/login",
    {
      config: {
        rateLimit: {
          max: 10,
          timeWindow: "1 minute",
        },
      },
      schema: {
        tags: ["authentication"],
        body: {
          type: "object",
          additionalProperties: false,
          required: ["identifier", "password"],
          properties: {
            identifier: { type: "string", minLength: 3, maxLength: 254 },
            password: { type: "string", minLength: 1, maxLength: 128 },
          },
        },
      },
    },
    async (request, reply) => {
      const identifier = request.body.identifier.trim().toLowerCase();
      const result = await db.query<UserRow>(
        "SELECT id, username, email, password_hash FROM users WHERE username = $1 OR email = $1 LIMIT 1",
        [identifier],
      );

      const user = result.rows[0];
      if (!user || !(await argon2.verify(user.password_hash, request.body.password))) {
        return invalidCredentials(reply);
      }

      const accessToken = await signAccessToken(reply, user);
      const refreshToken = await signPlayerRefreshToken(reply, db, user);
      if (!refreshToken) throw new Error("REFRESH_TOKEN_ISSUE_FAILED");
      return { accessToken, refreshToken, user: { id: user.id, username: user.username, email: user.email } };
    },
  );

  // Administrative login is deliberately separate from player login.
  // The same Argon2 password is verified, but only an operator-provisioned
  // immutable UUID can receive an admin-scoped token.
  const issueDevice = async (adminUserId: string, label: string): Promise<string> => {
    const token = randomBytes(32).toString("base64url");
    await db.query(
      "INSERT INTO admin_devices (admin_user_id, token_hash, label, expires_at) VALUES ($1, $2, $3, CURRENT_TIMESTAMP + make_interval(days => $4))",
      [adminUserId, hashDeviceToken(token), label.slice(0, 64) || "device", ADMIN_DEVICE_DAYS],
    );
    return token;
  };
  const adminSession = async (reply: FastifyReply, user: Pick<UserRow, "id" | "username" | "email">, body: { withPlayerSession?: boolean }) => {
    const accessToken = await signAccessToken(reply, user, "admin");
    let player: { accessToken: string; refreshToken: string } | undefined;
    if (body.withPlayerSession) {
      const refreshToken = await signPlayerRefreshToken(reply, db, user);
      if (!refreshToken) throw new Error("REFRESH_TOKEN_ISSUE_FAILED");
      player = { accessToken: await signAccessToken(reply, user), refreshToken };
    }
    return { accessToken, role: "admin" as const, user: { id: user.id, username: user.username, email: user.email }, ...(player ? { player } : {}) };
  };

  // Administrative login is deliberately separate from player login. When the
  // operator configures IOM_ADMIN_LOGIN + IOM_ADMIN_PASSWORD_HASH, the admin
  // account signs in ONLY with that separate name and password (its player
  // password is refused here). Otherwise a DB / env-allowlisted admin uses
  // their account password. Either way only a server-side admin UUID gets an
  // admin-scoped token.
  app.post<{ Body: AdminLoginBody }>(
    "/auth/admin/login",
    {
      config: { rateLimit: { max: 5, timeWindow: "1 minute" } },
      schema: {
        tags: ["authentication"],
        body: {
          type: "object",
          additionalProperties: false,
          required: ["identifier", "password"],
          properties: {
            identifier: { type: "string", minLength: 3, maxLength: 254 },
            password: { type: "string", minLength: 1, maxLength: 128 },
            rememberDevice: { type: "boolean" },
            deviceLabel: { type: "string", maxLength: 64 },
            withPlayerSession: { type: "boolean" },
          },
        },
      },
    },
    async (request, reply) => {
      const identifier = request.body.identifier.trim().toLowerCase();
      // Lockout is checked before any password work and applies to every identifier,
      // so it reveals nothing about whether the account exists.
      const lockedFor = await guard.lockoutRemaining(identifier);
      if (lockedFor > 0) {
        reply.header("retry-after", String(lockedFor));
        return reply.code(429).send({ error: "ADMIN_LOCKED", message: "Too many failed attempts", retryAfterSeconds: lockedFor });
      }
      let user: UserRow | undefined;
      if (adminCredential && identifier === adminCredential.login) {
        const ok = await argon2.verify(adminCredential.passwordHash, request.body.password);
        if (ok) {
          const r = await db.query<UserRow>("SELECT id, username, email, password_hash FROM users WHERE id = $1", [adminCredential.userId]);
          user = r.rows[0];
        }
      } else {
        const result = await db.query<UserRow>(
          "SELECT id, username, email, password_hash FROM users WHERE username = $1 OR email = $1 LIMIT 1",
          [identifier],
        );
        const candidate = result.rows[0];
        // The configured admin account must use its separate admin credential.
        if (candidate && candidate.id !== adminCredential?.userId && await argon2.verify(candidate.password_hash, request.body.password)) user = candidate;
      }
      if (!user || !(await guard.isAdmin(user.id))) {
        await guard.recordLoginFailure(identifier);
        return invalidCredentials(reply);
      }
      await guard.recordLoginSuccess(identifier, user.id);
      const session = await adminSession(reply, user, request.body);
      const deviceToken = request.body.rememberDevice ? await issueDevice(user.id, request.body.deviceLabel ?? "device") : undefined;
      return { ...session, ...(deviceToken ? { deviceToken, deviceDays: ADMIN_DEVICE_DAYS } : {}) };
    },
  );

  // "Remember this device": sign in with the device token instead of the password.
  // Tokens are single use (rotated on every sign-in), expire, and can be revoked
  // from the console; the account must still be an admin.
  app.post<{ Body: { deviceToken: string; withPlayerSession?: boolean } }>(
    "/auth/admin/device-login",
    {
      config: { rateLimit: { max: 10, timeWindow: "1 minute" } },
      schema: {
        tags: ["authentication"],
        body: {
          type: "object", additionalProperties: false, required: ["deviceToken"],
          properties: { deviceToken: { type: "string", minLength: 40, maxLength: 64, pattern: "^[A-Za-z0-9_-]+$" }, withPlayerSession: { type: "boolean" } },
        },
      },
    },
    async (request, reply) => {
      const next = randomBytes(32).toString("base64url");
      const r = await db.query<{ admin_user_id: string }>(
        `UPDATE admin_devices SET token_hash = $2, last_used_at = CURRENT_TIMESTAMP, expires_at = CURRENT_TIMESTAMP + make_interval(days => $3)
         WHERE token_hash = $1 AND revoked_at IS NULL AND expires_at > CURRENT_TIMESTAMP RETURNING admin_user_id`,
        [hashDeviceToken(request.body.deviceToken), hashDeviceToken(next), ADMIN_DEVICE_DAYS],
      );
      const adminUserId = r.rows[0]?.admin_user_id;
      if (!adminUserId || !(await guard.isAdmin(adminUserId))) return invalidCredentials(reply);
      const u = await db.query<UserRow>("SELECT id, username, email, password_hash FROM users WHERE id = $1", [adminUserId]);
      if (!u.rows[0]) return invalidCredentials(reply);
      await guard.recordLoginSuccess("device:" + adminUserId, adminUserId);
      return { ...(await adminSession(reply, u.rows[0], request.body)), deviceToken: next, deviceDays: ADMIN_DEVICE_DAYS };
    },
  );

  app.post<{ Body: { refreshToken: string } }>(
    "/auth/refresh",
    {
      config: { rateLimit: { max: 30, timeWindow: "1 minute" } },
      schema: {
        tags: ["authentication"],
        body: {
          type: "object",
          additionalProperties: false,
          required: ["refreshToken"],
          properties: { refreshToken: { type: "string", minLength: 1, maxLength: 4096 } },
        },
      },
    },
    async (request, reply) => {
      let payload: { sub?: string; role?: string; typ?: string; jti?: unknown };
      try {
        payload = app.jwt.verify(request.body.refreshToken);
      } catch {
        return invalidCredentials(reply);
      }
      if (payload.typ !== "refresh" || payload.role !== "player" || typeof payload.sub !== "string" || !UUID_PATTERN.test(payload.sub)) {
        return invalidCredentials(reply);
      }
      if (typeof payload.jti !== "string" || !UUID_PATTERN.test(payload.jti)) return invalidCredentials(reply);
      // Single use: a replayed or concurrently reused refresh token revokes its family.
      const familyId = await consumeRefreshToken(db, payload.jti, payload.sub);
      if (!familyId) return invalidCredentials(reply);
      const result = await db.query<Pick<UserRow, "id" | "username" | "email">>(
        "SELECT id, username, email FROM users WHERE id = $1",
        [payload.sub],
      );
      const user = result.rows[0];
      if (!user) return invalidCredentials(reply);
      const accessToken = await signAccessToken(reply, user, "player");
      const refreshToken = await signPlayerRefreshToken(reply, db, user, familyId);
      if (!refreshToken) return invalidCredentials(reply);
      return { accessToken, refreshToken };
    },
  );

  app.get(
    "/auth/admin/me",
    {
      schema: {
        tags: ["authentication"],
        security: [{ bearerAuth: [] }],
      },
    },
    async (request: FastifyRequest, reply) => {
      try {
        await request.jwtVerify();
      } catch {
        return invalidCredentials(reply);
      }
      // Re-check membership against operator configuration on EVERY privileged
      // request; trusting a role claim alone would make revocation ineffective.
      const claims = request.user as { role?: string; typ?: string };
      if (claims.role !== "admin" || claims.typ === "refresh" || !(await guard.isAdmin(request.user.sub))) {
        return invalidCredentials(reply);
      }
      const result = await db.query<Pick<UserRow, "id" | "username" | "email">>(
        "SELECT id, username, email FROM users WHERE id = $1 LIMIT 1",
        [request.user.sub],
      );
      if (!result.rows[0]) return invalidCredentials(reply);
      return { role: "admin", user: result.rows[0] };
    },
  );

  app.get(
    "/auth/me",
    {
      schema: {
        tags: ["authentication"],
        security: [{ bearerAuth: [] }],
      },
    },
    async (request: FastifyRequest, reply) => {
      // Player access tokens only; refresh and admin JWTs are rejected (issue #255).
      if (!(await verifyGameplayRequest(request))) return invalidCredentials(reply);

      const result = await db.query<Pick<UserRow, "id" | "username" | "email">>(
        "SELECT id, username, email FROM users WHERE id = $1 LIMIT 1",
        [request.user.sub],
      );

      const user = result.rows[0];
      if (!user) {
        return invalidCredentials(reply);
      }

      return { user };
    },
  );
}

function isUniqueViolation(error: unknown): boolean {
  return (
    typeof error === "object" &&
    error !== null &&
    "code" in error &&
    (error as { code?: unknown }).code === "23505"
  );
}
