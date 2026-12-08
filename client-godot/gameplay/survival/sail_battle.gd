class_name SailBattle
extends Node3D
## Chapter 3 "Run the Blockade": Silas's cutter vs the UTC privateer.
## Broadside sailing combat (V3 blueprint): steer with the stick (forward =
## more sail, back = reef in), fire PORT / STARBOARD when the enemy is abeam.
## Cannon balls are simulated (gravity, spread) and only hit when they really
## reach the hull. Losing never costs anything: Silas limps clear, try again.
##
## Chapter 4 "Gull Rock" reuses it: mission = "gull_rock" swaps the reef run
## for a timed rescue of three castaways (ease off the sail beside each raft),
## then a tougher UTC brig guards the rock.

signal stage_changed(stage: int)
signal finished(won: bool)
signal rescued_one(count: int)

enum Stage {REEF, FIGHT, WON}

const SHIP := "res://assets/rebuild/quaternius_pirate/Ship_Large.glb"
const ATLAS := "res://assets/rebuild/quaternius_pirate/Ship_Large_Atlas_Pirate.png"
const BALL := "res://assets/rebuild/kenney_pirate/cannon-ball.glb"
const BUOY := "res://assets/rebuild/kenney_pirate/flag-high.glb"
const AUDIO_CANNON := "res://assets/audio/cannon_boom.wav"
const AUDIO_BOOM := "res://assets/opening/audio/explosion.ogg"
const AUDIO_HIT := "res://assets/opening/audio/hit.ogg"
const AUDIO_CHEER := "res://assets/opening/audio/cheer.ogg"
## Palette pixels of the CC0 Quaternius ship atlas: the striped sails use a
## light canvas pixel and a red stripe pixel (found from the mesh UVs).
const SAIL_PIXEL := Vector2i(12, 0)
const STRIPE_PIXEL := Vector2i(5, 0)
const SAIL_BASE := Color("#c7c7c7")
const UTC_SAIL := Color(0.16, 0.15, 0.19)
const UTC_STRIPE := Color(0.36, 0.17, 0.5)
## Arena (bay-local): open water north of the island.
## The run heads east out of the cove so the low sun lights the sails from
## the quarter instead of backlighting them.
const START := Vector3(8.0, 0.0, -16.0)
const START_YAW := -PI * 0.5
const REEF := Vector3(52.0, 0.0, -34.0)
const ENEMY_START := Vector3(105.0, 0.0, -118.0)
const ARENA_CENTRE := Vector3(35.0, 0.0, -80.0)
const ARENA_RADIUS := 100.0
const MAX_SPEED := 7.5
const TURN_RATE := 0.6
const RELOAD := 3.2
const ENEMY_RELOAD := 4.8
const HULL := 100.0
const DAMAGE_TO_ENEMY := 7.0
const DAMAGE_TO_PLAYER := 4.0
const BALL_SPEED := 34.0
const GRAVITY := 9.8
const HALF_LENGTH := 6.6
const HALF_BEAM := 2.4
const ARC_DEGREES := 42.0
const MAX_RANGE := 72.0
## Chapter 4 rescue: castaway rafts (bay-local), pick-up radius and speed.
const CASTAWAYS := [Vector3(70.0, 0.0, -40.0), Vector3(96.0, 0.0, -88.0), Vector3(30.0, 0.0, -104.0)]
const CASTAWAY_ROLES := ["crew_gunner", "crew_hand", "crew_bosun"]
const PICKUP_RADIUS := 9.0
const PICKUP_SPEED := 3.2
## Rescue stars by time (seconds): under 90 = 3, under 150 = 2, else 1.
const STAR_TIMES := [90.0, 150.0]
const GULL_HULL := 130.0
const GULL_RELOAD := 4.0

var island: Node3D
var bay: Node3D
var hud: SurvivalHud
var sail_tint := Color.WHITE
## "blockade" (Chapter 3) or "gull_rock" (Chapter 4 rescue + brig).
var mission := "blockade"
## Gunner perk (Chapter 4 choice "wren"): reload time multiplier.
var reload_scale := 1.0
var enemy_max_hull := HULL
var enemy_reload_time := ENEMY_RELOAD
var rescued := 0
var rescue_seconds := 0.0
var _castaways: Array[Node3D] = []
var _resets := 0
var stage := Stage.REEF
var hull := HULL
var enemy_hull := HULL
var speed := 0.0
var enemy_speed := 0.0
var player_ship: Node3D
var enemy: Node3D
var camera: Camera3D
var reload := {"port": 0.0, "starboard": 0.0}
var enemy_reload := {"port": 2.5, "starboard": 2.5}
var hits_landed := 0
var shots_fired := 0
var _balls: Array = []
var _buoy: Node3D
var _ui: SailHud
var _layer: CanvasLayer
var _water_y := -0.35
var _clock := 0.0
var _shake := 0.0
var _steer := 0.0
var _sinking := false
var _player_fx: IslesNavalBroadsideFx
var _enemy_fx: IslesNavalBroadsideFx
var _audio: Array[AudioStreamPlayer] = []
var _ball_scene: PackedScene

func _ready() -> void:
	_water_y = bay.water_level() if bay else -0.35
	_ball_scene = load(BALL)
	player_ship = _make_ship("SilasCutter", sail_tint, Color.WHITE)
	enemy = _make_ship("UtcPrivateer", UTC_SAIL, UTC_STRIPE)
	_man_deck(player_ship, ["silas", "crew_bosun", "crew_gunner"])
	_man_deck(enemy, ["utc_officer", "utc_marine", "utc_gunner", "utc_marine"])
	_player_fx = _add_fx(player_ship)
	_enemy_fx = _add_fx(enemy)
	for ship in [player_ship, enemy]:
		var wake := ShipWakeEffect.new()
		wake.hull_length = 13.0
		wake.hull_width = 4.6
		wake.sea_level = _water_y
		add_child(wake)
		wake.attach_vessel(ship)
		var spray := ShipBowSprayEffect.new()
		spray.hull_length = 13.0
		spray.hull_width = 4.0
		spray.sea_level = _water_y
		add_child(spray)
		spray.attach_vessel(ship)
	_buoy = (load(BUOY) as PackedScene).instantiate()
	_buoy.scale = Vector3.ONE * 2.2
	add_child(_buoy)
	if mission == "gull_rock":
		enemy_max_hull = GULL_HULL
		enemy_reload_time = GULL_RELOAD
		for i in CASTAWAYS.size():
			_castaways.append(_make_castaway(i))
	camera = Camera3D.new()
	camera.fov = 62.0
	camera.far = 900.0
	add_child(camera)
	_layer = CanvasLayer.new()
	_layer.layer = 3
	add_child(_layer)
	_ui = SailHud.new()
	_ui.battle = self
	_layer.add_child(_ui)
	for i in 4:
		var a := AudioStreamPlayer.new()
		add_child(a)
		_audio.append(a)
	reset()

## Start (or restart after a loss) from the cove.
func reset() -> void:
	_resets += 1
	hull = HULL
	enemy_hull = enemy_max_hull
	speed = 2.0
	enemy_speed = 3.0
	_sinking = false
	for b in _balls:
		b["node"].queue_free()
	_balls.clear()
	_place(player_ship, START, START_YAW)
	_place(enemy, ENEMY_START, PI * 0.75)
	_buoy.global_position = _world(REEF) + Vector3(0, _water_y - 0.3, 0)
	_buoy.visible = stage == Stage.REEF and mission == "blockade"
	enemy.visible = stage != Stage.REEF
	for i in _castaways.size():
		_castaways[i].global_position = _world(CASTAWAYS[i]) + Vector3(0, _water_y, 0)
	reload = {"port": 0.0, "starboard": 0.0}
	enemy_reload = {"port": 2.5, "starboard": 2.5}
	_update_camera(1.0, true)

func _world(local: Vector3) -> Vector3:
	return bay.to_global(local) if bay else local

func _place(ship: Node3D, local: Vector3, yaw: float) -> void:
	ship.global_position = _world(local)
	ship.global_position.y = _water_y
	ship.rotation = Vector3(0, yaw, 0)

func forward_of(ship: Node3D) -> Vector3:
	var f := -ship.global_transform.basis.z
	f.y = 0.0
	return f.normalized()

func right_of(ship: Node3D) -> Vector3:
	var r := ship.global_transform.basis.x
	r.y = 0.0
	return r.normalized()

# --- Input --------------------------------------------------------------------

func fire(side: String) -> bool:
	if stage != Stage.FIGHT or reload[side] > 0.0 or _sinking:
		return false
	reload[side] = reload_time()
	shots_fired += 1
	_broadside(player_ship, enemy, side, true)
	return true

func in_arc(side: String, from: Node3D = null, to: Node3D = null) -> bool:
	from = from if from else player_ship
	to = to if to else enemy
	if to == null or not to.visible:
		return false
	var d := to.global_position - from.global_position
	d.y = 0.0
	if d.length() > MAX_RANGE:
		return false
	var side_dir := right_of(from) * (1.0 if side == "starboard" else -1.0)
	return rad_to_deg(side_dir.angle_to(d.normalized())) < ARC_DEGREES

func _unhandled_key_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key and key.pressed and not key.echo:
		if key.keycode == KEY_Q:
			fire("port")
		elif key.keycode == KEY_E:
			fire("starboard")

# --- Simulation ----------------------------------------------------------------

func _process(delta: float) -> void:
	_clock += delta
	_shake = maxf(_shake - delta * 1.6, 0.0)
	for side in reload:
		reload[side] = maxf(reload[side] - delta, 0.0)
	_sail_player(delta)
	if stage == Stage.REEF and mission == "gull_rock":
		_update_rescue(delta)
	elif stage == Stage.REEF:
		var d := player_ship.global_position - _buoy.global_position
		d.y = 0.0
		if d.length() < 14.0:
			_set_stage(Stage.FIGHT)
	elif not _sinking:
		_sail_enemy(delta)
	_update_balls(delta)
	_bob(player_ship, _steer)
	_bob(enemy, 0.0)
	for i in _castaways.size():
		if _castaways[i].visible:
			_castaways[i].rotation.z = sin(_clock * 1.3 + i) * 0.06
	_update_camera(delta, false)

func _sail_player(delta: float) -> void:
	var stick := hud.move_vector() if hud else Vector2.ZERO
	var target_speed := clampf(MAX_SPEED * (0.55 - stick.y * 0.6), 0.6, MAX_SPEED)
	speed = move_toward(speed, target_speed, delta * 1.6)
	_steer = move_toward(_steer, stick.x, delta * 2.5)
	var turn := TURN_RATE * clampf(0.35 + speed / MAX_SPEED, 0.35, 1.0)
	player_ship.rotation.y -= _steer * turn * delta
	_move(player_ship, speed, delta)

func _move(ship: Node3D, ship_speed: float, delta: float) -> void:
	var next := ship.global_position + forward_of(ship) * ship_speed * delta
	# Keep off the island and inside the arena (gentle turn back to sea).
	var local := bay.to_local(next) if bay else next
	var off_arena := Vector2(local.x - ARENA_CENTRE.x, local.z - ARENA_CENTRE.z).length() > ARENA_RADIUS
	var aground: bool = bay != null and bay.terrain_height_at(next.x, next.z) > _water_y - 1.4
	if aground or off_arena:
		var to_centre := _world(ARENA_CENTRE) - ship.global_position
		to_centre.y = 0.0
		var want := atan2(-to_centre.x, -to_centre.z)
		ship.rotation.y = lerp_angle(ship.rotation.y, want, clampf(delta * 1.2, 0.0, 1.0))
		if aground:
			return
	ship.global_position.x = next.x
	ship.global_position.z = next.z

func _sail_enemy(delta: float) -> void:
	# Circle the player at ~30 m so a broadside bears, closing or opening range.
	var to_player := player_ship.global_position - enemy.global_position
	to_player.y = 0.0
	var dist := to_player.length()
	var radial := to_player.normalized()
	var tangent := Vector3(-radial.z, 0, radial.x)
	if tangent.dot(forward_of(enemy)) < 0.0:
		tangent = -tangent
	var want_dir := (tangent + radial * clampf((dist - 30.0) / 20.0, -0.8, 1.2)).normalized()
	var want := atan2(-want_dir.x, -want_dir.z)
	enemy.rotation.y = lerp_angle(enemy.rotation.y, want, clampf(delta * 0.5, 0.0, 1.0))
	enemy_speed = move_toward(enemy_speed, 5.2 if dist > 45.0 else 4.2, delta)
	_move(enemy, enemy_speed, delta)
	for side in enemy_reload:
		enemy_reload[side] = maxf(enemy_reload[side] - delta, 0.0)
		if enemy_reload[side] <= 0.0 and in_arc(side, enemy, player_ship) and dist < 60.0:
			enemy_reload[side] = enemy_reload_time
			_broadside(enemy, player_ship, side, false)

func _broadside(from: Node3D, to: Node3D, side: String, by_player: bool) -> void:
	var side_dir := right_of(from) * (1.0 if side == "starboard" else -1.0)
	var aim := side_dir
	var reach := 36.0
	if in_arc(side, from, to):
		var d := to.global_position - from.global_position
		d.y = 0.0
		aim = d.normalized()
		reach = d.length()
	var spread := 3.0 if by_player else 6.0
	var reach_jitter := 0.06 if by_player else 0.12
	var fx := _player_fx if by_player else _enemy_fx
	# The FX smoke sits at local +X (port emitter); turn it to face this side.
	fx.global_position = from.global_position + Vector3(0, 1.4, 0)
	fx.rotation = Vector3(0, atan2(-side_dir.z, side_dir.x), 0)
	fx.play_fire("port")
	for offset in [-3.6, -0.6, 2.4]:
		var origin: Vector3 = from.global_position + forward_of(from) * offset + side_dir * (HALF_BEAM + 0.4) + Vector3(0, 2.0, 0)
		var dir := aim.rotated(Vector3.UP, deg_to_rad(randf_range(-spread, spread)))
		var r := reach * randf_range(1.0 - reach_jitter, 1.0 + reach_jitter)
		var t := maxf(r / BALL_SPEED, 0.35)
		var horizontal := dir * (r / t)
		var rise := (_water_y + 2.4 - origin.y) / t + 0.5 * GRAVITY * t
		var node: Node3D = _ball_scene.instantiate()
		node.scale = Vector3.ONE * 1.6
		add_child(node)
		node.global_position = origin
		_balls.append({"node": node, "vel": horizontal + Vector3(0, rise, 0), "player": by_player})
		_muzzle(origin, side_dir)
	_play(AUDIO_CANNON, -2.0 if by_player else -7.0, randf_range(0.9, 1.05))
	if by_player:
		_shake = maxf(_shake, 0.55)

func _update_balls(delta: float) -> void:
	var epoch := _resets
	for i in range(_balls.size() - 1, -1, -1):
		# A lethal hit resets the battle (and clears _balls) mid-loop.
		if epoch != _resets or i >= _balls.size():
			return
		var b: Dictionary = _balls[i]
		var node: Node3D = b["node"]
		b["vel"] += Vector3(0, -GRAVITY, 0) * delta
		node.global_position += b["vel"] * delta
		var target: Node3D = enemy if b["player"] else player_ship
		if target.visible and _hits(target, node.global_position):
			_balls.remove_at(i)
			_impact(target, node.global_position, b["player"])
			node.queue_free()
		elif node.global_position.y < _water_y - 0.2:
			_balls.remove_at(i)
			_splash(node.global_position)
			node.queue_free()

func _hits(ship: Node3D, p: Vector3) -> bool:
	var f := forward_of(ship)
	var rel := p - ship.global_position
	var along := clampf(rel.dot(f), -HALF_LENGTH, HALF_LENGTH)
	var closest := ship.global_position + f * along
	var flat := Vector2(p.x - closest.x, p.z - closest.z).length()
	return flat < HALF_BEAM + 0.5 and p.y < _water_y + 6.5 and p.y > _water_y - 0.6

func _impact(ship: Node3D, at: Vector3, by_player: bool) -> void:
	# Late balls still splinter a sinking hull, but the fight is over.
	var over := _sinking or stage == Stage.WON
	var fx := _enemy_fx if by_player else _player_fx
	fx.global_position = at
	fx.play_impact()
	_burst(at, Color(0.45, 0.3, 0.16), 14, 4.5, 0.35)
	_burst(at, Color(0.35, 0.33, 0.32, 0.8), 10, 1.6, 1.2)
	_play(AUDIO_HIT, -4.0, randf_range(0.8, 1.0))
	if over:
		return
	if by_player:
		hits_landed += 1
		enemy_hull = maxf(enemy_hull - DAMAGE_TO_ENEMY, 0.0)
		if enemy_hull <= 0.0:
			_sink_enemy()
	else:
		hull = maxf(hull - DAMAGE_TO_PLAYER, 0.0)
		_shake = maxf(_shake, 0.8)
		if hull <= 0.0:
			_limp_clear()

func _limp_clear() -> void:
	if hud:
		hud.subtitle("SILAS: Hard about! We limp clear and try them again.", 4.5)
	reset()

func _sink_enemy() -> void:
	if _sinking:
		return
	_sinking = true
	_play(AUDIO_BOOM, 0.0, 0.8)
	_play(AUDIO_CHEER, -6.0, 1.0)
	for i in 3:
		_burst(enemy.global_position + Vector3(randf_range(-4, 4), 3.0, randf_range(-4, 4)), Color(0.3, 0.28, 0.27, 0.85), 18, 2.5, 2.4)
	var tween := create_tween().set_parallel(true)
	tween.tween_property(enemy, "rotation:z", 0.55, 5.0).set_trans(Tween.TRANS_SINE)
	tween.tween_property(enemy, "global_position:y", _water_y - 9.0, 7.0).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	if hud and mission == "gull_rock":
		hud.subtitle("WREN: The brig's going down! Gull Rock is clear.\nSILAS: Home, all of you. There's a fire waiting.", 6.0)
	elif hud:
		hud.subtitle("SILAS: She's striking her colours! Ha!\nSILAS: The open sea is ours, captain.", 6.0)
	get_tree().create_timer(3.0).timeout.connect(func() -> void:
		_set_stage(Stage.WON)
		finished.emit(true))

func _set_stage(value: Stage) -> void:
	if stage == value:
		return
	stage = value
	_buoy.visible = value == Stage.REEF and mission == "blockade"
	if value == Stage.FIGHT and mission == "gull_rock":
		enemy.visible = true
		if hud:
			hud.subtitle("SILAS: A UTC brig off Gull Rock, and she's angry.\nSILAS: Guns out, captain. Bring her abeam!", 5.0)
	elif value == Stage.FIGHT:
		enemy.visible = true
		if hud:
			hud.subtitle("SILAS: Privateer off the bow! Bring her abeam\nSILAS: and give her a broadside.", 5.0)
	stage_changed.emit(value)

# --- Look ----------------------------------------------------------------------

func _make_ship(ship_name: String, sail: Color, flag: Color) -> Node3D:
	var root := Node3D.new()
	root.name = ship_name
	add_child(root)
	var hull_pivot := Node3D.new()
	hull_pivot.name = "Bob"
	root.add_child(hull_pivot)
	var model: Node3D = (load(SHIP) as PackedScene).instantiate()
	model.name = "Model"
	# The CC0 model's bow points down -X; turn it to Godot forward (-Z).
	model.rotation.y = -PI * 0.5
	model.position.y = 0.55
	hull_pivot.add_child(model)
	_paint(model, sail, flag)
	IslesArtDirection.apply(model, -IslesArtDirection.sun_rays())
	_double_sided(model)
	return root

## Deck positions in the ship model's space (bow along -X). All on the main
## deck amidships; y is the deck surface there, measured from the mesh's
## upward faces (the raised fore and aft decks are avoided).
const DECK_SPOTS := [Vector3(-2.0, 0.98, 0.9), Vector3(0.4, 1.06, -1.0), Vector3(1.5, 1.02, 0.8), Vector3(-1.4, 1.08, -0.9)]

## Puts the cast on deck so a ship reads as crewed: Silas's pirates on the
## cutter, navy-and-brass UTC marines on the privateer.
func _man_deck(ship: Node3D, roles: Array) -> void:
	var model := ship.get_node_or_null("Bob/Model") as Node3D
	if model == null:
		return
	for i in mini(roles.size(), DECK_SPOTS.size()):
		var sailor := IslesPirateCast.spawn(roles[i], 1.75)
		if sailor == null:
			continue
		model.add_child(sailor)
		sailor.position = DECK_SPOTS[i]
		sailor.rotation.y = PI * 0.5 if DECK_SPOTS[i].z > 0.0 else -PI * 0.5
		IslesArtDirection.apply(sailor, -IslesArtDirection.sun_rays())

func reload_time() -> float:
	return RELOAD * reload_scale

## Stars for the rescue time (0 until all castaways are aboard).
func stars() -> int:
	if rescued < CASTAWAYS.size():
		return 0
	if rescue_seconds < STAR_TIMES[0]:
		return 3
	return 2 if rescue_seconds < STAR_TIMES[1] else 1

func _update_rescue(delta: float) -> void:
	rescue_seconds += delta
	var near := false
	for raft in _castaways:
		if not raft.visible:
			continue
		var d := raft.global_position - player_ship.global_position
		d.y = 0.0
		if d.length() < PICKUP_RADIUS:
			near = true
			if speed < PICKUP_SPEED:
				_pick_up(raft)
	if hud:
		hud.prompt = "Ease off the sail (stick back) to haul them aboard" if near and stage == Stage.REEF else ""

func _pick_up(raft: Node3D) -> void:
	raft.visible = false
	rescued += 1
	_play(AUDIO_CHEER, -8.0, 1.1)
	_burst(raft.global_position + Vector3(0, 0.5, 0), Color(0.85, 0.92, 1.0, 0.8), 14, 2.5, 0.8)
	rescued_one.emit(rescued)
	if hud:
		hud.prompt = ""
		hud.toast("Castaway aboard!  %d/%d" % [rescued, CASTAWAYS.size()])
	if rescued >= CASTAWAYS.size():
		_set_stage(Stage.FIGHT)

## A castaway on a driftwood raft, waving.
func _make_castaway(index: int) -> Node3D:
	var raft := Node3D.new()
	raft.name = "Castaway%d" % index
	add_child(raft)
	var logs: PackedScene = load("res://assets/rebuild/kenney_survival/tree-log.glb")
	for j in 4:
		var log: Node3D = logs.instantiate()
		raft.add_child(log)
		log.scale = Vector3.ONE * 1.6
		log.rotation.y = PI * 0.5
		log.position = Vector3(0, 0.05, (j - 1.5) * 0.5)
	# A scrap of sail on an oar: the castaways' distress flag (no glow).
	var flag: Node3D = (load(BUOY) as PackedScene).instantiate()
	raft.add_child(flag)
	flag.scale = Vector3.ONE * 1.3
	flag.position = Vector3(0.6, 0.1, -0.6)
	IslesArtDirection.apply(raft, -IslesArtDirection.sun_rays())
	var sailor := IslesPirateCast.spawn(CASTAWAY_ROLES[index % CASTAWAY_ROLES.size()], 1.75)
	if sailor:
		raft.add_child(sailor)
		sailor.position = Vector3(0, 0.35, 0)
		IslesArtDirection.apply(sailor, -IslesArtDirection.sun_rays())
		var anim := IslesPirateCast.find_player(sailor)
		if anim and anim.has_animation("Wave"):
			anim.get_animation("Wave").loop_mode = Animation.LOOP_LINEAR
			anim.play("Wave")
	return raft

static var _double_shader: Shader

## Same cel look as every other prop, but the single-face sails render from
## both sides (runtime variant of the shared shader, not a copy on disk).
func _double_sided(model: Node3D) -> void:
	for node in model.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		for i in mi.mesh.get_surface_count():
			var material := mi.get_active_material(i) as ShaderMaterial
			if material == null or material.shader == null:
				continue
			if _double_shader == null:
				_double_shader = Shader.new()
				_double_shader.code = material.shader.code.replace("render_mode ", "render_mode cull_disabled, ")
			material.shader = _double_shader

## Recolours the sail canvas (and pennant) palette pixels of a per-ship atlas copy.
func _paint(model: Node3D, sail: Color, flag: Color) -> void:
	var image := (load(ATLAS) as Texture2D).get_image()
	image.decompress()
	# The player's sail cosmetic tints the canvas; the privateer goes dark.
	image.set_pixelv(SAIL_PIXEL, UTC_SAIL if sail == UTC_SAIL else Color(SAIL_BASE.r * sail.r, SAIL_BASE.g * sail.g, SAIL_BASE.b * sail.b))
	if flag != Color.WHITE:
		image.set_pixelv(STRIPE_PIXEL, flag)
	var texture := ImageTexture.create_from_image(image)
	for node in model.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		for i in mi.mesh.get_surface_count():
			var material := mi.get_active_material(i)
			if material is BaseMaterial3D:
				var copy := material.duplicate() as BaseMaterial3D
				copy.albedo_texture = texture
				copy.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
				# Square sails are single faces: show them from astern too.
				copy.cull_mode = BaseMaterial3D.CULL_DISABLED
				mi.set_surface_override_material(i, copy)

func _add_fx(ship: Node3D) -> IslesNavalBroadsideFx:
	var fx := IslesNavalBroadsideFx.new()
	add_child(fx)
	fx.scale = Vector3.ONE * 2.0
	return fx

func _bob(ship: Node3D, steer: float) -> void:
	var pivot := ship.get_node("Bob") as Node3D
	var phase := float(ship.get_instance_id() % 7)
	pivot.rotation.x = sin(_clock * 0.8 + phase) * 0.025
	pivot.rotation.z = sin(_clock * 0.6 + phase) * 0.035 + steer * 0.06
	pivot.position.y = sin(_clock * 1.1 + phase) * 0.14

func _muzzle(at: Vector3, dir: Vector3) -> void:
	_burst(at, Color(1.0, 0.75, 0.32), 8, 6.0, 0.22, dir, 1.4)
	# Big rolling gun smoke along the rail (the broadside's signature).
	_burst(at + dir * 1.0, Color(0.86, 0.85, 0.83, 0.8), 14, 2.6, 2.2, dir, 2.6)

func _splash(at: Vector3) -> void:
	_burst(Vector3(at.x, _water_y + 0.1, at.z), Color(0.82, 0.95, 1.0, 0.9), 16, 4.5, 0.75, Vector3.UP)

func _burst(at: Vector3, color: Color, amount: int, velocity: float, life: float, dir := Vector3.UP, size := 1.0) -> void:
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.emitting = false
	p.amount = amount
	p.lifetime = life
	p.explosiveness = 0.95
	p.direction = dir
	p.spread = 40.0
	p.initial_velocity_min = velocity * 0.5
	p.initial_velocity_max = velocity
	p.gravity = Vector3(0, -6.0 if velocity > 3.0 else 0.6, 0)
	p.scale_amount_min = (0.25 if life < 0.6 else 0.9) * size
	p.scale_amount_max = (0.5 if life < 0.6 else 1.8) * size
	var mesh := SphereMesh.new()
	mesh.radius = 0.3
	mesh.height = 0.6
	mesh.radial_segments = 6
	mesh.rings = 3
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	if color.a < 1.0:
		# Smoke and spray take the sun (lit tops, grey undersides).
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.roughness = 1.0
		mat.albedo_color = Color(color.r * 0.92, color.g * 0.92, color.b * 0.92, color.a)
	else:
		# Muzzle flashes, splinters: self-lit.
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mesh.material = mat
	p.mesh = mesh
	add_child(p)
	p.global_position = at
	p.emitting = true
	get_tree().create_timer(life + 0.5).timeout.connect(p.queue_free)

func _play(path: String, db: float, pitch := 1.0) -> void:
	for a in _audio:
		if not a.playing:
			a.stream = load(path)
			a.volume_db = db
			a.pitch_scale = pitch
			a.play()
			return

func _update_camera(delta: float, snap: bool) -> void:
	var f := forward_of(player_ship)
	var focus := player_ship.global_position + f * 10.0 + Vector3(0, 2.5, 0)
	if stage == Stage.FIGHT and enemy.visible:
		var d := enemy.global_position - player_ship.global_position
		if d.length() < 90.0:
			focus = focus.lerp(enemy.global_position + Vector3(0, 3.0, 0), 0.45)
	var wanted := player_ship.global_position - f * 24.0 + Vector3(0, 10.5, 0)
	camera.global_position = wanted if snap else camera.global_position.lerp(wanted, clampf(delta * 2.5, 0.0, 1.0))
	if _shake > 0.01:
		camera.global_position += Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * _shake * 0.25
	camera.look_at(focus, Vector3.UP)

## Test / capture hook: skip the reef run and put the privateer abeam to
## starboard at `distance` metres, on a parallel course.
func debug_engage(distance: float) -> void:
	_set_stage(Stage.FIGHT)
	_place(player_ship, Vector3(40.0, 0.0, -60.0), START_YAW + 0.25)
	var right := right_of(player_ship)
	enemy.global_position = player_ship.global_position + right * distance + forward_of(player_ship) * 4.0
	enemy.rotation.y = player_ship.rotation.y
	speed = 4.0
	_update_camera(1.0, true)

func end() -> void:
	queue_free()


## Helm overlay: hull bars and the two broadside buttons (raw touches, so a
## thumb can fire while the other steers).
class SailHud extends Control:
	var battle: SailBattle
	var _font: Font

	func _ready() -> void:
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		_font = ThemeDB.fallback_font

	func _process(_delta: float) -> void:
		queue_redraw()

	func _centre(side: String) -> Vector2:
		var view := get_viewport_rect().size
		return Vector2(view.x - 120, view.y - 130) if side == "starboard" else Vector2(view.x - 300, view.y - 92)

	func _input(event: InputEvent) -> void:
		var pressed: bool = (event is InputEventScreenTouch and event.pressed) or (event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT)
		if not pressed:
			return
		for side in ["port", "starboard"]:
			if event.position.distance_to(_centre(side)) < 78.0:
				battle.fire(side)
				get_viewport().set_input_as_handled()
				return

	func _draw() -> void:
		var view := get_viewport_rect().size
		if battle.stage != SailBattle.Stage.REEF:
			_bar(Vector2(view.x * 0.5 - 330, 22), "SILAS'S CUTTER", battle.hull / SailBattle.HULL, Color("#7fd1ff"))
			_bar(Vector2(view.x * 0.5 + 20, 22), "UTC BRIG" if battle.mission == "gull_rock" else "UTC PRIVATEER", battle.enemy_hull / battle.enemy_max_hull, Color("#e05a5a"))
		elif battle.mission == "gull_rock":
			_bar(Vector2(view.x * 0.5 - 155, 22), "CASTAWAYS %d/%d   %ds" % [battle.rescued, SailBattle.CASTAWAYS.size(), int(battle.rescue_seconds)], float(battle.rescued) / SailBattle.CASTAWAYS.size(), Color("#ffd166"))
		var sail_pct := int(round(battle.speed / SailBattle.MAX_SPEED * 100.0))
		_text("SAIL %d%%  ·  stick: up = more sail, sides = helm" % sail_pct, Vector2(24, view.y - 22), 15, Color(1, 0.92, 0.78, 0.85))
		if battle.stage != SailBattle.Stage.FIGHT:
			return
		for side in ["port", "starboard"]:
			var c := _centre(side)
			var ready: bool = battle.reload[side] <= 0.0
			var bears := battle.in_arc(side)
			var radius := 70.0
			draw_circle(c, radius, Color(0.55, 0.3, 0.1, 0.85) if ready and bears else Color(0.08, 0.06, 0.04, 0.66))
			draw_arc(c, radius, 0, TAU, 56, Color("#ffd166") if bears else Color(1, 0.9, 0.7, 0.45), 3.0)
			if not ready:
				var t: float = 1.0 - battle.reload[side] / battle.reload_time()
				draw_arc(c, radius - 8, -PI * 0.5, -PI * 0.5 + TAU * t, 48, Color(1, 0.85, 0.5, 0.9), 8.0)
			_centred("PORT" if side == "port" else "STARBOARD", c + Vector2(0, -6), 19 if side == "port" else 17, Color.WHITE if ready else Color(1, 1, 1, 0.5))
			_centred("in range" if bears else ("reloading" if not ready else "bring abeam"), c + Vector2(0, 18), 12, Color(1, 0.9, 0.75, 0.9))

	func _bar(at: Vector2, label: String, value: float, color: Color) -> void:
		draw_rect(Rect2(at, Vector2(310, 30)), Color(0.06, 0.05, 0.04, 0.72))
		draw_rect(Rect2(at + Vector2(3, 3), Vector2(304 * clampf(value, 0, 1), 24)), color.darkened(0.15))
		draw_rect(Rect2(at, Vector2(310, 30)), Color(1, 0.85, 0.55, 0.7), false, 1.5)
		_text(label, at + Vector2(10, 21), 15, Color.WHITE)

	func _text(text: String, at: Vector2, size: int, color: Color) -> void:
		draw_string_outline(_font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, 4, Color(0, 0, 0, 0.7))
		draw_string(_font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, color)

	func _centred(text: String, centre: Vector2, size: int, color: Color) -> void:
		var w := _font.get_string_size(text, HORIZONTAL_ALIGNMENT_CENTER, -1, size).x
		_text(text, centre + Vector2(-w * 0.5, size * 0.35), size, color)
