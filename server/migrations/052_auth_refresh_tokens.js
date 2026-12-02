// Issue #255 P1: single-use, revocable player refresh tokens.
// Each issued refresh JWT's jti is recorded with its rotation family. /auth/refresh
// atomically consumes the presented jti; presenting a consumed, revoked or unknown
// jti is treated as reuse and revokes the whole family.
// Additive only. Refresh JWTs issued before this migration have no row and must
// sign in again (fail closed).
export const up = (pgm) => {
  pgm.createTable("auth_refresh_tokens", {
    jti: { type: "uuid", primaryKey: true },
    user_id: { type: "uuid", notNull: true, references: "users", onDelete: "CASCADE" },
    family_id: { type: "uuid", notNull: true },
    issued_at: { type: "timestamptz", notNull: true, default: pgm.func("CURRENT_TIMESTAMP") },
    expires_at: { type: "timestamptz", notNull: true },
    consumed_at: { type: "timestamptz" },
    revoked_at: { type: "timestamptz" },
  });
  pgm.createIndex("auth_refresh_tokens", "family_id");
  pgm.createIndex("auth_refresh_tokens", "user_id");
};

export const down = (pgm) => {
  pgm.dropTable("auth_refresh_tokens");
};
