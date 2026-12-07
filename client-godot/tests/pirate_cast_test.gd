extends SceneTree
## Headless regression for the pirate look: every role spawns a rigged Pirate
## Kit character at the asked height with the UMC clip aliases, the lute is
## hidden, UTC roles wear the navy atlas, and Silas/the intro crew use the cast.

func _init() -> void:
	call_deferred("run")

func _albedo_paths(node: Node, out: Dictionary) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		for s in (mi.mesh.get_surface_count() if mi.mesh else 0):
			var mat := mi.get_active_material(s) as BaseMaterial3D
			if mat and mat.albedo_texture:
				out[mat.albedo_texture.resource_path] = true
	for child in node.get_children():
		_albedo_paths(child, out)

func _find(node: Node, wanted: String) -> Node:
	if str(node.name) == wanted:
		return node
	for child in node.get_children():
		var hit := _find(child, wanted)
		if hit:
			return hit
	return null

func run() -> void:
	var failures: PackedStringArray = []
	for role in IslesPirateCast.ROLES:
		var actor := IslesPirateCast.spawn(role, 1.6)
		if actor == null:
			failures.append("%s did not spawn" % role)
			continue
		root.add_child(actor)
		var h := IslesPirateCast._height(actor)  # includes the actor scale
		if absf(h - 1.6) > 0.15:  # idle poses bob and raise weapons
			failures.append("%s height %.2f" % [role, h])
		var anim := IslesPirateCast.find_player(actor)
		for clip in ["Idle", "Walk", "Idle_Neutral", "Interact", "Idle_Sword", "Sword_Slash", "Wave"]:
			if anim == null or not anim.has_animation(clip):
				failures.append("%s missing clip %s" % [role, clip])
		if anim and anim.has_animation("Sword_Slash") and anim.get_animation("Sword_Slash").loop_mode != Animation.LOOP_NONE:
			failures.append("%s Sword_Slash loops (attacks must end)" % role)
		if anim and anim.has_animation("Idle_Sword") and anim.get_animation("Idle_Sword").loop_mode == Animation.LOOP_NONE:
			failures.append("%s Idle_Sword does not loop" % role)
		var lute := _find(actor, "Weapon_Lute") as Node3D
		if lute and lute.visible:
			failures.append("%s lute visible" % role)
		var paths := {}
		_albedo_paths(actor, paths)
		var utc := paths.has(IslesPirateCast.UTC_ATLAS)
		if utc != (IslesPirateCast.faction_of(role) == "utc"):
			failures.append("%s palette wrong: %s" % [role, paths.keys()])
		actor.queue_free()
	var battle: Node = load("res://gameplay/opening_battle.tscn").instantiate()
	root.add_child(battle)
	await process_frame
	var pirates := 0
	for actor in battle._crew:
		if _find(actor, "Weapon_Cutlass") or _find(actor, "Weapon_DoubleAxe") or _find(actor, "Weapon_Lute"):
			pirates += 1
	if pirates < battle._crew.size():
		failures.append("intro crew pirates %d/%d" % [pirates, battle._crew.size()])
	battle.queue_free()
	if failures.is_empty():
		print("PIRATE_CAST_TEST PASS roles=%d intro_pirates=%d" % [IslesPirateCast.ROLES.size(), pirates])
		quit(0)
	else:
		push_error("pirate cast test failed: %s" % ", ".join(failures))
		quit(1)
