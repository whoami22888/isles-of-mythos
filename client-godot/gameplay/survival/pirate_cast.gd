class_name IslesPirateCast
extends RefCounted
## The game's pirates and UTC privateers: rigged CC0 Quaternius Pirate Kit
## characters (coats, tricorns/bandanas, sashes, boots, cutlasses) with two
## palettes. Free pirates keep the kit's reds and browns; the UTC Company wears
## navy and brass so a privateer reads as the enemy at a glance.
##
## Callers keep using the clip names they already know (UMC style); ALIASES maps
## them onto the kit's clips.

const DIR := "res://assets/rebuild/quaternius_pirate/"
const ROLES := {
	# role: [model, faction]
	"silas": ["Characters_Captain_Barbarossa.glb", "free"],
	"crew_bosun": ["Characters_Henry.glb", "free"],
	"crew_gunner": ["Characters_Anne.glb", "free"],
	"crew_hand": ["Characters_Henry.glb", "free"],
	"crew_tideborn": ["Characters_Mako.glb", "free"],
	"utc_officer": ["Characters_Captain_Barbarossa.glb", "utc"],
	"utc_marine": ["Characters_Henry.glb", "utc"],
	"utc_gunner": ["Characters_Anne.glb", "utc"],
}
## UMC clip name -> Pirate Kit clip.
const ALIASES := {
	"Idle_Neutral": "Idle", "Interact": "Punch", "Idle_Sword": "Sword",
	"Sword_Slash": "Sword", "Roll": "Duck", "Gun_Shoot": "Punch",
}
const LOOPED := ["Idle", "Walk", "Run", "Punch", "Sword"]
## Aliases that are one-shot actions: they get their own non-looping copy so
## an attack ends (and callers waiting on is_playing() return to idle).
const ONE_SHOT := ["Sword_Slash", "Gun_Shoot", "Roll"]
## UTC palette: the kit atlas with red coats/bandanas -> navy, brown cloth ->
## slate, gold -> brass and the officer's red beard -> grey (so the Commodore
## is not mistaken for Silas). Baked offline by scripts/make_utc_pirate_atlas.py.
const UTC_ATLAS := DIR + "Atlas_Pirate_UTC.png"
## Props a role does not carry (Henry's lute blocks the deck camera).
const HIDDEN := ["Weapon_Lute"]

static var _utc_texture: Texture2D

static func faction_of(role: String) -> String:
	return str(ROLES.get(role, ["", "free"])[1])

## Instantiates the role's character, sized to `height` metres, with clip
## aliases added and looping clips set. Returns null for an unknown role.
static func spawn(role: String, height := 1.72) -> Node3D:
	if not ROLES.has(role):
		return null
	var packed := load(DIR + str(ROLES[role][0])) as PackedScene
	if packed == null:
		return null
	var node := packed.instantiate() as Node3D
	node.name = role.capitalize().replace(" ", "")
	_hide_props(node)
	# Size from the rest pose, before a clip is seeked to a random frame.
	var h := _height(node)
	if h > 0.01:
		node.scale = Vector3.ONE * (height / h)
	var anim := find_player(node)
	if anim:
		_add_aliases(anim)
		for clip in LOOPED:
			if anim.has_animation(clip):
				anim.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
		if anim.has_animation("Idle"):
			anim.play("Idle")
			anim.seek(randf() * anim.current_animation_length, true)
	if faction_of(role) == "utc":
		_apply_utc(node)
	return node

static func find_player(root: Node) -> AnimationPlayer:
	if root is AnimationPlayer:
		return root
	for child in root.get_children():
		var found := find_player(child)
		if found:
			return found
	return null

static func _add_aliases(anim: AnimationPlayer) -> void:
	var lib := anim.get_animation_library("")
	if lib == null:
		return
	for alias in ALIASES:
		var source: String = ALIASES[alias]
		if not lib.has_animation(alias) and lib.has_animation(source):
			var clip := lib.get_animation(source)
			if alias in ONE_SHOT:
				clip = clip.duplicate() as Animation
				clip.loop_mode = Animation.LOOP_NONE
			lib.add_animation(alias, clip)

static func _apply_utc(root: Node) -> void:
	if _utc_texture == null:
		_utc_texture = load(UTC_ATLAS) as Texture2D
	if _utc_texture:
		_retexture(root, _utc_texture)

static func _hide_props(root: Node) -> void:
	if root is Node3D and HIDDEN.has(str(root.name)):
		(root as Node3D).visible = false
	for child in root.get_children():
		_hide_props(child)

static func _retexture(root: Node, texture: Texture2D) -> void:
	if root is MeshInstance3D:
		var mi := root as MeshInstance3D
		for s in (mi.mesh.get_surface_count() if mi.mesh else 0):
			var mat := mi.mesh.surface_get_material(s) as BaseMaterial3D
			if mat and mat.albedo_texture:
				var copy := mat.duplicate() as BaseMaterial3D
				copy.albedo_texture = texture
				mi.set_surface_override_material(s, copy)
	for child in root.get_children():
		_retexture(child, texture)

static func _height(node: Node) -> float:
	var box := _aabb(node, Transform3D.IDENTITY)
	return box.size.y

static func _aabb(node: Node, xform: Transform3D) -> AABB:
	var result := AABB()
	if node is Node3D and not (node as Node3D).visible:
		return result
	var first := true
	var local := xform
	if node is Node3D:
		local = xform * (node as Node3D).transform
	if node is VisualInstance3D:
		result = local * (node as VisualInstance3D).get_aabb()
		first = false
	for child in node.get_children():
		var box := _aabb(child, local)
		if box.size == Vector3.ZERO:
			continue
		result = box if first else result.merge(box)
		first = false
	return result
