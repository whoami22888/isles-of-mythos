# Retention loop (Phase 2, part 3)

Everything here is free. Nothing in the retention loop can be bought, and no
reward is random.

## 7-day login chest
- Server: `GET /login-calendar` and `POST /login-calendar/claim` (migration 055, `login_calendar`, `login_calendar_claims`).
- One claim per UTC day. **Missing a day never resets progress**: the next claim is simply the next day in the cycle. After day 7 the cycle repeats.
- Rewards (`LOGIN_REWARDS` in `server/src/retention/retention.ts`, mirrored in `client-godot/gameplay/survival/isles_retention.gd`):
  1. 100 gold
  2. Isles Pass XP boost (+50 % for 30 min)
  3. 20 pearls
  4. 250 gold
  5. Double companion hauls (20 min)
  6. 40 pearls
  7. Tidewatch Sails (calendar-exclusive cosmetic) + 60 pearls
- Client: QUESTS button (red dot when something can be claimed). The chest pops up once a session for returning players, and for new players at the end of Chapter 1 (after the shelter), never in the middle of the opening.

## Daily quests
- Live: the existing `/daily-objectives` routes. A claim now also pays 40 Isles Pass XP through the `onClaimed` hook (idempotent per objective per day).
- Offline: `gather.wood` 10, `gather.stone` 6, `craft.any` 2, counted from real gathering and building. Each claim pays 40 pass XP + 5 pearls.

## First meaningful choice (V3 blueprint)
- After the bond, a split UTC chest in the wreck holds a binding crystal. The objective chain waits on this choice; it is never skipped by gathering or building.
  - **Shatter (mercy):** Silas trusts you; the raft needs 6 timber.
  - **Keep (power):** Tide-Puck works 25 % faster; Silas is wary; the raft needs 10 timber.
- Silas comments on the choice in the Chapter 2 conversation.
- Saved offline (`user://isles_retention.cfg`); posted live via `POST /story/choice` (`player_story_choices`).

## GO auto-path
- A GO chip beside the objective box walks the player to the current goal: the wreck or companion, the chest, the nearest node for a gather goal, or Silas.
- It stops on arrival, on any joystick input, or when you tap STOP. It sidesteps when stuck.
- For a build goal it prompts "Tap BUILD".

## Push notifications (stub)
- `IslesNotifications.plan_session_end()` records the reminders that would be scheduled: the daily chest (20 h after a claim) and boost expiry (10 min before).
- `POST /push/register` stores an FCM token (`push_tokens`). On the server, `LogPushSender` only logs; nothing is sent.

### Shane steps (push; not done, needs your accounts)
1. Create a Firebase project for the game, add the Android app (`applicationId` from `export_presets.cfg`), and download `google-services.json`. Keep it out of git.
2. Add an Android notification plugin to the Gradle build (e.g. a Godot FCM / local-notification plugin; pick one with an MIT/Apache licence) and pass its token to `IslesNotifications.push_token`.
3. Give the server an FCM service-account credential as a secret (Render env var). Then replace `LogPushSender` with an FCM HTTP v1 sender.
4. Android 13+: the plugin must request `POST_NOTIFICATIONS` at a sensible moment (after the first claim), not at launch.
