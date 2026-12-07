class_name SilasCamp
extends Node3D
## Chapter 2 "The Stranger's Fire" (V3 Act 1 beat: meet Silas, learn of the
## UTC privateers and dark-binding crystals, build a raft). The smoke column
## appears once the player's own camp is finished; following it up the
## plateau leads to Silas (CC0 Quaternius Pirate Kit captain, see pirate_cast.gd), his fire and a
## half-built log raft. TALK plays the conversation (tap to advance);
## bringing raft timber and rope finishes the raft and a privateer sail
## appears offshore as the Chapter 3 hook.
##
## Authority: offline only, like CampBuilder. In a live session the camp
## stays hidden until server quest routes exist (no client-side spending).

signal stage_changed(stage: int)

enum Stage { HIDDEN, SMOKE, FOUND, TALKED, DELIVERED }

const UMC := "res://assets/rebuild/quaternius_umc/"
const KENNEY := "res://assets/rebuild/kenney_survival/"
const PIRATE := "res://assets/rebuild/quaternius_pirate/"
const FX := "res://assets/rebuild/fx/"
const FOUND_RANGE := 9.0
const TALK_RANGE := 3.4
const RAFT_COST := {"wood": 8, "fibre": 4}
const BEAT_SECONDS := 4.2
## Draft lines (IOM-HQ-005 asks ChatGPT for the final pass; same limits:
## max 3 lines, max 60 characters per line).
const FOUND_LINE := "CAPTAIN: A camp... and someone tending it."
const TALK_BEATS := [
	"SILAS: Easy, stranger. That's close enough.\nCAPTAIN: I mean no harm. My ship broke on the reef.",
	"SILAS: The Mythos Wake? Then you're her captain.\nSILAS: Name's Silas. I sailed with the free crews once.",
	"SILAS: UTC privateers hunt these waters now.\nSILAS: Their dark crystals bind Mythos. Break their wills.",
	"SILAS: But that little one chose you. Bonded, not bound.\nSILAS: That's rarer than gold out here.",
	"SILAS: I've a raft half-built. Bring timber and rope,\nSILAS: and we're both off this rock before they come.",
]
const DELIVER_BEATS := [
	"SILAS: That'll hold. We sail at first light.",
	"CAPTAIN: Silas... a sail on the horizon.\nSILAS: Privateer colours. The UTC found us.\nSILAS: Douse the fire. Quietly, now.",
]

## Per-run raft price: the wreck-crystal choice changes how far Silas trusts you.
var raft_cost: Dictionary = RAFT_COST.duplicate()
## Chapter 3: the finished raft takes the crew out to Silas's cutter.
signal sail_requested
var sailed := false
## Extra talk beat reacting to the wreck-crystal choice ("" = none).
var choice_beat := ""
var island: Node3D
var player: SurvivalPlayer
var hud: SurvivalHud
var camp: CampBuilder
var height_at: Callable
var live := false
## Live sessions: Silas works with the server (raft paid on the server).
var server_deliver: Callable
var stage: int = Stage.HIDDEN
var silas: Node3D
var raft: Node3D
var privateer: Node3D
var _anim: AnimationPlayer
var _beats: Array = []
var _beat_index := -1
var _beat_clock := 0.0
var _after_beats: Callable
var _smoke_column: GPUParticles3D
var _raft_logs: Array[Node3D] = []

## Build the camp at `spot` (world, on the plateau); hidden until revealed.
func build(spot: Vector3) -> void:
	global_position = spot
	visible = false
	var fire := Node3D.new()
	fire.name = "SilasFire"
	add_child(fire)
	_kit(fire, "campfire-pit.glb", 0.55)
	var stand := _kit(self, "campfire-fishing-stand.glb", 1.0, Vector3(0.0, 0, 0.0), 0.3)
	stand.position = Vector3.ZERO
	var fish := _kit(self, "fish-large.glb", 0.28, Vector3(0.0, 0.62, 0.0), 1.2)
	fish.rotation.z = 0.3
	_kit(self, "tent-canvas-half.glb", 1.6, Vector3(-2.6, 0, -1.6), 0.6)
	_kit(self, "bedroll.glb", 0.22, Vector3(-2.4, 0, -0.9), 0.6)
	_kit(self, "box-open.glb", 0.6, Vector3(1.6, 0, -1.4), -0.4)
	_pirate(self, "Prop_Barrel.glb", 0.9, Vector3(2.2, 0, -0.6), 0.2)
	# A real pirate: Pirate Kit captain (tricorn, coat, sash, cutlass, parrot).
	silas = IslesPirateCast.spawn("silas", 1.72)
	silas.name = "Silas"
	add_child(silas)
	silas.position = Vector3(1.0, 0, 1.0)
	IslesArtDirection.apply(silas, -IslesArtDirection.sun_rays())
	_anim = _find_anim(silas)
	_play("Idle_Neutral")
	raft = Node3D.new()
	raft.name = "Raft"
	add_child(raft)
	raft.position = Vector3(3.8, 0, 2.2)
	raft.rotation.y = 0.5
	for i in 6:
		var log := _kit(raft, "tree-log.glb", 0.32, Vector3(0, 0.05, (i - 2.5) * 0.36), 0.0)
		log.rotation.y = PI * 0.5
		log.visible = i < 3
		_raft_logs.append(log)
	_settle()

func reveal() -> void:
	if stage != Stage.HIDDEN or (live and not server_deliver.is_valid()):
		return
	visible = true
	camp.light_fire($SilasFire)
	_smoke_column = _make_smoke_column()
	add_child(_smoke_column)
	_set_stage(Stage.SMOKE)

func _process(delta: float) -> void:
	if stage == Stage.HIDDEN or player == null:
		return
	var to_player := player.global_position - silas.global_position
	to_player.y = 0
	if stage == Stage.SMOKE and to_player.length() < FOUND_RANGE:
		_set_stage(Stage.FOUND)
		hud.subtitle(FOUND_LINE, 3.5)
	# Silas keeps an eye on the stranger once they are close.
	if to_player.length() < FOUND_RANGE:
		var want := atan2(to_player.x, to_player.z)
		silas.rotation.y = lerp_angle(silas.rotation.y, want, minf(delta * 3.0, 1.0))
	if _beat_index >= 0:
		_beat_clock += delta
		if _beat_clock >= BEAT_SECONDS:
			_next_beat()
	if privateer:
		privateer.position += privateer.transform.basis.z * delta * 1.4

## Action-button override (HarvestController duck-typed interactable).
func can_interact() -> bool:
	if (live and not server_deliver.is_valid()) or stage < Stage.FOUND:
		return false
	# Delivery beats still play after the stage flips to DELIVERED; keep
	# NEXT routed to Silas until they finish. Then SAIL starts Chapter 3.
	if stage == Stage.DELIVERED and _beat_index < 0 and sailed:
		return false
	var d := player.global_position.distance_to(silas.global_position)
	return d < TALK_RANGE

func interaction_label() -> String:
	if _beat_index >= 0:
		return "NEXT"
	if stage == Stage.DELIVERED:
		return "SAIL"
	if stage == Stage.TALKED:
		return "GIVE" if affordable() else "TALK"
	return "TALK"

func prompt_name() -> String:
	return "Silas"

func affordable() -> bool:
	for item in raft_cost:
		if hud.count(item) < int(raft_cost[item]):
			return false
	return true

func interact() -> void:
	if _beat_index >= 0:
		_next_beat()
		return
	if stage == Stage.DELIVERED:
		sailed = true
		sail_requested.emit()
		return
	if stage == Stage.FOUND:
		_play("Wave")
		_start_beats(TALK_BEATS + ([choice_beat] if not choice_beat.is_empty() else []), func() -> void:
			_play("Idle_Neutral")
			_set_stage(Stage.TALKED))
	elif stage == Stage.TALKED:
		if not affordable():
			hud.subtitle("SILAS: Timber and rope, captain. %d wood, %d fibre." % [int(raft_cost["wood"]), int(raft_cost["fibre"])], 3.5)
			return
		if live:
			# The server spends the supplies; complete_delivery() runs on success.
			server_deliver.call()
			return
		for item in raft_cost:
			hud.set_count(item, hud.count(item) - int(raft_cost[item]), false)
		complete_delivery()

## Raft finished (offline after spending locally; live after the server accepted).
func complete_delivery() -> void:
	if stage != Stage.TALKED:
		return
	_play("Interact")
	_finish_raft()
	_start_beats(DELIVER_BEATS, func() -> void: _play("Idle_Neutral"))
	_set_stage(Stage.DELIVERED)
	_spawn_privateer()

func _start_beats(beats: Array, after: Callable) -> void:
	_beats = beats
	_after_beats = after
	_beat_index = -1
	_next_beat()

func _next_beat() -> void:
	_beat_index += 1
	_beat_clock = 0.0
	if _beat_index >= _beats.size():
		_beat_index = -1
		hud.subtitle("", 0.01)
		if _after_beats.is_valid():
			_after_beats.call()
		return
	hud.subtitle(_beats[_beat_index], BEAT_SECONDS + 0.2)

func _finish_raft() -> void:
	var delay := 0.0
	for log in _raft_logs:
		if log.visible:
			continue
		log.visible = true
		var full := log.scale
		log.scale = Vector3(full.x, 0.01, full.z)
		var tween := log.create_tween()
		tween.tween_interval(delay)
		tween.tween_property(log, "scale", full, 0.4).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		delay += 0.3

## Distant UTC privateer: the CC0 pirate ship with dark sails, far offshore,
## sailing slowly along the horizon (Chapter 3 hook).
func _spawn_privateer() -> void:
	privateer = _pirate(island, "Ship_Large.glb", 9.0, Vector3.ZERO, 0.0)
	privateer.name = "UtcPrivateer"
	privateer.global_position = island.to_global(Vector3(42.0, -0.6, 58.0))
	privateer.rotation.y = PI * 0.5
	for child in privateer.find_children("*", "MeshInstance3D", true, false):
		var mi := child as MeshInstance3D
		if mi.mesh == null:
			continue
		for i in mi.mesh.get_surface_count():
			var m := mi.get_active_material(i)
			if m == null:
				continue
			var dark := m.duplicate() as Material
			IslesArtDirection.set_color(dark, IslesArtDirection.get_color(m) * Color(0.5, 0.46, 0.52))
			mi.set_surface_override_material(i, dark)

func _make_smoke_column() -> GPUParticles3D:
	var smoke := GPUParticles3D.new()
	smoke.name = "SmokeColumn"
	smoke.amount = 90
	smoke.lifetime = 8.5
	smoke.preprocess = 8.5
	smoke.visibility_aabb = AABB(Vector3(-8, 0, -8), Vector3(16, 42, 16))
	smoke.position = Vector3(0, 1.2, 0)
	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3.UP
	pm.spread = 6.0
	pm.initial_velocity_min = 3.4
	pm.initial_velocity_max = 4.4
	pm.gravity = Vector3(0.35, 0.15, 0.1)
	pm.scale_min = 2.2
	pm.scale_max = 3.6
	var grow := Curve.new()
	grow.add_point(Vector2(0, 0.4))
	grow.add_point(Vector2(1, 1.6))
	var grow_tex := CurveTexture.new()
	grow_tex.curve = grow
	pm.scale_curve = grow_tex
	var fade := Gradient.new()
	fade.set_color(0, Color(0.5, 0.48, 0.46, 0.9))
	fade.set_color(1, Color(0.72, 0.72, 0.72, 0.0))
	var fade_tex := GradientTexture1D.new()
	fade_tex.gradient = fade
	pm.color_ramp = fade_tex
	smoke.process_material = pm
	var quad := QuadMesh.new()
	quad.size = Vector2(2.0, 2.0)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.albedo_texture = load(FX + "smoke_01.png")
	mat.vertex_color_use_as_albedo = true
	quad.material = mat
	smoke.draw_pass_1 = quad
	return smoke

func _set_stage(s: int) -> void:
	stage = s
	stage_changed.emit(s)

func _kit(parent: Node3D, file: String, height: float, offset := Vector3.ZERO, yaw := 0.0) -> Node3D:
	var model: Node3D = (load(KENNEY + file) as PackedScene).instantiate()
	parent.add_child(model)
	var fit := height / maxf(camp.model_height(model), 0.01)
	model.scale = Vector3.ONE * fit
	model.position = offset
	model.rotation.y = yaw
	camp.weather(model, file)
	if not file.contains("canvas"):
		IslesArtDirection.apply(model, -IslesArtDirection.sun_rays())
	return model

func _pirate(parent: Node3D, file: String, height: float, offset := Vector3.ZERO, yaw := 0.0) -> Node3D:
	var model: Node3D = (load(PIRATE + file) as PackedScene).instantiate()
	parent.add_child(model)
	model.scale = Vector3.ONE * (height / maxf(camp.model_height(model), 0.01))
	model.position = offset
	model.rotation.y = yaw
	IslesArtDirection.apply(model, -IslesArtDirection.sun_rays())
	return model

## Seat every direct child on the terrain (the plateau is not flat).
func _settle() -> void:
	if not height_at.is_valid():
		return
	for child in get_children():
		if child is Node3D:
			var n := child as Node3D
			var w := n.global_position
			n.global_position.y = height_at.call(w.x, w.z) + n.position.y

func _find_anim(root: Node) -> AnimationPlayer:
	if root is AnimationPlayer:
		return root
	for child in root.get_children():
		var found := _find_anim(child)
		if found:
			return found
	return null

func _play(clip: String) -> void:
	if _anim == null or not _anim.has_animation(clip):
		return
	_anim.get_animation(clip).loop_mode = Animation.LOOP_NONE if clip in ["Wave", "Interact"] else Animation.LOOP_LINEAR
	_anim.play(clip, 0.25)
	if clip in ["Wave", "Interact"]:
		_anim.queue("Idle_Neutral")
