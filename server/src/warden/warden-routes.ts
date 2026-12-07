import type { FastifyInstance, FastifyRequest } from "fastify";
import { isGameplayAccessToken } from "../auth.js";
import { StoreError } from "../storefront/store.js";
import type { Warden } from "./warden.js";
import type { WardenStatus } from "./rules.js";

/** Socket messages that move value to another player; refused while quarantined or banned. */
export const WARDEN_TRANSFER_MESSAGES: ReadonlySet<string> = new Set([
  "trade", "guild_bank_deposit", "guild_bank_withdraw", "auction_create", "auction_bid", "auction_buy_now",
]);

async function verifyPlayer(request: FastifyRequest): Promise<string | null> {
  try {
    const payload = await request.jwtVerify<{ sub?: string; role?: string; typ?: string }>();
    return typeof payload.sub === "string" && isGameplayAccessToken(payload) ? payload.sub : null;
  } catch { return null; }
}

/** Player-facing Warden route: the client's build report at sign-in. */
export function registerWardenPlayerRoutes(app: FastifyInstance, warden: Warden): void {
  app.post<{ Body: { buildId: string; packageName: string; platform: string; contentHash?: string; signingCertSha256?: string; debugger?: boolean } }>("/warden/attest", {
    schema: {
      tags: ["warden"],
      body: {
        type: "object", additionalProperties: false, required: ["buildId", "packageName", "platform"],
        properties: {
          buildId: { type: "string", minLength: 1, maxLength: 64, pattern: "^[A-Za-z0-9._-]+$" },
          packageName: { type: "string", minLength: 1, maxLength: 128 },
          platform: { type: "string", enum: ["android", "ios", "windows", "linux", "macos", "web", "editor"] },
          contentHash: { type: "string", pattern: "^[0-9a-fA-F]{64}$" },
          signingCertSha256: { type: "string", pattern: "^[0-9a-fA-F:]{64,95}$" },
          debugger: { type: "boolean" },
        },
      },
    },
    config: { rateLimit: { max: 10, timeWindow: "1 minute" } },
  }, async (request, reply) => {
    const userId = await verifyPlayer(request);
    if (!userId) return reply.code(401).send({ error: "UNAUTHORIZED" });
    return warden.attest(userId, request.body);
  });
}

const STATUSES = ["clear", "watch", "shadow_limited", "quarantined", "banned"];

/** Admin console Warden routes; `api` is already behind the admin preHandler. */
export function registerWardenAdminRoutes(api: FastifyInstance, warden: Warden, adminIdOf: (r: FastifyRequest) => string, onEconomyChanged?: (userId: string) => Promise<void>): void {
  const sec = { tags: ["admin"], security: [{ bearerAuth: [] }] };
  const uid = { type: "object", required: ["userId"], properties: { userId: { type: "string", format: "uuid" } } };
  const fail = (reply: { code: (n: number) => { send: (b: unknown) => unknown } }, error: unknown) => {
    if (error instanceof StoreError) return reply.code(error.httpStatus).send({ error: error.code });
    throw error;
  };

  api.get<{ Querystring: { status?: WardenStatus; limit?: number } }>("/warden/cases", {
    schema: { ...sec, querystring: { type: "object", additionalProperties: false, properties: { status: { type: "string", enum: STATUSES }, limit: { type: "integer", minimum: 1, maximum: 500 } } } },
  }, async (request) => ({ cases: await warden.cases(request.query.status, request.query.limit ?? 100) }));

  api.get<{ Params: { userId: string } }>("/warden/cases/:userId", { schema: { ...sec, params: uid } },
    async (request) => warden.caseDetail(request.params.userId));

  api.post<{ Params: { userId: string }; Body: { action: "warn" | "ban" | "clear" | "shadow" | "quarantine"; reason: string; banHours?: number } }>("/warden/cases/:userId/action", {
    schema: { ...sec, params: uid, body: { type: "object", additionalProperties: false, required: ["action", "reason"], properties: {
      action: { type: "string", enum: ["warn", "ban", "clear", "shadow", "quarantine"] },
      reason: { type: "string", minLength: 3, maxLength: 200 },
      banHours: { type: "integer", minimum: 1, maximum: 24 * 365 },
    } } },
  }, async (request, reply) => {
    try { return await warden.act(request.params.userId, adminIdOf(request), request.body.action, request.body.reason, request.body.banHours); } catch (e) { return fail(reply, e); }
  });

  api.post<{ Params: { userId: string }; Body: { snapshotId: number; reason: string } }>("/warden/cases/:userId/rollback", {
    schema: { ...sec, params: uid, body: { type: "object", additionalProperties: false, required: ["snapshotId", "reason"], properties: {
      snapshotId: { type: "integer", minimum: 1 }, reason: { type: "string", minLength: 3, maxLength: 200 },
    } } },
  }, async (request, reply) => {
    try {
      const result = await warden.rollback(request.params.userId, adminIdOf(request), request.body.snapshotId, request.body.reason);
      await onEconomyChanged?.(request.params.userId);
      return result;
    } catch (e) { return fail(reply, e); }
  });

  api.post<{ Body: { userId?: string } }>("/warden/scan", {
    schema: { ...sec, body: { type: "object", additionalProperties: false, properties: { userId: { type: "string", format: "uuid" } } } },
    config: { rateLimit: { max: 6, timeWindow: "1 minute" } },
  }, async (request) => warden.scan(new Date(), request.body?.userId ? { userIds: [request.body.userId] } : {}));

  api.get<{ Querystring: { limit?: number } }>("/warden/actions", {
    schema: { ...sec, querystring: { type: "object", additionalProperties: false, properties: { limit: { type: "integer", minimum: 1, maximum: 500 } } } },
  }, async (request) => ({ actions: await warden.recentActions(request.query.limit ?? 100) }));
}
