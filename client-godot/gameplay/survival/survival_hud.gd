class_name SurvivalHud
extends Control
## Phone HUD for the survival scene: resource strip (top-left), Godot's
## built-in VirtualJoystick (bottom-left, engine control, MIT), look-drag on the right of the screen,
## a big hold-to-work action button with a health ring (bottom-right), a
## first/third-person toggle, an Auto-Work toggle and a centre crosshair.
## All buttons read raw touches so the action button can be held while the
## other thumb moves the stick (Godot GUI buttons only see touch index 0).

signal look_dragged(delta: Vector2)
signal action_held(held: bool)
signal view_toggled
signal auto_work_toggled(enabled: bool)
signal camp_requested
signal build_pressed
## Top-right menu buttons (quality, shop, pass, daily...).
signal top_button_pressed(id: String)
## Objective auto-path chip.
signal go_pressed
## A resource count went up (gathered, not set by a load).
signal count_added(item: String, amount: int)

const ITEMS := [
	["wood", "Wood", Color("#d9a35b")],
	["stone", "Stone", Color("#b9b4aa")],
	["iron", "Iron", Color("#9fb3c8")],
	["fibre", "Fibre", Color("#9bd162")],
]
const ACTION_RADIUS := 78.0

var joystick: VirtualJoystick
var auto_work := true
var action_label := "USE"
var action_enabled := false
var action_progress := 0.0
var action_pressed := false
var prompt := ""
var first_person := true
var show_camp := false
## Camp build button (offline sandbox recipes; see CampBuilder).
var show_build := false
## Current chapter goal (ObjectiveTracker) and chapter progress 0..1.
var objective := ""
var objective_progress := 0.0
## [{"id": String, "label": String, "badge": bool}] drawn right-to-left.
var top_buttons: Array = []
## GO chip state: shown when the current objective has a target.
var go_available := false
var go_active := false
## Sailing (Chapter 3): only the stick, the goal and subtitles stay; the
## on-foot buttons hide and the SailHud draws the helm controls.
var sailing := false:
	set(value):
		sailing = value
		var strip := get_node_or_null("ResourceStrip")
		if strip:
			strip.visible = not value
		queue_redraw()
var objective_chapter := "CHAPTER 1 · WASHED ASHORE"
var build_enabled := false
var build_value := "BUILD"
var build_caption := ""
var _counts: Dictionary = {}
var _count_labels: Dictionary = {}
var _chips: Dictionary = {}
var _look_index := -2
var _look_last := Vector2.ZERO
var _action_index := -2
var _toast: Label
var _prompt_label: Label
var _toast_tween: Tween
var _subtitle: Label
var _subtitle_tween: Tween
var _font: Font

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_font = ThemeDB.fallback_font
	var strip := HBoxContainer.new()
	strip.name = "ResourceStrip"
	strip.position = Vector2(18, 16)
	strip.add_theme_constant_override("separation", 10)
	strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(strip)
	for entry in ITEMS:
		var chip := PanelContainer.new()
		chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var style := StyleBoxFlat.new()
		style.bg_color = Color(0.06, 0.05, 0.04, 0.62)
		style.border_color = Color(entry[2], 0.85)
		style.set_border_width_all(2)
		style.set_corner_radius_all(18)
		style.content_margin_left = 12
		style.content_margin_right = 14
		style.content_margin_top = 4
		style.content_margin_bottom = 4
		chip.add_theme_stylebox_override("panel", style)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		chip.add_child(row)
		var dot := Label.new()
		dot.text = "●"
		dot.add_theme_color_override("font_color", entry[2])
		dot.add_theme_font_size_override("font_size", 22)
		row.add_child(dot)
		var name_label := Label.new()
		name_label.text = entry[1]
		name_label.add_theme_font_size_override("font_size", 18)
		name_label.add_theme_color_override("font_color", Color("#f1e4c8"))
		row.add_child(name_label)
		var count := Label.new()
		count.text = "0"
		count.custom_minimum_size.x = 34
		count.add_theme_font_size_override("font_size", 22)
		count.add_theme_color_override("font_color", Color.WHITE)
		count.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
		count.add_theme_constant_override("outline_size", 4)
		row.add_child(count)
		_counts[entry[0]] = 0
		_count_labels[entry[0]] = count
		_chips[entry[0]] = chip
		strip.add_child(chip)
	joystick = VirtualJoystick.new()
	joystick.name = "MoveStick"
	# Engine joystick feeds the same input actions the keyboard uses.
	joystick.action_left = "move_left"
	joystick.action_right = "move_right"
	joystick.action_up = "move_forward"
	joystick.action_down = "move_back"
	joystick.joystick_mode = VirtualJoystick.JOYSTICK_DYNAMIC
	joystick.visibility_mode = VirtualJoystick.VISIBILITY_ALWAYS
	joystick.joystick_size = 190.0
	joystick.tip_size = 84.0
	joystick.modulate = Color(1, 1, 1, 0.75)
	add_child(joystick)
	joystick.anchor_left = 0.0
	joystick.anchor_right = 0.36
	joystick.anchor_top = 0.42
	joystick.anchor_bottom = 1.0
	joystick.offset_left = 0.0
	joystick.offset_right = 0.0
	joystick.offset_top = 0.0
	joystick.offset_bottom = 0.0
	_prompt_label = Label.new()
	_prompt_label.add_theme_font_size_override("font_size", 20)
	_prompt_label.add_theme_color_override("font_color", Color("#fff3d6"))
	_prompt_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	_prompt_label.add_theme_constant_override("outline_size", 6)
	_prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_prompt_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_prompt_label)
	_toast = Label.new()
	_toast.add_theme_font_size_override("font_size", 26)
	_toast.add_theme_color_override("font_color", Color("#ffe7a8"))
	_toast.add_theme_color_override("font_outline_color", Color(0.1, 0.05, 0.0, 0.9))
	_toast.add_theme_constant_override("outline_size", 8)
	_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast.modulate.a = 0.0
	add_child(_toast)
	# Story subtitles: bottom-centre band between the stick and the buttons,
	# input-transparent so they never block touch.
	_subtitle = Label.new()
	_subtitle.name = "Subtitle"
	_subtitle.add_theme_font_size_override("font_size", 24)
	_subtitle.add_theme_color_override("font_color", Color("#fff6e2"))
	_subtitle.add_theme_color_override("font_outline_color", Color(0.05, 0.03, 0.02, 0.92))
	_subtitle.add_theme_constant_override("outline_size", 7)
	_subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_subtitle.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	_subtitle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_subtitle.modulate.a = 0.0
	add_child(_subtitle)

func _process(_delta: float) -> void:
	var view := get_viewport_rect().size
	_prompt_label.size = Vector2(420, 30)
	_prompt_label.position = Vector2(view.x - 440, view.y - 250)
	_prompt_label.text = prompt
	_toast.size = Vector2(view.x, 40)
	_toast.position = Vector2(0, view.y * 0.2)
	_subtitle.size = Vector2(view.x * 0.5, 96)
	_subtitle.position = Vector2(view.x * 0.25, view.y - 128)
	queue_redraw()

## Stick + keyboard share the move_* actions.
func move_vector() -> Vector2:
	return Input.get_vector("move_left", "move_right", "move_forward", "move_back")

func set_count(item: String, value: int, bump := false) -> void:
	if not _counts.has(item):
		return
	var before := int(_counts[item])
	_counts[item] = value
	_count_labels[item].text = str(value)
	if bump and value > before:
		count_added.emit(item, value - before)
	if bump:
		var chip: Control = _chips[item]
		chip.pivot_offset = chip.size * 0.5
		var tween := create_tween()
		tween.tween_property(chip, "scale", Vector2(1.22, 1.22), 0.07)
		tween.tween_property(chip, "scale", Vector2.ONE, 0.2).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

func count(item: String) -> int:
	return int(_counts.get(item, 0))

## Screen-space centre of a resource chip (drops fly here).
func slot_center(item: String) -> Vector2:
	var chip: Control = _chips.get(item)
	if chip == null:
		return Vector2(80, 30)
	return chip.global_position + chip.size * 0.5

func toast(text: String) -> void:
	_toast.text = text
	if _toast_tween:
		_toast_tween.kill()
	_toast.modulate.a = 1.0
	_toast_tween = create_tween()
	_toast_tween.tween_interval(1.6)
	_toast_tween.tween_property(_toast, "modulate:a", 0.0, 0.5)

## Story line (max ~3 short lines) shown for `seconds`, then faded.
func subtitle(text: String, seconds := 4.0) -> void:
	_subtitle.text = text
	if _subtitle_tween:
		_subtitle_tween.kill()
	_subtitle.modulate.a = 1.0
	_subtitle_tween = create_tween()
	_subtitle_tween.tween_interval(seconds)
	_subtitle_tween.tween_property(_subtitle, "modulate:a", 0.0, 0.6)

func subtitle_text() -> String:
	return _subtitle.text if _subtitle and _subtitle.modulate.a > 0.01 else ""

func _action_center() -> Vector2:
	var view := get_viewport_rect().size
	return Vector2(view.x - 130, view.y - 140)

func _view_center() -> Vector2:
	var view := get_viewport_rect().size
	return Vector2(view.x - 262, view.y - 74)

func _auto_center() -> Vector2:
	var view := get_viewport_rect().size
	return Vector2(view.x - 262, view.y - 190)

func _build_center() -> Vector2:
	var view := get_viewport_rect().size
	return Vector2(view.x - 130, view.y - 300)

func _camp_rect() -> Rect2:
	var view := get_viewport_rect().size
	return Rect2(view.x - 190, 14, 172, 48)

func _go_rect() -> Rect2:
	return Rect2(456, 64, 78, 56)

func _top_rect(i: int) -> Rect2:
	var view := get_viewport_rect().size
	return Rect2(view.x - 18 - (i + 1) * 94, 70 if show_camp else 16, 86, 38)

func _draw() -> void:
	var view := get_viewport_rect().size
	if sailing:
		_draw_objective()
		return
	for i in top_buttons.size():
		var r := _top_rect(i)
		draw_rect(r, Color(0.08, 0.06, 0.04, 0.68))
		draw_rect(r, Color(1, 0.85, 0.55, 0.55), false, 1.5)
		_draw_centered(str(top_buttons[i]["label"]), r.get_center(), 15, Color("#f1e4c8"))
		if top_buttons[i].get("badge", false):
			draw_circle(r.position + Vector2(r.size.x - 4, 4), 6, Color("#e63946"))
	if first_person:
		draw_circle(view * 0.5, 3.5, Color(1, 1, 1, 0.85))
		draw_arc(view * 0.5, 9.0, 0, TAU, 24, Color(0, 0, 0, 0.35), 2.0)
	var centre := _action_center()
	var fill := Color(0.08, 0.06, 0.04, 0.62)
	if action_enabled:
		fill = Color(0.55, 0.32, 0.1, 0.8) if not action_pressed else Color(0.85, 0.52, 0.16, 0.92)
	draw_circle(centre, ACTION_RADIUS, fill)
	draw_arc(centre, ACTION_RADIUS, 0, TAU, 64, Color(1, 0.9, 0.7, 0.55), 3.0)
	if action_enabled and action_progress > 0.0:
		draw_arc(centre, ACTION_RADIUS - 9, -PI * 0.5, -PI * 0.5 + TAU * action_progress, 64, Color("#ffd166"), 10.0, true)
	_draw_centered(action_label, centre, 26, Color.WHITE if action_enabled else Color(1, 1, 1, 0.45))
	_draw_round_button(_view_center(), "1ST" if first_person else "3RD", "VIEW")
	_draw_round_button(_auto_center(), "ON" if auto_work else "OFF", "AUTO")
	_draw_objective()
	if show_build:
		var bc := _build_center()
		draw_circle(bc, 46, Color(0.55, 0.32, 0.1, 0.82) if build_enabled else Color(0.08, 0.06, 0.04, 0.55))
		draw_arc(bc, 46, 0, TAU, 40, Color(1, 0.9, 0.7, 0.6 if build_enabled else 0.3), 2.0)
		_draw_centered(build_value, bc + Vector2(0, -7), 18, Color.WHITE if build_enabled else Color(1, 1, 1, 0.5))
		_draw_centered(build_caption, bc + Vector2(0, 15), 12, Color(1, 0.9, 0.75, 0.9 if build_enabled else 0.5))
	if show_camp:
		var rect := _camp_rect()
		draw_rect(rect, Color(0.08, 0.06, 0.04, 0.7))
		draw_rect(rect, Color(1, 0.85, 0.55, 0.7), false, 2.0)
		_draw_centered("Camp & Quests", rect.get_center(), 18, Color("#f1e4c8"))

func _draw_objective() -> void:
	if objective.is_empty():
		return
	var box := Rect2(18, 64, 430, 56)
	draw_rect(box, Color(0.06, 0.05, 0.04, 0.66))
	draw_rect(Rect2(box.position.x, box.position.y, 5, box.size.y), Color("#ffd166"))
	draw_string(_font, Vector2(34, 84), objective_chapter, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(1, 0.85, 0.55, 0.9))
	draw_string_outline(_font, Vector2(34, 108), objective, HORIZONTAL_ALIGNMENT_LEFT, 400, 19, 4, Color(0, 0, 0, 0.6))
	draw_string(_font, Vector2(34, 108), objective, HORIZONTAL_ALIGNMENT_LEFT, 400, 19, Color.WHITE)
	draw_rect(Rect2(box.position.x + 5, box.end.y - 3, (box.size.x - 5) * objective_progress, 3), Color("#ffd166"))
	if go_available:
		var g := _go_rect()
		draw_rect(g, Color(0.55, 0.32, 0.1, 0.85) if not go_active else Color(0.85, 0.52, 0.16, 0.95))
		draw_rect(g, Color(1, 0.85, 0.55, 0.8), false, 2.0)
		_draw_centered("STOP" if go_active else "GO", g.get_center() + Vector2(0, -6), 19, Color.WHITE)
		_draw_centered("auto-walk" if not go_active else "walking", g.get_center() + Vector2(0, 15), 10, Color(1, 0.9, 0.75, 0.9))

func _draw_round_button(centre: Vector2, value: String, caption: String) -> void:
	draw_circle(centre, 42, Color(0.08, 0.06, 0.04, 0.62))
	draw_arc(centre, 42, 0, TAU, 40, Color(1, 0.9, 0.7, 0.5), 2.0)
	_draw_centered(value, centre + Vector2(0, -6), 20, Color.WHITE)
	_draw_centered(caption, centre + Vector2(0, 16), 12, Color(1, 0.9, 0.75, 0.8))

func _draw_centered(text: String, centre: Vector2, font_size: int, color: Color) -> void:
	var size := _font.get_string_size(text, HORIZONTAL_ALIGNMENT_CENTER, -1, font_size)
	var origin := centre + Vector2(-size.x * 0.5, font_size * 0.35)
	draw_string_outline(_font, origin, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, 5, Color(0, 0, 0, 0.7))
	draw_string(_font, origin, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)

func _press_at(point: Vector2, index: int) -> bool:
	if sailing:
		return false
	if point.distance_to(_action_center()) <= ACTION_RADIUS + 8:
		_action_index = index
		action_pressed = true
		action_held.emit(true)
		return true
	if point.distance_to(_view_center()) <= 46:
		view_toggled.emit()
		return true
	if point.distance_to(_auto_center()) <= 46:
		auto_work = not auto_work
		auto_work_toggled.emit(auto_work)
		return true
	if show_build and point.distance_to(_build_center()) <= 50:
		build_pressed.emit()
		return true
	if go_available and not objective.is_empty() and _go_rect().has_point(point):
		go_pressed.emit()
		return true
	for i in top_buttons.size():
		if _top_rect(i).has_point(point):
			top_button_pressed.emit(str(top_buttons[i]["id"]))
			return true
	if show_camp and _camp_rect().has_point(point):
		camp_requested.emit()
		return true
	return false

func _release(index: int) -> void:
	if index == _action_index:
		_action_index = -2
		action_pressed = false
		action_held.emit(false)
	if index == _look_index:
		_look_index = -2

## A full-screen overlay (store, quests) owns touches while it is open.
var overlay_open := false:
	set(value):
		overlay_open = value
		if value:
			_look_index = -2
			if _action_index != -2 or action_pressed:
				_action_index = -2
				action_pressed = false
				action_held.emit(false)

func _input(event: InputEvent) -> void:
	if overlay_open:
		return
	var view := get_viewport_rect().size
	if event is InputEventScreenTouch:
		if event.pressed:
			if _press_at(event.position, event.index):
				get_viewport().set_input_as_handled()
			elif event.position.x > view.x * joystick.anchor_right and _look_index == -2:
				_look_index = event.index
				_look_last = event.position
		else:
			_release(event.index)
	elif event is InputEventScreenDrag and event.index == _look_index:
		look_dragged.emit(event.position - _look_last)
		_look_last = event.position
	elif event is InputEventMouseButton and not DisplayServer.is_touchscreen_available():
		if event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				if not _press_at(event.position, -10):
					_look_index = -10
					_look_last = event.position
			else:
				_release(-10)
	elif event is InputEventMouseMotion and _look_index == -10:
		look_dragged.emit(event.position - _look_last)
		_look_last = event.position
	elif event is InputEventKey and event.keycode == KEY_B and event.pressed and not event.echo and show_build:
		build_pressed.emit()
	elif event is InputEventKey and event.keycode == KEY_E and not event.echo:
		action_pressed = event.pressed
		action_held.emit(event.pressed)
