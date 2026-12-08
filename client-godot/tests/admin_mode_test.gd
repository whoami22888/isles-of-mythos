extends SceneTree
## In-game admin mode: the boot screen's admin sign-in asks for a player
## session + remembered device, keeps the admin token in memory only, and the
## island's ADMIN panel drives story skip, self-grants, the Warden queue and
## live toggles through the admin API.
var calls: Array = []
var replies := {}

func _stub(method: int, path: String, body: Variant, done: Callable) -> void:
	calls.append([method, path, body])
	var key := path.split("?")[0]
	done.call(200, replies.get(key, {"ok": true}))

func _initialize() -> void:
	OS.set_environment("IOM_RETENTION_SAVE", "user://test_retention_%d.cfg" % Time.get_ticks_usec())
	OS.set_environment("IOM_STORE_SAVE", "user://test_store_%d.cfg" % Time.get_ticks_usec())
	var failures: Array[String] = []
	# Story helpers follow the server's step order.
	if IslesAdmin.position_of(["wreck", "feed", "crystal", "smoke"]) != "crystal":
		failures.append("position stops at the first gap")
	if IslesAdmin.step_back("wreck") != "" or IslesAdmin.step_back("bottle") != "privateer":
		failures.append("step back")
	if IslesAdmin.step_forward("") != "wreck" or IslesAdmin.step_forward("watchtower") != "watchtower":
		failures.append("step forward clamps")
	# Boot: admin payload + encrypted session keeps the device token, not the admin token.
	var boot = load("res://scenes/boot.tscn").instantiate()
	root.add_child(boot)
	await process_frame
	var payload: Dictionary = boot._auth_payload("captain", "pw", "", "admin")
	if not payload.get("withPlayerSession", false) or not payload.has("rememberDevice"):
		failures.append("admin login asks for a player session and device")
	if boot._auth_payload("p", "pw", "", "player").has("withPlayerSession"):
		failures.append("player login unchanged")
	var cfg := ConfigFile.new()
	cfg.set_value("session", "admin_device", "dev_tok-123")
	cfg.set_value("session", "endpoint", "ws://127.0.0.1:9/ws")
	var parsed := ConfigFile.new()
	boot._parse_config_text(parsed, boot._config_text(cfg))
	if str(parsed.get_value("session", "admin_device", "")) != "dev_tok-123":
		failures.append("admin device token round-trips the session file")
	boot._session = parsed
	if not boot._has_saved_session():
		failures.append("remembered admin device counts as a saved session (auto-login)")
	boot._enter_admin_mode({"role": "admin", "accessToken": "admin-tok", "user": {"id": "u-admin", "username": "captain"},
		"player": {"accessToken": "player-tok", "refreshToken": "player-ref"}}, "ws://127.0.0.1:9/ws")
	if not IslesAdmin.active() or IslesAdmin.access_token != "admin-tok" or IslesAdmin.base_url != "http://127.0.0.1:9":
		failures.append("admin token kept in memory for admin mode")
	if boot._adapter._token != "player-tok" or boot._refresh_token != "player-ref":
		failures.append("gameplay runs on the admin's player session")
	if "admin-tok" in boot._config_text(boot._session):
		failures.append("admin access token never written to disk")
	boot._adapter.disconnect_from_server()
	boot.queue_free()
	await process_frame
	# Island shows ADMIN only in admin mode.
	var scene = (load("res://gameplay/survival/survival_island.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	await create_timer(0.3).timeout
	var ids: Array = scene.hud.top_buttons.map(func(b): return b["id"])
	if not "admin" in ids:
		failures.append("ADMIN button in admin mode")
	# Panel against a stubbed admin API.
	replies["/admin/api/players/u-admin"] = {"story": {"steps": ["wreck", "feed", "crystal", "campfire", "lean_to"]}}
	replies["/admin/api/economy"] = {"cosmetics": ["outfit.a", "sail.b", "companion_skin.c"]}
	replies["/admin/api/warden/cases"] = {"cases": [{"userId": "u-bad", "username": "dupe", "status": "quarantined", "score": 91, "reason": "DUPLICATE_EXPLOIT"}]}
	replies["/admin/api/settings"] = {"version": 7}
	var panel := AdminPanel.new()
	panel.request_sender = _stub
	var changed := [0]
	panel.story_changed.connect(func() -> void: changed[0] += 1)
	scene.hud.add_child(panel)
	await process_frame
	if panel.story_at != "lean_to":
		failures.append("story position loaded (got %s)" % panel.story_at)
	panel.set_story(IslesAdmin.step_back(panel.story_at))
	var last: Array = calls[-1]
	if last[1] != "/admin/api/players/u-admin/story" or last[2]["stepId"] != "campfire" or changed[0] != 1:
		failures.append("back one step posts the previous step and reloads")
	panel.set_story("")
	if calls[-1][2]["stepId"] != null:
		failures.append("jump to start sends null")
	panel.set_story(str(IslesAdmin.CHAPTER_STARTS[4]))
	if calls[-1][2]["stepId"] != "privateer":
		failures.append("chapter 4 jump")
	panel.grant({"gold": 10000})
	if calls[-1][1] != "/admin/api/players/u-admin/edit" or int(calls[-1][2]["edit"]["gold"]) != 10000:
		failures.append("self grant")
	var before := calls.size()
	panel.unlock_all_cosmetics()
	if calls.size() - before != 4 or calls[-1][2]["edit"]["cosmetic"] != "companion_skin.c":
		failures.append("unlock all cosmetics = economy + one edit each")
	panel.show_tab("warden")
	await process_frame
	if panel.cases.size() != 1:
		failures.append("warden cases listed")
	panel.act("u-bad", "ban", 24)
	var ban: Array = calls.filter(func(c): return str(c[1]).ends_with("/action"))
	if ban.is_empty() or int(ban[-1][2]["banHours"]) != 24 or ban[-1][1] != "/admin/api/warden/cases/u-bad/action":
		failures.append("ban 24h posts the action")
	panel.publish({"store": {"passXpMultiplier": 2}}, "2x")
	if calls[-1][0] != HTTPClient.METHOD_PUT or panel.last_status != "Published v7.":
		failures.append("live toggle publishes settings (%s)" % panel.last_status)
	panel.queue_free()
	# Signed out: no ADMIN button.
	IslesAdmin.end()
	scene.queue_free()
	await process_frame
	var plain = (load("res://gameplay/survival/survival_island.tscn") as PackedScene).instantiate()
	root.add_child(plain)
	await create_timer(0.2).timeout
	if "admin" in plain.hud.top_buttons.map(func(b): return b["id"]):
		failures.append("no ADMIN button for players")
	if plain.open_admin() != null:
		failures.append("admin panel refuses without admin mode")
	plain.queue_free()
	if failures.is_empty():
		print("ADMIN_MODE_TEST PASS")
		quit(0)
	else:
		for f in failures:
			printerr("FAIL: ", f)
		quit(1)
