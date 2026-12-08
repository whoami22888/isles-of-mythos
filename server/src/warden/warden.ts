import type { Pool } from "pg";
import { runEconomyMutation, type Inventory } from "../economy.js";
import { StoreError, inTx, type Tx } from "../storefront/store.js";
import { log } from "../logger.js";
import { VOYAGES } from "../survival/survival.js";
import {
  RULES, attestationFindings, autoStatus, evidenceFindings, gainRates, hoardFindings, rateFindings, score, toStat, voyageFindings,
  type Attestation, type Finding, type IntegrityPolicy, type RuleId, type WardenStatus,
} from "./rules.js";

export const WARDEN_ACTOR = "warden";
/** Status lookups are cached briefly so enforcement does not cost a query per request. */
const STATUS_CACHE_MS = 15_000;

export interface WardenCase {
  userId: string; username: string | null; score: number; status: WardenStatus; reason: string | null;
  banUntil: string | null; updatedAt: string;
}

/**
 * The AI Warden: scores players from rule-based and statistical evidence,
 * applies the reversible mitigations itself and logs every decision with its
 * evidence. Bans, rollbacks and clears are admin actions through the console.
 *
 * Effects by status:
 * - watch: listed for review only.
 * - shadow_limited: hidden from leaderboards (records kept as evidence).
 * - quarantined: also blocked from moving value to other players (trades,
 *   auctions, guild bank, gifts) until an admin clears them.
 * - banned: every gameplay write and the game socket are refused until ban_until.
 */
export class Warden {
  private readonly cache = new Map<string, { status: WardenStatus; banUntil: number | null; at: number }>();

  constructor(private readonly db: Pool, private readonly policy: IntegrityPolicy) {}

  // ---- enforcement -----------------------------------------------------------------------

  async statusOf(userId: string, nowMs = Date.now()): Promise<WardenStatus> {
    const hit = this.cache.get(userId);
    let entry = hit && nowMs - hit.at < STATUS_CACHE_MS ? hit : undefined;
    if (!entry) {
      const r = await this.db.query<{ status: WardenStatus; ban_until: Date | null }>("SELECT status, ban_until FROM warden_players WHERE user_id=$1", [userId]);
      entry = { status: r.rows[0]?.status ?? "clear", banUntil: r.rows[0]?.ban_until?.getTime() ?? null, at: nowMs };
      if (this.cache.size > 50_000) this.cache.clear();
      this.cache.set(userId, entry);
    }
    // A timed ban lapses to quarantine (an admin still reviews before a full clear).
    if (entry.status === "banned" && entry.banUntil !== null && entry.banUntil <= nowMs) return "quarantined";
    return entry.status;
  }

  forget(userId: string): void { this.cache.delete(userId); }

  // ---- detection ---------------------------------------------------------------------------

  /** Client integrity report at sign-in. Returns the verdict (never the expected values). */
  async attest(userId: string, a: Attestation, now = new Date()): Promise<{ verdict: string }> {
    const { verdict, findings } = attestationFindings(a, this.policy);
    await this.db.query(
      "INSERT INTO client_attestations(user_id,build_id,package_name,platform,content_hash,signing_cert_sha256,debugger,verdict,created_at) VALUES($1,$2,$3,$4,$5,$6,$7,$8,$9)",
      [userId, a.buildId, a.packageName, a.platform, a.contentHash?.toLowerCase() ?? null, a.signingCertSha256 ? a.signingCertSha256.toLowerCase().replace(/:/g, "") : null, a.debugger ?? false, verdict, now]);
    if (findings.length > 0) {
      const day = now.toISOString().slice(0, 10);
      await this.addFindings(userId, findings.map((f) => ({ ...f, dedupe: `${f.rule}:${a.buildId}:${day}` })), now);
    }
    return { verdict };
  }

  /** Records findings as evidence, rescores the player and applies the automatic mitigation. */
  async addFindings(userId: string, findings: Finding[], now = new Date()): Promise<{ score: number; status: WardenStatus; added: number }> {
    return inTx(this.db, async (tx) => {
      await tx.query("INSERT INTO warden_players(user_id) VALUES($1) ON CONFLICT DO NOTHING", [userId]);
      const row = await tx.query<{ status: WardenStatus }>("SELECT status FROM warden_players WHERE user_id=$1 FOR UPDATE", [userId]);
      let added = 0;
      for (const f of findings) {
        const rule = RULES[f.rule];
        const r = await tx.query(
          `INSERT INTO warden_signals(user_id,rule,severity,weight,evidence,dedupe_key,created_at) VALUES($1,$2,$3,$4,$5::jsonb,$6,$7)
           ON CONFLICT (user_id, dedupe_key) WHERE dedupe_key IS NOT NULL DO NOTHING`,
          [userId, f.rule, rule.severity, rule.weight, JSON.stringify(f.evidence), f.dedupe ?? null, now]);
        added += r.rowCount ?? 0;
      }
      const result = await this.rescore(tx, userId, row.rows[0].status, now);
      return { ...result, added };
    });
  }

  private async rescore(tx: Tx, userId: string, current: WardenStatus, now: Date): Promise<{ score: number; status: WardenStatus }> {
    // Signals older than 14 days weigh < 1 % and are left out of the score (kept as evidence).
    const sig = await tx.query<{ rule: RuleId; weight: number; created_at: Date }>(
      "SELECT rule, weight, created_at FROM warden_signals WHERE user_id=$1 AND created_at > $2::timestamptz - interval '14 days' AND created_at <= $2",
      [userId, now]);
    const reviewed = await tx.query<{ created_at: Date }>("SELECT max(created_at) AS created_at FROM warden_actions WHERE user_id=$1 AND action='clear'", [userId]);
    const since = reviewed.rows[0]?.created_at ?? null;
    const live = sig.rows.filter((s) => !since || s.created_at > since);
    const value = score(live.map((s) => ({ rule: s.rule, weight: s.weight, createdAt: s.created_at })), now);
    const critical = live.some((s) => RULES[s.rule].severity === "CRITICAL");
    const status = autoStatus(current, value, critical);
    const top = live.sort((a, b) => b.weight - a.weight)[0];
    await tx.query("UPDATE warden_players SET score=$2, status=$3, reason=COALESCE($4, reason), updated_at=$5 WHERE user_id=$1",
      [userId, value, status, status !== current && top ? RULES[top.rule].note : null, now]);
    if (status !== current) {
      await this.logAction(tx, userId, WARDEN_ACTOR, status === "clear" ? "auto_clear" : `auto_${status}`, top ? RULES[top.rule].note : null, { score: value, from: current }, now);
      await this.applyEffects(tx, userId, status);
      // No player identifier in diagnostic logs; the per-player record is warden_actions.
      log("warden_status", { from: current, to: status });
    }
    this.forget(userId);
    return { score: value, status };
  }

  private async applyEffects(tx: Tx, userId: string, status: WardenStatus): Promise<void> {
    const hidden = status === "shadow_limited" || status === "quarantined" || status === "banned";
    await tx.query("UPDATE survival_voyage_records SET hidden=$2 WHERE user_id=$1 AND hidden<>$2", [userId, hidden]);
  }

  private async logAction(tx: Tx | Pool, userId: string, actor: string, action: string, reason: string | null, details: Record<string, unknown>, now: Date): Promise<void> {
    await tx.query("INSERT INTO warden_actions(user_id,actor,action,reason,details,created_at) VALUES($1,$2,$3,$4,$5::jsonb,$6)",
      [userId, actor, action, reason?.slice(0, 200) ?? null, JSON.stringify(details), now]);
  }

  /**
   * One Warden pass: snapshot active players, then score gain rates and holdings
   * against the population, anti-cheat evidence since the last pass and timed runs.
   */
  async scan(now = new Date(), options: { activeHours?: number; userIds?: string[] } = {}): Promise<{ players: number; flagged: number; findings: number }> {
    const scope = options.userIds ?? null;
    const players = await this.db.query<{ user_id: string; gold: string; pearls: string; xp: string; inventory: Inventory }>(
      `SELECT user_id, gold, COALESCE(pearls,0) AS pearls, xp, inventory FROM player_profiles
       WHERE updated_at > $1::timestamptz - make_interval(hours => $2) AND ($3::uuid[] IS NULL OR user_id = ANY($3))`, [now, options.activeHours ?? 48, scope]);
    const rows = players.rows.map((p) => {
      const inventory = (p.inventory ?? {}) as Record<string, number>;
      const items = Object.values(inventory).reduce((s, q) => s + (Number.isFinite(q) ? Math.max(0, q) : 0), 0);
      return { userId: p.user_id, gold: toStat(p.gold), pearls: toStat(p.pearls), xp: toStat(p.xp), items, inventory };
    });
    const rates = new Map<string, { gold: number; pearls: number; xp: number; hours: number }>();
    for (const p of rows) {
      const prev = await this.db.query<{ gold: string; pearls: string; xp: string; items: string; taken_at: Date }>(
        "SELECT gold, pearls, xp, items, taken_at FROM warden_snapshots WHERE user_id=$1 AND taken_at < $2 ORDER BY taken_at DESC LIMIT 1", [p.userId, now]);
      await this.db.query("INSERT INTO warden_snapshots(user_id,gold,pearls,xp,items,inventory,taken_at) VALUES($1,$2,$3,$4,$5,$6::jsonb,$7)",
        [p.userId, p.gold, p.pearls, p.xp, p.items, JSON.stringify(p.inventory), now]);
      const last = prev.rows[0];
      if (!last) continue;
      const bought = await this.db.query<{ pearls: string | null }>(
        "SELECT SUM(pearls_credited) AS pearls FROM google_play_purchases WHERE user_id=$1 AND fulfilled_at > $2 AND fulfilled_at <= $3", [p.userId, last.taken_at, now]);
      const rate = gainRates(
        { gold: toStat(last.gold), pearls: toStat(last.pearls), xp: toStat(last.xp), items: toStat(last.items), takenAt: last.taken_at },
        { gold: p.gold, pearls: p.pearls, xp: p.xp, items: p.items, takenAt: now }, toStat(bought.rows[0]?.pearls));
      if (rate) rates.set(p.userId, rate);
    }
    const ratePop = { gold: [...rates.values()].map((r) => r.gold), pearls: [...rates.values()].map((r) => r.pearls), xp: [...rates.values()].map((r) => r.xp) };
    const holdPop = { gold: rows.map((r) => r.gold), items: rows.map((r) => r.items) };
    const evidence = await this.db.query<{ user_id: string; event_type: string; n: string }>(
      `SELECT e.user_id, e.event_type, count(*) AS n FROM anti_cheat_evidence e
       LEFT JOIN warden_players w ON w.user_id = e.user_id
       WHERE e.occurred_at > COALESCE(w.last_scan_at, $1::timestamptz - interval '1 hour') AND e.occurred_at <= $1
         AND ($2::uuid[] IS NULL OR e.user_id = ANY($2))
       GROUP BY e.user_id, e.event_type`, [now, scope]);
    const counts = new Map<string, Record<string, number>>();
    for (const e of evidence.rows) {
      const c = counts.get(e.user_id) ?? {};
      c[e.event_type] = Number(e.n) + (c[e.event_type] ?? 0);
      counts.set(e.user_id, c);
    }
    const voyageRuns = new Map<string, number[]>();
    const lastRun = new Map<string, string>();
    // Runs after the player's last admin review only, keyed by the newest run:
    // unchanged history cannot add new signals scan after scan.
    const runs = await this.db.query<{ id: string; user_id: string; voyage_id: string; seconds: number }>(
      `SELECT r.id, r.user_id, r.voyage_id, r.seconds FROM survival_voyage_runs r
       WHERE r.created_at > $1::timestamptz - interval '7 days' AND r.created_at <= $1 AND ($2::uuid[] IS NULL OR r.user_id = ANY($2))
         AND r.created_at > COALESCE((SELECT max(a.created_at) FROM warden_actions a WHERE a.user_id = r.user_id AND a.action = 'clear'), '-infinity'::timestamptz)
       ORDER BY r.created_at, r.id`, [now, scope]);
    for (const r of runs.rows) {
      const k = `${r.user_id}|${r.voyage_id}`;
      voyageRuns.set(k, [...(voyageRuns.get(k) ?? []), Number(r.seconds)]);
      lastRun.set(k, String(r.id));
    }
    const bucket = now.toISOString().slice(0, 13);
    const day = now.toISOString().slice(0, 10);
    const users = new Set([...rows.map((r) => r.userId), ...counts.keys(), ...[...voyageRuns.keys()].map((k) => k.split("|")[0])]);
    let flagged = 0;
    let total = 0;
    for (const userId of users) {
      const findings: Finding[] = [];
      const holding = rows.find((r) => r.userId === userId);
      const rate = rates.get(userId);
      if (rate) findings.push(...rateFindings(rate, ratePop));
      if (holding) findings.push(...hoardFindings(holding, holdPop));
      findings.push(...evidenceFindings(counts.get(userId) ?? {}));
      for (const [key, list] of voyageRuns) {
        const [uid, voyageId] = key.split("|");
        if (uid === userId && Object.hasOwn(VOYAGES, voyageId)) findings.push(...voyageFindings(list, VOYAGES[voyageId].minSeconds).map((f) => ({ ...f, dedupe: `${f.rule}:${voyageId}:run${lastRun.get(key) ?? ""}`, evidence: { ...f.evidence, voyageId } })));
      }
      const keyed = findings.map((f) => ({ ...f, dedupe: f.dedupe ?? `${f.rule}:${String(f.evidence.metric ?? f.evidence.voyageId ?? "")}:${String(f.evidence.item ?? "")}:${f.daily ? day : bucket}` }));
      if (keyed.length > 0) {
        const r = await this.addFindings(userId, keyed, now);
        total += r.added;
        if (r.status !== "clear") flagged += 1;
      } else {
        // Decay: a "watch" player with no new evidence can drop back to clear.
        const w = await this.db.query<{ status: WardenStatus }>("SELECT status FROM warden_players WHERE user_id=$1", [userId]);
        if (w.rows[0]?.status === "watch") await inTx(this.db, (tx) => this.rescore(tx, userId, "watch", now));
      }
      await this.db.query("INSERT INTO warden_players(user_id,last_scan_at) VALUES($1,$2) ON CONFLICT (user_id) DO UPDATE SET last_scan_at=$2", [userId, now]);
    }
    return { players: users.size, flagged, findings: total };
  }

  // ---- admin console -----------------------------------------------------------------------

  async cases(status?: WardenStatus, limit = 100): Promise<WardenCase[]> {
    const r = await this.db.query<{ user_id: string; username: string | null; score: number; status: WardenStatus; reason: string | null; ban_until: Date | null; updated_at: Date }>(
      `SELECT w.user_id, u.username, w.score, w.status, w.reason, w.ban_until, w.updated_at FROM warden_players w LEFT JOIN users u ON u.id=w.user_id
       WHERE ($1::text IS NULL AND w.status <> 'clear') OR w.status = $1 ORDER BY w.score DESC, w.updated_at DESC LIMIT $2`, [status ?? null, limit]);
    return r.rows.map((x) => ({ userId: x.user_id, username: x.username, score: Number(x.score), status: x.status, reason: x.reason, banUntil: x.ban_until?.toISOString() ?? null, updatedAt: x.updated_at.toISOString() }));
  }

  async caseDetail(userId: string) {
    const [player, signals, actions, snapshots, attestations] = await Promise.all([
      this.db.query<Record<string, unknown>>("SELECT w.*, u.username FROM warden_players w LEFT JOIN users u ON u.id=w.user_id WHERE w.user_id=$1", [userId]),
      this.db.query("SELECT id, rule, severity, weight, evidence, created_at FROM warden_signals WHERE user_id=$1 ORDER BY created_at DESC LIMIT 200", [userId]),
      this.db.query("SELECT id, actor, action, reason, details, created_at FROM warden_actions WHERE user_id=$1 ORDER BY created_at DESC LIMIT 200", [userId]),
      this.db.query("SELECT id, gold, pearls, xp, items, taken_at FROM warden_snapshots WHERE user_id=$1 ORDER BY taken_at DESC LIMIT 50", [userId]),
      this.db.query("SELECT build_id, package_name, platform, verdict, debugger, created_at FROM client_attestations WHERE user_id=$1 ORDER BY created_at DESC LIMIT 20", [userId]),
    ]);
    return { player: player.rows[0] ?? null, signals: signals.rows, actions: actions.rows, snapshots: snapshots.rows, attestations: attestations.rows };
  }

  /** Admin decision on a case. Every action is logged with the admin's id. */
  async act(userId: string, adminId: string, action: "warn" | "ban" | "clear" | "shadow" | "quarantine", reason: string, banHours?: number, now = new Date()) {
    return inTx(this.db, async (tx) => {
      const exists = await tx.query("SELECT 1 FROM users WHERE id=$1", [userId]);
      if (!exists.rows[0]) throw new StoreError("PLAYER_NOT_FOUND", 404);
      await tx.query("INSERT INTO warden_players(user_id) VALUES($1) ON CONFLICT DO NOTHING", [userId]);
      const cur = await tx.query<{ status: WardenStatus }>("SELECT status FROM warden_players WHERE user_id=$1 FOR UPDATE", [userId]);
      const from = cur.rows[0].status;
      const next: WardenStatus = action === "ban" ? "banned" : action === "clear" ? "clear" : action === "shadow" ? "shadow_limited" : action === "quarantine" ? "quarantined" : from;
      // Only a ban sets the deadline; actions that keep the status (warn) keep it too.
      const kept = await tx.query<{ ban_until: Date | null }>("SELECT ban_until FROM warden_players WHERE user_id=$1", [userId]);
      const banUntil = action === "ban" ? (banHours ? new Date(now.getTime() + banHours * 3_600_000) : null) : next === from ? (kept.rows[0]?.ban_until ?? null) : null;
      await tx.query("UPDATE warden_players SET status=$2, reason=$3, ban_until=$4, score=CASE WHEN $5 THEN 0 ELSE score END, updated_at=$6 WHERE user_id=$1",
        [userId, next, reason.slice(0, 200), banUntil, action === "clear", now]);
      await this.logAction(tx, userId, adminId, action, reason, { from, to: next, banHours: banHours ?? null }, now);
      if (next !== from) await this.applyEffects(tx, userId, next);
      this.forget(userId);
      return { userId, status: next, banUntil: banUntil?.toISOString() ?? null };
    });
  }

  /**
   * Restores gold, pearls and inventory from a Warden snapshot (e.g. before a
   * duplication exploit). Logged with before/after; XP and purchases are untouched.
   */
  async rollback(userId: string, adminId: string, snapshotId: number, reason: string, now = new Date()) {
    return inTx(this.db, async (tx) => {
      const snap = await tx.query<{ gold: string; pearls: string; inventory: Inventory; taken_at: Date }>(
        "SELECT gold, pearls, inventory, taken_at FROM warden_snapshots WHERE id=$1 AND user_id=$2", [snapshotId, userId]);
      if (!snap.rows[0]) throw new StoreError("SNAPSHOT_NOT_FOUND", 404);
      const s = snap.rows[0];
      const before = await tx.query<{ gold: string; pearls: string; inventory: Inventory }>("SELECT gold, COALESCE(pearls,0) AS pearls, inventory FROM player_profiles WHERE user_id=$1 FOR UPDATE", [userId]);
      await runEconomyMutation(tx, userId, () => ({ gold: BigInt(s.gold), inventory: s.inventory, value: null }), "warden.rollback");
      await tx.query("UPDATE player_profiles SET pearls=$2 WHERE user_id=$1", [userId, s.pearls]);
      await this.logAction(tx, userId, adminId, "rollback", reason, {
        snapshotId, snapshotAt: s.taken_at.toISOString(),
        before: { gold: before.rows[0].gold, pearls: before.rows[0].pearls },
        after: { gold: s.gold, pearls: s.pearls },
      }, now);
      return { userId, snapshotId, gold: s.gold, pearls: s.pearls };
    });
  }

  async recentActions(limit = 100) {
    const r = await this.db.query<{ id: string; user_id: string; username: string | null; actor: string; action: string; reason: string | null; details: unknown; created_at: Date }>("SELECT a.id, a.user_id, u.username, a.actor, a.action, a.reason, a.details, a.created_at FROM warden_actions a LEFT JOIN users u ON u.id=a.user_id ORDER BY a.created_at DESC LIMIT $1", [limit]);
    return r.rows;
  }
}
