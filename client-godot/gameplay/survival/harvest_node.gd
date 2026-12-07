class_name HarvestNode
extends Node3D
## One harvestable thing in the world (tree, palm, rock, ore, bush).
## Owns its own feel: wobble + scale punch on every hit, chip burst, impact
## sound, fall/break on depletion, then a timed regrow. It never decides what
## the player earns when a server session is live; the controller asks the
## server and only plays this presentation.

signal depleted(node: HarvestNode)

@export var family := "tree"         # tree | palm | rock | ore | bush
@export var item_id := "wood"        # wood | stone | iron | fibre
@export var display_name := "Palm"
@export var max_health := 6.0
@export var tier_required := 0
@export var base_yield := 3
@export var respawn_seconds := 25.0
@export var collision_radius := 0.45
## Server resource id when this node mirrors an authoritative resource.
var server_id := ""
var health := 0.0
var alive := true
var model: Node3D
var canopy_meshes: Array[GeometryInstance3D] = []
var canopy_height := 0.0
var canopy_radius := 0.0
var _audio: AudioStreamPlayer3D
var _sounds: Array[AudioStream] = []
var _rest_basis := Basis.IDENTITY
var _hit_tween: Tween
var _stump: Node3D

const CHIP_COLORS := {"wood": Color("#8a6236"), "stone": Color("#9a958c"), "iron": Color("#7d6f66"), "fibre": Color("#7fae4a")}

func setup(scene: PackedScene, scale_factor: float, sounds: Array[AudioStream]) -> void:
	model = scene.instantiate()
	model.scale = Vector3.ONE * scale_factor
	add_child(model)
	_rest_basis = model.transform.basis
	_sounds = sounds
	health = max_health
	_audio = AudioStreamPlayer3D.new()
	_audio.unit_size = 6.0
	_audio.max_db = 4.0
	add_child(_audio)
	if family == "tree" or family == "palm":
		_collect_canopy()

## Canopy = every mesh surface whose AABB starts well above head height.
func _collect_canopy() -> void:
	var top := 0.0
	var reach := 0.0
	for mesh in _meshes(model):
		var box := mesh.global_transform * mesh.get_aabb()
		var local_bottom := box.position.y - global_position.y
		var local_top := box.end.y - global_position.y
		top = maxf(top, local_top)
		reach = maxf(reach, maxf(box.size.x, box.size.z) * 0.5)
		if local_top > 2.4:
			canopy_meshes.append(mesh)
		if local_bottom < 0.0:
			pass
	canopy_height = top
	canopy_radius = clampf(reach, 1.6, 4.5)
	add_to_group("canopy")

func _meshes(root: Node) -> Array[GeometryInstance3D]:
	var out: Array[GeometryInstance3D] = []
	if root is GeometryInstance3D:
		out.append(root)
	for child in root.get_children():
		out.append_array(_meshes(child))
	return out

func health_ratio() -> float:
	return clampf(health / max_health, 0.0, 1.0)

## One tool impact. Returns true when this hit depleted the node.
func hit(power: float, from_position: Vector3) -> bool:
	if not alive:
		return false
	health -= power
	_play_hit_feel(from_position)
	_burst_chips(power)
	_play_sound(1.0 + randf_range(-0.08, 0.1))
	if health <= 0.0:
		_deplete(from_position)
		return true
	return false

func _play_hit_feel(from_position: Vector3) -> void:
	if _hit_tween:
		_hit_tween.kill()
	var away := global_position - from_position
	away.y = 0.0
	away = away.normalized() if away.length() > 0.01 else Vector3.FORWARD
	var axis := Vector3.UP.cross(away).normalized()
	var lean := 0.06 if family == "rock" or family == "ore" else 0.11
	var punched := Basis(axis, lean) * _rest_basis
	_hit_tween = create_tween()
	_hit_tween.tween_property(model, "transform:basis", punched.scaled(Vector3(1.04, 0.97, 1.04)), 0.06).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_hit_tween.tween_property(model, "transform:basis", Basis(axis, -lean * 0.35) * _rest_basis, 0.12).set_trans(Tween.TRANS_SINE)
	_hit_tween.tween_property(model, "transform:basis", _rest_basis, 0.18).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)

func _burst_chips(power: float) -> void:
	var chips := CPUParticles3D.new()
	chips.one_shot = true
	chips.emitting = false
	chips.amount = int(clampf(8.0 + power * 3.0, 8.0, 22.0))
	chips.lifetime = 0.8
	chips.explosiveness = 0.95
	chips.direction = Vector3(0, 1, 0)
	chips.spread = 70.0
	chips.initial_velocity_min = 2.5
	chips.initial_velocity_max = 5.0
	chips.gravity = Vector3(0, -14.0, 0)
	chips.scale_amount_min = 0.5
	chips.scale_amount_max = 1.2
	var box := BoxMesh.new()
	box.size = Vector3(0.06, 0.03, 0.09) if item_id == "wood" else Vector3(0.06, 0.05, 0.06)
	var material := StandardMaterial3D.new()
	material.albedo_color = CHIP_COLORS.get(item_id, Color.WHITE)
	material.roughness = 0.9
	box.material = material
	chips.mesh = box
	chips.position = Vector3(0, 1.0 if family in ["tree", "palm"] else 0.5, 0)
	add_child(chips)
	chips.emitting = true
	get_tree().create_timer(1.2).timeout.connect(chips.queue_free)

func _play_sound(pitch: float) -> void:
	if _sounds.is_empty() or _audio == null:
		return
	_audio.stream = _sounds[randi() % _sounds.size()]
	_audio.pitch_scale = pitch
	_audio.play()

func _deplete(from_position: Vector3) -> void:
	alive = false
	var tween := create_tween()
	if family == "tree" or family == "palm":
		var away := global_position - from_position
		away.y = 0.0
		away = away.normalized() if away.length() > 0.01 else Vector3.FORWARD
		var axis := Vector3.UP.cross(away).normalized()
		tween.tween_property(model, "transform:basis", Basis(axis, 1.45) * _rest_basis, 0.95).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		tween.tween_callback(func() -> void: _play_sound(0.7))
		tween.tween_interval(0.35)
		tween.tween_property(model, "scale", model.scale * 0.01, 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
		_spawn_stump()
	else:
		tween.tween_property(model, "scale", model.scale * 1.15, 0.07)
		tween.tween_property(model, "scale", model.scale * 0.01, 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
		_burst_chips(6.0)
	tween.tween_callback(func() -> void: model.visible = false)
	depleted.emit(self)
	if respawn_seconds > 0.0:
		get_tree().create_timer(respawn_seconds).timeout.connect(regrow)

func _spawn_stump() -> void:
	if _stump != null:
		return
	var packed := load("res://assets/rebuild/kenney_survival/tree-trunk.glb") as PackedScene
	if packed == null:
		return
	_stump = packed.instantiate()
	add_child(_stump)
	IslesArtDirection.apply(_stump, -IslesArtDirection.sun_rays())
	# Fit the cut stump to ~0.45 m tall and about the palm's trunk width,
	# sitting on the ground (the source model's pivot is not at its base).
	var box := AABB()
	var first := true
	for mesh in _meshes(_stump):
		var local := mesh.transform * mesh.get_aabb()
		box = local if first else box.merge(local)
		first = false
	if not first and box.size.y > 0.001:
		var s := 0.45 / box.size.y
		var w := 0.6 / maxf(maxf(box.size.x, box.size.z), 0.01)
		_stump.scale = Vector3(w, s, w)
		_stump.position.y = -box.position.y * s - 0.05

func regrow() -> void:
	if not is_inside_tree():
		return
	alive = true
	health = max_health
	model.visible = true
	model.transform.basis = _rest_basis.scaled(Vector3.ONE * 0.05)
	var tween := create_tween()
	tween.tween_property(model, "transform:basis", _rest_basis, 0.6).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	if _stump:
		_stump.queue_free()
		_stump = null

func yield_amount(tool_yield: float) -> int:
	return maxi(1, int(round(float(base_yield) * tool_yield)))
