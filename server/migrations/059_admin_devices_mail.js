// Admin console part 2 (Phase 3). Additive only. Test / Neon-branch databases until approved.
// - admin_devices: "remember this device" tokens for the admin login. Only the
//   SHA-256 of each token is stored; tokens rotate on every use and expire.
// - player_mail: admin mail to one player (user_id) or everyone (user_id NULL),
//   with optional attachments (gold, pearls, items, a cosmetic) claimable once.
// - player_mail_claims: per-player read/claim record (also for broadcasts).
export const up = (pgm) => {
  pgm.createTable("admin_devices", {
    id: { type: "uuid", primaryKey: true, default: pgm.func("gen_random_uuid()") },
    admin_user_id: { type: "uuid", notNull: true, references: "users", onDelete: "CASCADE" },
    token_hash: { type: "char(64)", notNull: true, unique: true },
    label: { type: "varchar(64)", notNull: true },
    created_at: { type: "timestamptz", notNull: true, default: pgm.func("CURRENT_TIMESTAMP") },
    last_used_at: { type: "timestamptz" },
    expires_at: { type: "timestamptz", notNull: true },
    revoked_at: { type: "timestamptz" },
  });
  pgm.createIndex("admin_devices", ["admin_user_id", "created_at"]);
  pgm.createTable("player_mail", {
    id: { type: "bigserial", primaryKey: true },
    user_id: { type: "uuid", references: "users", onDelete: "CASCADE" },
    subject: { type: "varchar(80)", notNull: true },
    body: { type: "varchar(1000)", notNull: true },
    attachments: { type: "jsonb", notNull: true, default: pgm.func("'{}'::jsonb") },
    created_by: { type: "uuid", references: "users", onDelete: "SET NULL" },
    created_at: { type: "timestamptz", notNull: true, default: pgm.func("CURRENT_TIMESTAMP") },
    expires_at: { type: "timestamptz" },
  });
  pgm.createIndex("player_mail", ["user_id", "created_at"]);
  pgm.createTable("player_mail_claims", {
    mail_id: { type: "bigint", notNull: true, references: "player_mail", onDelete: "CASCADE" },
    user_id: { type: "uuid", notNull: true, references: "users", onDelete: "CASCADE" },
    claimed_at: { type: "timestamptz", notNull: true, default: pgm.func("CURRENT_TIMESTAMP") },
  });
  pgm.addConstraint("player_mail_claims", "player_mail_claims_pk", { primaryKey: ["mail_id", "user_id"] });
};

export const down = (pgm) => {
  pgm.dropTable("player_mail_claims");
  pgm.dropTable("player_mail");
  pgm.dropTable("admin_devices");
};
