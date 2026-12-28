class_name MenuOption
extends Button
## One focusable settings row: CAPTION on the left, ‹ value › on the right.
## ←/→ (keys, D-pad, left stick; routed by MainMenu) step the value; ✕ / Enter / click step forward (a click on
## the left third steps back). With `bar = true` a segmented level bar is drawn before the
## value (volume). Emits `value_changed(index)`.

signal value_changed(index: int)

var items: PackedStringArray = []
var index := 0
var wrap := true
var _caption: Label
var _value: Label
var _bar: LevelBar
var _arrows: Array[Label] = []


## Segmented 0..1 bar, 10 cells.
class LevelBar extends Control:
	var level := 0.0
	var color := Color(0.86, 0.13, 0.18)

	func _init() -> void:
		custom_minimum_size = Vector2(150, 14)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		size_flags_vertical = Control.SIZE_SHRINK_CENTER

	func _draw() -> void:
		var n := 10
		var gap := 3.0
		var w := (size.x - gap * (n - 1)) / n
		for i in n:
			var on := float(i) + 0.5 < level * n
			draw_rect(Rect2(i * (w + gap), 0, w, size.y), color if on else Color(1, 1, 1, 0.12))


func setup(style: MenuStyle, caption: String, p_items: PackedStringArray, selected: int, with_bar: bool = false) -> MenuOption:
	items = p_items
	index = clampi(selected, 0, maxi(0, items.size() - 1))
	custom_minimum_size = Vector2(720, 62)
	focus_mode = Control.FOCUS_ALL
	var h := MenuStyle.hbox(14)
	h.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	h.offset_left = 26
	h.offset_right = -22
	add_child(h)
	_caption = style.label(caption, style.font_caps, 17, MenuStyle.TEXT_DIM)
	_caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_caption.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(_caption)
	if with_bar:
		_bar = LevelBar.new()
		h.add_child(_bar)
	var left := style.label("‹", style.font_bold, 30, MenuStyle.TEXT_FAINT)
	var right := style.label("›", style.font_bold, 30, MenuStyle.TEXT_FAINT)
	_value = style.label("", style.font_name, 26, MenuStyle.TEXT)
	_value.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_value.custom_minimum_size.x = 150
	for l: Label in [left, _value, right]:
		l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		h.add_child(l)
	_arrows = [left, right]
	focus_entered.connect(_refresh_focus.bind(true))
	focus_exited.connect(_refresh_focus.bind(false))
	_refresh()
	return self


func value() -> String:
	return items[index] if index < items.size() else ""


## Sets the index without emitting value_changed.
func set_index(i: int) -> void:
	index = clampi(i, 0, maxi(0, items.size() - 1))
	_refresh()


func step(d: int) -> void:
	if items.is_empty():
		return
	var n := index + d
	if wrap:
		n = posmod(n, items.size())
	else:
		n = clampi(n, 0, items.size() - 1)
	if n == index:
		return
	index = n
	_refresh()
	_pulse()
	value_changed.emit(index)


func set_bar_level(v: float) -> void:
	if _bar:
		_bar.level = v
		_bar.queue_redraw()


func _refresh() -> void:
	if _value:
		_value.text = value().to_upper()


func _refresh_focus(on: bool) -> void:
	_caption.add_theme_color_override(&"font_color", Color.WHITE if on else MenuStyle.TEXT_DIM)
	for a: Label in _arrows:
		a.add_theme_color_override(&"font_color", MenuStyle.RED if on else MenuStyle.TEXT_FAINT)


func _pulse() -> void:
	if not is_inside_tree():
		return
	_value.pivot_offset = _value.size * 0.5
	_value.scale = Vector2(1.14, 1.14)
	var tw := create_tween()
	tw.tween_property(_value, ^"scale", Vector2.ONE, 0.16).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


func _gui_input(event: InputEvent) -> void:
	# Keys / pad are handled by MainMenu (handle_input -> step), the mouse here.
	if event is InputEventMouseButton and event.pressed and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		var mb := event as InputEventMouseButton
		step(-1 if mb.position.x < size.x / 3.0 else 1)
		grab_focus()
		accept_event()


## ✕ / Enter (MainMenu activates the focused control through `pressed`).
func _pressed() -> void:
	step(1)
