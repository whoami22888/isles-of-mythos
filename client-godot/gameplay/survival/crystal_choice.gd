class_name CrystalChoice
extends Node3D
## First meaningful choice (V3 / playbook: "first choice before minute five").
## After the bond, a cracked UTC chest in the wreck holds a dark-binding crystal.
## SHATTER: mercy. Silas trusts you (raft needs less timber).
## KEEP: power. Tide-Puck works 25% faster, but Silas is wary (more timber).
## The prop is plain set dressing: no glow or highlight.

signal chosen(value: String)

const CHEST := "res://assets/rebuild/kenney_pirate/chest.glb"
const JEWEL := "res://assets/rebuild/kenney_platformer/jewel.glb"
const RANGE := 2.4
const CHEST_HEIGHT := 0.62
const CRYSTAL_TINT := Color(0.22, 0.12, 0.34)
const OPTIONS := {
	"shatter": {
		"title": "SHATTER IT",
		"tag": "Mercy",
		"body": "Break the crystal. Whatever it binds goes free.\nSilas will trust you: the raft needs less timber.",
		"line": "Whatever it held is free now.\nTide-Puck stops trembling.",
		"silas": "SILAS: You broke a binding crystal? Ha! Then I'll trust you,\nSILAS: captain. Six logs will do, I've timber of my own.",
	},
	"keep": {
		"title": "KEEP IT",
		"tag": "Power",
		"body": "Pocket the crystal's cold hum.\nTide-Puck works 25% faster, but Silas will be wary.",
		"line": "Cold, humming power.\nTide-Puck works faster... and won't meet your eye.",
		"silas": "SILAS: That's UTC crystal on you. I can feel it.\nSILAS: Ten logs, captain. I'm not risking my neck cheap.",
	},
}

var player: SurvivalPlayer
## Ground height (x, z) -> y, so the spilled crystal rests on the sand.
var height_at: Callable
var hud: SurvivalHud
var objectives: ObjectiveTracker
var value := ""
var _jewel: Node3D
var _dialog: Control

func build(spot: Vector3, yaw: float) -> void:
	global_position = spot
	rotation.y = yaw
	var chest: Node3D = (load(CHEST) as PackedScene).instantiate()
	add_child(chest)
	chest.scale = Vector3.ONE * (CHEST_HEIGHT / maxf(_height_of(chest), 0.01))
	chest.rotation.z = 0.12 # half-sunk in the sand, tipped
	_jewel = (load(JEWEL) as PackedScene).instantiate()
	_jewel.scale = Vector3.ONE * (0.32 / maxf(_height_of(_jewel), 0.01))
	# Spilled on the sand beside the split chest.
	_jewel.position = Vector3(0.55, 0.1, 0.3)
	_jewel.rotation = Vector3(0.5, 0.3, 0.9)
	add_child(_jewel)
	if height_at.is_valid():
		var g := _jewel.global_position
		_jewel.global_position.y = float(height_at.call(g.x, g.z)) + 0.04
	for mi in _jewel.find_children("*", "MeshInstance3D", true, false):
		for i in mi.mesh.get_surface_count():
			var m := StandardMaterial3D.new()
			m.albedo_color = CRYSTAL_TINT
			m.metallic = 0.2
			m.roughness = 0.18
			mi.set_surface_override_material(i, m)
	IslesArtDirection.apply(chest, -IslesArtDirection.sun_rays())

static func _height_of(root: Node3D) -> float:
	var top := -INF
	var bottom := INF
	for mi in root.find_children("*", "MeshInstance3D", true, false):
		var b: AABB = (mi as MeshInstance3D).get_aabb()
		top = maxf(top, b.end.y)
		bottom = minf(bottom, b.position.y)
	return top - bottom if top > bottom else 1.0

func is_chosen() -> bool:
	return not value.is_empty()

func can_interact() -> bool:
	if is_chosen() or player == null or _dialog != null:
		return false
	if objectives and objectives.companion and not objectives.companion.is_bonded():
		return false
	return player.global_position.distance_to(global_position) < RANGE

func interaction_label() -> String:
	return "OPEN"

func prompt_name() -> String:
	return "UTC crystal chest"

func interact() -> void:
	_dialog = ChoiceDialog.new()
	_dialog.title = "A UTC binding crystal"
	_dialog.body = "Wedged in the privateer chest: the dark crystal the UTC uses to bind Mythos."
	_dialog.options = [["shatter", OPTIONS["shatter"]], ["keep", OPTIONS["keep"]]]
	_dialog.picked.connect(choose)
	hud.add_child(_dialog)

## Applies a choice (also used to restore a saved one, with announce = false).
func choose(choice: String, announce := true) -> void:
	if not OPTIONS.has(choice) or is_chosen():
		return
	value = choice
	if is_instance_valid(_dialog):
		_dialog.queue_free()
	_dialog = null
	if choice == "shatter":
		_jewel.visible = false
		if announce:
			_burst()
	else:
		_jewel.visible = false
	if announce and hud:
		hud.subtitle(OPTIONS[choice]["line"], 4.5)
	chosen.emit(choice)

## Server-authoritative restore: replaces any local (offline) choice.
func restore(choice: String) -> void:
	if not OPTIONS.has(choice) or value == choice:
		return
	value = ""
	choose(choice, false)

## Clears an offline-only choice so a signed-in player makes it for real.
func reset() -> void:
	value = ""
	if _jewel:
		_jewel.visible = true

func _burst() -> void:
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.amount = 40
	p.lifetime = 0.9
	p.explosiveness = 0.95
	p.direction = Vector3.UP
	p.spread = 70.0
	p.initial_velocity_min = 2.0
	p.initial_velocity_max = 4.0
	p.gravity = Vector3(0, -9.0, 0)
	p.scale_amount_min = 0.04
	p.scale_amount_max = 0.09
	var mesh := SphereMesh.new()
	mesh.radius = 0.5
	mesh.height = 1.0
	var m := StandardMaterial3D.new()
	m.albedo_color = CRYSTAL_TINT.lightened(0.25)
	mesh.material = m
	p.mesh = mesh
	p.position = _jewel.position
	add_child(p)
	p.emitting = true
	get_tree().create_timer(2.0).timeout.connect(p.queue_free)

## Two-card choice overlay.
class ChoiceDialog extends Control:
	signal picked(value: String)
	var title := ""
	var body := ""
	var options: Array = []

	func _ready() -> void:
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		mouse_filter = Control.MOUSE_FILTER_STOP
		var dim := ColorRect.new()
		dim.color = Color(0, 0, 0, 0.45)
		dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		add_child(dim)
		var col := VBoxContainer.new()
		col.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
		col.alignment = BoxContainer.ALIGNMENT_CENTER
		col.add_theme_constant_override("separation", 14)
		col.custom_minimum_size = Vector2(860, 0)
		col.position = Vector2(-430, -180)
		add_child(col)
		col.add_child(_label(title, 30, Color("#ffd166")))
		col.add_child(_label(body, 18, Color("#f1e4c8")))
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 18)
		col.add_child(row)
		for opt in options:
			var id: String = opt[0]
			var d: Dictionary = opt[1]
			var card := Button.new()
			card.custom_minimum_size = Vector2(420, 170)
			card.text = "%s\n%s\n\n%s" % [d["title"], d["tag"].to_upper(), d["body"]]
			card.add_theme_font_size_override("font_size", 17)
			card.add_theme_color_override("font_color", Color("#f1e4c8"))
			var tint := Color(0.16, 0.24, 0.3) if id == "shatter" else Color(0.26, 0.14, 0.3)
			for state in ["normal", "hover", "pressed", "focus"]:
				var sb := StyleBoxFlat.new()
				sb.bg_color = tint.lightened(0.12 if state == "hover" else (0.2 if state == "pressed" else 0.0))
				sb.border_color = Color("#ffd166") if state != "normal" else Color(1, 0.85, 0.55, 0.55)
				sb.set_border_width_all(2)
				sb.set_corner_radius_all(16)
				sb.set_content_margin_all(14)
				card.add_theme_stylebox_override(state, sb)
			card.pressed.connect(func() -> void: picked.emit(id))
			row.add_child(card)

	func _label(text: String, size: int, color: Color) -> Label:
		var l := Label.new()
		l.text = text
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.add_theme_font_size_override("font_size", size)
		l.add_theme_color_override("font_color", color)
		l.add_theme_constant_override("outline_size", 5)
		l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.7))
		return l
