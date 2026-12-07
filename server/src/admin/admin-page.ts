// Server-served admin console (t275u). Static assets only: no secrets, no inline
// script (strict CSP), all data rendered with textContent. The token lives in memory
// only, so a reload signs out.
export const ADMIN_PAGE_HTML = `<!doctype html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<meta name="robots" content="noindex,nofollow"><title>Isles of Mythos admin</title>
<link rel="stylesheet" href="/admin/admin.css"></head>
<body>
<header><h1>Isles of Mythos admin</h1><span id="who"></span><button id="logout" hidden>Sign out</button></header>
<main>
<section id="setup" hidden><h2>First-time admin setup</h2>
<p>Enter the one-time setup token from the server environment (ADMIN_SETUP_TOKEN) and choose your admin username and password (12+ characters).</p>
<form id="setup-form"><label>Setup token <input name="setupToken" type="password" autocomplete="off" required></label>
<label>Username <input name="username" pattern="[A-Za-z0-9_]{3,32}" required></label>
<label>Email <input name="email" type="email" required></label>
<label>Password <input name="password" type="password" minlength="12" autocomplete="new-password" required></label>
<button>Create admin</button></form><p id="setup-msg" class="msg"></p></section>
<section id="login"><h2>Admin sign in</h2>
<form id="login-form"><label>Username or email <input name="identifier" autocomplete="username" required></label>
<label>Password <input name="password" type="password" autocomplete="current-password" required></label>
<button>Sign in</button></form><p id="login-msg" class="msg"></p></section>
<div id="console" hidden>
<nav><button data-tab="stats" class="on">Players &amp; happiness</button><button data-tab="settings">Game settings &amp; AI</button><button data-tab="audit">Audit log</button></nav>
<section id="tab-stats"><button id="refresh-stats">Refresh</button><div id="stats"></div></section>
<section id="tab-settings" hidden><form id="settings-form"></form><p id="settings-msg" class="msg"></p><h3>History</h3><div id="history"></div></section>
<section id="tab-audit" hidden><div id="audit"></div></section>
</div>
</main><script src="/admin/admin.js"></script></body></html>`;

export const ADMIN_PAGE_CSS = `body{font-family:system-ui,sans-serif;margin:0;background:#0f1720;color:#e6edf3}
header{display:flex;gap:1rem;align-items:center;padding:.6rem 1rem;background:#16212d}h1{font-size:1.1rem;margin:0;flex:1}
main{padding:1rem;max-width:1100px;margin:auto}section{margin-bottom:1.5rem}label{display:block;margin:.4rem 0}
input,select{padding:.35rem;background:#0b1118;color:#e6edf3;border:1px solid #33465a;border-radius:4px}
button{padding:.4rem .8rem;background:#2f6fb0;color:#fff;border:0;border-radius:4px;cursor:pointer;margin:.2rem}
nav button{background:#24384c}nav button.on{background:#2f6fb0}.msg{color:#ffb4a2}.ok{color:#9be29b}
table{border-collapse:collapse;margin:.5rem 0}td,th{border:1px solid #2a3a4a;padding:.25rem .5rem;text-align:left}
.score{font-size:3rem;font-weight:700}.card{display:inline-block;background:#16212d;padding:.6rem 1rem;margin:.3rem;border-radius:6px;vertical-align:top}
.inactive{opacity:.6}fieldset{border:1px solid #2a3a4a;margin:.5rem 0}`;

export const ADMIN_PAGE_JS = String.raw`"use strict";
let token = null;
const $ = (id) => document.getElementById(id);
function el(tag, text, cls) { const e = document.createElement(tag); if (text !== undefined && text !== null) e.textContent = String(text); if (cls) e.className = cls; return e; }
async function api(path, opts) {
  opts = opts || {};
  const headers = { "content-type": "application/json" };
  if (token) headers.authorization = "Bearer " + token;
  const res = await fetch(path, { method: opts.method || "GET", headers, body: opts.body ? JSON.stringify(opts.body) : undefined });
  const data = await res.json().catch(() => ({}));
  if (res.status === 401 || res.status === 403) { if (token) signOut("Session expired - sign in again."); }
  if (!res.ok) throw Object.assign(new Error(data.message || data.error || ("HTTP " + res.status)), { data, status: res.status });
  return data;
}
function formData(form) { return Object.fromEntries(new FormData(form).entries()); }
function signOut(msg) { token = null; $("console").hidden = true; $("login").hidden = false; $("logout").hidden = true; $("who").textContent = ""; $("login-msg").textContent = msg || ""; }
function table(headers, rows) { const t = el("table"); const h = el("tr"); headers.forEach(x => h.appendChild(el("th", x))); t.appendChild(h); rows.forEach(r => { const tr = el("tr"); r.forEach(c => tr.appendChild(el("td", c === null || c === undefined ? "-" : c))); t.appendChild(tr); }); return t; }
function pct(r) { return r === null || r === undefined ? "-" : (Math.round(r * 1000) / 10) + "%"; }

async function init() {
  try { const s = await api("/admin/setup/status"); $("setup").hidden = !s.setupAvailable; } catch (e) { /* ignore */ }
}
$("setup-form").addEventListener("submit", async (ev) => {
  ev.preventDefault(); const msg = $("setup-msg"); msg.className = "msg";
  try { await api("/admin/setup", { method: "POST", body: formData(ev.target) }); msg.className = "msg ok"; msg.textContent = "Admin created. Sign in below, then remove ADMIN_SETUP_TOKEN from the server environment."; ev.target.reset(); $("setup").hidden = true; }
  catch (e) { msg.textContent = e.message; }
});
$("login-form").addEventListener("submit", async (ev) => {
  ev.preventDefault(); $("login-msg").textContent = "";
  try { const r = await api("/auth/admin/login", { method: "POST", body: formData(ev.target) }); token = r.accessToken; ev.target.reset();
    $("who").textContent = "Signed in as " + r.user.username; $("login").hidden = true; $("setup").hidden = true; $("console").hidden = false; $("logout").hidden = false; loadStats(); loadSettings(); loadAudit(); }
  catch (e) { $("login-msg").textContent = e.status === 429 ? "Locked after too many failed attempts. Try again in " + (e.data.retryAfterSeconds || "a few") + " seconds." : "Sign-in failed."; }
});
$("logout").addEventListener("click", () => signOut(""));
document.querySelectorAll("nav button").forEach(b => b.addEventListener("click", () => {
  document.querySelectorAll("nav button").forEach(x => x.classList.toggle("on", x === b));
  ["stats", "settings", "audit"].forEach(t => { $("tab-" + t).hidden = t !== b.dataset.tab; });
  if (b.dataset.tab === "audit") loadAudit();
}));
$("refresh-stats").addEventListener("click", () => loadStats());

async function loadStats() {
  const box = $("stats"); box.textContent = "Loading...";
  try {
    const s = await api("/admin/api/stats"); box.textContent = "";
    const hc = el("div", null, "card"); hc.appendChild(el("div", "Player happiness")); hc.appendChild(el("div", s.happiness.score === null ? "n/a" : s.happiness.score, "score"));
    hc.appendChild(table(["Component", "Weight", "Score 0-1"], Object.keys(s.happinessWeights).map(k => [k, s.happinessWeights[k], s.happiness.components[k]]))); box.appendChild(hc);
    const a = el("div", null, "card"); a.appendChild(el("h3", "Activity"));
    a.appendChild(table(["Metric", "Value"], [["Players (total)", s.players.total], ["New (7d)", s.players.newLast7Days], ["DAU", s.activity.dau], ["WAU", s.activity.wau], ["MAU", s.activity.mau], ["DAU/MAU", s.activity.stickiness], ["Live sessions", s.activity.liveSessions], ["Active 24h (profile)", s.players.activeLast24hByProfile], ["Sessions (7d)", s.sessions.last7Days], ["Avg session (min)", s.sessions.avgMinutes], ["Median session (min)", s.sessions.medianMinutes]]));
    box.appendChild(a);
    const r = el("div", null, "card"); r.appendChild(el("h3", "Retention & churn"));
    r.appendChild(table(["Metric", "Cohort", "Retained", "Rate"], [["D1", s.retention.d1.cohort, s.retention.d1.retained, pct(s.retention.d1.rate)], ["D7", s.retention.d7.cohort, s.retention.d7.retained, pct(s.retention.d7.rate)], ["Churn (7d)", s.churn.priorActive, s.churn.churned, pct(s.churn.rate)]]));
    box.appendChild(r);
    const l = el("div", null, "card"); l.appendChild(el("h3", "Levels (avg " + (s.levels.average ?? "-") + ", max " + (s.levels.max ?? "-") + ")"));
    l.appendChild(table(["Level", "Players"], s.levels.buckets.map(b => [b.bucket, b.players]))); l.appendChild(el("h3", "Quit points (inactive 7d+, by level)"));
    l.appendChild(table(["Level", "Players"], s.quitPoints.map(b => [b.levelBucket, b.players]))); box.appendChild(l);
    const e = el("div", null, "card"); e.appendChild(el("h3", "Economy (7d)"));
    e.appendChild(table(["Operation", "Gold in", "Gold out", "Count"], s.economy7d.byOperation.map(o => [o.operation, o.goldIn, o.goldOut, o.count])));
    e.appendChild(el("div", "Shop gold spent: " + s.economy7d.shopGoldSpent)); e.appendChild(el("h3", "Purchases (7d)"));
    e.appendChild(table(["Source", "Purchases", "Buyers", "Pearls"], [["Gold shop", s.purchases7d.shop.purchases, s.purchases7d.shop.buyers, "-"]].concat(s.purchases7d.googlePlay.map(p => ["Play: " + p.productId, p.purchases, p.buyers, p.pearls])))); box.appendChild(e);
    const er = el("div", null, "card"); er.appendChild(el("h3", "Errors"));
    er.appendChild(table(["Metric", "Value"], [["Server requests since boot", s.errors.serverRequestsSinceBoot], ["Server 5xx since boot", s.errors.server5xxSinceBoot], ["Anti-cheat flags (7d)", s.errors.antiCheatFlags7d], ["Client crashes", s.errors.clientCrashesNote]])); box.appendChild(er);
    box.appendChild(el("p", "Generated " + new Date(s.generatedAt).toLocaleString()));
  } catch (e) { box.textContent = "Could not load stats: " + e.message; }
}

let settingsCache = null;
async function loadSettings() {
  const form = $("settings-form"); form.textContent = "";
  try {
    const s = await api("/admin/api/settings"); settingsCache = s;
    form.appendChild(el("p", "Active version: v" + s.version));
    const addField = (parent, group, field, rule, value) => {
      const label = el("label", (group ? group + "." : "") + field + " ");
      const input = el("input"); input.name = (group ? group + "." : "") + field;
      if (rule.kind === "boolean") { input.type = "checkbox"; input.checked = !!value; }
      else { input.type = "number"; input.step = "any"; input.min = rule.min; input.max = rule.max; input.value = value; label.appendChild(document.createTextNode(" (" + rule.min + "-" + rule.max + ") ")); }
      label.insertBefore(input, label.childNodes[1] || null); parent.appendChild(label);
    };
    addField(form, null, "maintenanceMode", s.rules.maintenanceMode, s.settings.maintenanceMode);
    Object.keys(s.rules).filter(g => g !== "maintenanceMode").forEach(g => {
      const fs = el("fieldset"); fs.appendChild(el("legend", g + (s.inactive[g] ? " (inactive: " + s.inactive[g] + ")" : "")));
      if (s.inactive[g]) fs.className = "inactive";
      Object.keys(s.rules[g]).forEach(f => addField(fs, g, f, s.rules[g][f], s.settings[g][f])); form.appendChild(fs);
    });
    const note = el("input"); note.name = "__note"; note.placeholder = "Change note (optional)"; note.maxLength = 200; form.appendChild(note);
    form.appendChild(el("button", "Publish settings"));
    const hist = await api("/admin/api/settings/history?limit=30"); const hb = $("history"); hb.textContent = "";
    const rows = [["v0", "defaults", "-", "-"]].concat(hist.versions.map(v => ["v" + v.version, v.note || (v.rolledBackFrom !== null ? "rollback" : ""), v.createdBy || "-", new Date(v.createdAt).toLocaleString()]));
    const t = table(["Version", "Note", "By", "When", ""], []);
    rows.forEach((r, i) => { const tr = el("tr"); r.forEach(c => tr.appendChild(el("td", c))); const td = el("td"); const b = el("button", "Roll back to this"); const ver = i === 0 ? 0 : hist.versions[i - 1].version; b.type = "button"; b.addEventListener("click", () => rollback(ver)); td.appendChild(b); tr.appendChild(td); t.appendChild(tr); });
    hb.appendChild(t);
  } catch (e) { form.textContent = "Could not load settings: " + e.message; }
}
$("settings-form").addEventListener("submit", async (ev) => {
  ev.preventDefault(); const msg = $("settings-msg"); msg.className = "msg";
  const settings = {}; let note;
  ev.target.querySelectorAll("input").forEach(i => {
    if (i.name === "__note") { note = i.value || undefined; return; }
    const v = i.type === "checkbox" ? i.checked : Number(i.value); const parts = i.name.split(".");
    if (parts.length === 1) settings[parts[0]] = v; else { settings[parts[0]] = settings[parts[0]] || {}; settings[parts[0]][parts[1]] = v; }
  });
  try { const r = await api("/admin/api/settings", { method: "PUT", body: { settings, note } }); msg.className = "msg ok"; msg.textContent = "Published v" + r.version; loadSettings(); }
  catch (e) { msg.textContent = (e.data && e.data.details ? e.data.details.join("; ") : e.message); }
});
async function rollback(version) {
  if (!confirm("Roll back live settings to v" + version + "?")) return;
  const msg = $("settings-msg");
  try { const r = await api("/admin/api/settings/rollback", { method: "POST", body: { version } }); msg.className = "msg ok"; msg.textContent = "Rolled back; now v" + r.version; loadSettings(); }
  catch (e) { msg.className = "msg"; msg.textContent = e.message; }
}
async function loadAudit() {
  const box = $("audit"); if (!token) return;
  try { const a = await api("/admin/api/audit?limit=200"); box.textContent = ""; box.appendChild(table(["When", "Admin", "Action", "Details"], a.entries.map(x => [new Date(x.createdAt).toLocaleString(), x.adminUsername || "-", x.action, JSON.stringify(x.details)]))); }
  catch (e) { box.textContent = "Could not load audit log: " + e.message; }
}
init();
`;
