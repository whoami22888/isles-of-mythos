class_name ScatteredCrew
extends Node3D
## Chapter 4 "The Scattered Crew" (docs/design/chapter4.md): the message in a
## bottle, the second meaningful choice (who you save first), the dock that
## launches the Gull Rock rescue, the crew muster and roster, and the
## watchtower cliffhanger (the UTC flagship binding the Leviathan).
## One duck-typed interactable whose action follows the story state.

signal voyage_requested
signal choice_made(value: String)
signal mustered
signal cliffhanger_done
signal offer_requested

const BOTTLE := "res://assets/rebuild/kenney_pirate/bottle.glb"
const SHIP := "res://assets/rebuild/quaternius_pirate/Ship_Large.glb"
const TENTACLE := "res://assets/rebuild/quaternius_pirate/Enemy_Tentacle.glb"
const JEWEL := "res://assets/rebuild/kenney_platformer/jewel.glb"
const RANGE := 2.6
## A big green bottle, easy to spot on the sand (not highlighted).
const BOTTLE_LENGTH := 0.55
const CREW_RANGE := 4.0
const DOCK_RANGE := 5.0
const LETTER := "WREN: Captain, if this finds you: three of us live.\nWREN: The UTC hold us on Gull Rock. They're loading crystals. Come quick."
const OPTIONS := {
	"wren": {
		"title": "WREN, THE GUNNER",
		"tag": "Firepower",
		"body": "She'd rather swim than wait.\nYour guns reload 15% faster.",
		"line": "Wren first. Nobody lays a gun like her.",
	},
	"tobias": {
		"title": "TOBIAS, THE SHIPWRIGHT",
		"tag": "Builder",
		"body": "Old Tobias can't swim a stroke.\nOutpost builds need 25% less timber.",
		"line": "Tobias first. We'll need a shipwright to build a port.",
	},
}
## The rescued crew: name, Pirate Kit role, job, perk line.
const CREW := [
	{"id": "wren", "name": "Wren", "role": "crew_gunner", "job": "Gunner", "perk": "Guns reload 15% faster"},
	{"id": "tobias", "name": "Tobias", "role": "crew_hand", "job": "Shipwright", "perk": "Outpost builds need 25% less timber"},
	{"id": "grell", "name": "Grell", "role": "crew_tideborn", "job": "Tideborn scout", "perk": "Knows the old reef paths"},
]
const CLIFF_LINES := "SILAS: There. The flagship Sovereign... and chains, running into the storm.\nSILAS: They're not hunting the Leviathan, captain. They're BINDING it."

var player: SurvivalPlayer
var hud: SurvivalHud
var camp: CampBuilder
var silas: SilasCamp
var height_at: Callable
## Chapter 3 won? (bottle only washes up after the privateer is sunk).
var ready_for_chapter: Callable
var choice := ""
var bottle_read := false
## 0 not sailed, 1 sailing, 2 castaways aboard, 3 Gull Rock won.
var voyage := 0
var is_mustered := false
var cliffhanger_seen := false
var best_seconds := 0.0
var best_stars := 0
## Where the personal best is kept on this device ("" = not saved).
var best_path := ""
var bottle: Node3D
var crew_nodes: Array[Node3D] = []
var _dialog: Control
var _fleet: Node3D

func build(bottle_spot: Vector3) -> void:
	bottle = (load(BOTTLE) as PackedScene).instantiate()
	bottle.name = "MessageBottle"
	add_child(bottle)
	bottle.global_position = bottle_spot
	bottle.scale = Vector3.ONE * (BOTTLE_LENGTH / maxf(CrystalChoice._height_of(bottle), 0.01))
	bottle.rotation = Vector3(0.0, 0.4, PI * 0.42) # lying in the wash
	IslesArtDirection.apply(bottle, -IslesArtDirection.sun_rays())
	bottle.visible = false

func _process(_delta: float) -> void:
	if bottle and not bottle_read:
		bottle.visible = _chapter_open()

func _chapter_open() -> bool:
	return ready_for_chapter.is_valid() and bool(ready_for_chapter.call())

# --- Interactable ---------------------------------------------------------------

func _action() -> String:
	if player == null or _dialog != null:
		return ""
	if not _chapter_open():
		return ""
	if not bottle_read:
		return "bottle" if _near(bottle.global_position, RANGE) else ""
	if choice.is_empty():
		return "choose" if _near(bottle.global_position, RANGE) else ""
	var at_dock: bool = camp != null and camp.placed.has("dock") and _near(camp.placed["dock"].global_position, DOCK_RANGE)
	if voyage < 3:
		return "sail" if at_dock else ""
	if not crew_nodes.is_empty() and _near(crew_nodes[0].get_parent().global_position, CREW_RANGE):
		return "muster"
	# Replays stay open at the dock: beat your best, earn the 3-star sails, weekly board.
	return "sail" if at_dock else ""

func _near(at: Vector3, range_m: float) -> bool:
	var d := player.global_position - at
	d.y = 0.0
	return d.length() < range_m

func can_interact() -> bool:
	return not _action().is_empty()

func interaction_label() -> String:
	match _action():
		"bottle": return "OPEN"
		"choose": return "DECIDE"
		"sail": return "SAIL"
		"muster": return "CREW"
	return ""

func prompt_name() -> String:
	match _action():
		"bottle", "choose": return "Message in a bottle"
		"sail": return "Sail to Gull Rock"
		"muster": return "Your crew"
	return ""

func interact() -> void:
	match _action():
		"bottle":
			read_bottle()
		"choose":
			open_choice()
		"sail":
			voyage_requested.emit()
		"muster":
			open_roster()

# --- Story -------------------------------------------------------------------------

func read_bottle(announce := true) -> void:
	if bottle_read:
		return
	bottle_read = true
	bottle.visible = false
	if announce and hud:
		hud.subtitle(LETTER, 7.0)
		get_tree().create_timer(2.5).timeout.connect(open_choice)

func open_choice() -> void:
	if not choice.is_empty() or _dialog != null or hud == null:
		return
	var dialog := CrystalChoice.ChoiceDialog.new()
	dialog.title = "Who do you save first?"
	dialog.body = "Gull Rock is guarded. You can reach one of them before the UTC notice."
	dialog.options = [["wren", OPTIONS["wren"]], ["tobias", OPTIONS["tobias"]]]
	dialog.picked.connect(func(value: String) -> void: choose(value))
	_dialog = dialog
	hud.add_child(dialog)

func choose(value: String, announce := true) -> void:
	if not OPTIONS.has(value) or not choice.is_empty():
		return
	choice = value
	if is_instance_valid(_dialog):
		_dialog.queue_free()
	_dialog = null
	apply_perks()
	if announce and hud:
		hud.subtitle(OPTIONS[value]["line"] + "\nFirst, a dock. The cutter needs a home port.", 5.0)
	choice_made.emit(value)

## Server-authoritative restore of the choice.
func restore_choice(value: String) -> void:
	if not OPTIONS.has(value) or choice == value:
		return
	choice = ""
	bottle_read = true
	if bottle:
		bottle.visible = false
	choose(value, false)

func apply_perks() -> void:
	if camp:
		camp.outpost_wood_scale = 0.75 if choice == "tobias" else 1.0

## Gunner perk for the voyage.
func reload_scale() -> float:
	return 0.85 if choice == "wren" else 1.0

## Voyage won: the crew wait at Silas's fire.
func crew_home(spot: Vector3) -> void:
	if not crew_nodes.is_empty():
		return
	var group := Node3D.new()
	group.name = "Crew"
	add_child(group)
	group.global_position = spot
	# On the camp's beach side of the fire (behind it the plateau drops away).
	var offsets := [Vector3(-2.2, 0, -1.0), Vector3(-0.9, 0, -2.1), Vector3(2.8, 0, -0.6)]
	for i in CREW.size():
		var sailor := IslesPirateCast.spawn(CREW[i]["role"], 1.72)
		if sailor == null:
			continue
		group.add_child(sailor)
		sailor.position = offsets[i]
		if height_at.is_valid():
			var g := sailor.global_position
			sailor.global_position.y = float(height_at.call(g.x, g.z))
		# Facing the path up from the beach, where the captain arrives.
		sailor.look_at(Vector3(spot.x + 1.5, sailor.global_position.y, spot.z - 6.0), Vector3.UP, true)
		IslesArtDirection.apply(sailor, -IslesArtDirection.sun_rays())
		crew_nodes.append(sailor)

func open_roster() -> void:
	if _dialog != null or hud == null:
		return
	var lines: Array[String] = []
	for c in CREW:
		var star := "  (saved first)" if c["id"] == choice else ""
		lines.append("%s · %s · %s%s" % [c["name"], c["job"], c["perk"], star])
	if best_stars > 0:
		lines.append("Gull Rock rescue best: %ds  %s" % [int(best_seconds), "★".repeat(best_stars)])
	var dialog := CrystalChoice.ChoiceDialog.new()
	dialog.title = "Your crew"
	dialog.body = "\n".join(lines)
	dialog.options = [
		["muster", {"title": "ALL HANDS", "tag": "Crew", "body": "Welcome them to the fire.\nOne empty berth: recruit a friend\nwith your crew code."}],
		["offer", {"title": "SCATTERED CREW BUNDLE", "tag": "Shop", "body": "Wake Bosun's Coat, Mythos Wake\nsails and 250 pearls.\nCosmetic only."}],
	]
	dialog.picked.connect(func(value: String) -> void:
		if is_instance_valid(_dialog):
			_dialog.queue_free()
		_dialog = null
		if value == "offer":
			offer_requested.emit()
		muster())
	_dialog = dialog
	hud.add_child(dialog)

func muster(announce := true) -> void:
	if is_mustered:
		return
	is_mustered = true
	for sailor in crew_nodes:
		var anim := IslesPirateCast.find_player(sailor)
		if anim and anim.has_animation("Yes"):
			anim.play("Yes")
			anim.queue("Idle")
	if announce and hud:
		hud.subtitle("WREN: Aye, captain. All hands.\nSILAS: Now build a tower. I want eyes on that horizon.", 5.0)
	mustered.emit()

## The chapter's last beat, from the watchtower: the UTC flagship and the bound Leviathan.
func play_cliffhanger(tower: Node3D, sea_spot: Vector3) -> void:
	if cliffhanger_seen:
		return
	cliffhanger_seen = true
	_fleet = Node3D.new()
	_fleet.name = "CrystalFleet"
	add_child(_fleet)
	_fleet.global_position = sea_spot
	var ship: Node3D = (load(SHIP) as PackedScene).instantiate()
	ship.name = "Sovereign"
	_fleet.add_child(ship)
	ship.scale = Vector3.ONE * 2.2
	ship.rotation.y = PI * 0.35
	_darken(ship, Color(0.42, 0.42, 0.55))
	var tentacles: PackedScene = load(TENTACLE)
	var jewel: PackedScene = load(JEWEL)
	for i in 4:
		var t: Node3D = tentacles.instantiate()
		_fleet.add_child(t)
		var a := TAU * float(i) / 4.0 + 0.3
		t.position = Vector3(cos(a) * 12.0 + 24.0, -1.5, sin(a) * 8.0)
		t.scale = Vector3.ONE * (5.5 + i)
		t.rotation = Vector3(0.3 if i % 2 == 0 else -0.25, a, 0.2)
		# Storm-dark silhouettes against the haze.
		_darken(t, Color(0.16, 0.11, 0.22))
		var anim := IslesPirateCast.find_player(t)
		if anim and anim.get_animation_list().size() > 0:
			var clip: String = anim.get_animation_list()[0]
			anim.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
			anim.play(clip)
		var crystal: Node3D = jewel.instantiate()
		_fleet.add_child(crystal)
		crystal.position = t.position + Vector3(0, 2.0, 0)
		crystal.scale = Vector3.ONE * 3.0
		for mi in crystal.find_children("*", "MeshInstance3D", true, false):
			var m := StandardMaterial3D.new()
			m.albedo_color = Color(0.3, 0.12, 0.45)
			m.emission_enabled = true
			m.emission = Color(0.45, 0.15, 0.75)
			m.emission_energy_multiplier = 1.4
			(mi as MeshInstance3D).material_override = m
	IslesArtDirection.apply(_fleet, -IslesArtDirection.sun_rays())
	var cam := Camera3D.new()
	cam.name = "CliffhangerCam"
	cam.fov = 48.0
	cam.far = 1200.0
	add_child(cam)
	cam.global_position = tower.global_position + Vector3(0, 6.5, 0)
	cam.look_at(sea_spot + Vector3(14, 3, 0), Vector3.UP)
	var previous := get_viewport().get_camera_3d()
	cam.make_current()
	if hud:
		hud.subtitle(CLIFF_LINES, 7.5)
	get_tree().create_timer(8.0).timeout.connect(func() -> void:
		if is_instance_valid(previous):
			previous.make_current()
		cam.queue_free()
		if hud:
			hud.toast("Chapter 5: The Crystal Fleet, coming soon")
		cliffhanger_done.emit())

func _darken(root: Node, tint: Color) -> void:
	for child in root.find_children("*", "MeshInstance3D", true, false):
		var mi := child as MeshInstance3D
		for i in (mi.mesh.get_surface_count() if mi.mesh else 0):
			var m := mi.get_active_material(i) as BaseMaterial3D
			if m == null:
				continue
			var dark := m.duplicate() as BaseMaterial3D
			dark.albedo_color = m.albedo_color * tint
			mi.set_surface_override_material(i, dark)

## Records a finished rescue run; returns true for a new personal best.
func record_run(seconds: float, stars: int) -> bool:
	var better := best_stars == 0 or seconds < best_seconds
	if better:
		best_seconds = seconds
		best_stars = maxi(best_stars, stars)
		_save_best()
	return better

## Server best (live) or the device's saved best after a restart.
func restore_best(seconds: float, stars: int) -> void:
	if stars <= 0 or seconds <= 0.0:
		return
	if best_stars == 0 or seconds < best_seconds:
		best_seconds = seconds
		best_stars = maxi(best_stars, stars)
		_save_best()

func load_best() -> void:
	if best_path.is_empty():
		return
	var cfg := ConfigFile.new()
	if cfg.load(best_path) == OK:
		restore_best(float(cfg.get_value("gull_rock", "seconds", 0.0)), int(cfg.get_value("gull_rock", "stars", 0)))

func _save_best() -> void:
	if best_path.is_empty():
		return
	var cfg := ConfigFile.new()
	cfg.set_value("gull_rock", "seconds", best_seconds)
	cfg.set_value("gull_rock", "stars", best_stars)
	cfg.save(best_path)
