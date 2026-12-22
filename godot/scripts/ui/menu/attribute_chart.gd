class_name AttributeChart
extends Control
## Horizontal bar chart of a fighter's FighterAttributes (0..100), drawn in one `_draw`.
## Bars animate towards the new values when the fighter changes (frame-rate independent).

## [attribute key, label]. All attributes the combat model uses, grouped stand-up / ground.
const ROWS: Array = [
	[&"punch_power", "PUNCH POWER"], [&"punch_speed", "PUNCH SPEED"],
	[&"kick_power", "KICK POWER"], [&"kick_speed", "KICK SPEED"],
	[&"movement", "MOVEMENT"], [&"stamina", "STAMINA"], [&"recovery", "RECOVERY"],
	[&"head_defense", "HEAD DEFENSE"], [&"body_defense", "BODY DEFENSE"],
	[&"wrestling", "WRESTLING"], [&"takedown_defense", "TAKEDOWN DEF"],
	[&"ground_control", "GROUND CONTROL"], [&"submission_attack", "SUBMISSIONS"],
	[&"submission_defense", "SUB DEFENSE"],
]
const ROW_H := 25.0
const LABEL_W := 170.0
const VALUE_W := 40.0
const TAU_S := 0.07
## Values from here on are printed in gold.
const ELITE := 90.0

var color := MenuStyle.RED
var font: Font
var font_value: Font
var _target := PackedFloat32Array()
var _shown := PackedFloat32Array()


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(560, ROW_H * ROWS.size())
	_target.resize(ROWS.size())
	_shown.resize(ROWS.size())
	set_process(false)


func set_attributes(attributes: Dictionary, animate: bool = true) -> void:
	for i in ROWS.size():
		_target[i] = float(attributes.get(ROWS[i][0], 0.0))
		if not animate:
			_shown[i] = _target[i]
	set_process(animate and is_inside_tree())
	queue_redraw()


func shown_value(key: StringName) -> float:
	for i in ROWS.size():
		if ROWS[i][0] == key:
			return _shown[i]
	return 0.0


func _process(delta: float) -> void:
	var k := 1.0 - exp(-delta / TAU_S)
	var moving := false
	for i in _shown.size():
		_shown[i] = lerpf(_shown[i], _target[i], k)
		if absf(_shown[i] - _target[i]) < 0.05:
			_shown[i] = _target[i]
		else:
			moving = true
	queue_redraw()
	if not moving:
		set_process(false)


func _draw() -> void:
	if font == null:
		return
	var bar_x := LABEL_W
	var bar_w := size.x - LABEL_W - VALUE_W - 8.0
	for i in ROWS.size():
		var y := i * ROW_H
		if i == 7 or i == 9:  # group separators: defence, grappling
			draw_line(Vector2(0, y + 1), Vector2(size.x, y + 1), Color(1, 1, 1, 0.06), 1.0)
		draw_string(font, Vector2(0, y + 17), String(ROWS[i][1]), HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(1, 1, 1, 0.55))
		var r := Rect2(bar_x, y + 7, bar_w, 10)
		draw_rect(r, Color(1, 1, 1, 0.07))
		var v := clampf(_shown[i] / 100.0, 0.0, 1.0)
		draw_rect(Rect2(r.position, Vector2(bar_w * v, r.size.y)), color)
		# 50 / 75 ticks
		for t: float in [0.5, 0.75]:
			draw_line(Vector2(bar_x + bar_w * t, y + 5), Vector2(bar_x + bar_w * t, y + 19), Color(0, 0, 0, 0.45), 1.0)
		draw_string(font_value, Vector2(size.x - VALUE_W, y + 18), str(roundi(_shown[i])), HORIZONTAL_ALIGNMENT_RIGHT, VALUE_W, 16,
			MenuStyle.GOLD if _shown[i] >= ELITE - 0.5 else Color.WHITE)
