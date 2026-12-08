// AI Warden: server-side cheat / exploit detection with evidence.
// Additive only. Test / Neon-branch databases until production is approved.
// - warden_players: one row per scored player (score, status, ban window).
// - warden_signals: append-only evidence for every detection (rule, weight, data).
// - warden_actions: append-only log of every mitigation, by the Warden or an admin.
// - warden_snapshots: periodic wallet/inventory snapshots (gain-rate stats and rollback).
// - client_attestations: what each client reported about its build at sign-in.
export const up = (pgm) => {
  pgm.createTable("warden_players", {
    user_id: { type: "uuid", primaryKey: true, references: "users", onDelete: "CASCADE" },
    score: { type: "real", notNull: true, default: 0 },
    status: { type: "varchar(16)", notNull: true, default: "clear" },
    reason: { type: "varchar(200)" },
    ban_until: { type: "timestamptz" },
    last_scan_at: { type: "timestamptz" },
    updated_at: { type: "timestamptz", notNull: true, default: pgm.func("CURRENT_TIMESTAMP") },
  });
  pgm.addConstraint("warden_players", "warden_players_status", { check: "status IN ('clear','watch','shadow_limited','quarantined','banned')" });
  pgm.createIndex("warden_players", ["status", "score"]);
  pgm.createTable("warden_signals", {
    id: { type: "bigserial", primaryKey: true },
    user_id: { type: "uuid", notNull: true, references: "users", onDelete: "CASCADE" },
    rule: { type: "varchar(32)", notNull: true },
    severity: { type: "varchar(8)", notNull: true },
    weight: { type: "real", notNull: true },
    evidence: { type: "jsonb", notNull: true, default: pgm.func("'{}'::jsonb") },
    dedupe_key: { type: "varchar(128)" },
    created_at: { type: "timestamptz", notNull: true, default: pgm.func("CURRENT_TIMESTAMP") },
  });
  pgm.addConstraint("warden_signals", "warden_signals_severity", { check: "severity IN ('LOW','MEDIUM','HIGH','CRITICAL')" });
  pgm.addConstraint("warden_signals", "warden_signals_evidence_size", { check: "octet_length(evidence::text) <= 8192" });
  pgm.createIndex("warden_signals", ["user_id", "created_at"]);
  pgm.createIndex("warden_signals", ["user_id", "dedupe_key"], { unique: true, where: "dedupe_key IS NOT NULL" });
  pgm.createTable("warden_actions", {
    id: { type: "bigserial", primaryKey: true },
    user_id: { type: "uuid", notNull: true, references: "users", onDelete: "CASCADE" },
    actor: { type: "varchar(64)", notNull: true },
    action: { type: "varchar(32)", notNull: true },
    reason: { type: "varchar(200)" },
    details: { type: "jsonb", notNull: true, default: pgm.func("'{}'::jsonb") },
    created_at: { type: "timestamptz", notNull: true, default: pgm.func("CURRENT_TIMESTAMP") },
  });
  pgm.createIndex("warden_actions", ["user_id", "created_at"]);
  pgm.createIndex("warden_actions", ["created_at"]);
  pgm.createTable("warden_snapshots", {
    id: { type: "bigserial", primaryKey: true },
    user_id: { type: "uuid", notNull: true, references: "player_profiles(user_id)", onDelete: "CASCADE" },
    gold: { type: "bigint", notNull: true },
    pearls: { type: "bigint", notNull: true },
    xp: { type: "bigint", notNull: true },
    items: { type: "bigint", notNull: true },
    inventory: { type: "jsonb", notNull: true },
    taken_at: { type: "timestamptz", notNull: true, default: pgm.func("CURRENT_TIMESTAMP") },
  });
  pgm.createIndex("warden_snapshots", ["user_id", "taken_at"]);
  pgm.createTable("client_attestations", {
    id: { type: "bigserial", primaryKey: true },
    user_id: { type: "uuid", notNull: true, references: "users", onDelete: "CASCADE" },
    build_id: { type: "varchar(64)", notNull: true },
    package_name: { type: "varchar(128)", notNull: true },
    platform: { type: "varchar(16)", notNull: true },
    content_hash: { type: "varchar(64)" },
    signing_cert_sha256: { type: "varchar(64)" },
    debugger: { type: "boolean", notNull: true, default: false },
    verdict: { type: "varchar(16)", notNull: true },
    created_at: { type: "timestamptz", notNull: true, default: pgm.func("CURRENT_TIMESTAMP") },
  });
  pgm.createIndex("client_attestations", ["user_id", "created_at"]);
};

export const down = (pgm) => {
  pgm.dropTable("client_attestations");
  pgm.dropTable("warden_snapshots");
  pgm.dropTable("warden_actions");
  pgm.dropTable("warden_signals");
  pgm.dropTable("warden_players");
};
