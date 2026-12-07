extends SceneTree
## Live island loop: server inventory shows in the HUD, progress restores the
## camp and the bond, BUILD and GIVE go through the server (nothing is spent
## locally), and the crystal milestone is sent after the choice, in order.
func _initialize() -> void:
	OS.set_environment("IOM_RETENTION_SAVE", "user://test_retention_%d.cfg" % Time.get_ticks_usec())
	OS.set_environment("IOM_STORE_SAVE", "user://test_store_%d.cfg" % Time.get_ticks_usec())
	var failures: Array[String] = []
	var scene = (load("res://gameplay/survival/survival_island.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	await create_timer(0.3).timeout
	var hud: SurvivalHud = scene.hud
	# player_state inventory format.
	scene.harvest.apply_server_inventory({"resource.wood": 7, "resource.stone": 1, "resource.herb": 3})
	if hud.count("wood") != 7 or hud.count("stone") != 1 or hud.count("fibre") != 3:
		failures.append("server inventory maps to the HUD (wood %d stone %d fibre %d)" % [hud.count("wood"), hud.count("stone"), hud.count("fibre")])
	var log: Array = []
	scene.live_request_sender = func(method: int, path: String, body: Variant, done: Callable) -> void:
		log.append(path)
		match path:
			"/survival/progress":
				done.call(200, {"steps": ["wreck", "feed"], "camp": [{"structureId": "campfire", "x": -0.4, "z": 2.6, "yaw": 0.0}], "companion": {"bonded": true}})
			_:
				done.call(200, {"ok": true})
	scene.camp.live = true
	scene.silas_camp.live = true
	scene._start_survival_live("http://127.0.0.1:1")
	await process_frame
	if not scene.camp.placed.has("campfire"):
		failures.append("progress restores the campfire")
	if scene.companion.state == TidePuck.State.TRAPPED:
		failures.append("progress restores the bond")
	# BUILD: the server spends; the HUD counts are not touched locally.
	hud.set_count("wood", 6)
	hud.set_count("fibre", 2)
	scene.camp.try_build()
	await process_frame
	if not "/survival/camp/build" in log or not scene.camp.placed.has("lean_to"):
		failures.append("BUILD goes to the server and places on success (%s)" % [log])
	if hud.count("wood") != 6:
		failures.append("live build does not spend locally")
	# Crystal milestone after the choice.
	log.clear()
	scene.survival_live.complete_step("crystal", "keep")
	if log != ["/story/choice", "/survival/chapter/step"]:
		failures.append("choice is sent before the crystal step (%s)" % [log])
	# GIVE: server-paid raft.
	var silas: SilasCamp = scene.silas_camp
	silas.reveal()
	silas._set_stage(SilasCamp.Stage.TALKED)
	hud.set_count("wood", 10)
	hud.set_count("fibre", 4)
	log.clear()
	silas.interact()
	await process_frame
	if log != ["/survival/raft/deliver"] or silas.stage != SilasCamp.Stage.DELIVERED:
		failures.append("GIVE is paid on the server (log %s, stage %d)" % [log, silas.stage])
	if hud.count("wood") != 10:
		failures.append("live raft does not spend locally")
	# Haul (server-timed).
	log.clear()
	scene.survival_live.haul()
	if log != ["/survival/companion/haul"]:
		failures.append("haul request (%s)" % [log])
	if failures.is_empty():
		print("SURVIVAL_LIVE_TEST PASS")
		quit(0)
	else:
		for f in failures:
			print("SURVIVAL_LIVE_TEST FAIL ", f)
		quit(1)
