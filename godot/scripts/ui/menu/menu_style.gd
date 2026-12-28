class_name MenuStyle
extends RefCounted
## Shared look of the Phase 6 menus: the HUD's fonts (Bahnschrift via SystemFont), colours,
## dark panels with red / blue corner accents, keycaps and drawn DualShock face buttons.
## One instance is created by MainMenu; widgets get it passed in.

const RED := Color(0.86, 0.13, 0.18)
const BLUE := Color(0.16, 0.39, 0.92)
const GOLD := Color(1.0, 0.8, 0.25)
const TEXT := Color(0.95, 0.95, 0.97)
const TEXT_DIM := Color(1, 1, 1, 0.58)
const TEXT_FAINT := Color(1, 1, 1, 0.34)
const PANEL_BG := Color(0.035, 0.04, 0.05, 0.9)
const BUTTON_BG := Color(0.11, 0.115, 0.14, 0.95)
const FOCUS_BG := Color(0.2, 0.215, 0.27, 1.0)

var font_bold: Font
var font_name: Font      ## condensed bold, for titles and fighter names
var font_reg: Font
var font_caps: FontVariation  ## bold with letter spacing, for small captions
var theme: Theme


func _init() -> void:
	var names := PackedStringArray(["Bahnschrift", "Segoe UI", "Arial", "sans-serif"])
	font_bold = _sys(names, 700, 100)
	font_name = _sys(names, 700, 75)
	font_reg = _sys(names, 400, 100)
	font_caps = FontVariation.new()
	font_caps.base_font = font_bold
	font_caps.spacing_glyph = 2
	_make_theme()


static func _sys(names: PackedStringArray, weight: int, stretch: int) -> SystemFont:
	var f := SystemFont.new()
	f.font_names = names
	f.font_weight = weight
	f.font_stretch = stretch
	return f


func _make_theme() -> void:
	theme = Theme.new()
	theme.default_font = font_reg
	theme.default_font_size = 18
	theme.set_color(&"font_color", &"Label", TEXT)
	var normal := flat(BUTTON_BG, Color(1, 1, 1, 0.12), 1, 3)
	_pad(normal, 26, 10)
	# Hover only matters without focus (mouse hover grabs focus, see MainMenu._wire_button).
	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = Color(0.15, 0.16, 0.19, 0.98)
	var pressed := normal.duplicate() as StyleBoxFlat
	pressed.bg_color = Color(0.26, 0.09, 0.11, 1.0)
	pressed.border_color = RED
	# Focus is drawn on top of the normal box: lighter fill and a white rim. MainMenu adds the
	# animated corner-coloured bar on the left (FocusAccent).
	var focus := flat(Color(1, 1, 1, 0.08), Color(1, 1, 1, 0.85), 2, 3)
	var disabled := normal.duplicate() as StyleBoxFlat
	disabled.bg_color = Color(0.08, 0.085, 0.1, 0.8)
	for t: StringName in [&"Button"]:
		theme.set_stylebox(&"normal", t, normal)
		theme.set_stylebox(&"hover", t, hover)
		theme.set_stylebox(&"pressed", t, pressed)
		theme.set_stylebox(&"hover_pressed", t, pressed)
		theme.set_stylebox(&"focus", t, focus)
		theme.set_stylebox(&"disabled", t, disabled)
		theme.set_color(&"font_color", t, Color(1, 1, 1, 0.8))
		theme.set_color(&"font_hover_color", t, Color.WHITE)
		theme.set_color(&"font_focus_color", t, Color.WHITE)
		theme.set_color(&"font_pressed_color", t, Color.WHITE)
		theme.set_color(&"font_hover_pressed_color", t, Color.WHITE)
		theme.set_color(&"font_disabled_color", t, Color(1, 1, 1, 0.3))
		theme.set_font(&"font", t, font_name)
		theme.set_font_size(&"font_size", t, 28)


static func flat(bg: Color, border: Color, bw: int, radius: int) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(bw)
	s.set_corner_radius_all(radius)
	s.anti_aliasing = true
	return s


static func _pad(s: StyleBox, h: float, v: float) -> void:
	s.content_margin_left = h
	s.content_margin_right = h
	s.content_margin_top = v
	s.content_margin_bottom = v


## Dark menu panel; `accent` (alpha > 0) draws a top bar in that colour.
func panel(accent: Color = Color(0, 0, 0, 0), margin: float = 28.0) -> PanelContainer:
	var p := PanelContainer.new()
	var sb := flat(PANEL_BG, Color(1, 1, 1, 0.08), 1, 4)
	if accent.a > 0.0:
		sb.border_width_top = 5
		sb.border_color = accent
	_pad(sb, margin, margin * 0.8)
	sb.shadow_color = Color(0, 0, 0, 0.45)
	sb.shadow_size = 20
	p.add_theme_stylebox_override(&"panel", sb)
	return p


func label(text: String, font: Font, size: int, color: Color = TEXT) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override(&"font", font)
	l.add_theme_font_size_override(&"font_size", size)
	l.add_theme_color_override(&"font_color", color)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


## Small spaced caption with a corner-coloured tick in front ("RED CORNER").
func caption(text: String, accent: Color, size: int = 15) -> HBoxContainer:
	var h := hbox(10)
	var tick := ColorRect.new()
	tick.color = accent
	tick.custom_minimum_size = Vector2(5, size + 1)
	tick.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	tick.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(tick)
	h.add_child(label(text, font_caps, size, TEXT_DIM))
	return h


static func hbox(sep: int) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override(&"separation", sep)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return h


static func vbox(sep: int) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override(&"separation", sep)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return v


static func spacer(w: float, h: float = 0.0) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(w, h)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


func keycap(text: String, size: int = 15) -> PanelContainer:
	var pc := PanelContainer.new()
	pc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := flat(Color(0.12, 0.125, 0.155), Color(1, 1, 1, 0.26), 1, 3)
	sb.border_width_bottom = 2
	_pad(sb, 7, 1)
	pc.add_theme_stylebox_override(&"panel", sb)
	pc.custom_minimum_size.x = size + 13
	pc.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var l := label(text, font_bold, size, TEXT)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pc.add_child(l)
	return pc


## `[Key]` becomes a keycap, `{sq}` `{tri}` `{x}` `{o}` a drawn face button, `+` and plain
## words stay text. Same mini-language as the HUD help.
func key_line(spec: String, size: int = 15) -> HBoxContainer:
	var h := hbox(4)
	var i := 0
	var buf := ""
	while i < spec.length():
		var ch := spec[i]
		if ch == "[" or ch == "{":
			var j := spec.find("]" if ch == "[" else "}", i + 1)
			if buf.strip_edges() != "":
				h.add_child(label(buf.strip_edges(), font_reg, size, Color(1, 1, 1, 0.7)))
			buf = ""
			var token := spec.substr(i + 1, j - i - 1)
			if ch == "{":
				var g := PadGlyph.new(PadGlyph.SHAPES[token])
				g.custom_minimum_size = Vector2(size + 9, size + 9)
				h.add_child(g)
			else:
				h.add_child(keycap(token, size - 1))
			i = j + 1
		else:
			buf += ch
			i += 1
	if buf.strip_edges() != "":
		h.add_child(label(buf.strip_edges(), font_reg, size, Color(1, 1, 1, 0.7)))
	return h


## Bottom hint bar: ["{x}", "[Enter]", "SELECT"], ... -> glyphs/keys followed by a caption.
func hint_bar(hints: Array) -> HBoxContainer:
	var h := hbox(30)
	for hint: Array in hints:
		var item := hbox(6)
		for k in hint.size() - 1:
			item.add_child(key_line(hint[k], 15))
		item.add_child(label(String(hint[hint.size() - 1]), font_caps, 14, TEXT_DIM))
		h.add_child(item)
	return h


## A DualShock face button: dark round cap with the coloured □ / △ / ✕ / ○ drawn as lines,
## so it does not depend on the font having those glyphs (same drawing as the HUD help).
class PadGlyph extends Control:
	const SHAPES := {"sq": 0, "tri": 1, "x": 2, "o": 3}
	const COLORS: Array[Color] = [Color(0.96, 0.56, 0.78), Color(0.3, 0.88, 0.72),
		Color(0.5, 0.7, 1.0), Color(1.0, 0.42, 0.42)]
	var shape := 0

	func _init(s: int) -> void:
		shape = s
		custom_minimum_size = Vector2(24, 24)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		size_flags_vertical = Control.SIZE_SHRINK_CENTER

	func _draw() -> void:
		var c := size * 0.5
		var r := minf(size.x, size.y) * 0.5
		draw_circle(c, r, Color(0.12, 0.125, 0.155))
		draw_circle(c, r - 0.5, Color(1, 1, 1, 0.26), false, 1.0, true)
		var col := COLORS[shape]
		var k := r * 0.48
		match shape:
			0:
				draw_rect(Rect2(c - Vector2(k, k) * 0.9, Vector2(k, k) * 1.8), col, false, 1.8)
			1:
				var pts := PackedVector2Array([c + Vector2(0, -k * 1.05), c + Vector2(k, k * 0.72),
					c + Vector2(-k, k * 0.72), c + Vector2(0, -k * 1.05)])
				draw_polyline(pts, col, 1.8, true)
			2:
				draw_line(c + Vector2(-k, -k), c + Vector2(k, k), col, 2.0, true)
				draw_line(c + Vector2(k, -k), c + Vector2(-k, k), col, 2.0, true)
			3:
				draw_circle(c, k, col, false, 1.8, true)
