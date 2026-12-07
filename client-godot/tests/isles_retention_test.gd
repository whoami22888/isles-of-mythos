extends SceneTree
## Retention loop (offline): 7-day calendar never resets, daily quests track
## gathering/building and pay pass XP, the crystal choice persists and changes
## the game, GO walks the player to the goal, and the push stub plans reminders.
func _initialize() -> void:
	# Fresh saves every run (the crystal choice and quests persist).
	OS.set_environment("IOM_RETENTION_SAVE", "user://test_retention_%d.cfg" % Time.get_ticks_usec())
	OS.set_environment("IOM_STORE_SAVE", "user://test_store_%d.cfg" % Time.get_ticks_usec())
	var failures: Array[String] = []
	var path := "user://retention_test_%d.cfg" % Time.get_ticks_usec()
	var store_path := "user://retention_test_store_%d.cfg" % Time.get_ticks_usec()
	var store := IslesStore.new()
	store.save_path = store_path
	root.add_child(store)
	var r := IslesRetention.new()
	r.save_path = path
	r.store = store
	root.add_child(r)
	await process_frame
	# Calendar
	if not r.can_claim_login() or r.calendar_day != 1:
		failures.append("fresh calendar offers day 1 (day %d)" % r.calendar_day)
	r.claim_login()
	if r.can_claim_login() or r.days_claimed != 1:
		failures.append("claim marks today")
	if store.gold != 100:
		failures.append("day 1 pays 100 gold (got %d)" % store.gold)
	r.claim_login()
	if r.days_claimed != 1:
		failures.append("cannot claim twice a day")
	# Simulate a missed week: progress is kept (day 2 next, not day 1).
	r.last_claim_day = "2000-01-01"
	r._refresh_local_views()
	if not r.can_claim_login() or r.calendar_day != 2:
		failures.append("missing days never resets (day %d)" % r.calendar_day)
	r.claim_login()
	if not store.boosts.has("pass_xp"):
		failures.append("day 2 grants the pass XP boost")
	r.days_claimed = 6
	r.last_claim_day = "2000-01-01"
	r._refresh_local_views()
	r.claim_login()
	if not store.owned.has("sail.tidewatch"):
		failures.append("day 7 grants the Tidewatch sail")
	# Quests
	var xp_before := store.pass_xp
	r.on_gathered("wood", 4)
	r.on_gathered("wood", 7)
	r.on_crafted()
	var wood: Dictionary = r.quests[0]
	if not wood["complete"] or int(wood["progress"]) != 10:
		failures.append("wood quest completes at 10 (got %s)" % [wood])
	if r.quests[2]["complete"]:
		failures.append("craft quest needs 2 builds")
	if r.claimable_quests() != 1:
		failures.append("one quest claimable (got %d)" % r.claimable_quests())
	r.claim_quest("gather.wood")
	r.claim_quest("gather.wood")
	if not r.quests[0]["claimed"] or store.pass_xp - xp_before != 40 * 1.5:
		failures.append("quest claim pays 40 pass XP once, boosted x1.5 (got %d)" % (store.pass_xp - xp_before))
	r.claim_quest("gather.stone")
	if r.quests[1]["claimed"]:
		failures.append("incomplete quest cannot be claimed")
	# Persistence
	r.record_choice("wreck_crystal", "keep")
	var r2 := IslesRetention.new()
	r2.save_path = path
	root.add_child(r2)
	await process_frame
	if r2.days_claimed != 7 or r2.choices.get("wreck_crystal") != "keep" or not r2.quests[0]["claimed"]:
		failures.append("state persists (days %d, choices %s)" % [r2.days_claimed, r2.choices])
	# Notifications stub
	IslesNotifications.plan_session_end(r, store)
	var ids: Array = IslesNotifications.scheduled.map(func(x: Dictionary) -> String: return x["id"])
	if not "login" in ids or not "boost.pass_xp" in ids:
		failures.append("session end plans login + boost reminders (got %s)" % [ids])
	# Island: choice effects + GO
	var scene = (load("res://gameplay/survival/survival_island.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	await create_timer(0.3).timeout
	scene.retention.save_path = path
	scene.companion.interact()
	scene.companion.interact()
	await create_timer(0.1).timeout
	var player: SurvivalPlayer = scene.player
	if not scene.hud.go_available:
		failures.append("GO offered for the crystal goal")
	var start: float = player.global_position.distance_to(scene.crystal.global_position)
	scene._toggle_go()
	await create_timer(2.0).timeout
	var now: float = player.global_position.distance_to(scene.crystal.global_position)
	if now > start - 2.0 and now > 2.1:
		failures.append("GO walks toward the chest (%.1f -> %.1f m)" % [start, now])
	player.global_position = scene.crystal.global_position + Vector3(0.0, 0.0, 1.2)
	await create_timer(0.2).timeout
	if not scene.crystal.can_interact():
		failures.append("chest opens near the wreck after the bond")
	scene.crystal.interact()
	if scene.crystal._dialog == null:
		failures.append("OPEN shows the choice dialog")
	scene.crystal._dialog.picked.emit("keep")
	if scene.companion.work_speed != 1.25 or scene.silas_camp.raft_cost["wood"] != 10:
		failures.append("KEEP: faster companion, warier Silas")
	if scene.retention.choices.get("wreck_crystal") != "keep":
		failures.append("choice recorded")
	if failures.is_empty():
		print("ISLES_RETENTION_TEST PASS")
		quit(0)
	else:
		for f in failures:
			print("ISLES_RETENTION_TEST FAIL ", f)
		quit(1)
