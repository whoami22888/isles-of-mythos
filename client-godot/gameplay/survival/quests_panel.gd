class_name QuestsPanel
extends StorePanel
## Daily quests + 7-day login calendar overlay (same look as the shop).

var retention: IslesRetention

func _init() -> void:
	tab = "calendar"

func _ready() -> void:
	super._ready()
	retention.changed.connect(_rebuild)
	retention.notice.connect(func(text: String) -> void: _toast.text = text)

func _tab_defs() -> Dictionary:
	return {"calendar": "7-DAY CHEST", "daily": "DAILY QUESTS"}

func _build_tab(id: String) -> void:
	if id == "calendar":
		_build_calendar()
	else:
		_build_daily()

func _build_calendar() -> void:
	_body.add_child(_label("Log in each day for a chest. Missing a day never resets your progress.", 18, INK))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	for i in 7:
		var n := i + 1
		var reward: Dictionary = IslesRetention.LOGIN_REWARDS[i]
		var done := n < retention.calendar_day or (n == retention.calendar_day and retention.claimed_today)
		var today := n == retention.calendar_day and not retention.claimed_today
		var card := _card(Color(0.32, 0.17, 0.08) if today else CARD_BG, GOLD if today else (GOLD.darkened(0.5) if done else Color(0.3, 0.27, 0.22)))
		card.custom_minimum_size = Vector2(134 if n < 7 else 156, 210)
		var v := VBoxContainer.new()
		v.alignment = BoxContainer.ALIGNMENT_CENTER
		v.add_theme_constant_override("separation", 8)
		card.add_child(v)
		v.add_child(_label("DAY %d" % n, 18, GOLD if today else INK.darkened(0.2), true))
		if reward.has("cosmetic"):
			var sw := _swatch(store.cosmetic(str(reward["cosmetic"])), 56)
			sw.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
			v.add_child(sw)
		var text := _label(retention.reward_text(reward).replace("  ·  ", "\n").replace("Boost: ", ""), 15, INK, true)
		text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		text.custom_minimum_size = Vector2(118, 0)
		v.add_child(text)
		if done:
			v.add_child(_label("✓ CLAIMED", 14, GOLD, true))
		elif today:
			v.add_child(_buy_button("CLAIM", func() -> void: retention.claim_login(), true))
		row.add_child(card)
	_body.add_child(row)
	_body.add_child(_label("Day 7 repeats the cycle. Rewards are free: nothing in the chest is for sale.", 15, INK.darkened(0.25), true))

func _build_daily() -> void:
	_body.add_child(_label("Resets every day (UTC). Each quest also gives Isles Pass XP.", 18, INK))
	for q in retention.quests:
		var card := _card(CARD_BG, GOLD if q["complete"] and not q["claimed"] else Color(0.3, 0.27, 0.22))
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 14)
		card.add_child(row)
		var v := VBoxContainer.new()
		v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		v.add_child(_label("%s  %d/%d" % [q["text"], int(q["progress"]), int(q["target"])], 22, INK))
		var bar := ProgressBar.new()
		bar.custom_minimum_size = Vector2(0, 10)
		bar.show_percentage = false
		bar.max_value = int(q["target"])
		bar.value = int(q["progress"])
		bar.add_theme_stylebox_override("fill", _box(GOLD, GOLD, 0, 5, 0))
		bar.add_theme_stylebox_override("background", _box(Color(0, 0, 0, 0.45), Color.TRANSPARENT, 0, 5, 0))
		v.add_child(bar)
		v.add_child(_label(str(q["reward"]), 15, GOLD.darkened(0.1)))
		row.add_child(v)
		if q["claimed"]:
			row.add_child(_label("✓ DONE", 18, GOLD))
		else:
			var id := str(q["objectiveId"])
			row.add_child(_buy_button("CLAIM", func() -> void: retention.claim_quest(id), bool(q["complete"])))
		_body.add_child(card)
