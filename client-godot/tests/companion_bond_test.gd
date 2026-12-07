extends SceneTree
## Tide-Puck first bond + Palmon-style work/haul loop (offline sandbox), and
## the live-session guard (no autonomous companion minting).

func _initialize() -> void:
	var failures: Array[String] = []
	var scene = (load("res://gameplay/survival/survival_island.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	await create_timer(0.3).timeout
	var puck: TidePuck = scene.companion
	var harvest: HarvestController = scene.harvest
	if puck == null:
		print("COMPANION_TEST FAIL no companion")
		quit(1)
		return
	if puck.state != TidePuck.State.TRAPPED:
		failures.append("starts trapped")
	scene.capture_pose("wreck_fp")
	harvest.auto_work = false
	await create_timer(0.2).timeout
	if scene.hud.action_label != "FREE":
		failures.append("action button reads FREE near the wreck (got %s)" % scene.hud.action_label)
	# Tap: free.
	harvest.held = true
	await create_timer(0.15).timeout
	harvest.held = false
	await create_timer(0.15).timeout
	if puck.state != TidePuck.State.HUNGRY:
		failures.append("tap frees the pup (state %d)" % puck.state)
	if scene.hud.action_label != "FEED":
		failures.append("button then reads FEED (got %s)" % scene.hud.action_label)
	# Tap: feed -> bonded.
	harvest.held = true
	await create_timer(0.15).timeout
	harvest.held = false
	await create_timer(0.2).timeout
	if not puck.is_bonded():
		failures.append("feeding bonds the pup")
	# Idle -> Tide-Puck works the nearest palm and hauls wood back.
	var wood_before: int = scene.hud.count("wood")
	var deadline := Time.get_ticks_msec() + 45000
	var saw_work := false
	while Time.get_ticks_msec() < deadline and puck.hauls_delivered == 0:
		await create_timer(0.25).timeout
		if puck.state == TidePuck.State.WORK:
			saw_work = true
	await create_timer(1.5).timeout
	if not saw_work:
		failures.append("idle player -> pup goes to WORK")
	if puck.hauls_delivered < 1:
		failures.append("pup delivers a haul (state %d)" % puck.state)
	if scene.hud.count("wood") <= wood_before:
		failures.append("haul credits wood offline (%d -> %d)" % [wood_before, scene.hud.count("wood")])
	# Live guard: with a server gather path, no client-side haul credit.
	harvest.server_gather = func(_id: String) -> String: return "req"
	var wood_live: int = scene.hud.count("wood")
	harvest.credit_companion_haul(puck.global_position, "wood", 3)
	await create_timer(0.8).timeout
	if scene.hud.count("wood") != wood_live:
		failures.append("live session: companion haul must not mint wood")
	if failures.is_empty():
		print("COMPANION_TEST PASS hauls=%d wood=%d" % [puck.hauls_delivered, scene.hud.count("wood")])
		quit(0)
	else:
		for f in failures:
			print("COMPANION_TEST FAIL ", f)
		quit(1)
