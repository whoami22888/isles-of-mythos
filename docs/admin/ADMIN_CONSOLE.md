# Admin console (t275u)

A small web admin page served by the game server at **`/admin`**. Admin features: admin login with lockout, a free shop for admins, live game settings and AI options with rollback, a player stats and happiness dashboard, and an audit log.

## Web console and in-game admin mode
- **Web console (`/admin`)** is the full surface: AI Warden, player lookup and edit, story skip, mail and grants, economy, live settings, devices, logs. Strict CSP (`script-src 'self'`, no inline script, `frame-ancestors 'none'`), all data rendered with `textContent`.
- **In-game admin mode** (8 Dec): signing in on the title screen's **Admin** tab with the admin credential opens the game on the admin's own player account plus an **ADMIN** button. It gives story skip forward/back and chapter jumps, self-grants (gold, pearls, resources, max pass, all cosmetics), the Warden queue (scan, clear, quarantine, 24 h ban) and live event toggles (2× pass XP, pause rewarded ads).
- The APK only carries the panel UI. Every action is an admin API call that the server re-authorises per request (admin token role + `admin_accounts`/`ADMIN_USER_IDS`), so the UI alone grants nothing. Admin and gameplay tokens stay separate: gameplay routes reject admin tokens and admin routes reject player tokens. The admin token is held in memory only.

The admin's own game account gets the whole shop free in-game, decided server-side from the account UUID.

## Separate admin login, remember device, auto-login
- **Separate credential:** set `IOM_ADMIN_LOGIN` (login name), `IOM_ADMIN_PASSWORD_HASH` (an `$argon2id$` hash, never the plain password) and `IOM_ADMIN_USER_ID` (the admin's game account UUID). With these set, that account can only enter admin mode with this credential; its normal player password is refused on `/auth/admin/login`.
  - Make the hash locally, e.g. `node -e "require('argon2').hash(process.argv[1],{type:2}).then(console.log)" '<password>'` in `server/`, and paste only the hash into Render's environment.
- **Remember device:** with *Remember me* ticked, admin login returns a 32-byte device token. The server stores only its SHA-256 (`admin_devices`, 30 days). The game keeps it in the encrypted `user://` session file; the web console keeps it in `localStorage`.
- **Auto-login:** on start the game (or page) calls `/auth/admin/device-login`. Each use rotates the token (single-use); a replayed old token is refused. Devices can be revoked from the **Devices** tab. *Remember password* (game only, off by default) stores the password in the same encrypted file.

## Secrets and config (env only, never in git)
| Name | Secret? | Purpose |
|---|---|---|
| `IOM_ADMIN_LOGIN` | yes | separate admin login name |
| `IOM_ADMIN_PASSWORD_HASH` | yes | argon2id hash of the admin password |
| `IOM_ADMIN_USER_ID` | yes | admin's game account UUID (also added to the admin allowlist) |
| `ADMIN_SETUP_TOKEN` | yes | one-time web setup (remove after use) |
| `ADMIN_USER_IDS` | yes | extra admin account UUIDs |
| `JWT_SECRET` | yes | signs all tokens |
| `WARDEN_PACKAGE_NAME` | no | expected Android package (default `com.whoami22888.islesofmythos`) |
| `WARDEN_SIGNING_CERT_SHA256` | no | comma-separated release signing cert digests |
| `WARDEN_BUILD_HASHES` | no | comma-separated known-good build hashes |
| `WARDEN_SCAN_MINUTES` | no | Warden scan interval (default 30, 0 = off) |

## AI Warden
Server-side anti-cheat (`server/src/warden/`): rule-based limits plus robust statistics (median/MAD z-scores against the active population) over gain rate, hoarding, voyage times, anti-cheat evidence (speed/teleport, duplication) and client attestation (package, signing cert, build hash, debugger). Scores decay with a 24 h half-life. Auto-mitigation only escalates and never bans: watch (30) → shadow-limit (60, voyage records hidden) → quarantine (85, trades, auctions and guild bank refused). Bans, clears and rollbacks are admin actions, each logged with evidence and before/after balances. Attestation is client-reported; Play Integrity token verification is not implemented yet.

## Setting the admin password (one time)
No password or default credential exists in the code or the repo.

1. Generate a long random secret on your own machine, for example `openssl rand -hex 32`. Keep it private.
2. In Render, go to the service, then **Environment**. Add `ADMIN_SETUP_TOKEN` with that value and save. This redeploys or restarts the service. Tokens shorter than 32 characters are ignored, which keeps setup disabled.
3. Open `https://<your-server>/admin`. The **First-time admin setup** form appears only while the token is set and no admin exists yet.
4. Enter the setup token. Choose a username, an email and a password of 12 or more characters. Submit.
   - The password is stored only as an argon2id hash.
   - Setup works exactly once. It is serialised with a database lock, and any later attempt returns 409.
5. Sign in on the same page with that username and password.
6. **Remove `ADMIN_SETUP_TOKEN`** from the Render environment. Setup is already closed, and removing the token turns the endpoint off completely (404).

Without the separate `IOM_ADMIN_*` credential, the same username and password also work in the game's normal login. In-game, that account's shop purchases are free.

Alternative: the existing `ADMIN_USER_IDS` env allowlist still works. It is a comma-separated list of user UUIDs, and each account keeps its own password.

## Security controls
- **Login rate limit:** `/auth/admin/login` allows 5 requests per minute per IP. `/admin/setup` allows 5 per minute.
- **Lockout:** 5 failed admin logins for an identifier lock it for 15 minutes, across all server instances, even with the correct password. The lock is checked before any password work and applies to unknown identifiers too, so it does not reveal which accounts exist.
- **Role check on every admin request:**
  - The token must have `role:"admin"` and `typ:"access"`.
  - Membership is re-checked against `admin_accounts` or `ADMIN_USER_IDS` on every request.
  - A forged or stale role claim on a non-admin account gets 403.
- **Audit log** (`admin_audit_log`) records:
  - setup and failed setup
  - login and failed login (the identifier is stored only as a short hash)
  - settings publish and rollback
  - every free shop purchase (item, quantity, list price, transaction id)
  - No IP addresses or new PII are stored.
- **Free shop:**
  - `/shop/purchase` and the WebSocket `shop_purchase` look up the authenticated UUID server-side.
  - Unknown body fields are stripped, so no client flag can make a purchase free.
- **Maintenance mode:**
  - Non-admin gameplay writes get 503, and new non-admin game sockets are refused (`MAINTENANCE`).
  - Auth, the admin console, health checks and GET requests keep working.
  - Players already connected are not kicked.

## Live game settings and AI options
These are stored append-only in `game_config_versions`, and the newest row is live. Each instance picks up changes within 30 s. The instance that receives the change applies it immediately.

Values are validated strictly. Unknown keys, wrong types and out-of-range values are rejected with 400.

**Rollback** to any earlier version, or to v0 (defaults), adds a new version that copies the old one. History is never rewritten.

| Setting | Range (default) | Where it is used |
|---|---|---|
| `maintenanceMode` | bool (false) | app.ts gameplay gate + socket auth |
| `economy.gatherYieldMultiplier` | 0.5–5 (1) | resource-gathering.ts: items per gather (minimum 1) |
| `worldEvents.enabled` | bool (true) | world-events.ts spawn loop |
| `worldEvents.spawnIntervalMinutes` | 1–240 (10) | world-events.ts spawn interval |
| `ai.creatureAggroMultiplier` | 0.25–3 (1) | combat.ts `createCombatTarget` aggro range (new spawns) |
| `ai.creatureAttackMultiplier` | 0.25–3 (1) | combat.ts `createCombatTarget` attack (difficulty, new spawns) |
| `ai.invasionAggroMultiplier` | 0.25–3 (1) | invasion.ts wave `aggro_range` (new invasions) |
| `scenarioDirector.enabled` / `frequencyMultiplier` | bool (false) / 0–5 (1) | **Stored only.** The B-014 scenario director is not wired into live play yet; the panel marks it inactive. |

Not included, because the code has no single knob for it: a global XP multiplier (XP is granted in several separate systems, with no central grant path) and NPC crew "aggression".

## Stats dashboard
`GET /admin/api/stats` returns aggregates only, with no usernames, emails or per-player rows. Session data comes from the new `player_sessions` table, which holds only the user id and start/end times for game sockets.

| Metric | Definition |
|---|---|
| DAU / WAU / MAU | distinct players with a session active in the last 1 / 7 / 30 days |
| Session length | average and median of sessions that ended in the last 7 days |
| D1 / D7 retention | of players who signed up 2–31 (D1) or 8–37 (D7) days ago, the share who started a session on day 1 (D1) or day 7 (D7) after signup |
| Churn (7d) | of players active 8–30 days ago, the share with no session in the last 7 days |
| Quit points | level distribution of players last online more than 7 days ago |
| Levels | distribution and average from `player_profiles` |
| Currency in/out | from `economy_transactions` over 7 days, per operation |
| Shop gold spent | from `currency_transactions` |
| Purchases | gold shop requests and Google Play purchases (count, buyers, pearls) over 7 days |
| Errors | server 5xx and request count since boot; anti-cheat flags over 7 days |

Client crash telemetry is not instrumented yet and is reported as such. Session tracking starts when this ships, so DAU, session and retention figures fill in from then on. Until then, `activeLast24hByProfile` (from `last_online_at`) gives a rough DAU.

The happiness score is described in [HAPPINESS.md](HAPPINESS.md).
