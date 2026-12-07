extends Node3D
## Client-only opening battle. No server calls. After it ends, boot's
## authenticated session is handed to the existing gameplay scene.

const SHIP_SCENE := "res://assets/external/polyhaven/dutch_ship_medium/dutch_ship_medium_1k.gltf"
const SAIL_ALBEDO := "res://assets/external/polyhaven/dutch_ship_medium/textures/dutch_ship_medium_sails_rgba_1k.png"
const SAIL_NORMAL := "res://assets/external/polyhaven/dutch_ship_medium/textures/dutch_ship_medium_sails_nor_gl_1k.jpg"
const SAIL_ARM := "res://assets/external/polyhaven/dutch_ship_medium/textures/dutch_ship_medium_sails_arm_1k.jpg"
const SAND_ALBEDO := "res://assets/external/polyhaven/coast_sand_rocks_02/coast_sand_rocks_02_diff_1k.jpg"
const SAND_NORMAL := "res://assets/external/polyhaven/coast_sand_rocks_02/coast_sand_rocks_02_nor_gl_1k.jpg"
const SAND_ROUGH := "res://assets/external/polyhaven/coast_sand_rocks_02/coast_sand_rocks_02_rough_1k.jpg"
const CLIFF_SCENE := "res://assets/external/polyhaven/coastal_cliff_01/coastal_cliff_01_1k.gltf"
const CLIFF_ALBEDO := "res://assets/external/polyhaven/coastal_cliff_01/textures/coastal_cliff_01_diff_1k.jpg"
const CLIFF_NORMAL := "res://assets/external/polyhaven/coastal_cliff_01/textures/coastal_cliff_01_nor_gl_1k.jpg"
const KENNEY := "res://assets/opening/kenney/"
## Quaternius Ultimate Modular Men (CC0): rigged, realistically proportioned
## humans with Idle/Walk/Run/Interact/Sword_Slash/Roll clips.
const UMC := "res://assets/rebuild/quaternius_umc/"
const ACTOR_MODELS := {"Captain": "Adventurer.glb"}
## Everyone but the player is a Pirate Kit pirate (free crew) or UTC marine.
const ACTOR_ROLES := {
	"CrewA": "crew_bosun", "CrewB": "crew_gunner", "CrewC": "crew_hand", "CrewD": "crew_gunner",
	"Navy": "utc_officer", "NavyB": "utc_marine",
}
const LOOPED_CLIPS := ["Idle", "Walk", "Run", "Interact", "Idle_Sword", "Idle_Neutral"]
const TENTACLE_SCENE := "res://assets/rebuild/quaternius_pirate/Enemy_Tentacle.glb"
const QPIRATE := "res://assets/rebuild/quaternius_pirate/"
const PALM_SCENE := "res://assets/rebuild/palms/grab3d-palm-tree-light.glb"
const DISPLAY_FONT := "res://assets/fonts/PirataOne-Regular.ttf"
const UI_FONT := "res://assets/fonts/IMFeENrm28P.ttf"
const FLAG_PATH := "user://opening_battle.cfg"

const AUDIO_CANNON := "res://assets/audio/cannon_boom.wav"
const AUDIO_SHANTY := "res://assets/audio/shanty_bed.ogg"
const AUDIO_BOOM := "res://assets/opening/audio/explosion.ogg"
const AUDIO_OCEAN := "res://assets/opening/audio/ocean.ogg"
const AUDIO_ROAR := "res://assets/opening/audio/roar.ogg"
const AUDIO_CHEER := "res://assets/opening/audio/cheer.ogg"
const AUDIO_SWING := "res://assets/opening/audio/swing.ogg"
const AUDIO_HIT := "res://assets/opening/audio/hit.ogg"

enum Beat { ESTABLISH, POWDER, BALL, TIMING, IMPACT, TARGET, VOLLEY, BOARDING, CHEER, RISE, SMASH, ASHORE }

var _client: Node
var _endpoint := ""
var _token := ""
var _refresh := ""
var _beat := Beat.ESTABLISH
var _clock := 0.0
var _capture := false
var _finished := false
var _storm := 0.32
# V3 sun colour/energy; the direction stays the cinematic's own back-three-
# quarter key (the V3 yaw put the sun straight behind the navy galleon and
# turned the sea into glare in the deck shots).
var _sun_rays := Vector3(0.46, -0.58, 0.34).normalized()
var _shake := 0.0
var _misses := 0
var _chose_mast := false
var _sail_speed := 1.15
var _player_hp := 5
var _player_iframes := 0.0
var _attack_cool := 0.0
var _dodge_cool := 0.0
var _stick := Vector2.ZERO
var _stick_id := -1
var _stick_origin := Vector2.ZERO
var _keys := Vector2.ZERO

var _water_mat: ShaderMaterial
var _sky_mat: ShaderMaterial
var _player_ship: Node3D
var _enemy_ship: Node3D
var _camera: Camera3D
var _camera_ready := false
var _lock_camera := false
var _player: Node3D
var _player_idle: Node3D
var _player_run: Node3D
var _player_jump: Node3D
var _deck_center := Vector3.ZERO
var _deck_half := Vector2(4.0, 2.0)
var _cannon: Node3D
var _powder: Node3D
var _ball: Node3D
var _leviathan: Node3D
var _leviathan_rise := 0.0
var _white: ColorRect
var _prompt: Label
var _powder_button: Button
var _ball_button: Button
var _fire_button: Button
var _mast_button: Button
var _hull_button: Button
var _attack_button: Button
var _dodge_button: Button
var _skip_button: Button
var _stick_base: Control
var _hp: Label
var _ashore: Label
var _ring: Control
var _soft: Texture2D
var _display_font: Font
var _ui_font: Font
var _boarders: Array[Node3D] = []
var _crew: Array[Node3D] = []

func begin_authenticated_session(endpoint: String, token: String, refresh_token: String = "") -> void:
	_endpoint = endpoint
	_token = token
	_refresh = refresh_token

func _ready() -> void:
	var session := OpeningSession.new()
	session.name = "Session"
	session.configure(_endpoint, _token)
	_client = session
	add_child(_client)
	_display_font = _load_font(DISPLAY_FONT)
	_ui_font = _load_font(UI_FONT)
	_soft = load("res://assets/opening/soft_round.png")
	_build_environment()
	_build_water()
	_build_island()
	_player_ship = _build_galleon("PlayerGalleon", true)
	_enemy_ship = _build_galleon("NavyGalleon", false)
	_enemy_ship.position = Vector3(16.0, 0.0, -14.0)
	_place_crew()
	_build_leviathan()
	_camera = Camera3D.new()
	_camera.name = "DeckCamera"
	_camera.current = true
	_camera.fov = 52.0
	_camera.near = 0.15
	_camera.far = 500.0
	add_child(_camera)
	_build_ui()
	_play_bed()
	_update_camera(1.0)

func _process(delta: float) -> void:
	if _finished:
		return
	_clock += delta
	_storm = move_toward(_storm, 0.08 if _beat >= Beat.CHEER else 0.28, delta * 0.03)
	if _sky_mat:
		_sky_mat.set_shader_parameter("storm", _storm)
	if _water_mat:
		_water_mat.set_shader_parameter("storm", _storm)
		_water_mat.set_shader_parameter("ship_a", _ship_wake(_player_ship))
		_water_mat.set_shader_parameter("ship_b", _ship_wake(_enemy_ship))
	if _beat < Beat.RISE:
		var step := Vector3(0.0, 0.0, -_sail_speed * delta)
		if _player_ship:
			_player_ship.position += step
		if _enemy_ship:
			_enemy_ship.position += step
	_shake = move_toward(_shake, 0.0, delta * 1.6)
	_update_camera(delta)
	_update_player(delta)
	_update_boarders(delta)
	_update_crew(delta)
	_update_leviathan(delta)
	_update_beat(delta)

func _update_beat(delta: float) -> void:
	match _beat:
		Beat.ESTABLISH:
			if _clock > 7.5:
				_enter_powder()
		Beat.IMPACT:
			if _clock > 4.2:
				_enter_target()
		Beat.VOLLEY:
			if _clock > 4.6:
				_enter_boarding()
		Beat.CHEER:
			if _clock > 4.0:
				_enter_rise()
		Beat.RISE:
			if _clock > 8.0:
				_enter_smash()
		Beat.SMASH:
			if _clock > 3.4:
				_enter_ashore()
		Beat.ASHORE:
			if _clock > 3.2 and not _capture:
				_finish_opening()

func _enter_powder() -> void:
	_beat = Beat.POWDER
	_clock = 0.0
	_say("Load the cannon")
	_show_buttons(_powder_button)

func _enter_ball() -> void:
	_beat = Beat.BALL
	_clock = 0.0
	_say("Now the ball")
	_powder_button.visible = false
	_show_buttons(_ball_button)
	_pulse(_ball)

func _enter_timing() -> void:
	_beat = Beat.TIMING
	_clock = 0.0
	_misses = 0
	_say("Fire as the spark meets the gold")
	_ball_button.visible = false
	_ring.visible = true
	_show_buttons(_fire_button)

func _enter_impact() -> void:
	_beat = Beat.IMPACT
	_clock = 0.0
	_ring.visible = false
	_fire_button.visible = false
	_say("Hit. She's smoking.")
	_fire_broadside(true)
	if not _capture:
		IslesArtDirection.hit_stop(get_tree())

func _enter_target() -> void:
	_beat = Beat.TARGET
	_clock = 0.0
	_say("Choose the target")
	_show_buttons(_mast_button, _hull_button)

func _enter_volley() -> void:
	_beat = Beat.VOLLEY
	_clock = 0.0
	_mast_button.visible = false
	_hull_button.visible = false
	_say("Mast in splinters." if _chose_mast else "Hull staved in.")
	_fire_broadside(false)

func _enter_boarding() -> void:
	_beat = Beat.BOARDING
	_clock = 0.0
	_say("They're swinging aboard. Fight.")
	var count := 2 if _chose_mast else 3
	var hp := 4 if _chose_mast else 3
	for i in count:
		_spawn_boarder(i, hp)
	_attack_button.visible = true
	_dodge_button.visible = true
	_stick_base.visible = true
	_hp.visible = true
	_refresh_hp()

func _enter_cheer() -> void:
	_beat = Beat.CHEER
	_clock = 0.0
	_attack_button.visible = false
	_dodge_button.visible = false
	_stick_base.visible = false
	_stick = Vector2.ZERO
	_say("The crew cheers")
	_play(AUDIO_CHEER, -6.0)
	_burst(_player.global_position + Vector3(0, 2.2, 0), Color(1.0, 0.86, 0.45), 18, Vector3(0, 1.2, 0), 3.0, 0.35, 1.2)

func _enter_rise() -> void:
	_beat = Beat.RISE
	_clock = 0.0
	_say("")
	_sail_speed = 0.0
	if _water_mat:
		_water_mat.set_shader_parameter("deep_color", Color(0.02, 0.12, 0.18))
	# Tentacles erupt around both galleons (between them), not off in the distance.
	if _leviathan and _player_ship and _enemy_ship:
		var mid := (_player_ship.global_position + _enemy_ship.global_position) * 0.5
		_leviathan.global_position = Vector3(mid.x, _leviathan.global_position.y, mid.z)
	_play(AUDIO_ROAR, -4.0)
	_shake = 0.85

func _enter_smash() -> void:
	_beat = Beat.SMASH
	_clock = 0.0
	_play(AUDIO_BOOM, -2.0)
	_shake = 1.3
	_pitch_ship(_player_ship, 18.0)
	_pitch_ship(_enemy_ship, -16.0)
	if _player_ship:
		_burst(_player_ship.global_position + Vector3(0, 2, 0), Color(0.75, 0.9, 1.0), 36, Vector3(0, -3, 0), 8.0, 0.8, 1.6)
	if _enemy_ship:
		_burst(_enemy_ship.global_position + Vector3(0, 3, 0), Color(0.55, 0.4, 0.28), 28, Vector3(0, 2, 0), 7.0, 0.55, 1.5)

func _enter_ashore() -> void:
	_beat = Beat.ASHORE
	_clock = 0.0
	_say("")
	_prompt.visible = false
	if _white:
		_white.visible = true
		var tween := create_tween()
		tween.tween_property(_white, "color:a", 1.0, 1.1)
	if _ashore:
		_ashore.visible = true
		_ashore.modulate.a = 0.0
		var tween := create_tween()
		tween.tween_interval(0.7)
		tween.tween_property(_ashore, "modulate:a", 1.0, 0.6)

func _finish_opening() -> void:
	if _finished or _capture:
		return
	_finished = true
	var cfg := ConfigFile.new()
	cfg.set_value("opening", "completed", true)
	cfg.save(FLAG_PATH)
	var packed = load("res://gameplay/survival/survival_island.tscn")
	if packed == null:
		return
	var gameplay = packed.instantiate()
	gameplay.begin_authenticated_session(_endpoint, _token, _refresh)
	get_tree().root.add_child(gameplay)
	get_tree().current_scene = gameplay
	queue_free()

func _on_skip() -> void:
	_finish_opening()

func _on_powder() -> void:
	if _beat != Beat.POWDER:
		return
	_play(AUDIO_HIT, -8.0)
	_enter_ball()

func _on_ball() -> void:
	if _beat != Beat.BALL:
		return
	_play(AUDIO_HIT, -10.0)
	_enter_timing()

func _on_fire() -> void:
	if _beat != Beat.TIMING:
		return
	var ring := _ring as TimingRing
	var hit := ring != null and ring.in_zone()
	if not hit:
		_misses += 1
		_say("The shot fell short. Watch the gold.")
		_splash_miss()
		if _misses < 2:
			return
	_enter_impact()

func _on_mast() -> void:
	if _beat != Beat.TARGET:
		return
	_chose_mast = true
	_enter_volley()

func _on_hull() -> void:
	if _beat != Beat.TARGET:
		return
	_chose_mast = false
	_enter_volley()

func _on_attack() -> void:
	if _beat != Beat.BOARDING or _attack_cool > 0.0 or _player == null:
		return
	_attack_cool = 0.48
	_play(AUDIO_SWING, -4.0)
	_player.rotation.y = _player.rotation.y
	var lunge := _player.transform.basis.x * 0.45
	_player.position += lunge
	_clamp_player()
	for boarder in _boarders:
		if not is_instance_valid(boarder) or not boarder.visible:
			continue
		if _player.global_position.distance_to(boarder.global_position) < 1.7:
			boarder.set_meta("hp", int(boarder.get_meta("hp")) - 1)
			boarder.set_meta("stagger", 0.35)
			_play(AUDIO_HIT, -6.0)
			_burst(boarder.global_position + Vector3(0, 1.1, 0), Color(0.95, 0.82, 0.55), 8, Vector3(0, 0.4, 0), 2.4, 0.18, 0.4)
			_flash_actor(boarder)

func _on_dodge() -> void:
	if _beat != Beat.BOARDING or _dodge_cool > 0.0 or _player == null:
		return
	_dodge_cool = 0.85
	_player_iframes = 0.45
	_show_pose("jump")
	var away := Vector3(_stick.x, 0, _stick.y)
	if away.length() < 0.2:
		away = -_player.transform.basis.x
	_player.position += away.normalized() * 1.35
	_clamp_player()

func _fire_broadside(player_shot: bool) -> void:
	_play(AUDIO_CANNON, -1.5)
	_shake = 0.7 if player_shot else 0.45
	var from := _cannon.global_position if _cannon else _player_ship.global_position + Vector3(0, 4, 0)
	var target := _enemy_ship.global_position + Vector3(0, 4.5, 0) if player_shot else _player_ship.global_position + Vector3(0, 4.2, 0)
	_muzzle(from)
	_burst(from, Color(1.0, 0.78, 0.35), 16, Vector3(0, 0.6, 0), 4.0, 0.45, 0.35)
	_burst(from, Color(0.55, 0.55, 0.55, 0.8), 22, Vector3(0, 1.4, 0), 2.2, 1.1, 1.8)
	_burst(target, Color(0.45, 0.28, 0.14), 26, Vector3(0, 2.0, 0), 5.5, 0.4, 1.3)
	_burst(target + Vector3(0, -1.5, 0), Color(0.7, 0.9, 1.0), 18, Vector3(0, -1, 0), 3.0, 0.55, 0.9)
	_play(AUDIO_BOOM, -3.0)
	if not player_shot and _enemy_ship:
		var tween := create_tween()
		var listed := _enemy_ship.rotation_degrees.z + (-8.0 if _chose_mast else 6.0)
		tween.tween_property(_enemy_ship, "rotation_degrees:z", listed, 1.2)

func _splash_miss() -> void:
	if _enemy_ship == null:
		return
	var at := _enemy_ship.global_position + Vector3(4.0, 0.4, -6.0)
	_burst(at, Color(0.75, 0.95, 1.0), 20, Vector3(0, 2.5, 0), 4.0, 0.5, 0.8)
	_play(AUDIO_HIT, -8.0)

func _update_player(delta: float) -> void:
	_attack_cool = maxf(_attack_cool - delta, 0.0)
	_dodge_cool = maxf(_dodge_cool - delta, 0.0)
	_player_iframes = maxf(_player_iframes - delta, 0.0)
	if _beat != Beat.BOARDING or _player == null:
		_show_pose("idle")
		return
	var wish := Vector3(_keys.x + _stick.x, 0.0, _keys.y + _stick.y)
	if wish.length() > 1.0:
		wish = wish.normalized()
	if _attack_cool > 0.12:
		_show_pose("attack")
	elif _dodge_cool > 0.55:
		_show_pose("jump")
	elif wish.length() > 0.15:
		_show_pose("run")
		_player.position += wish * 4.2 * delta
		_clamp_player()
		_player.rotation.y = lerp_angle(_player.rotation.y, atan2(-wish.x, -wish.z), 1.0 - exp(-10.0 * delta))
	else:
		_show_pose("idle")

func _clamp_player() -> void:
	_player.position.x = clampf(_player.position.x, _deck_center.x - _deck_half.x, _deck_center.x + _deck_half.x)
	_player.position.z = clampf(_player.position.z, _deck_center.z - _deck_half.y, _deck_center.z + _deck_half.y)
	_player.position.y = _deck_center.y

func _update_boarders(delta: float) -> void:
	if _beat != Beat.BOARDING or _player == null:
		return
	var alive := 0
	for boarder in _boarders:
		if not is_instance_valid(boarder) or not boarder.visible:
			continue
		var hp := int(boarder.get_meta("hp"))
		if hp <= 0:
			boarder.visible = false
			_burst(boarder.global_position, Color(0.9, 0.8, 0.6), 10, Vector3(0, 1, 0), 2.0, 0.25, 0.6)
			continue
		alive += 1
		var swing := float(boarder.get_meta("swing"))
		swing = maxf(swing - delta, 0.0)
		boarder.set_meta("swing", swing)
		if swing > 0.0:
			var from: Vector3 = boarder.get_meta("from")
			var to: Vector3 = boarder.get_meta("to")
			var t := 1.0 - swing / 1.35
			var arc := from.lerp(to, t) + Vector3(0, sin(t * PI) * 3.2, 0)
			boarder.global_position = arc
			continue
		var stagger := float(boarder.get_meta("stagger"))
		if stagger > 0.0:
			boarder.set_meta("stagger", stagger - delta)
			boarder.rotation.z = sin(stagger * 30.0) * 0.4
			continue
		boarder.rotation.z = 0.0
		var flat := _player.global_position
		flat.y = boarder.global_position.y
		var offset := flat - boarder.global_position
		if offset.length() > 1.35:
			_actor_clip(boarder, "Run")
			boarder.rotation.y = atan2(offset.x, offset.z)
			boarder.global_position += offset.normalized() * 2.1 * delta
			boarder.global_position.y = _player.global_position.y
		else:
			var cool := float(boarder.get_meta("cool")) - delta
			var rig := _find_player(boarder)
			if rig == null or rig.current_animation != "Sword_Slash" or not rig.is_playing():
				_actor_clip(boarder, "Idle_Sword")
			if cool <= 0.0 and _player_iframes <= 0.0:
				_actor_clip(boarder, "Sword_Slash")
				_player_hp -= 1
				_refresh_hp()
				_shake = 0.35
				_play(AUDIO_HIT, -5.0)
				_flash_actor(_player)
				cool = 1.15
				if _player_hp <= 0:
					_player_hp = 5
					_player_iframes = 1.2
					_say("The crew pulls you up")
					_refresh_hp()
			boarder.set_meta("cool", cool)
	if alive == 0 and _clock > 1.2 and _boarders.size() > 0:
		_enter_cheer()

func _update_camera(_delta: float) -> void:
	if _lock_camera or _camera == null or _player == null or _player_ship == null:
		return
	# basis.x runs stern-ward on this hull, so the deck camera sits aft of the captain.
	var aft := _player_ship.global_transform.basis.x
	var side := _player_ship.global_transform.basis.z
	var focus := _player.global_position + Vector3(0, 1.5, 0) - aft * 4.0
	if _enemy_ship and _beat < Beat.RISE:
		focus = focus.lerp(_enemy_ship.global_position + Vector3(0, 5.0, 0), 0.7)
	# Sit inboard of the shrouds (not out at the rail) so rigging frames the
	# shot instead of cross-hatching it.
	var wanted := _player.global_position + aft * 2.8 + side * 0.9 + Vector3(0, 2.1, 0)
	if _beat >= Beat.RISE:
		wanted = _player.global_position + aft * 10.0 + side * 4.0 + Vector3(0, 7.0, 0)
		if _leviathan:
			focus = _leviathan.global_position + Vector3(0, 9.0, 0)
	if not _camera_ready:
		_camera.global_position = wanted
		_camera_ready = true
	else:
		_camera.global_position = _camera.global_position.lerp(wanted, 0.08 if _beat >= Beat.RISE else 0.18)
	if _shake > 0.01:
		var jitter := Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * _shake * 0.18
		_camera.global_position += jitter
	_camera.look_at(focus, Vector3.UP)

func _update_leviathan(delta: float) -> void:
	if _leviathan == null or _beat < Beat.RISE:
		return
	_leviathan_rise = move_toward(_leviathan_rise, 1.0 if _beat == Beat.RISE or _beat == Beat.SMASH else 0.7, delta * 0.22)
	_leviathan.position.y = lerpf(-20.0, -1.5, _leviathan_rise)
	for pivot in _leviathan.get_children():
		var phase := float(pivot.get_meta("phase", 0.0))
		var t := _clock * 0.9 + phase
		# Slow writhing sway, each limb out of phase.
		pivot.rotation.x = sin(t) * 0.22
		pivot.rotation.z = cos(t * 0.8) * 0.18

func _build_environment() -> void:
	var world := WorldEnvironment.new()
	world.name = "World"
	var env := Environment.new()
	_sky_mat = ShaderMaterial.new()
	_sky_mat.shader = load("res://shaders/opening_sky.gdshader")
	_sky_mat.set_shader_parameter("storm", _storm)
	_sky_mat.set_shader_parameter("sun_direction", -_sun_rays)
	var sky := Sky.new()
	sky.sky_material = _sky_mat
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.85
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.08
	env.adjustment_enabled = true
	env.adjustment_saturation = 1.04
	env.adjustment_contrast = 1.06
	env.adjustment_brightness = 1.03
	env.glow_enabled = true
	env.glow_intensity = 0.18
	env.glow_strength = 0.7
	env.glow_bloom = 0.1
	env.glow_hdr_threshold = 0.95
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_DEPTH
	env.fog_light_color = Color(0.72, 0.86, 0.95)
	env.fog_density = 0.001
	env.fog_sky_affect = 0.12
	env.fog_depth_begin = 70.0
	env.fog_depth_end = 340.0
	env.fog_depth_curve = 1.2
	env.tonemap_exposure = 0.98
	world.environment = env
	add_child(world)
	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	sun.basis = Basis.looking_at(_sun_rays, Vector3.UP)
	sun.light_color = IslesArtDirection.SUN_COLOR
	sun.light_energy = IslesArtDirection.SUN_ENERGY
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.directional_shadow_max_distance = 160.0
	sun.shadow_bias = 0.08
	sun.light_angular_distance = 0.6
	add_child(sun)
	var fill := DirectionalLight3D.new()
	fill.name = "Fill"
	fill.basis = Basis.looking_at(Vector3(-0.5, -0.35, -0.4), Vector3.UP)
	fill.light_color = Color(0.55, 0.75, 1.0)
	fill.light_energy = 0.28
	fill.shadow_enabled = false
	add_child(fill)

func _build_water() -> void:
	var mesh_node := MeshInstance3D.new()
	mesh_node.name = "Ocean"
	var plane := PlaneMesh.new()
	plane.size = Vector2(560, 560)
	plane.subdivide_width = 80
	plane.subdivide_depth = 80
	mesh_node.mesh = plane
	_water_mat = ShaderMaterial.new()
	_water_mat.shader = load("res://shaders/opening_water.gdshader")
	_water_mat.set_shader_parameter("sun_dir", -_sun_rays)
	_water_mat.set_shader_parameter("storm", _storm)
	mesh_node.material_override = _water_mat
	mesh_node.position = Vector3(0, 0, -40)
	add_child(mesh_node)

func _build_island() -> void:
	var island := Node3D.new()
	island.name = "Island"
	island.position = Vector3(-18, 0, -62)
	add_child(island)
	var sand := MeshInstance3D.new()
	var disc := PlaneMesh.new()
	disc.size = Vector2(78, 54)
	disc.subdivide_width = 8
	disc.subdivide_depth = 8
	sand.mesh = disc
	var ground := ShaderMaterial.new()
	ground.shader = load("res://shaders/opening_ground.gdshader")
	ground.set_shader_parameter("albedo_tex", load(SAND_ALBEDO))
	ground.set_shader_parameter("normal_tex", load(SAND_NORMAL))
	ground.set_shader_parameter("rough_tex", load(SAND_ROUGH))
	ground.set_shader_parameter("uv_scale", 10.0)
	sand.material_override = ground
	sand.position = Vector3(0, 0.55, 0)
	island.add_child(sand)
	_place_model(island, CLIFF_SCENE, "Cliff", Vector3(-6, 0.2, 8), Vector3(0, 0.4, 0), 1.05)
	# Real CC0 palms (Grab3D) along the beach instead of toy Kenney props;
	# no procedural volcano cone or waterfall sheet.
	for spot in [Vector3(10, 0.55, -6), Vector3(16, 0.55, 2), Vector3(-16, 0.55, -8), Vector3(4, 0.55, -10), Vector3(22, 0.55, -2), Vector3(-9, 0.55, -12), Vector3(13, 0.55, 8)]:
		var palm := _place_model(island, PALM_SCENE, "Palm", spot, Vector3(0, randf() * TAU, 0), 1.0)
		palm.scale = Vector3.ONE * randf_range(1.2, 1.55)

func _build_galleon(node_name: String, player_side: bool) -> Node3D:
	var ship := Node3D.new()
	ship.name = node_name
	ship.rotation.y = -PI * 0.5
	add_child(ship)
	var packed = load(SHIP_SCENE)
	if packed != null:
		var model = packed.instantiate()
		model.name = "Hull"
		ship.add_child(model)
		_dress_sails(model)
	var deck := _measure_deck(ship)
	_deck_center = deck["center"]
	if player_side:
		_deck_half = deck["half"]
	var cannon := _fit_height(_place_model(ship, QPIRATE + "Prop_Cannon.glb", "Cannon", _deck_center + Vector3(1.4, 0.0, 1.7), Vector3(0, PI * 0.5, 0), 1.0), 0.75)
	var powder := _fit_height(_place_model(ship, QPIRATE + "Prop_Barrel.glb", "Powder", _deck_center + Vector3(-0.2, 0.0, 1.15), Vector3.ZERO, 1.0), 0.8)
	var ball := _place_model(ship, KENNEY + "cannon-ball.glb", "Ball", _deck_center + Vector3(0.45, 0.15, 1.15), Vector3.ZERO, 0.55)
	if player_side:
		_cannon = cannon
		_powder = powder
		_ball = ball
	_fit_height(_place_model(ship, QPIRATE + "Prop_Barrel.glb", "Barrel", _deck_center + Vector3(2.2, 0.0, -1.15), Vector3(0, 0.4, 0), 1.0), 0.8)
	_place_model(ship, KENNEY + "chest.glb", "Chest", _deck_center + Vector3(-2.4, 0.0, -0.9), Vector3(0, 0.8, 0), 0.55)
	_dress_flags(ship)
	if player_side:
		_player = _make_actor(ship, "Captain", _deck_center + Vector3(2.4, 0.0, -0.15))
	return ship

func _place_crew() -> void:
	if _player_ship:
		var player_deck := _measure_deck(_player_ship)
		_deck_center = player_deck["center"]
		_deck_half = player_deck["half"]
		# Each sailor walks a short deck route and then works a station
		# (hauling lines, hefting shot) before heading back: the deck is alive.
		_add_worker(_player_ship, "CrewA", _deck_center + Vector3(1.8, 0.0, -0.8), _deck_center + Vector3(-0.8, 0.0, -1.0), "Interact")
		_add_worker(_player_ship, "CrewB", _deck_center + Vector3(-1.6, 0.0, 0.9), _deck_center + Vector3(-3.0, 0.0, 0.4), "Interact")
		_add_worker(_player_ship, "CrewC", _deck_center + Vector3(0.6, 0.0, 1.3), _deck_center + Vector3(3.0, 0.0, 1.0), "Idle_Sword")
		_add_worker(_player_ship, "CrewD", _deck_center + Vector3(-2.6, 0.0, -0.6), _deck_center + Vector3(-0.4, 0.0, 0.2), "Interact")
	if _enemy_ship:
		var navy_deck := _measure_deck(_enemy_ship)
		var navy_center: Vector3 = navy_deck["center"]
		_add_worker(_enemy_ship, "Navy", navy_center + Vector3(0.4, 0.0, 0.2), navy_center + Vector3(2.4, 0.0, 0.4), "Idle_Sword")
		_add_worker(_enemy_ship, "NavyB", navy_center + Vector3(-1.6, 0.0, -0.4), navy_center + Vector3(-0.2, 0.0, -1.0), "Interact")

func _add_worker(ship: Node3D, actor_name: String, start: Vector3, station: Vector3, work_clip: String) -> void:
	var actor := _make_actor(ship, actor_name, start)
	actor.set_meta("a", actor.position)
	actor.set_meta("b", Vector3(station.x, actor.position.y, station.z))
	actor.set_meta("work_clip", work_clip)
	actor.set_meta("leg", 0)
	actor.set_meta("timer", randf_range(0.5, 2.5))
	_crew.append(actor)

func _update_crew(delta: float) -> void:
	for actor in _crew:
		if not is_instance_valid(actor) or not actor.has_meta("a"):
			continue
		var timer := float(actor.get_meta("timer")) - delta
		var leg := int(actor.get_meta("leg"))
		var target: Vector3 = actor.get_meta("b") if leg == 0 else actor.get_meta("a")
		if timer > 0.0:
			# Working (or resting) at the current end of the route.
			actor.set_meta("timer", timer)
			_actor_clip(actor, actor.get_meta("work_clip") if leg == 1 else "Idle")
			continue
		var offset := target - actor.position
		offset.y = 0.0
		if offset.length() < 0.08:
			actor.set_meta("leg", 1 - leg)
			actor.set_meta("timer", randf_range(2.5, 4.5) if leg == 0 else randf_range(1.0, 2.0))
			continue
		var step := offset.normalized() * minf(1.15 * delta, offset.length())
		actor.position += step
		actor.rotation.y = lerp_angle(actor.rotation.y, atan2(offset.x, offset.z), 1.0 - exp(-8.0 * delta))
		_actor_clip(actor, "Walk")

func _actor_clip(actor: Node, clip: String) -> void:
	var player := _find_player(actor)
	if player and player.has_animation(clip) and player.current_animation != clip:
		player.play(clip, 0.25)

func _make_actor(parent: Node, actor_name: String, at: Vector3) -> Node3D:
	var actor := Node3D.new()
	actor.name = actor_name
	parent.add_child(actor)
	actor.position = at
	var rig := _instance_rig(actor_name)
	if rig:
		rig.name = "Rig"
		actor.add_child(rig)
		IslesArtDirection.apply(rig, -_sun_rays)
		IslesLook.add_outline(rig)
	_fit_actor(actor, 1.72)
	if actor_name == "Captain":
		_add_blade(actor)
	return actor

func _instance_rig(actor_name: String = "") -> Node3D:
	if ACTOR_ROLES.has(actor_name):
		var pirate := IslesPirateCast.spawn(ACTOR_ROLES[actor_name])
		if pirate:
			pirate.scale = Vector3.ONE
			return pirate
	var file: String = ACTOR_MODELS.get(actor_name, "Adventurer.glb")
	var packed = load(UMC + file)
	if packed == null:
		return null
	var node = packed.instantiate()
	if not (node is Node3D):
		return null
	var player := _find_player(node)
	if player:
		for clip in LOOPED_CLIPS:
			if player.has_animation(clip):
				player.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
		if player.has_animation("Idle"):
			player.play("Idle")
			# De-sync idles so the crew never breathes in unison.
			player.seek(randf() * player.current_animation_length, true)
	return node

func _copy_longest_anim(library: AnimationLibrary, path: String, alias: String) -> void:
	var packed = load(path)
	if packed == null:
		return
	var temp = packed.instantiate()
	var source := temp.find_child("AnimationPlayer", true, false) as AnimationPlayer
	var best: Animation = null
	var best_length := -1.0
	if source:
		for anim_name in source.get_animation_list():
			var anim := source.get_animation(anim_name)
			if anim != null and anim.length >= best_length:
				best = anim
				best_length = anim.length
	if best != null:
		library.add_animation(alias, best.duplicate())
	temp.free()

func _fit_actor(actor: Node3D, meters: float) -> void:
	var box := _merged_aabb(actor)
	if box.size.y < 0.05:
		return
	var deck_y := actor.global_position.y
	actor.scale = Vector3.ONE * (meters / box.size.y)
	var fitted := _merged_aabb(actor)
	actor.global_position.y += deck_y - fitted.position.y

func _paint_actor(actor: Node3D, tint: Color) -> void:
	# Keep each UMC surface's own colours; tint per surface so uniforms read
	# (navy boarders in blue) without flattening skin, cloth and hair.
	for mesh in _meshes(actor):
		var instance := mesh as MeshInstance3D
		if instance == null:
			continue
		for i in instance.get_surface_override_material_count():
			var source := instance.get_active_material(i)
			if source == null:
				continue
			var mat := source.duplicate() as Material
			IslesArtDirection.set_color(mat, IslesArtDirection.get_color(source) * tint)
			instance.set_surface_override_material(i, mat)

func _add_blade(actor: Node3D) -> void:
	var blade := MeshInstance3D.new()
	blade.name = "Cutlass"
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var tip := Vector3(0.05, 0.85, 0.42)
	var hilt := Vector3(0.0, 0.95, 0.02)
	var edge := Vector3(0.08, 0.9, 0.22)
	st.set_color(Color(0.72, 0.76, 0.8))
	st.add_vertex(hilt)
	st.add_vertex(edge)
	st.add_vertex(tip)
	st.add_vertex(hilt)
	st.add_vertex(tip)
	st.add_vertex(edge + Vector3(-0.05, 0, 0.02))
	st.generate_normals()
	blade.mesh = st.commit()
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.78, 0.82, 0.86)
	mat.metallic = 0.85
	mat.roughness = 0.28
	blade.material_override = mat
	blade.position = Vector3(0.15, 0.15, 0.05)
	actor.add_child(blade)

func _dress_sails(model: Node) -> void:
	var shader = load("res://shaders/opening_sail.gdshader")
	if shader == null:
		return
	for mesh in _meshes(model):
		if not ("sail" in mesh.name.to_lower()):
			continue
		var mat := ShaderMaterial.new()
		mat.shader = shader
		mat.set_shader_parameter("albedo_tex", load(SAIL_ALBEDO))
		mat.set_shader_parameter("normal_tex", load(SAIL_NORMAL))
		mat.set_shader_parameter("arm_tex", load(SAIL_ARM))
		mesh.material_override = mat

func _dress_flags(ship: Node) -> void:
	var shader = load("res://shaders/opening_cloth.gdshader")
	if shader == null:
		return
	for mesh in _meshes(ship):
		if not _under_named(mesh, "Flag"):
			continue
		var existing := mesh.get_active_material(0)
		var tex: Texture2D = null
		if existing is BaseMaterial3D:
			tex = (existing as BaseMaterial3D).albedo_texture
		if tex == null:
			continue
		var mat := ShaderMaterial.new()
		mat.shader = shader
		mat.set_shader_parameter("albedo_tex", tex)
		mesh.set_surface_override_material(0, mat)

func _build_leviathan() -> void:
	# The Leviathan is a ring of giant CC0 Quaternius tentacles bursting up
	# around the galleon (the hull itself stays the focus), not a generated tube.
	_leviathan = Node3D.new()
	_leviathan.name = "Leviathan"
	_leviathan.position = Vector3(8, -16, -18)
	add_child(_leviathan)
	var packed = load(TENTACLE_SCENE)
	if packed == null:
		return
	var skin := StandardMaterial3D.new()
	skin.albedo_color = Color(0.3, 0.5, 0.47)
	skin.roughness = 0.38
	skin.metallic = 0.1
	skin.rim_enabled = true
	skin.rim = 0.35
	for i in 6:
		var angle := TAU * float(i) / 6.0 + 0.3
		var radius := 7.5 + float(i % 2) * 3.0
		var pivot := Node3D.new()
		pivot.name = "Tentacle%d" % i
		pivot.position = Vector3(cos(angle) * radius, 0.0, sin(angle) * radius)
		pivot.rotation.y = -angle + PI * 0.5
		pivot.set_meta("phase", float(i) * 1.1)
		_leviathan.add_child(pivot)
		var model: Node3D = packed.instantiate()
		pivot.add_child(model)
		var box := _merged_local_aabb(model)
		var height := 14.0 + float(i % 3) * 3.0
		if box.size.y > 0.01:
			model.scale = Vector3.ONE * (height / box.size.y)
			model.position.y = -box.position.y * model.scale.y
		for mesh in _meshes(model):
			if mesh is MeshInstance3D:
				(mesh as MeshInstance3D).material_override = skin
		IslesArtDirection.apply(model, -_sun_rays)

func _build_ui() -> void:
	var layer := CanvasLayer.new()
	layer.name = "Interface"
	add_child(layer)
	_prompt = Label.new()
	_prompt.name = "Prompt"
	_prompt.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_prompt.offset_left = -420
	_prompt.offset_top = 28
	_prompt.offset_right = 420
	_prompt.offset_bottom = 110
	_prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_prompt.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_style_label(_prompt, 40, true)
	_prompt.text = "Hold the deck"
	layer.add_child(_prompt)
	_skip_button = _wood_button("Skip intro", "SkipIntro")
	_skip_button.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_skip_button.offset_left = -210
	_skip_button.offset_top = 18
	_skip_button.offset_right = -16
	_skip_button.offset_bottom = 74
	_skip_button.pressed.connect(_on_skip)
	layer.add_child(_skip_button)
	_powder_button = _action_button("Powder", _on_powder)
	_ball_button = _action_button("Cannonball", _on_ball)
	_fire_button = _action_button("Fire", _on_fire)
	_mast_button = _action_button("Mast  ·  slow them", _on_mast)
	_hull_button = _action_button("Hull  ·  smash them", _on_hull)
	_attack_button = _action_button("Attack", _on_attack)
	_dodge_button = _action_button("Dodge", _on_dodge)
	_layout_actions()
	for button in [_powder_button, _ball_button, _fire_button, _mast_button, _hull_button, _attack_button, _dodge_button]:
		button.visible = false
		layer.add_child(button)
	_ring = TimingRing.new()
	_ring.name = "TimingRing"
	_ring.set_anchors_preset(Control.PRESET_CENTER)
	_ring.offset_left = -90
	_ring.offset_top = -40
	_ring.offset_right = 90
	_ring.offset_bottom = 140
	_ring.visible = false
	layer.add_child(_ring)
	_stick_base = Control.new()
	_stick_base.name = "Stick"
	_stick_base.visible = false
	_stick_base.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_stick_base.offset_left = 28
	_stick_base.offset_top = -210
	_stick_base.offset_right = 188
	_stick_base.offset_bottom = -50
	_stick_base.draw.connect(_draw_stick)
	layer.add_child(_stick_base)
	_hp = Label.new()
	_hp.visible = false
	_hp.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_hp.offset_left = 20
	_hp.offset_top = 18
	_hp.offset_right = 280
	_hp.offset_bottom = 70
	_style_label(_hp, 28, false)
	layer.add_child(_hp)
	_white = ColorRect.new()
	_white.color = Color(1, 0.97, 0.92, 0)
	_white.set_anchors_preset(Control.PRESET_FULL_RECT)
	_white.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_white.visible = false
	layer.add_child(_white)
	_ashore = Label.new()
	_ashore.text = "Washed ashore..."
	_ashore.visible = false
	_ashore.set_anchors_preset(Control.PRESET_CENTER)
	_ashore.offset_left = -360
	_ashore.offset_top = -40
	_ashore.offset_right = 360
	_ashore.offset_bottom = 40
	_ashore.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_style_label(_ashore, 54, true)
	layer.add_child(_ashore)

func _layout_actions() -> void:
	var wide := [_mast_button, _hull_button]
	_powder_button.offset_left = -150
	_powder_button.offset_right = 150
	_ball_button.offset_left = -170
	_ball_button.offset_right = 170
	_fire_button.offset_left = -130
	_fire_button.offset_right = 130
	_mast_button.offset_left = -430
	_mast_button.offset_right = -20
	_hull_button.offset_left = 20
	_hull_button.offset_right = 430
	_attack_button.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_attack_button.offset_left = -230
	_attack_button.offset_top = -200
	_attack_button.offset_right = -28
	_attack_button.offset_bottom = -120
	_dodge_button.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_dodge_button.offset_left = -230
	_dodge_button.offset_top = -108
	_dodge_button.offset_right = -28
	_dodge_button.offset_bottom = -28
	for button in [_powder_button, _ball_button, _fire_button]:
		button.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
		button.offset_top = -120
		button.offset_bottom = -36
	for button in wide:
		button.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
		button.offset_top = -130
		button.offset_bottom = -36

func _wood_button(text: String, node_name: String) -> Button:
	var button := Button.new()
	button.name = node_name
	button.text = text
	button.focus_mode = Control.FOCUS_ALL
	if _ui_font:
		button.add_theme_font_override("font", _ui_font)
	button.add_theme_font_size_override("font_size", 22)
	button.add_theme_color_override("font_color", Color(0.98, 0.9, 0.7))
	var fill := Color(0.33, 0.16, 0.06)
	var edge := Color(0.9, 0.72, 0.32)
	for state in ["normal", "hover", "pressed", "focus"]:
		var box := StyleBoxFlat.new()
		box.bg_color = fill.lightened(0.08) if state == "hover" else fill
		box.border_color = edge
		box.set_border_width_all(3 if state == "focus" else 2)
		box.set_corner_radius_all(8)
		box.content_margin_left = 12
		box.content_margin_right = 12
		box.content_margin_top = 8
		box.content_margin_bottom = 8
		button.add_theme_stylebox_override(state, box)
	return button

func _action_button(text: String, handler: Callable) -> Button:
	var button := _wood_button(text, text.split(" ")[0])
	button.add_theme_font_size_override("font_size", 30)
	button.custom_minimum_size = Vector2(180, 72)
	button.pressed.connect(handler)
	return button

func _style_label(label: Label, size: int, display: bool) -> void:
	var font := _display_font if display else _ui_font
	if font:
		label.add_theme_font_override("font", font)
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", Color(1.0, 0.93, 0.75))
	label.add_theme_color_override("font_outline_color", Color(0.16, 0.06, 0.02))
	label.add_theme_constant_override("outline_size", 10)

func _say(text: String) -> void:
	if _prompt:
		_prompt.text = text
		_prompt.visible = not text.is_empty()

func _show_buttons(a: Button, b: Button = null) -> void:
	a.visible = true
	if b:
		b.visible = true

func _refresh_hp() -> void:
	if _hp:
		_hp.text = "Grit  %d" % _player_hp

func _draw_stick() -> void:
	if _stick_base == null:
		return
	var c := _stick_base.size * 0.5
	_stick_base.draw_circle(c, 62, Color(0.12, 0.06, 0.03, 0.45))
	_stick_base.draw_arc(c, 62, 0, TAU, 40, Color(0.9, 0.72, 0.32, 0.9), 3.0)
	_stick_base.draw_circle(c + _stick * 36.0, 24, Color(0.95, 0.82, 0.45, 0.95))

func _show_pose(which: String) -> void:
	if _player == null:
		return
	var player := _find_player(_player)
	if player == null:
		return
	var clip := "Idle"
	if which == "run":
		clip = "Run"
	elif which == "jump":
		clip = "Roll"
	elif which == "attack":
		clip = "Sword_Slash"
	if player.has_animation(clip) and player.current_animation != clip:
		player.play(clip)

func _play_bed() -> void:
	_loop_player("Ocean", AUDIO_OCEAN, -12.0)
	_loop_player("Shanty", AUDIO_SHANTY, -16.0)

func _loop_player(node_name: String, path: String, db: float) -> void:
	var stream := _looping(path)
	if stream == null:
		return
	var player := AudioStreamPlayer.new()
	player.name = node_name
	player.stream = stream
	player.volume_db = db
	player.autoplay = true
	add_child(player)

func _looping(path: String) -> AudioStream:
	var loaded = load(path)
	if loaded is AudioStreamOggVorbis:
		var loop := (loaded as AudioStreamOggVorbis).duplicate() as AudioStreamOggVorbis
		if loop == null:
			return loaded
		loop.loop = true
		return loop
	if loaded is AudioStreamWAV:
		var loop := (loaded as AudioStreamWAV).duplicate() as AudioStreamWAV
		if loop == null:
			return loaded
		loop.loop_mode = AudioStreamWAV.LOOP_FORWARD
		loop.loop_begin = 0
		loop.loop_end = maxi(int(round(loop.get_length() * float(loop.mix_rate))), 1)
		return loop
	return null

func _play(path: String, db: float) -> void:
	var loaded = load(path)
	if not (loaded is AudioStream):
		return
	var player := AudioStreamPlayer.new()
	player.stream = loaded
	player.volume_db = db
	add_child(player)
	player.finished.connect(player.queue_free)
	player.play()

func _muzzle(at: Vector3) -> void:
	var light := OmniLight3D.new()
	light.global_position = at
	light.light_color = Color(1.0, 0.72, 0.32)
	light.light_energy = 8.0
	light.omni_range = 14.0
	light.shadow_enabled = false
	add_child(light)
	var tween := create_tween()
	tween.tween_property(light, "light_energy", 0.0, 0.18)
	tween.finished.connect(light.queue_free)

func _burst(at: Vector3, color: Color, amount: int, gravity: Vector3, speed: float, size: float, life: float) -> void:
	var particles := GPUParticles3D.new()
	particles.one_shot = true
	particles.explosiveness = 0.9
	particles.amount = amount
	particles.lifetime = life
	particles.visibility_aabb = AABB(Vector3(-12, -12, -12), Vector3(24, 24, 24))
	particles.global_position = at
	var process := ParticleProcessMaterial.new()
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	process.emission_sphere_radius = 0.35
	process.direction = Vector3(0, 1, 0)
	process.spread = 75.0
	process.initial_velocity_min = speed * 0.35
	process.initial_velocity_max = speed
	process.gravity = gravity
	process.scale_min = size * 0.35
	process.scale_max = size
	process.color = color
	particles.process_material = process
	var quad := QuadMesh.new()
	quad.size = Vector2(1, 1)
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = _soft
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	quad.material = mat
	particles.draw_pass_1 = quad
	add_child(particles)
	particles.emitting = true
	get_tree().create_timer(life + 0.25).timeout.connect(particles.queue_free)

func _pitch_ship(ship: Node3D, degrees: float) -> void:
	if ship == null:
		return
	var tween := create_tween()
	tween.set_parallel(true)
	tween.tween_property(ship, "rotation_degrees:z", degrees, 1.4)
	tween.tween_property(ship, "position:y", -2.4, 2.2)

func _pulse(node: Node3D) -> void:
	if node == null:
		return
	var tween := create_tween()
	tween.set_loops(3)
	tween.tween_property(node, "scale", node.scale * 1.12, 0.18)
	tween.tween_property(node, "scale", node.scale, 0.18)

func _flash_actor(actor: Node3D) -> void:
	for mesh in _meshes(actor):
		var instance := mesh as MeshInstance3D
		if instance == null:
			continue
		for i in instance.get_surface_override_material_count():
			var mat := instance.get_active_material(i)
			if mat == null:
				continue
			if instance.get_surface_override_material(i) == null:
				mat = mat.duplicate() as Material
				instance.set_surface_override_material(i, mat)
			var original: Color = IslesArtDirection.get_color(mat)
			IslesArtDirection.set_color(mat, Color(1.0, 0.85, 0.55))
			var tween := create_tween()
			tween.tween_method(func(c: Color) -> void: IslesArtDirection.set_color(mat, c), Color(1.0, 0.85, 0.55), original, 0.25)

func _spawn_boarder(index: int, hp: int) -> void:
	if _enemy_ship == null or _player_ship == null or _player == null:
		return
	var boarder := _make_actor(_player_ship, "NavyB", _deck_center)
	boarder.name = "Boarder%d" % index
	boarder.set_meta("hp", hp)
	boarder.set_meta("stagger", 0.0)
	boarder.set_meta("cool", 0.8 + float(index) * 0.3)
	boarder.set_meta("swing", 1.35)
	var from := _enemy_ship.global_position + Vector3(-2.0 + float(index) * 1.6, 5.0, 0.0)
	var to := _player.global_position + Vector3(-1.2 + float(index), 0.0, 1.4)
	boarder.set_meta("from", from)
	boarder.set_meta("to", to)
	boarder.global_position = from
	# UTC marines already wear the navy palette (IslesPirateCast).
	_boarders.append(boarder)

func _fit_height(holder: Node3D, meters: float) -> Node3D:
	IslesArtDirection.apply(holder, -_sun_rays)
	var box := _merged_local_aabb(holder)
	if box.size.y > 0.01:
		holder.scale = holder.scale * (meters / box.size.y)
	return holder

func _place_model(parent: Node, path: String, node_name: String, at: Vector3, rotation: Vector3, scale: float) -> Node3D:
	var packed = load(path)
	var holder := Node3D.new()
	holder.name = node_name
	holder.position = at
	holder.rotation = rotation
	holder.scale = Vector3.ONE * scale
	parent.add_child(holder)
	if packed != null:
		var model = packed.instantiate()
		holder.add_child(model)
	return holder

func _measure_deck(ship: Node3D) -> Dictionary:
	var hull: MeshInstance3D = null
	for mesh in _meshes(ship):
		if "hull" in mesh.name.to_lower():
			hull = mesh
			break
	var box := _aabb_in(ship, hull) if hull else _merged_local_aabb(ship)
	var center := box.position + box.size * 0.5
	center.y = box.position.y + box.size.y * 0.52
	var half := Vector2(maxf(box.size.x * 0.28, 1.2), maxf(box.size.z * 0.32, 0.8))
	return {"center": center, "half": half}

func _aabb_in(space: Node3D, mesh: MeshInstance3D) -> AABB:
	var local := mesh.get_aabb()
	var xform := space.global_transform.affine_inverse() * mesh.global_transform
	var box := AABB()
	var first := true
	for i in 8:
		var corner := local.position
		if i & 1:
			corner.x += local.size.x
		if i & 2:
			corner.y += local.size.y
		if i & 4:
			corner.z += local.size.z
		var point: Vector3 = xform * corner
		if first:
			box = AABB(point, Vector3.ZERO)
			first = false
		else:
			box = box.expand(point)
	return box

func _merged_aabb(node: Node) -> AABB:
	var box := AABB()
	var first := true
	for mesh in _meshes(node):
		var local := mesh.get_aabb()
		for i in 8:
			var corner := local.position
			if i & 1:
				corner.x += local.size.x
			if i & 2:
				corner.y += local.size.y
			if i & 4:
				corner.z += local.size.z
			var point: Vector3 = mesh.global_transform * corner
			if first:
				box = AABB(point, Vector3.ZERO)
				first = false
			else:
				box = box.expand(point)
	return box

func _merged_local_aabb(space: Node3D) -> AABB:
	var box := AABB()
	var first := true
	for mesh in _meshes(space):
		var part := _aabb_in(space, mesh)
		if first:
			box = part
			first = false
		else:
			box = box.merge(part)
	return box

func _under_named(node: Node, expected: String) -> bool:
	var cursor := node
	while cursor:
		if expected.to_lower() in str(cursor.name).to_lower():
			return true
		cursor = cursor.get_parent()
	return false

func _meshes(node: Node) -> Array[MeshInstance3D]:
	var found: Array[MeshInstance3D] = []
	if node is MeshInstance3D:
		found.append(node)
	for child in node.get_children():
		found.append_array(_meshes(child))
	return found

func _play_clip(node: Node) -> void:
	var player := _find_player(node)
	if player == null:
		return
	var list := player.get_animation_list()
	if list.size() > 0:
		player.play(list[0])

func _find_player(node: Node) -> AnimationPlayer:
	if node is AnimationPlayer:
		return node
	for child in node.get_children():
		var found := _find_player(child)
		if found:
			return found
	return null

func _ship_wake(ship: Node3D) -> Vector4:
	if ship == null:
		return Vector4.ZERO
	var forward := -ship.global_transform.basis.z
	return Vector4(ship.global_position.x, ship.global_position.z, forward.x, forward.z)

func _load_font(path: String) -> Font:
	var loaded = load(path)
	if loaded is Font:
		return loaded
	return null

func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		if event.pressed and event.position.x < 280.0 and event.position.y > get_viewport().get_visible_rect().size.y - 280.0 and _beat == Beat.BOARDING:
			_stick_id = event.index
			_stick_origin = event.position
		elif not event.pressed and event.index == _stick_id:
			_stick_id = -1
			_stick = Vector2.ZERO
			if _stick_base:
				_stick_base.queue_redraw()
		_try_prop_tap(event.position if event.pressed else Vector2(-1, -1))
	elif event is InputEventScreenDrag and event.index == _stick_id:
		_stick = (event.position - _stick_origin) / 78.0
		if _stick.length() > 1.0:
			_stick = _stick.normalized()
		if _stick_base:
			_stick_base.queue_redraw()
	elif event is InputEventMouseButton and event.pressed:
		_try_prop_tap(event.position)
	elif event is InputEventKey and not event.echo:
		var pressed: bool = event.pressed
		match event.keycode:
			KEY_A, KEY_LEFT:
				_keys.x = -1.0 if pressed else 0.0
			KEY_D, KEY_RIGHT:
				_keys.x = 1.0 if pressed else 0.0
			KEY_W, KEY_UP:
				_keys.y = -1.0 if pressed else 0.0
			KEY_S, KEY_DOWN:
				_keys.y = 1.0 if pressed else 0.0
			KEY_J, KEY_SPACE:
				if pressed:
					_on_attack()
			KEY_K, KEY_SHIFT:
				if pressed:
					_on_dodge()

func _try_prop_tap(screen: Vector2) -> void:
	if screen.x < 0.0 or _camera == null:
		return
	var from := _camera.project_ray_origin(screen)
	var to := from + _camera.project_ray_normal(screen) * 80.0
	var best: Node3D = null
	var best_d := 1.6
	for prop in [_powder, _ball, _cannon]:
		if prop == null:
			continue
		var d := _ray_point_distance(from, to, prop.global_position)
		if d < best_d:
			best_d = d
			best = prop
	if best == null:
		return
	if best == _powder:
		_on_powder()
	elif best == _ball:
		_on_ball()
	elif best == _cannon and _beat == Beat.TIMING:
		_on_fire()

func _ray_point_distance(from: Vector3, to: Vector3, point: Vector3) -> float:
	var dir := to - from
	var length := dir.length()
	if length < 0.001:
		return 999.0
	dir /= length
	var along := (point - from).dot(dir)
	if along < 0.0 or along > length:
		return 999.0
	return point.distance_to(from + dir * along)

func capture_pose(which: String) -> void:
	_capture = true
	_sail_speed = 0.0
	if which == "broadside":
		_enter_impact()
		_clock = 0.4
	elif which == "leviathan":
		_beat = Beat.RISE
		_clock = 5.0
		_leviathan_rise = 0.82
		_storm = 0.05
		_say("")
		if _leviathan:
			_leviathan.position.y = -1.5
			if _player_ship and _enemy_ship:
				var mid := (_player_ship.global_position + _enemy_ship.global_position) * 0.5
				_leviathan.global_position = Vector3(mid.x, -1.5, mid.z)
			_lock_camera = true
			_camera.global_position = _leviathan.global_position + Vector3(26.0, 12.0, 18.0)
			_camera.look_at(_leviathan.global_position + Vector3(0.0, 8.0, 0.0), Vector3.UP)
	else:
		_enter_powder()
		_clock = 0.2
	_update_camera(1.0)


class OpeningSession extends Node:
	var _url := ""
	var _token := ""

	func configure(url: String, token: String) -> void:
		_url = url
		_token = token


class TimingRing extends Control:
	var angle := 0.2
	var zone := 0.9

	func _process(delta: float) -> void:
		angle = fposmod(angle + delta * 1.35, TAU)
		queue_redraw()

	func in_zone() -> bool:
		return absf(angle_difference(angle, zone)) < 0.32

	func _draw() -> void:
		var center := size * 0.5
		var radius := minf(size.x, size.y) * 0.38
		draw_arc(center, radius, 0.0, TAU, 72, Color(0.25, 0.12, 0.04, 0.85), 10.0, true)
		draw_arc(center, radius, zone - 0.32, zone + 0.32, 20, Color(0.98, 0.8, 0.28), 16.0, true)
		var spark := center + Vector2(cos(angle), sin(angle)) * radius
		draw_circle(spark, 13.0, Color(1.0, 0.95, 0.75))
