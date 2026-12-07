extends SceneTree
## Chapter 1 goal chain advances wreck -> feed -> wood -> stone -> fire ->
## fibre -> wood -> shelter (with the crystal choice after the bond) -> Chapter 2 hook, and always shows one goal.
func _initialize() -> void:
	# Fresh saves every run (the crystal choice and quests persist).
	OS.set_environment("IOM_RETENTION_SAVE", "user://test_retention_%d.cfg" % Time.get_ticks_usec())
	OS.set_environment("IOM_STORE_SAVE", "user://test_store_%d.cfg" % Time.get_ticks_usec())
	var scene = (load("res://gameplay/survival/survival_island.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	await create_timer(0.3).timeout
	var obj: ObjectiveTracker = scene.objectives
	var hud: SurvivalHud = scene.hud
	var seen: Array = []
	obj.completed.connect(func(id: String) -> void: seen.append(id))
	var failures: Array[String] = []
	if not hud.objective.begins_with("Search the wreckage"):
		failures.append("first goal is the wreck (got '%s')" % hud.objective)
	scene.companion.interact()
	scene.companion.interact()
	await create_timer(0.1).timeout
	if not hud.objective.begins_with("Open the UTC chest"):
		failures.append("after the bond -> the crystal choice (got '%s')" % hud.objective)
	# The choice gate is never skipped by gathering or building.
	hud.set_count("wood", 3)
	hud.set_count("stone", 2)
	await create_timer(0.1).timeout
	if not hud.objective.begins_with("Open the UTC chest"):
		failures.append("crystal choice is not skipped (got '%s')" % hud.objective)
	scene.crystal.choose("shatter")
	hud.set_count("wood", 3)
	hud.set_count("stone", 2)
	await create_timer(0.2).timeout
	if not hud.objective.begins_with("Build a campfire"):
		failures.append("after bond + gather -> campfire (got '%s')" % hud.objective)
	scene.camp.try_build()
	hud.set_count("fibre", 2)
	hud.set_count("wood", 6)
	await create_timer(0.2).timeout
	scene.camp.try_build()
	await create_timer(0.2).timeout
	if not hud.objective.begins_with("Follow the smoke inland") or not hud.objective_chapter.begins_with("CHAPTER 2"):
		failures.append("Chapter 1 ends on the smoke hook (got '%s' / %s)" % [hud.objective, hud.objective_chapter])
	if not scene.silas_camp.visible:
		failures.append("Silas's camp is revealed after the shelter")
	if seen.size() != 9:
		failures.append("9 steps completed (got %s)" % [seen])
	# A camp that already exists (save/pose) must not leave a stale gather goal.
	var scene2 = (load("res://gameplay/survival/survival_island.tscn") as PackedScene).instantiate()
	root.add_child(scene2)
	await create_timer(0.3).timeout
	scene2.companion.interact()
	scene2.companion.interact()
	scene2.crystal.choose("shatter")
	scene2.hud.set_count("wood", 9)
	scene2.hud.set_count("stone", 2)
	scene2.hud.set_count("fibre", 2)
	scene2.camp.try_build()
	scene2.camp.try_build()
	scene2.hud.set_count("wood", 0)
	scene2.hud.set_count("stone", 0)
	scene2.hud.set_count("fibre", 0)
	await create_timer(0.2).timeout
	if not scene2.hud.objective.begins_with("Follow the smoke"):
		failures.append("built camp with spent resources -> smoke goal (got '%s')" % scene2.hud.objective)
	if failures.is_empty():
		print("OBJECTIVE_CHAIN_TEST PASS ", seen)
		quit(0)
	else:
		for f in failures:
			print("OBJECTIVE_CHAIN_TEST FAIL ", f)
		quit(1)
