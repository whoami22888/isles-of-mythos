extends Node3D
## Isles of Mythos survival foundation (t277u rebuild): first-person walking
## on the coastal bay, Palmon-style hold/auto harvesting, canopy fade under
## trees, phone HUD. Offline it is a local sandbox (screenshots, tests,
## design iteration). With an authenticated session the server stays the
## authority: movement is the existing `move` intent, gathering is the
## existing `gather_resource` intent on server resources, and the HUD shows
## the server inventory.

const BAY_SCENE := "res://scenes/realistic_coastal_slice.tscn"
const Protocol := preload("res://gameplay/vertical_slice_protocol.gd")
const PIRATE := "res://assets/rebuild/quaternius_pirate/"
const KENNEY := "res://assets/rebuild/kenney_survival/"
const AUDIO := "res://assets/rebuild/audio/"
const PALM := "res://assets/rebuild/palms/grab3d-palm-tree-light.glb"
const ROCK := "res://assets/external/generated/bounded_lods/coast_rocks_05.glb"
## The Grab3D palm texture is a saturated salmon; pull it toward weathered
## grey-brown bark so it sits with the Poly Haven rocks and cliffs.
const PALM_TINT := Color(0.92, 0.9, 0.86)
const PALM_BARK := preload("res://assets/rebuild/palms/palm_bark_graded.jpg")
const FERN := "res://assets/rebuild/polyhaven/fern_02.glb"
const SPAWN_LOCAL := Vector3(1.5, 0.0, 2.2)
const CHUNK_SIZE := 32.0
const COASTAL_CHUNK_ANCHOR := Vector3(0.0, 0.0, 7.0)
const MOVE_INTERVAL := 0.08

var bay: Node3D
var player: SurvivalPlayer
var hud: SurvivalHud
var harvest: HarvestController
var canopy: CanopyFader
var companion: TidePuck
var camp: CampBuilder
var objectives: ObjectiveTracker
var silas_camp: SilasCamp
var look: IslesLook
var quality: int = IslesQuality.Level.HIGH
## Chapter 2: Silas's camp on the inland plateau (bay-local).
const SILAS_LOCAL := Vector3(20.0, 0.0, 19.0)
var _wreck_hint_done := false
const WRECK_LOCAL := Vector3(-2.6, 0.0, 1.2)
## Sun-bleached deck boards (the Kenney atlas wood is toy-orange).
const DRIFTWOOD := Color(0.5, 0.47, 0.45)
var _wood_sounds: Array[AudioStream] = []
var _stone_sounds: Array[AudioStream] = []
var _scale_cache: Dictionary = {}
# Session (optional)
var _endpoint := ""
var _token := ""
var _refresh := ""
var _client: Node
var store: IslesStore
var _store_panel: StorePanel
var crystal: CrystalChoice
var retention: IslesRetention
var _quests_panel: QuestsPanel
var _admin_panel: AdminPanel
var _login_prompted := false
## Chapter 3 sailing: 0 ashore, 1 sailing, 2 privateer engaged, 3 won.
var sail: SailBattle
var survival_live: SurvivalLive
## Tests inject a fake HTTP sender for the live bridge.
var live_request_sender: Callable
var _sail_end_pending := false
var chapter3 := 0
## Chapter 4: The Scattered Crew (bottle, choice, dock, Gull Rock, muster, tower).
var crew: ScatteredCrew
## Where the Chapter 4 cliffhanger fleet sits (bay-local, far offshore north).
const FLEET_LOCAL := Vector3(24.0, -1.0, -90.0)
# GO auto-path
var _going := false
var _go_check_pos := Vector3.ZERO
var _go_check_clock := 0.0
var _go_sidestep := 0.0
var _go_side := 1.0
var _move_clock := 0.0
var _server_nodes: Dictionary = {}
var _chunk := Vector2i(999999, 999999)

func begin_authenticated_session(endpoint: String, token: String, refresh_token: String = "") -> void:
	_endpoint = endpoint
	_token = token
	_refresh = refresh_token

func _ready() -> void:
	for f in ["impactWood_heavy_000", "impactWood_heavy_001", "impactWood_heavy_002", "impactWood_medium_000"]:
		_wood_sounds.append(load(AUDIO + f + ".ogg"))
	for f in ["impactMining_000", "impactMining_001", "impactMining_002"]:
		_stone_sounds.append(load(AUDIO + f + ".ogg"))
	bay = (load(BAY_SCENE) as PackedScene).instantiate()
	bay.name = "Bay"
	add_child(bay)
	_tune_bay()
	player = SurvivalPlayer.new()
	player.name = "Player"
	add_child(player)
	player.height_at = func(x: float, z: float) -> float: return maxf(bay.terrain_height_at(x, z), bay.water_level() - 0.45)
	player.walkable = func(x: float, z: float) -> bool: return bay.terrain_height_at(x, z) > bay.water_level() - 0.55
	player.global_position = bay.to_global(SPAWN_LOCAL)
	player.global_position.y = player.height_at.call(player.global_position.x, player.global_position.z)
	player.yaw = PI * 1.4
	var layer := CanvasLayer.new()
	layer.name = "HudLayer"
	add_child(layer)
	hud = SurvivalHud.new()
	hud.name = "SurvivalHud"
	layer.add_child(hud)
	harvest = HarvestController.new()
	harvest.name = "Harvest"
	harvest.player = player
	harvest.hud = hud
	add_child(harvest)
	canopy = CanopyFader.new()
	canopy.name = "CanopyFader"
	canopy.player = player
	add_child(canopy)
	hud.look_dragged.connect(player.add_look)
	hud.action_held.connect(func(h: bool) -> void: harvest.held = h)
	hud.view_toggled.connect(player.toggle_view)
	hud.auto_work_toggled.connect(func(on: bool) -> void: harvest.auto_work = on)
	player.view_mode_changed.connect(func(fp: bool) -> void: hud.first_person = fp)
	hud.camp_requested.connect(_open_camp)
	_populate_offline_world()
	_build_wreck_and_companion()
	camp = CampBuilder.new()
	camp.name = "CampBuilder"
	camp.player = player
	camp.hud = hud
	# Structures ride the bay so their bay-local saved spots stay right when the
	# bay is relocated to a new chunk (live mode).
	camp.island = bay
	camp.height_at = func(x: float, z: float) -> float: return bay.terrain_height_at(x, z)
	add_child(camp)
	hud.build_pressed.connect(func() -> void: camp.try_build())
	silas_camp = SilasCamp.new()
	silas_camp.name = "SilasCamp"
	silas_camp.island = self
	silas_camp.player = player
	silas_camp.hud = hud
	silas_camp.camp = camp
	silas_camp.height_at = camp.height_at
	add_child(silas_camp)
	silas_camp.build(_height_local(SILAS_LOCAL))
	quality = IslesQuality.load_level()
	look = IslesLook.new()
	look.name = "IslesLook"
	look.grass_clear = [[SILAS_LOCAL, 4.0]]
	add_child(look)
	look.apply(bay, quality)
	for root in [player.body, companion._model, silas_camp.silas]:
		if root:
			look.outline(root)
	hud.top_buttons.append({"id": "quality", "label": "GFX " + IslesQuality.label(quality)})
	hud.top_buttons.append({"id": "pass", "label": "PASS"})
	hud.top_buttons.append({"id": "shop", "label": "SHOP"})
	hud.top_buttons.append({"id": "quests", "label": "QUESTS"})
	if IslesAdmin.active():
		hud.top_buttons.append({"id": "admin", "label": "ADMIN"})
	hud.top_button_pressed.connect(_on_top_button)
	store = IslesStore.new()
	store.name = "IslesStore"
	add_child(store)
	store.changed.connect(_on_store_changed)
	store.notice.connect(func(text: String) -> void:
		if not is_instance_valid(_store_panel):
			hud.toast(text))
	_on_store_changed()
	retention = IslesRetention.new()
	retention.name = "IslesRetention"
	retention.store = store
	add_child(retention)
	retention.changed.connect(_on_retention_changed)
	retention.choices_loaded.connect(_on_server_choices)
	retention.notice.connect(func(text: String) -> void:
		if not is_instance_valid(_quests_panel):
			hud.toast(text))
	hud.count_added.connect(func(item: String, amount: int) -> void:
		if not retention.live:
			retention.on_gathered(item, amount))
	camp.built.connect(func(_id: String) -> void:
		if not retention.live:
			retention.on_crafted())
	hud.go_pressed.connect(_toggle_go)
	harvest.interactables.append(silas_camp)
	objectives = ObjectiveTracker.new()
	objectives.name = "Objectives"
	objectives.hud = hud
	objectives.companion = companion
	objectives.camp = camp
	objectives.silas = silas_camp
	add_child(objectives)
	_build_crystal_choice()
	_build_scattered_crew()
	objectives.sail_progress = func() -> int: return chapter3
	silas_camp.sail_requested.connect(start_sailing)
	objectives.completed.connect(func(id: String) -> void:
		if survival_live:
			var picked := (crew.choice if crew else "") if id == "rescue_first" else (crystal.value if crystal else "")
			survival_live.complete_step(id, picked)
		store.add_pass_xp("chapter:" + id, int(store.catalog.get("pass", {}).get("xp", {}).get("chapterStep", 30)))
		if id == "watchtower" and crew and camp.placed.has("watchtower"):
			crew.play_cliffhanger(camp.placed["watchtower"], _height_local(FLEET_LOCAL) * Vector3(1, 0, 1) + Vector3(0, bay.water_level(), 0))
		if id == "lean_to":
			silas_camp.reveal()
			# End of Chapter 1: a natural moment to show the daily chest.
			_prompt_login())
	_on_retention_changed()
	if retention.days_claimed > 0:
		_prompt_login()
	_refresh_obstacles()
	if not _token.is_empty():
		_start_session()
	hud.subtitle("The Leviathan took the Mythos Wake.\nBut the sea hasn't claimed me yet.", 5.0)
	harvest.node_depleted.connect(_on_first_harvest)

func _on_store_changed() -> void:
	IslesStore.apply_cosmetic(player.body, "outfit", store.tint_for("outfit"))
	if companion:
		IslesStore.apply_cosmetic(companion._model, "companion_skin", store.tint_for("companion_skin"))
	for b in hud.top_buttons:
		if b["id"] == "pass":
			b["badge"] = store.claimable_count() > 0
	hud.queue_redraw()

func open_store(tab := "shop") -> StorePanel:
	if is_instance_valid(_store_panel):
		_store_panel.show_tab(tab)
		return _store_panel
	_store_panel = StorePanel.new()
	_store_panel.store = store
	_store_panel.tab = tab
	hud.overlay_open = true
	_store_panel.tree_exiting.connect(func() -> void: hud.overlay_open = false)
	hud.add_child(_store_panel)
	return _store_panel

func _on_top_button(id: String) -> void:
	match id:
		"shop", "pass":
			open_store(id)
		"quests":
			open_quests("calendar" if retention.can_claim_login() else "daily")
		"admin":
			open_admin()
		"quality":
			quality = IslesQuality.Level.LOW if quality == IslesQuality.Level.HIGH else IslesQuality.Level.HIGH
			IslesQuality.save_level(quality)
			look.set_quality(quality)
			for b in hud.top_buttons:
				if b["id"] == "quality":
					b["label"] = "GFX " + IslesQuality.label(quality)
			hud.toast("Graphics: " + IslesQuality.label(quality))

func open_quests(tab := "calendar") -> QuestsPanel:
	if is_instance_valid(_quests_panel):
		_quests_panel.show_tab(tab)
		return _quests_panel
	# Live progress changes on the server; fetch it fresh for CLAIM states.
	retention.refresh()
	_quests_panel = QuestsPanel.new()
	_quests_panel.store = store
	_quests_panel.retention = retention
	_quests_panel.tab = tab
	hud.overlay_open = true
	_quests_panel.tree_exiting.connect(func() -> void: hud.overlay_open = false)
	hud.add_child(_quests_panel)
	return _quests_panel

func _prompt_login() -> void:
	if _login_prompted or not retention.can_claim_login():
		return
	# Render captures and tests pick their own panels.
	if not OS.get_environment("IOM_SURVIVAL_POSE").is_empty():
		return
	_login_prompted = true
	open_quests("calendar")

func _on_retention_changed() -> void:
	# Returning players (by the server's calendar history when live) get the chest once.
	if retention.days_claimed > 0:
		_prompt_login()
	for b in hud.top_buttons:
		if b["id"] == "quests":
			b["badge"] = retention.can_claim_login() or retention.claimable_quests() > 0
	hud.queue_redraw()

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_WM_CLOSE_REQUEST:
		IslesNotifications.plan_session_end(retention, store)

# --- First meaningful choice ------------------------------------------------

func _build_crystal_choice() -> void:
	crystal = CrystalChoice.new()
	crystal.name = "CrystalChoice"
	crystal.player = player
	crystal.hud = hud
	crystal.objectives = objectives
	crystal.height_at = func(x: float, z: float) -> float: return bay.terrain_height_at(x, z)
	add_child(crystal)
	crystal.build(_height_local(WRECK_LOCAL + Vector3(1.5, 0, -1.5)), 0.7)
	objectives.crystal = crystal
	harvest.interactables.append(crystal)
	crystal.chosen.connect(_apply_crystal_choice)
	var saved := str(retention.choices.get("wreck_crystal", ""))
	if not saved.is_empty():
		crystal.choose(saved, false)

## Chapter 4 controller: bottle on the beach, outpost gating, voyage, crew.
func _build_scattered_crew() -> void:
	crew = ScatteredCrew.new()
	crew.name = "ScatteredCrew"
	crew.player = player
	crew.hud = hud
	crew.camp = camp
	crew.silas = silas_camp
	crew.height_at = func(x: float, z: float) -> float: return bay.terrain_height_at(x, z)
	crew.ready_for_chapter = func() -> bool: return chapter3 >= 3 and not is_instance_valid(sail)
	add_child(crew)
	# Washed up on the sand just above the waterline, near the wreck.
	crew.build(_height_local(_shore_local(WRECK_LOCAL + Vector3(3.0, 0, 3.0), Vector3(0, 0, -1), 0.9)) + Vector3(0, 0.08, 0))
	crew.best_path = retention.save_path.get_basename() + "_voyage.cfg"
	crew.load_best()
	objectives.crew = crew
	harvest.interactables.append(crew)
	camp.unlocked = func(id: String) -> bool:
		match id:
			"dock": return not crew.choice.is_empty()
			"watchtower": return crew.is_mustered
		return false
	crew.choice_made.connect(func(value: String) -> void:
		if str(retention.choices.get("rescue_first", "")) != value:
			retention.record_choice("rescue_first", value))
	crew.voyage_requested.connect(func() -> void: start_sailing("gull_rock"))
	crew.offer_requested.connect(func() -> void: open_store("shop"))
	var saved := str(retention.choices.get("rescue_first", ""))
	if not saved.is_empty():
		crew.restore_choice(saved)

## Live: the server's choice wins over the device's offline save.
func _on_server_choices(server_choices: Dictionary) -> void:
	if crew:
		var first := str(server_choices.get("rescue_first", ""))
		if not first.is_empty():
			crew.restore_choice(first)
		elif not crew.choice.is_empty():
			crew.choice = ""
			crew.apply_perks()
			retention.choices.erase("rescue_first")
			objectives.rewind_to("rescue_first")
	if crystal == null:
		return
	var server := str(server_choices.get("wreck_crystal", ""))
	if not server.is_empty():
		crystal.restore(server)
	elif crystal.is_chosen():
		crystal.reset()
		retention.choices.erase("wreck_crystal")
		_clear_crystal_effects()
		objectives.rewind_to("crystal")

## Undo an unconfirmed offline choice: default raft price, beat and work speed.
func _clear_crystal_effects() -> void:
	silas_camp.raft_cost = SilasCamp.RAFT_COST.duplicate()
	silas_camp.choice_beat = ""
	companion.work_speed = 1.0

func _apply_crystal_choice(value: String) -> void:
	silas_camp.raft_cost["wood"] = 6 if value == "shatter" else 10
	silas_camp.choice_beat = CrystalChoice.OPTIONS[value]["silas"]
	companion.work_speed = 1.25 if value == "keep" else 1.0
	if str(retention.choices.get("wreck_crystal", "")) != value:
		retention.record_choice("wreck_crystal", value)

# --- Chapter 3: Run the Blockade --------------------------------------------

func start_sailing(mission := "blockade") -> void:
	if is_instance_valid(sail):
		return
	_stop_go()
	sail = SailBattle.new()
	sail.name = "SailBattle"
	sail.mission = mission
	if mission == "gull_rock" and crew:
		sail.reload_scale = crew.reload_scale()
	sail.island = self
	sail.bay = bay
	sail.hud = hud
	sail.sail_tint = store.tint_for("sail")
	add_child(sail)
	sail.camera.make_current()
	player.visible = false
	player.set_physics_process(false)
	harvest.held = false
	# The island pauses while at sea (no on-foot lines or prompts).
	for actor in [companion, silas_camp, harvest]:
		actor.process_mode = Node.PROCESS_MODE_DISABLED
	hud.prompt = ""
	hud.sailing = true
	sail.finished.connect(_on_sail_finished)
	if mission == "gull_rock":
		if survival_live:
			survival_live.start_voyage("gull_rock")
		crew.voyage = maxi(crew.voyage, 1)
		hud.subtitle("SILAS: Three souls on driftwood off Gull Rock.\nSILAS: Ease her in slow beside each one, and be quick about it.", 5.0)
		sail.rescued_one.connect(func(count: int) -> void:
			if count >= SailBattle.CASTAWAYS.size():
				crew.voyage = maxi(crew.voyage, 2))
		return
	chapter3 = maxi(chapter3, 1)
	hud.subtitle("SILAS: My cutter's moored past the reef.\nSILAS: Take the helm, captain. Out past the marker.", 5.0)
	sail.stage_changed.connect(func(stage: int) -> void:
		if stage == SailBattle.Stage.FIGHT:
			chapter3 = maxi(chapter3, 2))

func _on_sail_finished(won: bool) -> void:
	if not won or _sail_end_pending:
		return
	# Always sail home, even on a replay that pays nothing.
	_sail_end_pending = true
	get_tree().create_timer(7.0).timeout.connect(end_sailing)
	if sail.mission == "gull_rock":
		_on_gull_rock_won(sail.rescue_seconds, sail.stars())
		return
	if chapter3 >= 3:
		return
	chapter3 = 3
	# Free story rewards, paid once (persisted). Live rewards come from the server.
	var xp := store.add_pass_xp("chapter3:victory", 120)
	if store.grant_local_reward({"gold": 300, "pearls": 30}, "chapter3:victory", true):
		hud.toast("Privateer sunk!  +300 gold  ·  +30 pearls  ·  +%d pass XP" % xp)
	else:
		hud.toast("Privateer sunk!")

## Rescue voyage won: crew home, stars, best time; free rewards paid once offline.
func _on_gull_rock_won(seconds: float, stars: int) -> void:
	var first_win := crew.voyage < 3
	crew.voyage = 3
	crew.crew_home(silas_camp.global_position)
	var best := crew.record_run(seconds, stars)
	if survival_live:
		survival_live.record_voyage("gull_rock", seconds, stars)
	var star_text := "★".repeat(stars)
	if stars >= 3:
		store.grant_local_reward({"cosmetic": "sail.gullrock_gold"}, "chapter4:three_star", true)
	if not first_win:
		hud.toast("Gull Rock %s  %ds%s" % [star_text, int(seconds), "  New best!" if best else ""])
		return
	var xp := store.add_pass_xp("chapter4:gull_rock", 40 * maxi(stars, 1))
	var reward := {"gold": 200, "pearls": 20}
	if store.grant_local_reward(reward, "chapter4:gull_rock", true):
		hud.toast("Gull Rock %s  %ds  ·  +200 gold  ·  +20 pearls  ·  +%d pass XP" % [star_text, int(seconds), xp])
	else:
		hud.toast("Gull Rock %s  %ds" % [star_text, int(seconds)])

func end_sailing() -> void:
	_sail_end_pending = false
	if not is_instance_valid(sail):
		return
	sail.end()
	sail = null
	player.visible = true
	player.set_physics_process(true)
	for actor in [companion, silas_camp, harvest]:
		actor.process_mode = Node.PROCESS_MODE_INHERIT
	if player.camera:
		player.camera.make_current()
	hud.sailing = false
	_place_facing(SILAS_LOCAL + Vector3(3.0, 0, -2.0), silas_camp.silas.global_position, -0.1, false)

# --- GO auto-path ------------------------------------------------------------

## Where the current objective wants the player, or Vector3.INF.
func go_target() -> Vector3:
	var step := objectives.current() if objectives else {}
	match str(step.get("id", "")):
		"wreck", "feed":
			return companion.global_position
		"crystal":
			return crystal.global_position
		"smoke", "talk", "deliver":
			return silas_camp.silas.global_position if silas_camp.silas else _height_local(SILAS_LOCAL)
	if step.has("item"):
		var best := Vector3.INF
		for node in harvest.nodes():
			if node.item_id == step["item"] and node.global_position.distance_to(player.global_position) < best.distance_to(player.global_position):
				best = node.global_position
		return best
	return Vector3.INF

func _go_arrive_distance() -> float:
	var step := objectives.current()
	return 1.9 if step.has("item") else 2.0

func _toggle_go() -> void:
	if _going:
		_stop_go()
		return
	var step := objectives.current()
	if str(step.get("id", "")) in ["campfire", "lean_to"]:
		hud.toast("Tap BUILD to place it")
		return
	if go_target() == Vector3.INF:
		return
	_going = true
	hud.go_active = true
	_go_check_pos = player.global_position
	_go_check_clock = 0.0

func _stop_go() -> void:
	_going = false
	hud.go_active = false
	hud.queue_redraw()

func _drive_go(delta: float) -> void:
	if hud.move_vector().length() > 0.1:
		_stop_go()
		return
	var target := go_target()
	if target == Vector3.INF:
		_stop_go()
		return
	var d := target - player.global_position
	d.y = 0.0
	if d.length() < _go_arrive_distance():
		_stop_go()
		return
	player.yaw = lerp_angle(player.yaw, atan2(-d.x, -d.z), clampf(delta * 6.0, 0.0, 1.0))
	if _go_sidestep > 0.0:
		_go_sidestep -= delta
		player.move_input = Vector2(_go_side, -0.4)
		return
	player.move_input = Vector2(0, -1.0)
	_go_check_clock += delta
	if _go_check_clock >= 0.75:
		if player.global_position.distance_to(_go_check_pos) < 0.3:
			_go_sidestep = 0.55
			_go_side = -_go_side
		_go_check_pos = player.global_position
		_go_check_clock = 0.0

func _tune_bay() -> void:
	for camera_name in ["gameplay_camera", "cinematic_camera"]:
		var camera = bay.get(camera_name)
		if camera is Camera3D:
			(camera as Camera3D).current = false
	# The procedural palm multimesh cannot fade or be chopped; the survival
	# scene replaces it with real harvestable palms.
	# The procedural huts and pier read as toy blocks at first-person range;
	# a castaway landing site starts empty and the player builds the camp.
	for dressing in ["TropicalBayDressing/TropicalPalmGrove", "TropicalBayDressing/TropicalGrassTufts", "TropicalBayDressing/BeachSettlement"]:
		var grove := bay.get_node_or_null(dressing)
		if grove:
			grove.visible = false
	var sun := bay.get_node_or_null("WarmSun") as DirectionalLight3D
	if sun:
		IslesArtDirection.configure_sun(sun)
	var ship = bay.get("ship_focal")
	if ship is Node3D:
		# The Mythos Wake, broken on the reef after the Leviathan: heeled
		# over and settled low, not a ship riding at anchor.
		(ship as Node3D).position = Vector3(-17.0, (ship as Node3D).position.y - 1.4, -9.0)
		(ship as Node3D).rotation = Vector3(0.12, (ship as Node3D).rotation.y + 0.4, 0.42)
		bay.set("_ship_base_position", (ship as Node3D).position)
		var water := bay.get_node_or_null("ShallowToDeepWater") as MeshInstance3D
		if water and water.material_override is ShaderMaterial:
			(water.material_override as ShaderMaterial).set_shader_parameter("wake_strength", 0.0)

func _height_local(local: Vector3) -> Vector3:
	var world := bay.to_global(local)
	world.y = bay.terrain_height_at(world.x, world.z)
	return world

## Scale an imported model so its height matches `target_height` metres.
func _fit_scale(path: String, target_height: float) -> float:
	if not _scale_cache.has(path):
		var probe: Node3D = (load(path) as PackedScene).instantiate()
		var aabb := _model_aabb(probe, Transform3D.IDENTITY)
		probe.free()
		_scale_cache[path] = aabb.size.y
	var size: float = _scale_cache[path]
	return target_height / size if size > 0.01 else 1.0

func _model_aabb(node: Node, xform: Transform3D) -> AABB:
	var result := AABB()
	var first := true
	var local := xform
	if node is Node3D:
		local = xform * (node as Node3D).transform
	if node is VisualInstance3D:
		var box := local * (node as VisualInstance3D).get_aabb()
		result = box
		first = false
	for child in node.get_children():
		var sub := _model_aabb(child, local)
		if sub.size == Vector3.ZERO:
			continue
		result = sub if first else result.merge(sub)
		first = false
	return result

func spawn_node(family: String, path: String, world_position: Vector3, height: float, yaw: float) -> HarvestNode:
	var node := HarvestNode.new()
	node.family = family
	match family:
		"palm", "tree":
			node.item_id = "wood"
			node.display_name = "Palm" if family == "palm" else "Tree"
			node.max_health = 6.0
			node.base_yield = 3
			node.collision_radius = 0.55
		"rock":
			node.item_id = "stone"
			node.display_name = "Rock"
			node.max_health = 7.0
			node.base_yield = 3
			node.collision_radius = 0.8
		"ore":
			node.item_id = "iron"
			node.display_name = "Iron vein"
			node.max_health = 10.0
			node.base_yield = 2
			node.tier_required = 2
			node.collision_radius = 0.8
		"bush":
			node.item_id = "fibre"
			node.display_name = "Fibre bush"
			node.max_health = 2.0
			node.base_yield = 2
			node.collision_radius = 0.2
	add_child(node)
	node.global_position = world_position
	node.rotation.y = yaw
	var sounds: Array[AudioStream] = _wood_sounds if node.item_id in ["wood", "fibre"] else _stone_sounds
	node.setup(load(path), _fit_scale(path, height), sounds)
	if family == "palm":
		_tint(node, PALM_TINT)
	# One art direction across CC0 kit models (V3 anti-asset-flip); Poly
	# Haven photogrammetry rocks/ferns keep their PBR materials.
	if family == "palm":
		IslesArtDirection.apply(node, _key_light())
	node.add_to_group("harvest_node")
	return node

func _populate_offline_world() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7277
	# Hand-placed grove right off the landing beach, then a scattered forest.
	var grove := [
		Vector3(-1.8, 0, 5.2), Vector3(0.6, 0, 6.6), Vector3(3.4, 0, 5.4), Vector3(-4.2, 0, 7.4),
		Vector3(5.6, 0, 8.2), Vector3(-0.8, 0, 9.4), Vector3(2.8, 0, 10.6), Vector3(-6.2, 0, 4.8),
	]
	# Scattered forest behind the grove, kept at least 3 m apart so the
	# first-person view reads as a beach treeline, not a wall of trunks.
	var tries := 0
	while grove.size() < 20 and tries < 400:
		tries += 1
		var candidate := Vector3(rng.randf_range(-18, 18), 0, rng.randf_range(8, 20))
		var clear := true
		for other in grove:
			if Vector2(other.x - candidate.x, other.z - candidate.z).length() < 3.0:
				clear = false
				break
		if clear:
			grove.append(candidate)
	for i in grove.size():
		var local: Vector3 = grove[i]
		var world := _height_local(local)
		if world.y < bay.water_level() + 0.25:
			continue
		spawn_node("palm", PALM, world, rng.randf_range(5.8, 7.6), rng.randf_range(0, TAU))
	for local in [Vector3(5.2, 0, 2.8), Vector3(-5.0, 0, 2.6), Vector3(8.5, 0, 5.0), Vector3(-9.0, 0, 6.0)]:
		var world := _height_local(local)
		spawn_node("rock", ROCK, world, rng.randf_range(1.0, 1.4), rng.randf_range(0, TAU))
	var ore := spawn_node("ore", ROCK, _height_local(Vector3(11.0, 0, 9.0)), 1.5, 0.4)
	# Iron vein: same photogrammetry rock, rust-stained so it reads as ore.
	_tint(ore, Color(0.62, 0.42, 0.34))
	for local in [Vector3(-2.6, 0, 3.4), Vector3(1.2, 0, 4.2), Vector3(4.4, 0, 4.0)]:
		spawn_node("bush", FERN, _height_local(local), 0.9, rng.randf_range(0, TAU))
	# Camp props: the landing spot reads as a place to build, not an empty plane.

## GDD "First Bond": the injured sea-pup Tide-Puck is pinned under planks
## from the wreck, a few steps down the beach from where the castaway wakes.
func _build_wreck_and_companion() -> void:
	companion = TidePuck.new()
	companion.name = "TidePuck"
	add_child(companion)
	companion.global_position = _height_local(WRECK_LOCAL)
	companion.rotation.y = PI * 0.25
	companion.player = player
	companion.hud = hud
	companion.harvest = harvest
	companion.haul_multiplier = func() -> int: return 2 if store.boost_active("haul_double") else 1
	companion.height_at = player.height_at
	harvest.companion = companion
	var planks: Array[Node3D] = []
	var plank_path := KENNEY + "resource-planks.glb"
	# Two broken deck boards leaning across the pup's back, one pinning its tail.
	var layout := [
		[Vector3(-0.42, 0.3, -0.25), 0.4, 0.55],
		[Vector3(0.1, 0.36, -0.45), -0.35, -0.35],
		[Vector3(-0.1, 0.08, -0.85), 1.3, 0.1],
	]
	for entry in layout:
		var plank := _prop(plank_path, WRECK_LOCAL, 0.16, entry[1])
		plank.global_position += entry[0]
		plank.rotation.z = entry[2]
		_tint(plank, DRIFTWOOD)
		IslesArtDirection.apply(plank, _key_light())
		planks.append(plank)
	companion.pin_under(planks)
	var barrel := _prop(PIRATE + "Prop_Barrel.glb", WRECK_LOCAL + Vector3(-1.4, 0, -0.9), 0.9, 0.4)
	barrel.rotation.z = PI * 0.5
	barrel.global_position.y += 0.3
	IslesArtDirection.apply(barrel, _key_light())

var _first_palm_done := false

func _on_first_harvest(node: HarvestNode) -> void:
	if _first_palm_done or node.family not in ["palm", "tree"]:
		return
	_first_palm_done = true
	hud.subtitle("One palm down.\nWood enough to start again.", 4.0)

func _key_light() -> Vector3:
	return -IslesArtDirection.sun_rays()

func _tint(root: Node, tint: Color) -> void:
	for child in root.find_children("*", "MeshInstance3D", true, false):
		var mesh_instance := child as MeshInstance3D
		for i in mesh_instance.get_surface_override_material_count():
			var source := mesh_instance.get_active_material(i) as BaseMaterial3D
			if source == null:
				continue
			var material := source.duplicate() as BaseMaterial3D
			material.albedo_color = source.albedo_color * tint
			if root is HarvestNode and (root as HarvestNode).family == "palm":
				material.albedo_texture = PALM_BARK
			mesh_instance.set_surface_override_material(i, material)

func _prop(path: String, local: Vector3, height: float, yaw := 0.0) -> Node3D:
	var node: Node3D = (load(path) as PackedScene).instantiate()
	add_child(node)
	node.global_position = _height_local(local)
	node.rotation.y = yaw
	node.scale = Vector3.ONE * _fit_scale(path, height)
	return node

func _refresh_obstacles() -> void:
	var list: Array = []
	for node in get_tree().get_nodes_in_group("harvest_node"):
		var harvest_node := node as HarvestNode
		list.append([harvest_node.global_position, harvest_node.collision_radius])
	player.obstacles = list

func _process(delta: float) -> void:
	if player == null:
		return
	player.move_input = hud.move_vector()
	if hud and objectives:
		var available := go_target() != Vector3.INF or str(objectives.current().get("id", "")) in ["campfire", "lean_to"]
		if available != hud.go_available:
			hud.go_available = available
			hud.queue_redraw()
	if _going:
		_drive_go(delta)
	if not _wreck_hint_done and companion and companion.state == TidePuck.State.TRAPPED:
		var near := companion.global_position - player.global_position
		near.y = 0.0
		if near.length() < 7.0:
			_wreck_hint_done = true
			hud.subtitle("Wait. That sound... beneath the wreckage.\nSomething's still alive.", 4.5)
	if _client != null and _client.is_authenticated():
		_move_clock += delta
		if player.move_input.length() > 0.1 and _move_clock >= MOVE_INTERVAL:
			_move_clock = 0.0
			var forward := player.flat_forward()
			var right := Vector3(-forward.z, 0.0, forward.x)
			var wish := (right * player.move_input.x - forward * player.move_input.y).normalized()
			_client.request_move(wish.x, wish.z)

# --- Live session -----------------------------------------------------------

func _start_session() -> void:
	_client = Protocol.new()
	add_child(_client)
	var game_manager := get_node_or_null("/root/GameManager")
	if game_manager and game_manager.has_method("bind_protocol"):
		game_manager.call("bind_protocol", _client)
	_client.authenticated.connect(func(_user_id: String) -> void: hud.toast("Connected"))
	_client.player_state_received.connect(_on_player_state)
	_client.world_chunk_received.connect(_on_world_chunk)
	_client.command_rejected.connect(func(_id: String, code: String) -> void: hud.toast("Server: " + code))
	harvest.server_gather = func(resource_id: String) -> String: return _client.request_gather(resource_id)
	if companion:
		companion.autonomous_work = false
	if camp:
		camp.live = true
	if silas_camp:
		silas_camp.live = true
	hud.show_camp = true
	# Authored nodes become scenery; only server resources are harvestable.
	for node in get_tree().get_nodes_in_group("harvest_node"):
		node.remove_from_group("harvest_node")
	_client.configure(_endpoint, _token)
	_client.connect_to_server()
	var base := IslesStore.http_base(_endpoint)
	if not base.is_empty() and _client.has_method("_is_safe_authenticated_url") and _client.call("_is_safe_authenticated_url", _endpoint):
		store.configure_live(base, _token)
		retention.token_refresher = _refresh_access
		retention.configure_live(base, _token)
		store.token_refresher = _refresh_access
		_start_survival_live(base)

## Live island loop: camp, raft, hauls and chapter milestones on the server.
func _start_survival_live(base: String) -> void:
	survival_live = SurvivalLive.new()
	survival_live.name = "SurvivalLive"
	if live_request_sender.is_valid():
		survival_live.request_sender = live_request_sender
	add_child(survival_live)
	camp.server_build = func(recipe_id: String, spot: Vector3, yaw: float) -> void:
		survival_live.build(recipe_id, bay.to_local(spot), yaw)
	silas_camp.server_deliver = survival_live.deliver_raft
	survival_live.built.connect(func(recipe_id: String, local: Vector3, yaw: float) -> void:
		camp.place(recipe_id, _height_local(local), yaw, true))
	survival_live.delivered.connect(silas_camp.complete_delivery)
	survival_live.hauled.connect(func(quantity: int) -> void:
		hud.toast("Tide-Puck hauled %d wood" % quantity))
	survival_live.rewarded.connect(store.refresh)
	survival_live.voyage_recorded.connect(func(result: Dictionary) -> void:
		var best = result.get("best", {})
		if crew and best is Dictionary:
			crew.restore_best(float(best.get("seconds", 0.0)), int(best.get("stars", 0))))
	survival_live.failed.connect(func(code: String) -> void:
		if code == "INSUFFICIENT_INVENTORY":
			hud.toast("Not enough supplies yet")
		elif code not in ["STEP_OUT_OF_ORDER", "ALREADY_BUILT", "HAUL_COOLDOWN", "NOT_BONDED"]:
			hud.toast("Server: " + code))
	survival_live.progress_loaded.connect(_apply_live_progress)
	survival_live.token_refresher = _refresh_access
	survival_live.configure(base, _token)

func _apply_live_progress(progress: Dictionary) -> void:
	# Authoritative choice and raft price before any delivery is offered.
	var choice: Variant = progress.get("choice")
	if choice is String and crystal:
		crystal.restore(choice)
	var cost: Variant = progress.get("raftCost")
	if cost is Dictionary:
		for key in cost:
			var item := str(key).trim_prefix("resource.")
			silas_camp.raft_cost["fibre" if item == "herb" else item] = int(cost[key])
	for entry in progress.get("camp", []):
		var id := str(entry.get("structureId", ""))
		if not camp.placed.has(id):
			camp.place(id, _height_local(Vector3(float(entry.get("x", 0)), 0, float(entry.get("z", 0)))), float(entry.get("yaw", 0)), false)
	if bool(progress.get("companion", {}).get("bonded", false)) and companion.state == TidePuck.State.TRAPPED:
		companion.state = TidePuck.State.FOLLOW
		for plank in companion._planks:
			plank.visible = false
	var steps: Array = progress.get("steps", [])
	if "deliver" in steps and silas_camp.stage < SilasCamp.Stage.DELIVERED:
		# Restore quietly (no delivery dialogue on a reload).
		silas_camp.reveal()
		silas_camp._finish_raft()
		silas_camp._set_stage(SilasCamp.Stage.DELIVERED)
		silas_camp._spawn_privateer()
	if "privateer" in steps:
		chapter3 = 3
		silas_camp.sailed = true
	elif "reef" in steps:
		chapter3 = maxi(chapter3, 1)
	_restore_chapter4(steps)

## Walks from `from` along `dir` (bay-local) to the last dry point, then
## `inset` metres back from the waterline (negative = out over the water).
func _shore_local(from: Vector3, dir: Vector3, inset: float) -> Vector3:
	var water: float = bay.water_level()
	var p := from
	for i in 120:
		var next := p + dir.normalized() * 0.25
		var w := bay.to_global(next)
		if bay.terrain_height_at(w.x, w.z) < water + 0.05:
			break
		p = next
	return p - dir.normalized() * inset

## Chapter 4 capture poses: story state is set directly (no server).
const DOCK_LOCAL := Vector3(5.0, 0.0, 2.0)
const TOWER_LOCAL := SILAS_LOCAL + Vector3(-5.0, 0.0, -4.0)

func _capture_chapter4(pose: String) -> void:
	crystal.choose("shatter", false)
	for plank in companion._planks:
		plank.visible = false
	companion.state = TidePuck.State.FOLLOW
	_wreck_hint_done = true
	camp.place("campfire", _height_local(Vector3(-0.4, 0, 2.6)), 0.0, false)
	camp.place("lean_to", _height_local(Vector3(-1.4, 0, 4.4)), PI * 0.1, false)
	silas_camp.reveal()
	silas_camp._set_stage(SilasCamp.Stage.DELIVERED)
	silas_camp._finish_raft()
	silas_camp.set_process(false)
	chapter3 = 3
	if pose == "ch4_bottle":
		crew._process(0.0)
		var b_local: Vector3 = bay.to_local(crew.bottle.global_position)
		_place_facing(b_local + Vector3(1.6, 0, 1.2), crew.bottle.global_position, -0.62, true)
		hud.subtitle("Something glints in the wash. A bottle, corked and sealed.", 6.0)
		return
	if pose == "ch4_choice":
		_place_facing(WRECK_LOCAL + Vector3(4.6, 0, -1.2), crew.bottle.global_position, -0.3, false)
		crew.read_bottle(false)
		crew.open_choice()
		hud.subtitle("", 0.0)
		return
	crew.read_bottle(false)
	crew.choose("wren", false)
	var dock_local := _shore_local(DOCK_LOCAL, Vector3(0, 0, -1), -1.2)
	var dock_at := _height_local(dock_local)
	dock_at.y = maxf(dock_at.y, bay.water_level() + 0.25)
	camp.place("dock", dock_at, PI, false)
	match pose:
		"ch4_dock":
			_place_facing(dock_local + Vector3(2.6, 0, 4.4), camp.placed["dock"].global_position, -0.3, false)
			hud.subtitle("A proper dock. Now the cutter has a home port.", 6.0)
		"ch4_rescue", "ch4_fight":
			start_sailing("gull_rock")
			if pose == "ch4_rescue":
				# Castaway off the starboard bow, in the chase camera's view.
				var target := sail._castaways[0]
				var t_local: Vector3 = sail.bay.to_local(target.global_position)
				var at := t_local + Vector3(-10.0, 0, 13.0)
				var d := t_local + Vector3(-10.0, 0, 0) - at
				sail._place(sail.player_ship, at, atan2(-d.x, -d.z))
				sail.speed = 4.0
				sail.rescue_seconds = 41.0
				sail._update_camera(1.0, true)
			else:
				for raft in sail._castaways:
					sail._pick_up(raft)
				sail.debug_engage(30.0)
			hud.subtitle("", 0.0)
		"ch4_muster", "ch4_roster", "ch4_cliff":
			crew.voyage = 3
			crew.crew_home(silas_camp.global_position)
			for sailor in crew.crew_nodes:
				look.outline(sailor)
			var fire := silas_camp.global_position
			if pose == "ch4_cliff":
				crew.muster(false)
				camp.place("watchtower", _height_local(TOWER_LOCAL), 0.4, false)
				crew.play_cliffhanger(camp.placed["watchtower"], _height_local(FLEET_LOCAL) * Vector3(1, 0, 1) + Vector3(0, bay.water_level(), 0))
			else:
				_place_facing(SILAS_LOCAL + Vector3(2.0, 0, -4.4), fire + Vector3(0, 1.0, 2.4), -0.16, false)
				if pose == "ch4_roster":
					crew.open_roster()
					hud.subtitle("", 0.0)
				else:
					hud.subtitle("WREN: Captain! We thought the Leviathan had you.\nTOBIAS: Takes more than a sea monster.", 6.0)

## Quiet Chapter 4 restore from server milestones (no dialogue or cutscene).
func _restore_chapter4(steps: Array) -> void:
	if crew == null:
		return
	if "bottle" in steps:
		crew.read_bottle(false)
	if "castaways" in steps:
		crew.voyage = maxi(crew.voyage, 2)
	if "gull_rock" in steps:
		crew.voyage = 3
		crew.crew_home(silas_camp.global_position)
	if "muster" in steps:
		crew.muster(false)
	if "watchtower" in steps:
		crew.cliffhanger_seen = true

## Single-flight access-token renewal for the HTTP clients (POST /auth/refresh;
## the refresh token rotates). Callbacks get (ok, access_token).
var _refresh_waiters: Array[Callable] = []
var _refresh_http: HTTPRequest

func _refresh_access(done: Callable) -> void:
	_refresh_waiters.append(done)
	if _refresh_waiters.size() > 1:
		return
	var base := IslesStore.http_base(_endpoint)
	if base.is_empty() or _refresh.is_empty():
		_finish_refresh(false)
		return
	if _refresh_http == null:
		_refresh_http = HTTPRequest.new()
		_refresh_http.timeout = 15.0
		_refresh_http.max_redirects = 0
		add_child(_refresh_http)
		_refresh_http.request_completed.connect(func(result: int, code: int, _h: PackedStringArray, raw: PackedByteArray) -> void:
			var decoded = JSON.parse_string(raw.get_string_from_utf8())
			var ok := result == HTTPRequest.RESULT_SUCCESS and code >= 200 and code < 300 and decoded is Dictionary \
				and decoded.get("accessToken") is String and decoded.get("refreshToken") is String \
				and not str(decoded["accessToken"]).is_empty() and not str(decoded["refreshToken"]).is_empty()
			if ok:
				_token = decoded["accessToken"]
				_refresh = decoded["refreshToken"]
			_finish_refresh(ok))
	var err := _refresh_http.request(base + "/auth/refresh", PackedStringArray(["Content-Type: application/json", "Accept: application/json"]), HTTPClient.METHOD_POST, JSON.stringify({"refreshToken": _refresh}))
	if err != OK:
		_finish_refresh(false)

func _finish_refresh(ok: bool) -> void:
	var waiters := _refresh_waiters.duplicate()
	_refresh_waiters.clear()
	for w in waiters:
		w.call(ok, _token)

func _on_player_state(state: Dictionary) -> void:
	harvest.apply_server_inventory(state.get("inventory"))
	var x = state.get("x")
	var y = state.get("y")
	if not (x is int or x is float) or not (y is int or y is float):
		return
	var chunk := Vector2i(floori(float(x) / CHUNK_SIZE), floori(float(y) / CHUNK_SIZE))
	if chunk != _chunk:
		_chunk = chunk
		var centre := Vector3((float(chunk.x) + 0.5) * CHUNK_SIZE, 0.0, (float(chunk.y) + 0.5) * CHUNK_SIZE)
		bay.relocate(centre - COASTAL_CHUNK_ANCHOR)
		_client.request_world_chunk(chunk.x, chunk.y)
	player.reconcile(Vector2(float(x), float(y)))

func _on_world_chunk(_request_id: String, chunk: Dictionary) -> void:
	var seen := {}
	for resource in chunk.get("resources", []):
		if not resource is Dictionary or not resource.get("id") is String:
			continue
		var id: String = resource["id"]
		seen[id] = true
		if _server_nodes.has(id):
			continue
		var kind := str(resource.get("type", "wood"))
		var world := Vector3(float(resource.get("x", 0)), 0.0, float(resource.get("y", 0)))
		world.y = bay.terrain_height_at(world.x, world.z)
		var node: HarvestNode
		if kind == "stone":
			node = spawn_node("rock", ROCK, world, 1.2, 0.0)
		elif kind in ["iron", "ore"]:
			node = spawn_node("ore", ROCK, world, 1.5, 0.0)
			_tint(node, Color(0.62, 0.42, 0.34))
		elif kind == "herb":
			node = spawn_node("bush", FERN, world, 0.9, 0.0)
		else:
			node = spawn_node("palm", PALM, world, 6.4, float(id.hash() % 628) / 100.0)
		node.server_id = id
		node.respawn_seconds = 0.0
		_server_nodes[id] = node
	for id in _server_nodes.keys():
		if not seen.has(id):
			_server_nodes[id].queue_free()
			_server_nodes.erase(id)
	_refresh_obstacles()

## In-game admin mode (only when the boot screen signed in an administrator).
func open_admin(tab := "story") -> AdminPanel:
	if not IslesAdmin.active():
		return null
	if is_instance_valid(_admin_panel):
		_admin_panel.show_tab(tab)
		return _admin_panel
	_admin_panel = AdminPanel.new()
	_admin_panel.tab = tab
	hud.overlay_open = true
	_admin_panel.tree_exiting.connect(func() -> void: hud.overlay_open = false)
	_admin_panel.story_changed.connect(_reload_after_admin)
	hud.add_child(_admin_panel)
	return _admin_panel

## A story skip changes server progress; rebuild the island from the server
## so every scene, objective and camp spot matches the new position.
func _reload_after_admin() -> void:
	if _token.is_empty() or not is_inside_tree():
		return
	var fresh = (load("res://gameplay/survival/survival_island.tscn") as PackedScene).instantiate()
	fresh.begin_authenticated_session(_endpoint, _token, _refresh)
	if _client:
		_client.queue_free()
	get_tree().root.add_child(fresh)
	get_tree().current_scene = fresh
	queue_free()

func _open_camp() -> void:
	if _token.is_empty():
		return
	var camp = (load("res://gameplay/vertical_slice.tscn") as PackedScene).instantiate()
	camp.begin_authenticated_session(_endpoint, _token, _refresh)
	if _client:
		_client.queue_free()
	get_tree().root.add_child(camp)
	get_tree().current_scene = camp
	queue_free()

# --- Capture hooks (render tests) ------------------------------------------

## Admin panel render with a canned admin API (no network).
func _capture_admin(tab: String) -> void:
	IslesAdmin.begin("http://127.0.0.1:9", "capture", "u-admin", "captain")
	var replies := {
		"/admin/api/players/u-admin": {"story": {"steps": ["wreck", "feed", "crystal", "campfire", "lean_to", "smoke", "talk", "deliver", "launch", "reef", "privateer", "bottle"]}},
		"/admin/api/warden/cases": {"cases": [
			{"userId": "u1", "username": "reefrunner", "status": "quarantined", "score": 91, "reason": "DUPLICATE_EXPLOIT, GAIN_RATE_CAP"},
			{"userId": "u2", "username": "gullking", "status": "shadow_limited", "score": 64, "reason": "SPEED_TELEPORT"},
			{"userId": "u3", "username": "tidewalker", "status": "watch", "score": 33, "reason": "HOARD_OUTLIER"}]},
	}
	var panel := AdminPanel.new()
	panel.tab = tab
	panel.request_sender = func(_m: int, path: String, _b: Variant, done: Callable) -> void: done.call(200, replies.get(path.split("?")[0], {}))
	hud.overlay_open = true
	hud.add_child(panel)

## Places the player for a named screenshot.
func capture_pose(pose: String) -> void:
	retention.save_path = "user://capture_retention.cfg"
	if pose in ["sail_reef", "sail_fight", "sail_broadside", "sail_sink", "camp_dusk", "camp_close", "smoke_view", "silas_meet", "silas_fp", "privateer", "raft_build", "companion_work"]:
		crystal.choose("shatter", false)
	if pose.begins_with("admin_"):
		_capture_admin(pose.trim_prefix("admin_"))
		return
	match pose:
		"fp_beach":
			_place(Vector3(1.0, 0, 0.6), PI * 1.4, -0.04, true)
		"fp_under_tree":
			_place(Vector3(1.7, 0, 5.5), PI * 1.15, 0.32, true)
		"tp_under_tree":
			_place(Vector3(1.7, 0, 5.5), PI * 0.8, -0.18, false)
		"tp_beach":
			_place(Vector3(1.0, 0, 0.6), PI * 1.4, -0.2, false)
		"harvest":
			_place(Vector3(3.3, 0, 3.9), PI, -0.12, true)
		"wreck_fp":
			_place_facing(WRECK_LOCAL + Vector3(1.3, 0, 1.5), companion.global_position, -0.42, true)
		"wreck_tp":
			_place_facing(WRECK_LOCAL + Vector3(2.4, 0, 2.6), companion.global_position, -0.2, false)
		"bonded_fp":
			companion.state = TidePuck.State.FOLLOW
			_wreck_hint_done = true
			for plank in companion._planks:
				plank.visible = false
			_place_facing(WRECK_LOCAL + Vector3(1.1, 0, 1.3), companion.global_position, -0.38, true)
			companion.rotation.y = atan2(player.global_position.x - companion.global_position.x, player.global_position.z - companion.global_position.z)
			companion.set_process(false)
			companion._play("Yes")
			hud.subtitle("Here, eat. I'll call you Tide-Puck.", 6.0)
		"camp_dusk":
			_wreck_hint_done = true
			companion.state = TidePuck.State.FOLLOW
			for plank in companion._planks:
				plank.visible = false
			var fire_spot := _height_local(Vector3(-0.4, 0, 2.6))
			camp.place("campfire", fire_spot, 0.0, false)
			camp.place("lean_to", _height_local(Vector3(-1.4, 0, 4.4)), PI * 0.1, false)
			companion.global_position = fire_spot + Vector3(0.7, 0, 0.5)
			companion.global_position.y = bay.terrain_height_at(companion.global_position.x, companion.global_position.z)
			companion.set_process(false)
			companion._play("Idle")
			_place_facing(Vector3(2.4, 0, 0.6), fire_spot + Vector3(-0.4, 0.4, 0.8), -0.2, false)
			var sun := bay.get_node_or_null("WarmSun") as DirectionalLight3D
			if sun:
				sun.light_color = Color(1.0, 0.62, 0.42)
				sun.light_energy = 0.9
			hud.subtitle("A roof of sailcloth from the wreck. Tonight we sleep dry.", 6.0)
		"camp_close":
			_wreck_hint_done = true
			var spot := _height_local(Vector3(-1.4, 0, 4.4))
			camp.place("lean_to", spot, PI * 0.1, false)
			camp.place("campfire", _height_local(Vector3(-0.4, 0, 2.6)), 0.0, false)
			_place_facing(Vector3(0.6, 0, 1.4), spot + Vector3(0, 0.8, 0), -0.1, false)
		"smoke_view", "silas_meet", "silas_fp", "privateer", "raft_build":
			_wreck_hint_done = true
			companion.state = TidePuck.State.FOLLOW
			for plank in companion._planks:
				plank.visible = false
			camp.place("campfire", _height_local(Vector3(-0.4, 0, 2.6)), 0.0, false)
			camp.place("lean_to", _height_local(Vector3(-1.4, 0, 4.4)), PI * 0.1, false)
			silas_camp.reveal()
			var silas_at := silas_camp.silas.global_position
			match pose:
				"smoke_view":
					_place_facing(Vector3(12.0, 0, 3.0), silas_at + Vector3(0, 6.0, 0), 0.2, false)
					hud.subtitle("Smoke inland. Someone's made camp.\nUTC privateers? Or someone worth trusting?", 6.0)
				"silas_meet":
					_place_facing(SILAS_LOCAL + Vector3(1.2, 0, -3.6), silas_at + Vector3(0, 1.0, 0), -0.12, false)
					silas_camp._set_stage(SilasCamp.Stage.FOUND)
					companion.global_position = player.global_position + Vector3(0.9, 0, 0.4)
					companion.global_position.y = bay.terrain_height_at(companion.global_position.x, companion.global_position.z)
					companion.set_process(false)
					silas_camp.silas.rotation.y = atan2(player.global_position.x - silas_at.x, player.global_position.z - silas_at.z)
					silas_camp.set_process(false)
					hud.subtitle(SilasCamp.TALK_BEATS[2], 6.0)
				"silas_fp":
					_place_facing(SILAS_LOCAL + Vector3(1.6, 0, -0.8), silas_at + Vector3(0, 1.45, 0), 0.0, true)
					silas_camp._set_stage(SilasCamp.Stage.FOUND)
					silas_camp.silas.rotation.y = atan2(player.global_position.x - silas_at.x, player.global_position.z - silas_at.z)
					silas_camp.set_process(false)
					silas_camp._play("Wave")
					hud.subtitle(SilasCamp.TALK_BEATS[1], 6.0)
				"raft_build":
					silas_camp._set_stage(SilasCamp.Stage.TALKED)
					silas_camp.set_process(false)
					var raft_at := silas_camp.raft.global_position
					_place_facing(SILAS_LOCAL + Vector3(5.6, 0, -0.6), raft_at, -0.4, true)
					hud.set_count("wood", 8)
					hud.set_count("fibre", 4)
					silas_camp.interact()
				"privateer":
					silas_camp._set_stage(SilasCamp.Stage.DELIVERED)
					silas_camp._finish_raft()
					silas_camp._spawn_privateer()
					silas_camp.set_process(false)
					var ship := silas_camp.privateer.global_position
					_place_facing(SILAS_LOCAL + Vector3(4.0, 0, 1.2), ship + Vector3(0, 3.0, 0), -0.02, true)
					hud.subtitle(SilasCamp.DELIVER_BEATS[1], 6.0)
		"companion_work":
			var palm := _nearest_node(_height_local(Vector3(3.4, 0, 5.4)))
			if palm:
				var toward := _height_local(Vector3(1.4, 0, 4.6)) - palm.global_position
				toward.y = 0.0
				companion.global_position = palm.global_position + toward.normalized() * (palm.collision_radius + 0.45)
				companion.work_target = palm
				companion.debug_set_state(TidePuck.State.WORK)
				_place_facing(Vector3(6.2, 0, 2.4), palm.global_position + Vector3(-0.6, 0, 0.0), -0.14, false)
				harvest.auto_work = false
				_wreck_hint_done = true
				hud.subtitle("Tide-Puck chews through a palm and hauls the wood back.", 6.0)
		"chest":
			_bond_for_capture()
			if OS.get_environment("IOM_CHEST_FP") == "1":
				_place_facing(WRECK_LOCAL + Vector3(2.9, 0, -0.1), crystal.global_position, -0.55, true)
			else:
				_place_facing(WRECK_LOCAL + Vector3(4.6, 0, -2.6), crystal.global_position, -0.3, false)
			hud.subtitle("A UTC chest, split open on the rocks.\nSomething inside is humming.", 6.0)
		"sail_reef", "sail_fight", "sail_broadside", "sail_sink":
			for plank in companion._planks:
				plank.visible = false
			companion.state = TidePuck.State.FOLLOW
			_wreck_hint_done = true
			silas_camp.reveal()
			silas_camp._set_stage(SilasCamp.Stage.DELIVERED)
			silas_camp._finish_raft()
			start_sailing()
			if pose != "sail_reef":
				sail.debug_engage(30.0)
				if pose == "sail_broadside":
					sail.fire("starboard")
				elif pose == "sail_sink":
					sail.enemy_hull = 0.0
					sail._sink_enemy()
			if pose != "sail_reef":
				hud.subtitle("", 0.0)
		"ch4_bottle", "ch4_choice", "ch4_dock", "ch4_rescue", "ch4_fight", "ch4_muster", "ch4_roster", "ch4_cliff":
			_capture_chapter4(pose)
		"choice":
			_bond_for_capture()
			_place_facing(WRECK_LOCAL + Vector3(2.6, 0, -0.2), crystal.global_position, -0.35, false)
			crystal.interact()
		"crystal_shatter":
			# Motion evidence: the shatter burst plays about 1.2 s into the clip.
			_bond_for_capture()
			_place_facing(WRECK_LOCAL + Vector3(4.6, 0, -2.6), crystal.global_position, -0.3, false)
			get_tree().create_timer(1.2).timeout.connect(func() -> void: crystal.choose("shatter"))
		"go":
			_bond_for_capture()
			crystal.choose("keep", false)
			_place(Vector3(1.6, 0, 0.0), PI * 1.25, -0.2, false)
			_toggle_go()
		"ui_quests_calendar", "ui_quests_daily":
			_seed_capture_store("ui_pass")
			retention.days_claimed = 2
			retention.last_claim_day = "2000-01-01"
			retention.on_gathered("wood", 10)
			retention.on_gathered("stone", 4)
			retention._claimed_quests.clear()
			_place(Vector3(1.0, 0, 0.6), PI * 1.4, -0.2, false)
			open_quests(pose.trim_prefix("ui_quests_"))
		"ui_shop", "ui_pass", "ui_boosts", "cosmetics":
			_seed_capture_store(pose)
			if pose == "cosmetics":
				_wreck_hint_done = true
				harvest.auto_work = false
				_place(Vector3(1.2, 0, 1.6), PI * 1.2, -0.16, false)
				var fwd := Vector3(sin(player.yaw), 0, cos(player.yaw))
				companion.global_position = _height_local(Vector3(1.2, 0, 1.6) - fwd * 1.6 + Vector3(fwd.z, 0, -fwd.x) * 1.0)
				companion.debug_set_state(TidePuck.State.FOLLOW)
				companion.look_at(player.global_position, Vector3.UP, true)
				canopy.settle()
				return
			_place(Vector3(1.0, 0, 0.6), PI * 1.4, -0.2, false)
			open_store(pose.trim_prefix("ui_"))
	canopy.settle()

func _bond_for_capture() -> void:
	_wreck_hint_done = true
	companion.state = TidePuck.State.FOLLOW
	for plank in companion._planks:
		plank.visible = false
	companion.global_position = _height_local(WRECK_LOCAL + Vector3(2.0, 0, 0.6))
	companion.set_process(false)
	companion._play("Idle")
	hud.subtitle("", 0.0)

## Demo wallet for UI captures (kept out of the player's own save).
func _seed_capture_store(pose: String) -> void:
	store.save_path = "user://capture_store.cfg"
	store.pearls = 650
	store.owned["sail.crimson"] = true
	store.owned["outfit.corsair"] = true
	store.owned["skin.tidepuck.coral"] = true
	store.equipped["outfit"] = "outfit.corsair"
	store.equipped["companion_skin"] = "skin.tidepuck.coral"
	store.equipped["sail"] = "sail.crimson"
	store.pass_xp = 430
	store.claimed["1:free"] = true
	store.claimed["2:free"] = true
	if pose == "ui_boosts":
		store.boosts["haul_double"] = Time.get_unix_time_from_system() + 14 * 60
		store.ads_today = 1
	store.changed.emit()

func _place_facing(local: Vector3, target: Vector3, pitch: float, first_person: bool) -> void:
	var from := _height_local(local)
	var d := target - from
	_place(local, atan2(-d.x, -d.z), pitch, first_person)

func _nearest_node(point: Vector3) -> HarvestNode:
	var best: HarvestNode = null
	var best_d := INF
	for node in harvest.nodes():
		var d := node.global_position.distance_to(point)
		if d < best_d:
			best_d = d
			best = node
	return best

func _place(local: Vector3, yaw: float, pitch: float, first_person: bool) -> void:
	var world := _height_local(local)
	player.global_position = world
	player.yaw = yaw
	player.pitch = pitch
	player.set_first_person(first_person)
	player.set("_tp_blend", 0.0 if first_person else 1.0)
