# Chapter 4: The Scattered Crew (Phase 3, step 2)

Act 2 of the canon is "Gathering the Scattered": the outpost, a message in a bottle, the crew joining and a
privateer flag on the horizon. No HQ outline exists for this chapter (Notion search, 8 Dec 2026), so this is my own
draft from the canon, written so the lines can be swapped later without code changes.

## Story beats
| # | Step id | Verb | Objective | Beat |
|---|---|---|---|---|
| 1 | `bottle` | find | Open the message in a bottle | A bottle washes up after the battle. WREN (the Wake's gunner): "Three of us live. The UTC hold us on Gull Rock, loading crystals. Come quick." |
| 2 | `rescue_first` | choose | Who do you save first? | **Second meaningful choice.** Wren the gunner (guns reload 15 % faster) or Tobias the shipwright (outpost builds cost 25 % less timber). Both get rescued; the choice decides who trusts you most. Stored as story choice `rescue_first`. |
| 3 | `dock` | build | Build the Dock | First outpost building (canon list: Mill, **Dock**, Forge, **Watchtower**, ...). Kenney Pirate Kit dock platform at the shore. |
| 4 | `castaways` | sail | Rescue the castaways (0/3) | Rescue voyage: three castaways on driftwood near Gull Rock. Ease off the sail (under 3 m/s) beside each one to haul them aboard. Timed and starred (3★ under 90 s, 2★ under 150 s), with a personal best. |
| 5 | `gull_rock` | fight | Break the Gull Rock blockade | A tougher UTC brig (130 hull, faster reload) guards the rock. Same broadside combat, same "losing costs nothing". |
| 6 | `muster` | talk | Muster the crew at camp | The rescued crew stand at the fire. Talking to them shows the crew roster (name, role, perk). |
| 7 | `watchtower` | build | Build the Watchtower | Kenney Pirate Kit tower on the camp rise. |
| 8 | `hook5` | cliffhanger | Chapter 5: The Crystal Fleet (coming soon) | From the tower: the UTC flagship *Sovereign* on the horizon, towing chains into a storm where the Leviathan thrashes. SILAS: "They're not hunting it, captain. They're **binding** it." |

## Loops (why it is sticky)
- **One goal at a time** with live progress (0/3 castaways), a chime and pass XP on every step (existing tracker).
- **Mastery and competition:** the rescue voyage is timed and starred; the best time is the player's record and is
  posted to the weekly "Gull Rock Rescue" board when live. The server enforces a floor (45 s) and the Warden flags
  outliers. Replays are free and pay pass XP only once, so the board is about skill and status, not grinding.
- **Choice and identity:** the second choice changes a perk and the crew's lines; the roster makes the crew personal.
- **Social:** the roster's "Recruit a friend" slot (invite code, stubbed until the social service is live) and the
  board are the social and competitive hooks the V3 blueprint asks for in minutes 20–30.
- **Cliffhanger:** the chapter ends on the *Sovereign* binding the Leviathan, which sets up Chapter 5.

## Revenue (Google Play compliant)
- **Cosmetics:** "Gull Rock Gold" sails (earned free with 3★, a status flex everyone can earn); "Wake Bosun's Coat"
  outfit on the premium Isles Pass (tier 12).
- **Offer:** "Scattered Crew Bundle" A$7.99, one time, fixed contents (Wake Bosun's Coat early, Gull Rock Gold
  sails, 250 pearls). Shown once after the muster and in the shop. Same price for everyone, no random items.
- **Rewarded ad:** "Fair winds" before a voyage: +50 % pass XP for 30 minutes (uses the existing `pass_xp` boost and
  the daily ad cap).
- **No paid loot boxes, no hard pay-to-win:** every gameplay perk in the chapter is earned by playing; paid items are
  cosmetic or convenience that is also free (the pass XP boost is free via a rewarded ad).

## Server (live mode)
- `CHAPTER_STEPS` gains the chapter 4 steps in order. Dock and watchtower are `camp` builds that spend server inventory
  (recipes in `CAMP_RECIPES`, timber lowered by the shipwright choice). `rescue_first` requires the story choice.
- `castaways` needs at least 45 s after `dock`; `gull_rock` needs `MIN_BATTLE_SECONDS` after `castaways`, the same as
  the privateer. As in Chapter 3 the client-simulated voyage pays pass XP only when live.
- Rescue times: `survival_voyage_records` (migration 057, best time and stars per voyage) feed the weekly board.
