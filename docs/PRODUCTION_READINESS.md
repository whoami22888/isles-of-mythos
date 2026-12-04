# Production readiness checklist

Snapshot: 2026-12-04 (AEDT), assessed against `main` @ `8f7d4f6` (merge of #274).
Status key: **GREEN** = verified ready with evidence; **RED** = not ready, or the fix is not on `main` yet.
This file only records evidence. It authorises no deploy, migration, or secret change.

| # | Area | Status | Evidence / gap |
|---|------|--------|----------------|
| 1 | Secrets in repo | GREEN | Tracked files hold no live secrets; only `.env.example` placeholders. `config.ts` rejects JWT secrets under 32 chars in production. |
| 2 | Production config fails closed | RED | PR #343: `ENVIRONMENT` must be explicit when `NODE_ENV=production`, `REDIS_URL` is required in production, and `docker-compose.yml` moves `REDIS_URL` from `migrate` to `server`. On `main` today, production anti-cheat and session buffers run process-local. Tests: `server/src/config.test.ts`, 4/4. Waiting on item 8. |
| 3 | Authentication | GREEN | JWT verify plus gameplay-access-token type check on the WebSocket `auth` frame; an invalid token closes with 1008. Refresh tokens come from migration 052, whose code is merged and which is **not run in production** (see decisions). |
| 4 | Input validation | GREEN | Fastify JSON schemas on HTTP routes. WebSocket frames go through `parseClientMessage` and get `INVALID_MESSAGE` if malformed, with a bounded per-socket backlog (`RATE_LIMITED`, then close). |
| 5 | Rate limiting | GREEN | Global `@fastify/rate-limit` at 120/min plus tighter per-route limits (e.g. 30–60/min on mutation routes). WebSocket inbound is capped at 120 frames/s. |
| 6 | Graceful shutdown / pool teardown (#211, #244) | RED | PR #344 adds `BackgroundTaskTracker`, which drains onListen work (15 s, fail-closed) before persist and `db.end`. Server suite on main: 667 pass with 1 "Cannot use a pool after calling end". Branch: 671 pass, 0 errors. Waiting on item 8. |
| 7 | Server test suite | GREEN | Main CI green at `8f7d4f6`; the residual teardown error is covered by item 6. |
| 8 | Container image vulnerabilities (Performance gate) | RED | Pinned `cgr.dev/chainguard/postgres@sha256:fb42fe07…` has 4 HIGH (openssl 4.0.3-r8: CVE-2026-107494, CVE-2026-124709; fixed in 4.0.4-r0). Every PR's Performance Acceptance now fails at Trivy. No clean PostgreSQL 18 image exists: Chainguard's fixed builds are PostgreSQL 19.0; `postgres:18` has 2 HIGH (zstd) plus 26 in gosu; `postgres:18-alpine` has 14 HIGH. **Owner decision.** |
| 9 | CI controller cost (#242) | RED | PR #345 skips irrelevant `workflow_run` classification: 337 of 513 controller runs since 12-01 were workflow_run, only ~8 of ~248 relevant, ~76 s each. Waiting on item 8. |
| 10 | NET05 Godot snapshot E2E (#245) | GREEN | Root cause fixed by #268 (client reconnects once `_auth_sent`). PR #346 adds per-assertion diagnostics only. |
| 11 | Auth latency under burst (B-010) | GREEN | Diagnosed in PR #347 as a burst-measurement artifact: a single auth takes ~9–11 ms, and p95 grows ~0.25 ms per concurrent auth. No auth SLO gate exists. |
| 12 | Android arm64 build | GREEN | `isles-of-mythos-8f7d4f62-arm64-debug.apk`, sha256 `9178411ccea0efe69138a415acec96755ca8927b499cc909294099373d77ec78`. Godot 4.7.2 export with clean import, headless smoke rc=0, apksigner v2/v3 verified. **Debug** signed; a release keystore is an owner/secret item. |
| 13 | Android launch (emulator) | GREEN | API 34 x86_64 TCG emulator with arm64 translation: install OK, process alive ~16 min, 0 FATAL/SIGSEGV, Godot initialised Vulkan 1.3 (SwiftShader), Activity `Displayed`. |
| 14 | Android on-device rendering / visual | RED | SwiftShader on TCG cannot present frames ("Couldn't present to Vulkan queue", system ANR). Needs S23 physical-device run (owner). |
| 15 | Production migrations 029/036/052 | RED | Code merged. `029_*` and `036_*` each have two files with the same numeric prefix, and 052 adds auth refresh tokens. None have been run in production. Needs an owner-approved deploy plan (backup, ordering check, rollback). |
| 16 | Production deploy | RED | Not performed (out of scope without owner approval). |
| 17 | Open contract decisions | RED | #309 buy-item route and B-014 contract decisions are still open with the owner. |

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

## Owner decisions (not actioned)

See the release report. These are the Postgres image vs. PG19, the migration 029/036/052 production plan, #309, B-014, S23 device tests, the release signing key, and #259 under the opening-island freeze.
