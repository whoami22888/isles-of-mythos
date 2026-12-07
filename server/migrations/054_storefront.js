// Storefront (Phase 2 monetisation, no paid random rewards): owned cosmetics,
// equipped slots, Isles Pass progress/claims, idempotent pass XP events,
// rewarded-ad grants and timed boosts. Real-money receipts reuse
// google_play_purchases (050). Test / Neon-branch databases only until the
// owner approves a production migration.
export const up = (pgm) => {
  pgm.sql("ALTER TABLE player_profiles ADD COLUMN IF NOT EXISTS pearls bigint NOT NULL DEFAULT 0");
  pgm.sql("ALTER TABLE google_play_purchases ADD COLUMN IF NOT EXISTS verification_mode text NOT NULL DEFAULT 'play'");
  pgm.createTable("player_cosmetics", {
    user_id: { type: "uuid", notNull: true, references: "player_profiles(user_id)", onDelete: "CASCADE" },
    item_id: { type: "varchar(64)", notNull: true },
    source: { type: "varchar(32)", notNull: true },
    pearls_spent: { type: "bigint", notNull: true, default: 0 },
    acquired_at: { type: "timestamptz", notNull: true, default: pgm.func("CURRENT_TIMESTAMP") },
  });
  pgm.addConstraint("player_cosmetics", "player_cosmetics_pk", { primaryKey: ["user_id", "item_id"] });
  pgm.createTable("player_equipped", {
    user_id: { type: "uuid", notNull: true, references: "player_profiles(user_id)", onDelete: "CASCADE" },
    slot: { type: "varchar(32)", notNull: true },
    item_id: { type: "varchar(64)", notNull: true },
  });
  pgm.addConstraint("player_equipped", "player_equipped_pk", { primaryKey: ["user_id", "slot"] });
  pgm.createTable("pass_progress", {
    user_id: { type: "uuid", notNull: true, references: "player_profiles(user_id)", onDelete: "CASCADE" },
    season_id: { type: "varchar(32)", notNull: true },
    xp: { type: "integer", notNull: true, default: 0 },
    premium: { type: "boolean", notNull: true, default: false },
  });
  pgm.addConstraint("pass_progress", "pass_progress_pk", { primaryKey: ["user_id", "season_id"] });
  pgm.createTable("pass_xp_events", {
    user_id: { type: "uuid", notNull: true, references: "player_profiles(user_id)", onDelete: "CASCADE" },
    season_id: { type: "varchar(32)", notNull: true },
    source_key: { type: "varchar(128)", notNull: true },
    xp: { type: "integer", notNull: true },
    created_at: { type: "timestamptz", notNull: true, default: pgm.func("CURRENT_TIMESTAMP") },
  });
  pgm.addConstraint("pass_xp_events", "pass_xp_events_pk", { primaryKey: ["user_id", "season_id", "source_key"] });
  pgm.createTable("pass_claims", {
    user_id: { type: "uuid", notNull: true, references: "player_profiles(user_id)", onDelete: "CASCADE" },
    season_id: { type: "varchar(32)", notNull: true },
    tier: { type: "integer", notNull: true },
    track: { type: "varchar(16)", notNull: true },
    claimed_at: { type: "timestamptz", notNull: true, default: pgm.func("CURRENT_TIMESTAMP") },
  });
  pgm.addConstraint("pass_claims", "pass_claims_pk", { primaryKey: ["user_id", "season_id", "tier", "track"] });
  pgm.createTable("ad_rewards", {
    user_id: { type: "uuid", notNull: true, references: "player_profiles(user_id)", onDelete: "CASCADE" },
    request_id: { type: "varchar(128)", notNull: true },
    placement: { type: "varchar(32)", notNull: true },
    verification_mode: { type: "varchar(16)", notNull: true },
    granted_at: { type: "timestamptz", notNull: true, default: pgm.func("CURRENT_TIMESTAMP") },
  });
  pgm.addConstraint("ad_rewards", "ad_rewards_pk", { primaryKey: ["user_id", "request_id"] });
  pgm.createIndex("ad_rewards", ["user_id", "granted_at"]);
  pgm.createTable("player_boosts", {
    user_id: { type: "uuid", notNull: true, references: "player_profiles(user_id)", onDelete: "CASCADE" },
    boost_id: { type: "varchar(32)", notNull: true },
    expires_at: { type: "timestamptz", notNull: true },
  });
  pgm.addConstraint("player_boosts", "player_boosts_pk", { primaryKey: ["user_id", "boost_id"] });
};

export const down = (pgm) => {
  pgm.dropTable("player_boosts");
  pgm.dropTable("ad_rewards");
  pgm.dropTable("pass_claims");
  pgm.dropTable("pass_xp_events");
  pgm.dropTable("pass_progress");
  pgm.dropTable("player_equipped");
  pgm.dropTable("player_cosmetics");
  pgm.sql("ALTER TABLE google_play_purchases DROP COLUMN IF EXISTS verification_mode");
};
