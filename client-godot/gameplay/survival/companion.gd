class_name TidePuck
extends Node3D
## Tide-Puck, the castaway's first Mythos (GDD "First Bond", V3 0-3 min
## "first companion"). Palmon-style partner loop:
##   TRAPPED  - pinned under wreck planks, whimpering; USE = "FREE".
##   HUNGRY   - freed but weak; USE = "FEED" (shares the captain's ration).
##   FOLLOW   - trots after the player; joins in when the player works a node
##              (assist bites add damage to the player's own target).
##   WORK     - offline sandbox: when the player idles, Tide-Puck picks the
##              nearest palm, chews it down and HAULS the wood back.
## Live sessions keep the server authoritative: Tide-Puck only assists the
## player's own gather (the player's gather_resource intent credits it);
## autonomous work/haul is a local-only demo until a server companion-work
## route exists.

signal bonded

const MODEL := "res://assets/rebuild/quaternius_monsters/Blob_Fish.glb"
const BARK := "res://assets/rebuild/audio/companion_bark.ogg"
const CRUNCH := "res://assets/rebuild/audio/companion_crunch.ogg"
const HEIGHT := 0.8
const FOLLOW_DISTANCE := 1.6
const WALK_SPEED := 2.6
const RUN_SPEED := 4.4
const BITE_SECONDS := 0.9
const BITE_POWER := 1.0
const IDLE_BEFORE_WORK := 3.0
const WORK_RADIUS := 12.0
const INTERACT_RANGE := 2.4

enum State { TRAPPED, HUNGRY, FOLLOW, ASSIST, WORK, HAUL }

var state := State.TRAPPED
var player: SurvivalPlayer
var hud: SurvivalHud
var harvest: HarvestController
var height_at: Callable
## False in a live session: no client-side minting from companion work.
var autonomous_work := true
var work_target: HarvestNode
var carried := 0
var carried_item := "wood"
var hauls_delivered := 0
## Work-speed multiplier (a kept binding crystal makes Tide-Puck work faster).
var work_speed := 1.0
## Offline boost hook (e.g. the haul_double boost); live hauls are server-side.
var haul_multiplier: Callable
var _model: Node3D
var _anim: AnimationPlayer
var _planks: Array[Node3D] = []
var _audio: AudioStreamPlayer3D
var _bark: AudioStream
var _crunch: AudioStream
var _clock := 0.0
var _bite_clock := 0.0
var _idle_clock := 0.0
var _whimper_clock := 0.0
var _carry_model: Node3D
var _said_work := false

func _ready() -> void:
	_model = (load(MODEL) as PackedScene).instantiate()
	add_child(_model)
	var box := _aabb(_model, Transform3D.IDENTITY)
	if box.size.y > 0.01:
		_model.scale = Vector3.ONE * (HEIGHT / box.size.y)
	IslesArtDirection.apply(_model, -IslesArtDirection.sun_rays())
	_anim = _find_anim(_model)
	_audio = AudioStreamPlayer3D.new()
	_audio.unit_size = 6.0
	add_child(_audio)
	_bark = load(BARK)
	_crunch = load(CRUNCH)
	_play("HitRecieve")

## Wreck planks pinning the pup; removed when freed.
func pin_under(planks: Array[Node3D]) -> void:
	_planks = planks

func interaction_label() -> String:
	match state:
		State.TRAPPED:
			return "FREE"
		State.HUNGRY:
			return "FEED"
	return ""

func can_interact() -> bool:
	if player == null or interaction_label().is_empty():
		return false
	var flat := global_position - player.global_position
	flat.y = 0.0
	return flat.length() <= INTERACT_RANGE

func interact() -> void:
	match state:
		State.TRAPPED:
			_free_from_wreck()
		State.HUNGRY:
			_feed()

func _free_from_wreck() -> void:
	state = State.HUNGRY
	player.kick(0.6)
	for i in _planks.size():
		var plank := _planks[i]
		if not is_instance_valid(plank):
			continue
		var tween := plank.create_tween()
		var away := (plank.global_position - global_position)
		away.y = 0.0
		away = away.normalized() * 1.4 if away.length() > 0.01 else Vector3(1.2, 0, 0)
		tween.tween_property(plank, "global_position", plank.global_position + away + Vector3(0, 0.25, 0), 0.25).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tween.parallel().tween_property(plank, "rotation", plank.rotation + Vector3(0.0, randf_range(-1.0, 1.0), randf_range(1.2, 1.6)), 0.35)
		tween.tween_property(plank, "global_position:y", plank.global_position.y - 0.1, 0.2)
	_say(_bark, 1.25)
	_play("Jump")
	hud.subtitle("Easy, little one. You're safe now.", 4.0)

func _feed() -> void:
	state = State.FOLLOW
	_say(_crunch, 1.0)
	_play("Yes")
	var tween := create_tween()
	tween.tween_interval(1.1)
	tween.tween_callback(func() -> void:
		_play("Dance")
		_say(_bark, 1.35))
	hud.subtitle("Here, eat. I'll call you Tide-Puck.", 4.5)
	bonded.emit()

func is_bonded() -> bool:
	return state in [State.FOLLOW, State.ASSIST, State.WORK, State.HAUL]

func _process(delta: float) -> void:
	if player == null:
		return
	_clock += delta
	match state:
		State.TRAPPED:
			_whimper_clock += delta
			if _whimper_clock > 3.2:
				_whimper_clock = 0.0
				_play("HitRecieve", 0.1)
				_say(_bark, 1.6, -14.0)
			elif _anim and not _anim.is_playing():
				_play("Idle")
		State.HUNGRY:
			_face(player.global_position, delta)
			if _anim and not _anim.is_playing():
				_play("Idle")
		State.FOLLOW:
			_update_follow(delta)
		State.ASSIST:
			_update_assist(delta)
		State.WORK:
			_update_work(delta)
		State.HAUL:
			_update_haul(delta)

func _player_target() -> HarvestNode:
	if harvest == null:
		return null
	var target := harvest.target
	if target != null and target.alive and harvest.engaged:
		return target
	return null

func _update_follow(delta: float) -> void:
	var target := _player_target()
	if target != null:
		state = State.ASSIST
		work_target = target
		return
	var still := player.move_input.length() < 0.1 and not harvest.engaged
	_idle_clock = _idle_clock + delta if still else 0.0
	if autonomous_work and _idle_clock > IDLE_BEFORE_WORK:
		var next := _nearest_palm()
		if next != null:
			work_target = next
			state = State.WORK
			if not _said_work:
				_said_work = true
				hud.subtitle("Coming with me, are you?\nTry that palm, Tide-Puck. I'll be right here.", 4.5)
			else:
				hud.toast("Tide-Puck goes to gather wood")
			_idle_clock = 0.0
			return
	var goal := player.global_position - player.flat_forward() * 0.4 + _side() * 1.1
	_move_towards(goal, FOLLOW_DISTANCE * 0.5, delta)

func _update_assist(delta: float) -> void:
	if work_target == null or not work_target.alive or _player_target() != work_target:
		state = State.FOLLOW
		_bite_clock = 0.0
		return
	if _approach(work_target, delta):
		_bite(work_target, delta, false)

func _update_work(delta: float) -> void:
	if player.move_input.length() > 0.1 and _distance_to(player.global_position) > WORK_RADIUS:
		state = State.FOLLOW
		return
	if work_target == null or not work_target.alive:
		work_target = null
		state = State.HAUL if carried > 0 else State.FOLLOW
		return
	if _approach(work_target, delta):
		_bite(work_target, delta, true)

func _update_haul(delta: float) -> void:
	if _move_towards(player.global_position, 1.0, delta, true):
		_deliver()

func _bite(node: HarvestNode, delta: float, credit_self: bool) -> void:
	_face(node.global_position, delta)
	_bite_clock += delta
	_play("Bite_Front", 0.1)
	if _bite_clock < BITE_SECONDS / maxf(0.1, work_speed):
		return
	_bite_clock = 0.0
	if not node.hit(BITE_POWER, global_position):
		return
	if not credit_self:
		# The player's own node: the player's harvest path credits it.
		harvest.finish_node(node)
		state = State.FOLLOW
		return
	if credit_self:
		carried = node.yield_amount(1.0)
		carried_item = node.item_id
		_show_carry(true)
		IslesArtDirection.hit_stop(get_tree())
		state = State.HAUL

func _deliver() -> void:
	if carried > 0 and harvest != null:
		if haul_multiplier.is_valid():
			carried *= int(haul_multiplier.call())
		harvest.credit_companion_haul(global_position, carried_item, carried)
		hauls_delivered += 1
		hud.toast("Tide-Puck hauled +%d %s" % [carried, carried_item.capitalize()])
		if hauls_delivered == 1:
			hud.subtitle("Your first haul! Well done, little mate.\nWe'll make a home here yet.", 4.5)
	carried = 0
	_show_carry(false)
	_play("Yes")
	_say(_bark, 1.3, -6.0)
	state = State.FOLLOW

func _show_carry(on: bool) -> void:
	if on and _carry_model == null:
		_carry_model = (load(HarvestController.DROP_MODELS["wood"]) as PackedScene).instantiate()
		add_child(_carry_model)
		_carry_model.position = Vector3(0, HEIGHT * 0.95, 0)
		_carry_model.rotation = Vector3(0, PI * 0.5, 0)
		_carry_model.scale = Vector3.ONE * 0.7
		IslesArtDirection.apply(_carry_model, -IslesArtDirection.sun_rays())
	if _carry_model:
		_carry_model.visible = on

func _nearest_palm() -> HarvestNode:
	if harvest == null:
		return null
	var best: HarvestNode = null
	var best_d := WORK_RADIUS
	for node in harvest.nodes():
		if node.family not in ["palm", "tree"] or node.tier_required > 1:
			continue
		var d := _distance_to(node.global_position)
		if d < best_d:
			best_d = d
			best = node
	return best

## Returns true once within biting range of the node.
func _approach(node: HarvestNode, delta: float) -> bool:
	var offset := node.global_position - global_position
	offset.y = 0.0
	var stop := node.collision_radius + 0.45
	if offset.length() <= stop + 0.05:
		return true
	_move_towards(node.global_position, stop, delta, true)
	return false

## Steps towards goal; returns true when within `stop` metres.
func _move_towards(goal: Vector3, stop: float, delta: float, run := false) -> bool:
	var offset := goal - global_position
	offset.y = 0.0
	var distance := offset.length()
	if distance <= stop:
		if _anim and (_anim.current_animation == _clip("Walk") or not _anim.is_playing()):
			_play("Idle")
		return true
	var speed := RUN_SPEED if run or distance > 4.0 else WALK_SPEED
	var step := offset.normalized() * minf(speed * delta, distance - stop)
	var next := global_position + step
	if height_at.is_valid():
		next.y = height_at.call(next.x, next.z)
	global_position = next
	_face(goal, delta)
	_play("Walk")
	if _anim:
		_anim.speed_scale = 1.5 if speed > WALK_SPEED else 1.0
	return false

func _face(point: Vector3, delta: float) -> void:
	var offset := point - global_position
	offset.y = 0.0
	if offset.length() < 0.05:
		return
	var want := atan2(offset.x, offset.z)
	rotation.y = lerp_angle(rotation.y, want, clampf(delta * 8.0, 0.0, 1.0))

func _side() -> Vector3:
	var f := player.flat_forward()
	return Vector3(-f.z, 0.0, f.x)

func _distance_to(point: Vector3) -> float:
	var offset := point - global_position
	offset.y = 0.0
	return offset.length()

func _say(stream: AudioStream, pitch: float, volume := -4.0) -> void:
	if stream == null:
		return
	_audio.stream = stream
	_audio.pitch_scale = pitch
	_audio.volume_db = volume
	_audio.play()

func _play(clip: String, blend := 0.15) -> void:
	if _anim == null:
		return
	var clip_name := _clip(clip)
	if clip_name.is_empty():
		return
	if _anim.current_animation == clip_name and clip != "HitRecieve":
		return
	_anim.play(clip_name, blend)
	_anim.speed_scale = 1.0

func _clip(clip: String) -> String:
	for clip_name in _anim.get_animation_list():
		if clip_name == clip or clip_name.ends_with("|" + clip) or clip_name.ends_with("/" + clip):
			return clip_name
	return ""

func current_clip() -> String:
	return _anim.current_animation if _anim else ""

## Force a state for screenshots/tests.
func debug_set_state(value: State) -> void:
	state = value
	match value:
		State.TRAPPED:
			_play("HitRecieve")
		State.WORK, State.ASSIST:
			_play("Bite_Front")
		_:
			_play("Idle")

func _find_anim(root: Node) -> AnimationPlayer:
	if root is AnimationPlayer:
		return root
	for child in root.get_children():
		var found := _find_anim(child)
		if found:
			return found
	return null

func _aabb(node: Node, xform: Transform3D) -> AABB:
	var result := AABB()
	var first := true
	var local := xform
	if node is Node3D:
		local = xform * (node as Node3D).transform
	if node is VisualInstance3D:
		result = local * (node as VisualInstance3D).get_aabb()
		first = false
	for child in node.get_children():
		var sub := _aabb(child, local)
		if sub.size == Vector3.ZERO:
			continue
		result = sub if first else result.merge(sub)
		first = false
	return result
