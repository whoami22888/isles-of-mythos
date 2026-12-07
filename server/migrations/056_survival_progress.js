// Live-mode survival progress (Phase 2, part 5): camp structures, the bonded
// companion's hauling cooldown and story-chapter milestones, so the island loop
// (bond -> camp -> Silas -> raft -> sea battle) is server-authoritative in live
// sessions. Test / Neon-branch databases only until production is approved.
export const up = (pgm) => {
  pgm.createTable("survival_camp_structures", {
    user_id: { type: "uuid", notNull: true, references: "player_profiles(user_id)", onDelete: "CASCADE" },
    structure_id: { type: "varchar(32)", notNull: true },
    x: { type: "real", notNull: true },
    z: { type: "real", notNull: true },
    yaw: { type: "real", notNull: true, default: 0 },
    built_at: { type: "timestamptz", notNull: true, default: pgm.func("CURRENT_TIMESTAMP") },
  });
  pgm.addConstraint("survival_camp_structures", "survival_camp_structures_pk", { primaryKey: ["user_id", "structure_id"] });
  pgm.createTable("survival_companion", {
    user_id: { type: "uuid", primaryKey: true, references: "player_profiles(user_id)", onDelete: "CASCADE" },
    bonded_at: { type: "timestamptz", notNull: true, default: pgm.func("CURRENT_TIMESTAMP") },
    last_haul_at: { type: "timestamptz" },
    hauls_total: { type: "integer", notNull: true, default: 0 },
  });
  pgm.createTable("survival_chapter_steps", {
    user_id: { type: "uuid", notNull: true, references: "player_profiles(user_id)", onDelete: "CASCADE" },
    step_id: { type: "varchar(32)", notNull: true },
    completed_at: { type: "timestamptz", notNull: true, default: pgm.func("CURRENT_TIMESTAMP") },
  });
  pgm.addConstraint("survival_chapter_steps", "survival_chapter_steps_pk", { primaryKey: ["user_id", "step_id"] });
};

export const down = (pgm) => {
  pgm.dropTable("survival_chapter_steps");
  pgm.dropTable("survival_companion");
  pgm.dropTable("survival_camp_structures");
};
