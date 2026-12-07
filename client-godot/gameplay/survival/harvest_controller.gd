class_name HarvestController
extends Node
## Palmon-style harvesting: walk up to a tree/rock and work it, either by
## holding the action button or, with Auto-Work on, just by standing next to
## it and facing it. Each swing plays the tool viewmodel (first person) or the
## body work clip (third person), hits the node (wobble, chips, sound, camera
## kick), and on depletion the drops burst out and fly into the HUD counter.
##
## Authority: with no server session this is a local sandbox. With a live
## session (`server_gather` set) the depletion sends the existing
## gather_resource intent for the node's server id and the counters are only
## changed by the server's player_state inventory (`apply_server_inventory`).

const Tools := preload("res://gameplay/survival/survival_tools.gd")
const DROP_MODELS := {
	"wood": "res://assets/rebuild/kenney_survival/resource-wood.glb",
	"stone": "res://assets/rebuild/kenney_survival/resource-stone.glb",
	"iron": "res://assets/rebuild/kenney_survival/resource-stone-large.glb",
	"fibre": "res://assets/rebuild/kenney_survival/resource-planks.glb",
}
const REACH := 2.7
const AUTO_REACH := 2.2
const FACING_DOT := 0.35

var player: SurvivalPlayer
var hud: SurvivalHud
var owned_tools: Array = ["hands", "driftwood_hatchet", "stone_pick"]
var held := false
var auto_work := true
## func(server_id: String) -> String request id; empty Callable = offline.
var server_gather: Callable
var target: HarvestNode
var _swing_clock := 0.0
var _impact_done := false
var _swinging := false
var _viewmodel: Node3D
var _viewmodel_tool := ""
var _viewmodel_rest := Transform3D()
var _swing_whoosh: AudioStreamPlayer
var _drop_scenes: Dictionary = {}
signal node_depleted(node: HarvestNode)

var _pending_server := false
## True while the player is actively working a node (held or auto in range).
var engaged := false
## Optional story/companion interaction that takes over the action button.
var companion: TidePuck
## Other story interactables (e.g. SilasCamp), duck-typed: can_interact(),
## interaction_label(), prompt_name(), interact().
var interactables: Array[Node] = []
var _held_before := false

func _ready() -> void:
	_swing_whoosh = AudioStreamPlayer.new()
	_swing_whoosh.stream = load("res://assets/opening/audio/swing.ogg")
	_swing_whoosh.volume_db = -12.0
	add_child(_swing_whoosh)

func nodes() -> Array[HarvestNode]:
	var out: Array[HarvestNode] = []
	for node in get_tree().get_nodes_in_group("harvest_node"):
		if node is HarvestNode and (node as HarvestNode).alive:
			out.append(node)
	return out

func _pick_target() -> HarvestNode:
	var best: HarvestNode = null
	var best_score := -INF
	var feet := player.global_position
	var look := player.flat_forward()
	for node in nodes():
		var offset := node.global_position - feet
		offset.y = 0.0
		var distance := offset.length() - node.collision_radius
		if distance > REACH:
			continue
		var facing := look.dot(offset.normalized()) if offset.length() > 0.01 else 1.0
		if facing < FACING_DOT and distance > 0.6:
			continue
		var score := facing * 2.0 - distance
		if score > best_score:
			best_score = score
			best = node
	return best

func current_tool() -> String:
	if target == null:
		return "hands"
	return Tools.best_tool(owned_tools, target.family)

func can_work(node: HarvestNode) -> bool:
	if node == null:
		return false
	return int(Tools.tool(Tools.best_tool(owned_tools, node.family))["tier"]) >= node.tier_required

func _process(delta: float) -> void:
	if player == null or hud == null:
		return
	var story: Node = null
	if not _swinging:
		if companion != null and companion.can_interact():
			story = companion
		else:
			for candidate in interactables:
				if is_instance_valid(candidate) and candidate.can_interact():
					story = candidate
					break
	if story != null:
		target = null
		engaged = false
		hud.action_label = story.interaction_label()
		hud.action_enabled = true
		hud.action_progress = 0.0
		hud.prompt = "Tide-Puck" if story == companion else story.prompt_name()
		_sync_viewmodel("hands")
		player.set_working(false)
		if held and not _held_before:
			story.interact()
		_held_before = held
		return
	_held_before = held
	if not _swinging:
		target = _pick_target()
	var tool_id := current_tool()
	var tool: Dictionary = Tools.tool(tool_id)
	_sync_viewmodel(tool_id)
	var workable := can_work(target)
	_update_hud(tool, workable)
	var in_auto_range := false
	if target != null:
		var flat := target.global_position - player.global_position
		flat.y = 0.0
		in_auto_range = flat.length() - target.collision_radius <= AUTO_REACH and player.move_input.length() < 0.1
	var wants := workable and (held or (auto_work and in_auto_range))
	engaged = wants or _swinging
	if _swinging:
		_advance_swing(delta, tool_id)
	elif wants:
		_start_swing(tool_id)
	player.set_working(_swinging)

func _update_hud(tool: Dictionary, workable: bool) -> void:
	if target == null:
		hud.action_enabled = false
		hud.action_label = "USE"
		hud.action_progress = 0.0
		hud.prompt = ""
		return
	var verb := "CHOP" if target.family in ["tree", "palm"] else ("MINE" if target.family in ["rock", "ore"] else "PICK")
	hud.action_label = verb
	hud.action_enabled = workable
	hud.action_progress = 1.0 - target.health_ratio()
	if workable:
		hud.prompt = "%s  ·  %s" % [target.display_name, tool["label"]]
	else:
		hud.prompt = "%s needs a tier %d tool" % [target.display_name, target.tier_required]

func _start_swing(tool_id: String) -> void:
	_swinging = true
	_swing_clock = 0.0
	_impact_done = false
	_swing_whoosh.pitch_scale = randf_range(0.95, 1.12)
	_swing_whoosh.play()
	if not player.first_person:
		player.play_work_swing()
	if _viewmodel:
		var tween := create_tween()
		var cycle := Tools.swing_seconds(tool_id)
		var raised := _viewmodel_rest
		raised.basis = Basis(Vector3.RIGHT, 0.9) * Basis(Vector3.FORWARD, -0.25) * raised.basis
		raised.origin += Vector3(0.05, 0.12, 0.08)
		var struck := _viewmodel_rest
		struck.basis = Basis(Vector3.RIGHT, -0.85) * struck.basis
		struck.origin += Vector3(-0.12, -0.08, -0.18)
		tween.tween_property(_viewmodel, "transform", raised, cycle * 0.4).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
		tween.tween_property(_viewmodel, "transform", struck, cycle * 0.12).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		tween.tween_property(_viewmodel, "transform", _viewmodel_rest, cycle * 0.48).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)

func _advance_swing(delta: float, tool_id: String) -> void:
	_swing_clock += delta
	var cycle := Tools.swing_seconds(tool_id)
	if not _impact_done and _swing_clock >= cycle * 0.52:
		_impact_done = true
		_impact(tool_id)
	if _swing_clock >= cycle:
		_swinging = false

func _impact(tool_id: String) -> void:
	if target == null or not target.alive:
		return
	var tool: Dictionary = Tools.tool(tool_id)
	player.kick(0.5)
	var node := target
	if node.hit(float(tool["power"]), player.global_position):
		# V3 tactile hit-stop on the heavy, final blow.
		IslesArtDirection.hit_stop(get_tree())
		_on_depleted(node, float(tool["yield"]))

## A helper (Tide-Puck) landed the final blow on the player's node.
func finish_node(node: HarvestNode) -> void:
	IslesArtDirection.hit_stop(get_tree())
	_on_depleted(node, float(Tools.tool(Tools.best_tool(owned_tools, node.family))["yield"]))

func _on_depleted(node: HarvestNode, tool_yield: float) -> void:
	node_depleted.emit(node)
	var amount := node.yield_amount(tool_yield)
	if server_gather.is_valid() and not node.server_id.is_empty():
		# Server decides what was earned; we only show the burst.
		var request_id: String = server_gather.call(node.server_id)
		if request_id.is_empty():
			hud.toast("Server busy - try again")
		_spawn_drops(node, mini(amount, 4), false)
		return
	_spawn_drops(node, amount, true)
	hud.toast("+%d %s" % [amount, node.item_id.capitalize()])

func _drop_scene(item: String) -> PackedScene:
	if not _drop_scenes.has(item):
		_drop_scenes[item] = load(DROP_MODELS.get(item, DROP_MODELS["wood"]))
	return _drop_scenes[item]

## Drops burst out of the node, hang for a beat, then fly to the HUD chip.
func _spawn_drops(node: HarvestNode, amount: int, credit: bool) -> void:
	var world := node.get_parent()
	var origin := node.global_position + Vector3(0, 0.8, 0)
	for i in amount:
		var drop: Node3D = _drop_scene(node.item_id).instantiate()
		drop.scale = Vector3.ONE * 0.55
		world.add_child(drop)
		IslesArtDirection.apply(drop, -IslesArtDirection.sun_rays())
		drop.global_position = origin
		var angle := TAU * float(i) / float(maxi(amount, 1)) + randf() * 0.6
		var land := origin + Vector3(cos(angle), 0.0, sin(angle)) * randf_range(0.6, 1.3)
		land.y = node.global_position.y + 0.2
		var peak := (origin + land) * 0.5 + Vector3(0, 1.0, 0)
		var tween := drop.create_tween()
		tween.tween_property(drop, "global_position", peak, 0.18).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tween.parallel().tween_property(drop, "rotation", Vector3(randf() * 3.0, randf() * 6.0, randf() * 3.0), 0.5)
		tween.tween_property(drop, "global_position", land, 0.22).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		tween.tween_interval(0.25 + 0.06 * i)
		tween.tween_method(func(t: float) -> void: _fly_step(drop, land, node.item_id, t), 0.0, 1.0, 0.45).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		tween.tween_callback(func() -> void:
			if credit:
				hud.set_count(node.item_id, hud.count(node.item_id) + 1, true)
			drop.queue_free())

func _fly_step(drop: Node3D, start: Vector3, item: String, t: float) -> void:
	if player == null or player.camera == null or not is_instance_valid(drop):
		return
	var screen := hud.slot_center(item)
	var goal := player.camera.project_position(screen, 0.9)
	drop.global_position = start.lerp(goal, t)
	drop.scale = Vector3.ONE * lerpf(0.55, 0.1, t)

## Tide-Puck brought wood back (offline sandbox only; live sessions never
## call this because companion autonomous work is disabled there).
func credit_companion_haul(from_position: Vector3, item: String, amount: int) -> void:
	if server_gather.is_valid():
		return
	var world := get_parent()
	for i in amount:
		var drop: Node3D = _drop_scene(item).instantiate()
		drop.scale = Vector3.ONE * 0.45
		world.add_child(drop)
		IslesArtDirection.apply(drop, -IslesArtDirection.sun_rays())
		var start := from_position + Vector3(0, 0.6, 0)
		drop.global_position = start
		var tween := drop.create_tween()
		tween.tween_interval(0.08 * i)
		tween.tween_method(func(t: float) -> void: _fly_step(drop, start, item, t), 0.0, 1.0, 0.5).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		tween.tween_callback(func() -> void:
			hud.set_count(item, hud.count(item) + 1, true)
			drop.queue_free())

## Server inventory is the truth when a session is live.
func apply_server_inventory(inventory: Variant) -> void:
	if not (inventory is Array or inventory is Dictionary):
		return
	var totals := {"wood": 0, "stone": 0, "iron": 0, "fibre": 0}
	var entries: Array = []
	if inventory is Dictionary:
		# player_state sends {"resource.wood": 4, ...}; older payloads sent entries.
		for key in inventory:
			var value = inventory[key]
			entries.append(value if value is Dictionary else {"itemId": str(key), "quantity": value})
	else:
		entries = inventory
	for entry in entries:
		if not entry is Dictionary:
			continue
		var id := str(entry.get("itemId", entry.get("id", "")))
		var quantity := int(entry.get("quantity", entry.get("count", 0)))
		id = id.trim_prefix("resource.")
		if id == "herb":
			id = "fibre"
		if totals.has(id):
			totals[id] += quantity
	for item in totals:
		var bump: bool = totals[item] > hud.count(item)
		hud.set_count(item, totals[item], bump)

func _sync_viewmodel(tool_id: String) -> void:
	var show := player.first_person and tool_id != "hands"
	if tool_id != _viewmodel_tool:
		_viewmodel_tool = tool_id
		if _viewmodel:
			_viewmodel.queue_free()
			_viewmodel = null
		var path: String = Tools.tool(tool_id)["model"]
		if not path.is_empty():
			var packed := load(path) as PackedScene
			if packed:
				_viewmodel = packed.instantiate()
				_viewmodel.name = "ToolViewmodel"
				player.camera.add_child(_viewmodel)
				IslesArtDirection.apply(_viewmodel, -IslesArtDirection.sun_rays())
				_viewmodel_rest = Transform3D(Basis.from_euler(Vector3(0.15, 2.6, -0.35)).scaled(Vector3.ONE * 0.9), Vector3(0.42, -0.36, -0.62))
				_viewmodel.transform = _viewmodel_rest
				_set_no_shadow(_viewmodel)
	if _viewmodel:
		_viewmodel.visible = show

func _set_no_shadow(root: Node) -> void:
	if root is GeometryInstance3D:
		(root as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for child in root.get_children():
		_set_no_shadow(child)

## Test hook: perform one full swing+impact synchronously.
func force_swing() -> void:
	target = _pick_target()
	if target and can_work(target):
		var tool_id := current_tool()
		_start_swing(tool_id)
		_impact(tool_id)
