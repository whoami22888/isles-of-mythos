// t275u admin console. Additive only: five new tables, no change to existing ones.
// - admin_accounts: DB-provisioned administrators (created once via the
//   one-time ADMIN_SETUP_TOKEN flow). ADMIN_USER_IDS env allowlist still works.
// - admin_login_lockouts: failed admin-login counter + lockout per identifier.
// - admin_audit_log: every admin action (login, settings publish/rollback,
//   free shop purchase). No IP or other new PII is stored.
// - game_config_versions: append-only history of live game settings; the
//   newest row is active, rollback appends a copy of an older version.
// - player_sessions: gameplay socket session start/end for aggregate stats
//   (DAU/MAU, session length, retention). user_id only; no IP/device data.
export const up = (pgm) => {
  pgm.createTable("admin_accounts", {
    user_id: { type: "uuid", primaryKey: true, references: "users", onDelete: "CASCADE" },
    created_via: { type: "varchar(32)", notNull: true },
    created_at: { type: "timestamptz", notNull: true, default: pgm.func("CURRENT_TIMESTAMP") },
  });
  pgm.createTable("admin_login_lockouts", {
    identifier: { type: "varchar(254)", primaryKey: true },
    failures: { type: "integer", notNull: true, default: 0 },
    locked_until: { type: "timestamptz" },
    updated_at: { type: "timestamptz", notNull: true, default: pgm.func("CURRENT_TIMESTAMP") },
  });
  pgm.createTable("admin_audit_log", {
    id: { type: "bigserial", primaryKey: true },
    admin_user_id: { type: "uuid", references: "users", onDelete: "SET NULL" },
    action: { type: "varchar(64)", notNull: true },
    details: { type: "jsonb", notNull: true, default: pgm.func("'{}'::jsonb") },
    created_at: { type: "timestamptz", notNull: true, default: pgm.func("CURRENT_TIMESTAMP") },
  });
  pgm.createIndex("admin_audit_log", ["created_at"]);
  pgm.createIndex("admin_audit_log", ["action", "created_at"]);
  pgm.createTable("game_config_versions", {
    version: { type: "serial", primaryKey: true },
    settings: { type: "jsonb", notNull: true },
    created_by: { type: "uuid", references: "users", onDelete: "SET NULL" },
    note: { type: "varchar(200)" },
    rolled_back_from: { type: "integer" },
    created_at: { type: "timestamptz", notNull: true, default: pgm.func("CURRENT_TIMESTAMP") },
  });
  pgm.createTable("player_sessions", {
    id: { type: "uuid", primaryKey: true, default: pgm.func("gen_random_uuid()") },
    user_id: { type: "uuid", notNull: true, references: "users", onDelete: "CASCADE" },
    started_at: { type: "timestamptz", notNull: true, default: pgm.func("CURRENT_TIMESTAMP") },
    ended_at: { type: "timestamptz" },
  });
  pgm.createIndex("player_sessions", ["started_at"]);
  pgm.createIndex("player_sessions", ["user_id", "started_at"]);
};

export const down = (pgm) => {
  pgm.dropTable("player_sessions");
  pgm.dropTable("game_config_versions");
  pgm.dropTable("admin_audit_log");
  pgm.dropTable("admin_login_lockouts");
  pgm.dropTable("admin_accounts");
};
