// Chapter 4 timed voyages (Gull Rock rescue): each player's best time per voyage
// per week (the weekly board) and every run (evidence for the Warden). The
// client sails the voyage, so these rows are never used to pay currency.
// Test / Neon-branch databases only until production is approved.
export const up = (pgm) => {
  pgm.createTable("survival_voyage_records", {
    user_id: { type: "uuid", notNull: true, references: "player_profiles(user_id)", onDelete: "CASCADE" },
    voyage_id: { type: "varchar(32)", notNull: true },
    week_start: { type: "date", notNull: true },
    best_seconds: { type: "real", notNull: true },
    stars: { type: "smallint", notNull: true },
    runs: { type: "integer", notNull: true, default: 1 },
    // Set by the Warden or an admin: kept for evidence, left off the board.
    hidden: { type: "boolean", notNull: true, default: false },
    updated_at: { type: "timestamptz", notNull: true, default: pgm.func("CURRENT_TIMESTAMP") },
  });
  pgm.addConstraint("survival_voyage_records", "survival_voyage_records_pk", { primaryKey: ["user_id", "voyage_id", "week_start"] });
  pgm.addConstraint("survival_voyage_records", "survival_voyage_records_stars", { check: "stars BETWEEN 0 AND 3" });
  pgm.createIndex("survival_voyage_records", ["voyage_id", "week_start", "best_seconds"]);
  pgm.createTable("survival_voyage_runs", {
    id: "id",
    user_id: { type: "uuid", notNull: true, references: "player_profiles(user_id)", onDelete: "CASCADE" },
    voyage_id: { type: "varchar(32)", notNull: true },
    seconds: { type: "real", notNull: true },
    stars: { type: "smallint", notNull: true },
    created_at: { type: "timestamptz", notNull: true, default: pgm.func("CURRENT_TIMESTAMP") },
  });
  pgm.createIndex("survival_voyage_runs", ["user_id", "created_at"]);
  // Server-recorded voyage starts: a result needs an unused run id from the
  // same player, and the server's own clock bounds the claimed time.
  pgm.createTable("survival_voyage_starts", {
    id: { type: "uuid", primaryKey: true, default: pgm.func("gen_random_uuid()") },
    user_id: { type: "uuid", notNull: true, references: "player_profiles(user_id)", onDelete: "CASCADE" },
    voyage_id: { type: "varchar(32)", notNull: true },
    started_at: { type: "timestamptz", notNull: true, default: pgm.func("CURRENT_TIMESTAMP") },
    finished_at: { type: "timestamptz" },
  });
  pgm.createIndex("survival_voyage_starts", ["user_id", "started_at"]);
};

export const down = (pgm) => {
  pgm.dropTable("survival_voyage_starts");
  pgm.dropTable("survival_voyage_runs");
  pgm.dropTable("survival_voyage_records");
};
