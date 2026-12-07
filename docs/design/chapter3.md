# Chapter 3: Run the Blockade (Phase 2, part 4)

Gemini's HQ-006 outline was still "To do" when this was built, so this is my own draft, built from the V3 blueprint and the canon. When HQ-006 lands it can replace the lines without code changes.

## Beats
| # | Verb | Objective | Line |
|---|------|-----------|------|
| 1 | talk | Set sail with Silas | SILAS: My cutter's moored past the reef. Take the helm, captain. |
| 2 | sail | Sail out past the reef marker | (marker buoy; learn helm and sail) |
| 3 | fight | Sink the UTC privateer | SILAS: Privateer off the bow! Bring her abeam and give her a broadside. |
| 4 | win | Chapter 4: the open sea (coming soon) | SILAS: She's striking her colours! The open sea is ours, captain. |

The meaningful choice that changes Silas's trust is the crystal choice after the bond (Chapter 1). It changes the raft price and Silas's lines, and Tide-Puck's work speed.

## Broadside combat (`gameplay/survival/sail_battle.gd`)
- **Helm:** the left stick. Up means more sail and back means reef in (0.6–7.5 m/s); the sides steer, and turning is slower at low speed.
- **Guns:** PORT and STARBOARD buttons (Q / E on a keyboard). Each side reloads in 3.2 s.
  - A broadside fires 3 balls with real ballistics: gravity, ±3° spread, ±6 % range.
  - When the enemy sits within 42° of the beam and 72 m, the guns lay on its range. Otherwise they fire flat at 36 m.
  - A ball only damages a ship if it actually reaches that ship's hull.
- **Privateer AI:** circles at about 30 m to bring a broadside to bear. It has wider spread (±6°, ±12 %) and reloads in 4.8 s.
- **Damage:** 7 per hit on the privateer, 4 per hit on the cutter (both 100 hull).
- **Losing costs nothing.** Silas limps clear and both hulls reset.
- **Winning:** the privateer lists and sinks. Free rewards: 300 gold, 30 pearls and 120 Isles Pass XP, paid once (offline locally; live via the Phase 5 chapter route).
- **Assets:** CC0 Quaternius pirate Ship_Large for both ships.
  - The privateer gets dark sails with violet stripes, and the player's sail cosmetic tints the canvas. This is a per-ship atlas recolour of palette pixels found from the mesh UVs.
  - Kenney cannon-ball and flag (CC0).
  - The repo's broadside smoke/splinter FX, wake foam and bow spray.
- The island pauses while at sea, and the HUD switches to helm mode (stick, goal, hull bars, gun buttons).

## Live sessions: victory rewards (decision)

The sea battle is simulated on the client, so the server cannot prove a win; it can only check order
(reef before privateer) and a minimum battle time. To keep the server authoritative, a live
`privateer` milestone pays only its normal step pass XP. The 300 gold + 30 pearls + 120 XP victory
bonus is offline-only (paid once, persisted) until the battle is simulated or validated on the server
(`LIVE_VICTORY_REWARD_ENABLED` in `server/src/survival/survival.ts`).
