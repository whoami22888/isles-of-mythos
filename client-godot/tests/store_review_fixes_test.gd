extends SceneTree
## Review fixes: admin free-shop offline, the store overlay owns touches,
## the haul_double boost doubles offline hauls, malformed tokens are refused.
func _initialize() -> void:
	OS.set_environment("IOM_STORE_SAVE", "user://test_store_fix_%d.cfg" % Time.get_ticks_usec())
	OS.set_environment("IOM_RETENTION_SAVE", "user://test_ret_fix_%d.cfg" % Time.get_ticks_usec())
	var failures: Array[String] = []
	var scene = (load("res://gameplay/survival/survival_island.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	await create_timer(0.3).timeout
	var store: IslesStore = scene.store
	store.admin = true
	store.pearls = 0
	store.buy_cosmetic("pass.premium")
	if not store.premium or store.pearls != 0:
		failures.append("admin gets the premium pass free offline")
	store.admin = false
	var panel: StorePanel = scene.open_store("shop")
	await process_frame
	if not scene.hud.overlay_open:
		failures.append("HUD input suspended while the store is open")
	panel.queue_free()
	await process_frame
	await process_frame
	if scene.hud.overlay_open:
		failures.append("HUD input restored when the store closes")
	if int(scene.companion.haul_multiplier.call()) != 1:
		failures.append("no haul boost -> x1")
	store.boosts["haul_double"] = Time.get_unix_time_from_system() + 600
	if int(scene.companion.haul_multiplier.call()) != 2:
		failures.append("haul_double -> x2")
	# Real money only when the server can fulfil.
	var gate := IslesStore.new()
	gate.live = true
	var sent: Array = []
	gate.request_sender = func(_m: int, path: String, _b: Variant, _d: Callable) -> void: sent.append(path)
	for mode in ["off", "", "play"]:
		gate.server_mode = mode
		if gate.can_buy_real_money():
			failures.append("no real-money purchase in mode '%s' without billing" % mode)
	gate.server_mode = "off"
	gate.buy_product("iom_pearls_120")
	if not sent.is_empty():
		failures.append("mode off launches nothing (%s)" % [sent])
	gate.server_mode = "fake"
	if not gate.can_buy_real_money():
		failures.append("test store mode can buy")
	gate.free()
	# A stale ad cap resets on load on a new UTC day.
	var ads := IslesStore.new()
	ads.save_path = "user://test_ads_%d.cfg" % Time.get_ticks_usec()
	ads.ads_today = 5
	ads._ads_day = "2000-01-01"
	ads.save_local()
	var ads2 := IslesStore.new()
	ads2.save_path = ads.save_path
	ads2.load_local()
	if ads2.ads_today != 0:
		failures.append("ad cap resets on a new day (got %d)" % ads2.ads_today)
	ads.free()
	ads2.free()
	# Token refresher without a refresh token fails cleanly (no hang).
	var refreshed := {"called": false, "ok": true}
	scene._refresh_access(func(ok: bool, _t: String) -> void:
		refreshed["called"] = true
		refreshed["ok"] = ok)
	if not refreshed["called"] or refreshed["ok"]:
		failures.append("refresher reports failure without a refresh token")
	var fresh := IslesStore.new()
	fresh.configure_live("http://127.0.0.1:1", "abc\r\nX-Evil: 1")
	if fresh.live:
		failures.append("malformed token refused")
	fresh.free()
	if failures.is_empty():
		print("STORE_REVIEW_FIXES_TEST PASS")
		quit(0)
	else:
		for f in failures:
			print("STORE_REVIEW_FIXES_TEST FAIL ", f)
		quit(1)
