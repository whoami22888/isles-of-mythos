# Isles of Mythos — Source of Truth (merged, 7 Dec 2026 AEDT)

Owner direction (Shane, 7 Dec): "I want to make money, I want it addictive, I want it on par with other
games with its graphics and story line." Precedence when sources disagree:

1. **ISLES OF MYTHOS: ULTIMATE COMMERCIAL MASTER BLUEPRINT V3** + full spec
   (`docs/design/commercial-blueprint-v3.md`), the newest owner-approved spec.
2. Owner messages from 6–7 Dec: copy **Palmon: Survival** mechanics, loop and feel (not its art, names or
   code); first person; real animated people; a better intro (`docs/design/palmon-teardown.md`).
3. Drive folder `1t_CysvLVy8NIxz1zT5Q_wE3D5ZNWIbFh`: GDD v1.0 "Sunken Tides" (story arc and opening),
   the monetisation doc, and Brian's phone-review notes (verdicts in `iom-release/AUDIT-20261206-full.md`).
4. Notion: Build Instructions (scope, creature rules, the 2026-10-17 retention guide), Agent Orchestrator
   (B-012/B-013/B-014 story and flow), Control Centre, Claude Lab, and Progress & Revision Notes
   (engineering logs only).

Hard safety rules (never overridden): server-authoritative economy, no prod deploy, no secrets in git, no
protected migrations (029/036/052) or paid services without Shane, store law and platform compliance.

## 1. What each AI did (from the Notion logs)
- **Claude** (Oct): lead and integrator, set up the exact-SHA gates and the M1 "first playable loop"
  (VISION-001). Later superseded.
- **Codex**: exact-head reviewer and PR repair, plus the sailing work (migration 040 is already on main).
  Often blocked by review quota.
- **GPT** (Nov): reviews, the performance root cause (auth p95 is 517 ms at 1k players, a diagnostic and not
  an SLO pass), the B-013 story/flow redesign, and the B-014 scenario library (120–150 scenarios, merged in #352).
- **Gemini** (Dec): the V2 and then V3 commercial blueprint.
- **Grok Bot / Brian**: build lead since 24 Nov. Built the opening, washed-ashore, Tide-Puck, outpost and raids on
  `feat/opening-sequence` (draft #259, never merged; frozen by the owner's "stop polishing the opening" order).
  Then the Dec rebuild: PR #356 (FP survival plus Palmon harvesting) and #357 (intro).

## 2. Product identity
Mobile-first, persistent, server-authoritative **survival → creature → base → fleet → guild-war MMO**.
Mechanically it is Palmon: Survival (first-session survival, capture, creature labour) plus Call of
Dragons / Rise of Kingdoms (base, territory, KvK). Godot 4.7.2, **Mobile renderer**, target
**60 FPS / 16.67 ms on the Galaxy S23 Ultra** (V3 wins over the Notion 30 FPS quality-mode proposal),
ANR <0.47 %, crash <1.09 %.

## 3. Storyline (canon)
Arc: **Lost Home → Rebuilt Ship & Crew → Master of Mythos → Leviathan Slayer.**
- **Act 1, Cold open.** The *Mythos Wake* fights a UTC (privateer company) galleon: load, aim, fire, then cutlass
  against boarders. The **Leviathan** rises and destroys both ships.
- **Act 1, Washed ashore** (volcanic island). Wake on the beach, scavenge driftwood, chop and mine
  (Palmon-style), build a lean-to and campfire, and survive the first-night storm.
- **First bond.** Rescue and feed the injured sea-creature companion **Tide-Puck**. It levels on its own,
  tracks rare resources, warns of hazards and works nodes. V3 adds: force-capture the first companion
  within 0–3 minutes.
- **World reveal.** A cliff overlook shows survivor camps, ancient ruins and the distant Leviathan storm.
- **Act 2, "Gathering the Scattered".** The outpost (Mill, Dock, Forge, Watchtower, Barracks, Palisade), a message
  in a bottle from **Silas**, a raft, the rescue of Silas, the crew joining, and a privateer flag on the horizon.
- **Mystery thread.** UTC **dark-binding crystals** that enslave Mythos, and what Silas knows. Factions: **UTC**,
  **Tideborn remnants**, **free pirate crews**. Choices (mercy or ruthlessness, who you rescue) move
  `utc_heat`, `tideborn_trust`, `free_crew_renown` and `crystal_exposure`. A reactive threat director picks
  encounters; there is no "level 2 → horn → identical raid".
- **Endgame.** Leviathan raids, guild expeditions, KvK seasons.

## 4. First 30 minutes (V3 table, merged with GDD and B-013)
| Min | Beat | Status in rebuild |
|---|---|---|
| 0–3 | Naval battle → Leviathan → washed ashore; first companion bonded | Intro rebuilt (#357). Survival island FP (#356). Companion: M2 |
| 3–10 | Harvest (Palmon hit/drop/auto-work); companion assigned to a logging node, hauls | Harvesting done (#356). Companion work: M2 |
| 10–20 | Scout ship; broadside vs AI | Existing sailing (040) on main; broadside not in rebuild |
| 20–30 | Guild, territory marker, LiveOps | Server modules exist; not in rebuild flow |

## 5. Art direction (one look, no asset flip)
- **Stylised-realistic cel-PBR.** Every CC0 kit model (Quaternius humans, ships, props; Kenney tools; Grab3D
  palms) goes through **one shader**, `cel_stylized_pbr_mobile` via `IslesArtDirection`, with one palette ramp: shadow
  (0.46, 0.5, 0.62), mid (0.93, 0.9, 0.82), highlight (1.0, 0.97, 0.88), and warm rim (1.0, 0.86, 0.62).
  Photogrammetry scenery (Poly Haven rock and fern) keeps PBR under the same sun.
- **V3 sun** #FFF2D6, energy 1.8, pitch −38°, yaw 135° in the world. Cinematics may keep their own key direction
  with V3 colour and energy (otherwise the deck shots turn to glare).
- Juice: 2-frame (33 ms) hit-stop and micro-shake on impacts. No glowing highlights on scavengeable objects
  (Shane). Impostor LOD by screen-pixel height (>180 / 60–180 / <60 px, 15 % hysteresis) is not yet built.
- Reference floor: Drive reference-art (key-bay, key-title, key-palm) and the 10 s reference MP4.

## 6. Monetisation and retention (V3 wins, with the compliance guardrails kept)
- **V3 ladder:** $0.99 starter; VIP (2× offline buffer to 24 h, +50 % cargo, fleet recall); $49.99 VIP Season Pass;
  rewarded video (−30 min timers); 14-day LiveOps/KvK with boss raids; global broadcast "flex" tickers; Dragon and Mermaid
  crew via 0.5 % gacha or the pass; 15-minute limited deals. GDD ladder items (Shipwright Queue $4.99, Growth Fund
  $19.99, Tide Card $4.99/mo, Tide Pass $9.99, Prestige Admiral $149.99) fold into this. Prices are shown in AUD at
  store-local conversion.
- **Conflicts resolved:** V3 overrides the Notion 2026-10-17 "cosmetic-only, no paid gacha at launch" guardrail.
  These stay as non-negotiable legal/platform constraints:
  - Google Play odds disclosure for any paid random item;
  - Australian classification: a paid loot box means an M rating minimum, and simulated gambling means R18+. **Decision needed
    from Shane: paid gacha forces at least M in AU**;
  - server-verified receipts and a ledger, refunds, no deceptive price discrimination (the 15-minute deal is the same price
    for everyone, with a visible timer);
  - a F2P velocity floor, so it is never pay-or-quit;
  - nothing paid goes live without Shane's release authorisation.
- **Retention gates** (hypotheses): D1 ≥30 %, D7 ≥10 %, D30 ≥4 %. Instrument funnel events first.

## 7. Engineering constraints
Server (Fastify/Node/PG18/Redis) is authoritative for inventory, rewards, captures and purchases; the client only
displays results. Reuse the existing modules (vip_controller, growth_fund, google_play_billing, remote_config,
offline_calculator, B-014 scenarios). The rebuild uses free CC0/MIT assets only, with provenance and sha256 in
`client-godot/assets/rebuild/PROVENANCE.md`. HY3D models (the Tide-Puck HY3D mesh, hut, cliff) have unconfirmed
commercial terms and are **not** used.

## 8. Open questions for Shane
1. Paid gacha (V3) vs the AU M/R18+ classification: accept the rating, or sell Dragon/Mermaid only through the fixed-content pass?
2. Merge or retire the frozen `feat/opening-sequence` (#259)? The rebuild re-implements the first bond with CC0 assets instead.
3. Play Console products, service account and release key for real billing.
