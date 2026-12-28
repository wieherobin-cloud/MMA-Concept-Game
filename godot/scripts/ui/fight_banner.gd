class_name FightBanner
extends Control
## Phase 3 centre-screen callouts (ROCKED, KNOCKDOWN, ROUND 2) and the fight result (KO / TKO /
## SUBMISSION / DECISION / DRAW).
## Added by Game on top of the Hud. Nodes are built once; nothing is created per event.

const RED := Color(0.86, 0.13, 0.18)
const BLUE := Color(0.16, 0.39, 0.92)
const TEXT := Color(0.95, 0.95, 0.97)
const GOLD := Color(1.0, 0.8, 0.25)
const CALLOUT_LIFE := 1.6
const RESULT_FADE := 0.35
## Callout top edge (px from the top, 1080p canvas): under the HUD plates / grapple label.
const CALLOUT_TOP := 140.0
## Result strip bottom edge (px from the bottom).
const RESULT_BOTTOM := 150.0
const RESULT_METHOD_SIZE := 120
## Compact callout (title + one line) so it ends above the heads in close ground shots.
const CALLOUT_TITLE_SIZE := 74
## Room between the two HUD plates.
const CALLOUT_WIDTH := 640.0

## Line under the result ("" hides it). Game clears it when the menu takes over.
var result_hint := "Press R for a rematch":
	set(v):
		result_hint = v
		if _result_hint:
			_result_hint.text = v
			_result_hint.visible = not v.is_empty()

var _callout: VBoxContainer
var _callout_title: Label
var _callout_sub: Label
var _callout_age := INF

var _result: PanelContainer
var _result_method: Label
var _result_winner: Label
var _result_detail: Label
var _result_hint: Label
var _result_style: StyleBoxFlat
var _result_age := INF


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# Callout high up (under the HUD grapple label, above the fighters heads), result strip
	# in the lower third.
	var callout_box := _top_box(CALLOUT_TOP)
	var result_box := _bottom_box(RESULT_BOTTOM)
	var bold := _font(700, 100)
	var cond := _font(700, 75)
	var reg := _font(400, 100)

	_callout = VBoxContainer.new()
	_callout.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_callout.alignment = BoxContainer.ALIGNMENT_CENTER
	_callout.add_theme_constant_override(&"separation", -6)
	_callout_title = _label(cond, CALLOUT_TITLE_SIZE, TEXT)
	_callout_sub = _label(bold, 22, TEXT)
	_callout.add_child(_callout_title)
	_callout.add_child(_callout_sub)
	_callout.visible = false
	callout_box.add_child(_callout)

	# Lower-third result strip: METHOD | winner / detail. It sits under the fighters so the
	# finish shot stays readable; Game shows it once the finish camera move is over.
	_result = PanelContainer.new()
	_result.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_result.custom_minimum_size = Vector2(980, 0)
	_result_style = StyleBoxFlat.new()
	_result_style.bg_color = Color(0.035, 0.04, 0.055, 0.9)
	_result_style.border_width_left = 8
	_result_style.corner_radius_top_left = 4
	_result_style.corner_radius_top_right = 4
	_result_style.corner_radius_bottom_left = 4
	_result_style.corner_radius_bottom_right = 4
	_result_style.content_margin_left = 34
	_result_style.content_margin_right = 40
	_result_style.content_margin_top = 10
	_result_style.content_margin_bottom = 14
	_result_style.shadow_color = Color(0, 0, 0, 0.5)
	_result_style.shadow_size = 24
	_result.add_theme_stylebox_override(&"panel", _result_style)
	var h := HBoxContainer.new()
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_theme_constant_override(&"separation", 30)
	_result.add_child(h)
	_result_method = _label(cond, RESULT_METHOD_SIZE, GOLD)
	_result_method.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(_result_method)
	var sep := ColorRect.new()
	sep.color = Color(1, 1, 1, 0.14)
	sep.custom_minimum_size = Vector2(2, 0)
	sep.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(sep)
	var v := VBoxContainer.new()
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_theme_constant_override(&"separation", 0)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(v)
	_result_winner = _label(cond, 50, TEXT)
	_result_detail = _label(bold, 24, Color(1, 1, 1, 0.75))
	_result_hint = _label(reg, 19, Color(1, 1, 1, 0.55))
	_result_hint.text = result_hint
	for l: Label in [_result_winner, _result_detail, _result_hint]:
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		v.add_child(l)
	_result.visible = false
	result_box.add_child(_result)


## Short callout, e.g. ("KNOCKDOWN", "Viper Reyes drops Volkov", RED).
func show_callout(title: String, sub: String, color: Color) -> void:
	_callout_title.text = title
	_callout_title.add_theme_font_size_override(&"font_size",
			Hud.fit_font_size(_callout_title.get_theme_font(&"font"), title, CALLOUT_TITLE_SIZE, CALLOUT_WIDTH))
	_callout_title.add_theme_color_override(&"font_color", color)
	_callout_sub.text = sub
	_callout_age = 0.0
	_callout.visible = true


## Fight result. `method` is &"ko", &"tko" or &"submission"; `finish` is the finishing
## move given by the caller (e.g. "Head kick", "Rear-naked choke"); `seconds` is the time in
## round `round_no` (0: the round is not shown). After the last round `method` is &"decision",
## or &"draw" (no winner, `winner_name` ""), and `finish` holds what the judges say.
func show_result(method: StringName, winner_name: String, corner_color: Color, finish: String, seconds: float,
		round_no: int = 0) -> void:
	_callout.visible = false
	_callout_age = INF
	_result_method.text = method_title(method)
	# Long titles get a smaller size so the panel keeps its width.
	_result_method.add_theme_font_size_override(&"font_size", RESULT_METHOD_SIZE if _result_method.text.length() <= 4 else 96)
	_result_winner.text = "%s WINS" % winner_name.to_upper() if winner_name != "" else "NO WINNER"
	var judges := method == &"decision" or method == &"draw"
	var at := "" if round_no < 1 else "Round %d  ·  " % round_no
	_result_detail.text = finish if judges else "%s  ·  %s  ·  %s%d:%02d" % [method_text(method), finish, at,
			int(seconds) / 60, int(seconds) % 60]
	_result_style.border_color = corner_color
	_result_age = 0.0
	_result.visible = true


## Big result title: "KO", "TKO", "SUBMISSION", "DECISION" (every other method: upper-cased id).
static func method_title(method: StringName) -> String:
	match method:
		&"ko":
			return "KO"
		&"tko":
			return "TKO"
		&"submission":
			return "SUBMISSION"
	return String(method).replace("_", " ").to_upper()


## Detail line wording: "Knockout", "Technical knockout", "Submission".
static func method_text(method: StringName) -> String:
	match method:
		&"ko":
			return "Knockout"
		&"tko":
			return "Technical knockout"
		&"submission":
			return "Submission"
	return String(method).replace("_", " ").capitalize()


func clear() -> void:
	_callout.visible = false
	_callout_age = INF
	_result.visible = false
	_result_age = INF


func is_result_visible() -> bool:
	return _result.visible


func _process(delta: float) -> void:
	if _callout.visible:
		_callout_age += delta
		var t := _callout_age
		# Punch in (scale 1.4 -> 1 in 0.12 s), hold, fade out over the last 0.4 s.
		var s := 1.0 + 0.4 * maxf(0.0, 1.0 - t / 0.12)
		_callout.pivot_offset = _callout.size * 0.5
		_callout.scale = Vector2(s, s)
		_callout.modulate.a = clampf((CALLOUT_LIFE - t) / 0.4, 0.0, 1.0)
		if t >= CALLOUT_LIFE:
			_callout.visible = false
	if _result.visible and _result_age < RESULT_FADE:
		_result_age += delta
		var k := clampf(_result_age / RESULT_FADE, 0.0, 1.0)
		_result.modulate.a = k
		_result.pivot_offset = _result.size * 0.5
		var s2 := 1.15 - 0.15 * k
		_result.scale = Vector2(s2, s2)


## Horizontally centred box whose content hangs from `top` px below the top edge.
func _top_box(top: float) -> CenterContainer:
	var c := _center_box(0.0)
	c.anchor_bottom = 0.0
	c.offset_top = top
	c.offset_bottom = top
	c.grow_vertical = Control.GROW_DIRECTION_END
	return c


## Horizontally centred box whose content sits `bottom` px above the bottom edge.
func _bottom_box(bottom: float) -> CenterContainer:
	var c := _center_box(0.0)
	c.anchor_top = 1.0
	c.offset_top = -bottom
	c.offset_bottom = -bottom
	c.grow_vertical = Control.GROW_DIRECTION_BEGIN
	return c


## Full-screen CenterContainer; a negative bottom offset moves its centre up.
func _center_box(bottom: float) -> CenterContainer:
	var c := CenterContainer.new()
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(c)
	c.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	c.offset_bottom = bottom
	return c


static func _font(weight: int, stretch: int) -> SystemFont:
	var f := SystemFont.new()
	f.font_names = PackedStringArray(["Bahnschrift", "Segoe UI", "Arial", "sans-serif"])
	f.font_weight = weight
	f.font_stretch = stretch
	return f


static func _label(font: Font, size: int, color: Color) -> Label:
	var l := Label.new()
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_override(&"font", font)
	l.add_theme_font_size_override(&"font_size", size)
	l.add_theme_color_override(&"font_color", color)
	l.add_theme_color_override(&"font_shadow_color", Color(0, 0, 0, 0.7))
	l.add_theme_constant_override(&"shadow_offset_x", 0)
	l.add_theme_constant_override(&"shadow_offset_y", 3)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l
