# Palmon: Survival teardown → Isles of Mythos mapping

Written 7 Dec 2026 (Sydney) for the t277u rebuild. Owner direction: copy the **mechanics, loop and feel** of an already-proven
game. Do **not** copy art, names, UI art, audio or code. Every Isles asset used to deliver these mechanics is free/CC0 and
recorded in `THIRD_PARTY_NOTICES.md`.

## Sources (public only)

| # | Source | What it was used for |
|---|---|---|
| S1 | Game Muse / WeChat hands-on, Lilith soft launch (mp.weixin.qq.com/s/Dzt1on9IMk89uPAqSSTMZw) | First 2 hours, minute-by-minute onboarding, proximity interactions, worker AI, camp-level cap loop |
| S2 | GamingOnPhone beginner guide (gamingonphone.com/guides/palmon-survival-beginners-guide-and-tips/) | Plot expansion, buildings, Strategy vs Character mode |
| S3 | r/mobilegameology review, Feb 2025 | Battle entry, laser-jar capture, squad of 5, breeding traits, gacha hatching, "base feels alive" |
| S4 | Pocket Gamer tips | Capture laser, Storehouse loop, Bullies |
| S5 | BlueStacks beginner + character guides | Worker assignment, logging/mining Palmon, expansion triggers buildings |
| S6 | r/FreeCash, r/PalmonSurvival threads, "Ultimate spending guide" video transcript (youtube yu1cITCW1ec) | Real spend ladder and which packs players say are worth it |
| S7 | Community beginner guides (mturbogamer.com 2026, YouTube b4OU4ZK4f2c) | Auto-pickup, tools-before-armour, capture window. **Lower confidence**: these mix in Palworld-style details; only items confirmed by S1–S5 are treated as fact |

Confidence note: I could not play Palmon on the box (no Android GPU/Play account). Everything below is from the sources above;
the feel targets (timings, distances) are my design numbers, chosen to match what the sources describe.

## 1. The core loop in one line

**Walk into something → your character works it automatically → loot pops and flies into your pack → carry it to a building
→ building turns it into gold/progress → spend to open the next plot → new plot reveals a new building, resource and a wild
creature → beat the creature to tame it → it works the job for you → camp level gates creature level → upgrade camp.**
(S1, S2, S5)

## 2. Minute by minute: first session (S1, S2, S5)

| Time | What Palmon does | Why it works |
|---|---|---|
| 0:00–0:30 | Short arrival beat, then straight into control of the character on a small fenced plot. No long cutscene. | Player is "playing" inside 30 s. |
| 0:30–2:00 | Plant/harvest corn by **walking over the field**. No button. Crops pop into a stack carried on the character's back. | Zero-friction verbs; the stack visibly grows. |
| 2:00–3:00 | Walk onto the shop pad → stack auto-sells, coins fly to the counter. | Instant, visible reward. |
| 3:00–5:00 | Stand on a **locked plot's edge** → coins drain into it with a fill bar → plot opens with a pop, new building rises. | Spending feels physical; every expansion is a mini reveal. |
| 5:00–10:00 | New jobs appear: apple trees, chopping wood, sawmill, milking, eggs. Each is the same "stand near it" verb. | One verb, many skins. |
| ~10:00 | First wild creature found while expanding. Running into it starts a short auto-battle; win = tamed (no capture RNG at the start). | First "pet" moment early. |
| 10:00–20:00 | Tamed creature **auto-works** a job that matches its traits (sow, water, chop). Some are lazy (negative trait) – comedic. | Automation + personality. |
| 20:00+ | Camp level caps creature level; camp upgrade needs other buildings → the long-term build-queue loop. Guild unlock later turns it into a 4X/SLG. | Hook into the monetised timer economy. |

## 3. Movement and camera

- **Palmon:** third-person, high three-quarter follow camera, virtual joystick bottom-left, auto-facing; Strategy Mode (top-down
  camp overview) and Character Mode toggle (S2). No manual camera fiddling needed for core play.
- **Isles (owner spec, overrides Palmon here):** first person by default (t277u: "It's not first person like it's meant to be"),
  automatic camera changes, canopy fades when under trees, cinematic battle cameras, sweeping shots and first-person moments
  (owner memory, 3–11 Nov). So Isles = Palmon's *controls* (left stick, no-fiddle interactions) with an FP view and a cheap
  third-person toggle.
- **Build:** `FirstPersonController` – left virtual stick moves, right-half drag looks, sprint on stick push-to-edge, head bob,
  camera toggle button (FP ↔ TP). Under a tree the canopy fades out (TP) or thins (FP) so the player can see out.

## 4. Harvesting (the thing the owner called "crap")

| Aspect | Palmon (S1, S5, S7) | Isles rebuild |
|---|---|---|
| Input | Proximity: stand next to the node and the character swings automatically; no tap spam. | **Proximity auto-work AND hold-to-work**: look at / stand near a node → the action button pulses; hold it (or just stay in range with Auto-Work on) and the character works it. |
| Animation | Visible chop/mine swing, character faces the node. | FP: tool viewmodel swings on a 0.55 s cycle with wind-up and impact. TP: body plays the work clip. |
| Feedback | Node shakes, chips fly, number pops. | Per hit: node wobble + scale punch, 8–14 chips (wood/stone coloured), impact sound with pitch jitter, camera kick, "+1" popup. |
| Completion | Tree falls / rock breaks, loot pops, auto-pickup. | Node collapses (tree tips over, rock shrinks), 3–6 drop meshes burst out then **fly to the inventory icon** on screen; the counter ticks up with a bounce. Node respawns after N s. |
| Tool tiers | Better tools = faster; tools before armour (S7). Logging creatures boost yield/speed (S5). | Hands → Driftwood Hatchet → Iron Axe / Pickaxe → Steel. Tier = hits needed and yield multiplier; node tier gates which tool works (palm needs hatchet, iron rock needs pickaxe 2). |
| Carry | Items stack on the character's back. | HUD resource strip with animated counters (backpack stack is a later item). |
| Server authority | n/a | The client only plays feedback; when a session is live the completion sends the existing `gather` intent and the server's ack is the truth (GDD: "the mobile app is a visual terminal"). Offline sandbox uses the local rules for screenshots/tests only. |

## 5. Creature taming

- Palmon: run into a wild creature → pre-battle → squad of up to 5 (no duplicates) fights; your jar laser adds damage; keep the
  laser on the target when it faints to capture (S3, S4). Early captures are guaranteed (S1); later ones use crafted catchers
  with a fail chance that grants tokens (S7, lower confidence). Captured creatures auto-work jobs by trait; breeding passes
  traits (S3).
- Isles mapping: the GDD's "rescue and feed an injured companion" first bond stays (tidepuck). Then: wild Mythos visible in the
  world → contact starts a short auto-battle with the companion → the player's "tide lantern" beam (our version of the jar) must be
  on the target at the knock-out → bonded. Bonded Mythos are assigned to Lumber Mill / Forge / Farm exactly like GDD §3
  ("assign Fire/Earth Mythos for speed"). **Not built in this run** (gap list).

## 6. Base building

- Palmon: no free placement early; **expanding a plot makes its building appear** (S3, S5). Camp (town hall) gates everything;
  Sawmill, Storehouse, Shop, Hospital, Hatchery/Nursery (breeding), research lab, power plant.
- Isles mapping: Citadel = Camp; Lumber Mill & Forge = Sawmill; Storage Vault = Storehouse; Breeding Pen = Nursery; Shipwright is
  ours. Adopt "pay at the plot edge to reveal the building" for the first 20 minutes, then the existing build-queue/timer system.
  **Not built in this run** (gap list).

## 7. Monetisation hooks (S6)

What players say is worth buying, in order: **Build Queue 2 ($2.99) / Queue 3 ($9.99)**, **second research slot ($9.99)**,
**Lifetime pass ($29.99)**, monthly pass ($14.99), first-purchase creature pack ($4.99), weekly camp supply ($9.99), growth fund
($19.99). Premium currency → VIP points; VIP shop resets weekly; season battle pass + weekly pass feed gacha orbs; pack offers pop
when a camp upgrade starts. Players complain late timers take weeks (the pressure that sells speed-ups).

Isles already has the matching ladder in the GDD (First Voyage Starter, Shipwright Queue, Second Expedition, Growth Fund, Tide
Card, Tide Pass, Prestige Admiral). Missing hooks to add later: **offer popped at the moment a big upgrade starts**, VIP level
shop with weekly reset, lifetime pass. The rebuild's job here is the thing that makes people *want* to stay long enough to buy:
a fun, juicy first 10 minutes.

## 8. What we copy vs what we must not

Copy: proximity verbs, walk-over pickups, loot-flies-to-UI, plot-edge spending, auto-working creatures with traits, camp-level
cap loop, squad auto-battle + beam capture, spend ladder structure.
Do not copy: Palmon creature designs/names, Lilith/Ursa UI art, icons, audio, text, store art, the word "Palmon", "Pallite",
"Palcatcher", or any of their code.

## Takeaways from Shane's Gemini chat (7 Dec 2026)
- The game is **Palmon: Survival mechanics plus Call of Dragons strategy**: survival harvesting, capture and creature labour up front; base, territory and KvK behind it.
- Godot 4.x **Mobile renderer**, with 60 FPS on the S23 Ultra as a hard target.
- Avoid the "asset flip" look: one art direction across all CC0 kits (shared cel-PBR shader, palette, sun and post). This is implemented as `IslesArtDirection`.
- Hybrid monetisation: rewarded video, VIP convenience, season pass, 14-day LiveOps with boss raids.
- **V3 supersedes V2** (owner correction t279u). The full V3 text and spec are in `commercial-blueprint-v3.md`; the merged view is in `source-of-truth.md`.
- The Codex sailing work (migration 040) is already on main and was not redone.
