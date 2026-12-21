class_name FightBanner
extends Control
## Phase 3 centre-screen callouts (ROCKED, KNOCKDOWN) and the fight result (KO / TKO).
## Added by Game on top of the Hud. Nodes are built once; nothing is created per event.

const RED := Color(0.86, 0.13, 0.18)
const BLUE := Color(0.16, 0.39, 0.92)
const TEXT := Color(0.95, 0.95, 0.97)
const GOLD := Color(1.0, 0.8, 0.25)
const CALLOUT_LIFE := 1.6
const RESULT_FADE := 0.35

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
	# Callout centred 190 px above the screen centre, result panel in the centre.
	var callout_box := _center_box(-380.0)
	var result_box := _center_box(0.0)
	var bold := _font(700, 100)
	var cond := _font(700, 75)
	var reg := _font(400, 100)

	_callout = VBoxContainer.new()
	_callout.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_callout.alignment = BoxContainer.ALIGNMENT_CENTER
	_callout_title = _label(cond, 96, TEXT)
	_callout_sub = _label(bold, 26, TEXT)
	_callout.add_child(_callout_title)
	_callout.add_child(_callout_sub)
	_callout.visible = false
	callout_box.add_child(_callout)

	_result = PanelContainer.new()
	_result.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_result.custom_minimum_size = Vector2(720, 0)
	_result_style = StyleBoxFlat.new()
	_result_style.bg_color = Color(0.035, 0.04, 0.055, 0.88)
	_result_style.border_width_top = 6
	_result_style.corner_radius_top_left = 4
	_result_style.corner_radius_top_right = 4
	_result_style.corner_radius_bottom_left = 4
	_result_style.corner_radius_bottom_right = 4
	_result_style.content_margin_left = 40
	_result_style.content_margin_right = 40
	_result_style.content_margin_top = 18
	_result_style.content_margin_bottom = 24
	_result_style.shadow_color = Color(0, 0, 0, 0.5)
	_result_style.shadow_size = 24
	_result.add_theme_stylebox_override(&"panel", _result_style)
	var v := VBoxContainer.new()
	v.add_theme_constant_override(&"separation", 2)
	_result.add_child(v)
	_result_method = _label(cond, 150, GOLD)
	_result_winner = _label(cond, 46, TEXT)
	_result_detail = _label(bold, 24, Color(1, 1, 1, 0.75))
	_result_hint = _label(reg, 20, Color(1, 1, 1, 0.55))
	_result_hint.text = "Press R for a rematch"
	for l: Label in [_result_method, _result_winner, _result_detail, _result_hint]:
		v.add_child(l)
	_result.visible = false
	result_box.add_child(_result)


## Short callout, e.g. ("KNOCKDOWN", "Viper Reyes drops Volkov", RED).
func show_callout(title: String, sub: String, color: Color) -> void:
	_callout_title.text = title
	_callout_title.add_theme_color_override(&"font_color", color)
	_callout_sub.text = sub
	_callout_age = 0.0
	_callout.visible = true


## Fight result. `method` is &"ko" or &"tko"; `seconds` is the fight time.
func show_result(method: StringName, winner_name: String, corner_color: Color, finish: String, seconds: float) -> void:
	_callout.visible = false
	_callout_age = INF
	_result_method.text = "KO" if method == &"ko" else "TKO"
	_result_winner.text = "%s WINS" % winner_name.to_upper()
	var how := "Knockout" if method == &"ko" else "Technical knockout"
	_result_detail.text = "%s  ·  %s  ·  %d:%02d" % [how, finish, int(seconds) / 60, int(seconds) % 60]
	_result_style.border_color = corner_color
	_result_age = 0.0
	_result.visible = true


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
