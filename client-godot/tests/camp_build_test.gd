extends SceneTree
## First camp: BUILD shows the next recipe, spends offline counters, places
## campfire then lean-to; a live session hides it and never spends.
func _initialize() -> void:
	var failures: Array[String] = []
	var scene = (load("res://gameplay/survival/survival_island.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	await create_timer(0.3).timeout
	var camp: CampBuilder = scene.camp
	var hud: SurvivalHud = scene.hud
	if not hud.show_build or hud.build_value != "FIRE" or hud.build_enabled:
		failures.append("BUILD shows FIRE, disabled when broke (%s %s %s)" % [hud.show_build, hud.build_value, hud.build_enabled])
	if camp.try_build() != null:
		failures.append("cannot build without resources")
	hud.set_count("wood", 12)
	hud.set_count("stone", 3)
	hud.set_count("fibre", 2)
	await create_timer(0.1).timeout
	if not hud.build_enabled:
		failures.append("BUILD enabled when affordable")
	var fire := camp.try_build()
	if fire == null or hud.count("wood") != 9 or hud.count("stone") != 1:
		failures.append("campfire spends 3 wood 2 stone (wood %d stone %d)" % [hud.count("wood"), hud.count("stone")])
	if fire and fire.find_children("*", "GPUParticles3D", true, false).size() < 2:
		failures.append("campfire has flames and smoke")
	await create_timer(0.1).timeout
	if hud.build_value != "SHELTER":
		failures.append("next recipe is SHELTER (got %s)" % hud.build_value)
	var tent := camp.try_build()
	if tent == null or hud.count("wood") != 3 or hud.count("fibre") != 0:
		failures.append("lean-to spends 6 wood 2 fibre")
	await create_timer(0.1).timeout
	if hud.show_build:
		failures.append("BUILD hides when the camp is complete")
	camp.placed.clear()
	camp.live = true
	hud.set_count("wood", 20)
	hud.set_count("stone", 20)
	await create_timer(0.1).timeout
	if hud.show_build or camp.try_build() != null or hud.count("wood") != 20:
		failures.append("live session: no client-side build or spending")
	if failures.is_empty():
		print("CAMP_BUILD_TEST PASS")
		quit(0)
	else:
		for f in failures:
			print("CAMP_BUILD_TEST FAIL ", f)
		quit(1)
