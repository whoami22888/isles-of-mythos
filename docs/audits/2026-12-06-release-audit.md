# Isles of Mythos — release audit, 6 Dec 2026 (AEDT)
Main at audit time: ad1377ea (after #351 #352 #353). Production: Render dep-dca13g3rjlhs738frl60 (5482bfcf) + Neon PG18.

## Per-document verdicts — Drive folder 1t_CysvLVy8NIxz1zT5Q_wE3D5ZNWIbFh (source of truth)
| Doc | Verdict | Why |
|---|---|---|
| Game Design Document (PDF) | PARTIAL | Hits: cold-open naval battle + Leviathan rise/smash -> ASHORE beat (opening_battle.gd), Citadel L15 soft wall (citadel.ts), dual progression, Triumph badges, breeding, guilds/expeditions/guild objectives, daily objectives. Misses: lean-to/campfire + first-night storm + rescue-and-feed companion + cliff reveal are a timing list (onboarding_sequence.gd) not playable scenes in main; Leviathan raids endgame; SvS seasons/newbie shields; the whole 7-tier monetisation ladder (Starter $0.99, Shipwright Queue $4.99, Second Expedition $2.99, Growth Fund $19.99, Tide Card $4.99/mo, Tide Pass $9.99, Prestige Admiral $149.99) has no live store, product catalogue or purchase path. |
| Isles-of-mythos monetisation | MISS (code exists, nothing wired) | anti_hoard_engine.ts, vip_controller.ts, growth_fund.ts, google_play_billing.ts, impulse_store.ts, remote_config.ts, offline_calculator.ts exist with unit tests but are imported by nothing in app.ts/index.ts. No promo/bonus-code endpoint, no admin panel, no live Redis remote config, no F2P velocity floor. Hits: strict server authority, idempotent shop (/shop/purchase), anti-cheat timestamp checks; zero-downtime deploys via Render (not blue-green). |
| Isles of Mythos Ship Render | PARTIAL | Galleon + ocean shader user-approved and present; 60 FPS on S23 Ultra and evidence MP4s still need the device (Shane). |
| Instruction that was the render of the boat | PARTIAL | ocean_surface/opening_cloth shaders, MultiMesh instancer, performance_adapter.gd exist; Shot-A cinematic framing and verification checklist need device footage. |
| Godot memory leak fix | HIT | Headless tests free nodes and quit cleanly (import 0 errors; sweep below); MultiMesh foliage instancer + regression tests. |
| Brian working files / README.md | PARTIAL | 10 Nov phone issues: wreckage/pet (onboarding beats defined, not playable scenes), stuck battle cam (opening_battle.gd now frames per beat, e.g. Leviathan focus), white capsule (player_avatar.gd Kenney rig), crafting false "not enough" (recipes are server-authoritative; re-check on device), debug placeholders — all need S23 re-check. |
| docs-digest/DIGEST.md | PARTIAL | Same gap list; addons it names (Terrain3D, ProtonScatter, Phantom Camera, Jolt, LimboAI) are not installed — project uses its own camera/terrain code instead. |
| phone-recording-review/notes.md | PARTIAL | See README row; needs device verification. |
| recording-review-2026-11-14/FINDINGS.md | PARTIAL | Asks: tempest cold open, cutlass melee vs boarders, crude knife->lean-to->campfire->food, Tide-Puck under wreckage, cliff overlook. Boarding beat exists; the ashore survival chain is not playable yet. |
| scenario_library_counts README v1 (152) / v2 (314) | PARTIAL | Repo ships the 150-scenario B-014 library (now runtime-contract clean, #352). The 314 set with items.json / bestiary / pet_training / 241 chain links is not in the repo; scenarios are not yet offered in play (no WS offer/choose flow). |
| scenario_research_notes.md | HIT (content) | B-014 history_notes trace to these sources. |
| asset-library / ai-3d-assets / assets / build-screenshots / reference-art / Screen recordings | N/A (media) | Reference and asset inventories; licence note: HY3D outputs need commercial-terms confirmation before shipping. |

## Notion (Build Instructions, Master Project Prompt, Retention & Commercial guide 2026-10-17)
PARTIAL. The guide sets cosmetic-first IAP, no pay-to-win, no paid gacha at launch, product analytics (none exist), D1/D7/D30 gates. POLICY CONFLICT (flagged, not overridden): GDD ladder items Shipwright Queue / Island Growth Fund / Tide Card / Prestige Admiral sell speed and resources, which the Notion guide calls pay-to-win; Drive folder takes priority per owner, Google Play / AU loot-box rules are advisory.
| asset-library INVENTORY v1/v2/v3 | PARTIAL | 56 assets graded (24 good / 18 ok / 11 reject); missing period crew humanoids; HY3D (tidepuck, leviathan head, hut, cliff, jungle) commercial terms unconfirmed — must be confirmed before a paid launch. |
| assets/creature-fire NOTES r1–r3 | PARTIAL | Ashore storm fire / dawn chest passes exist on branch feat/opening-sequence (PR #259 draft, opening-island freeze) — NOT on main. |
| Screen recordings (3 mp4) | PARTIAL | 10 Nov clips reviewed in notes.md; 14 Nov 433 MB clip exceeds connector 100 MB cap — still unreviewed. |
| reference-art (key-bay1/2, key-title, key-palm, ref clips) | REFERENCE | Art target: stylised-realistic. Device comparison pending (S23). |

## Verdict
Engineering is solid. The server is authoritative, tests are green, and soak shows gameplay p95 under 17 ms at 1,000 players with no leak. But the game **is not yet one people will pay for**: nothing it offers can be bought, and the most emotional retention beats (wreck, rescue a companion, first night) are not playable on `main`.

## Top changes for retention and revenue (in order)
1. **Wire a real purchase path.** Ship the GDD ladder as a server product catalogue with disclosed fixed contents. Connect `google_play_billing.ts` to a `/store/verify` route backed by a purchases ledger table (new migration). Add the Godot Play Billing plugin and a store screen. Start with the First Voyage Starter ($0.99) and the Tide Card ($4.99/mo, 3,000 Pearls over 30 days, plus VIP). Needs: Play Console products, a service account and a release key (Shane).
2. **Merge the washed-ashore chapter (#259 / feat/opening-sequence).** It contains the storm, campfire, dawn chest and Tide-Puck rescue-and-feed, the GDD's "first bond" moment. That moment is the strongest D1 hook, and today it is held only by the opening-island freeze.
3. **Turn on the B-014 event director.** Offer scenarios over WS (`scenario_offer` and `scenario_choose`), apply outcomes through the existing inventory transaction with a request id, store `lastSeenMs`, and add a Godot event card. The runtime contract and 150 validated scenarios are already merged. This delivers the 3–5 minute payoff and the "seeded per-player director with day/night and weather" asked for on 20 Nov.
4. **Daily login streak and Tide Card claim loop.** A daily reason to open the app that also makes the subscription valuable. Make it optional with catch-up, per the Notion guide.
5. **Activate the dormant economy modules.** Live remote config via Redis (`remote_config.ts`) for price and event tuning without deploys, VIP perks (`vip_controller.ts`), Island Growth Fund milestones (`growth_fund.ts`), anti-hoard raids, and offline earnings (`offline_calculator.ts`). All are already unit-tested.
6. **Promo/bonus-code endpoint and a minimal admin panel.** From the monetisation doc: support creator codes and compensation codes, pushed to the client as a WS state update.
7. **Privacy-minimal product analytics.** Funnel events (tutorial steps, first craft, first purchase) so D1/D7/D30 and conversion can be measured against the Notion gates.
8. **Cosmetics shelf.** Sails, flags, captain outfits and Tide-Puck skins. This satisfies the Notion "cosmetic-first" guardrail alongside the GDD ladder.

## Policy conflicts (flagged, not overridden)
- **Pay-to-win vs the cosmetic-only guardrail.** The GDD ladder sells speed and resources (Shipwright Queue, Growth Fund, Prestige Admiral). The Notion guide says no pay-to-win. The Drive folder is the source of truth, so the ladder stands; keep a F2P velocity floor so it does not become pay-or-quit.
- **Random paid rewards (advisory).** Google Play requires disclosed odds for any paid random reward, and Australian classification treats paid loot boxes as an M/R18+ trigger. The GDD ladder uses fixed contents, so there is no conflict as long as packs stay fixed.
- **Asset licensing.** HY3D free-tier assets (tidepuck, leviathan head, hut, cliff, jungle) need confirmed commercial terms before a paid launch.
## Addendum: remaining Drive files read (02:20 AEDT)
| Doc | Verdict | Why |
|---|---|---|
| build-screenshots (≈106 files incl. opening-build v1–v3.1, passes 2–12) + pass11/pass12 notes | PARTIAL | Describe a washed-ashore chapter (Tide-Puck rescue-and-feed, wreck, branching defeat, cutlass, camera follow, canopy fade, debug log hidden) that exists on branches, NOT on main (washed_ashore.tscn absent; #259 is draft). Stills are llvmpipe, not phone proof. |
| ai-3d-assets (palm/galleon GLBs, renders) | N/A (assets) | palm_v2_mobile used; Hunyuan licence terms unconfirmed. |
| reference-art/skills (9 playbooks: android build/test, licensing, asset production, graphics baseline, input/camera/UI, mobile optimisation, audio, UI, shaders) | PARTIAL | Process guidance. Audio system has no implementation evidence in repo; licensing/provenance playbook needs HY3D terms resolved. |
| creature-fire (r1–r3 notes, flame sheets, sabertooth-tiger-light.glb with licence) | PARTIAL | Ashore fire/dawn chest only on feat/opening-sequence. |
