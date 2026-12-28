class_name RoundPanel
extends Control
## The break between two rounds, between the fighters resting left and right: the score of the
## round, what the three judges saw, the condition of both fighters, and the way on.
## Built by the Hud; show_break() at the start of a break, update_break() every frame of it.
## Everything is drawn by hand and only when a shown value changes.

const W := 760.0
const H := 500.0
const TOP := 236.0
const PAD := 28.0
const RED := Hud.RED
const BLUE := Hud.BLUE
const FADE_IN := 0.3
## Bars in the middle column, relative to the better fighter; the other rows are counts.
const BAR_ROWS: Array = [["STRIKING", Scorecard.STRIKING], ["GRAPPLING", Scorecard.GRAPPLING]]

var font_name: Font
var font_caps: Font
var health_grad: Gradient

var _names: Array[String] = ["", ""]
var _card: Scorecard
var _round := 0
var _rounds := 0
## Health of head, body, left leg, right leg per corner.
var _health := [PackedFloat32Array([0, 0, 0, 0]), PackedFloat32Array([0, 0, 0, 0])]
var _stamina_pm := PackedInt32Array([-1, -1])
var _stamina_low: Array[bool] = [false, false]
var _prompt: Control
var _panel_sb: StyleBoxFlat
var _age := 0.0


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_CENTER_TOP)
	offset_left = -W * 0.5
	offset_right = W * 0.5
	offset_top = TOP
	offset_bottom = TOP + H
	visible = false
	_panel_sb = StyleBoxFlat.new()
	_panel_sb.bg_color = Color(0.035, 0.04, 0.055, 0.9)
	_panel_sb.border_width_top = 5
	_panel_sb.set_corner_radius_all(4)
	_panel_sb.shadow_color = Color(0, 0, 0, 0.45)
	_panel_sb.shadow_size = 20


## `prompt`: the key line that shows how to start the next round (bottom right).
func setup(name_font: Font, caps_font: Font, grad: Gradient, prompt: Control) -> void:
	font_name = name_font
	font_caps = caps_font
	health_grad = grad
	_prompt = prompt
	_prompt.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_prompt.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_prompt.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_prompt.offset_right = -PAD
	_prompt.offset_left = -PAD
	_prompt.offset_bottom = -15.0
	_prompt.offset_top = -15.0
	_prompt.visible = false
	add_child(_prompt)


## The break after round `round_no` of `rounds` begins. Fighters duck-typed as in the Hud.
func show_break(card: Scorecard, round_no: int, rounds: int, red: Object, blue: Object, names: Array[String]) -> void:
	_card = card
	_round = round_no
	_rounds = rounds
	_names = names
	for i in 2:
		var h: Object = (red if i == 0 else blue).get(&"health")
		for z in 4:
			_health[i][z] = float(h.get(Hud.ZONE_KEYS[z]))
	var s := card.middle_score(round_no - 1)
	_panel_sb.border_color = RED if s.x > s.y else (BLUE if s.y > s.x else Color(0.85, 0.85, 0.9, 0.6))
	_age = 0.0
	visible = true
	queue_redraw()


## Every frame of the break: the stamina coming back, and whether the round can be started.
func update_break(red: Object, blue: Object, can_start: bool, delta: float) -> void:
	_age += delta
	modulate.a = clampf(_age / FADE_IN, 0.0, 1.0)
	_prompt.visible = can_start
	for i in 2:
		var f: Object = red if i == 0 else blue
		var stamina := float(f.get(&"stamina"))
		var pm := Hud.to_permille(stamina, StaminaSystem.MAX)
		if pm != _stamina_pm[i]:
			_stamina_pm[i] = pm
			_stamina_low[i] = stamina < Hud.STAMINA_LOW
			queue_redraw()


func hide_break() -> void:
	visible = false
	_prompt.visible = false


# ------------------------------------------------------------------------------ drawing

func _draw() -> void:
	if _card == null or font_name == null:
		return
	draw_style_box(_panel_sb, Rect2(Vector2.ZERO, size))
	var dim := Color(1, 1, 1, 0.58)
	_text(font_caps, "END OF ROUND %d" % _round, 0.0, 42.0, W, 17, dim)
	_draw_score()
	_draw_rows()
	for i in 2:
		_draw_condition(i)
	draw_rect(Rect2(PAD, H - 62.0, W - 2.0 * PAD, 1.0), Color(1, 1, 1, 0.1))
	_draw_totals()


func _text(font: Font, text: String, x: float, y: float, w: float, font_size: int, color: Color,
		align := HORIZONTAL_ALIGNMENT_CENTER) -> void:
	draw_string(font, Vector2(x, y), text, align, w, Hud.fit_font_size(font, text, font_size, w), color)


## "10 – 9", who got the round, and the three judges.
func _draw_score() -> void:
	var r := _round - 1
	var s := _card.middle_score(r)
	var c := W * 0.5
	_text(font_name, str(s.x), c - 190.0, 134.0, 160.0, 104, RED.lightened(0.15) if s.x >= s.y else Color(RED.lightened(0.15), 0.6), HORIZONTAL_ALIGNMENT_RIGHT)
	_text(font_name, "–", c - 30.0, 124.0, 60.0, 60, Color(1, 1, 1, 0.5))
	_text(font_name, str(s.y), c + 30.0, 134.0, 160.0, 104, BLUE.lightened(0.25) if s.y >= s.x else Color(BLUE.lightened(0.25), 0.6), HORIZONTAL_ALIGNMENT_LEFT)
	var line := "EVEN ROUND"
	if s.x != s.y:
		line = "%s FOR %s" % ["DOMINANT ROUND" if mini(s.x, s.y) <= 8 else "ROUND", _names[0 if s.x > s.y else 1].to_upper()]
	_text(font_name, line, 0.0, 172.0, W, 28, Color(0.95, 0.95, 0.97))
	var each := 112.0
	var x := c - each * Scorecard.JUDGES * 0.5
	for j in Scorecard.JUDGES:
		var js := _card.round_score(r, j)
		_text(font_caps, "JUDGE %d" % (j + 1), x, 206.0, each, 12, Color(1, 1, 1, 0.45))
		_text(font_name, "%d–%d" % [js.x, js.y], x, 232.0, each, 26, _side_color(js))
		x += each


static func _side_color(s: Vector2i) -> Color:
	if s.x > s.y:
		return RED.lightened(0.45)
	return BLUE.lightened(0.5) if s.y > s.x else Color(0.9, 0.9, 0.92)


## What the judges saw: mirrored bars for striking and grappling, counts for the rest.
func _draw_rows() -> void:
	var t := _card.tallies[_round - 1]
	var c := W * 0.5
	var half := 170.0
	var y := 276.0
	for row: Array in BAR_ROWS:
		var a := t.value(row[1], 0)
		var b := t.value(row[1], 1)
		var m := maxf(maxf(a, b), 1.0)
		_text(font_caps, row[0], 0.0, y, W, 13, Color(1, 1, 1, 0.6))
		for i in 2:
			var v := (a if i == 0 else b) / m
			var x0 := c - 4.0 - half if i == 0 else c + 4.0
			draw_rect(Rect2(x0, y + 9.0, half, 9.0), Color(1, 1, 1, 0.07))
			var w := half * v
			var col := RED if i == 0 else BLUE
			var ahead := (a >= b) if i == 0 else (b >= a)
			draw_rect(Rect2(x0 + half - w if i == 0 else x0, y + 9.0, w, 9.0), col.lightened(0.1) if ahead else col.darkened(0.3))
		y += 46.0
	for row: Array in [["KNOCKDOWNS", t.knockdowns], ["SUBMISSION TRIES", t.chokes]]:
		_text(font_caps, row[0], 0.0, y, W, 13, Color(1, 1, 1, 0.6))
		for i in 2:
			var n: int = row[1][i]
			_text(font_name, str(n), c - half - 4.0 if i == 0 else c + 104.0, y + 4.0, half - 100.0, 26,
					Color(1, 1, 1, 0.3) if n == 0 else (RED if i == 0 else BLUE).lightened(0.4))
		y += 34.0


## The condition of one fighter: a figure in the colours of the health bars, and the stamina.
func _draw_condition(i: int) -> void:
	var cx := PAD + 74.0 if i == 0 else W - PAD - 74.0
	var accent := RED if i == 0 else BLUE
	_text(font_name, _names[i].to_upper(), cx - 100.0, 84.0, 200.0, 28, accent.lightened(0.35))
	var top := 102.0
	var h: PackedFloat32Array = _health[i]
	var zone: Array[Color] = []
	for z in 4:
		zone.append(health_grad.sample(clampf(h[z] / Hud.MAX_HEALTH, 0.0, 1.0)))
	var skin := Color(1, 1, 1, 0.16)
	# Front view: his left leg is on the right.
	draw_circle(Vector2(cx, top + 21.0), 19.0, zone[0], true, -1.0, true)
	for s: float in [-1.0, 1.0]:
		draw_line(Vector2(cx + s * 33.0, top + 58.0), Vector2(cx + s * 45.0, top + 112.0), skin, 13.0, true)
		draw_circle(Vector2(cx + s * 46.0, top + 120.0), 9.5, skin, true, -1.0, true)
		var leg := zone[2] if s > 0.0 else zone[3]
		draw_colored_polygon(PackedVector2Array([Vector2(cx + s * 3.0, top + 138.0), Vector2(cx + s * 27.0, top + 138.0),
				Vector2(cx + s * 25.0, top + 194.0), Vector2(cx + s * 21.0, top + 250.0), Vector2(cx + s * 8.0, top + 250.0),
				Vector2(cx + s * 7.0, top + 194.0)]), leg)
	draw_colored_polygon(PackedVector2Array([Vector2(cx - 31.0, top + 47.0), Vector2(cx + 31.0, top + 47.0),
			Vector2(cx + 25.0, top + 96.0), Vector2(cx + 27.0, top + 133.0), Vector2(cx - 27.0, top + 133.0),
			Vector2(cx - 25.0, top + 96.0)]), zone[1])
	var ink := Color(0.03, 0.035, 0.05, 0.92)
	_text(font_name, _num(h[0]), cx - 15.0, top + 28.0, 30.0, 20, ink)
	_text(font_name, _num(h[1]), cx - 23.0, top + 98.0, 46.0, 26, ink)
	# The legs are too narrow for their numbers: beside them.
	_text(font_name, _num(h[3]), cx - 80.0, top + 200.0, 48.0, 20, zone[3].lightened(0.35), HORIZONTAL_ALIGNMENT_RIGHT)
	_text(font_name, _num(h[2]), cx + 32.0, top + 200.0, 48.0, 20, zone[2].lightened(0.35), HORIZONTAL_ALIGNMENT_LEFT)
	# Stamina under the figure.
	var bar := Rect2(cx - 72.0, top + 286.0, 144.0, 12.0)
	_text(font_caps, "STAMINA", cx - 72.0, top + 278.0, 144.0, 12, Color(1, 1, 1, 0.58))
	draw_rect(bar, Color(1, 1, 1, 0.08))
	var fill := bar
	fill.size.x *= clampf(_stamina_pm[i] / 1000.0, 0.0, 1.0)
	if i == 1:
		fill.position.x = bar.end.x - fill.size.x
	draw_rect(fill, Hud.STAMINA_LOW_COLOR if _stamina_low[i] else Hud.STAMINA_COLOR)


static func _num(v: float) -> String:
	return str(ceili(v)) if v > 0.0 else "0"


## Bottom left: the fight so far, once there is more than one round to add up.
func _draw_totals() -> void:
	var y := H - 24.0
	if _round < 2:
		_text(font_caps, "ROUND %d OF %d NEXT" % [_round + 1, _rounds], PAD, y, 400.0, 14, Color(1, 1, 1, 0.5), HORIZONTAL_ALIGNMENT_LEFT)
		return
	_text(font_caps, "SCORECARDS", PAD, y, 160.0, 14, Color(1, 1, 1, 0.5), HORIZONTAL_ALIGNMENT_LEFT)
	var x := PAD + 140.0
	for j in Scorecard.JUDGES:
		var t := _card.total(j)
		_text(font_name, "%d–%d" % [t.x, t.y], x, y + 3.0, 84.0, 26, _side_color(t))
		x += 98.0
