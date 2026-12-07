class_name SurvivalPlayer
extends Node3D
## First-person survival controller (third-person toggle) for phones.
## Kinematic: walks on the island height function and slides around harvest
## node trunks, so no physics shapes are needed on mobile. Left stick moves,
## right-half drag looks. In third person the body model plays Idle/Walk/Run/
## work clips (Quaternius Ultimate Modular Men, CC0).

signal view_mode_changed(first_person: bool)

const BODY_SCENE := "res://assets/rebuild/quaternius_umc/Adventurer.glb"
const EYE_HEIGHT := 1.62
const WALK_SPEED := 3.6
const RUN_SPEED := 6.2
const RADIUS := 0.35
const LOOK_SENSITIVITY := 0.0042
const TP_DISTANCE := 3.4
const TP_HEIGHT := 1.85
const PITCH_MIN := -1.25
const PITCH_MAX := 1.1

## func(x: float, z: float) -> float : ground height at world x/z.
var height_at: Callable
## func(x: float, z: float) -> bool : false where the player may not stand (deep water).
var walkable: Callable
## Array of [Vector3 centre, float radius] the body slides around.
var obstacles: Array = []
var move_input := Vector2.ZERO
var sprint := false
var yaw := 0.0
var pitch := -0.08
var first_person := true
var camera: Camera3D
var head: Node3D
var body: Node3D
var _anim: AnimationPlayer
var _bob_time := 0.0
var _speed_now := 0.0
var _kick := 0.0
var _working := false
var _tp_blend := 0.0
var _step_clock := 0.0
var _steps: Array[AudioStream] = []
var _step_player: AudioStreamPlayer

func _ready() -> void:
	head = Node3D.new()
	head.name = "Head"
	head.position.y = EYE_HEIGHT
	add_child(head)
	camera = Camera3D.new()
	camera.name = "PlayerCamera"
	camera.fov = 72.0
	camera.near = 0.05
	camera.far = 600.0
	camera.current = true
	head.add_child(camera)
	var packed := load(BODY_SCENE) as PackedScene
	if packed:
		body = packed.instantiate()
		body.name = "Body"
		add_child(body)
		IslesArtDirection.apply(body, -IslesArtDirection.sun_rays())
		_anim = _find_anim(body)
		if _anim:
			for clip in ["Idle", "Walk", "Run"]:
				if _anim.has_animation(clip):
					_anim.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
			_play("Idle")
	_step_player = AudioStreamPlayer.new()
	_step_player.volume_db = -14.0
	add_child(_step_player)
	for i in 4:
		var stream := load("res://assets/rebuild/audio/footstep_grass_00%d.ogg" % i) as AudioStream
		if stream:
			_steps.append(stream)
	_apply_view()

func _find_anim(root: Node) -> AnimationPlayer:
	if root is AnimationPlayer:
		return root
	for child in root.get_children():
		var found := _find_anim(child)
		if found:
			return found
	return null

func _play(clip: String, blend := 0.18) -> void:
	if _anim and _anim.has_animation(clip) and _anim.current_animation != clip:
		_anim.play(clip, blend)

func add_look(delta: Vector2) -> void:
	yaw -= delta.x * LOOK_SENSITIVITY
	pitch = clampf(pitch - delta.y * LOOK_SENSITIVITY, PITCH_MIN, PITCH_MAX)

func toggle_view() -> void:
	set_first_person(not first_person)

func set_first_person(value: bool) -> void:
	first_person = value
	_apply_view()
	view_mode_changed.emit(first_person)

func _apply_view() -> void:
	if body:
		body.visible = not first_person

## Forward on the ground plane (where the player is looking).
func flat_forward() -> Vector3:
	return Vector3(-sin(yaw), 0.0, -cos(yaw))

func look_direction() -> Vector3:
	return -camera.global_transform.basis.z if camera else flat_forward()

func eye_position() -> Vector3:
	return global_position + Vector3(0, EYE_HEIGHT, 0)

## Small camera recoil for tool impacts.
func kick(strength: float) -> void:
	_kick = maxf(_kick, strength)

func set_working(value: bool) -> void:
	_working = value

func play_work_swing() -> void:
	if _anim and _anim.has_animation("Sword_Slash"):
		_anim.stop()
		_anim.play("Sword_Slash", 0.08, 1.35)

func _physics_process(delta: float) -> void:
	var input := move_input
	var keys := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	if keys.length() > input.length():
		input = keys
	if input.length() > 1.0:
		input = input.normalized()
	var running := sprint or input.length() > 0.92
	var target_speed := (RUN_SPEED if running else WALK_SPEED) * input.length()
	_speed_now = lerpf(_speed_now, target_speed, clampf(delta * 10.0, 0.0, 1.0))
	if input.length() > 0.05:
		var forward := flat_forward()
		var right := Vector3(-forward.z, 0.0, forward.x)
		var wish := (right * input.x - forward * input.y).normalized()
		_try_move(wish * _speed_now * delta)
	if height_at.is_valid():
		var ground: float = height_at.call(global_position.x, global_position.z)
		global_position.y = lerpf(global_position.y, ground, clampf(delta * 14.0, 0.0, 1.0))
	_update_camera(delta, input.length())
	_update_body(input.length(), running)
	_footsteps(delta, input.length(), running)

func _try_move(step: Vector3) -> void:
	var next := global_position + step
	for obstacle in obstacles:
		var centre: Vector3 = obstacle[0]
		var radius: float = obstacle[1] + RADIUS
		var offset := Vector2(next.x - centre.x, next.z - centre.z)
		if offset.length() < radius and offset.length() > 0.0001:
			var pushed := offset.normalized() * radius
			next.x = centre.x + pushed.x
			next.z = centre.z + pushed.y
	if walkable.is_valid() and not bool(walkable.call(next.x, next.z)):
		# Slide along the shoreline instead of sticking: keep whichever
		# axis of the step stays on walkable ground.
		if bool(walkable.call(next.x, global_position.z)):
			next.z = global_position.z
		elif bool(walkable.call(global_position.x, next.z)):
			next.x = global_position.x
		else:
			return
	global_position.x = next.x
	global_position.z = next.z

func _update_camera(delta: float, moving: float) -> void:
	rotation.y = 0.0
	_kick = move_toward(_kick, 0.0, delta * 3.0)
	_tp_blend = move_toward(_tp_blend, 0.0 if first_person else 1.0, delta * 4.0)
	if moving > 0.05 and first_person:
		_bob_time += delta * (9.0 if _speed_now > WALK_SPEED + 0.5 else 7.0)
	var bob := Vector3(cos(_bob_time * 0.5) * 0.035, abs(sin(_bob_time)) * 0.05 * moving, 0.0) if first_person else Vector3.ZERO
	var look := Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, pitch - _kick * 0.12)
	var eye := Vector3(0, EYE_HEIGHT, 0) + bob
	var behind := look * Vector3(0.35, 0.0, TP_DISTANCE) + Vector3(0, TP_HEIGHT - EYE_HEIGHT, 0)
	var offset := eye + behind * _tp_blend
	# Third person: never let the camera dip under the sand; it is allowed under
	# the canopy (the canopy fader thins the leaves instead of pushing it out).
	if _tp_blend > 0.0 and height_at.is_valid():
		var world := global_position + offset
		var ground: float = height_at.call(world.x, world.z) + 0.4
		if world.y < ground:
			offset.y += ground - world.y
	head.position = offset
	head.basis = look

func _update_body(moving: float, running: bool) -> void:
	if body == null:
		return
	body.rotation.y = yaw + PI
	if _anim and _anim.current_animation == "Sword_Slash" and _anim.is_playing():
		return
	if moving > 0.05:
		_play("Run" if running else "Walk")
	else:
		_play("Idle")

func _footsteps(delta: float, moving: float, running: bool) -> void:
	if moving < 0.1 or _steps.is_empty():
		_step_clock = 0.0
		return
	_step_clock += delta
	var interval := 0.32 if running else 0.48
	if _step_clock >= interval:
		_step_clock = 0.0
		_step_player.stream = _steps[randi() % _steps.size()]
		_step_player.pitch_scale = randf_range(0.9, 1.1)
		_step_player.play()

## Snap/blend toward the authoritative position when a server session is live.
func reconcile(server_xz: Vector2) -> void:
	var local := Vector2(global_position.x, global_position.z)
	var error := server_xz.distance_to(local)
	if error > 6.0:
		global_position.x = server_xz.x
		global_position.z = server_xz.y
	elif error > 1.5:
		var fixed := local.lerp(server_xz, 0.35)
		global_position.x = fixed.x
		global_position.z = fixed.y
