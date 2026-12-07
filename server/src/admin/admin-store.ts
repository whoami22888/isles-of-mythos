import { timingSafeEqual, createHash } from "node:crypto";
import argon2 from "argon2";
import type { Pool } from "pg";
import { applyGameSettings, DEFAULT_GAME_SETTINGS, validateGameSettings, type GameSettings } from "./game-settings.js";

export const ADMIN_LOCKOUT_THRESHOLD = 5;
export const ADMIN_LOCKOUT_MINUTES = 15;
export const ADMIN_MIN_PASSWORD_LENGTH = 12;

/** Constant-time comparison that does not leak length via early exit. */
export function setupTokenMatches(presented: string, expected: string | null): boolean {
  if (!expected) return false;
  const a = createHash("sha256").update(presented).digest();
  const b = createHash("sha256").update(expected).digest();
  return timingSafeEqual(a, b);
}

/**
 * Server-side admin membership. A user is an administrator when their immutable UUID
 * is in the operator env allowlist (ADMIN_USER_IDS) OR has an admin_accounts row
 * created through the one-time setup flow. Never derived from client input or JWT claims.
 */
export class AdminStore {
  constructor(private readonly db: Pool, private readonly envAdminIds: ReadonlySet<string>) {}

  async isAdmin(userId: string): Promise<boolean> {
    if (this.envAdminIds.has(userId.toLowerCase())) return true;
    const r = await this.db.query("SELECT 1 FROM admin_accounts WHERE user_id=$1", [userId]);
    return (r.rowCount ?? 0) > 0;
  }

  async hasDbAdmin(): Promise<boolean> {
    const r = await this.db.query("SELECT 1 FROM admin_accounts LIMIT 1");
    return (r.rowCount ?? 0) > 0;
  }

  /**
   * One-time first admin creation. Serialised with an advisory lock so two concurrent
   * setup calls cannot both succeed. Returns null when setup has already been done.
   */
  async createFirstAdmin(username: string, email: string, password: string): Promise<{ id: string; username: string } | "TAKEN" | null> {
    const hash = await argon2.hash(password, { type: argon2.argon2id });
    const client = await this.db.connect();
    try {
      await client.query("BEGIN");
      await client.query("SELECT pg_advisory_xact_lock(27501)");
      const existing = await client.query("SELECT 1 FROM admin_accounts LIMIT 1");
      if ((existing.rowCount ?? 0) > 0) { await client.query("ROLLBACK"); return null; }
      const taken = await client.query("SELECT 1 FROM users WHERE username=$1 OR email=$2", [username, email]);
      if ((taken.rowCount ?? 0) > 0) { await client.query("ROLLBACK"); return "TAKEN"; }
      const user = await client.query<{ id: string; username: string }>(
        "INSERT INTO users (username, email, password_hash) VALUES ($1, $2, $3) RETURNING id, username",
        [username, email, hash],
      );
      const row = user.rows[0];
      await client.query("INSERT INTO admin_accounts (user_id, created_via) VALUES ($1, 'setup_token')", [row.id]);
      await client.query("INSERT INTO admin_audit_log (admin_user_id, action, details) VALUES ($1, 'admin.setup', '{}'::jsonb)", [row.id]);
      await client.query("COMMIT");
      return row;
    } catch (error) {
      await client.query("ROLLBACK").catch(() => undefined);
      throw error;
    } finally {
      client.release();
    }
  }

  /** Seconds remaining on a lockout, or 0 when not locked. */
  async lockoutRemaining(identifier: string): Promise<number> {
    const r = await this.db.query<{ remaining: string | null }>(
      "SELECT CEIL(EXTRACT(EPOCH FROM (locked_until - CURRENT_TIMESTAMP)))::text AS remaining FROM admin_login_lockouts WHERE identifier=$1 AND locked_until > CURRENT_TIMESTAMP",
      [identifier],
    );
    return r.rows[0]?.remaining ? Math.max(1, Number(r.rows[0].remaining)) : 0;
  }

  async recordLoginFailure(identifier: string): Promise<void> {
    await this.db.query(
      `INSERT INTO admin_login_lockouts (identifier, failures, locked_until, updated_at) VALUES ($1, 1, NULL, CURRENT_TIMESTAMP)
       ON CONFLICT (identifier) DO UPDATE SET
         failures = CASE WHEN admin_login_lockouts.locked_until IS NOT NULL AND admin_login_lockouts.locked_until <= CURRENT_TIMESTAMP THEN 1 ELSE admin_login_lockouts.failures + 1 END,
         locked_until = CASE
           WHEN admin_login_lockouts.locked_until IS NOT NULL AND admin_login_lockouts.locked_until <= CURRENT_TIMESTAMP THEN NULL
           WHEN admin_login_lockouts.failures + 1 >= $2 THEN CURRENT_TIMESTAMP + ($3 * interval '1 minute')
           ELSE admin_login_lockouts.locked_until END,
         updated_at = CURRENT_TIMESTAMP`,
      [identifier, ADMIN_LOCKOUT_THRESHOLD, ADMIN_LOCKOUT_MINUTES],
    );
    await this.audit(null, "admin.login_failed", { identifier: hashIdentifier(identifier) });
  }

  async recordLoginSuccess(identifier: string, userId: string): Promise<void> {
    await this.db.query("DELETE FROM admin_login_lockouts WHERE identifier=$1", [identifier]);
    await this.audit(userId, "admin.login", {});
  }

  async audit(adminUserId: string | null, action: string, details: Record<string, unknown>): Promise<void> {
    await this.db.query("INSERT INTO admin_audit_log (admin_user_id, action, details) VALUES ($1, $2, $3::jsonb)", [adminUserId, action, JSON.stringify(details)]);
  }

  async auditLog(limit: number): Promise<Array<{ id: string; adminUsername: string | null; action: string; details: unknown; createdAt: string }>> {
    const r = await this.db.query<{ id: string; username: string | null; action: string; details: unknown; created_at: Date }>(
      "SELECT a.id::text, u.username, a.action, a.details, a.created_at FROM admin_audit_log a LEFT JOIN users u ON u.id=a.admin_user_id ORDER BY a.id DESC LIMIT $1",
      [limit],
    );
    return r.rows.map(x => ({ id: x.id, adminUsername: x.username, action: x.action, details: x.details, createdAt: x.created_at.toISOString() }));
  }

  // ---- live game settings (append-only versions) ----

  /** Load the newest settings row into this process. Invalid stored rows fall back to defaults. */
  async loadSettings(): Promise<{ version: number; settings: GameSettings }> {
    const r = await this.db.query<{ version: number; settings: unknown }>("SELECT version, settings FROM game_config_versions ORDER BY version DESC LIMIT 1");
    const row = r.rows[0];
    if (!row) { applyGameSettings(structuredClone(DEFAULT_GAME_SETTINGS), 0); return { version: 0, settings: structuredClone(DEFAULT_GAME_SETTINGS) }; }
    const checked = validateGameSettings(row.settings, DEFAULT_GAME_SETTINGS);
    const settings = checked.ok ? checked.settings : structuredClone(DEFAULT_GAME_SETTINGS);
    applyGameSettings(settings, row.version);
    return { version: row.version, settings };
  }

  async publishSettings(settings: GameSettings, adminUserId: string, note: string | null, rolledBackFrom: number | null): Promise<number> {
    const r = await this.db.query<{ version: number }>(
      "INSERT INTO game_config_versions (settings, created_by, note, rolled_back_from) VALUES ($1::jsonb, $2, $3, $4) RETURNING version",
      [JSON.stringify(settings), adminUserId, note, rolledBackFrom],
    );
    const version = r.rows[0].version;
    applyGameSettings(settings, version);
    await this.audit(adminUserId, rolledBackFrom === null ? "settings.publish" : "settings.rollback", { version, rolledBackFrom, note });
    return version;
  }

  async settingsVersion(version: number): Promise<unknown> {
    const r = await this.db.query<{ settings: unknown }>("SELECT settings FROM game_config_versions WHERE version=$1", [version]);
    return r.rows[0]?.settings ?? null;
  }

  async settingsHistory(limit: number): Promise<Array<{ version: number; createdBy: string | null; note: string | null; rolledBackFrom: number | null; createdAt: string; settings: unknown }>> {
    const r = await this.db.query<{ version: number; username: string | null; note: string | null; rolled_back_from: number | null; created_at: Date; settings: unknown }>(
      "SELECT g.version, u.username, g.note, g.rolled_back_from, g.created_at, g.settings FROM game_config_versions g LEFT JOIN users u ON u.id=g.created_by ORDER BY g.version DESC LIMIT $1",
      [limit],
    );
    return r.rows.map(x => ({ version: x.version, createdBy: x.username, note: x.note, rolledBackFrom: x.rolled_back_from, createdAt: x.created_at.toISOString(), settings: x.settings }));
  }
}

/** Failed-login audit rows store a short hash, not the typed identifier (no new PII). */
export function hashIdentifier(identifier: string): string {
  return createHash("sha256").update(identifier).digest("hex").slice(0, 16);
}
