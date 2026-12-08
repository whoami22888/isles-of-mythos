class_name AdminPanel
extends Control
## In-game admin mode: story skip forward / back, free unlocks for the admin's
## own account, the AI Warden queue and live event toggles. Every call goes to
## the admin API with the admin-scoped token; the server re-checks the account
## on each request and audits it. Players never see this panel.

signal story_changed
signal closed

const INK := Color("#f1e4c8")
const GOLD := Color("#ffd166")
const BAD := Color("#ff8f7a")
const PANEL_BG := Color(0.05, 0.06, 0.08, 0.97)
const RESOURCES := ["resource.wood", "resource.stone", "resource.herb"]

## (method, path, body, done(code, body)). Defaults to HTTP; tests stub it.
var request_sender: Callable
var tab := "story"
var story_at := ""
var steps: Array = []
var cases: Array = []
var last_status := ""
var _body: VBoxContainer
var _status: Label
var _tabs: Dictionary = {}

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	if not request_sender.is_valid():
		request_sender = _send_http
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.6)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var frame := PanelContainer.new()
	frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	frame.offset_left = 60
	frame.offset_right = -60
	frame.offset_top = 36
	frame.offset_bottom = -36
	var sb := StyleBoxFlat.new()
	sb.bg_color = PANEL_BG
	sb.border_color = GOLD.darkened(0.3)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(16)
	sb.set_content_margin_all(18)
	frame.add_theme_stylebox_override("panel", sb)
	add_child(frame)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 12)
	frame.add_child(col)
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 10)
	col.add_child(header)
	var title := _label("ADMIN · " + IslesAdmin.username, 22, GOLD)
	title.autowrap_mode = TextServer.AUTOWRAP_OFF
	title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	header.add_child(title)
	for id in ["story", "unlocks", "warden", "live"]:
		var b := _button({"story": "STORY", "unlocks": "UNLOCKS", "warden": "WARDEN", "live": "LIVE OPS"}[id], 18)
		b.custom_minimum_size = Vector2(150, 48)
		b.pressed.connect(func() -> void: show_tab(id))
		header.add_child(b)
		_tabs[id] = b
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(spacer)
	var close := _button("✕", 22)
	close.custom_minimum_size = Vector2(52, 48)
	close.pressed.connect(func() -> void:
		closed.emit()
		queue_free())
	header.add_child(close)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(scroll)
	_body = VBoxContainer.new()
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body.add_theme_constant_override("separation", 10)
	scroll.add_child(_body)
	_status = _label("", 18, INK)
	col.add_child(_status)
	show_tab(tab)

func show_tab(id: String) -> void:
	tab = id
	for k in _tabs:
		(_tabs[k] as Button).modulate = Color.WHITE if k == id else Color(1, 1, 1, 0.55)
	for c in _body.get_children():
		c.queue_free()
	match id:
		"story":
			_body.add_child(_label("Loading your story position…", 18, INK))
			load_story()
		"unlocks":
			_build_unlocks()
		"warden":
			_body.add_child(_label("Loading flagged players…", 18, INK))
			load_cases()
		"live":
			_build_live()

# --- story --------------------------------------------------------------------------

func load_story() -> void:
	_call(HTTPClient.METHOD_GET, "/admin/api/players/" + IslesAdmin.user_id, null, func(code: int, body: Variant) -> void:
		if code != 200 or not (body is Dictionary):
			_set_status("Could not load the story (HTTP %d)." % code, true)
			return
		steps = (body.get("story", {}) as Dictionary).get("steps", [])
		story_at = IslesAdmin.position_of(steps)
		if tab == "story":
			_build_story())

func _build_story() -> void:
	for c in _body.get_children():
		c.queue_free()
	_body.add_child(_label("Done up to: %s" % (story_at if not story_at.is_empty() else "(start of the game)"), 20, GOLD))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	_body.add_child(row)
	var back := _button("◀  BACK ONE STEP", 18)
	back.disabled = story_at.is_empty()
	back.pressed.connect(func() -> void: set_story(IslesAdmin.step_back(story_at)))
	row.add_child(back)
	var fwd := _button("FORWARD ONE STEP  ▶", 18)
	fwd.disabled = story_at == IslesAdmin.STORY[-1]
	fwd.pressed.connect(func() -> void: set_story(IslesAdmin.step_forward(story_at)))
	row.add_child(fwd)
	_body.add_child(_label("Jump to a chapter", 18, INK))
	var chapters := HBoxContainer.new()
	chapters.add_theme_constant_override("separation", 10)
	_body.add_child(chapters)
	for n in IslesAdmin.CHAPTER_STARTS:
		var b := _button("CH %d" % n if n < 5 else "END", 18)
		b.pressed.connect(func() -> void: set_story(str(IslesAdmin.CHAPTER_STARTS[n])))
		chapters.add_child(b)
	_body.add_child(_label("Skipped steps pay no rewards; rewinding clears the choices made after that point.", 15, INK.darkened(0.25)))

## Sets the admin's own story story_at ("" = the very start) and reloads the island.
func set_story(step: String) -> void:
	_call(HTTPClient.METHOD_POST, "/admin/api/players/%s/story" % IslesAdmin.user_id, {"stepId": null if step.is_empty() else step}, func(code: int, _b: Variant) -> void:
		if code != 200:
			_set_status("Story change refused (HTTP %d)." % code, true)
			return
		story_at = step
		_set_status("Story set to %s. Reloading the island…" % (step if not step.is_empty() else "the start"))
		story_changed.emit())

# --- unlocks ------------------------------------------------------------------------

func _build_unlocks() -> void:
	_body.add_child(_label("Everything in the shop is free for admin accounts (server-side). Top up this account:", 18, INK))
	var grants := [
		["+10,000 GOLD", {"gold": 10000}],
		["+1,000 PEARLS", {"pearls": 1000}],
		["+50 OF EACH RESOURCE", {"items": _resources(50)}],
		["MAX ISLES PASS", {"passXp": 2000}],
	]
	for g in grants:
		var b := _button(g[0], 18)
		b.pressed.connect(func() -> void: grant(g[1]))
		_body.add_child(b)
	var all := _button("UNLOCK ALL COSMETICS", 18)
	all.pressed.connect(unlock_all_cosmetics)
	_body.add_child(all)

func _resources(n: int) -> Dictionary:
	var out := {}
	for r in RESOURCES:
		out[r] = n
	return out

func grant(edit: Dictionary) -> void:
	_call(HTTPClient.METHOD_POST, "/admin/api/players/%s/edit" % IslesAdmin.user_id, {"edit": edit, "reason": "admin self-grant (in-game)"}, func(code: int, _b: Variant) -> void:
		_set_status("Granted." if code == 200 else "Grant refused (HTTP %d)." % code, code != 200))

func unlock_all_cosmetics() -> void:
	_call(HTTPClient.METHOD_GET, "/admin/api/economy", null, func(code: int, body: Variant) -> void:
		if code != 200 or not (body is Dictionary):
			_set_status("Could not list cosmetics (HTTP %d)." % code, true)
			return
		var ids: Array = body.get("cosmetics", [])
		for id in ids:
			_call(HTTPClient.METHOD_POST, "/admin/api/players/%s/edit" % IslesAdmin.user_id, {"edit": {"cosmetic": id}, "reason": "admin unlock all (in-game)"}, func(_c: int, _b: Variant) -> void: pass)
		_set_status("Unlocking %d cosmetics…" % ids.size()))

# --- warden -------------------------------------------------------------------------

func load_cases() -> void:
	_call(HTTPClient.METHOD_GET, "/admin/api/warden/cases?limit=30", null, func(code: int, body: Variant) -> void:
		if code != 200 or not (body is Dictionary):
			_set_status("Could not load the Warden queue (HTTP %d)." % code, true)
			return
		cases = body.get("cases", [])
		if tab == "warden":
			_build_cases())

func _build_cases() -> void:
	for c in _body.get_children():
		c.queue_free()
	var scan := _button("RUN WARDEN SCAN", 18)
	scan.pressed.connect(func() -> void:
		_call(HTTPClient.METHOD_POST, "/admin/api/warden/scan", {}, func(code: int, body: Variant) -> void:
			if code == 200 and body is Dictionary:
				_set_status("Scanned %d players · %d new findings · %d flagged." % [int(body.get("players", 0)), int(body.get("findings", 0)), int(body.get("flagged", 0))])
			load_cases()))
	_body.add_child(scan)
	if cases.is_empty():
		_body.add_child(_label("No flagged players.", 18, INK))
		return
	for c in cases:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		var who := _label("%s  ·  %s  ·  score %s\n%s" % [str(c.get("username", c.get("userId"))), str(c.get("status")), str(c.get("score")), str(c.get("reason", ""))], 16, BAD if c.get("status") in ["quarantined", "banned"] else INK)
		who.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		who.custom_minimum_size = Vector2(320, 0)
		row.add_child(who)
		for action in [["CLEAR", "clear", 0], ["QUARANTINE", "quarantine", 0], ["BAN 24H", "ban", 24]]:
			var b := _button(action[0], 15)
			b.pressed.connect(func() -> void: act(str(c.get("userId")), action[1], int(action[2])))
			row.add_child(b)
		_body.add_child(row)

func act(user_id: String, action: String, ban_hours := 0) -> void:
	var body := {"action": action, "reason": "in-game admin review"}
	if ban_hours > 0:
		body["banHours"] = ban_hours
	_call(HTTPClient.METHOD_POST, "/admin/api/warden/cases/%s/action" % user_id, body, func(code: int, _b: Variant) -> void:
		_set_status(("%s done." % action) if code == 200 else "Refused (HTTP %d)." % code, code != 200)
		load_cases())

# --- live ops -----------------------------------------------------------------------

func _build_live() -> void:
	_body.add_child(_label("Live events (published to every game server):", 18, INK))
	for preset in [["DOUBLE PASS XP: ON", {"store": {"passXpMultiplier": 2}}], ["DOUBLE PASS XP: OFF", {"store": {"passXpMultiplier": 1}}],
			["REWARDED ADS: PAUSE", {"store": {"adRewardsEnabled": false}}], ["REWARDED ADS: RESUME", {"store": {"adRewardsEnabled": true}}]]:
		var b := _button(preset[0], 18)
		b.pressed.connect(func() -> void: publish(preset[1], preset[0]))
		_body.add_child(b)
	_body.add_child(_label("Everything else (players, mail, economy, logs, devices) is in the web console at /admin.", 15, INK.darkened(0.25)))

func publish(settings: Dictionary, note: String) -> void:
	_call(HTTPClient.METHOD_PUT, "/admin/api/settings", {"settings": settings, "note": "in-game: " + note}, func(code: int, body: Variant) -> void:
		_set_status(("Published v%s." % str(body.get("version", "?"))) if code == 200 and body is Dictionary else "Publish refused (HTTP %d)." % code, code != 200))

# --- plumbing -----------------------------------------------------------------------

func _call(method: int, path: String, body: Variant, done: Callable) -> void:
	request_sender.call(method, path, body, done)

func _send_http(method: int, path: String, body: Variant, done: Callable) -> void:
	var http := HTTPRequest.new()
	http.timeout = 15.0
	add_child(http)
	http.request_completed.connect(func(_r: int, code: int, _h: PackedStringArray, raw: PackedByteArray) -> void:
		var parsed = JSON.parse_string(raw.get_string_from_utf8()) if raw.size() > 0 else {}
		http.queue_free()
		if code == 401 or code == 403:
			_set_status("Admin session expired. Sign in again from the title screen.", true)
		done.call(code, parsed if parsed != null else {}))
	var headers := PackedStringArray(["Authorization: Bearer " + IslesAdmin.access_token, "Content-Type: application/json"])
	var payload := "" if method == HTTPClient.METHOD_GET else ("{}" if body == null else JSON.stringify(body))
	if http.request(IslesAdmin.base_url + path, headers, method, payload) != OK:
		http.queue_free()
		done.call(0, {})

func _set_status(text: String, bad := false) -> void:
	last_status = text
	if _status:
		_status.text = text
		_status.add_theme_color_override("font_color", BAD if bad else INK)

func _label(text: String, size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l

func _button(text: String, size: int) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, 48)
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	b.add_theme_font_size_override("font_size", size)
	return b
