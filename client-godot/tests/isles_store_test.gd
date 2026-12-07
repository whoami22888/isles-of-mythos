extends SceneTree
## IslesStore: offline test store, Isles Pass, ad cap, live server calls and the
## Play Billing receipt flow (verify on the server before consume/acknowledge).

var failures := 0

func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ", what)

class FakeBilling extends RefCounted:
	var calls: Array = []
	func purchase(id: String, _a: String, _b: String, _c: bool) -> Dictionary:
		calls.append(["purchase", id])
		return {"response_code": 0}
	func consumePurchase(token: String) -> void:
		calls.append(["consume", token])
	func acknowledgePurchase(token: String) -> void:
		calls.append(["ack", token])

func _init() -> void:
	var save := "user://isles_store_test.cfg"
	DirAccess.remove_absolute(ProjectSettings.globalize_path(save))
	var s := IslesStore.new()
	s.save_path = save
	s.fake_store = true
	root.add_child(s)
	check(not s.catalog.is_empty(), "catalogue loads from res://data/store_catalog.json")
	check(JSON.stringify(s.catalog).to_lower().find("gacha") < 0 and JSON.stringify(s.catalog).to_lower().find("loot") < 0, "no random rewards in catalogue")
	check(s.equipped["outfit"] == "outfit.castaway" and s.owned.has("sail.canvas"), "defaults owned and equipped")
	# Starter pack in the offline test store.
	s.buy_product("iom_starter_pack")
	check(s.pearls == 300 and s.owned.has("outfit.captain") and s.owned.has("skin.tidepuck.coral"), "starter pack grants pearls and cosmetics")
	s.buy_product("iom_starter_pack")
	check(s.pearls == 300, "starter pack is one-time")
	s.buy_cosmetic("sail.crimson")
	check(s.pearls == 100 and s.owned.has("sail.crimson"), "pearl cosmetic purchase")
	s.buy_cosmetic("sail.midnight")
	check(not s.owned.has("sail.midnight") and s.pearls == 100, "insufficient pearls refused")
	s.buy_cosmetic("skin.tidepuck.golden")
	check(not s.owned.has("skin.tidepuck.golden"), "pass-exclusive not for sale")
	s.equip("sail.crimson")
	check(s.equipped["sail"] == "sail.crimson" and s.tint_for("sail").is_equal_approx(Color(0.7, 0.14, 0.14)), "equip + tint")
	s.equip("sail.midnight")
	check(s.equipped["sail"] == "sail.crimson", "cannot equip unowned")
	# Pass XP is idempotent per source; tiers claim once; premium gated.
	check(s.add_pass_xp("chapter:wreck", 150) == 150 and s.add_pass_xp("chapter:wreck", 150) == 0, "pass XP idempotent")
	check(s.pass_tier() == 1 and s.is_claimable(1, "free") and not s.is_claimable(1, "premium") and not s.is_claimable(2, "free"), "tier gating")
	s.claim_tier(1, "free")
	check(s.claimed.has("1:free") and not s.is_claimable(1, "free"), "claim once")
	# Ads: boost + daily cap of 5.
	for i in 6:
		s.watch_ad("boost.pass_xp")
	check(s.ads_today == 5 and s.boost_active("pass_xp"), "ad cap and boost")
	check(s.add_pass_xp("chapter:fire", 100) == 150, "pass XP boost +50%")
	# Persistence.
	var s2 := IslesStore.new()
	s2.save_path = save
	s2.load_local()
	check(s2.pearls == s.pearls and s2.owned.has("sail.crimson") and s2.equipped["sail"] == "sail.crimson" and s2.pass_xp == s.pass_xp and s2.claimed.has("1:free"), "saved and reloaded")
	s2.free()
	# Release builds offline cannot buy with real money.
	var r := IslesStore.new()
	r.save_path = "user://isles_store_release.cfg"
	r.fake_store = false
	root.add_child(r)
	r.buy_product("iom_pearls_120")
	check(r.pearls == 0 and not r.can_buy_real_money(), "no offline real-money purchases in release")
	# Live: server calls, then Play purchase verified before consume.
	var sent: Array = []
	var l := IslesStore.new()
	l.request_sender = func(method: int, path: String, body: Variant, done: Callable) -> void:
		sent.append([method, path, body])
		if path == "/store/play/fulfill":
			done.call(200, {"pearls": 650, "store": {"pearls": "650", "owned": [], "equipped": {}, "oneTimeOwned": [], "boosts": [], "adsToday": 0, "admin": false}})
		elif path == "/store/me":
			done.call(200, {"pearls": "650", "owned": ["outfit.castaway"], "equipped": {"outfit": "outfit.castaway"}, "oneTimeOwned": [], "boosts": [{"boostId": "haul_double", "expiresAt": "2099-01-01T00:00:00.000Z"}], "adsToday": 2, "admin": true})
		elif path == "/store/catalog":
			done.call(200, {"mode": "play"})
		else:
			done.call(200, {})
	root.add_child(l)
	var billing := FakeBilling.new()
	l._billing = billing
	l.configure_live("http://127.0.0.1:3107", "token")
	check(l.live and l.server_mode == "play" and l.admin and l.ads_today == 2 and l.boost_active("haul_double"), "live refresh applies server view")
	l.buy_product("iom_pearls_650")
	check(billing.calls == [["purchase", "iom_pearls_650"]], "live purchase opens Play billing")
	l._on_purchases({"response_code": 0, "purchases": [{"purchase_state": 1, "is_acknowledged": false, "product_ids": ["iom_pearls_650"], "purchase_token": "tok-123"}]})
	var fulfil := sent.filter(func(c: Array) -> bool: return c[1] == "/store/play/fulfill")
	check(fulfil.size() == 1 and fulfil[0][2] == {"productId": "iom_pearls_650", "purchaseToken": "tok-123"}, "receipt sent to server")
	check(billing.calls.back() == ["consume", "tok-123"], "consumable consumed only after server verification")
	l._on_purchases({"response_code": 0, "purchases": [{"purchase_state": 2, "product_ids": ["iom_pearls_650"], "purchase_token": "pending"}]})
	check(sent.filter(func(c: Array) -> bool: return c[1] == "/store/play/fulfill").size() == 1, "pending purchases are not fulfilled")
	l.watch_ad("boost.haul")
	check(sent.filter(func(c: Array) -> bool: return c[1] == "/ads/reward").is_empty(), "client-reported ads refused outside the fake store")
	check(IslesStore.http_base("wss://isles.example/ws") == "https://isles.example" and IslesStore.http_base("https://x") == "", "http base")
	# Outfit tint touches clothing surfaces only.
	var body: Node = (load("res://assets/rebuild/quaternius_umc/Adventurer.glb") as PackedScene).instantiate()
	root.add_child(body)
	IslesStore.apply_cosmetic(body, "outfit", Color(0.78, 0.22, 0.2))
	var tinted := 0
	var skin_ok := true
	for mi in body.find_children("*", "MeshInstance3D", true, false):
		for i in mi.mesh.get_surface_count():
			var n: String = mi.mesh.surface_get_material(i).resource_name
			var col := IslesArtDirection.get_color(mi.get_active_material(i))
			if n in ["Green", "LightGreen"] and col.r > col.g * 2.0:
				tinted += 1
			if n == "Skin" and not col.is_equal_approx(mi.mesh.surface_get_material(i).albedo_color):
				skin_ok = false
	check(tinted >= 3 and skin_ok, "outfit tint on clothing only (tinted=%d)" % tinted)
	IslesStore.apply_cosmetic(body, "outfit", Color.WHITE)
	for mi in body.find_children("*", "MeshInstance3D", true, false):
		for i in mi.mesh.get_surface_count():
			if not IslesArtDirection.get_color(mi.get_active_material(i)).is_equal_approx(mi.mesh.surface_get_material(i).albedo_color):
				check(false, "white restores original colours")
	print("isles_store_test: ", "PASS" if failures == 0 else "FAIL %d" % failures)
	quit(1 if failures else 0)
