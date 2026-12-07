class_name SurvivalLive
extends Node
## Live-session bridge for the island loop (server/src/survival): the camp is
## built from the server inventory, the raft is paid for on the server, the
## companion's hauls are server-timed, and chapter milestones are recorded
## there (with their one-time rewards). Requests run one at a time, in order.

signal progress_loaded(progress: Dictionary)
signal built(structure_id: String, local: Vector3, yaw: float)
signal delivered
signal hauled(quantity: int)
signal failed(code: String)
## A reward-bearing request succeeded (pass XP / currency changed on the server).
signal rewarded
## Server's answer for a recorded voyage (stars, best, cosmeticGranted).
signal voyage_recorded(result: Dictionary)

## Steps the client reports; camp and raft steps come from their own routes.
const CLIENT_STEPS := ["wreck", "feed", "crystal", "smoke", "talk", "launch", "reef", "privateer",
	"bottle", "rescue_first", "castaways", "gull_rock", "muster"]
## Story-choice milestones: step id -> choice id posted just before the step.
const CHOICE_STEPS := {"crystal": "wreck_crystal", "rescue_first": "rescue_first"}
## Client-timed milestones the server may refuse as too quick (retried).
const TIMED_ERRORS := ["BATTLE_TOO_SHORT", "RESCUE_TOO_SHORT"]

var request_sender: Callable
var steps: Dictionary = {}
var haul_seconds := 20.0
var _queue: Array = []
var _busy := false
var _base_url := ""
var _token := ""
var _haul_timer: Timer
var bonded := false
## Transient failures (no connection, 5xx) are retried in order, with backoff.
const MAX_ATTEMPTS := 5
var retry_base_seconds := 1.0

func configure(base_url: String, token: String) -> void:
	_base_url = base_url
	_token = token
	if not request_sender.is_valid():
		request_sender = _send_http
	_haul_timer = Timer.new()
	_haul_timer.wait_time = haul_seconds + 0.5
	_haul_timer.timeout.connect(haul)
	add_child(_haul_timer)
	refresh()

func refresh() -> void:
	_enqueue(HTTPClient.METHOD_GET, "/survival/progress", null, func(code: int, body: Variant) -> void:
		if code != 200 or not body is Dictionary:
			return
		for s in body.get("steps", []):
			steps[str(s)] = true
		bonded = bool(body.get("companion", {}).get("bonded", false))
		if bonded:
			_haul_timer.start()
		progress_loaded.emit(body))

func complete_step(step_id: String, crystal_choice := "") -> void:
	if not step_id in CLIENT_STEPS or steps.has(step_id):
		return
	steps[step_id] = true
	# The server needs the choice before a choice milestone.
	if CHOICE_STEPS.has(step_id) and not crystal_choice.is_empty():
		_enqueue(HTTPClient.METHOD_POST, "/story/choice", {"choiceId": CHOICE_STEPS[step_id], "value": crystal_choice}, func(_c: int, _b: Variant) -> void: pass)
	_send_step(step_id, 0)

## Seconds between retries of a victory the server timed as too short (its
## battle clock starts when it receives `reef`, which transport retries delay).
var battle_retry_seconds := 5.0

func _send_step(step_id: String, attempt: int) -> void:
	_enqueue(HTTPClient.METHOD_POST, "/survival/chapter/step", {"stepId": step_id}, func(code: int, body: Variant) -> void:
		var error := str(body.get("error", code)) if body is Dictionary else str(code)
		if code == 409 and error in TIMED_ERRORS and attempt < 6 and is_inside_tree():
			get_tree().create_timer(battle_retry_seconds).timeout.connect(func() -> void: _send_step(step_id, attempt + 1))
			return
		if code != 200:
			steps.erase(step_id)
			failed.emit(str(body.get("error", code)) if body is Dictionary else str(code))
			return
		if int(body.get("passXp", 0)) > 0 if body is Dictionary else false:
			rewarded.emit()
		if step_id == "feed":
			bonded = true
			_haul_timer.start())

## Server-issued single-use run id for the voyage being sailed ("" = none).
var voyage_run_id := ""
var _awaiting_run: Array[Dictionary] = []

## Casting off: the server records the start time and hands back a single-use
## run id; the result is refused without it (no replayed or invented runs).
func start_voyage(voyage_id: String) -> void:
	voyage_run_id = ""
	_enqueue(HTTPClient.METHOD_POST, "/survival/voyage/start", {"voyageId": voyage_id}, func(code: int, body: Variant) -> void:
		if code == 200 and body is Dictionary:
			voyage_run_id = str(body.get("runId", ""))
		for pending in _awaiting_run:
			pending["runId"] = voyage_run_id
		_awaiting_run.clear()
		if code != 200:
			failed.emit(str(body.get("error", code)) if body is Dictionary else str(code)))

## Rescue run time for the weekly Gull Rock board (server keeps the best).
func record_voyage(voyage_id: String, seconds: float, stars: int) -> void:
	var payload := {"voyageId": voyage_id, "seconds": snappedf(seconds, 0.1), "stars": stars, "runId": voyage_run_id}
	if voyage_run_id.is_empty():
		# The start is still queued ahead of this; it fills the id in before sending.
		_awaiting_run.append(payload)
	voyage_run_id = ""
	_enqueue(HTTPClient.METHOD_POST, "/survival/voyage", payload, func(code: int, body: Variant) -> void:
		if code != 200:
			failed.emit(str(body.get("error", code)) if body is Dictionary else str(code))
			return
		if body is Dictionary:
			voyage_recorded.emit(body)
			if bool(body.get("cosmeticGranted", false)):
				rewarded.emit())

func build(structure_id: String, local: Vector3, yaw: float) -> void:
	_enqueue(HTTPClient.METHOD_POST, "/survival/camp/build", {"structureId": structure_id, "x": snappedf(local.x, 0.01), "z": snappedf(local.z, 0.01), "yaw": snappedf(wrapf(yaw, -PI, PI), 0.001)}, func(code: int, body: Variant) -> void:
		if code == 200:
			built.emit(structure_id, local, yaw)
			rewarded.emit()
		elif body is Dictionary and body.get("error") == "ALREADY_BUILT":
			# Committed earlier (e.g. the first response was lost): reconcile.
			refresh()
		else:
			failed.emit(str(body.get("error", code)) if body is Dictionary else str(code)))

func deliver_raft() -> void:
	_enqueue(HTTPClient.METHOD_POST, "/survival/raft/deliver", {}, func(code: int, body: Variant) -> void:
		if code == 200:
			steps["deliver"] = true
			delivered.emit()
			rewarded.emit()
		elif body is Dictionary and body.get("error") == "ALREADY_DELIVERED":
			steps["deliver"] = true
			delivered.emit()
		else:
			failed.emit(str(body.get("error", code)) if body is Dictionary else str(code)))

func haul() -> void:
	if not bonded:
		return
	_enqueue(HTTPClient.METHOD_POST, "/survival/companion/haul", {}, func(code: int, body: Variant) -> void:
		if code == 200 and body is Dictionary:
			hauled.emit(int(body.get("quantity", 0)))
		else:
			failed.emit(str(body.get("error", code)) if body is Dictionary else str(code)))

func _enqueue(method: int, path: String, body: Variant, done: Callable) -> void:
	_queue.append([method, path, body, done, 0])
	_pump()

func _pump() -> void:
	if _busy or _queue.is_empty():
		return
	_busy = true
	_run(_queue.pop_front())

## Runs one job. A transient failure retries the same job before anything
## queued behind it, so dependent milestones never go out of order.
func _run(job: Array) -> void:
	request_sender.call(job[0], job[1], job[2], func(code: int, body: Variant) -> void:
		var transient := code == 0 or code >= 500
		job[4] = int(job[4]) + 1
		if transient and int(job[4]) < MAX_ATTEMPTS and is_inside_tree():
			get_tree().create_timer(retry_base_seconds * pow(2.0, float(job[4]) - 1.0)).timeout.connect(func() -> void: _run(job))
			return
		(job[3] as Callable).call(code, body)
		_busy = false
		_pump())

## Renews the access token: (done: Callable(ok: bool, token: String)). Set by the island.
var token_refresher: Callable

func _send_http(method: int, path: String, body: Variant, done: Callable, retried := false) -> void:
	var http := HTTPRequest.new()
	# Finite timeout: a stalled request would otherwise hold the serial queue
	# forever; a timeout reports code 0 and takes the normal retry path.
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
	var payload := "" if method == HTTPClient.METHOD_GET else ("{}" if body == null else JSON.stringify(body))
	var err := http.request(_base_url.trim_suffix("/") + path, headers, method, payload)
	if err != OK:
		http.queue_free()
		done.call(0, {})
