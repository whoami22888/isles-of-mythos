class_name CampBuilder
extends Node
## First camp (GDD "lean-to and campfire", V3 3-10 min "base"): Palmon-style
## quick builds from what the player just harvested. The BUILD button shows
## the next recipe and its cost; tapping it places the piece a few steps in
## front of the player, where it rises plank by plank.
##
## Authority: offline this spends the local sandbox counters. In a live
## session the button is hidden and the existing server camp ("Camp &
## Quests") is the only place to build; no client-side spending or minting.

signal built(recipe_id: String)

const KENNEY := "res://assets/rebuild/kenney_survival/"
const FX := "res://assets/rebuild/fx/"
const RECIPES := [
	{"id": "campfire", "label": "FIRE", "name": "Campfire", "cost": {"wood": 3, "stone": 2},
		"parts": [["campfire-pit.glb", 0.55, Vector3.ZERO, 0.0]],
		"line": "Fire. Warmth. Tide-Puck curls up by the flames."},
	{"id": "lean_to", "label": "SHELTER", "name": "Lean-to", "cost": {"wood": 6, "fibre": 2},
		"parts": [["tent-canvas.glb", 1.8, Vector3.ZERO, 0.0], ["bedroll.glb", 0.22, Vector3(0.0, 0.0, 0.0), 0.0]],
		"line": "A roof of sailcloth from the wreck. Tonight we sleep dry."},
	# Chapter 4 outpost (canon: Mill, Dock, Forge, Watchtower...). Gated by `unlocked`.
	{"id": "dock", "label": "DOCK", "name": "Dock", "cost": {"wood": 10, "stone": 4}, "outpost": true,
		"parts": [["res://assets/rebuild/kenney_pirate/structure-platform-dock.glb", 1.3, Vector3.ZERO, 0.0]],
		"line": "A proper dock. Now the cutter has a home port."},
	{"id": "watchtower", "label": "TOWER", "name": "Watchtower", "cost": {"wood": 12, "stone": 6, "fibre": 3}, "outpost": true,
		"parts": [["res://assets/rebuild/kenney_pirate/tower-complete-small.glb", 5.2, Vector3.ZERO, 0.0]],
		"line": "From up here you can see half the sea."},
]
const PLACE_DISTANCE := 2.6
## Desaturated, darkened copy of the Kenney colormap (same UV atlas).
const WEATHERED := preload("res://assets/rebuild/kenney_survival/Textures/colormap_weathered.png")

var player: SurvivalPlayer
var hud: SurvivalHud
var island: Node3D
var height_at: Callable
var live := false
## Live sessions: (recipe_id, bay-local spot, yaw) -> server build; the
## structure is placed when the server accepts (SurvivalLive.built).
var server_build: Callable
var placed: Dictionary = {}
## recipe_id -> bool: whether the story has reached a gated (outpost) recipe.
var unlocked: Callable
## Shipwright perk (Chapter 4 choice "tobias"): outpost timber multiplier.
var outpost_wood_scale := 1.0
var _fire_lights: Array[OmniLight3D] = []
var _clock := 0.0
var _place_sound: AudioStream

func _ready() -> void:
	_place_sound = load("res://assets/rebuild/audio/impactPlank_medium_000.ogg")

func next_recipe() -> Dictionary:
	for recipe in RECIPES:
		if placed.has(recipe["id"]):
			continue
		if recipe.get("outpost", false) and not (unlocked.is_valid() and bool(unlocked.call(recipe["id"]))):
			return {}
		return recipe
	return {}

## Recipe cost after perks (the shipwright saves timber on outpost builds).
func cost_of(recipe: Dictionary) -> Dictionary:
	var cost: Dictionary = recipe.get("cost", {}).duplicate()
	if recipe.get("outpost", false) and cost.has("wood"):
		cost["wood"] = int(ceil(int(cost["wood"]) * outpost_wood_scale))
	return cost

func affordable(recipe: Dictionary) -> bool:
	if recipe.is_empty():
		return false
	var cost: Dictionary = cost_of(recipe)
	for item in cost:
		if hud.count(item) < int(cost[item]):
			return false
	return true

func _process(delta: float) -> void:
	if hud == null:
		return
	var recipe := next_recipe()
	hud.show_build = (not live or server_build.is_valid()) and not recipe.is_empty()
	if hud.show_build:
		hud.build_value = recipe["label"]
		hud.build_caption = _cost_text(cost_of(recipe))
		hud.build_enabled = affordable(recipe)
	_clock += delta
	for i in _fire_lights.size():
		if is_instance_valid(_fire_lights[i]):
			_fire_lights[i].light_energy = 2.2 + sin(_clock * 13.0 + i * 1.7) * 0.25 + sin(_clock * 7.3 + i) * 0.2

func _cost_text(cost: Dictionary) -> String:
	var parts: Array[String] = []
	for item in cost:
		parts.append("%d %s" % [int(cost[item]), str(item).substr(0, 1).to_upper()])
	return " ".join(parts)

## BUILD tapped. Returns the placed root or null.
func try_build() -> Node3D:
	var recipe := next_recipe()
	if recipe.is_empty() or (live and not server_build.is_valid()):
		return null
	if not affordable(recipe):
		hud.toast("Need %s" % _cost_text(cost_of(recipe)))
		return null
	if live:
		var at := player.global_position + player.flat_forward() * PLACE_DISTANCE
		server_build.call(recipe["id"], at, atan2(-player.flat_forward().x, -player.flat_forward().z) + PI)
		return null
	var cost: Dictionary = cost_of(recipe)
	for item in cost:
		hud.set_count(item, hud.count(item) - int(cost[item]), false)
	var spot := player.global_position + player.flat_forward() * PLACE_DISTANCE
	if height_at.is_valid():
		spot.y = height_at.call(spot.x, spot.z)
	return place(recipe["id"], spot, atan2(-player.flat_forward().x, -player.flat_forward().z) + PI)

func place(recipe_id: String, spot: Vector3, yaw: float, animate := true) -> Node3D:
	var recipe: Dictionary = {}
	for r in RECIPES:
		if r["id"] == recipe_id:
			recipe = r
	if recipe.is_empty():
		return null
	var root := Node3D.new()
	root.name = recipe["name"].replace(" ", "")
	island.add_child(root)
	root.global_position = spot
	root.rotation.y = yaw
	var delay := 0.0
	var shared_fit := 1.0
	for part in recipe["parts"]:
		var path: String = part[0] if str(part[0]).begins_with("res://") else KENNEY + part[0]
		var model: Node3D = (load(path) as PackedScene).instantiate()
		root.add_child(model)
		# Kit pieces that snap together (frame + canvas) share one scale.
		var fit: float = shared_fit if float(part[1]) <= 0.0 else float(part[1]) / maxf(model_height(model), 0.01)
		if float(part[1]) > 0.0 and shared_fit == 1.0:
			shared_fit = fit
		model.position = part[2] * fit
		model.rotation.y = part[3]
		# The weathered atlas is the Survival Kit's; Pirate Kit pieces keep theirs.
		if not str(part[0]).begins_with("res://"):
			weather(model, str(part[0]))
		# Sailcloth is a single-sided sheet: keep it double-sided PBR.
		if not str(part[0]).contains("canvas"):
			IslesArtDirection.apply(model, -IslesArtDirection.sun_rays())
		if animate:
			model.scale = Vector3(fit, 0.01, fit)
			var tween := model.create_tween()
			tween.tween_interval(delay)
			tween.tween_property(model, "scale", Vector3.ONE * fit, 0.45).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
			delay += 0.35
		else:
			model.scale = Vector3.ONE * fit
	if recipe_id == "campfire":
		light_fire(root)
	var audio := AudioStreamPlayer3D.new()
	root.add_child(audio)
	audio.stream = _place_sound
	audio.play()
	placed[recipe_id] = root
	if animate:
		hud.subtitle(recipe["line"], 4.5)
		player.kick(0.4)
	built.emit(recipe_id)
	if placed.size() == RECIPES.size() and animate:
		var tween := create_tween()
		tween.tween_interval(5.0)
		tween.tween_callback(func() -> void:
			hud.subtitle("Smoke inland. Someone's made camp.\nUTC privateers? Or someone worth trusting?\nStorm's coming. Good thing we've a roof.", 7.0))
	return root

## Flames, smoke, flickering light and crackle on a fire pit (also used by
## Silas's camp).
func light_fire(root: Node3D) -> void:
	var flames := GPUParticles3D.new()
	flames.name = "Flames"
	flames.amount = 18
	flames.lifetime = 0.7
	flames.position = Vector3(0, 0.12, 0)
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.12
	pm.direction = Vector3.UP
	pm.spread = 12.0
	pm.initial_velocity_min = 0.5
	pm.initial_velocity_max = 0.9
	pm.gravity = Vector3(0, 0.6, 0)
	pm.scale_min = 0.5
	pm.scale_max = 0.9
	var fade := Curve.new()
	fade.add_point(Vector2(0, 0.6))
	fade.add_point(Vector2(0.3, 1.0))
	fade.add_point(Vector2(1, 0.0))
	var fade_tex := CurveTexture.new()
	fade_tex.curve = fade
	pm.scale_curve = fade_tex
	pm.color = Color(1.0, 0.62, 0.25)
	flames.process_material = pm
	var quad := QuadMesh.new()
	quad.size = Vector2(0.45, 0.6)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.albedo_texture = load(FX + "flame_02.png")
	mat.vertex_color_use_as_albedo = true
	quad.material = mat
	flames.draw_pass_1 = quad
	root.add_child(flames)
	var smoke := GPUParticles3D.new()
	smoke.name = "Smoke"
	smoke.amount = 8
	smoke.lifetime = 2.6
	smoke.position = Vector3(0, 0.6, 0)
	var sm := ParticleProcessMaterial.new()
	sm.direction = Vector3.UP
	sm.spread = 8.0
	sm.initial_velocity_min = 0.5
	sm.initial_velocity_max = 0.8
	sm.gravity = Vector3(0.15, 0.1, 0)
	sm.scale_min = 0.8
	sm.scale_max = 1.6
	sm.color = Color(0.55, 0.53, 0.5, 0.35)
	smoke.process_material = sm
	var squad := QuadMesh.new()
	squad.size = Vector2(0.8, 0.8)
	var smat := StandardMaterial3D.new()
	smat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	smat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	smat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	smat.albedo_texture = load(FX + "smoke_01.png")
	smat.vertex_color_use_as_albedo = true
	squad.material = smat
	smoke.draw_pass_1 = squad
	root.add_child(smoke)
	var fire_light := OmniLight3D.new()
	fire_light.light_color = Color(1.0, 0.6, 0.3)
	fire_light.omni_range = 5.0
	fire_light.light_energy = 2.2
	fire_light.position = Vector3(0, 0.5, 0)
	root.add_child(fire_light)
	_fire_lights = _fire_lights.filter(func(l: OmniLight3D) -> bool: return is_instance_valid(l))
	_fire_lights.append(fire_light)
	var crackle := AudioStreamPlayer3D.new()
	crackle.stream = load("res://assets/rebuild/audio/campfire_crackle.ogg")
	crackle.unit_size = 4.0
	crackle.volume_db = -6.0
	crackle.autoplay = true
	root.add_child(crackle)
	if crackle.stream is AudioStreamOggVorbis:
		(crackle.stream as AudioStreamOggVorbis).loop = true

## The Kenney colormap is toy-bright; weather wood to driftwood and the
## canvas to old sailcloth so camp pieces sit with the wreck and the palms.
func weather(root: Node, part: String) -> void:
	var tint := Color(1.0, 0.97, 0.92) if part.contains("canvas") or part.contains("bedroll") else Color(0.9, 0.86, 0.82)
	for child in root.find_children("*", "MeshInstance3D", true, false):
		var mesh_instance := child as MeshInstance3D
		for i in mesh_instance.get_surface_override_material_count():
			var source := mesh_instance.get_active_material(i) as BaseMaterial3D
			if source == null:
				continue
			var material := source.duplicate() as BaseMaterial3D
			material.albedo_color = source.albedo_color * tint
			material.albedo_texture = WEATHERED
			material.cull_mode = BaseMaterial3D.CULL_DISABLED
			mesh_instance.set_surface_override_material(i, material)

func model_height(node: Node) -> float:
	var box := _aabb(node, Transform3D.IDENTITY)
	return box.size.y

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
