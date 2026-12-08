extends SceneTree
## Chapter 4 "The Scattered Crew" (offline): the bottle appears after Chapter 3,
## the rescue choice gates the dock and sets the perks, the won voyage brings
## the crew home and pays once, and mustering unlocks the watchtower.
func _initialize() -> void:
	OS.set_environment("IOM_RETENTION_SAVE", "user://test_retention_%d.cfg" % Time.get_ticks_usec())
	OS.set_environment("IOM_STORE_SAVE", "user://test_store_%d.cfg" % Time.get_ticks_usec())
	var scene = (load("res://gameplay/survival/survival_island.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	await create_timer(0.3).timeout
	var crew: ScatteredCrew = scene.crew
	var failures: Array[String] = []
	await process_frame
	if crew.bottle.visible:
		failures.append("bottle hidden before Chapter 3 ends")
	scene.chapter3 = 3
	await process_frame
	await process_frame
	if not crew.bottle.visible:
		failures.append("bottle shows after the blockade")
	if scene.camp.unlocked.call("dock"):
		failures.append("dock locked before the choice")
	crew.read_bottle(false)
	crew.choose("pirate")
	if not crew.choice.is_empty():
		failures.append("unknown choice ignored")
	crew.choose("tobias")
	if not scene.camp.unlocked.call("dock"):
		failures.append("choice unlocks the dock")
	var dock_cost: Dictionary = scene.camp.cost_of({"cost": {"wood": 10, "stone": 4}, "outpost": true})
	if int(dock_cost["wood"]) != 8:
		failures.append("Tobias saves a quarter of outpost timber (got %s)" % dock_cost["wood"])
	if crew.reload_scale() != 1.0:
		failures.append("Tobias gives no gunner perk")
	if str(scene.retention.choices.get("rescue_first", "")) != "tobias":
		failures.append("choice saved for restore")
	crew.choose("wren")
	if crew.choice != "tobias":
		failures.append("choice is final")
	# Stars come from the rescue time once every castaway is aboard.
	var sail := SailBattle.new()
	sail.rescue_seconds = 60.0
	if sail.stars() != 0:
		failures.append("no stars before all castaways")
	sail.rescued = SailBattle.CASTAWAYS.size()
	var got := []
	for t in [60.0, 120.0, 200.0]:
		sail.rescue_seconds = t
		got.append(sail.stars())
	if got != [3, 2, 1]:
		failures.append("stars by time %s" % [got])
	sail.free()
	scene._on_gull_rock_won(80.0, 3)
	if crew.voyage != 3 or crew.crew_nodes.size() != 3:
		failures.append("crew home after the win (voyage %d, crew %d)" % [crew.voyage, crew.crew_nodes.size()])
	if crew.best_stars != 3 or int(crew.best_seconds) != 80:
		failures.append("best run recorded")
	scene._on_gull_rock_won(70.0, 2)
	if crew.crew_nodes.size() != 3 or int(crew.best_seconds) != 70 or crew.best_stars != 3:
		failures.append("replay keeps crew and best stars, improves time")
	# Replays stay open at the dock after the first win.
	var dock := Node3D.new()
	scene.add_child(dock)
	dock.global_position = scene.player.global_position + Vector3(1.0, 0, 0)
	scene.camp.placed["dock"] = dock
	if crew._action() != "sail":
		failures.append("dock still offers the voyage after victory (got '%s')" % crew._action())
	scene.camp.placed.erase("dock")
	dock.queue_free()
	# The personal best survives a restart (device save) and takes the server's best.
	var restored := ScatteredCrew.new()
	restored.best_path = crew.best_path
	restored.load_best()
	if int(restored.best_seconds) != 70 or restored.best_stars != 3:
		failures.append("best restored after restart (%ds %d★)" % [int(restored.best_seconds), restored.best_stars])
	restored.restore_best(65.0, 3)
	if int(restored.best_seconds) != 65:
		failures.append("server best wins when better")
	restored.free()
	# The crew bundle is buyable from the shop (one-time offer card), the pass is not duplicated there.
	var panel := StorePanel.new()
	panel.store = scene.store
	scene.hud.add_child(panel)
	await process_frame
	var texts: Array[String] = []
	var stack: Array[Node] = [panel]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		stack.append_array(n.get_children())
		if n is Label:
			texts.append((n as Label).text)
	if not "Scattered Crew Bundle" in texts:
		failures.append("crew bundle has a purchase card")
	if "Isles Pass: Season 1 Premium" in texts:
		failures.append("pass stays in the PASS tab")
	panel.queue_free()
	# Live voyages: the result waits for the server's run id and carries it.
	var live := SurvivalLive.new()
	scene.add_child(live)
	var sent: Array = []
	var held: Array = []
	live.request_sender = func(_m: int, path: String, body: Variant, done: Callable) -> void:
		sent.append([path, (body as Dictionary).duplicate()])
		if path == "/survival/voyage/start":
			held.append(done)
		else:
			done.call(200, {"stars": 3, "best": {"seconds": 61.0, "stars": 3}})
	live.start_voyage("gull_rock")
	live.record_voyage("gull_rock", 61.0, 3)
	(held[0] as Callable).call(200, {"runId": "11111111-2222-4333-8444-555555555555"})
	if sent.size() != 2 or str(sent[1][1].get("runId", "")) != "11111111-2222-4333-8444-555555555555":
		failures.append("voyage result carries the server run id (%s)" % [sent])
	live.queue_free()
	if scene.camp.unlocked.call("watchtower"):
		failures.append("watchtower locked before muster")
	crew.muster(false)
	if not scene.camp.unlocked.call("watchtower"):
		failures.append("muster unlocks the watchtower")
	if failures.is_empty():
		print("CHAPTER4_TEST PASS crew=%d best=%ds stars=%d" % [crew.crew_nodes.size(), int(crew.best_seconds), crew.best_stars])
		quit(0)
	else:
		for f in failures:
			printerr("CHAPTER4_TEST FAIL: ", f)
		quit(1)
