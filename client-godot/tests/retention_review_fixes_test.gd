extends SceneTree
## Review fixes: the server's crystal choice replaces an offline one (with its
## effects), an offline-only choice is cleared when the server has none,
## once-only rewards survive a reload, opening Quests refreshes live progress.
func _initialize() -> void:
	var store_save := "user://test_store_rr_%d.cfg" % Time.get_ticks_usec()
	OS.set_environment("IOM_STORE_SAVE", store_save)
	OS.set_environment("IOM_RETENTION_SAVE", "user://test_ret_rr_%d.cfg" % Time.get_ticks_usec())
	var failures: Array[String] = []
	var scene = (load("res://gameplay/survival/survival_island.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	await create_timer(0.3).timeout
	var crystal: CrystalChoice = scene.crystal
	crystal.choose("shatter", false)
	scene._on_server_choices({"wreck_crystal": "keep"})
	if crystal.value != "keep" or int(scene.silas_camp.raft_cost["wood"]) != 10 or not is_equal_approx(scene.companion.work_speed, 1.25):
		failures.append("server keep replaces local shatter (value %s, wood %d)" % [crystal.value, int(scene.silas_camp.raft_cost["wood"])])
	scene.objectives.index = scene.objectives.STEPS.size() - 1
	scene._on_server_choices({})
	if crystal.is_chosen():
		failures.append("offline-only choice cleared when the server has none")
	if int(scene.silas_camp.raft_cost["wood"]) != int(SilasCamp.RAFT_COST["wood"]) or not is_equal_approx(scene.companion.work_speed, 1.0) or scene.silas_camp.choice_beat != "":
		failures.append("cleared choice restores default effects")
	if str(scene.objectives.STEPS[scene.objectives.index]["id"]) != "crystal":
		failures.append("objective rewound to the crystal (%d)" % scene.objectives.index)
	var store: IslesStore = scene.store
	var gold_before := store.gold
	if not store.grant_local_reward({"gold": 300}, "chapter3:victory", true):
		failures.append("first once-only grant pays")
	var reloaded := IslesStore.new()
	reloaded.save_path = store.save_path
	reloaded.load_local()
	if reloaded.grant_local_reward({"gold": 300}, "chapter3:victory", true) or reloaded.gold != gold_before + 300:
		failures.append("once-only grant not repeated after reload")
	reloaded.free()
	var calls: Array = []
	scene.retention.live = true
	scene.retention.request_sender = func(_m: int, path: String, _b: Variant, _done: Callable) -> void: calls.append(path)
	scene.open_quests("daily")
	if not "/daily-objectives" in calls:
		failures.append("opening Quests refreshes live progress (%s)" % [calls])
	# A transient choice-write failure retries; a refusal reports and refetches.
	var codes := [503, 200]
	var posts: Array = []
	scene.retention.choice_retry_seconds = 0.05
	scene.retention.request_sender = func(_m: int, path: String, _b: Variant, done: Callable) -> void:
		posts.append(path)
		if path == "/story/choice":
			done.call(codes.pop_front() if not codes.is_empty() else 200, {})
	scene.retention.record_choice("wreck_crystal", "shatter")
	await create_timer(0.3).timeout
	if posts.count("/story/choice") != 2:
		failures.append("choice write retried after 503 (%s)" % [posts])
	# A refresh while a choice write is pending keeps the choice.
	scene.retention.request_sender = func(_m: int, path: String, _b: Variant, done: Callable) -> void:
		if path == "/story/choices":
			done.call(200, {"choices": {}})
	scene.retention.pending_choices["wreck_crystal"] = "keep"
	crystal.choose("keep", false)
	scene.retention.refresh()
	if not crystal.is_chosen() or crystal.value != "keep":
		failures.append("pending choice survives a racing refresh")
	scene.retention.pending_choices.clear()
	# Live calendar history marks a returning player.
	scene.retention.request_sender = func(_m: int, path: String, _b: Variant, done: Callable) -> void:
		if path == "/login-calendar":
			done.call(200, {"day": 4, "claimedToday": false, "daysClaimed": 3})
	scene.retention.refresh()
	if scene.retention.days_claimed != 3:
		failures.append("server daysClaimed adopted (%d)" % scene.retention.days_claimed)
	if failures.is_empty():
		print("RETENTION_REVIEW_FIXES_TEST PASS")
		quit(0)
	else:
		for f in failures:
			print("RETENTION_REVIEW_FIXES_TEST FAIL ", f)
		quit(1)
