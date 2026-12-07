extends SceneTree
## Chapter 2: shelter reveals Silas's smoke; walking up finds him; TALK plays
## the conversation (tap advances); raft supplies are spent offline, the raft
## completes, a privateer appears, and the tracker lands on the Chapter 3 hook.
func _initialize() -> void:
	# Fresh saves every run (the crystal choice and quests persist).
	OS.set_environment("IOM_RETENTION_SAVE", "user://test_retention_%d.cfg" % Time.get_ticks_usec())
	OS.set_environment("IOM_STORE_SAVE", "user://test_store_%d.cfg" % Time.get_ticks_usec())
	var scene = (load("res://gameplay/survival/survival_island.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	await create_timer(0.3).timeout
	var hud: SurvivalHud = scene.hud
	var silas: SilasCamp = scene.silas_camp
	var failures: Array[String] = []
	if silas.visible or silas.can_interact():
		failures.append("Silas hidden before the shelter")
	scene.companion.interact()
	scene.companion.interact()
	# Mercy choice: Silas trusts the player and asks for 6 timber, not 8.
	scene.crystal.choose("shatter")
	hud.set_count("wood", 9)
	hud.set_count("stone", 2)
	hud.set_count("fibre", 2)
	scene.camp.try_build()
	scene.camp.try_build()
	await create_timer(0.2).timeout
	if not silas.visible or silas.stage != SilasCamp.Stage.SMOKE:
		failures.append("shelter reveals the smoke (stage %d)" % silas.stage)
	# Walk up to Silas.
	var near: Vector3 = silas.silas.global_position + Vector3(0.0, 0.0, -2.0)
	scene.player.global_position = near
	await create_timer(0.2).timeout
	if silas.stage != SilasCamp.Stage.FOUND:
		failures.append("arriving finds Silas (stage %d)" % silas.stage)
	if not silas.can_interact() or silas.interaction_label() != "TALK":
		failures.append("TALK offered next to Silas")
	if not hud.objective.begins_with("Talk to the stranger"):
		failures.append("goal is talk (got '%s')" % hud.objective)
	silas.interact()
	# The choice adds Silas's reaction beat to the conversation.
	for i in SilasCamp.TALK_BEATS.size() + 1:
		silas.interact()
	await create_timer(0.1).timeout
	if silas.stage != SilasCamp.Stage.TALKED:
		failures.append("conversation completes by tapping (stage %d)" % silas.stage)
	if not hud.objective.begins_with("Gather timber for the raft"):
		failures.append("goal is raft timber (got '%s')" % hud.objective)
	# Not enough yet: nothing is spent.
	hud.set_count("wood", 2)
	silas.interact()
	if hud.count("wood") != 2 or silas.stage != SilasCamp.Stage.TALKED:
		failures.append("short supplies are not spent")
	if silas.raft_cost.get("wood") != 6:
		failures.append("shatter lowers the raft timber to 6 (got %s)" % silas.raft_cost.get("wood"))
	if not hud.objective.ends_with("/6"):
		failures.append("timber goal follows the choice (got '%s')" % hud.objective)
	hud.set_count("wood", 6)
	hud.set_count("fibre", 4)
	await create_timer(0.1).timeout
	if silas.interaction_label() != "GIVE":
		failures.append("GIVE offered with supplies (got %s)" % silas.interaction_label())
	silas.interact()
	if not silas.can_interact() or silas.interaction_label() != "NEXT":
		failures.append("delivery beats can be advanced with NEXT")
	silas.interact()
	silas.interact()
	if not silas.can_interact() or silas.interaction_label() != "SAIL":
		failures.append("SAIL offered after the delivery beats (got %s)" % silas.interaction_label())
	await create_timer(1.0).timeout
	if silas.stage != SilasCamp.Stage.DELIVERED or hud.count("wood") != 0 or hud.count("fibre") != 0:
		failures.append("delivery spends 6 wood + 4 fibre")
	var logs := 0
	for log in silas._raft_logs:
		if log.visible:
			logs += 1
	if logs != 6:
		failures.append("raft completes (%d logs)" % logs)
	if silas.privateer == null:
		failures.append("privateer appears")
	if not hud.objective.begins_with("Set sail with Silas") or not hud.objective_chapter.begins_with("CHAPTER 3"):
		failures.append("Chapter 3 starts: set sail (got '%s' / %s)" % [hud.objective, hud.objective_chapter])
	# Live sessions never reveal the offline story camp.
	var live_camp := SilasCamp.new()
	live_camp.live = true
	live_camp.reveal()
	if live_camp.stage != SilasCamp.Stage.HIDDEN:
		failures.append("live mode stays hidden")
	live_camp.free()
	if failures.is_empty():
		print("SILAS_CHAPTER_TEST PASS")
		quit(0)
	else:
		for f in failures:
			print("SILAS_CHAPTER_TEST FAIL ", f)
		quit(1)
