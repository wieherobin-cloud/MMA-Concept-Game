class_name GroundDuelView
extends Control
## The position duel on the ground and in the clinch, drawn around the two fighters (Hud.update_ground_duel):
## - an arrow in the mover's corner colour on the side his transition goes to, with its name.
##   It fills up while it can still be blocked and turns white once it is through,
## - a shield on the side a fighter blocks, in his corner colour,
## - a gold ring while a player's counter window is open, running out with it,
## - how a transition ended: bounced off the shield, held back, or gone through.
## Directions are screen directions, the same ones the players push (GrappleData.LEFT ...).

## Distance of the arrows from the middle of the fighters: sideways, up, down.
const REACH_X := 430.0
const REACH_UP := 235.0
const REACH_DOWN := 205.0
## Arrows stay this far inside the screen: sides, top (plates, position label), bottom (hint).
const EDGE_X := 110.0
const EDGE_TOP := 300.0
const EDGE_BOTTOM := 245.0
const ARROW := 44.0
const POP_TIME := 0.12
const GHOST_TIME := 0.45
const RING := Vector2(330.0, 208.0)
const RING_POINTS := 48
## Both fighters move to the same side: the arrow that came second is drawn this far below.
const LANE := 128.0
const GOLD := Color(1.0, 0.8, 0.25)
const DARK := Color(0.03, 0.035, 0.05, 0.85)
const MOVE_NAMES := {&"advance": "PASS", &"escape": "ESCAPE", &"sweep": "SWEEP", &"getup": "GET UP", &"turn": "TURN",
	&"legs": "LEGS"}
const VECTORS := {
	&"left": Vector2.LEFT, &"right": Vector2.RIGHT, &"up": Vector2.UP, &"down": Vector2.DOWN,
}

## How a transition ended (ghost kinds).
enum { BLOCKED, HELD, THROUGH }

var colors: Array[Color] = [Color.RED, Color.BLUE]
var font: Font

var _centre := Vector2.ZERO
# Per fighter: what is shown (see FighterCombatState.g_*).
var _dir: Array[StringName] = [&"", &""]
var _move: Array[StringName] = [&"", &""]
var _age := PackedFloat32Array([0.0, 0.0])
var _fill := PackedFloat32Array([0.0, 0.0])
var _open: Array[bool] = [false, false]
var _lane := PackedInt32Array([0, 0])
var _deny: Array[StringName] = [&"", &""]
var _counter := PackedFloat32Array([0.0, 0.0])
## The last arrow of each fighter, after its transition ended: kind, seconds left.
var _ghost_dir: Array[StringName] = [&"", &""]
var _ghost := PackedInt32Array([0, 0])
var _ghost_left := PackedFloat32Array([0.0, 0.0])
var _shown := false
var _p := PackedVector2Array()


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)


func clear() -> void:
	for i in 2:
		_dir[i] = &""
		_deny[i] = &""
		_counter[i] = 0.0
		_ghost_dir[i] = &""
		_ghost_left[i] = 0.0
	queue_redraw()


## Every frame. `centre`: middle of the two fighters on the screen. `players`: bit 0 = red,
## bit 1 = blue is played by a person (only they get the counter ring). `on` false: no duel.
func update(on: bool, centre: Vector2, red: FighterCombatState, blue: FighterCombatState, players: int,
		delta: float) -> void:
	_centre = centre
	var any := false
	for i in 2:
		var s := red if i == 0 else blue
		var was := _dir[i]
		_dir[i] = s.g_dir if on else &""
		if _dir[i] != &"" and (was != _dir[i] or s.g_action_time < _age[i]):
			_lane[i] = 1 if _shows(1 - i, _dir[i]) and _lane[1 - i] == 0 else 0
		_deny[i] = s.g_deny if on else &""
		_counter[i] = s.g_counter if on and players & (1 << i) else 0.0
		if _dir[i] != &"":
			_ghost_dir[i] = _dir[i]
			_move[i] = s.g_action
			_age[i] = s.g_action_time
			_open[i] = s.g_open
			_fill[i] = clampf(s.g_action_time / maxf(0.01, s.g_action_len * GrappleData.DENY_UNTIL), 0.0, 1.0)
		_ghost_left[i] = maxf(0.0, _ghost_left[i] - delta)
		any = any or _dir[i] != &"" or _deny[i] != &"" or _counter[i] > 0.0 or _ghost_left[i] > 0.0
	if any or _shown:
		queue_redraw()
	_shown = any


## Fighter i's transition is over (combat events denied / held / position / sweep / standup).
func ended(i: int, kind: int) -> void:
	if _ghost_dir[i] == &"":
		return  # its arrow was never on the screen
	_ghost[i] = kind
	_ghost_left[i] = GHOST_TIME


func is_moving(i: int) -> bool:
	return _dir[i] != &""


func is_showing() -> bool:
	return _shown


## True while an arrow of fighter i (running or just over) is drawn in this direction.
func _shows(i: int, dir: StringName) -> bool:
	return _dir[i] == dir or (_dir[i] == &"" and _ghost_left[i] > 0.0 and _ghost_dir[i] == dir)


## Middle of the arrow for a direction (lane 1: below the one that is already there).
func spot(dir: StringName, lane: int = 0) -> Vector2:
	var v: Vector2 = VECTORS[dir]
	var c := _centre + v * Vector2(REACH_X, REACH_UP if v.y < 0.0 else REACH_DOWN)
	c.y += LANE * lane
	return Vector2(clampf(c.x, EDGE_X, maxf(EDGE_X, size.x - EDGE_X)),
			clampf(c.y, EDGE_TOP, maxf(EDGE_TOP, size.y - EDGE_BOTTOM)))


func _draw() -> void:
	for i in 2:
		if _counter[i] > 0.0:
			_ring(_counter[i] / GrappleData.COUNTER_WINDOW)
	for i in 2:
		var col := colors[i]
		if _dir[i] != &"":
			var pop := clampf(_age[i] / POP_TIME, 0.0, 1.0)
			if _open[i]:
				_arrow(spot(_dir[i], _lane[i]), VECTORS[_dir[i]], ARROW * lerpf(0.6, 1.0, pop), col, _fill[i], pop)
				_name(i, pop)
			else:
				_arrow(spot(_dir[i], _lane[i]), VECTORS[_dir[i]], ARROW, col.lerp(Color.WHITE, 0.7), 1.0, 0.55)
		elif _ghost_left[i] > 0.0:
			_draw_ghost(i)
		if _deny[i] != &"":
			# In front of the arrow it stops.
			_shield(spot(_deny[i], _lane[1 - i] if _dir[1 - i] == _deny[i] else 0), VECTORS[_deny[i]], col, 1.0, 1.0)


func _draw_ghost(i: int) -> void:
	var k := 1.0 - _ghost_left[i] / GHOST_TIME
	var v: Vector2 = VECTORS[_ghost_dir[i]]
	var at := spot(_ghost_dir[i], _lane[i])
	var fade := 1.0 - k * k
	match _ghost[i]:
		BLOCKED:
			_arrow(at - v * 46.0 * sqrt(k), v, ARROW, Color(0.5, 0.52, 0.58), 1.0, fade * 0.8)
			_shield(at, v, colors[1 - i].lerp(Color.WHITE, 0.75 * (1.0 - k)), fade, 1.0 + 0.25 * (1.0 - k))
		HELD:
			_arrow(at - v * 30.0 * sqrt(k), v, ARROW, Color(0.5, 0.52, 0.58), 1.0, fade * 0.8)
		THROUGH:
			_arrow(at + v * 40.0 * k, v, ARROW, Color.WHITE, 1.0, fade)


func _name(i: int, alpha: float) -> void:
	if font == null:
		return
	# Below the arrow; beside it when it points down (the shield is there).
	var at := spot(_dir[i], _lane[i]) + (Vector2(-110.0, ARROW + 34.0) if _dir[i] != &"down" else Vector2(ARROW + 14.0, 0.0))
	var align := HORIZONTAL_ALIGNMENT_CENTER if _dir[i] != &"down" else HORIZONTAL_ALIGNMENT_LEFT
	var text: String = MOVE_NAMES.get(_move[i], "")
	draw_string_outline(font, at, text, align, 220.0, 22, 8, Color(DARK, alpha * 0.9))
	draw_string(font, at, text, align, 220.0, 22, Color(1, 1, 1, alpha))


## Arrow pointing along v, filled up to `fill` (0..1) with the colour.
func _arrow(at: Vector2, v: Vector2, s: float, col: Color, fill: float, alpha: float) -> void:
	_shape(at, v, s, 1.0)
	_p.append(_p[0])
	_p.append(_p[1])
	draw_polyline(_p, Color(DARK, DARK.a * alpha), 11.0, true)
	_shape(at, v, s, 1.0)
	draw_colored_polygon(_p, Color(col.darkened(0.45), alpha))
	if fill > 0.03:
		_shape(at, v, s, fill)
		draw_colored_polygon(_p, Color(col.lightened(0.18), alpha))


## Fills _p with the arrow's outline (its first `fill` part).
func _shape(at: Vector2, v: Vector2, s: float, fill: float) -> void:
	var w := v.orthogonal()
	var x1 := lerpf(-1.0, 1.1, fill)
	var neck := 0.05
	_p.clear()
	_p.append(at + (v * -1.0 + w * 0.42) * s)
	if x1 <= neck:
		_p.append(at + (v * x1 + w * 0.42) * s)
		_p.append(at + (v * x1 - w * 0.42) * s)
	else:
		var h := maxf(0.02, 0.98 * (1.1 - x1) / (1.1 - neck))
		_p.append(at + (v * neck + w * 0.42) * s)
		_p.append(at + (v * neck + w * 0.98) * s)
		_p.append(at + (v * x1 + w * h) * s)
		_p.append(at + (v * x1 - w * h) * s)
		_p.append(at + (v * neck - w * 0.98) * s)
		_p.append(at + (v * neck - w * 0.42) * s)
	_p.append(at + (v * -1.0 - w * 0.42) * s)


## Curved wall just beyond the arrow.
func _shield(at: Vector2, v: Vector2, col: Color, alpha: float, grow: float) -> void:
	var c := at - v * 52.0
	var r := 118.0 * grow
	var a := v.angle()
	draw_arc(c, r, a - 0.62, a + 0.62, 20, Color(DARK, DARK.a * alpha), 20.0, true)
	draw_arc(c, r, a - 0.58, a + 0.58, 20, Color(col.lightened(0.25), alpha), 12.0, true)


## Counter window: a gold ellipse around the fighters that runs out from both ends.
func _ring(left: float) -> void:
	_p.clear()
	var half := PI * clampf(left, 0.0, 1.0)
	for k in RING_POINTS + 1:
		var a := PI * 0.5 + lerpf(-half, half, float(k) / RING_POINTS)
		_p.append(_centre + Vector2(cos(a), sin(a)) * RING)
	draw_polyline(_p, DARK, 13.0, true)
	draw_polyline(_p, GOLD, 7.0, true)
