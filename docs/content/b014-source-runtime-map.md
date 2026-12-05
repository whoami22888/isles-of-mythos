# B-014 source attribution and runtime compatibility map

**Task:** ORCH-20261201-0301  
**Scope:** GPT-owned content/specification work only. No code, loader, schema, runtime integration, merge, main-story change or protected path.  
**Repository:** `whoami22888/isles-of-mythos`  
**Main base SHA:** `36ae616b7bcd3161e4028da134f26247c9e5e32b`  
**Content branch:** `content/b014-scenario-library-20261130`  
**Content branch HEAD before this document:** `e7be352e9888afbd921749a7019bbe493ead59a6`  
**Scenario JSON blob (current after editorial correction):** `90328517bb16a9d96aba7bec9aaf7b0fa3f2917c`

> **Update 2026-12-06:** the four runtime contract decisions this map lists as open are now resolved. See [B014_CONTRACT_DECISIONS.md](B014_CONTRACT_DECISIONS.md). The library moved to `server/src/scenarios/b014-scenario-library.json` with canonical ResourceIds, so the item keys quoted below are the authored originals.

## Result

**Latest content-contract correction — 2026-12-01:** Starting from branch HEAD `296c9cd328b799ca810471bbd989d7094eeb956b`, all non-null `effects.unlock` placeholders and all unregistered local `effects.spawn` labels were cleared to `null` in the updated scenario JSON blob `013a7b77c189bcbe474602d5f09c5e43c7edc624`. This follows the B-014 Notion requirement to omit unlocks until an authoritative research-skill ID exists and to use only current `WorldEventType` values. No lossy item aliases or invented spawn mappings were applied. The branch remains content-only and unintegrated.

**Latest editorial correction — 2026-12-01:** On JSON commit `8cf3ecde460f44c6751a82718c969321ec9a64aa` (blob `90328517bb16a9d96aba7bec9aaf7b0fa3f2917c`), replaced 24 repeated generic outcome lines across `B014-CAST-115`, `B014-PIR-116`, `B014-WEATHER-117` and `B014-FACTION-118` with choice-specific outcomes. Outcome probabilities, effect objects, scenario IDs, source notes and runtime-facing fields were unchanged. Targeted JSON validation passed: 150 unique scenario IDs/titles, 300 choices, 288 two-outcome and 12 three-outcome choices, all probability sums equal 1.0, no intro line exceeds 60 characters, and no non-null unlock or spawn values. The original compact one-line JSON serialization was preserved. No CI or runtime integration was run for this content-only edit.

The branch contains 150 scenarios across nine categories. This map supplies a scenario-by-scenario source trail and separates contextual evidence from fictional invention. It does **not** claim that a cited source documents a scenario, character, choice, item reward or outcome. Source links support only the stated historical, archaeological, seamanship or survival context.

- Scenario IDs: 150 unique.
- Category counts: pirate 34; castaway 35; sea 8; weather 11; discovery 21; mystery 7; wildlife 11; faction 21; mythos 2.
- Choices: two per scenario.
- Outcomes: 288 choices have two outcomes; 12 have three.
- Probability sums: all choice outcome sums are 1.0.
- Intro lines: none exceed 60 characters.
- Non-null `trigger.needs_item`: 0.
- Non-null `effects.unlock`: 0 (unapproved placeholders cleared).
- Non-null `effects.spawn`: 0 (unregistered local encounter labels cleared).
- Existing `history_note` values with a direct URL: 18/150. This companion map supplies links/statuses for the rest; it has not rewritten the JSON notes.
- Attribution status: 94 context-linked; 56 explicitly fictional/no-claim; 0 require further source work.

## Source register

| Ref | Source | Use and limitation |
|---|---|---|
| PIR-BNA | [Bahamas National Archives — Woodes Rogers and Nassau](https://cdn.bahamas.gov.bs/tenant/tenantbahamasnationalarchives/documents/All%20Documents/woodes-rogers-20240612150828.pdf) | Archival context for Rogers's 1718 arrival, pardon and enforcement at Nassau. |
| PIR-HALAC | [HALAC — Creole Ecologies, Feral Customs (2022)](https://doi.org/10.32991/2237-2717.2022v12i1.p353-387) | Peer-reviewed historical/ecological study relevant to buccaneer networks and Tortuga. |
| PIR-PORTS | [Sailing the Black Flag — Pirate Ports and Informal Economies](https://sailingtheblackflag.com/themes/pirate-ports-and-informal-economies/) | Secondary context for havens, victuallers, receivers and trade networks. |
| CAS-TROM | [MNHN / Inrap — Tromelin, l'île des esclaves oubliés](https://www.mnhn.fr/fr/exposition/tromelin-ile-des-esclaves-oublies) | Official museum/archaeology account of the enslaved Malagasy survivors, material culture and survival. |
| CAS-TROM-FISH | [Béarez et al. — Fishing for survival: Tromelin Island (2019)](https://onlinelibrary.wiley.com/doi/full/10.1002/oa.2763) | Peer-reviewed archaeozoological evidence for fishing, spearing/harpooning and tidal-pool gathering. |
| CAS-TROM-BIRD | [The Use of Avian Resources by the Forgotten Slaves of Tromelin (2013)](https://onlinelibrary.wiley.com/doi/abs/10.1002/oa.2380) | Peer-reviewed evidence for seabird, egg and feather use by Tromelin survivors. |
| PIR-FLAGS | [Sailing the Black Flag — Flags and the Jolly Roger](https://sailingtheblackflag.com/themes/flags-and-the-jolly-roger/) | Secondary synthesis of flag use and intimidation. |
| PIR-GUNNERY | [Sailing the Black Flag — Weapons and Gunnery](https://sailingtheblackflag.com/themes/weapons-and-gunnery/) | Secondary synthesis of shipboard weapons and attack context. |
| PIR-LOC | [Library of Congress — Golden Age of Piracy guide](https://guides.loc.gov/golden-age-of-piracy) | Curated research guide and primary-source pointers; broad period context. |
| CAS-ROGERS | [Woodes Rogers — A Cruising Voyage Round the World (1712), Wellcome Collection](https://works.www.wellcomecollection.org/works/bn8uxpvc) | Primary-era voyage account including Alexander Selkirk and maritime conditions. |
| CAS-SELKIRK | [Lapham's Quarterly — Castaway (Alexander Selkirk)](https://www.laphamsquarterly.org/sea/castaway) | Secondary presentation of Selkirk's rescue account; pair with Rogers for primary-era context. |
| PIR-ARTICLES | [Sailing the Black Flag — Pirate Articles](https://sailingtheblackflag.com/themes/pirate-articles/) | Secondary synthesis; crew-specific articles, shares and discipline, not a universal code. |
| PIR-CAREEN | [Royal Museums Greenwich — Heaving Down (careening)](https://www.rmg.co.uk/collections/objects/rmgc-object-144862) | Museum object documenting a vessel heeled over for lower-hull cleaning/maintenance. |
| CAS-ADA-NPS | [U.S. National Park Service — Ada Blackjack: Stranded on Wrangel Island](https://www.nps.gov/articles/000/ada-blackjack-stranded-on-wrangel-island.htm) | Official historical summary of hunting, trapping, shelter, stove-making, observation and rescue. |
| WTH-RMG-VICT | [Royal Museums Greenwich — Sustaining the Empire project](https://www.rmg.co.uk/sites/default/files/Sustaining_the_Empire_project.pdf) | Museum research on naval victualling and provisioning. |
| DSC-NATGEO | [National Geographic — Pirate wreck archaeology and limits of identification](https://www.nationalgeographic.fr/histoire/butins-terres-et-mers-ce-que-larcheologie-nous-apprend-des-pirates) | Secondary reporting on pirate-era shipwreck archaeology; tentative identifications must remain tentative. |
| PIR-NARA | [U.S. National Archives — 1718 piracy trial minutes](https://www.archives.gov/atlanta/highlights/piracy) | Archival court record for Stede Bonnet and piracy prosecutions. |
| PIR-LOC-BONNET | [Library of Congress — Stede Bonnet and the Golden Age of Piracy, Part Two](https://blogs.loc.gov/law/2022/12/stede-bonnet-and-the-golden-age-of-piracy-part-two/) | Library of Congress summary of Bonnet's capture, battle, marooning and trial. |
| CAS-ADA-DART | [Dartmouth Digital Collections — Ada Blackjack diary](https://www.library.dartmouth.edu/digital/digital-collections/collating-wrangel-island/ada-blackjack-diary) | Primary diary source; Arctic survival analogue, not a tropical-island account. |
| SEA-NOAA-RIP | [NOAA — Rip Currents](https://www.noaa.gov/jetstream/ocean/rip-currents) | Official explanation of rip-current channels and visible foam/debris indicators. |
| PIR-NAV | [Sailing the Black Flag — Navigation and Seamanship](https://sailingtheblackflag.com/themes/navigation-and-seamanship/) | Secondary context for pilotage, navigation and seamanship. |
| WLD-DCCEEW-TURTLE | [Australian DCCEEW — Light pollution and turtles](https://www.dcceew.gov.au/campaign/light-pollution/turtles) | Official Australian guidance on artificial light, turtle nesting and hatchling orientation. |
| SEA-NWS-FOG | [U.S. National Weather Service — Boating in Fog](https://www.weather.gov/safety/fog-boating) | Official boating safety guidance for sudden fog and reduced visibility. |

## Scenario-by-scenario attribution

| Scenario ID | Title | Status | Source refs | Attribution note |
|---|---|---|---|---|
| `B014-PIR-001` | A Harbor That Sells to Both Sides | Context only | [PIR-BNA](https://cdn.bahamas.gov.bs/tenant/tenantbahamasnationalarchives/documents/All%20Documents/woodes-rogers-20240612150828.pdf), [PIR-HALAC](https://doi.org/10.32991/2237-2717.2022v12i1.p353-387), [PIR-PORTS](https://sailingtheblackflag.com/themes/pirate-ports-and-informal-economies/) | Haven, trade and political-economy context only. |
| `B014-CAST-001` | The Reef at Low Water | Context only | [CAS-TROM](https://www.mnhn.fr/fr/exposition/tromelin-ile-des-esclaves-oublies), [CAS-TROM-FISH](https://onlinelibrary.wiley.com/doi/full/10.1002/oa.2763), [CAS-TROM-BIRD](https://onlinelibrary.wiley.com/doi/abs/10.1002/oa.2380) | Tromelin archaeological survival context; the specific encounter is invented. |
| `B014-PIR-002` | The False Colors | Context only | [PIR-FLAGS](https://sailingtheblackflag.com/themes/flags-and-the-jolly-roger/), [PIR-GUNNERY](https://sailingtheblackflag.com/themes/weapons-and-gunnery/), [PIR-LOC](https://guides.loc.gov/golden-age-of-piracy) | Maritime deception/weapon context only. |
| `B014-CAST-002` | A Sail on the Horizon | Context only | [CAS-ROGERS](https://works.www.wellcomecollection.org/works/bn8uxpvc), [CAS-SELKIRK](https://www.laphamsquarterly.org/sea/castaway) | Selkirk account context; this is not a reenactment. |
| `B014-PIR-003` | The Articles on the Table | Context only | [PIR-ARTICLES](https://sailingtheblackflag.com/themes/pirate-articles/), [PIR-LOC](https://guides.loc.gov/golden-age-of-piracy) | Crew articles, shares or discipline context only; crew rules varied. |
| `B014-PIR-004` | Careen Before the Squall | Context only | [PIR-CAREEN](https://www.rmg.co.uk/collections/objects/rmgc-object-144862) | Careening/hull-maintenance context only. |
| `B014-CAST-003` | The Last Dry Kindling | Context only | [CAS-ADA-NPS](https://www.nps.gov/articles/000/ada-blackjack-stranded-on-wrangel-island.htm), [CAS-TROM](https://www.mnhn.fr/fr/exposition/tromelin-ile-des-esclaves-oublies) | Broad survival analogues only; do not transfer Arctic/Tromelin details as tropical facts. |
| `B014-CAST-004` | Birds Above the Ridge | Context only | [CAS-TROM](https://www.mnhn.fr/fr/exposition/tromelin-ile-des-esclaves-oublies), [CAS-TROM-FISH](https://onlinelibrary.wiley.com/doi/full/10.1002/oa.2763), [CAS-TROM-BIRD](https://onlinelibrary.wiley.com/doi/abs/10.1002/oa.2380) | Tromelin archaeological survival context; the specific encounter is invented. |
| `B014-SEA-001` | The Reef's Narrow Window | Context only | [CAS-TROM](https://www.mnhn.fr/fr/exposition/tromelin-ile-des-esclaves-oublies), [CAS-TROM-FISH](https://onlinelibrary.wiley.com/doi/full/10.1002/oa.2763) | Tromelin wreck-survival context only. |
| `B014-WEATHER-001` | Roof Against the Trade Wind | Context only | [CAS-ROGERS](https://works.www.wellcomecollection.org/works/bn8uxpvc) | Woodes Rogers voyage/weather record is context only; it does not validate this fictional island storm. |
| `B014-DISC-001` | Iron Beneath the Wreck | Context only | [CAS-TROM](https://www.mnhn.fr/fr/exposition/tromelin-ile-des-esclaves-oublies), [DSC-NATGEO](https://www.nationalgeographic.fr/histoire/butins-terres-et-mers-ce-que-larcheologie-nous-apprend-des-pirates) | Archaeological salvage/material-reuse context only; no specific wreck identification implied. |
| `B014-MYST-001` | A Mark Under the Salt | Fictional / no historical claim | — | The note explicitly treats the encounter/artifact as invented or makes no historical claim. |
| `B014-PIR-005` | Colours at the Bar | Context only | [PIR-NARA](https://www.archives.gov/atlanta/highlights/piracy), [PIR-LOC-BONNET](https://blogs.loc.gov/law/2022/12/stede-bonnet-and-the-golden-age-of-piracy-part-two/), [PIR-LOC](https://guides.loc.gov/golden-age-of-piracy) | Capture, trial or prize-taking context only. |
| `B014-PIR-006` | The Share Before Sailing | Context only | [PIR-ARTICLES](https://sailingtheblackflag.com/themes/pirate-articles/), [PIR-LOC](https://guides.loc.gov/golden-age-of-piracy) | Crew articles, shares or discipline context only; crew rules varied. |
| `B014-PIR-007` | Careen on the Falling Tide | Context only | [PIR-CAREEN](https://www.rmg.co.uk/collections/objects/rmgc-object-144862) | Careening/hull-maintenance context only. |
| `B014-PIR-008` | A Prisoner at the Rail | Context only | [PIR-LOC](https://guides.loc.gov/golden-age-of-piracy) | Source supports the historical/practical context only; the scenario itself is invented. |
| `B014-CAST-005` | The Limpet Shelf | Context only | [CAS-TROM](https://www.mnhn.fr/fr/exposition/tromelin-ile-des-esclaves-oublies), [CAS-TROM-FISH](https://onlinelibrary.wiley.com/doi/full/10.1002/oa.2763), [CAS-TROM-BIRD](https://onlinelibrary.wiley.com/doi/abs/10.1002/oa.2380) | Tromelin archaeological survival context; the specific encounter is invented. |
| `B014-WEATHER-001-ALT` | A Roof Before the Wind | Context only | [CAS-ADA-DART](https://www.library.dartmouth.edu/digital/digital-collections/collating-wrangel-island/ada-blackjack-diary) | Ada Blackjack diary is an Arctic survival analogue only; the storm and shelter are invented. |
| `B014-WIL-001` | Tracks at the Freshwater Pool | Context only | [CAS-ADA-DART](https://www.library.dartmouth.edu/digital/digital-collections/collating-wrangel-island/ada-blackjack-diary) | Source supports the historical/practical context only; the scenario itself is invented. |
| `B014-FACTION-001` | A Stranger's Share | Context only | [PIR-ARTICLES](https://sailingtheblackflag.com/themes/pirate-articles/), [PIR-LOC](https://guides.loc.gov/golden-age-of-piracy) | Crew articles/shares/watchkeeping context only; no universal pirate code implied. |
| `B014-PIR-009` | The Articles at Dawn | Context only | [PIR-ARTICLES](https://sailingtheblackflag.com/themes/pirate-articles/), [PIR-LOC](https://guides.loc.gov/golden-age-of-piracy) | Crew articles, shares or discipline context only; crew rules varied. |
| `B014-CAST-006` | Water Behind the Stone | Context only | [CAS-ADA-DART](https://www.library.dartmouth.edu/digital/digital-collections/collating-wrangel-island/ada-blackjack-diary) | Source supports the historical/practical context only; the scenario itself is invented. |
| `B014-SEA-002` | A Lantern Beyond the Shoal | Fictional / no historical claim | — | The note explicitly treats the encounter/artifact as invented or makes no historical claim. |
| `B014-MYST-002` | The Bell That Answers | Fictional / no historical claim | — | The note explicitly treats the encounter/artifact as invented or makes no historical claim. |
| `B014-PIR-010` | The Pilot's Price | Context only | [PIR-NARA](https://www.archives.gov/atlanta/highlights/piracy), [PIR-LOC-BONNET](https://blogs.loc.gov/law/2022/12/stede-bonnet-and-the-golden-age-of-piracy-part-two/), [PIR-LOC](https://guides.loc.gov/golden-age-of-piracy) | Capture, trial or prize-taking context only. |
| `B014-CAST-007` | A Goat Path Above the Tide | Context only | [CAS-ROGERS](https://works.www.wellcomecollection.org/works/bn8uxpvc), [CAS-SELKIRK](https://www.laphamsquarterly.org/sea/castaway) | Selkirk's goat hunting is documented in the Rogers account; this trail and encounter are invented. |
| `B014-WIL-002` | Feathers in the Drift | Context only | [CAS-TROM-BIRD](https://onlinelibrary.wiley.com/doi/abs/10.1002/oa.2380) | Tromelin seabird/egg/feather evidence; not evidence for the invented species/event. |
| `B014-WEATHER-002` | The Wind Shift at Dusk | Context only | [CAS-ROGERS](https://works.www.wellcomecollection.org/works/bn8uxpvc) | Voyage/weather log context only; it does not validate this fictional storm. |
| `B014-DISC-002` | The Seam Packed with Oakum | Context only | [PIR-CAREEN](https://www.rmg.co.uk/collections/objects/rmgc-object-144862) | Careening/hull-maintenance context only. |
| `B014-FACTION-002` | A Share for the Wounded | Context only | [PIR-ARTICLES](https://sailingtheblackflag.com/themes/pirate-articles/), [PIR-LOC](https://guides.loc.gov/golden-age-of-piracy) | Crew articles/shares/watchkeeping context only; no universal pirate code implied. |
| `B014-SEA-003` | The Wreck's Second Gift | Context only | [CAS-TROM](https://www.mnhn.fr/fr/exposition/tromelin-ile-des-esclaves-oublies), [CAS-TROM-FISH](https://onlinelibrary.wiley.com/doi/full/10.1002/oa.2763) | Tromelin wreck-survival context only. |
| `B014-MYST-003` | The Ledger with Two Tallies | Fictional / no historical claim | — | The note explicitly treats the encounter/artifact as invented or makes no historical claim. |
| `B014-CASTAWAY-009` | The Shade That Holds | Context only | [CAS-TROM](https://www.mnhn.fr/fr/exposition/tromelin-ile-des-esclaves-oublies), [CAS-TROM-FISH](https://onlinelibrary.wiley.com/doi/full/10.1002/oa.2763), [CAS-TROM-BIRD](https://onlinelibrary.wiley.com/doi/abs/10.1002/oa.2380) | Tromelin archaeological survival context; the specific encounter is invented. |
| `B014-WEATHER-009` | The Squall's First Gust | Context only | [CAS-ROGERS](https://works.www.wellcomecollection.org/works/bn8uxpvc) | Voyage/weather log is broad maritime context only; no specific squall is claimed. |
| `B014-WILDLIFE-009` | The Crab Beneath the Log | Context only | [CAS-TROM-FISH](https://onlinelibrary.wiley.com/doi/full/10.1002/oa.2763) | Tromelin fishing/intertidal-resource evidence; the specific animal/event is invented. |
| `B014-DISCOVERY-009` | The Bottle in the Root | Fictional / no historical claim | — | The note explicitly treats the encounter/artifact as invented or makes no historical claim. |
| `B014-FACTION-009` | The Share at Sundown | Context only | [PIR-ARTICLES](https://sailingtheblackflag.com/themes/pirate-articles/), [PIR-LOC](https://guides.loc.gov/golden-age-of-piracy) | Crew articles/shares/watchkeeping context only; no universal pirate code implied. |
| `B014-PIRATE-009` | A False Flag at the Headland | Context only | [PIR-FLAGS](https://sailingtheblackflag.com/themes/flags-and-the-jolly-roger/), [PIR-GUNNERY](https://sailingtheblackflag.com/themes/weapons-and-gunnery/), [PIR-LOC](https://guides.loc.gov/golden-age-of-piracy) | Maritime deception/weapon context only. |
| `B014-SEA-009` | The Rope Under the Wash | Context only | [SEA-NOAA-RIP](https://www.noaa.gov/jetstream/ocean/rip-currents) | Official rip-current/foam-line context only. |
| `B014-MYSTERY-009` | The Mark Beneath the Pitch | Fictional / no historical claim | — | The note explicitly treats the encounter/artifact as invented or makes no historical claim. |
| `B014-CASTAWAY-011` | The Split Water Jar | Context only | [CAS-ADA-NPS](https://www.nps.gov/articles/000/ada-blackjack-stranded-on-wrangel-island.htm), [CAS-TROM](https://www.mnhn.fr/fr/exposition/tromelin-ile-des-esclaves-oublies) | Broad survival analogues only; do not transfer Arctic/Tromelin details as tropical facts. |
| `B014-PIRATE-012` | A Prize Crew's Bargain | Context only | [PIR-NARA](https://www.archives.gov/atlanta/highlights/piracy), [PIR-LOC-BONNET](https://blogs.loc.gov/law/2022/12/stede-bonnet-and-the-golden-age-of-piracy-part-two/), [PIR-LOC](https://guides.loc.gov/golden-age-of-piracy) | Capture, trial or prize-taking context only. |
| `B014-WEATHER-013` | The Hail on the Ridge | Fictional / no historical claim | — |The scenario JSON explicitly labels this encounter as fictional and its practical detail as general context; no historical event is claimed. |
| `B014-WILDLIFE-014` | The Crab in the Cookpot | Fictional / no historical claim | — |The scenario JSON explicitly labels this encounter as fictional and its practical detail as general context; no historical event is claimed. |
| `B014-FACTION-015` | The Flag at the Storehouse | Fictional / no historical claim | — | The note explicitly treats the encounter/artifact as invented or makes no historical claim. |
| `B014-DISCOVERY-016` | The Flint in the Hearth | Context only | [CAS-ADA-NPS](https://www.nps.gov/articles/000/ada-blackjack-stranded-on-wrangel-island.htm) | Castaway fire/tool adaptation context only. |
| `B014-MYSTERY-017` | The Name Cut Backwards | Fictional / no historical claim | — | The note explicitly treats the encounter/artifact as invented or makes no historical claim. |
| `B014-SEA-018` | The Sounding Line Goes Slack | Context only | [PIR-NAV](https://sailingtheblackflag.com/themes/navigation-and-seamanship/), [SEA-NOAA-RIP](https://www.noaa.gov/jetstream/ocean/rip-currents) | Sounding/seamanship and current-hazard context only; this incident is invented. |
| `B014-PIRATE-019` | The False Lantern | Context only | [PIR-FLAGS](https://sailingtheblackflag.com/themes/flags-and-the-jolly-roger/), [PIR-GUNNERY](https://sailingtheblackflag.com/themes/weapons-and-gunnery/), [PIR-LOC](https://guides.loc.gov/golden-age-of-piracy) | Maritime deception/weapon context only. |
| `B014-CASTAWAY-020` | The Dry Line | Context only | [CAS-ADA-NPS](https://www.nps.gov/articles/000/ada-blackjack-stranded-on-wrangel-island.htm), [CAS-TROM](https://www.mnhn.fr/fr/exposition/tromelin-ile-des-esclaves-oublies) | Broad survival analogues only; do not transfer Arctic/Tromelin details as tropical facts. |
| `B014-WEATHER-021` | The Windward Cut | Context only | [CAS-ROGERS](https://works.www.wellcomecollection.org/works/bn8uxpvc) | Voyage/weather log context only; it does not validate this fictional storm. |
| `B014-DISCOVERY-022` | The Copper Rivet | Context only | [CAS-TROM](https://www.mnhn.fr/fr/exposition/tromelin-ile-des-esclaves-oublies), [DSC-NATGEO](https://www.nationalgeographic.fr/histoire/butins-terres-et-mers-ce-que-larcheologie-nous-apprend-des-pirates) | Archaeological salvage/material-reuse context only; no specific wreck identification implied. |
| `B014-CASTAWAY-023` | The Last Dry Wick | Context only | [CAS-ADA-NPS](https://www.nps.gov/articles/000/ada-blackjack-stranded-on-wrangel-island.htm), [CAS-TROM](https://www.mnhn.fr/fr/exposition/tromelin-ile-des-esclaves-oublies) | Broad survival analogues only; do not transfer Arctic/Tromelin details as tropical facts. |
| `B014-WEATHER-024` | The Tide Turns Black | Context only | [CAS-ROGERS](https://works.www.wellcomecollection.org/works/bn8uxpvc) | Voyage/weather log context only; it does not validate this fictional storm. |
| `B014-WILDLIFE-025` | Tracks at the Water Jar | Fictional / no historical claim | — | Animal/event is invented or intentionally unspecified; no species claim is made. |
| `B014-DISCOVERY-026` | The Chart Under the Slab | Fictional / no historical claim | — | The note explicitly treats the encounter/artifact as invented or makes no historical claim. |
| `B014-CASTAWAY-027` | The Salted Seed Pouch | Fictional / no historical claim | — |The scenario JSON explicitly labels this encounter as fictional and its practical detail as general context; no historical event is claimed. |
| `B014-FACTION-028` | A Flag at the Freshwater | Fictional / no historical claim | — | The note explicitly treats the encounter/artifact as invented or makes no historical claim. |
| `B014-SEA-029` | The Sounding at Low Water | Context only | [PIR-NAV](https://sailingtheblackflag.com/themes/navigation-and-seamanship/) | Navigation/seamanship context only. |
| `B014-MYSTERY-030` | The Scratched Brass Token | Fictional / no historical claim | — | The note explicitly treats the encounter/artifact as invented or makes no historical claim. |
| `B014-PIR-031` | The Surgeon's Chest | Context only | [PIR-ARTICLES](https://sailingtheblackflag.com/themes/pirate-articles/), [PIR-LOC](https://guides.loc.gov/golden-age-of-piracy) | Crew articles, shares or discipline context only; crew rules varied. |
| `B014-CAST-032` | The Tin Stove | Context only | [CAS-ADA-NPS](https://www.nps.gov/articles/000/ada-blackjack-stranded-on-wrangel-island.htm), [CAS-ADA-DART](https://www.library.dartmouth.edu/digital/digital-collections/collating-wrangel-island/ada-blackjack-diary) | Ada Blackjack survival analogue; Arctic conditions are not tropical-island evidence. |
| `B014-WIL-033` | The Turtle's Return | Context only | [WLD-DCCEEW-TURTLE](https://www.dcceew.gov.au/campaign/light-pollution/turtles) | Turtle-lighting/orientation context only. |
| `B014-WEATHER-034` | The Salt Fog | Context only | [SEA-NWS-FOG](https://www.weather.gov/safety/fog-boating) | Official boating-in-fog safety context; not a historical event. |
| `B014-SEA-035` | The Foam Line | Context only | [SEA-NOAA-RIP](https://www.noaa.gov/jetstream/ocean/rip-currents) | Official rip-current/foam-line context only. |
| `B014-DISC-036` | The Wreckwright's Joint | Context only | [CAS-TROM](https://www.mnhn.fr/fr/exposition/tromelin-ile-des-esclaves-oublies), [DSC-NATGEO](https://www.nationalgeographic.fr/histoire/butins-terres-et-mers-ce-que-larcheologie-nous-apprend-des-pirates) | Archaeological salvage/material-reuse context only; no specific wreck identification implied. |
| `B014-FACTION-037` | The Night Watch Accord | Context only | [PIR-ARTICLES](https://sailingtheblackflag.com/themes/pirate-articles/), [PIR-LOC](https://guides.loc.gov/golden-age-of-piracy) | Crew articles/shares/watchkeeping context only; no universal pirate code implied. |
| `B014-MYTHOS-038` | The Tide Under Stone | Fictional / no historical claim | — | The note explicitly treats the encounter/artifact as invented or makes no historical claim. |
| `B014-PIR-039` | The False Muster | Context only | [PIR-ARTICLES](https://sailingtheblackflag.com/themes/pirate-articles/), [PIR-LOC](https://guides.loc.gov/golden-age-of-piracy) | Crew articles, shares or discipline context only; crew rules varied. |
| `B014-CAST-040` | Rain in the Palm Fold | Fictional / no historical claim | — |The scenario JSON explicitly labels this encounter as fictional and its practical detail as general context; no historical event is claimed. |
| `B014-DISC-041` | The Pegged Chart | Context only | [PIR-NAV](https://sailingtheblackflag.com/themes/navigation-and-seamanship/) | Navigation/charting context only. |
| `B014-FACTION-042` | The Shared Lantern | Context only | [PIR-ARTICLES](https://sailingtheblackflag.com/themes/pirate-articles/), [PIR-LOC](https://guides.loc.gov/golden-age-of-piracy) | Crew articles/shares/watchkeeping context only; no universal pirate code implied. |
| `B014-PIR-043` | The Cask with No Mark | Context only | [PIR-FLAGS](https://sailingtheblackflag.com/themes/flags-and-the-jolly-roger/), [PIR-GUNNERY](https://sailingtheblackflag.com/themes/weapons-and-gunnery/), [PIR-LOC](https://guides.loc.gov/golden-age-of-piracy) | Maritime deception/weapon context only. |
| `B014-CAST-044` | The Night of the Dry Wind | Fictional / no historical claim | — |The scenario JSON explicitly labels this encounter as fictional and its practical detail as general context; no historical event is claimed. |
| `B014-DISC-045` | The Rope Below the Ledge | Fictional / no historical claim | — |The scenario JSON explicitly labels this encounter as fictional and its practical detail as general context; no historical event is claimed. |
| `B014-FACTION-046` | The Boatman's Two Debts | Context only | [PIR-ARTICLES](https://sailingtheblackflag.com/themes/pirate-articles/), [PIR-LOC](https://guides.loc.gov/golden-age-of-piracy) | Crew articles/shares/watchkeeping context only; no universal pirate code implied. |
| `B014-PIR-047` | The Lantern Behind the Stern | Context only | [PIR-FLAGS](https://sailingtheblackflag.com/themes/flags-and-the-jolly-roger/), [PIR-GUNNERY](https://sailingtheblackflag.com/themes/weapons-and-gunnery/), [PIR-LOC](https://guides.loc.gov/golden-age-of-piracy) | Maritime deception/weapon context only. |
| `B014-CAST-048` | The Bitter First Boil | Fictional / no historical claim | — |The scenario JSON explicitly labels this encounter as fictional and its practical detail as general context; no historical event is claimed. |
| `B014-DISC-049` | The Three Notches | Fictional / no historical claim | — | Invented find or setting; no historical discovery is claimed. |
| `B014-FACTION-050` | The Empty Share Chest | Context only | [PIR-ARTICLES](https://sailingtheblackflag.com/themes/pirate-articles/), [PIR-LOC](https://guides.loc.gov/golden-age-of-piracy) | Crew articles/shares/watchkeeping context only; no universal pirate code implied. |
| `B014-PIR-051` | The False Pennant | Context only | [PIR-FLAGS](https://sailingtheblackflag.com/themes/flags-and-the-jolly-roger/), [PIR-GUNNERY](https://sailingtheblackflag.com/themes/weapons-and-gunnery/), [PIR-LOC](https://guides.loc.gov/golden-age-of-piracy) | Maritime deception/weapon context only. |
| `B014-CAST-052` | The Last Dry Tinder | Context only | [CAS-ADA-NPS](https://www.nps.gov/articles/000/ada-blackjack-stranded-on-wrangel-island.htm), [CAS-TROM](https://www.mnhn.fr/fr/exposition/tromelin-ile-des-esclaves-oublies) | Broad survival analogues only; do not transfer Arctic/Tromelin details as tropical facts. |
| `B014-DISC-053` | The Mark Beneath the Keel | Fictional / no historical claim | — | The carving and characters are invented; no historical wreck or artifact is claimed. |
| `B014-FACTION-054` | The Quiet Share | Context only | [PIR-ARTICLES](https://sailingtheblackflag.com/themes/pirate-articles/), [PIR-LOC](https://guides.loc.gov/golden-age-of-piracy) | Crew articles/shares/watchkeeping context only; no universal pirate code implied. |
| `B014-PIR-055` | The Quiet Oars | Context only | [PIR-FLAGS](https://sailingtheblackflag.com/themes/flags-and-the-jolly-roger/), [PIR-GUNNERY](https://sailingtheblackflag.com/themes/weapons-and-gunnery/), [PIR-LOC](https://guides.loc.gov/golden-age-of-piracy) | Maritime deception/weapon context only. |
| `B014-CAST-056` | The Split Bamboo | Fictional / no historical claim | — |The scenario JSON explicitly labels this encounter as fictional and its practical detail as general context; no historical event is claimed. |
| `B014-DISC-057` | The Buried Sounding Mark | Context only | [PIR-NAV](https://sailingtheblackflag.com/themes/navigation-and-seamanship/) | Source supports the historical/practical context only; the scenario itself is invented. |
| `B014-FACTION-058` | The Borrowed Watch | Context only | [PIR-ARTICLES](https://sailingtheblackflag.com/themes/pirate-articles/), [PIR-LOC](https://guides.loc.gov/golden-age-of-piracy) | Crew articles/shares/watchkeeping context only; no universal pirate code implied. |
| `B014-PIR-059` | The Keel at Low Water | Context only | [PIR-CAREEN](https://www.rmg.co.uk/collections/objects/rmgc-object-144862) | Careening/hull-maintenance context only. |
| `B014-PIR-060` | The Quartermaster's Reserve | Context only | [PIR-ARTICLES](https://sailingtheblackflag.com/themes/pirate-articles/), [PIR-LOC](https://guides.loc.gov/golden-age-of-piracy) | Crew articles, shares or discipline context only; crew rules varied. |
| `B014-CAST-061` | The Raised Sleeping Deck | Context only | [CAS-ADA-NPS](https://www.nps.gov/articles/000/ada-blackjack-stranded-on-wrangel-island.htm), [CAS-ADA-DART](https://www.library.dartmouth.edu/digital/digital-collections/collating-wrangel-island/ada-blackjack-diary) | Ada Blackjack survival analogue; Arctic conditions are not tropical-island evidence. |
| `B014-DISC-062` | The Birdbone Midden | Context only | [CAS-TROM](https://www.mnhn.fr/fr/exposition/tromelin-ile-des-esclaves-oublies), [CAS-TROM-BIRD](https://onlinelibrary.wiley.com/doi/abs/10.1002/oa.2380), [CAS-TROM-FISH](https://onlinelibrary.wiley.com/doi/full/10.1002/oa.2763) | Tromelin archaeology documents bird/fish use and wreck-material reuse; this midden is fictional. |
| `B014-PIR-063` | The Rope Across the Channel | Context only | [PIR-NAV](https://sailingtheblackflag.com/themes/navigation-and-seamanship/) | Navigation and channel-seamanship context only. |
| `B014-CAST-064` | The Salt-Stiff Cloth | Fictional / no historical claim | — |The scenario JSON explicitly labels this encounter as fictional and its practical detail as general context; no historical event is claimed. |
| `B014-DISC-065` | The Glass Floater | Fictional / no historical claim | — |The scenario JSON explicitly labels this encounter as fictional and its practical detail as general context; no historical event is claimed. |
| `B014-FACTION-066` | The Shared Watchfire | Context only | [PIR-ARTICLES](https://sailingtheblackflag.com/themes/pirate-articles/), [PIR-LOC](https://guides.loc.gov/golden-age-of-piracy) | Crew articles/shares/watchkeeping context only; no universal pirate code implied. |
| `B014-PIR-067` | The Lantern Turned Inland | Context only | [PIR-FLAGS](https://sailingtheblackflag.com/themes/flags-and-the-jolly-roger/), [PIR-GUNNERY](https://sailingtheblackflag.com/themes/weapons-and-gunnery/), [PIR-LOC](https://guides.loc.gov/golden-age-of-piracy) | Maritime deception/weapon context only. |
| `B014-CAST-068` | The Warm Stone | Fictional / no historical claim | — |The scenario JSON explicitly labels this encounter as fictional and its practical detail as general context; no historical event is claimed. |
| `B014-DISC-069` | The Split Compass Card | Context only | [PIR-NAV](https://sailingtheblackflag.com/themes/navigation-and-seamanship/) | Source supports the historical/practical context only; the scenario itself is invented. |
| `B014-FACTION-070` | The Borrowed Net | Fictional / no historical claim | — |The scenario JSON explicitly labels this encounter as fictional and its practical detail as general context; no historical event is claimed. |
| `B014-CAST-071` | The Empty Kerosene Tin | Context only | [CAS-ADA-NPS](https://www.nps.gov/articles/000/ada-blackjack-stranded-on-wrangel-island.htm), [CAS-ADA-DART](https://www.library.dartmouth.edu/digital/digital-collections/collating-wrangel-island/ada-blackjack-diary) | Ada Blackjack survival analogue; Arctic conditions are not tropical-island evidence. |
| `B014-CAST-072` | Tracks Beyond the Stores | Context only | [CAS-ADA-NPS](https://www.nps.gov/articles/000/ada-blackjack-stranded-on-wrangel-island.htm), [CAS-ADA-DART](https://www.library.dartmouth.edu/digital/digital-collections/collating-wrangel-island/ada-blackjack-diary) | Ada Blackjack survival analogue; Arctic conditions are not tropical-island evidence. |
| `B014-PIR-073` | The Unfamiliar Colours | Context only | [PIR-FLAGS](https://sailingtheblackflag.com/themes/flags-and-the-jolly-roger/), [PIR-GUNNERY](https://sailingtheblackflag.com/themes/weapons-and-gunnery/), [PIR-LOC](https://guides.loc.gov/golden-age-of-piracy) | Maritime deception/weapon context only. |
| `B014-DISC-074` | The Watcher's Platform | Context only | [CAS-ADA-NPS](https://www.nps.gov/articles/000/ada-blackjack-stranded-on-wrangel-island.htm), [CAS-ADA-DART](https://www.library.dartmouth.edu/digital/digital-collections/collating-wrangel-island/ada-blackjack-diary) | Source supports the historical/practical context only; the scenario itself is invented. |
| `B014-WEATHER-075` | The Rain Barrel's Split | Fictional / no historical claim | — |The scenario JSON explicitly labels this encounter as fictional and its practical detail as general context; no historical event is claimed. |
| `B014-WILDLIFE-076` | The Crab in the Net | Fictional / no historical claim | — |The scenario JSON explicitly labels this encounter as fictional and its practical detail as general context; no historical event is claimed. |
| `B014-MYTHOS-077` | The Bell Beneath the Pool | Fictional / no historical claim | — | The note explicitly treats the encounter/artifact as invented or makes no historical claim. |
| `B014-PIR-078` | The Lantern on the Wrong Mast | Context only | [PIR-FLAGS](https://sailingtheblackflag.com/themes/flags-and-the-jolly-roger/), [PIR-GUNNERY](https://sailingtheblackflag.com/themes/weapons-and-gunnery/), [PIR-LOC](https://guides.loc.gov/golden-age-of-piracy) | Maritime deception/weapon context only. |
| `B014-CAST-079` | The Smoke Under the Ridge | Fictional / no historical claim | — | The note explicitly treats the encounter/artifact as invented or makes no historical claim. |
| `B014-WILDLIFE-080` | The Nest in the Sailcloth | Context only | [CAS-TROM-BIRD](https://onlinelibrary.wiley.com/doi/abs/10.1002/oa.2380) | Tromelin seabird/egg/feather evidence; not evidence for the invented species/event. |
| `B014-DISC-081` | The Sounding Line's Second Knot | Context only | [PIR-NAV](https://sailingtheblackflag.com/themes/navigation-and-seamanship/) | Source supports the historical/practical context only; the scenario itself is invented. |
| `B014-FACTION-082` | A Mark on the Water Cask | Fictional / no historical claim | — | The note explicitly treats the encounter/artifact as invented or makes no historical claim. |
| `B014-CAST-083` | The Dry Wick | Fictional / no historical claim | — | The note explicitly treats the encounter/artifact as invented or makes no historical claim. |
| `B014-WILDLIFE-084` | The Turtle's Narrow Path | Fictional / no historical claim | — | Animal/event is invented or intentionally unspecified; no species claim is made. |
| `B014-DISC-085` | The Chalked Tide Mark | Fictional / no historical claim | — | Invented find or setting; no historical discovery is claimed. |
| `B014-FACTION-086` | The Unclaimed Water Jar | Fictional / no historical claim | — | The note explicitly treats the encounter/artifact as invented or makes no historical claim. |
| `B014-CAST-087` | The Split Water Skin | Fictional / no historical claim | — | The note explicitly treats the encounter/artifact as invented or makes no historical claim. |
| `B014-WILDLIFE-088` | The Heron at the Fish Rack | Fictional / no historical claim | — | The note explicitly treats the encounter/artifact as invented or makes no historical claim. |
| `B014-DISC-089` | The Driftwood Sounding | Context only | [PIR-NAV](https://sailingtheblackflag.com/themes/navigation-and-seamanship/) | Source supports the historical/practical context only; the scenario itself is invented. |
| `B014-FACTION-090` | The Unsealed Supply Ledger | Fictional / no historical claim | — | The note explicitly treats the encounter/artifact as invented or makes no historical claim. |
| `B014-CAST-091` | The Last Dry Match | Fictional / no historical claim | — | The note explicitly treats the encounter/artifact as invented or makes no historical claim. |
| `B014-SEA-092` | The Cross-Swell Passage | Context only | [PIR-NAV](https://sailingtheblackflag.com/themes/navigation-and-seamanship/) | Navigation/seamanship context only. |
| `B014-MYSTERY-093` | The Ink Beneath the Salt | Fictional / no historical claim | — | The note explicitly treats the encounter/artifact as invented or makes no historical claim. |
| `B014-PIR-094` | The Flag Lowered Too Soon | Context only | [PIR-FLAGS](https://sailingtheblackflag.com/themes/flags-and-the-jolly-roger/), [PIR-GUNNERY](https://sailingtheblackflag.com/themes/weapons-and-gunnery/), [PIR-LOC](https://guides.loc.gov/golden-age-of-piracy) | Flag use/intimidation context only; this incident is invented. |
| `B014-CAST-095` | The Salt-Stiff Blanket | Fictional / no historical claim | — | The note explicitly treats the encounter/artifact as invented or makes no historical claim. |
| `B014-PIR-096` | The Empty Powder Keg | Context only | [PIR-FLAGS](https://sailingtheblackflag.com/themes/flags-and-the-jolly-roger/), [PIR-GUNNERY](https://sailingtheblackflag.com/themes/weapons-and-gunnery/), [PIR-LOC](https://guides.loc.gov/golden-age-of-piracy) | Maritime deception/weapon context only. |
| `B014-DISC-097` | The Freshwater Seam | Fictional / no historical claim | — | Invented find or setting; no historical discovery is claimed. |
| `B014-FACTION-098` | The Unmarked Fish Share | Fictional / no historical claim | — | The note explicitly treats the encounter/artifact as invented or makes no historical claim. |
| `B014-CAST-099` | The Dry Side of the Ridge | Fictional / no historical claim | — | The note explicitly treats the encounter/artifact as invented or makes no historical claim. |
| `B014-PIR-100` | The Lantern Behind the Reef | Context only | [PIR-FLAGS](https://sailingtheblackflag.com/themes/flags-and-the-jolly-roger/), [PIR-GUNNERY](https://sailingtheblackflag.com/themes/weapons-and-gunnery/), [PIR-LOC](https://guides.loc.gov/golden-age-of-piracy) | Maritime deception/weapon context only. |
| `B014-DISC-101` | The Tide-Carved Steps | Fictional / no historical claim | — | Invented find or setting; no historical discovery is claimed. |
| `B014-FACTION-102` | The Two Watchfires | Fictional / no historical claim | — | The note explicitly treats the encounter/artifact as invented or makes no historical claim. |
| `B014-CAST-103` | The Ember Under the Ash | Fictional / no historical claim | — | The note explicitly treats the encounter/artifact as invented or makes no historical claim. |
| `B014-PIR-104` | The Empty Powder Measure | Context only | [PIR-FLAGS](https://sailingtheblackflag.com/themes/flags-and-the-jolly-roger/), [PIR-GUNNERY](https://sailingtheblackflag.com/themes/weapons-and-gunnery/), [PIR-LOC](https://guides.loc.gov/golden-age-of-piracy) | Maritime deception/weapon context only. |
| `B014-WILDLIFE-105` | The Crab's Narrow Door | Fictional / no historical claim | — | The note explicitly treats the encounter/artifact as invented or makes no historical claim. |
| `B014-FACTION-106` | The Unclaimed Signal Rope | Fictional / no historical claim | — | The note explicitly treats the encounter/artifact as invented or makes no historical claim. |
| `B014-CAST-107` | The Tin That Kept the Flame | Context only | [CAS-ADA-NPS](https://www.nps.gov/articles/000/ada-blackjack-stranded-on-wrangel-island.htm), [CAS-ADA-DART](https://www.library.dartmouth.edu/digital/digital-collections/collating-wrangel-island/ada-blackjack-diary) | Ada Blackjack survival analogue; Arctic conditions are not tropical-island evidence. |
| `B014-PIR-108` | The Cask at the Council | Context only | [PIR-ARTICLES](https://sailingtheblackflag.com/themes/pirate-articles/), [PIR-LOC](https://guides.loc.gov/golden-age-of-piracy) | Crew articles, shares or discipline context only; crew rules varied. |
| `B014-CAST-109` | The Watch Platform | Context only | [CAS-ADA-NPS](https://www.nps.gov/articles/000/ada-blackjack-stranded-on-wrangel-island.htm), [CAS-ADA-DART](https://www.library.dartmouth.edu/digital/digital-collections/collating-wrangel-island/ada-blackjack-diary) | Ada Blackjack survival analogue; Arctic conditions are not tropical-island evidence. |
| `B014-PIR-110` | The Articles on the Mast | Context only | [PIR-ARTICLES](https://sailingtheblackflag.com/themes/pirate-articles/), [PIR-LOC](https://guides.loc.gov/golden-age-of-piracy) | Crew articles, shares or discipline context only; crew rules varied. |
| `B014-CAST-111` | The Rainproof Hollow | Fictional / no historical claim | — | The note explicitly treats the encounter/artifact as invented or makes no historical claim. |
| `B014-PIR-112` | The False Colours | Context only | [PIR-FLAGS](https://sailingtheblackflag.com/themes/flags-and-the-jolly-roger/), [PIR-GUNNERY](https://sailingtheblackflag.com/themes/weapons-and-gunnery/), [PIR-LOC](https://guides.loc.gov/golden-age-of-piracy) | Maritime deception/weapon context only. |
| `B014-WEATHER-113` | The Windward Roof | Context only | [CAS-ROGERS](https://works.www.wellcomecollection.org/works/bn8uxpvc) | Voyage/weather log context only; it does not validate this fictional storm. |
| `B014-FACTION-114` | The Shared Signal | Fictional / no historical claim | — | The note explicitly treats the encounter/artifact as invented or makes no historical claim. |
| `B014-CAST-115` | The Salt-Stained Wick | Fictional / no historical claim | — | The note explicitly treats the encounter/artifact as invented or makes no historical claim. |
| `B014-PIR-116` | The Flag That Came Too Soon | Context only | [PIR-FLAGS](https://sailingtheblackflag.com/themes/flags-and-the-jolly-roger/), [PIR-GUNNERY](https://sailingtheblackflag.com/themes/weapons-and-gunnery/), [PIR-LOC](https://guides.loc.gov/golden-age-of-piracy) | Maritime deception/weapon context only. |
| `B014-WEATHER-117` | The Windward Stores | Fictional / no historical claim | — | The note explicitly treats the encounter/artifact as invented or makes no historical claim. |
| `B014-FACTION-118` | The Shared Warning Bell | Fictional / no historical claim | — | The note explicitly treats the encounter/artifact as invented or makes no historical claim. |
| `B014-CAST-119` | The Brackish Spring | Fictional / no historical claim | — | The note explicitly treats the encounter/artifact as invented or makes no historical claim. |
| `B014-PIR-120` | The Mooring Rope at Dusk | Context only | [PIR-NAV](https://sailingtheblackflag.com/themes/navigation-and-seamanship/) | Seamanship context only. |
**Source-needed rows:** 0. The 14 previously flagged rows are now classified as fictional/no historical claim because the corresponding JSON `history_note` explicitly labels each scenario as invented or general practical context. This removes an attribution contradiction; it does not independently verify the survival or ecological details as factual.

## Runtime identifier audit

### Resource IDs

The current `server/src/resource.ts` at main SHA `36ae616b7bcd3161e4028da134f26247c9e5e32b` defines these 15 resource IDs:

- `resource.wood`
- `resource.stone`
- `resource.sand`
- `resource.iron`
- `resource.steel`
- `resource.gold`
- `resource.food`
- `resource.fish`
- `resource.crystal`
- `resource.coral`
- `resource.pearl`
- `resource.ancient-relics`
- `resource.dragon-scales`
- `resource.mermaid-pearls`
- `resource.arcane-dust`

The JSON uses 24 distinct raw `effects.items` keys and **zero exact matches** to the `ResourceId` values. `server/src/economy.ts` currently validates generic inventory IDs only as non-empty strings of 1–128 characters; that permissive validator is not an item catalogue and does not establish a B-014 content contract.

| JSON item key | Outcome uses | Candidate mapping |
|---|---:|---|
| `chart_fragment` | 1 | No safe catalogue mapping |
| `coin` | 2 | No safe catalogue mapping |
| `crew_rations` | 3 | `resource.food` (lossy candidate; approval required) |
| `dried_fish` | 1 | `resource.fish` (lossy candidate; approval required) |
| `driftwood` | 2 | `resource.wood` (lossy candidate; approval required) |
| `dry_kindling` | 3 | `resource.wood` (lossy candidate; approval required) |
| `eggs` | 1 | `resource.food` (lossy candidate; approval required) |
| `feather` | 1 | No safe catalogue mapping |
| `fish` | 2 | `resource.fish` (lossy candidate; approval required) |
| `food` | 23 | `resource.food` (lossy candidate; approval required) |
| `fresh_water` | 6 | No safe catalogue mapping |
| `iron` | 2 | `resource.iron` (lossy candidate; approval required) |
| `kindling` | 1 | `resource.wood` (lossy candidate; approval required) |
| `powder` | 1 | No safe catalogue mapping |
| `provisions` | 6 | `resource.food` (lossy candidate; approval required) |
| `reef_food` | 3 | No safe catalogue mapping |
| `rope` | 3 | No safe catalogue mapping |
| `salvage` | 7 | No safe catalogue mapping |
| `shell` | 3 | No safe catalogue mapping |
| `silver` | 1 | No safe catalogue mapping |
| `timber` | 11 | `resource.wood` (lossy candidate; approval required) |
| `tinder` | 1 | `resource.wood` (lossy candidate; approval required) |
| `tool` | 4 | No safe catalogue mapping |
| `water` | 4 | No safe catalogue mapping |

Candidate aliases are deliberately **not applied**. Some lose important distinctions (for example, dried fish vs fish, kindling vs wood, eggs vs generic food). Do not normalize these automatically. The remaining 12 keys have no safe direct mapping to the current resource catalogue: `fresh_water`, `reef_food`, `salvage`, `silver`, `feather`, `shell`, `tool`, `coin`, `chart_fragment`, `water`, `rope`, `powder`. A runtime/content owner must either approve the lossy aliases, define an authoritative item catalogue, or remove/replace unsupported rewards before integration.

### Unlocks

The previous JSON blob `f347ced0fd58917d1f85c97cf8368af8a5a06a2b` emitted 44 distinct unlock identifiers. All non-null `effects.unlock` values (47 occurrences across 44 distinct IDs) were cleared to `null` in updated JSON blob `013a7b77c189bcbe474602d5f09c5e43c7edc624` on 2026-12-01. No authoritative scenario/research-skill unlock catalogue was found in current main code search. The B-014 Notion directive explicitly says to omit `unlock` until an authoritative research-skill ID exists. The list below is retained as historical audit of removed placeholders only; none is active in the current JSON:

- `bird_signs`
- `captain_recruited`
- `careen_site`
- `cave_markings`
- `cliff_marker`
- `cliff_seep`
- `cliff_water_cache`
- `crew_articles`
- `crew_articles_signed`
- `crew_injury_fund`
- `crew_light_duty`
- `echo_chamber`
- `fire_rekindle_ready`
- `goat_trail`
- `harbor_approach`
- `harbor_route`
- `harbor_trade`
- `hull_caulk_method`
- `hull_cleaned`
- `hull_patch`
- `ledger_discrepancy`
- `ledger_witness`
- `lee_anchorage`
- `lookout`
- `pilot_bearing`
- `pilot_inlet_chart`
- `pool_route`
- `pool_watch`
- `reef_fishing_spot`
- `reef_food_spot`
- `reef_passage_marked`
- `reef_route_hint`
- `reef_wrack_route`
- `reinforced_shelter`
- `sailor_recruited`
- `shelter_braced`
- `ship_colors_observed`
- `shoal_daylight_route`
- `shoal_signal`
- `storm_cache`
- `wreck_builder_mark`
- `wreck_salvage`
- `wreck_search`
- `wreck_timber_cache`

No authoritative scenario/research-skill unlock catalogue was found in the current main code search. The B-014 Notion directive explicitly says to omit `unlock` until an authoritative research-skill ID exists. The current JSON has no non-null unlock values; the 44 names above are historical, removed placeholders only. Do not reintroduce them unless the system owner supplies a canonical registry and exact contract.

### Spawns

The previous JSON emitted four local encounter-like values: `damaged_sloop`, `pursuit_sloop`, `unknown_shore_party`, `utc_inspection_patrol`. All 5 non-null occurrences were cleared to `null` in updated JSON blob `013a7b77c189bcbe474602d5f09c5e43c7edc624` on 2026-12-01 because none matches a current `WorldEventType`.

Current `server/src/world-events.ts` defines only:

- `world_boss`
- `treasure_storm`
- `ghost_fleet`
- `kraken`
- `dragon_migration`

None of the four B-014 values matches a current `WorldEventType`. They are not semantically interchangeable with world-boss/fleet/kraken events. Keep them unbound/null until a dedicated local encounter/spawn contract is approved; do not coerce them into a world-event type.

### Other trigger/consumer findings

- All 150 `trigger.needs_item` values are null, so no item-gated scenario is currently defined.
- `trigger.weather` uses 10 values: `calm`, `clear`, `dry`, `dry_wind`, `hail`, `night`, `rain`, `storm`, `wind`, `windy`. Current main code search found no `WeatherType`/weather-state enum or B-014 weather consumer; the exact allowed-value contract is unverified.
- `effects.next_event` uses 8 values: `echo_chamber_clue`, `hidden_cache_found`, `inlet_scouting`, `ledger_name_search`, `ledger_witness`, `rescue_contact`, `rock_shelf_clue`, `wreck_survivor_signal`. None matches one of the 150 scenario IDs, and current main code search found no `next_event`/`nextEvent` consumer. These are unregistered follow-up keys, not verified scenario links.
- Searches of the current main branch found no reference to `b014-scenario-library`, `history_note` as a scenario loader contract, or a B-014 runtime consumer.
- The scenario JSON remains a standalone content artifact. Its structure is not proof of runtime acceptance.

## Required next steps before integration

1. Runtime owner defines and documents the exact scenario loader/schema and server-side effect application path.
2. Content owner approves an item-ID policy: canonical resource IDs, a separate item catalogue, or explicit removal of unsupported reward keys.
3. Research owner supplies a canonical unlock registry or all current unlock placeholders are removed.
4. Encounter owner defines a local encounter spawn namespace or all unsupported spawn values remain null.
5. Runtime owner defines the allowed `trigger.weather` values and the `next_event` follow-up graph; reject unknown values and unresolved links.
6. No additional source-needed rows remain in the current attribution table. Keep `history_note` and map labels conservative: cited sources support historical context only, while fictional/no-claim entries must not be presented as documented events. Reopen source work only if an entry's historical claim changes or a source is invalidated.
7. Revalidate JSON schema, uniqueness, probability totals and exact final content-branch SHA after any edits.

Validation tool: `python3 scripts/validate_b014_scenarios.py` checks the B-014 schema (always fails on schema errors) and lists unresolved runtime contract gaps; `--strict` is the runtime-readiness gate and must exit 0 before integration. At content SHA `a7899776bc3248e69e42ef2aefa443b896c44d78`: 150 scenarios, 0 schema errors, 174 runtime gaps (92 non-ResourceId item references, 37 weather triggers, 37 negative item deltas, 8 unresolved `next_event` links).

**Disposition:** CONTENT QA / SOURCE MAP PREPARED. Not runtime-ready, not a PR, not integrated, and not a merge recommendation.


## Additional read-only QA — 2026-12-02

Reviewed the exact scenario JSON blob `90328517bb16a9d96aba7bec9aaf7b0fa3f2917c` at content branch HEAD `bb90ed5e6d2cce3cd5eabf1be7a2eac985f78e38` against current main `3c182734c7ab6538df7712c636217ee3e5bef27d`. The current main `server/src/resource.ts` blob is `05dff2a55868c679595d476534b957ec4274cd92`, matching the catalogue used by the content branch.

- Library shape: 150 scenarios, 300 choices and 612 outcomes. All 150 scenario objects contain the expected top-level and trigger fields; required choice/outcome fields, numeric values, probability sums, intro limits and history notes pass this independent structural audit.
- **Additional unregistered requirements:** 10 `choices[].requires[].item` references are not in the 15-value `ResourceId` catalogue. The validator does not inspect `choices[].requires`, so its existing 0-schema-error / 174-runtime-gap result omits these 10 references.

| Unregistered requirement item | Occurrences | Scenario IDs |
|---|---:|---|
| `timber` | 3 | `B014-WEATHER-001`, `B014-PIR-007`, `B014-WEATHER-001-ALT` |
| `tool` | 4 | `B014-DISC-001`, `B014-CAST-006`, `B014-CAST-007`, `B014-SEA-003` |
| `provisions` | 2 | `B014-PIR-009`, `B014-PIR-010` |
| `torch` | 1 | `B014-MYST-002` |

Do not alias these automatically. `timber` may be confused with the canonical `resource.wood`; `tool`, `provisions` and `torch` have no verified canonical ResourceId. The content/runtime owner must approve an item catalogue or replace these requirements before integration. This is 10 additional requirement occurrences, not a replacement for the validator's 174 reported gaps.

The B-014 Notion task page still says 120 scenarios and links a 120-entry attachment, while the current branch JSON contains 150. The lead order asks for 120+, so 150 satisfies the numeric minimum, but the page/attachment must be reconciled before it is treated as the authoritative handoff. The content branch is 13 commits ahead and 55 behind current main (merge base `36ae616b7bcd3161e4028da134f26247c9e5e32b`); no rebase or integration was attempted.

**Disposition:** content remains prepared only. The validator's `--strict` result is not a complete runtime-readiness proof until `choices[].requires` is validated and all item/weather/debit/follow-up contracts are supplied. No runtime or validator code was changed.
