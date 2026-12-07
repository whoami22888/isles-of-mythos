import type { Pool } from "pg";

// Process-local request counters for the stability signal (reset on restart).
const httpCounters = { total: 0, serverErrors: 0, since: new Date() };
export function recordHttpResponse(statusCode: number): void {
  httpCounters.total += 1;
  if (statusCode >= 500) httpCounters.serverErrors += 1;
}
export function resetHttpCountersForTests(): void {
  httpCounters.total = 0; httpCounters.serverErrors = 0; httpCounters.since = new Date();
}

export interface Rate { cohort: number; retained: number; rate: number | null }

export interface HappinessInputs {
  d1: Rate; d7: Rate; medianSessionMinutes: number | null; dau: number; mau: number;
  churn: { priorActive: number; churned: number; rate: number | null };
  http: { total: number; serverErrors: number };
}

/**
 * Composite player-happiness score, 0-100. Documented in docs/admin/HAPPINESS.md.
 * Each component is normalised to 0..1 against a target and capped at 1:
 *   D1 retention        25%  d1 / 0.40
 *   D7 retention        20%  d7 / 0.15
 *   Median session      20%  minutes / 15
 *   Stickiness DAU/MAU  15%  (dau/mau) / 0.20
 *   Not churning        10%  1 - churn7
 *   Server stability    10%  1 - 20 * (5xx / requests)   (5% errors => 0)
 * Components without enough data (cohort/sample < MIN_SAMPLE, or no requests) are
 * skipped and the remaining weights renormalised; with no usable component the
 * score is null.
 */
export const HAPPINESS_MIN_SAMPLE = 10;
export const HAPPINESS_WEIGHTS = { d1: 0.25, d7: 0.2, session: 0.2, stickiness: 0.15, churn: 0.1, stability: 0.1 } as const;

export function happinessScore(i: HappinessInputs): { score: number | null; components: Record<string, number | null> } {
  const clamp = (v: number) => Math.max(0, Math.min(1, v));
  const c: Record<keyof typeof HAPPINESS_WEIGHTS, number | null> = {
    d1: i.d1.cohort >= HAPPINESS_MIN_SAMPLE && i.d1.rate !== null ? clamp(i.d1.rate / 0.4) : null,
    d7: i.d7.cohort >= HAPPINESS_MIN_SAMPLE && i.d7.rate !== null ? clamp(i.d7.rate / 0.15) : null,
    session: i.medianSessionMinutes !== null ? clamp(i.medianSessionMinutes / 15) : null,
    stickiness: i.mau >= HAPPINESS_MIN_SAMPLE ? clamp(i.dau / i.mau / 0.2) : null,
    churn: i.churn.priorActive >= HAPPINESS_MIN_SAMPLE && i.churn.rate !== null ? clamp(1 - i.churn.rate) : null,
    stability: i.http.total > 0 ? clamp(1 - 20 * (i.http.serverErrors / i.http.total)) : null,
  };
  let weight = 0, sum = 0;
  for (const key of Object.keys(HAPPINESS_WEIGHTS) as Array<keyof typeof HAPPINESS_WEIGHTS>) {
    const v = c[key];
    if (v === null) continue;
    weight += HAPPINESS_WEIGHTS[key]; sum += HAPPINESS_WEIGHTS[key] * v;
  }
  const round = (v: number | null) => v === null ? null : Math.round(v * 1000) / 1000;
  return {
    score: weight > 0 ? Math.round((sum / weight) * 1000) / 10 : null,
    components: Object.fromEntries(Object.entries(c).map(([k, v]) => [k, round(v)])),
  };
}

const LEVEL_BUCKET = "CASE WHEN level <= 1 THEN '1' WHEN level <= 4 THEN '2-4' WHEN level <= 9 THEN '5-9' WHEN level <= 19 THEN '10-19' ELSE '20+' END";
const ACTIVE = (interval: string) => `(started_at >= CURRENT_TIMESTAMP - interval '${interval}' OR ended_at >= CURRENT_TIMESTAMP - interval '${interval}')`;

function rate(cohort: number, retained: number): Rate {
  return { cohort, retained, rate: cohort > 0 ? Math.round((retained / cohort) * 10000) / 10000 : null };
}

async function one<T>(db: Pool, sql: string): Promise<T> {
  const r = await db.query(sql);
  return r.rows[0] as T;
}

/** Aggregate-only player statistics. No usernames, emails or per-player rows are returned. */
export async function collectPlayerStats(db: Pool) {
  const n = (v: unknown) => Number(v ?? 0);
  const players = await one<{ total: string; new7: string; active24_profile: string }>(db,
    "SELECT (SELECT COUNT(*) FROM users) AS total, (SELECT COUNT(*) FROM users WHERE created_at >= CURRENT_TIMESTAMP - interval '7 days') AS new7, (SELECT COUNT(*) FROM player_profiles WHERE last_online_at >= CURRENT_TIMESTAMP - interval '1 day') AS active24_profile");
  const active = await one<{ dau: string; wau: string; mau: string; live: string }>(db,
    `SELECT COUNT(DISTINCT user_id) FILTER (WHERE ${ACTIVE("1 day")}) AS dau, COUNT(DISTINCT user_id) FILTER (WHERE ${ACTIVE("7 days")}) AS wau, COUNT(DISTINCT user_id) AS mau, COUNT(DISTINCT user_id) FILTER (WHERE ended_at IS NULL AND started_at >= CURRENT_TIMESTAMP - interval '1 day') AS live FROM player_sessions WHERE ${ACTIVE("30 days")}`);
  const sessions = await one<{ count: string; avg_min: string | null; median_min: string | null }>(db,
    "SELECT COUNT(*) AS count, AVG(EXTRACT(EPOCH FROM (ended_at - started_at)) / 60) AS avg_min, percentile_cont(0.5) WITHIN GROUP (ORDER BY EXTRACT(EPOCH FROM (ended_at - started_at)) / 60) AS median_min FROM player_sessions WHERE ended_at IS NOT NULL AND started_at >= CURRENT_TIMESTAMP - interval '7 days'");
  const retention = async (day: number) => {
    const r = await one<{ cohort: string; retained: string }>(db,
      `SELECT COUNT(*) AS cohort, COUNT(*) FILTER (WHERE EXISTS (SELECT 1 FROM player_sessions s WHERE s.user_id=u.id AND s.started_at >= u.created_at + interval '${day} days' AND s.started_at < u.created_at + interval '${day + 1} days')) AS retained FROM users u WHERE u.created_at >= CURRENT_TIMESTAMP - interval '${day + 30} days' AND u.created_at < CURRENT_TIMESTAMP - interval '${day + 1} days'`);
    return rate(n(r.cohort), n(r.retained));
  };
  const d1 = await retention(1);
  const d7 = await retention(7);
  const churnRow = await one<{ prior: string; churned: string }>(db,
    "WITH prior AS (SELECT DISTINCT user_id FROM player_sessions WHERE started_at >= CURRENT_TIMESTAMP - interval '30 days' AND started_at < CURRENT_TIMESTAMP - interval '7 days') SELECT COUNT(*) AS prior, COUNT(*) FILTER (WHERE NOT EXISTS (SELECT 1 FROM player_sessions s WHERE s.user_id=prior.user_id AND (s.started_at >= CURRENT_TIMESTAMP - interval '7 days' OR s.ended_at IS NULL))) AS churned FROM prior");
  const churn = { priorActive: n(churnRow.prior), churned: n(churnRow.churned), rate: rate(n(churnRow.prior), n(churnRow.churned)).rate };
  const levels = await db.query<{ bucket: string; players: string }>(`SELECT ${LEVEL_BUCKET} AS bucket, COUNT(*) AS players FROM player_profiles GROUP BY 1 ORDER BY MIN(level)`);
  const avgLevel = await one<{ avg: string | null; max: string | null }>(db, "SELECT AVG(level) AS avg, MAX(level) AS max FROM player_profiles");
  const quit = await db.query<{ bucket: string; players: string }>(`SELECT ${LEVEL_BUCKET} AS bucket, COUNT(*) AS players FROM player_profiles WHERE last_online_at < CURRENT_TIMESTAMP - interval '7 days' GROUP BY 1 ORDER BY MIN(level)`);
  const gold = await db.query<{ operation: string; gold_in: string; gold_out: string; count: string }>(
    "SELECT operation, COALESCE(SUM(GREATEST(gold_after - gold_before, 0)), 0) AS gold_in, COALESCE(SUM(GREATEST(gold_before - gold_after, 0)), 0) AS gold_out, COUNT(*) AS count FROM economy_transactions WHERE created_at >= CURRENT_TIMESTAMP - interval '7 days' GROUP BY operation ORDER BY COUNT(*) DESC LIMIT 15");
  const shop = await one<{ purchases: string; buyers: string }>(db,
    "SELECT COUNT(*) AS purchases, COUNT(DISTINCT user_id) AS buyers FROM shop_purchase_requests WHERE created_at >= CURRENT_TIMESTAMP - interval '7 days'");
  const shopGold = await one<{ gold: string | null }>(db, "SELECT SUM(gold_spent) AS gold FROM currency_transactions WHERE created_at >= CURRENT_TIMESTAMP - interval '7 days'");
  const iap = await db.query<{ product_id: string; purchases: string; buyers: string; pearls: string }>(
    "SELECT product_id, COUNT(*) AS purchases, COUNT(DISTINCT user_id) AS buyers, COALESCE(SUM(pearls_credited), 0) AS pearls FROM google_play_purchases WHERE fulfilled_at >= CURRENT_TIMESTAMP - interval '7 days' GROUP BY product_id ORDER BY 2 DESC");
  const flags = await one<{ count: string }>(db, "SELECT COUNT(*) AS count FROM audit_logs WHERE created_at >= CURRENT_TIMESTAMP - interval '7 days'");

  const medianSessionMinutes = sessions.median_min === null ? null : Math.round(Number(sessions.median_min) * 10) / 10;
  const dau = n(active.dau), mau = n(active.mau);
  const happiness = happinessScore({ d1, d7, medianSessionMinutes, dau, mau, churn, http: httpCounters });
  return {
    generatedAt: new Date().toISOString(),
    players: { total: n(players.total), newLast7Days: n(players.new7), activeLast24hByProfile: n(players.active24_profile) },
    activity: { dau, wau: n(active.wau), mau, liveSessions: n(active.live), stickiness: mau > 0 ? Math.round((dau / mau) * 1000) / 1000 : null },
    sessions: { last7Days: n(sessions.count), avgMinutes: sessions.avg_min === null ? null : Math.round(Number(sessions.avg_min) * 10) / 10, medianMinutes: medianSessionMinutes },
    retention: { d1, d7 },
    churn,
    levels: { average: avgLevel.avg === null ? null : Math.round(Number(avgLevel.avg) * 10) / 10, max: avgLevel.max === null ? null : n(avgLevel.max), buckets: levels.rows.map(r => ({ bucket: r.bucket, players: n(r.players) })) },
    quitPoints: quit.rows.map(r => ({ levelBucket: r.bucket, players: n(r.players) })),
    economy7d: { byOperation: gold.rows.map(r => ({ operation: r.operation, goldIn: r.gold_in, goldOut: r.gold_out, count: n(r.count) })), shopGoldSpent: shopGold.gold ?? "0" },
    purchases7d: { shop: { purchases: n(shop.purchases), buyers: n(shop.buyers) }, googlePlay: iap.rows.map(r => ({ productId: r.product_id, purchases: n(r.purchases), buyers: n(r.buyers), pearls: r.pearls })) },
    errors: { serverRequestsSinceBoot: httpCounters.total, server5xxSinceBoot: httpCounters.serverErrors, countingSince: httpCounters.since.toISOString(), antiCheatFlags7d: n(flags.count), clientCrashes: null, clientCrashesNote: "Client crash telemetry is not instrumented yet." },
    happiness,
  };
}
