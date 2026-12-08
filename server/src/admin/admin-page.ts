// Server-served admin console (t275u). Static assets only: no secrets, no inline
// script (strict CSP), all data rendered with textContent. The token lives in memory
// only; with "Remember this device" a rotating device token (never the password)
// is kept in localStorage and exchanged for a fresh session on the next visit.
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
<label><input name="rememberDevice" type="checkbox"> Remember this device (30 days)</label>
<button>Sign in</button></form><p id="login-msg" class="msg"></p></section>
<div id="console" hidden>
<nav><button data-tab="stats" class="on">Players &amp; happiness</button><button data-tab="warden">AI Warden</button><button data-tab="players">Player lookup</button><button data-tab="mail">Mail &amp; grants</button><button data-tab="economy">Economy</button><button data-tab="settings">Live config, store &amp; AI</button><button data-tab="devices">Devices</button><button data-tab="audit">Logs</button></nav>
<section id="tab-stats"><button id="refresh-stats">Refresh</button><div id="stats"></div></section>
<section id="tab-settings" hidden><form id="settings-form"></form><p id="settings-msg" class="msg"></p><h3>History</h3><div id="history"></div></section>
<section id="tab-warden" hidden><button id="warden-scan">Run Warden scan now</button> <select id="warden-filter"><option value="">Flagged</option><option>watch</option><option>shadow_limited</option><option>quarantined</option><option>banned</option></select><p id="warden-msg" class="msg"></p><div id="warden"></div><div id="warden-case"></div><h3>Warden log</h3><div id="warden-log"></div></section>
<section id="tab-players" hidden><form id="player-search"><input name="q" placeholder="Username, email or player id" required> <button>Find</button></form><div id="player-results"></div><div id="player"></div><p id="player-msg" class="msg"></p></section>
<section id="tab-mail" hidden><form id="mail-form"><label>To player id (empty = everyone) <input name="to" pattern="[0-9a-fA-F-]{36}"></label>
<label>Subject <input name="subject" maxlength="80" required></label><label>Message <input name="body" maxlength="1000" required size="60"></label>
<label>Gold <input name="gold" type="number" min="0" value="0"></label><label>Pearls <input name="pearls" type="number" min="0" value="0"></label>
<label>Item id <input name="item" placeholder="resource.wood"></label><label>Item qty <input name="qty" type="number" min="0" value="0"></label>
<label>Cosmetic id <input name="cosmetic" placeholder="sail.gullrock_gold"></label><label>Expires in days <input name="expiresDays" type="number" min="1" max="365"></label>
<button>Send</button></form><p id="mail-msg" class="msg"></p></section>
<section id="tab-economy" hidden><button id="refresh-economy">Refresh</button><div id="economy"></div></section>
<section id="tab-devices" hidden><div id="devices"></div></section>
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
const DEVICE_KEY = "iom_admin_device";
function signedIn(r) {
  token = r.accessToken;
  if (r.deviceToken) localStorage.setItem(DEVICE_KEY, r.deviceToken);
  $("who").textContent = "Signed in as " + r.user.username; $("login").hidden = true; $("setup").hidden = true; $("console").hidden = false; $("logout").hidden = false; loadStats(); loadSettings(); loadAudit();
}
$("login-form").addEventListener("submit", async (ev) => {
  ev.preventDefault(); $("login-msg").textContent = "";
  const body = formData(ev.target); body.rememberDevice = body.rememberDevice === "on"; if (body.rememberDevice) body.deviceLabel = "Browser " + navigator.platform;
  try { const r = await api("/auth/admin/login", { method: "POST", body }); ev.target.reset(); signedIn(r); }
  catch (e) { $("login-msg").textContent = e.status === 429 ? "Locked after too many failed attempts. Try again in " + (e.data.retryAfterSeconds || "a few") + " seconds." : "Sign-in failed."; }
});
async function deviceLogin() {
  const saved = localStorage.getItem(DEVICE_KEY); if (!saved) return;
  try { signedIn(await api("/auth/admin/device-login", { method: "POST", body: { deviceToken: saved } })); }
  catch (e) { localStorage.removeItem(DEVICE_KEY); }
}
$("logout").addEventListener("click", () => { localStorage.removeItem(DEVICE_KEY); signOut(""); });
document.querySelectorAll("nav button").forEach(b => b.addEventListener("click", () => {
  document.querySelectorAll("nav button").forEach(x => x.classList.toggle("on", x === b));
  ["stats", "warden", "players", "mail", "economy", "settings", "devices", "audit"].forEach(t => { $("tab-" + t).hidden = t !== b.dataset.tab; });
  if (b.dataset.tab === "audit") loadAudit();
  if (b.dataset.tab === "warden") loadWarden();
  if (b.dataset.tab === "economy") loadEconomy();
  if (b.dataset.tab === "devices") loadDevices();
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
function button(label, fn) { const b = el("button", label); b.type = "button"; b.addEventListener("click", fn); return b; }
function ask(text) { const v = prompt(text); return v && v.trim().length >= 3 ? v.trim() : null; }

// ---- AI Warden ----
async function loadWarden() {
  const box = $("warden"); const status = $("warden-filter").value;
  try {
    const c = await api("/admin/api/warden/cases" + (status ? "?status=" + status : "")); box.textContent = "";
    const t = table(["Player", "Score", "Status", "Reason", "Ban until", ""], []);
    c.cases.forEach(x => { const tr = el("tr"); [x.username || x.userId, x.score, x.status, x.reason, x.banUntil].forEach(v => tr.appendChild(el("td", v === null ? "-" : v)));
      const td = el("td"); td.appendChild(button("Open", () => openCase(x.userId))); tr.appendChild(td); t.appendChild(tr); });
    box.appendChild(c.cases.length ? t : el("p", "No players in this state."));
    const log = await api("/admin/api/warden/actions?limit=100"); const lb = $("warden-log"); lb.textContent = "";
    lb.appendChild(table(["When", "Player", "By", "Action", "Reason"], log.actions.map(a => [new Date(a.created_at).toLocaleString(), a.username || a.user_id, a.actor, a.action, a.reason])));
  } catch (e) { box.textContent = "Could not load Warden cases: " + e.message; }
}
async function openCase(userId) {
  const box = $("warden-case"); box.textContent = "Loading...";
  try {
    const d = await api("/admin/api/warden/cases/" + userId); box.textContent = "";
    box.appendChild(el("h3", "Case: " + ((d.player && d.player.username) || userId) + " (score " + (d.player ? d.player.score : 0) + ", " + (d.player ? d.player.status : "clear") + ")"));
    const act = (action, extra) => async () => { const reason = ask("Reason for " + action + " (3+ chars)"); if (!reason) return;
      try { await api("/admin/api/warden/cases/" + userId + "/action", { method: "POST", body: Object.assign({ action, reason }, extra || {}) }); $("warden-msg").className = "msg ok"; $("warden-msg").textContent = action + " done"; openCase(userId); loadWarden(); }
      catch (e) { $("warden-msg").className = "msg"; $("warden-msg").textContent = e.message; } };
    box.appendChild(button("Warn", act("warn"))); box.appendChild(button("Shadow-limit", act("shadow"))); box.appendChild(button("Quarantine", act("quarantine")));
    box.appendChild(button("Ban 24h", act("ban", { banHours: 24 }))); box.appendChild(button("Ban 30 days", act("ban", { banHours: 720 }))); box.appendChild(button("Ban permanently", act("ban"))); box.appendChild(button("Clear", act("clear")));
    box.appendChild(el("h4", "Evidence"));
    box.appendChild(table(["When", "Rule", "Severity", "Weight", "Evidence"], d.signals.map(s => [new Date(s.created_at).toLocaleString(), s.rule, s.severity, s.weight, JSON.stringify(s.evidence)])));
    box.appendChild(el("h4", "Snapshots (roll back wallet + inventory)"));
    const st = table(["When", "Gold", "Pearls", "Items", ""], []);
    d.snapshots.forEach(s => { const tr = el("tr"); [new Date(s.taken_at).toLocaleString(), s.gold, s.pearls, s.items].forEach(v => tr.appendChild(el("td", v))); const td = el("td");
      td.appendChild(button("Roll back to this", async () => { const reason = ask("Rollback reason"); if (!reason || !confirm("Restore gold, pearls and inventory to this snapshot?")) return;
        try { await api("/admin/api/warden/cases/" + userId + "/rollback", { method: "POST", body: { snapshotId: Number(s.id), reason } }); openCase(userId); } catch (e) { $("warden-msg").textContent = e.message; } }));
      tr.appendChild(td); st.appendChild(tr); });
    box.appendChild(st);
    box.appendChild(el("h4", "Client attestations"));
    box.appendChild(table(["When", "Build", "Package", "Platform", "Verdict", "Debugger"], d.attestations.map(a => [new Date(a.created_at).toLocaleString(), a.build_id, a.package_name, a.platform, a.verdict, a.debugger])));
    box.appendChild(el("h4", "Actions"));
    box.appendChild(table(["When", "By", "Action", "Reason"], d.actions.map(a => [new Date(a.created_at).toLocaleString(), a.actor, a.action, a.reason])));
  } catch (e) { box.textContent = "Could not load case: " + e.message; }
}
$("warden-filter").addEventListener("change", () => loadWarden());
$("warden-scan").addEventListener("click", async () => { try { const r = await api("/admin/api/warden/scan", { method: "POST", body: {} }); $("warden-msg").className = "msg ok"; $("warden-msg").textContent = "Scanned " + r.players + " players, " + r.findings + " new findings, " + r.flagged + " flagged."; loadWarden(); } catch (e) { $("warden-msg").textContent = e.message; } });

// ---- Player lookup / edit / story skip ----
$("player-search").addEventListener("submit", async (ev) => {
  ev.preventDefault(); const box = $("player-results");
  try { const r = await api("/admin/api/players?q=" + encodeURIComponent(formData(ev.target).q)); box.textContent = "";
    const t = table(["Username", "Email", "Level", "Gold", "Pearls", "Warden", ""], []);
    r.players.forEach(p => { const tr = el("tr"); [p.username, p.email, p.level, p.gold, p.pearls, p.wardenStatus].forEach(v => tr.appendChild(el("td", v))); const td = el("td"); td.appendChild(button("Open", () => openPlayer(p.id))); tr.appendChild(td); t.appendChild(tr); });
    box.appendChild(t); }
  catch (e) { box.textContent = e.message; }
});
async function openPlayer(id) {
  const box = $("player"); box.textContent = "Loading..."; const msg = $("player-msg");
  try {
    const p = await api("/admin/api/players/" + id); box.textContent = "";
    box.appendChild(el("h3", p.user.username + " (" + p.user.id + ")"));
    const pr = p.profile || {};
    box.appendChild(table(["Gold", "Pearls", "XP", "Level", "Pass XP", "Premium"], [[pr.gold, pr.pearls, pr.xp, pr.level, p.pass.xp, p.pass.premium]]));
    box.appendChild(el("p", "Inventory: " + JSON.stringify(pr.inventory || {})));
    box.appendChild(el("p", "Cosmetics: " + (p.cosmetics.join(", ") || "none")));
    box.appendChild(el("p", "Story: " + p.story.steps.length + " steps done; next " + (p.story.next || "(all done)") + "; choices " + JSON.stringify(p.story.choices)));
    const form = el("form"); ["gold", "pearls", "xp", "passXp", "level"].forEach(k => { const l = el("label", k + " " + (k === "level" ? "(set)" : "(+/-)") + " "); const i = el("input"); i.name = k; i.type = "number"; l.appendChild(i); form.appendChild(l); });
    [["item", "Item id"], ["qty", "Item qty (+/-)"], ["cosmetic", "Grant cosmetic"], ["reason", "Reason (required)"]].forEach(([n, label]) => { const l = el("label", label + " "); const i = el("input"); i.name = n; l.appendChild(i); form.appendChild(l); });
    form.appendChild(el("button", "Apply edit"));
    form.addEventListener("submit", async (ev) => { ev.preventDefault(); const f = formData(form); const edit = {};
      ["gold", "pearls", "xp", "passXp", "level"].forEach(k => { if (f[k] !== "") edit[k] = Number(f[k]); });
      if (f.item && f.qty) edit.items = { [f.item]: Number(f.qty) }; if (f.cosmetic) edit.cosmetic = f.cosmetic;
      try { await api("/admin/api/players/" + id + "/edit", { method: "POST", body: { edit, reason: f.reason } }); msg.className = "msg ok"; msg.textContent = "Saved."; openPlayer(id); }
      catch (e) { msg.className = "msg"; msg.textContent = e.message; } });
    box.appendChild(form);
    const sel = el("select"); const none = el("option", "(start of the game)"); none.value = ""; sel.appendChild(none);
    p.story.order.forEach(s => { const o = el("option", s); o.value = s; if (p.story.steps.includes(s) && !p.story.order.slice(p.story.order.indexOf(s) + 1).some(x => p.story.steps.includes(x))) o.selected = true; sel.appendChild(o); });
    box.appendChild(el("h4", "Skip story forward / back (done up to and including)")); box.appendChild(sel);
    box.appendChild(button("Set story position", async () => { try { await api("/admin/api/players/" + id + "/story", { method: "POST", body: { stepId: sel.value || null } }); openPlayer(id); } catch (e) { msg.textContent = e.message; } }));
    box.appendChild(button("Open Warden case", () => { document.querySelector('nav button[data-tab="warden"]').click(); openCase(id); }));
    box.appendChild(el("h4", "Recent economy"));
    box.appendChild(table(["When", "Operation", "Gold before", "Gold after"], p.ledger.map(l => [new Date(l.created_at).toLocaleString(), l.operation, l.gold_before, l.gold_after])));
  } catch (e) { box.textContent = "Could not load player: " + e.message; }
}

// ---- Mail & grants ----
$("mail-form").addEventListener("submit", async (ev) => {
  ev.preventDefault(); const f = formData(ev.target); const msg = $("mail-msg"); const attachments = {};
  const whole = (v) => (/^[0-9]{1,12}$/.test(String(v || "")) ? Number.parseInt(v, 10) : 0);
  if (whole(f.gold) > 0) attachments.gold = whole(f.gold); if (whole(f.pearls) > 0) attachments.pearls = whole(f.pearls);
  if (f.item && Number(f.qty) > 0) attachments.items = { [f.item]: Number(f.qty) }; if (f.cosmetic) attachments.cosmetic = f.cosmetic;
  const body = { subject: f.subject, body: f.body, attachments }; if (f.to) body.to = f.to; if (f.expiresDays) body.expiresDays = Number(f.expiresDays);
  if (!f.to && !confirm("Send to EVERY player?")) return;
  try { const r = await api("/admin/api/mail", { method: "POST", body }); msg.className = "msg ok"; msg.textContent = "Sent mail #" + r.mailId; ev.target.reset(); }
  catch (e) { msg.className = "msg"; msg.textContent = e.message; }
});

// ---- Economy ----
async function loadEconomy() {
  const box = $("economy"); box.textContent = "Loading...";
  try { const e = await api("/admin/api/economy"); box.textContent = "";
    box.appendChild(table(["Players", "Gold in circulation", "Pearls in circulation", "Mail claims (7d)"], [[e.totals.players, e.totals.gold, e.totals.pearls, e.mailClaims7d]]));
    box.appendChild(el("h4", "Top holders")); box.appendChild(table(["Player", "Gold", "Pearls"], e.topHolders.map(h => [h.username, h.gold, h.pearls])));
    box.appendChild(el("h4", "Operations (24h)")); box.appendChild(table(["Operation", "Count", "Gold delta"], e.operations24h.map(o => [o.operation, o.n, o.gold_delta])));
    box.appendChild(el("h4", "Google Play (7d)")); box.appendChild(table(["Product", "Purchases", "Pearls"], e.purchases7d.map(p => [p.product_id, p.n, p.pearls])));
    box.appendChild(el("h4", "Rewarded ads (7d)")); box.appendChild(table(["Placement", "Grants"], e.adRewards7d.map(a => [a.placement, a.n]))); }
  catch (e) { box.textContent = "Could not load economy: " + e.message; }
}
$("refresh-economy").addEventListener("click", () => loadEconomy());

// ---- Devices ----
async function loadDevices() {
  const box = $("devices");
  try { const d = await api("/admin/api/devices"); box.textContent = "";
    const t = table(["Device", "Created", "Last used", "Expires", "Revoked", ""], []);
    d.devices.forEach(x => { const tr = el("tr"); [x.label, new Date(x.createdAt).toLocaleString(), x.lastUsedAt ? new Date(x.lastUsedAt).toLocaleString() : "-", new Date(x.expiresAt).toLocaleString(), x.revoked].forEach(v => tr.appendChild(el("td", v)));
      const td = el("td"); if (!x.revoked) td.appendChild(button("Revoke", async () => { await api("/admin/api/devices/" + x.id + "/revoke", { method: "POST", body: {} }); loadDevices(); })); tr.appendChild(td); t.appendChild(tr); });
    box.appendChild(t); }
  catch (e) { box.textContent = e.message; }
}
init();
deviceLogin();
`;
