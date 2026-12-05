# B-014 scenario library: contract decisions

Decided by the owner on 2026-12-06 (AEDT), who accepted Grok Bot's recommendations. These four decisions clear every runtime contract gap the B-014 validator reported: before, 174 gaps; now, `python3 scripts/validate_b014_scenarios.py --strict` passes with 0.

The library now lives at `server/src/scenarios/b014-scenario-library.json`, so the server build ships it. The runtime contract is in `server/src/scenarios/scenarios.ts`, with tests in `scenarios.test.ts`.

| # | Question | Options | Chosen | Why |
|---|---|---|---|---|
| 1 | Item IDs: 92 refs across 24 keys, none of them `ResourceId`s | (a) map to canonical `ResourceId`s, (b) a separate scenario item catalogue, (c) remove the keys | **(a) map to canonical ResourceIds, with no aliases at runtime.** Keys with no honest equivalent are removed. | One economy. Scenario rewards land in the same inventory that buildings, crafting, the shop and anti-cheat already validate. A second catalogue would need its own storage, UI and balancing before any scenario could pay out. |
| 2 | Weather: 37 triggers using 10 free-text values, with no enum or consumer | (a) approve an enum and add a consumer, (b) null every weather trigger | **(a) `WEATHER_STATES` = clear, calm, rain, wind, storm**, plus `DAY_PHASES` = day, night | Weather-gated events give the world variety and a reason to return. That is a retention lever, so we keep it rather than delete it. Night describes the time of day, not the weather, so it moves to `trigger.phase`. The server-side `weatherFor(worldSeed, time)` is deterministic per 30-minute window, so every instance agrees. |
| 3 | `next_event`: 8 links point at scenarios that do not exist | (a) author the 8 follow-ups now, (b) null them until authored | **(b) null them** | Never point at content that does not exist. The validator and the runtime parser both reject dangling links, so a follow-up has to be authored before it can be linked. |
| 4 | Negative item deltas: 37, with no debit rule | (a) fail when short, (b) clamp at 0 | **(a) fail, never clamp.** A choice is offered only if the player holds the largest debit any of its outcomes can take, and `applyOutcome` throws `SCENARIO_INSUFFICIENT_RESOURCES` rather than going negative | Clamping would let a broke player pick a "pay 3 timber" option for free, which is an exploit and also makes paying feel meaningless. Failing keeps choices honest and matches server-authoritative inventory everywhere else. |

## Applied mapping (decision 1)

| Scenario key(s) | ResourceId |
|---|---|
| food, provisions, crew_rations, reef_food, eggs, fresh_water, water | `resource.food` |
| fish, dried_fish | `resource.fish` |
| timber, driftwood, salvage, rope, dry_kindling, kindling, tinder | `resource.wood` |
| iron, tool | `resource.iron` |
| coin, silver | `resource.gold` |
| shell | `resource.coral` |
| chart_fragment | `resource.ancient-relics` |
| feather, powder | removed (no canonical equivalent; 1 ref each) |

When several keys in one outcome map to the same resource, their deltas are summed, and any that sum to zero are dropped.

## Weather normalisation (decision 2)

dry → clear (2), windy → wind (1), dry_wind → wind (1), hail → storm (1), night → `phase: "night"` with weather null (2). The other values were already in the enum.

## Not in this change

The library and its contract are ready, but nothing in play offers scenarios yet. Wiring them into the live game is still to do: a WebSocket offer and choose flow, a per-player `lastSeenMs` store, and a Godot event card. That work is tracked in `docs/PRODUCTION_READINESS.md`.
