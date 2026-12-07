import type { FastifyInstance, FastifyReply, FastifyRequest } from "fastify";
import type { Pool } from "pg";
import { AdminStore, ADMIN_MIN_PASSWORD_LENGTH, setupTokenMatches } from "./admin-store.js";
import { DEFAULT_GAME_SETTINGS, GAME_SETTING_RULES, gameSettings, gameSettingsVersion, validateGameSettings } from "./game-settings.js";
import { collectPlayerStats, HAPPINESS_WEIGHTS } from "./stats.js";
import { ADMIN_PAGE_CSS, ADMIN_PAGE_HTML, ADMIN_PAGE_JS } from "./admin-page.js";
import type { Warden } from "../warden/warden.js";
import { registerWardenAdminRoutes } from "../warden/warden-routes.js";

export interface AdminRouteOptions {
  /** One-time setup secret; null disables POST /admin/setup. */
  setupToken: string | null;
  /** AI Warden console (cases, actions, rollback, scan). */
  warden?: Warden;
  /** Reloads and pushes an online player's economy after an admin change. */
  onEconomyChanged?: (userId: string) => Promise<void>;
}

const ADMIN_PAGE_HEADERS: Record<string, string> = {
  "content-security-policy": "default-src 'none'; script-src 'self'; style-src 'self'; connect-src 'self'; img-src 'self'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'",
  "x-frame-options": "DENY",
  "x-content-type-options": "nosniff",
  "referrer-policy": "no-referrer",
  "cache-control": "no-store",
};

/**
 * Verifies an admin-scoped access token AND re-checks server-side membership on every
 * request. Player tokens, refresh tokens, forged role claims and revoked admins all fail.
 */
export async function requireAdmin(store: AdminStore, request: FastifyRequest, reply: FastifyReply): Promise<string | null> {
  try {
    await request.jwtVerify();
  } catch {
    reply.code(401).send({ error: "UNAUTHORIZED", message: "Invalid credentials" });
    return null;
  }
  const claims = request.user as { sub?: unknown; role?: unknown; typ?: unknown };
  if (claims.role !== "admin" || claims.typ !== "access" || typeof claims.sub !== "string") {
    reply.code(403).send({ error: "FORBIDDEN", message: "Administrator access required" });
    return null;
  }
  if (!(await store.isAdmin(claims.sub))) {
    reply.code(403).send({ error: "FORBIDDEN", message: "Administrator access required" });
    return null;
  }
  return claims.sub;
}

export function registerAdminRoutes(app: FastifyInstance, db: Pool, store: AdminStore, options: AdminRouteOptions): void {
  // ---- static admin page (no secrets; every API call it makes is admin-gated) ----
  app.get("/admin", { schema: { hide: true } }, (_request, reply) => reply.headers(ADMIN_PAGE_HEADERS).type("text/html; charset=utf-8").send(ADMIN_PAGE_HTML));
  app.get("/admin/admin.js", { schema: { hide: true } }, (_request, reply) => reply.headers(ADMIN_PAGE_HEADERS).type("text/javascript; charset=utf-8").send(ADMIN_PAGE_JS));
  app.get("/admin/admin.css", { schema: { hide: true } }, (_request, reply) => reply.headers(ADMIN_PAGE_HEADERS).type("text/css; charset=utf-8").send(ADMIN_PAGE_CSS));

  // ---- one-time setup ----
  app.get("/admin/setup/status", { schema: { tags: ["admin"] }, config: { rateLimit: { max: 30, timeWindow: "1 minute" } } }, async () => ({
    setupAvailable: options.setupToken !== null && !(await store.hasDbAdmin()),
  }));

  app.post<{ Body: { setupToken: string; username: string; email: string; password: string } }>(
    "/admin/setup",
    {
      config: { rateLimit: { max: 5, timeWindow: "1 minute" } },
      schema: {
        tags: ["admin"],
        body: {
          type: "object",
          additionalProperties: false,
          required: ["setupToken", "username", "email", "password"],
          properties: {
            setupToken: { type: "string", minLength: 1, maxLength: 512 },
            username: { type: "string", minLength: 3, maxLength: 32, pattern: "^[A-Za-z0-9_]+$" },
            email: { type: "string", minLength: 5, maxLength: 254, format: "email" },
            password: { type: "string", minLength: ADMIN_MIN_PASSWORD_LENGTH, maxLength: 128 },
          },
        },
      },
    },
    async (request, reply) => {
      if (options.setupToken === null) return reply.code(404).send({ error: "SETUP_DISABLED" });
      if (await store.hasDbAdmin()) return reply.code(409).send({ error: "SETUP_ALREADY_COMPLETE" });
      if (!setupTokenMatches(request.body.setupToken, options.setupToken)) {
        await store.audit(null, "admin.setup_failed", {});
        return reply.code(401).send({ error: "UNAUTHORIZED", message: "Invalid setup token" });
      }
      const created = await store.createFirstAdmin(request.body.username.trim().toLowerCase(), request.body.email.trim().toLowerCase(), request.body.password);
      if (created === null) return reply.code(409).send({ error: "SETUP_ALREADY_COMPLETE" });
      if (created === "TAKEN") return reply.code(409).send({ error: "CONFLICT", message: "Username or email is already registered" });
      return reply.code(201).send({ ok: true, user: created, next: "Sign in at /admin with this username and password. Then remove ADMIN_SETUP_TOKEN from the environment." });
    },
  );

  // ---- admin API (every route re-verifies admin server-side) ----
  app.register((api, _opts, done) => {
    api.addHook("preHandler", async (request, reply) => {
      const adminId = await requireAdmin(store, request, reply);
      if (!adminId) return reply;
      (request as FastifyRequest & { adminId?: string }).adminId = adminId;
    });
    const adminIdOf = (request: FastifyRequest) => (request as FastifyRequest & { adminId?: string }).adminId as string;

    api.get("/settings", { schema: { tags: ["admin"], security: [{ bearerAuth: [] }] } }, () => ({
      ...gameSettingsVersion(),
      settings: gameSettings(),
      defaults: DEFAULT_GAME_SETTINGS,
      rules: { maintenanceMode: { kind: "boolean" }, ...GAME_SETTING_RULES },
      inactive: { scenarioDirector: "Stored only: the B-014 scenario director is not wired into live play yet." },
    }));

    api.put<{ Body: { settings: Record<string, unknown>; note?: string } }>(
      "/settings",
      {
        schema: {
          tags: ["admin"], security: [{ bearerAuth: [] }],
          body: { type: "object", additionalProperties: false, required: ["settings"], properties: { settings: { type: "object" }, note: { type: "string", maxLength: 200 } } },
        },
      },
      async (request, reply) => {
        await store.loadSettings();
        const checked = validateGameSettings(request.body.settings, structuredClone(gameSettings()));
        if (!checked.ok) return reply.code(400).send({ error: "INVALID_SETTINGS", details: checked.errors });
        const version = await store.publishSettings(checked.settings, adminIdOf(request), request.body.note ?? null, null);
        return { version, settings: checked.settings };
      },
    );

    api.get<{ Querystring: { limit?: number } }>(
      "/settings/history",
      { schema: { tags: ["admin"], security: [{ bearerAuth: [] }], querystring: { type: "object", properties: { limit: { type: "integer", minimum: 1, maximum: 200 } } } } },
      async (request) => ({ versions: await store.settingsHistory(request.query.limit ?? 50) }),
    );

    api.post<{ Body: { version: number } }>(
      "/settings/rollback",
      { schema: { tags: ["admin"], security: [{ bearerAuth: [] }], body: { type: "object", additionalProperties: false, required: ["version"], properties: { version: { type: "integer", minimum: 0 } } } } },
      async (request, reply) => {
        const target = request.body.version === 0 ? structuredClone(DEFAULT_GAME_SETTINGS) : await store.settingsVersion(request.body.version);
        if (target === null) return reply.code(404).send({ error: "VERSION_NOT_FOUND" });
        const checked = validateGameSettings(target, DEFAULT_GAME_SETTINGS);
        if (!checked.ok) return reply.code(409).send({ error: "VERSION_INVALID", details: checked.errors });
        const version = await store.publishSettings(checked.settings, adminIdOf(request), "rollback to v" + request.body.version, request.body.version);
        return { version, settings: checked.settings };
      },
    );

    api.get("/stats", { schema: { tags: ["admin"], security: [{ bearerAuth: [] }] } }, async () => ({
      ...(await collectPlayerStats(db)),
      happinessWeights: HAPPINESS_WEIGHTS,
    }));

    api.get<{ Querystring: { limit?: number } }>(
      "/audit",
      { schema: { tags: ["admin"], security: [{ bearerAuth: [] }], querystring: { type: "object", properties: { limit: { type: "integer", minimum: 1, maximum: 500 } } } } },
      async (request) => ({ entries: await store.auditLog(request.query.limit ?? 100) }),
    );
    if (options.warden) registerWardenAdminRoutes(api, options.warden, adminIdOf, options.onEconomyChanged);
    done();
  }, { prefix: "/admin/api" });
}
