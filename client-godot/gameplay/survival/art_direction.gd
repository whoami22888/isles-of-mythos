class_name IslesArtDirection
extends RefCounted
## One art direction for every CC0 kit model (Quaternius humans, props and
## tentacles, Kenney tools/drops/stump) so they stop reading as stock assets:
## all of them go through the project's stylized-PBR cel shader with a single
## warm-island palette ramp, rim light and the scene's real key-light
## direction. Photogrammetry (Poly Haven) scenery keeps its PBR materials and
## shares the same sun and grade instead.

const SHADOW_TINT := Color(0.46, 0.5, 0.62)
const MID_TINT := Color(0.93, 0.9, 0.82)
const HIGHLIGHT_TINT := Color(1.0, 0.97, 0.88)
const RIM := Color(1.0, 0.86, 0.62)

## Converts every opaque surface under root. key_light_dir points from the
## surface toward the sun (i.e. -sun.global_basis.z).
static func apply(root: Node, key_light_dir: Vector3, key_light_color: Color = Color(1.0, 0.93, 0.8)) -> int:
	var converted := 0
	for node in root.find_children("*", "MeshInstance3D", true, false):
		var mesh_instance := node as MeshInstance3D
		if mesh_instance.mesh == null:
			continue
		var override := mesh_instance.material_override
		if override != null and not CelStylizedPbrApplicator._should_skip(override):
			mesh_instance.material_override = null
		else:
			override = null
		for i in mesh_instance.mesh.get_surface_count():
			var source: Material = override if override != null else mesh_instance.get_active_material(i)
			if source == null or CelStylizedPbrApplicator._should_skip(source):
				continue
			var cel := CelStylizedPbrApplicator.make_cel_material(source, true)
			cel.set_shader_parameter("toon_shadow_tint", SHADOW_TINT)
			cel.set_shader_parameter("toon_mid_tint", MID_TINT)
			cel.set_shader_parameter("toon_highlight_tint", HIGHLIGHT_TINT)
			cel.set_shader_parameter("rim_color", RIM)
			cel.set_shader_parameter("rim_strength", 0.28)
			cel.set_shader_parameter("mobile_key_light_direction", key_light_dir.normalized())
			cel.set_shader_parameter("mobile_key_light_color", Vector3(key_light_color.r, key_light_color.g, key_light_color.b))
			mesh_instance.set_surface_override_material(i, cel)
			converted += 1
	return converted

## Direction toward the first DirectionalLight3D under root (or a default).
static func key_light_direction(root: Node) -> Vector3:
	for node in root.find_children("*", "DirectionalLight3D", true, false):
		var light := node as DirectionalLight3D
		if light.visible:
			return light.global_transform.basis.z.normalized()
	return Vector3(0.35, 0.82, 0.45).normalized()

## Multiplies the colour of a converted (or standard) surface; used for
## uniform tints and hit flashes.
static func get_color(material: Material) -> Color:
	if material is ShaderMaterial:
		var value: Variant = (material as ShaderMaterial).get_shader_parameter("base_color")
		return value if value is Color else Color.WHITE
	if material is BaseMaterial3D:
		return (material as BaseMaterial3D).albedo_color
	return Color.WHITE

static func set_color(material: Material, color: Color) -> void:
	if material is ShaderMaterial:
		(material as ShaderMaterial).set_shader_parameter("base_color", color)
	elif material is BaseMaterial3D:
		(material as BaseMaterial3D).albedo_color = color

## V3 key light: warm #FFF2D6, energy 1.8, pitch -38 deg, yaw 135 deg.
const SUN_COLOR := Color("#FFF2D6")
const SUN_ENERGY := 1.8
const SUN_PITCH_DEG := -38.0
const SUN_YAW_DEG := 135.0

static func configure_sun(light: DirectionalLight3D) -> void:
	light.light_color = SUN_COLOR
	light.light_energy = SUN_ENERGY
	light.rotation = Vector3(deg_to_rad(SUN_PITCH_DEG), deg_to_rad(SUN_YAW_DEG), 0.0)

## Direction the V3 sun's rays travel (world space).
static func sun_rays() -> Vector3:
	return Basis.from_euler(Vector3(deg_to_rad(SUN_PITCH_DEG), deg_to_rad(SUN_YAW_DEG), 0.0)) * Vector3.FORWARD

## V3 "tactile hit-stop": freeze the simulation for ~2 frames (33 ms real
## time) on a heavy impact. Safe to call repeatedly; never nests.
static var _stopping := false

static func hit_stop(tree: SceneTree, seconds: float = 0.033) -> void:
	if _stopping or tree == null:
		return
	_stopping = true
	var previous := Engine.time_scale
	Engine.time_scale = 0.02
	await tree.create_timer(seconds, true, false, true).timeout
	Engine.time_scale = previous
	_stopping = false
