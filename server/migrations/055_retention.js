// Retention (Phase 3): 7-day login calendar (missing a day never resets progress),
// story choices (first meaningful choice at the wreck) and push-token registration
// for future reminders. Test / Neon-branch databases until production is approved.
export const up = (pgm) => {
  pgm.createTable("login_calendar", {
    user_id: { type: "uuid", primaryKey: true, references: "player_profiles(user_id)", onDelete: "CASCADE" },
    days_claimed: { type: "integer", notNull: true, default: 0 },
    last_claim_day: { type: "date" },
  });
  pgm.createTable("login_calendar_claims", {
    user_id: { type: "uuid", notNull: true, references: "player_profiles(user_id)", onDelete: "CASCADE" },
    claim_day: { type: "date", notNull: true },
    calendar_day: { type: "integer", notNull: true },
    claimed_at: { type: "timestamptz", notNull: true, default: pgm.func("CURRENT_TIMESTAMP") },
  });
  pgm.addConstraint("login_calendar_claims", "login_calendar_claims_pk", { primaryKey: ["user_id", "claim_day"] });
  pgm.createTable("player_story_choices", {
    user_id: { type: "uuid", notNull: true, references: "player_profiles(user_id)", onDelete: "CASCADE" },
    choice_id: { type: "varchar(48)", notNull: true },
    value: { type: "varchar(32)", notNull: true },
    chosen_at: { type: "timestamptz", notNull: true, default: pgm.func("CURRENT_TIMESTAMP") },
  });
  pgm.addConstraint("player_story_choices", "player_story_choices_pk", { primaryKey: ["user_id", "choice_id"] });
  pgm.createTable("push_tokens", {
    user_id: { type: "uuid", notNull: true, references: "player_profiles(user_id)", onDelete: "CASCADE" },
    platform: { type: "varchar(16)", notNull: true },
    token: { type: "text", notNull: true },
    updated_at: { type: "timestamptz", notNull: true, default: pgm.func("CURRENT_TIMESTAMP") },
  });
  pgm.addConstraint("push_tokens", "push_tokens_pk", { primaryKey: ["user_id", "platform"] });
};

export const down = (pgm) => {
  pgm.dropTable("push_tokens");
  pgm.dropTable("player_story_choices");
  pgm.dropTable("login_calendar_claims");
  pgm.dropTable("login_calendar");
};
