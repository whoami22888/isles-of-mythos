class_name IslesStore
extends Node
## Isles storefront client. Fixed-price items only: no random rewards.
##
## Three backends, picked at run time:
## - Live (signed in): the server owns pearls, cosmetics, the Isles Pass and boosts.
##   Real-money purchases go through the Google Play Billing plugin
##   (Engine singleton "GodotGooglePlayBilling", plugin 3.3.0) and every receipt is
##   verified by POST /store/play/fulfill before anything is granted; the client then
##   consumes or acknowledges it with Play.
## - Live without the plugin (desktop / test server in STORE_MODE=fake): fake receipts.
## - Offline debug builds (or IOM_FAKE_STORE=1): a local fake store saved to user://.
##   Release builds offline cannot buy with real money.

signal changed
signal notice(text: String)
signal reward_granted(reward: Dictionary)

const CATALOG_PATH := "res://data/store_catalog.json"
const SAVE_PATH := "user://isles_store.cfg"
const PLUGIN := "GodotGooglePlayBilling"
const PLAY_PURCHASED := 1 # Android Purchase.PurchaseState.PURCHASED
const SLOTS := ["outfit", "sail", "companion_skin"]

var catalog: Dictionary = {}
var pearls := 0
## Offline gold wallet (live gold lives on the server profile).
var gold := 0
var owned: Dictionary = {}
var equipped: Dictionary = {}
var one_time: Dictionary = {}
var pass_xp := 0
var premium := false
var claimed: Dictionary = {}
var boosts: Dictionary = {}
var ads_today := 0
var admin := false
var live := false
var server_mode := ""
var fake_store := false
var save_path := SAVE_PATH
## (method: int, path: String, body: Variant, done: Callable(code, body)) -> void. Replaced in tests.
var request_sender: Callable
var play_prices: Dictionary = {}
var _base_url := ""
var _token := ""
var _billing: Object = null
var _granted_once: Dictionary = {}
var _xp_sources: Dictionary = {}
var _ads_day := ""

func _init() -> void:
	catalog = load_catalog()
	fake_store = OS.is_debug_build() or OS.get_environment("IOM_FAKE_STORE") == "1"
	if not OS.get_environment("IOM_STORE_SAVE").is_empty():
		save_path = OS.get_environment("IOM_STORE_SAVE")
	_reset_defaults()

static func load_catalog() -> Dictionary:
	var text := FileAccess.get_file_as_string(CATALOG_PATH)
	var parsed = JSON.parse_string(text)
	return parsed if parsed is Dictionary else {}

func _ready() -> void:
	if not request_sender.is_valid():
		request_sender = _send_http
	if not live:
		load_local()
	_connect_billing()

func _reset_defaults() -> void:
	owned.clear()
	equipped.clear()
	var defaults: Dictionary = catalog.get("defaultEquipped", {})
	for slot in defaults:
		owned[defaults[slot]] = true
		equipped[slot] = defaults[slot]

# --- Catalogue -------------------------------------------------------------

func products() -> Array:
	return catalog.get("products", [])

func cosmetics(slot := "") -> Array:
	var out: Array = []
	for c in catalog.get("cosmetics", []):
		if slot.is_empty() or c["slot"] == slot:
			out.append(c)
	return out

func product(id: String) -> Dictionary:
	for p in products():
		if p["productId"] == id:
			return p
	return {}

func cosmetic(id: String) -> Dictionary:
	for c in catalog.get("cosmetics", []):
		if c["id"] == id:
			return c
	return {}

func price_label(product_id: String) -> String:
	if play_prices.has(product_id):
		return play_prices[product_id]
	return "A$" + str(product(product_id).get("audListPrice", "?"))

func pass_tiers() -> Array:
	return catalog.get("pass", {}).get("tiers", [])

func xp_per_tier() -> int:
	return int(catalog.get("pass", {}).get("xpPerTier", 100))

func pass_tier() -> int:
	return mini(pass_tiers().size(), pass_xp / maxi(1, xp_per_tier()))

func tint_for(slot: String) -> Color:
	var c := cosmetic(str(equipped.get(slot, "")))
	var t: Array = c.get("tint", [1, 1, 1])
	return Color(float(t[0]), float(t[1]), float(t[2]))

func boost_active(boost_id: String) -> bool:
	return float(boosts.get(boost_id, 0.0)) > Time.get_unix_time_from_system()

## Real-money buttons only when the server confirmed it can fulfil: "fake"
## (test store) or "play" with the billing plugin. Unknown or "off" never pays.
func can_buy_real_money() -> bool:
	if live:
		return server_mode == "fake" or (server_mode == "play" and _billing != null)
	return fake_store

func is_claimable(tier: int, track: String) -> bool:
	if tier > pass_tier() or claimed.has("%d:%s" % [tier, track]):
		return false
	return track == "free" or premium

# --- Actions ---------------------------------------------------------------

func buy_product(product_id: String) -> void:
	var p := product(product_id)
	if p.is_empty():
		return
	if p["kind"] == "one_time" and one_time.has(product_id):
		notice.emit("Already owned")
		return
	if live and not can_buy_real_money():
		notice.emit("Purchases are not available right now")
		return
	if live and server_mode == "play" and _billing:
		var result = _billing.call("purchase", product_id, "", "", false)
		if result is Dictionary and int(result.get("response_code", 0)) != 0:
			notice.emit("Purchase unavailable (%s)" % str(result.get("debug_message", result.get("response_code"))))
		return
	if live and server_mode == "fake":
		_fulfill(product_id, "fake:" + _random_id())
		return
	if not live and fake_store:
		_grant_product_local(p)
		notice.emit("Test store: %s" % p["name"])
		_save_and_emit()
		return
	notice.emit("Sign in to the online isles to buy %s" % p["name"])

func buy_cosmetic(item_id: String) -> void:
	if live:
		request_sender.call(HTTPClient.METHOD_POST, "/store/cosmetics/buy", {"itemId": item_id}, func(code: int, body: Variant) -> void:
			if code == 200:
				_apply_store_view(body.get("store", {}))
				# The premium pass lives in /pass, not the store view.
				refresh()
				notice.emit("Unlocked!" if not body.get("adminFree", false) else "Unlocked (admin: free)")
			else:
				notice.emit(_error_text(body)))
		return
	var price := premium_pass_pearls() if item_id == "pass.premium" else int(cosmetic(item_id).get("pearls", 0))
	if admin:
		price = 0  # admin free-shop mode, same as the server
	if item_id == "pass.premium":
		if premium:
			notice.emit("Already owned")
			return
	else:
		var c := cosmetic(item_id)
		if c.is_empty() or owned.has(item_id):
			notice.emit("Already owned")
			return
		if c.has("exclusive"):
			notice.emit("Earned from the Isles Pass or a pack")
			return
	if pearls < price:
		notice.emit("Not enough pearls")
		return
	pearls -= price
	if item_id == "pass.premium":
		premium = true
	else:
		owned[item_id] = true
	notice.emit("Unlocked!")
	_save_and_emit()

func premium_pass_pearls() -> int:
	return int(catalog.get("premiumPassPearls", 800))

func equip(item_id: String) -> void:
	var c := cosmetic(item_id)
	if c.is_empty() or not owned.has(item_id):
		return
	equipped[c["slot"]] = item_id
	if live:
		request_sender.call(HTTPClient.METHOD_POST, "/store/cosmetics/equip", {"itemId": item_id}, func(code: int, body: Variant) -> void:
			if code == 200 and body is Dictionary:
				equipped = body.get("equipped", equipped)
				changed.emit())
	_save_and_emit()

func claim_tier(tier: int, track: String) -> void:
	if not is_claimable(tier, track):
		return
	if live:
		request_sender.call(HTTPClient.METHOD_POST, "/pass/claim", {"tier": tier, "track": track}, func(code: int, body: Variant) -> void:
			if code == 200:
				refresh()
				notice.emit(reward_text(body.get("reward", {})))
			else:
				notice.emit(_error_text(body)))
		return
	var def: Dictionary = pass_tiers()[tier - 1]
	var reward: Dictionary = def[track]
	claimed["%d:%s" % [tier, track]] = true
	pearls += int(reward.get("pearls", 0))
	gold += int(reward.get("gold", 0))
	if reward.has("cosmetic"):
		owned[reward["cosmetic"]] = true
	if reward.has("boost"):
		_grant_boost_local(str(reward["boost"]))
	# Offline gold goes to the local wallet (live gold is paid by the server).
	reward_granted.emit(reward)
	notice.emit(reward_text(reward))
	_save_and_emit()

## Optional rewarded ad. Real ads need the AdMob plugin + Shane's AdMob IDs
## (config stub: res://data/ads_config.json); until then only the test store grants boosts.
func watch_ad(placement: String) -> void:
	var cap := int(catalog.get("adDailyCap", 5))
	if live:
		if server_mode != "fake":
			notice.emit("Rewarded ads are not configured yet")
			return
		request_sender.call(HTTPClient.METHOD_POST, "/ads/reward", {"placement": placement, "requestId": _random_id()}, func(code: int, body: Variant) -> void:
			if code == 200:
				refresh()
				notice.emit("Boost active: " + _boost_name(str(body.get("boostId", ""))))
			else:
				notice.emit(_error_text(body)))
		return
	if not fake_store:
		notice.emit("Rewarded ads are not configured yet")
		return
	_roll_ad_day()
	if ads_today >= cap:
		notice.emit("Daily ad limit reached (%d)" % cap)
		return
	ads_today += 1
	var boost_id := str(catalog.get("adPlacements", {}).get(placement, ""))
	if boost_id.is_empty():
		return
	_grant_boost_local(boost_id)
	notice.emit("Boost active: " + _boost_name(boost_id))
	_save_and_emit()

## Offline pass XP, idempotent per source key. Live XP is granted by the server.
func add_pass_xp(source_key: String, xp: int) -> int:
	if live or _xp_sources.has(source_key):
		return 0
	var amount := int(round(xp * 1.5)) if boost_active("pass_xp") else xp
	_xp_sources[source_key] = amount
	var before := pass_tier()
	pass_xp += amount
	if pass_tier() > before:
		notice.emit("Isles Pass tier %d reached!" % pass_tier())
	_save_and_emit()
	return amount

## Offline reward grant (login calendar, quests). Live rewards are paid by the server.
## Offline reward. once = true pays a source a single time, even across sessions.
func grant_local_reward(reward: Dictionary, source: String, once := false) -> bool:
	if live:
		return false
	if once:
		if _granted_once.has(source):
			return false
		_granted_once[source] = true
	pearls += int(reward.get("pearls", 0))
	if reward.has("cosmetic"):
		owned[str(reward["cosmetic"])] = true
	if reward.has("boost"):
		_grant_boost_local(str(reward["boost"]))
	gold += int(reward.get("gold", 0))
	_save_and_emit()
	return true

func claimable_count() -> int:
	var n := 0
	for tier in range(1, pass_tier() + 1):
		for track in ["free", "premium"]:
			if is_claimable(tier, track):
				n += 1
	return n

# --- Live ------------------------------------------------------------------

func configure_live(base_url: String, token: String) -> void:
	if token.is_empty() or token.contains("\n") or token.contains("\r"):
		push_warning("IslesStore: refusing a malformed session token")
		return
	live = true
	_base_url = base_url
	_token = token
	# The server is the only source of truth once signed in.
	pearls = 0
	pass_xp = 0
	premium = false
	claimed.clear()
	boosts.clear()
	one_time.clear()
	_reset_defaults()
	refresh()

func refresh() -> void:
	if not live:
		return
	request_sender.call(HTTPClient.METHOD_GET, "/store/catalog", null, func(code: int, body: Variant) -> void:
		if code == 200 and body is Dictionary:
			server_mode = str(body.get("mode", ""))
			changed.emit())
	request_sender.call(HTTPClient.METHOD_GET, "/store/me", null, func(code: int, body: Variant) -> void:
		if code == 200:
			_apply_store_view(body))
	request_sender.call(HTTPClient.METHOD_GET, "/pass", null, func(code: int, body: Variant) -> void:
		if code == 200 and body is Dictionary:
			pass_xp = int(body.get("xp", 0))
			premium = bool(body.get("premium", false))
			claimed.clear()
			for c in body.get("claimed", []):
				claimed["%d:%s" % [int(c["tier"]), str(c["track"])]] = true
			changed.emit())

func _apply_store_view(view: Variant) -> void:
	if not view is Dictionary or view.is_empty():
		return
	var raw_pearls: Variant = view.get("pearls", 0)
	pearls = int(str(raw_pearls)) if raw_pearls != null and str(raw_pearls).is_valid_int() else 0
	owned.clear()
	for id in view.get("owned", []):
		owned[id] = true
	equipped = view.get("equipped", equipped)
	one_time.clear()
	for id in view.get("oneTimeOwned", []):
		one_time[id] = true
	boosts.clear()
	for b in view.get("boosts", []):
		if not b is Dictionary or not b.get("boostId") is String or not b.get("expiresAt") is String:
			continue
		boosts[b["boostId"]] = Time.get_unix_time_from_datetime_string(str(b["expiresAt"]).substr(0, 19))
	ads_today = int(view.get("adsToday", 0))
	admin = bool(view.get("admin", false))
	changed.emit()

func _fulfill(product_id: String, token: String) -> void:
	request_sender.call(HTTPClient.METHOD_POST, "/store/play/fulfill", {"productId": product_id, "purchaseToken": token}, func(code: int, body: Variant) -> void:
		var already: bool = code == 400 and body is Dictionary and body.get("error") == "PURCHASE_TOKEN_ALREADY_CONSUMED"
		if code == 200:
			_apply_store_view(body.get("store", {}))
			notice.emit("Thank you! %s" % product(product_id).get("name", ""))
		elif not already:
			notice.emit(_error_text(body))
		# Only after the server has verified (or already credited) the receipt.
		if _billing and (code == 200 or already):
			if product(product_id).get("kind") == "consumable":
				_billing.call("consumePurchase", token)
			else:
				_billing.call("acknowledgePurchase", token)
		refresh())

# --- Google Play Billing plugin -------------------------------------------

func _connect_billing() -> void:
	if not Engine.has_singleton(PLUGIN):
		return
	_billing = Engine.get_singleton(PLUGIN)
	_billing.call("initPlugin")
	_billing.connect("connected", _on_billing_connected)
	_billing.connect("query_product_details_response", _on_product_details)
	_billing.connect("on_purchase_updated", _on_purchases)
	_billing.connect("query_purchases_response", _on_purchases)
	_billing.call("startConnection")

func _on_billing_connected() -> void:
	var ids := PackedStringArray()
	for p in products():
		ids.append(str(p["productId"]))
	_billing.call("queryProductDetails", ids, "inapp")
	# Recover purchases made while the app was closed or the server was unreachable.
	_billing.call("queryPurchases", "inapp", false)

func _on_product_details(response: Dictionary) -> void:
	for d in response.get("product_details", []):
		var offers = d.get("one_time_purchase_offer_details_list")
		if offers is Array and not offers.is_empty():
			play_prices[str(d["product_id"])] = str(offers[0].get("formatted_price", ""))
	changed.emit()

func _on_purchases(response: Dictionary) -> void:
	if int(response.get("response_code", 0)) != 0:
		if int(response.get("response_code", 0)) != 1: # 1 = user cancelled
			notice.emit("Purchase failed: " + str(response.get("debug_message", "")))
		return
	for purchase in response.get("purchases", []):
		if int(purchase.get("purchase_state", 0)) != PLAY_PURCHASED or bool(purchase.get("is_acknowledged", false)):
			continue
		for id in purchase.get("product_ids", []):
			if live:
				_fulfill(str(id), str(purchase["purchase_token"]))

# --- Offline fake store ----------------------------------------------------

func _grant_product_local(p: Dictionary) -> void:
	pearls += int(p.get("pearls", 0))
	for id in p.get("cosmetics", []):
		owned[id] = true
	if p.get("premiumPass", false):
		premium = true
	if p["kind"] == "one_time":
		one_time[p["productId"]] = true

func _grant_boost_local(boost_id: String) -> void:
	var minutes := float(catalog.get("boosts", {}).get(boost_id, {}).get("minutes", 15))
	var now := Time.get_unix_time_from_system()
	boosts[boost_id] = maxf(float(boosts.get(boost_id, 0.0)), now) + minutes * 60.0

## Offline only: live ad counts come from the server view.
func roll_ad_day() -> void:
	if not live:
		_roll_ad_day()

func _roll_ad_day() -> void:
	var day := Time.get_date_string_from_system(true)
	if day != _ads_day:
		_ads_day = day
		ads_today = 0

func load_local() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(save_path) != OK:
		return
	pearls = int(cfg.get_value("store", "pearls", 0))
	gold = int(cfg.get_value("store", "gold", 0))
	for id in cfg.get_value("store", "owned", []):
		owned[id] = true
	var eq: Dictionary = cfg.get_value("store", "equipped", {})
	for slot in eq:
		equipped[slot] = eq[slot]
	for id in cfg.get_value("store", "one_time", []):
		one_time[id] = true
	pass_xp = int(cfg.get_value("pass", "xp", 0))
	premium = bool(cfg.get_value("pass", "premium", false))
	for k in cfg.get_value("pass", "claimed", []):
		claimed[k] = true
	_xp_sources = cfg.get_value("pass", "sources", {})
	_granted_once = cfg.get_value("store", "granted_once", {})
	boosts = cfg.get_value("store", "boosts", {})
	_ads_day = str(cfg.get_value("store", "ads_day", ""))
	ads_today = int(cfg.get_value("store", "ads_today", 0))
	# A new UTC day resets the cap even if the player never taps WATCH AD.
	if not live:
		_roll_ad_day()

func save_local() -> void:
	if live:
		return
	var cfg := ConfigFile.new()
	cfg.set_value("store", "pearls", pearls)
	cfg.set_value("store", "gold", gold)
	cfg.set_value("store", "owned", owned.keys())
	cfg.set_value("store", "equipped", equipped)
	cfg.set_value("store", "one_time", one_time.keys())
	cfg.set_value("store", "boosts", boosts)
	cfg.set_value("store", "ads_day", _ads_day)
	cfg.set_value("store", "ads_today", ads_today)
	cfg.set_value("pass", "xp", pass_xp)
	cfg.set_value("pass", "premium", premium)
	cfg.set_value("pass", "claimed", claimed.keys())
	cfg.set_value("pass", "sources", _xp_sources)
	cfg.set_value("store", "granted_once", _granted_once)
	cfg.save(save_path)

func _save_and_emit() -> void:
	save_local()
	changed.emit()

# --- Helpers ---------------------------------------------------------------

func _boost_name(boost_id: String) -> String:
	return str(catalog.get("boosts", {}).get(boost_id, {}).get("name", boost_id))

func reward_text(reward: Variant) -> String:
	if not reward is Dictionary:
		return "Claimed"
	if reward.has("cosmetic"):
		return "Unlocked " + str(cosmetic(str(reward["cosmetic"])).get("name", reward["cosmetic"]))
	if reward.has("pearls"):
		return "+%d pearls" % int(reward["pearls"])
	if reward.has("boost"):
		return "Boost: " + _boost_name(str(reward["boost"]))
	return "+%d gold" % int(reward.get("gold", 0))

func _error_text(body: Variant) -> String:
	var code := str(body.get("error", "ERROR")) if body is Dictionary else "ERROR"
	var texts := {
		"INSUFFICIENT_PEARLS": "Not enough pearls", "ALREADY_OWNED": "Already owned", "NOT_FOR_SALE": "Earned from the Isles Pass or a pack",
		"TIER_LOCKED": "Reach this tier first", "PREMIUM_REQUIRED": "Unlock the premium track first", "AD_DAILY_CAP": "Daily ad limit reached",
		"STORE_NOT_CONFIGURED": "Store not available yet", "INVALID_PURCHASE_TOKEN": "Purchase could not be verified",
	}
	return texts.get(code, code)

func _random_id() -> String:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	return "%x%x" % [Time.get_ticks_usec(), rng.randi()]

## Renews the access token: (done: Callable(ok: bool, token: String)). Set by the island.
var token_refresher: Callable

func set_token(token: String) -> void:
	if not token.is_empty() and not token.contains("\n") and not token.contains("\r"):
		_token = token

func _send_http(method: int, path: String, body: Variant, done: Callable, retried := false) -> void:
	var http := HTTPRequest.new()
	# A stalled server must not hold the request forever (it then reports code 0).
	http.timeout = 15.0
	add_child(http)
	http.request_completed.connect(func(_result: int, code: int, _headers: PackedStringArray, raw: PackedByteArray) -> void:
		var parsed = JSON.parse_string(raw.get_string_from_utf8()) if raw.size() > 0 else {}
		http.queue_free()
		# Access tokens last 15 minutes: renew once and retry (purchase tokens are idempotent).
		if code == 401 and not retried and token_refresher.is_valid():
			token_refresher.call(func(ok: bool, token: String) -> void:
				if ok:
					set_token(token)
					_send_http(method, path, body, done, true)
				else:
					done.call(code, parsed if parsed != null else {}))
			return
		done.call(code, parsed if parsed != null else {}))
	var headers := PackedStringArray(["Authorization: Bearer " + _token, "Content-Type: application/json"])
	# Fastify rejects an empty body sent as JSON, so body-less POSTs send {}.
	var payload := "" if method == HTTPClient.METHOD_GET else ("{}" if body == null else JSON.stringify(body))
	http.request(_base_url.trim_suffix("/") + path, headers, method, payload)

# --- Cosmetics on models ---------------------------------------------------

## Adventurer.glb clothing materials (skin, hair and boots keep their colours).
const OUTFIT_SURFACES := {"Green": 0.62, "LightGreen": 0.82}

## Tints a model for a cosmetic slot. Outfits recolour clothing surfaces only;
## other slots multiply every surface. White restores the original colours.
static func apply_cosmetic(root: Node, slot: String, tint: Color) -> void:
	if root == null:
		return
	var white := tint.is_equal_approx(Color.WHITE)
	for node in root.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi.mesh == null:
			continue
		for i in mi.mesh.get_surface_count():
			var source := mi.mesh.surface_get_material(i)
			var surface_name := source.resource_name if source else ""
			if slot == "outfit" and not OUTFIT_SURFACES.has(surface_name):
				continue
			var material := mi.get_active_material(i)
			if material == null:
				continue
			var key := "cosmetic_base_%d" % i
			if not mi.has_meta(key):
				material = material.duplicate()
				mi.set_surface_override_material(i, material)
				mi.set_meta(key, IslesArtDirection.get_color(material))
			if slot == "companion_skin" and _recolour_texture(mi, i, material, tint, white):
				continue
			var base: Color = mi.get_meta(key)
			var color := base
			if not white:
				if slot == "outfit":
					var f: float = OUTFIT_SURFACES[surface_name]
					color = Color(tint.r * f, tint.g * f, tint.b * f, base.a)
				else:
					color = base * tint
			IslesArtDirection.set_color(material, color)

## ws(s)://host/ws -> http(s)://host, or "" when it is not a game socket URL.
static func http_base(endpoint: String) -> String:
	if not endpoint.ends_with("/ws"):
		return ""
	if endpoint.begins_with("wss://"):
		return "https://" + endpoint.substr(6).trim_suffix("/ws")
	if endpoint.begins_with("ws://"):
		return "http://" + endpoint.substr(5).trim_suffix("/ws")
	return ""

static var _skin_cache: Dictionary = {}

## Companion skins recolour the texture atlas (hue shift of saturated pixels, so
## eyes and greys survive); a plain multiply would only darken the atlas.
static func _recolour_texture(mi: MeshInstance3D, surface: int, material: Material, tint: Color, white: bool) -> bool:
	var param := "albedo_texture"
	var tex: Texture2D = null
	if material is ShaderMaterial:
		tex = (material as ShaderMaterial).get_shader_parameter(param) as Texture2D
	elif material is BaseMaterial3D:
		tex = (material as BaseMaterial3D).albedo_texture
	var key := "cosmetic_tex_%d" % surface
	if tex == null and not mi.has_meta(key):
		return false
	if not mi.has_meta(key):
		mi.set_meta(key, tex)
	var original: Texture2D = mi.get_meta(key)
	var result: Texture2D = original
	if not white:
		var cache_key := "%d:%s" % [original.get_rid().get_id(), tint.to_html()]
		if not _skin_cache.has(cache_key):
			var img := original.get_image()
			if img == null:
				return false
			img = img.duplicate()
			if img.is_compressed():
				img.decompress()
			img.convert(Image.FORMAT_RGBA8)
			for y in img.get_height():
				for x in img.get_width():
					var c := img.get_pixel(x, y)
					if c.s < 0.18:
						continue
					c = Color.from_hsv(tint.h, clampf(lerpf(c.s, tint.s, 0.5), 0.0, 1.0), clampf(c.v * lerpf(1.0, tint.v * 1.25, 0.6), 0.0, 1.0), c.a)
					img.set_pixel(x, y, c)
			_skin_cache[cache_key] = ImageTexture.create_from_image(img)
		result = _skin_cache[cache_key]
	if material is ShaderMaterial:
		(material as ShaderMaterial).set_shader_parameter(param, result)
	else:
		(material as BaseMaterial3D).albedo_texture = result
	return true
