# Production readiness checklist

Snapshot: 2026-12-06 (AEDT), assessed against `main` @ `ad1377e` (merge of #353), after #351, #352 and #353 merged. The previous snapshot (2026-12-04, `d5dbe0a`) is superseded.
Status key: **GREEN** = verified ready with evidence; **RED** = not ready, or the fix is not on `main` yet.
This file only records evidence. It authorises no deploy, migration, or secret change.

| # | Area | Status | Evidence / gap |
|---|------|--------|----------------|
| 1 | Secrets in repo | GREEN | Tracked files hold no live secrets; only `.env.example` placeholders. `config.ts` rejects JWT secrets under 32 chars in production. |
| 2 | Production config fails closed | GREEN | Merged in #343 (`09341f8`): `ENVIRONMENT` must be explicit when `NODE_ENV=production`, `REDIS_URL` is required in production, and `docker-compose.yml` moves `REDIS_URL` from `migrate` to `server`. Before this, production anti-cheat and session buffers ran process-local. Tests: `server/src/config.test.ts`, 4/4. |
| 3 | Authentication | GREEN | JWT verify plus gameplay-access-token type check on the WebSocket `auth` frame; an invalid token closes with 1008. Refresh tokens come from migration 052, whose code is merged and which is **not run in production** (see decisions). |
| 4 | Input validation | GREEN | Fastify JSON schemas on HTTP routes. WebSocket frames go through `parseClientMessage` and get `INVALID_MESSAGE` if malformed, with a bounded per-socket backlog (`RATE_LIMITED`, then close). |
| 5 | Rate limiting | GREEN | Global `@fastify/rate-limit` at 120/min plus tighter per-route limits (e.g. 30–60/min on mutation routes). WebSocket inbound is capped at 120 frames/s. |
| 6 | Graceful shutdown / pool teardown (#211, #244) | GREEN | Merged in #344 (`d5dbe0a`). It adds `BackgroundTaskTracker`, which drains onListen work (15 s, fail-closed) before persist and `db.end`. Server suite before: 667 pass with 1 "Cannot use a pool after calling end"; after: 671 pass, 0 errors. |
| 7 | Server test suite | GREEN | Local full suite on `ad1377e` (PG17 + Redis): 117 files, 683 passed, 1 skipped (the Godot NET05 e2e, which CI runs as mandatory). Client unit tests: 69/69. Exact-head CI was green on #351, #352 and #353. |
| 8 | Container image vulnerabilities (Performance gate) | GREEN | #353 moves CI, Performance Acceptance and compose to Chainguard PostgreSQL 19 (`sha256:73885279…`). `.trivyignore.yaml` and `--ignorefile` are removed, so no CVE is suppressed. Performance job 145698778018 recorded `server_version=19.0`, cosign signature/provenance/SBOM checks passed for both arches, and the HIGH/CRITICAL gate passed. Neon production stays on managed PG18; the CVEs never applied to it. The compose volume move and its rollback are in `docs/PG19_UPGRADE.md`. |
| 9 | CI controller cost (#242) | GREEN | Merged in #345 (`2b776af`). It skips irrelevant `workflow_run` classification: 337 of 513 controller runs since 12-01 were workflow_run, only ~8 of ~248 relevant, ~76 s each. |
| 10 | NET05 Godot snapshot E2E (#245) | GREEN | Root cause fixed by #268 (client reconnects once `_auth_sent`). #346 (merged) adds per-assertion diagnostics only. |
| 11 | Auth latency under burst (B-010) | GREEN | Diagnosed in #347 (merged) as a burst-measurement artifact: a single auth takes ~9–11 ms, and p95 grows ~0.25 ms per concurrent auth. No auth SLO gate exists. |
| 12 | Android arm64 build | GREEN | `isles-of-mythos-ad1377ea-arm64-debug.apk` (from `main` `ad1377e`), sha256 `905160022ff268f117b94637693af94a10f422c53a413d95c309538912340b50`, 388 MB. Godot 4.7.2 export with a clean import, headless smoke rc=0, stored project pack, apksigner v2 verified. **Debug** signed; the release keystore is an owner/secret item. |
| 13 | Android launch (emulator) | GREEN | API 34 x86_64 TCG emulator with arm64 translation: install OK, process alive ~16 min, 0 FATAL/SIGSEGV, Godot initialised Vulkan 1.3 (SwiftShader), Activity `Displayed`. |
| 14 | Android on-device rendering / visual | RED | SwiftShader on TCG cannot present frames ("Couldn't present to Vulkan queue", system ANR). Needs S23 physical-device run (owner). |
| 15 | Production migrations 029/036/052 | GREEN | Approved 2026-12-06. 029 and 036 were already applied on 2026-11-02. 041–052 were applied in order (052 depends on them) after a backup: Neon snapshot `snap-sweet-bar-arlmteef` (00:19 AEDT, 37 MB) and branch `br-withered-block-arhdw2l6` (88 tables / 1,870 rows verified), plus a rehearsal on `br-purple-mode-ari6dn7u`. The production schema fingerprint matches the rehearsal and a local full migrate. `pgmigrations` has 54 rows, latest `052_auth_refresh_tokens`. |
| 16 | Production deploy | GREEN (behind main) | Render `dep-dca13g3rjlhs738frl60` (`5482bfc`) went live at 00:31 AEDT on 2026-12-06. `/health` reports production and `/ready` reports the database OK. Live smoke passed: register, refresh rotation (replay gets 401), login, WSS auth and ping. autoDeploy is off, so #351–#353 are **not live** until the next approved deploy. Rollback: Render dashboard to `dep-dbmvijajnfac73bium00`, plus Neon `restore_snapshot`. |
| 17 | Open contract decisions | GREEN | #309: the non-idempotent `/api/v1/economy/buy-item` is retired in favour of `/shop/purchase` (#351). B-014: the four contract decisions are applied, the validator `--strict` reports 0 gaps and runs in CI, and the server scenario runtime contract is in place (#352; see `docs/content/B014_CONTRACT_DECISIONS.md`). Scenarios are not yet offered in live play. |

## B-010 auth latency

`scripts/sustained-load.mjs` now splits `authP95Ms` (socket creation → `auth_ok`) into
`connectP95Ms`, `serverReadyP95Ms`, and `authRoundTripP50/P95Ms` (auth frame sent → `auth_ok`).

Local results, p95 in ms, shown as auth / connect / authRoundTrip:

| players | run A | run B |
|---|---|---|
| 1 | 13 / 3 / 9 | 18 / 5 / 11 |
| 50 | 73 / 9 / 66 | 60 / 10 / 52 |
| 250 | 148 / 48 / 106 | 200 / 85 / 140 |
| 1000 | 341 / 149 / 234 | 409 / 132 / 289 |

`serverReadyP95Ms` is ≈0 at every size. Running the three session loads in parallel gave no measurable gain, so that change was not shipped. Main CI run 46870861177 reported auth p95 of 16/103/216/481 ms, consistent with these numbers.
If an auth SLO is wanted, define it on `authRoundTripP95Ms` under a ramped connect rate.

## Owner items still open

- **S23 device run (item 14):** rendering, 30/60 FPS, thermal, and opening flow on hardware.
- **Release signing key:** Play upload key plus Play App Signing enrolment.
- **Deploy of `main`:** #351–#353 to Render. This needs owner approval.
- **Rotate the `isles_app` Neon password:** it was exposed in an agent transcript on 2026-12-06.
- **Off-platform backup:** a `pg_dump` from a host that can reach Neon. The box cannot.
- **Remove the two `smoke_*` test accounts from production.**
- **#259 (washed-ashore chapter):** still on `feat/opening-sequence`, held by the opening-island freeze.
- **Monetisation is not wired:** billing, VIP, growth fund and remote config are unit-tested modules that nothing imports. See the 2026-12-06 audit.
