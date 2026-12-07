extends SceneTree
## Headless regression for the first-person survival foundation: scene
## builds offline, HUD has its strip/stick/buttons, standing under a palm
## fades the canopy, and holding work on a palm fells it and credits wood.

var _failed := false

func _init() -> void:
	call_deferred("run")

func run() -> void:
	var scene: Node3D = load("res://gameplay/survival/survival_island.tscn").instantiate()
	root.add_child(scene)
	current_scene = scene
	for _i in 4:
		await process_frame
	var nodes := get_nodes_in_group("harvest_node")
	_check(nodes.size() >= 20, "offline world has harvestable nodes (%d)" % nodes.size())
	var families := {}
	for node in nodes:
		families[node.family] = true
	for family in ["palm", "rock", "ore", "bush"]:
		_check(families.has(family), "world has a %s node" % family)
	_check(scene.player.first_person, "player starts in first person")
	var strip: Node = scene.hud.get_node_or_null("ResourceStrip")
	_check(strip != null and strip.get_child_count() == 4, "resource strip shows four chips")
	_check(scene.hud.joystick is VirtualJoystick, "native virtual joystick present")
	scene.harvest.auto_work = false
	scene.capture_pose("fp_under_tree")
	scene.canopy.settle()
	_check(scene.canopy.under_canopy, "canopy fader detects player under palms")
	scene.capture_pose("harvest")
	for _i in 2:
		await process_frame
	var before: int = scene.hud.count("wood")
	for _swing in 14:
		scene.harvest.force_swing()
		await create_timer(0.05).timeout
	# Drops fly to the HUD on real-time tweens before the count is credited.
	await create_timer(2.5).timeout
	_check(scene.hud.count("wood") > before, "chopping a palm credits wood (%d -> %d)" % [before, scene.hud.count("wood")])
	scene.queue_free()
	await process_frame
	if _failed:
		quit(1)
		return
	print("SURVIVAL_ISLAND_TEST PASS")
	quit(0)

func _check(condition: bool, label: String) -> void:
	if not condition:
		_failed = true
		push_error("survival island test failed: " + label)
