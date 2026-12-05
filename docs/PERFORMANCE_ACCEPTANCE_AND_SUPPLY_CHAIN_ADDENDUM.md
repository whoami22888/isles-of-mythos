# Performance Acceptance and Container Supply-Chain Addendum
Revision: 2026-10-12. Applies to Master Build Prompt sections 93–94 and PR #99.

## PostgreSQL 19 pin (2026-12-06, issue #349)

The operational image is now
`cgr.dev/chainguard/postgres@sha256:738852799136b43e3437575b8a972112d1f47a8c50fb5cd4b87c6900ece8e256`
(PostgreSQL 19; linux/amd64 `sha256:7759d94313dc150f7e446982c32e969a2db3750d7e9375d569ff6986d6a96332`,
linux/arm64 `sha256:3e77a8d7524f587a866f37961c9ee6d6c50b1e6d38162f5da6b75e34334004c7`).
Acceptance now requires `server_version_num` in `[190000, 200000)`. The PG18 pin and range below are
historical. This is a major-version change: existing PG18 data volumes need `docs/PG19_UPGRADE.md`.

## Preserve the load matrix
Retain the existing player matrix: 1, 50, 250 and 1,000 concurrent players. Add, do not substitute:
- Large guild battle: at least 500 player identities and 500 persisted actions.
- Large naval battle: at least 250 successful ship-to-ship actions and persisted combat events. Seed authoritative cannonball inventory for each attacker; require successful ammunition consumption and persisted combat events for all 250 actions.
- World boss: at least 250 distinct contributors and persisted contributions.
- Thousands of player bases: at least 5,000 persisted bases and indexed owner lookups with p50/p95/p99 latency.

## Persisted gameplay evidence
Every baseline scenario must record HTTP counts/errors/latencies, WebSocket connected/authenticated counts, ping/pong results, latency percentiles and bytes sent/received. It must also prove durable `gameplayCraft` (action, recipe, transaction ID, persisted inventory/transaction) and `gameplayMutation` (action, resource/node/item/quantity, persisted inventory and resource depletion). Missing, malformed or false evidence is a hard failure. Domain scenarios must validate persisted counts, not merely list endpoints or synthetic labels.

Record server tick, CPU, memory and network evidence. Enforce the owner-approved latency SLOs: HTTP and WebSocket gameplay p95 ≤150 ms and p99 ≤300 ms; server tick p95 ≤40 ms and p99 ≤50 ms. HTTP latency samples must hit `/world/chunks`, not `/health`. WebSocket gameplay p95/p99 must use actual craft and gather-resource request/response times; authentication and ping/pong RTT are separate diagnostic metrics and are not substitutes for gameplay latency. Each cohort records `min(players, 100) × 2` gameplay action samples. Tick p95/p99 must be calculated from instrumented Prometheus histogram buckets and required by the report validator. No numeric throughput threshold is approved. Headless CI does not establish physical-device FPS, frame time or GPU timing; those remain open until the section 94 Android/iOS device matrix runs.

## Workflow security
Pin every remote GitHub Action to a verified 40-character commit SHA. Each workflow must declare explicit top-level least-privilege permissions. Sanitize untrusted issue text and pass it as quoted data; do not treat it as AI instructions or executable shell. Missing report artifacts are a hard failure. Static checks must distinguish the PostgreSQL database image from unrelated images such as postgres-exporter.

## PostgreSQL supply chain
The previously recorded Docker Official Image digest `sha256:b0f9560a2de083e2cc7382e75f808c7381a32852a7ec49117deedb300e552b24` is immutable but not security-cleared by that fact alone; the prior Docker Hub metadata review reported 104 vulnerabilities. Candidate replacement:

`cgr.dev/chainguard/postgres@sha256:fb42fe07f31379928ffb2fcb9acb903eb40e7e821b562f16809a45bc86097289`

This is PostgreSQL 18.7, a patch-level update within major version 18. The
published cgr.dev multi-platform index is:
`sha256:fb42fe07f31379928ffb2fcb9acb903eb40e7e821b562f16809a45bc86097289`.

The exact cgr.dev manifest captured by Prompt 003 PR #285 Performance run
`44266875472` at HEAD `2412f7a7e70ef69c64b09e6a71ab765b706f0f21` maps
linux/amd64 to `sha256:cdaa888288d460b9eeaeb5dcb9c716d7b660f69e1b9315085196364033b5d279`
and linux/arm64 to `sha256:3eb009326fb2e312805d85118be38da2f521068b5c42dab85fcada9f545904eb`.
Chainguard's current package lock identifies `postgresql-18=18.7-r0` and
`libxslt=1.1.45-r8`; these are candidate metadata only. The exact-registry
digest, signature, SLSA provenance, SPDX attestation and HIGH/CRITICAL
vulnerability scan remain mandatory acceptance checks. Do not accept until
migrations, integration, regression, backup/restore and all required CI checks
pass against this exact image. At runtime, record both `SHOW server_version`
and `SHOW server_version_num`; fail unless the numeric version is in
`[180000, 190000)`, and retain the version file as a workflow artifact and in
the performance report.

Before acceptance, CI must verify the exact registry/index digest and assert via the raw OCI index that the expected linux/amd64 and linux/arm64 manifest digests are children of that exact index. For EACH child platform digest, verify the image signature, SLSA provenance and signed SPDX SBOM attestation using identity `https://github.com/chainguard-images/images/.github/workflows/release.yaml@refs/heads/main` and issuer `https://token.actions.githubusercontent.com`; verification of the index or one platform alone is insufficient. Run a vulnerability scan that fails on HIGH/CRITICAL findings (unfixed issues excluded). Retain inspection, signature, provenance, SPDX SBOM and generated CycloneDX SBOM/vulnerability artifacts. Review monthly and expedite security updates through a reviewed PR; resolve the new digest and rerun all evidence gates. Never silently move a digest or substitute a tag.

## Merge and recordkeeping
Reconcile PRs to current main; run CI, Performance Acceptance and Static Security Quality on the exact resulting PR HEAD; obtain independent review and required approval; merge only when repository rules allow; then verify checks on the exact merge commit. Record SHA, run IDs, artifact links, review decision and merge/post-merge SHAs in the Master Project Index. Gates 1–16 remain frozen.
