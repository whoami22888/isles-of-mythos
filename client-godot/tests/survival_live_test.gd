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
	var flaky := {"count": 0}
	scene.live_request_sender = func(method: int, path: String, body: Variant, done: Callable) -> void:
		log.append(path)
		match path:
			"/survival/progress":
				done.call(200, {"steps": ["wreck", "feed", "privateer"], "camp": [{"structureId": "campfire", "x": -0.4, "z": 2.6, "yaw": 0.0}], "companion": {"bonded": true}, "choice": "keep", "raftCost": {"resource.wood": 10, "resource.herb": 4}})
			"/survival/chapter/step":
				if body is Dictionary and body.get("stepId") == "launch" and flaky["count"] < 2:
					flaky["count"] += 1
					done.call(503, {})
				else:
					done.call(200, {"passXp": 30})
			"/survival/companion/haul":
				done.call(409, {"error": "HAUL_COOLDOWN"})
			_:
				done.call(200, {"ok": true})
	scene.camp.live = true
	scene.silas_camp.live = true
	scene._start_survival_live("http://127.0.0.1:1")
	scene.survival_live.retry_base_seconds = 0.05
	await _idle(scene)
	if not scene.camp.placed.has("campfire"):
		failures.append("progress restores the campfire")
	if scene.companion.state == TidePuck.State.TRAPPED:
		failures.append("progress restores the bond")
	if scene.crystal.value != "keep" or int(scene.silas_camp.raft_cost.get("wood", 0)) != 10 or int(scene.silas_camp.raft_cost.get("fibre", 0)) != 4:
		failures.append("progress restores the server choice and raft price (%s, %s)" % [scene.crystal.value, scene.silas_camp.raft_cost])
	if not scene.silas_camp.sailed:
		failures.append("a completed battle is not offered again")
	# BUILD: the server spends; the HUD counts are not touched locally.
	hud.set_count("wood", 6)
	hud.set_count("fibre", 2)
	await _idle(scene)
	scene.camp.try_build()
	await _idle(scene)
	if not "/survival/camp/build" in log or not scene.camp.placed.has("lean_to"):
		failures.append("BUILD goes to the server and places on success (%s)" % [log])
	if hud.count("wood") != 6:
		failures.append("live build does not spend locally")
	# Crystal milestone after the choice (re-sent here for the ordering check).
	await _idle(scene)
	scene.survival_live.steps.erase("crystal")
	log.clear()
	scene.survival_live.complete_step("crystal", "keep")
	await _idle(scene)
	if log != ["/story/choice", "/survival/chapter/step"]:
		failures.append("choice is sent before the crystal step (%s)" % [log])
	# GIVE: server-paid raft.
	var silas: SilasCamp = scene.silas_camp
	silas.reveal()
	silas._set_stage(SilasCamp.Stage.TALKED)
	hud.set_count("wood", 10)
	hud.set_count("fibre", 4)
	await _idle(scene)
	log.clear()
	silas.interact()
	await _idle(scene)
	if log.is_empty() or log[0] != "/survival/raft/deliver" or silas.stage != SilasCamp.Stage.DELIVERED:
		failures.append("GIVE is paid on the server (log %s, stage %d)" % [log, silas.stage])
	if hud.count("wood") != 10:
		failures.append("live raft does not spend locally")
	# Haul (server-timed); a refusal is reported, not swallowed.
	await _idle(scene)
	log.clear()
	var codes: Array = []
	scene.survival_live.failed.connect(func(code: String) -> void: codes.append(code))
	scene.survival_live.haul()
	await _idle(scene)
	if log != ["/survival/companion/haul"] or not "HAUL_COOLDOWN" in codes:
		failures.append("haul request and refusal (%s, %s)" % [log, codes])
	# Transient failures retry in order before the dependent step.
	var rewards := {"n": 0}
	scene.survival_live.rewarded.connect(func() -> void: rewards["n"] += 1)
	await _idle(scene)
	var sent: Array = []
	var real_sender: Callable = scene.survival_live.request_sender
	scene.survival_live.request_sender = func(m: int, path: String, body: Variant, done: Callable) -> void:
		if body is Dictionary and body.has("stepId"):
			sent.append(body["stepId"])
		real_sender.call(m, path, body, done)
	flaky["count"] = 0
	scene.survival_live.steps.erase("launch")
	scene.survival_live.steps.erase("reef")
	scene.survival_live.complete_step("launch")
	scene.survival_live.complete_step("reef")
	await _idle(scene)
	if sent != ["launch", "launch", "launch", "reef"] or not scene.survival_live.steps.has("launch") or not scene.survival_live.steps.has("reef"):
		failures.append("launch retried before reef (%s)" % [sent])
	if rewards["n"] < 2:
		failures.append("reward-bearing successes trigger a store refresh (%d)" % rewards["n"])
	# A lost response: the retry gets ALREADY_BUILT / ALREADY_DELIVERED and reconciles.
	await _idle(scene)
	var fresh := SurvivalLive.new()
	scene.add_child(fresh)
	var events := {"built": 0, "delivered": 0, "progress": 0, "failed": 0}
	fresh.request_sender = func(_m: int, path: String, _b: Variant, done: Callable) -> void:
		match path:
			"/survival/camp/build":
				done.call(409, {"error": "ALREADY_BUILT"})
			"/survival/raft/deliver":
				done.call(409, {"error": "ALREADY_DELIVERED"})
			"/survival/progress":
				events["progress"] += 1
				done.call(200, {"steps": ["deliver"], "camp": [], "companion": {"bonded": false}})
	fresh.delivered.connect(func() -> void: events["delivered"] += 1)
	fresh.failed.connect(func(_c: String) -> void: events["failed"] += 1)
	fresh._haul_timer = Timer.new()
	fresh.add_child(fresh._haul_timer)
	fresh.build("lean_to", Vector3.ZERO, 0.0)
	fresh.deliver_raft()
	await _idle(scene)
	if events["progress"] < 1 or events["delivered"] != 1 or events["failed"] != 0:
		failures.append("duplicate responses reconcile instead of failing (%s)" % [events])
	# A victory timed short by the server (late reef) is retried, not dropped.
	var victory := {"posts": 0}
	fresh.battle_retry_seconds = 0.05
	fresh.request_sender = func(_m: int, path: String, _b: Variant, done: Callable) -> void:
		if path == "/survival/chapter/step":
			victory["posts"] += 1
			if victory["posts"] == 1:
				done.call(409, {"error": "BATTLE_TOO_SHORT"})
			else:
				done.call(200, {"passXp": 0})
	fresh.complete_step("privateer")
	await create_timer(0.4).timeout
	if victory["posts"] != 2 or not fresh.steps.has("privateer"):
		failures.append("BATTLE_TOO_SHORT retried (%d posts)" % victory["posts"])
	# Built structures ride the bay, so bay-local saved spots stay valid after a chunk relocation.
	var fire: Node3D = scene.camp.placed["campfire"]
	var before: Vector3 = scene.bay.to_local(fire.global_position)
	scene.bay.relocate(scene.bay.global_position + Vector3(64.0, 0.0, 0.0))
	if not before.is_equal_approx(scene.bay.to_local(fire.global_position)):
		failures.append("camp structures follow the bay on relocation")
	_finish(failures)

func _idle(scene: Node) -> void:
	for i in 120:
		await process_frame
		var live: SurvivalLive = scene.survival_live
		if live == null or (not live._busy and live._queue.is_empty()):
			return
	await create_timer(0.05).timeout

func _finish(failures: Array[String]) -> void:
	if failures.is_empty():
		print("SURVIVAL_LIVE_TEST PASS")
		quit(0)
	else:
		for f in failures:
			print("SURVIVAL_LIVE_TEST FAIL ", f)
		quit(1)
