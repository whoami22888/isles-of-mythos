class_name StorePanel
extends Control
## Full-screen Shop / Isles Pass / Boosts overlay. Presentation only: all state
## lives in IslesStore (server-verified when signed in).

signal closed

const INK := Color("#f1e4c8")
const GOLD := Color("#ffd166")
const PEARL := Color("#bfe6ff")
const PANEL_BG := Color(0.07, 0.06, 0.05, 0.96)
const CARD_BG := Color(0.13, 0.11, 0.09, 1.0)
const SLOT_TITLES := {"outfit": "OUTFITS", "sail": "SHIP SAILS", "companion_skin": "TIDE-PUCK SKINS"}

var store: IslesStore
var tab := "shop"
var _body: VBoxContainer
var _pearls: Label
var _tabs: Dictionary = {}
var _toast: Label

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.55)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var frame := PanelContainer.new()
	frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	frame.offset_left = 60
	frame.offset_right = -60
	frame.offset_top = 36
	frame.offset_bottom = -36
	frame.add_theme_stylebox_override("panel", _box(PANEL_BG, GOLD.darkened(0.35), 2, 18, 18))
	add_child(frame)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 12)
	frame.add_child(col)
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 10)
	col.add_child(header)
	var defs := _tab_defs()
	for id in defs:
		var b := _button(defs[id], 20)
		b.custom_minimum_size = Vector2(170, 48)
		b.pressed.connect(func() -> void: show_tab(id))
		header.add_child(b)
		_tabs[id] = b
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(spacer)
	_pearls = _label("", 24, PEARL)
	header.add_child(_pearls)
	var close := _button("✕", 22)
	close.custom_minimum_size = Vector2(52, 48)
	close.pressed.connect(func() -> void:
		closed.emit()
		queue_free())
	header.add_child(close)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	col.add_child(scroll)
	_body = VBoxContainer.new()
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body.add_theme_constant_override("separation", 14)
	scroll.add_child(_body)
	_toast = _label("", 20, GOLD)
	_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(_toast)
	store.changed.connect(_rebuild)
	store.notice.connect(func(text: String) -> void: _toast.text = text)
	show_tab(tab)

func show_tab(id: String) -> void:
	tab = id
	_rebuild()

func _rebuild() -> void:
	if not is_inside_tree():
		return
	_pearls.text = "◉ %d pearls" % store.pearls + ("   ● %d gold" % store.gold if not store.live else "") + ("   ADMIN: FREE" if store.admin else "")
	for id in _tabs:
		(_tabs[id] as Button).add_theme_stylebox_override("normal", _box(Color(0.45, 0.28, 0.1) if id == tab else CARD_BG, GOLD.darkened(0.3), 1, 12, 8))
	for child in _body.get_children():
		child.queue_free()
	_build_tab(tab)

## Tab ids -> titles. Subclasses (QuestsPanel) override these two.
func _tab_defs() -> Dictionary:
	return {"shop": "SHOP", "pass": "ISLES PASS", "boosts": "BOOSTS"}

func _build_tab(id: String) -> void:
	match id:
		"shop":
			_build_shop()
		"pass":
			_build_pass()
		"boosts":
			_build_boosts()

# --- Shop ------------------------------------------------------------------

func _build_shop() -> void:
	# Every one-time bundle the player does not own yet (starter pack first).
	for offer in store.products():
		if offer["kind"] != "one_time" or offer.get("premiumPass", false) or store.one_time.has(str(offer["productId"])):
			continue
		_body.add_child(_offer_card(offer))
	_build_shop_rest()

func _offer_card(offer: Dictionary) -> Control:
	var product_id := str(offer["productId"])
	var card := _card(Color(0.32, 0.17, 0.08), GOLD)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 18)
	card.add_child(row)
	var text := VBoxContainer.new()
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text.add_child(_label("ONE-TIME OFFER", 14, GOLD))
	text.add_child(_label(str(offer["name"]), 30, INK))
	var items: Array = ["%d pearls" % int(offer.get("pearls", 0))]
	if int(offer.get("gold", 0)) > 0:
		items.append("%d gold" % int(offer["gold"]))
	for id in offer.get("cosmetics", []):
		items.append(str(store.cosmetic(id).get("name", id)))
	text.add_child(_label("  ·  ".join(items), 18, INK.darkened(0.1)))
	row.add_child(text)
	for id in offer.get("cosmetics", []):
		row.add_child(_swatch(store.cosmetic(id), 64))
	row.add_child(_buy_button(store.price_label(product_id), func() -> void: store.buy_product(product_id), store.can_buy_real_money()))
	return card

func _build_shop_rest() -> void:
	_body.add_child(_section("PEARLS"))
	var packs := HBoxContainer.new()
	packs.add_theme_constant_override("separation", 12)
	for p in store.products():
		if p["kind"] != "consumable":
			continue
		var card := _card(CARD_BG, PEARL.darkened(0.4))
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var v := VBoxContainer.new()
		v.alignment = BoxContainer.ALIGNMENT_CENTER
		card.add_child(v)
		v.add_child(_label("◉ %d" % int(p["pearls"]), 30, PEARL, true))
		v.add_child(_label(str(p["name"]), 16, INK, true))
		var id := str(p["productId"])
		v.add_child(_buy_button(store.price_label(id), func() -> void: store.buy_product(id), store.can_buy_real_money()))
		packs.add_child(card)
	_body.add_child(packs)
	for slot in IslesStore.SLOTS:
		_body.add_child(_section(SLOT_TITLES[slot]))
		var grid := GridContainer.new()
		grid.columns = 4
		grid.add_theme_constant_override("h_separation", 12)
		grid.add_theme_constant_override("v_separation", 12)
		for c in store.cosmetics(slot):
			grid.add_child(_cosmetic_card(c))
		_body.add_child(grid)
	if not store.can_buy_real_money():
		_body.add_child(_label("Real-money purchases need the online isles (Google Play).", 15, INK.darkened(0.3)))

func _cosmetic_card(c: Dictionary) -> Control:
	var id := str(c["id"])
	var card := _card(CARD_BG, GOLD.darkened(0.6) if store.equipped.get(c["slot"]) != id else GOLD)
	card.custom_minimum_size = Vector2(240, 0)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	card.add_child(row)
	row.add_child(_swatch(c, 52))
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_child(_label(str(c["name"]), 17, INK))
	row.add_child(v)
	if store.equipped.get(c["slot"]) == id:
		v.add_child(_label("EQUIPPED", 14, GOLD))
	elif store.owned.has(id):
		var b := _button("EQUIP", 15)
		b.pressed.connect(func() -> void: store.equip(id))
		v.add_child(b)
	elif c.has("exclusive"):
		v.add_child(_label({"pass_free": "Isles Pass reward", "pass_premium": "Premium Pass reward", "starter_pack": "Starter Pack"}.get(c["exclusive"], ""), 13, INK.darkened(0.3)))
	else:
		var b := _button("FREE" if store.admin else "◉ %d" % int(c["pearls"]), 15)
		b.pressed.connect(func() -> void: store.buy_cosmetic(id))
		v.add_child(b)
	return card

# --- Pass ------------------------------------------------------------------

func _build_pass() -> void:
	var head := _card(Color(0.1, 0.2, 0.26), PEARL.darkened(0.3))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	head.add_child(row)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(v)
	v.add_child(_label("ISLES PASS · SEASON 1: THE PRIVATEER'S WAKE", 14, PEARL))
	var per := store.xp_per_tier()
	var tier := store.pass_tier()
	v.add_child(_label("Tier %d   ·   %d / %d XP" % [tier, store.pass_xp % per if tier < store.pass_tiers().size() else per, per], 26, INK))
	var bar := ProgressBar.new()
	bar.custom_minimum_size = Vector2(0, 12)
	bar.show_percentage = false
	bar.max_value = per
	bar.value = store.pass_xp % per if tier < store.pass_tiers().size() else per
	bar.add_theme_stylebox_override("fill", _box(GOLD, GOLD, 0, 6, 0))
	bar.add_theme_stylebox_override("background", _box(Color(0, 0, 0, 0.45), Color.TRANSPARENT, 0, 6, 0))
	v.add_child(bar)
	v.add_child(_label("Earn XP from chapter steps, daily quests and logging in.", 14, INK.darkened(0.25)))
	if not store.premium:
		row.add_child(_buy_button("PREMIUM " + store.price_label("iom_pass_s1_premium"), func() -> void: store.buy_product("iom_pass_s1_premium"), store.can_buy_real_money()))
		row.add_child(_buy_button("FREE" if store.admin else "◉ %d" % store.premium_pass_pearls(), func() -> void: store.buy_cosmetic("pass.premium"), true))
	else:
		row.add_child(_label("PREMIUM ✓", 22, GOLD))
	_body.add_child(head)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 330)
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var track := HBoxContainer.new()
	track.add_theme_constant_override("separation", 10)
	scroll.add_child(track)
	for t in store.pass_tiers():
		track.add_child(_tier_column(t))
	_body.add_child(scroll)
	scroll.ready.connect(func() -> void: scroll.scroll_horizontal = maxi(0, (tier - 2) * 160))

func _tier_column(t: Dictionary) -> Control:
	var n := int(t["tier"])
	var reached := n <= store.pass_tier()
	var col := VBoxContainer.new()
	col.custom_minimum_size = Vector2(150, 0)
	col.add_theme_constant_override("separation", 8)
	col.add_child(_label("TIER %d" % n, 16, GOLD if reached else INK.darkened(0.4), true))
	for track in ["free", "premium"]:
		var reward: Dictionary = t[track]
		var claimed := store.claimed.has("%d:%s" % [n, track])
		var border := GOLD if store.is_claimable(n, track) else Color(0.3, 0.27, 0.22)
		var card := _card(Color(0.16, 0.12, 0.2) if track == "premium" else CARD_BG, border)
		card.custom_minimum_size = Vector2(150, 130)
		card.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		var v := VBoxContainer.new()
		v.alignment = BoxContainer.ALIGNMENT_CENTER
		card.add_child(v)
		v.add_child(_label("PREMIUM" if track == "premium" else "FREE", 12, Color("#c9a7ff") if track == "premium" else INK.darkened(0.3), true))
		if reward.has("cosmetic"):
			var sw := _swatch(store.cosmetic(str(reward["cosmetic"])), 40)
			sw.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
			v.add_child(sw)
		var text := _label(store.reward_text(reward).replace("Unlocked ", "").replace("Boost: ", ""), 15, INK, true)
		text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		text.custom_minimum_size = Vector2(126, 0)
		v.add_child(text)
		if claimed:
			v.add_child(_label("✓ CLAIMED", 13, GOLD, true))
		elif store.is_claimable(n, track):
			var b := _button("CLAIM", 15)
			b.pressed.connect(func() -> void: store.claim_tier(n, track))
			v.add_child(b)
		elif track == "premium" and not store.premium:
			v.add_child(_label("LOCKED", 13, INK.darkened(0.4), true))
		col.add_child(card)
	return col

# --- Boosts ----------------------------------------------------------------

func _build_boosts() -> void:
	store.roll_ad_day()
	var cap := int(store.catalog.get("adDailyCap", 5))
	_body.add_child(_label("Optional: watch a short ad for a boost. Never required. %d of %d today." % [store.ads_today, cap], 18, INK))
	var placements: Dictionary = store.catalog.get("adPlacements", {})
	for placement in placements:
		var boost_id := str(placements[placement])
		var boost: Dictionary = store.catalog.get("boosts", {}).get(boost_id, {})
		var card := _card(CARD_BG, PEARL.darkened(0.4))
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 14)
		card.add_child(row)
		var v := VBoxContainer.new()
		v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		v.add_child(_label(str(boost.get("name", boost_id)), 24, INK))
		var left := float(store.boosts.get(boost_id, 0.0)) - Time.get_unix_time_from_system()
		v.add_child(_label("Active · %d min left" % ceili(left / 60.0) if left > 0 else "%d minutes" % int(boost.get("minutes", 0)), 16, GOLD if left > 0 else INK.darkened(0.3)))
		row.add_child(v)
		var p := str(placement)
		row.add_child(_buy_button("▶ WATCH AD", func() -> void: store.watch_ad(p), store.ads_today < cap))
		_body.add_child(card)

# --- Widgets ---------------------------------------------------------------

func _box(bg: Color, border: Color, width: int, radius: int, margin: int) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(width)
	s.set_corner_radius_all(radius)
	s.set_content_margin_all(margin)
	return s

func _card(bg: Color, border: Color) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", _box(bg, border, 2, 14, 14))
	return p

func _label(text: String, font_size: int, color: Color, centred := false) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_constant_override("outline_size", 4)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.6))
	if centred:
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return l

func _section(text: String) -> Label:
	return _label(text, 16, GOLD.darkened(0.15))

func _button(text: String, font_size: int) -> Button:
	var b := Button.new()
	b.text = text
	b.add_theme_font_size_override("font_size", font_size)
	b.add_theme_color_override("font_color", INK)
	b.add_theme_stylebox_override("normal", _box(Color(0.24, 0.17, 0.1), GOLD.darkened(0.3), 1, 10, 8))
	b.add_theme_stylebox_override("hover", _box(Color(0.36, 0.24, 0.12), GOLD, 1, 10, 8))
	b.add_theme_stylebox_override("pressed", _box(Color(0.55, 0.32, 0.1), GOLD, 1, 10, 8))
	b.add_theme_stylebox_override("disabled", _box(Color(0.15, 0.13, 0.11), Color(0.3, 0.27, 0.22), 1, 10, 8))
	return b

func _buy_button(text: String, action: Callable, enabled: bool) -> Button:
	var b := _button(text, 20)
	b.custom_minimum_size = Vector2(150, 54)
	b.add_theme_stylebox_override("normal", _box(Color(0.62, 0.38, 0.08), GOLD, 2, 12, 10))
	b.disabled = not enabled
	b.pressed.connect(action)
	return b

## Colour swatch for a cosmetic, shaped by slot (outfit tunic, sail, Tide-Puck blob).
func _swatch(c: Dictionary, size: float) -> Control:
	var sw := CosmeticSwatch.new()
	sw.custom_minimum_size = Vector2(size, size)
	var t: Array = c.get("tint", [1, 1, 1])
	sw.color = Color(float(t[0]), float(t[1]), float(t[2]))
	sw.slot = str(c.get("slot", ""))
	return sw

class CosmeticSwatch extends Control:
	var color := Color.WHITE
	var slot := ""

	func _draw() -> void:
		var s := size
		draw_rect(Rect2(Vector2.ZERO, s), Color(0, 0, 0, 0.35))
		match slot:
			"sail":
				draw_line(Vector2(s.x * 0.3, s.y * 0.1), Vector2(s.x * 0.3, s.y * 0.92), Color("#6b4a2b"), 3.0)
				draw_colored_polygon(PackedVector2Array([Vector2(s.x * 0.34, s.y * 0.14), Vector2(s.x * 0.86, s.y * 0.5), Vector2(s.x * 0.34, s.y * 0.8)]), color)
			"companion_skin":
				draw_circle(s * Vector2(0.5, 0.58), s.x * 0.32, color)
				draw_circle(s * Vector2(0.4, 0.5), s.x * 0.06, Color.WHITE)
				draw_circle(s * Vector2(0.6, 0.5), s.x * 0.06, Color.WHITE)
				draw_circle(s * Vector2(0.4, 0.5), s.x * 0.03, Color.BLACK)
				draw_circle(s * Vector2(0.6, 0.5), s.x * 0.03, Color.BLACK)
			_:
				draw_colored_polygon(PackedVector2Array([Vector2(s.x * 0.2, s.y * 0.22), Vector2(s.x * 0.38, s.y * 0.12), Vector2(s.x * 0.62, s.y * 0.12), Vector2(s.x * 0.8, s.y * 0.22), Vector2(s.x * 0.72, s.y * 0.4), Vector2(s.x * 0.68, s.y * 0.9), Vector2(s.x * 0.32, s.y * 0.9), Vector2(s.x * 0.28, s.y * 0.4)]), color)
