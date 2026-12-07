class_name IslesRetention
extends Node
## Retention loop client: 7-day login calendar (missing a day never resets),
## daily quests and story choices. Live sessions use the server
## (/login-calendar, /daily-objectives, /story/choice); offline play keeps a
## local save so the loop also works without an account.

## The server's stored story choices (live sessions), after refresh().
## A live choice write was refused for good; the server state is refetched.
signal choice_failed(choice_id: String, value: String)
signal choices_loaded(server_choices: Dictionary)
signal changed
signal notice(text: String)

const SAVE_PATH := "user://isles_retention.cfg"
## Mirrors server/src/retention/retention.ts LOGIN_REWARDS.
const LOGIN_REWARDS := [
	{"gold": 100}, {"boost": "pass_xp"}, {"pearls": 20}, {"gold": 250},
	{"boost": "haul_double"}, {"pearls": 40}, {"cosmetic": "sail.tidewatch", "pearls": 60},
]
## Mirrors server daily objectives (ids and targets).
const QUESTS := [
	{"id": "gather.wood", "text": "Gather wood", "item": "wood", "target": 10, "gold": 50},
	{"id": "gather.stone", "text": "Gather stone", "item": "stone", "target": 6, "gold": 40},
	{"id": "craft.any", "text": "Build or craft", "target": 2, "gold": 60},
]

var store: IslesStore
var live := false
var save_path := SAVE_PATH
var request_sender: Callable
var choice_retry_seconds := 1.0
var days_claimed := 0
var last_claim_day := ""
var calendar_day := 1
var claimed_today := false
var quests: Array = []
var choices: Dictionary = {}
var _quest_day := ""
var _progress: Dictionary = {}
var _claimed_quests: Dictionary = {}
var _base_url := ""
var _token := ""

func _init() -> void:
	if not OS.get_environment("IOM_RETENTION_SAVE").is_empty():
		save_path = OS.get_environment("IOM_RETENTION_SAVE")

func _ready() -> void:
	if not request_sender.is_valid():
		request_sender = _send_http
	if not live:
		load_local()
	_refresh_local_views()

static func today() -> String:
	return Time.get_date_string_from_system(true)

# --- Login calendar --------------------------------------------------------

func can_claim_login() -> bool:
	return not claimed_today

func claim_login() -> void:
	if live:
		request_sender.call(HTTPClient.METHOD_POST, "/login-calendar/claim", null, func(code: int, body: Variant) -> void:
			if code == 200:
				notice.emit("Day %d: %s" % [int(body.get("day", 0)), reward_text(body.get("reward", {}))])
				if store:
					store.refresh()
			refresh())
		return
	if claimed_today:
		return
	var day := (days_claimed % 7) + 1
	days_claimed += 1
	last_claim_day = today()
	var reward: Dictionary = LOGIN_REWARDS[day - 1]
	if store:
		store.grant_local_reward(reward, "login.day%d" % day)
		store.add_pass_xp("login:" + last_claim_day, int(store.catalog.get("pass", {}).get("xp", {}).get("loginDay", 20)))
	notice.emit("Day %d: %s" % [day, reward_text(reward)])
	_save_and_emit()

# --- Daily quests ----------------------------------------------------------

## Offline progress hooks (live progress comes from the server ledgers).
func on_gathered(item: String, amount := 1) -> void:
	_roll_day()
	_progress[item] = int(_progress.get(item, 0)) + amount
	_save_and_emit()

func on_crafted() -> void:
	_roll_day()
	_progress["craft"] = int(_progress.get("craft", 0)) + 1
	_save_and_emit()

func claim_quest(id: String) -> void:
	if live:
		request_sender.call(HTTPClient.METHOD_POST, "/daily-objectives/claim", {"objectiveId": id}, func(code: int, body: Variant) -> void:
			if code == 200:
				notice.emit("+%s gold  ·  +40 pass XP" % str(body.get("rewardGold", "0")))
				if store:
					store.refresh()
			refresh())
		return
	for q in quests:
		if q["objectiveId"] == id and q["complete"] and not q["claimed"]:
			_claimed_quests[id] = true
			if store:
				store.add_pass_xp("daily:%s:%s" % [_quest_day, id], int(store.catalog.get("pass", {}).get("xp", {}).get("dailyObjective", 40)))
				store.grant_local_reward({"pearls": 5}, "daily")
			notice.emit("Quest done: +40 pass XP")
			_save_and_emit()
			return

func claimable_quests() -> int:
	var n := 0
	for q in quests:
		if q["complete"] and not q["claimed"]:
			n += 1
	return n

# --- Story choices ---------------------------------------------------------

## Live choices whose write has not been confirmed yet (in flight or retrying).
var pending_choices := {}

func record_choice(choice_id: String, value: String) -> void:
	choices[choice_id] = value
	if live:
		pending_choices[choice_id] = value
		_post_choice(choice_id, value, 0)
	_save_and_emit()

## Live choice write with retry: transient failures (no connection, 5xx) back
## off and retry; a definitive refusal drops the local choice so the server's
## state (fetched again) stays the truth.
func _post_choice(choice_id: String, value: String, attempt: int) -> void:
	request_sender.call(HTTPClient.METHOD_POST, "/story/choice", {"choiceId": choice_id, "value": value}, func(code: int, _b: Variant) -> void:
		if code == 200:
			pending_choices.erase(choice_id)
			return
		if (code == 0 or code >= 500) and attempt < 4 and is_inside_tree():
			get_tree().create_timer(choice_retry_seconds * pow(2.0, attempt)).timeout.connect(func() -> void: _post_choice(choice_id, value, attempt + 1))
			return
		pending_choices.erase(choice_id)
		choice_failed.emit(choice_id, value)
		refresh())

# --- Live ------------------------------------------------------------------

func configure_live(base_url: String, token: String) -> void:
	live = true
	_base_url = base_url
	_token = token
	refresh()
	IslesNotifications.register_with_server(self)

func refresh() -> void:
	if not live:
		_refresh_local_views()
		changed.emit()
		return
	request_sender.call(HTTPClient.METHOD_GET, "/login-calendar", null, func(code: int, body: Variant) -> void:
		if code == 200 and body is Dictionary:
			calendar_day = int(body.get("day", 1))
			claimed_today = bool(body.get("claimedToday", false))
			days_claimed = int(body.get("daysClaimed", days_claimed))
			changed.emit())
	request_sender.call(HTTPClient.METHOD_GET, "/daily-objectives", null, func(code: int, body: Variant) -> void:
		if code == 200 and body is Dictionary:
			quests.clear()
			for o in body.get("objectives", []):
				var def := _quest_def(str(o.get("objectiveId", "")))
				quests.append({"objectiveId": o["objectiveId"], "text": def.get("text", o["objectiveId"]), "target": int(o.get("target", 1)), "progress": int(o.get("progress", 0)), "complete": bool(o.get("complete", false)), "claimed": bool(o.get("claimed", false)), "reward": "+%s gold" % str(o.get("rewardGold", "0"))})
			changed.emit())
	request_sender.call(HTTPClient.METHOD_GET, "/story/choices", null, func(code: int, body: Variant) -> void:
		if code == 200 and body is Dictionary:
			var server: Dictionary = body.get("choices", {}) if body.get("choices", {}) is Dictionary else {}
			for k in server:
				choices[k] = server[k]
			# A refresh racing a pending write must not clear that choice.
			var view := server.duplicate()
			for k in pending_choices:
				if not view.has(k):
					view[k] = pending_choices[k]
			choices_loaded.emit(view)
			changed.emit())

func send_json(method: int, path: String, body: Variant) -> void:
	request_sender.call(method, path, body, func(_c: int, _b: Variant) -> void: pass)

# --- Local ----------------------------------------------------------------

func _quest_def(id: String) -> Dictionary:
	for q in QUESTS:
		if q["id"] == id:
			return q
	return {}

func _roll_day() -> void:
	if _quest_day != today():
		_quest_day = today()
		_progress.clear()
		_claimed_quests.clear()

func _refresh_local_views() -> void:
	if live:
		return
	_roll_day()
	claimed_today = last_claim_day == today()
	calendar_day = ((days_claimed - 1) % 7) + 1 if claimed_today else (days_claimed % 7) + 1
	quests.clear()
	for q in QUESTS:
		var key: String = q.get("item", "craft")
		var progress := mini(int(_progress.get(key, 0)), int(q["target"]))
		quests.append({"objectiveId": q["id"], "text": q["text"], "target": q["target"], "progress": progress, "complete": progress >= int(q["target"]), "claimed": _claimed_quests.has(q["id"]), "reward": "+40 pass XP  ·  +5 pearls"})

func load_local() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(save_path) != OK:
		return
	days_claimed = int(cfg.get_value("calendar", "days", 0))
	last_claim_day = str(cfg.get_value("calendar", "last", ""))
	_quest_day = str(cfg.get_value("quests", "day", ""))
	_progress = cfg.get_value("quests", "progress", {})
	_claimed_quests = cfg.get_value("quests", "claimed", {})
	choices = cfg.get_value("story", "choices", {})

func save_local() -> void:
	if live:
		return
	var cfg := ConfigFile.new()
	cfg.set_value("calendar", "days", days_claimed)
	cfg.set_value("calendar", "last", last_claim_day)
	cfg.set_value("quests", "day", _quest_day)
	cfg.set_value("quests", "progress", _progress)
	cfg.set_value("quests", "claimed", _claimed_quests)
	cfg.set_value("story", "choices", choices)
	cfg.save(save_path)

func _save_and_emit() -> void:
	save_local()
	_refresh_local_views()
	changed.emit()

func reward_text(reward: Variant) -> String:
	if not reward is Dictionary:
		return ""
	var parts: Array = []
	if reward.has("gold"):
		parts.append("+%d gold" % int(reward["gold"]))
	if reward.has("pearls"):
		parts.append("+%d pearls" % int(reward["pearls"]))
	if reward.has("boost"):
		parts.append("Boost: " + str(store._boost_name(str(reward["boost"])) if store else reward["boost"]))
	if reward.has("cosmetic"):
		parts.append(str(store.cosmetic(str(reward["cosmetic"])).get("name", reward["cosmetic"]) if store else reward["cosmetic"]))
	return "  ·  ".join(parts)

## Renews the access token: (done: Callable(ok: bool, token: String)). Set by the island.
var token_refresher: Callable

func _send_http(method: int, path: String, body: Variant, done: Callable, retried := false) -> void:
	var http := HTTPRequest.new()
	# A stalled server must not hold the request forever (it then reports code 0).
	http.timeout = 15.0
	add_child(http)
	http.request_completed.connect(func(_r: int, code: int, _h: PackedStringArray, raw: PackedByteArray) -> void:
		var parsed = JSON.parse_string(raw.get_string_from_utf8()) if raw.size() > 0 else {}
		http.queue_free()
		if code == 401 and not retried and token_refresher.is_valid():
			token_refresher.call(func(ok: bool, token: String) -> void:
				if ok:
					_token = token
					_send_http(method, path, body, done, true)
				else:
					done.call(code, parsed if parsed != null else {}))
			return
		done.call(code, parsed if parsed != null else {}))
	var headers := PackedStringArray(["Authorization: Bearer " + _token, "Content-Type: application/json"])
	# Fastify rejects an empty JSON body (FST_ERR_CTP_EMPTY_JSON_BODY): body-less POSTs send {}.
	var payload := "" if method == HTTPClient.METHOD_GET else ("{}" if body == null else JSON.stringify(body))
	http.request(_base_url.trim_suffix("/") + path, headers, method, payload)
