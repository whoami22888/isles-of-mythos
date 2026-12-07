class_name IslesLook
extends Node
## Premium stylised look for the survival island (art fidelity pass):
## Poly Haven CC0 ground textures in one palette, toon depth-band water with
## rolling shore foam, stylised cloud sky, ACES grade + fog, soft shadows,
## wind-blown grass scatter and an ink outline on characters. Everything is
## driven by IslesQuality (Low / High) and re-applies live when it changes.

const TERRAIN_SHADER := preload("res://shaders/isles/isles_terrain.gdshader")
const WATER_SHADER := preload("res://shaders/isles/isles_water.gdshader")
const SKY_SHADER := preload("res://shaders/isles/isles_sky.gdshader")
const GRASS_SHADER := preload("res://shaders/isles/isles_grass.gdshader")
const OUTLINE_SHADER := preload("res://shaders/isles/isles_outline.gdshader")
const GROUND := "res://assets/external/polyhaven/"

var bay: Node3D
var level: int = IslesQuality.Level.HIGH
## Bay-local points where grass must not grow (camps), with radii.
var grass_clear: Array = []
var _terrain_mat: ShaderMaterial
var _water_mat: ShaderMaterial
var _grass: MultiMeshInstance3D
var _grass_mat: ShaderMaterial
var _outlined: Array = []

func apply(target_bay: Node3D, quality: int) -> void:
	bay = target_bay
	level = quality
	_apply_terrain()
	_apply_water()
	_apply_environment()
	_build_grass()
	set_quality(quality)

func set_quality(quality: int) -> void:
	level = quality
	var high := level == IslesQuality.Level.HIGH
	if _terrain_mat:
		_terrain_mat.set_shader_parameter("high_quality", high)
	if _water_mat:
		_water_mat.set_shader_parameter("high_quality", high)
	var env := _environment()
	if env:
		env.glow_enabled = high
	var sun := bay.get_node_or_null("WarmSun") as DirectionalLight3D
	if sun:
		sun.shadow_enabled = true
		sun.light_angular_distance = 0.7 if high else 0.0
		sun.shadow_blur = 1.4 if high else 1.0
		sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS if high else DirectionalLight3D.SHADOW_ORTHOGONAL
		sun.directional_shadow_max_distance = 48.0 if high else 32.0
	RenderingServer.directional_soft_shadow_filter_set_quality(
		RenderingServer.SHADOW_QUALITY_SOFT_LOW if high else RenderingServer.SHADOW_QUALITY_HARD)
	var vp := bay.get_viewport()
	if vp:
		var scale := 1.0 if high else 0.75
		var adapter := get_node_or_null("/root/PerformanceAdapter")
		if adapter and adapter.has_method("set_scale_ceiling"):
			# Keep the adaptive scaler's state in step with the preset.
			adapter.call("set_scale_ceiling", scale)
		else:
			vp.scaling_3d_scale = scale
		vp.msaa_3d = Viewport.MSAA_2X if high else Viewport.MSAA_DISABLED
	if _grass:
		_grass.multimesh.visible_instance_count = -1 if high else int(_grass.multimesh.instance_count * 0.3)
		_grass_mat.set_shader_parameter("fade_start", 18.0 if high else 10.0)
		_grass_mat.set_shader_parameter("fade_end", 30.0 if high else 16.0)

func _environment() -> Environment:
	for node in bay.find_children("*", "WorldEnvironment", true, false):
		return (node as WorldEnvironment).environment
	return null

func _apply_terrain() -> void:
	var terrain := bay.get_node_or_null("IrregularCoastalTerrain") as MeshInstance3D
	if terrain == null:
		return
	_terrain_mat = ShaderMaterial.new()
	_terrain_mat.shader = TERRAIN_SHADER
	for pair in [["sand", "coast_sand_01"], ["grass", "sparse_grass"], ["rock", "rocky_terrain_02"]]:
		_terrain_mat.set_shader_parameter(pair[0] + "_tex", load(GROUND + pair[1] + "/" + pair[1] + "_diff_1k.jpg"))
		_terrain_mat.set_shader_parameter(pair[0] + "_nor", load(GROUND + pair[1] + "/" + pair[1] + "_nor_gl_1k.jpg"))
	_terrain_mat.set_shader_parameter("sea_level", bay.water_level())
	var spots := PackedVector3Array()
	for c in grass_clear:
		var w: Vector3 = bay.to_global(c[0])
		spots.append(Vector3(w.x, w.z, float(c[1]) * 0.85))
	while spots.size() < 4:
		spots.append(Vector3.ZERO)
	_terrain_mat.set_shader_parameter("dirt_spots", spots)
	terrain.material_override = _terrain_mat

func _apply_water() -> void:
	var water := bay.get_node_or_null("ShallowToDeepWater") as MeshInstance3D
	if water == null or not (water.material_override is ShaderMaterial) or (water.material_override as ShaderMaterial).shader == null:
		return
	var old := water.material_override as ShaderMaterial
	_water_mat = ShaderMaterial.new()
	_water_mat.shader = WATER_SHADER
	# Carry over the baked shoreline heightfield binding and tuning.
	for uniform in old.shader.get_shader_uniform_list():
		var name: String = uniform["name"]
		_water_mat.set_shader_parameter(name, old.get_shader_parameter(name))
	_water_mat.set_shader_parameter("ripple_noise", _noise_texture(0.012, 3, 7))
	_water_mat.set_shader_parameter("foam_noise", _noise_texture(0.03, 2, 11))
	_water_mat.set_shader_parameter("ripple_detail", 1.0)
	_water_mat.set_shader_parameter("foam_amount", 1.0)
	_water_mat.set_shader_parameter("shallow_ocean_color", Color(0.12, 0.80, 0.80))
	_water_mat.set_shader_parameter("deep_ocean_color", Color(0.02, 0.20, 0.45))
	_water_mat.set_shader_parameter("sun_dir_world", -IslesArtDirection.sun_rays())
	water.material_override = _water_mat

func _apply_environment() -> void:
	var env := _environment()
	if env == null:
		return
	var sky_mat := ShaderMaterial.new()
	sky_mat.shader = SKY_SHADER
	sky_mat.set_shader_parameter("cloud_noise", _noise_texture(0.006, 4, 23, 512))
	if env.sky == null:
		env.sky = Sky.new()
	env.sky.sky_material = sky_mat
	env.sky.process_mode = Sky.PROCESS_MODE_REALTIME if OS.has_feature("editor") else Sky.PROCESS_MODE_AUTOMATIC
	env.background_mode = Environment.BG_SKY
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.62, 0.72, 0.86)
	env.ambient_light_energy = 0.55
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.05
	env.tonemap_white = 6.0
	env.adjustment_enabled = true
	env.adjustment_brightness = 1.0
	env.adjustment_contrast = 1.06
	env.adjustment_saturation = 1.08
	env.glow_intensity = 0.45
	env.glow_strength = 0.9
	env.glow_bloom = 0.04
	env.glow_hdr_threshold = 1.1
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT
	env.fog_enabled = true
	env.fog_light_color = Color(0.74, 0.84, 0.93)
	env.fog_depth_begin = 45.0
	env.fog_depth_end = 260.0
	env.fog_aerial_perspective = 0.45
	env.fog_sun_scatter = 0.25
	env.fog_sky_affect = 0.15

## Seamless FastNoiseLite texture (generated once at load, no file).
func _noise_texture(freq: float, octaves: int, seed: int, size := 256) -> NoiseTexture2D:
	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = freq * 256.0 / size
	noise.fractal_octaves = octaves
	noise.seed = seed
	var tex := NoiseTexture2D.new()
	tex.width = size
	tex.height = size
	tex.seamless = true
	tex.generate_mipmaps = true
	tex.noise = noise
	return tex

func _grass_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Five narrow blade cards fanned around the clump centre.
	var w := 0.12
	for k in 5:
		var a := TAU * k / 5.0
		var h := 0.34 + 0.12 * float(k % 3)
		var off := Vector3(cos(a + 1.3), 0, sin(a + 1.3)) * 0.07
		var dx := Vector3(cos(a), 0, sin(a)) * w * 0.5
		var lean := Vector3(cos(a + 1.3), 0, sin(a + 1.3)) * 0.08
		var quad := [[off - dx, Vector2(0, 1)], [off + dx, Vector2(1, 1)], [off + dx + lean + Vector3(0, h, 0), Vector2(1, 0)], [off - dx + lean + Vector3(0, h, 0), Vector2(0, 0)]]
		for idx in [0, 1, 2, 0, 2, 3]:
			st.set_normal(Vector3.UP)
			st.set_uv(quad[idx][1])
			st.add_vertex(quad[idx][0])
	return st.commit()

func _build_grass() -> void:
	_grass_mat = ShaderMaterial.new()
	_grass_mat.shader = GRASS_SHADER
	var mesh := _grass_mesh()
	mesh.surface_set_material(0, _grass_mat)
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	var water: float = bay.water_level()
	var points: Array[Transform3D] = []
	var customs: Array[Color] = []
	var tries := 52000
	for _i in tries:
		var local := Vector3(rng.randf_range(-20.0, 32.0), 0, rng.randf_range(-2.0, 26.0))
		var world := bay.to_global(local)
		var y: float = bay.terrain_height_at(world.x, world.z)
		var hgt: float = y - water
		if hgt < 1.05 + rng.randf() * 0.5:
			continue
		var gx: float = bay.terrain_height_at(world.x + 0.6, world.z) - y
		var gz: float = bay.terrain_height_at(world.x, world.z + 0.6) - y
		if Vector2(gx, gz).length() > 0.42:
			continue
		var blocked := false
		for c in grass_clear:
			if Vector2(local.x - c[0].x, local.z - c[0].z).length() < float(c[1]):
				blocked = true
				break
		if blocked:
			continue
		# Clumpy distribution: skip some samples by a cheap noise.
		if sin(local.x * 0.7) * cos(local.z * 0.9) + rng.randf() * 0.8 < -0.25:
			continue
		var s := rng.randf_range(0.7, 1.35)
		var basis := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s, s * rng.randf_range(0.8, 1.3), s))
		# Bay-local, so the scatter moves with the bay when a live chunk relocates it.
		points.append(Transform3D(basis, bay.to_local(Vector3(world.x, y - 0.02, world.z))))
		customs.append(Color(rng.randf(), rng.randf(), 0, 0))
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = mesh
	mm.instance_count = points.size()
	for i in points.size():
		mm.set_instance_transform(i, points[i])
		mm.set_instance_custom_data(i, customs[i])
	_grass = MultiMeshInstance3D.new()
	_grass.name = "IslesGrass"
	_grass.multimesh = mm
	_grass.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	bay.add_child(_grass)

func grass_count() -> int:
	return _grass.multimesh.instance_count if _grass else 0

## Ink outline on every mesh under root (characters, creatures, hero props).
func outline(root: Node, width := 0.018) -> void:
	add_outline(root, width)
	_outlined.append(root)

static var _shared_outline: ShaderMaterial

static func add_outline(root: Node, width := 0.018) -> void:
	if _shared_outline == null:
		_shared_outline = ShaderMaterial.new()
		_shared_outline.shader = OUTLINE_SHADER
	var mat := _shared_outline
	if not is_equal_approx(width, 0.018):
		mat = _shared_outline.duplicate() as ShaderMaterial
		mat.set_shader_parameter("width", width)
	for node in root.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi.mesh == null:
			continue
		for i in mi.mesh.get_surface_count():
			var m := mi.get_active_material(i)
			if m == null:
				continue
			var copy := m.duplicate() as Material
			copy.next_pass = mat
			mi.set_surface_override_material(i, copy)
