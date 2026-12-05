# PostgreSQL 18 → 19 upgrade (issue #349)

## What changed in the repo
- CI, Performance Acceptance and `docker-compose.yml` now pin Chainguard PostgreSQL 19:
  `cgr.dev/chainguard/postgres@sha256:738852799136b43e3437575b8a972112d1f47a8c50fb5cd4b87c6900ece8e256`.
- Performance Acceptance asserts `server_version_num` is in `[190000, 200000)`, and cosign still verifies the signature, SLSA provenance and SPDX SBOM for both platform manifests.
- `.trivyignore.yaml` and the `--ignorefile` flag are removed. The HIGH/CRITICAL gate runs with no exception. Local check on 2026-12-06 with Trivy 0.77.0 (`--ignore-unfixed --severity HIGH,CRITICAL`): 0 findings.

## Production (Neon) is not affected
The live game database is Neon PostgreSQL 18 (managed), not this container image. The OpenSSL QUIC CVEs were in the Chainguard image used by CI and self-hosted compose. They never applied to Neon. A Neon major-version move is a separate owner decision: create a PG19 project, restore a dump, and switch `DATABASE_URL`.

## Self-hosted compose: moving an existing PG18 volume
PG19 cannot start on a PG18 data directory. To keep that from happening, compose now mounts a **new** volume, `postgres19_data`. The old `postgres_data` volume is never opened by PG19, so it stays intact as the rollback copy.

1. **Back up (verified).** With the old stack still on the PG18 pin (`git checkout <previous main>`):
   `docker compose exec postgres pg_dump -U "$POSTGRES_USER" -d "$POSTGRES_DB" -Fc -f /tmp/isles.dump && docker compose cp postgres:/tmp/isles.dump ./isles-pg18.dump`.
   Then restore-test it into a scratch PG18 container and compare table row counts.
2. **Start PG19.** `git checkout main && docker compose up -d postgres`. This creates an empty `postgres19_data`.
3. **Restore.** `docker compose cp ./isles-pg18.dump postgres:/tmp/isles.dump && docker compose exec postgres pg_restore -U "$POSTGRES_USER" -d "$POSTGRES_DB" --no-owner /tmp/isles.dump`.
4. **Verify.** `docker compose run --rm migrate` should report no pending migrations. Then check `SELECT count(*) FROM pgmigrations` (54 or more), row counts, `ANALYZE`, and `/ready`.
5. **Roll back if needed.** Check out the previous main (PG18 pin, `postgres_data` volume) and run `docker compose up -d`. The PG18 volume was never modified.

Use `pg_upgrade --link` only if the dump is too large to restore in your window. Run `--check` first, on a copy of the volume.
