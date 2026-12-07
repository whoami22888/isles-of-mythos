# Mobile game playbook: how successful mobile games run dynamics, story and art (applied to Isles)

Sources:
- ChatGPT's cited competitor research B-013, verified against its links: Palmon Survival, Whiteout Survival,
  Last Day on Earth, Rise of Kingdoms / Call of Dragons, Sea of Conquest, Genshin, State of Survival and
  Sea of Thieves. A copy is kept at /workspace/iom-release/notion-read/gpt_reply_B013.md. Raw copy: the Notion "GPT" pages.
- GameAnalytics, *2026 Mobile & PC Gaming Benchmarks*.
- The V3 commercial blueprint.
- HQ research tasks IOM-HQ-004 and IOM-HQ-003 (Jim and Fo) add per-game detail; when they come back,
  results are verified here before use.

Rule for this doc: every benchmark is a market figure, not a promise. Competitor retention for specific titles
is not public, so none is claimed.

## 1. Benchmarks we design against
- **Market median (GameAnalytics 2026, 16k+ games):** about 22 % D1, under 4 % D7, 0.7–0.8 % D30.
- **Top quartile:** just over 30 % D1, 6–7 % D7.
- **Isles soft-launch targets (audit):** D1 ≥ 30 %, D7 ≥ 10 %, D30 ≥ 4 %.
- Most D1 loss happens in the **first session**. The first 10 minutes are the product.

## 2. Core loop (what top survival/collector games share)
| Horizon | What the player does | Isles implementation |
|---|---|---|
| 30 s | Hit, collect, number pops up, sound, shake | Harvest swings with hit-stop, chips, fly-to-HUD counters (PR #356) |
| 3–5 min micro-loop | Gather → craft/build → see the world change | Wood/stone/fibre → campfire → shelter (PR #359) |
| 10–20 min session | Explore, a story beat, a creature, a fight | Wreck → Tide-Puck bond → camp → "smoke inland" hook (PRs #358/#359) |
| Daily/weekly | Base upgrades, timed events, guild projects | V3 LiveOps / guild, **not yet built** |

**Palmon's specific hook:** the creature *does the work for you*. A bonded companion that chops, mines and
hauls is the reason to catch more. Isles: Tide-Puck assists, works when the player idles, and hauls wood
(PR #358).

## 3. Progression
- **Progression unlocks capability, not stats.** A campfire unlocks night safety, a shelter unlocks the storm
  beat, a dock unlocks routes, and Tide-Puck skills reveal tracks. Stat-only inflation is the most common
  complaint (Palworld's level-30 grind; Genshin artifact farming).
- **Always exactly one visible next goal with live progress.** Whiteout Survival, State of Survival, LDoE and
  Palmon all pin a quest tracker top-left. A player who doesn't know what to do next quits.
- **Chapters, not an endless list.** A named chapter with a progress bar gives completion pressure and a clean
  break for the session-end hook.

## 4. Retention hooks (ethical versions only)
- **Good:** an unfinished chapter goal, an offline production cap ("Tide-Puck gathered 40 wood while you
  were away"), cliffhanger story beats, a login calendar with catch-up, and asynchronous world events with
  long windows.
- **Avoid:** energy walls, attendance taxes, loss of progress for a missed timer, and paid power in PvP.
  These are the top complaint themes in the Whiteout, RoK and State of Survival discussions in B-013.
- **AU compliance:** paid random loot means an M classification minimum in Australia. See
  source-of-truth.md, open question 1.

## 5. Narrative pacing
- **Show the fantasy immediately.** Do the action first (the ship battle and the leviathan) and the lore later.
  Isles' intro: a 60–70 s animated-crew battle with a wreck (PR #357).
- **Story in short lines, not cutscenes.** Mobile players are often muted. Use subtitles of at most 2 lines
  and 60 characters, triggered by actions (first harvest, bond, camp complete). Done, with lines reviewed by
  GPT (HQ-001).
- **End every session on a question.** "Smoke inland. Someone's made camp. UTC privateers?" leads into
  Chapter 2 with Silas (dialogue tasked to GPT as HQ-005).
- **First meaningful choice before minute five** (B-013 principle 2). Not yet built. Proposal: at the wreck,
  free Tide-Puck *or* salvage the crystal-chest. The choice changes Silas's trust in Chapter 2.

## 6. Art direction
- **One look beats many good assets.** A shared shader, palette, sun and post on everything. Isles: the
  `IslesArtDirection` cel-PBR shader, V3 palette, sun #FFF2D6 and rim light.
- Asset flips look cheap because each pack brings its own colours. Fix them with a regrade, not a tint;
  example: the weathered Kenney colormap.
- **Read at thumb distance.** Use chunky silhouettes, saturated creature colours against a desaturated
  environment, and **no glow on gatherables** (owner rule).
- **Hero beats get the budget.** Spend it on the companion, the intro ship and the camp fire at dusk.

## 7. Mobile UI conventions
- Left thumb moves (floating joystick); the right side holds one big context action button plus 2–3
  secondaries.
- Resource chips go top-left, with the quest tracker directly under them, so the eye path is
  resources → goal.
- Context actions change their label (CHOP, FREE, FEED, FIRE) instead of adding buttons.
- Subtitles go bottom-centre, clear of the thumbs.

## 8. Applied in this rebuild (verified)
- **Chapter 1 objective tracker** (`gameplay/survival/objective_tracker.gd`): one goal with a counter,
  a chapter progress bar, a chime on completion, and an end on the Chapter 2 hook. Steps can complete out
  of order, and the tracker only reads state, so it is safe for the server-authoritative live mode.
  - Test: `tests/objective_chain_test.gd` (8/8 steps).
  - Screenshot: `/workspace/iom-release/rebuild-shots/v23-wreck_fp.png`.
- The companion as worker (Palmon hook), action-triggered subtitles, a cliffhanger, hit-stop juice, and one
  art direction: all in PRs #356–#359.

## 8b. HQ research added (IOM-HQ-004, Jim, public sources cited in the HQ doc)
- An always-visible next goal is near-universal: a persistent quest bar, a "Go" auto-navigate button and map
  markers. Palmon instead uses three parallel loops with red-dot prompts. Isles keeps the single tracker and
  adds a world cue (the smoke column) for travel goals.
- Day-7 kit: a 7-day login calendar (Whiteout: a Mythic hero; Sea of Conquest: a premium reward), daily
  missions, and a free daily pull. Palmon and LDoE use events and timed chests instead. For Isles this is
  server-side work, not built yet.
- Story openings: long unskippable cutscenes draw complaints, and short hands-on openings rate best. Isles
  uses a 60–70 s intro followed by action-triggered subtitles, with NPC talk you can tap through (Silas).
- Complaints common to all five games: pay-to-win, long timers, misleading ads and grind. Design against
  these (see section 4).

## 8c. Chapter 2 applied
- Smoke column as a diegetic waypoint, visible above the cliffs from the beach.
- Silas: tap-to-advance talk and a raft fetch-quest with live counters.
- Privateer sail cliffhanger: a session-end question.
- Renders: `v30-smoke_view`, `v27-silas_meet`, `v28-silas_fp`, `v30fp-privateer`.

## 9. Next (not done)
- First meaningful choice at the wreck.
- Offline "while you were away" haul (server route needed).
- Chapter 3 (outline tasked to Gemini as IOM-HQ-006).
- A "Go" auto-path button on the tracker.
- Login calendar.
- Instrumentation: first choice, first reward, second same-day session, D1/D7/D30.
