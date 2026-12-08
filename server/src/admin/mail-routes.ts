import type { FastifyInstance, FastifyRequest } from "fastify";
import type { Pool } from "pg";
import { isGameplayAccessToken } from "../auth.js";
import type { PlayerStore } from "../player.js";
import { StoreError } from "../storefront/store.js";
import { AdminConsole } from "./console.js";
import type { AdminStore } from "./admin-store.js";

async function verifyPlayer(request: FastifyRequest): Promise<string | null> {
  try {
    const payload = await request.jwtVerify<{ sub?: string; role?: string; typ?: string }>();
    return typeof payload.sub === "string" && isGameplayAccessToken(payload) ? payload.sub : null;
  } catch { return null; }
}

/** Player mailbox: admin mail and broadcasts, attachments claimable once. */
export function registerMailRoutes(app: FastifyInstance, db: Pool, players: PlayerStore, admin: AdminStore, onEconomyChanged?: (userId: string) => void): void {
  const mail = new AdminConsole(db, admin);
  const auth = { tags: ["mail"], security: [{ bearerAuth: [] }] };
  app.get("/mail", { schema: auth, config: { rateLimit: { max: 30, timeWindow: "1 minute" } } }, async (request, reply) => {
    const userId = await verifyPlayer(request);
    if (!userId) return reply.code(401).send({ error: "UNAUTHORIZED" });
    return { mail: await mail.inbox(userId) };
  });
  app.post<{ Params: { mailId: number } }>("/mail/:mailId/claim", {
    schema: { ...auth, params: { type: "object", required: ["mailId"], properties: { mailId: { type: "integer", minimum: 1 } } } },
    config: { rateLimit: { max: 20, timeWindow: "1 minute" } },
  }, async (request, reply) => {
    const userId = await verifyPlayer(request);
    if (!userId) return reply.code(401).send({ error: "UNAUTHORIZED" });
    try {
      await players.ensureProfile(userId);
      return await players.runExclusive(userId, async () => {
        const result = await mail.claimMail(userId, request.params.mailId);
        if (players.get(userId)) { await players.reloadEconomy(userId); onEconomyChanged?.(userId); }
        return result;
      });
    } catch (error) {
      if (error instanceof StoreError) return reply.code(error.httpStatus).send({ error: error.code });
      throw error;
    }
  });
}
