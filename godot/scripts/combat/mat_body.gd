class_name MatBody
extends RefCounted
## The one on the mat is in the way of the one on his feet (docs/nachsetzen.md). Owned by CombatSystem as
## `combat.mat`. Who walks straight at him stops in front of him, who comes at an angle goes round him, and
## who stands where he comes down makes room. Strikes, dives and everything else that FollowUpSystem and
## GrappleSystem place themselves go on as before: they step over him on purpose.
##
## In the way is the outline (convex hull) of the body he is drawn with (HurtProxy.lying) against the feet
## and hips of the other one. Simulation only, no rolls. Order per step (CombatSystem.step):
##   steer(...)      turns the wish to walk along his side; release() puts it back after the movement
##   look_at(i)      whom he faces: the middle of the body, not the spot where he stood before he fell
##   keep_off(...)   after the movement: nobody ends the step in him

## Half widths (m, height scale 1) round the HurtProxy points.
const HEAD_R := 0.11
const TRUNK_R := 0.13
const LEG_R := 0.08
const ARM_R := 0.05
## The one on his feet, in his own frame (x = left, z = forward): toes in front, heel behind, hips.
const TOES := Vector2(0.12, 0.42)
const HEEL := Vector2(-0.15, -0.3)
const FOOT_R := 0.08
const HIPS_R := 0.2
## On the move the feet swing further out (m per m/s).
const STRIDE := 0.03
## The winner celebrates on his knees, with his legs wide.
const WON_R := 0.48
## What is higher than this (m, height scale 1) does not stop feet and hips: who begins to fall or is nearly up
## again is not on the mat.
const LOW := 0.85
## From this far off (m) he starts to go round him, straight ahead within about 4 degrees he does not.
const ROUND_FROM := 0.35
const STRAIGHT := 0.06
const ASIDE := 0.3
## Time (s) after which he tries the other side, when he has somewhere to go.
const NO_WAY := 0.4
## Making room: speed (m/s) per depth (m), and the most.
const ROOM_RATE := 9.0
const ROOM_SPEED := 1.5
## Further apart than this (m) nothing touches.
const FAR := 2.8
const DIRS := 16

var _proxy := HurtProxy.new()
var _w := PackedVector3Array()
var _r := PackedFloat64Array()
## Where he stood: the two keep this far apart as always (FighterMovement.separate_fighters).
var _root := Vector2.ZERO
var _on: Array[bool] = [false, false]
## Gap between fighter i on his feet and the other one (m, negative: overlap) and the way out of him.
var _gap := PackedFloat64Array([INF, INF])
var _out: Array[Vector2] = [Vector2.ZERO, Vector2.ZERO]
var _mid: Array[Vector2] = [Vector2.ZERO, Vector2.ZERO]
## Side on which he goes round him, and for how long he has not got on there.
var _side := PackedFloat64Array([0.0, 0.0])
var _stuck := PackedFloat64Array([0.0, 0.0])
var _wish: Array[Vector2] = [Vector2.ZERO, Vector2.ZERO]
var _turned: Array[bool] = [false, false]


func _init() -> void:
	_w.resize(HurtProxy.COUNT)
	_r.resize(HurtProxy.COUNT)
	_r.fill(ARM_R)
	for k: int in [HurtProxy.P_HEAD_A, HurtProxy.P_HEAD_B]:
		_r[k] = HEAD_R
	for k: int in [HurtProxy.P_CHEST_L, HurtProxy.P_CHEST_R, HurtProxy.P_ABD_A, HurtProxy.P_ABD_B]:
		_r[k] = TRUNK_R
	for k: int in [HurtProxy.P_HIP_L, HurtProxy.P_HIP_R, HurtProxy.P_KNEE_L, HurtProxy.P_KNEE_R,
			HurtProxy.P_ANKLE_L, HurtProxy.P_ANKLE_R]:
		_r[k] = LEG_R


func reset() -> void:
	for i in 2:
		_on[i] = false
		_gap[i] = INF
		_side[i] = 0.0
		_stuck[i] = 0.0
		_turned[i] = false


## Gap between fighter i and the one on the mat after the last step (m), INF when nobody lies there.
func gap(i: int) -> float:
	return _gap[i]


## The point fighter i turns to: the middle of the one on the mat, or where the other one stands.
func look_at(i: int, opp: FighterMovement) -> Vector2:
	return _mid[i] if _on[i] else Vector2(opp.x, opp.z)


## Before the movement: he does not walk into him but along him, the more the less he aims straight at him.
## `past`: he has somewhere to go (the corner) and goes round him in any case.
func steer(dt: float, a: Variant, b: Variant, past: bool) -> void:
	_steer(0, dt, a, past)
	_steer(1, dt, b, past)


func _steer(i: int, dt: float, me: Variant, past: bool) -> void:
	var intent: MoveIntent = me.intent
	_turned[i] = false
	if not _on[i] or _gap[i] >= ROUND_FROM:
		_side[i] = 0.0
		return
	var way := Vector2(intent.x, intent.z)
	var length := way.length()
	var n := _out[i]
	var into := -way.dot(n)
	if length < 1e-3 or into <= 0.0:
		return
	_wish[i] = way
	_turned[i] = true
	var along := way + n * into
	var t := n.orthogonal()
	var share := along.dot(t) / length
	var go := smoothstep(STRAIGHT, ASIDE, absf(share))
	if past:
		go = 1.0
		if _side[i] == 0.0:
			_side[i] = 1.0 if share >= 0.0 else -1.0
			_stuck[i] = 0.0
		# No way through between him and the fence: round the other side.
		_stuck[i] = _stuck[i] + dt if (me.movement as FighterMovement).speed() < 0.5 * length else 0.0
		if _stuck[i] > NO_WAY:
			_side[i] = -_side[i]
			_stuck[i] = 0.0
	else:
		_side[i] = signf(share)
	var near := 1.0 - smoothstep(0.0, ROUND_FROM, _gap[i])
	way = way.lerp(t * (_side[i] * go * length), near)
	intent.x = way.x
	intent.z = way.y


func release(a: Variant, b: Variant) -> void:
	for i in 2:
		if _turned[i]:
			var intent: MoveIntent = a.intent if i == 0 else b.intent
			intent.x = _wish[i].x
			intent.z = _wish[i].y


## After the movement: fighter i against the other one, who is on the mat (`on`) or not.
func keep_off(i: int, on: bool, me: Variant, opp: Variant) -> void:
	_on[i] = false
	_gap[i] = INF
	if not on:
		return
	var m: FighterMovement = me.movement
	var o: FighterMovement = opp.movement
	if not _proxy.lying(opp):
		return
	_proxy.to_world(o.x, o.z, o.yaw, opp.height_scale, _w)
	var mid := (_w[HurtProxy.P_HIP_L] + _w[HurtProxy.P_HIP_R] + _w[HurtProxy.P_CHEST_L] + _w[HurtProxy.P_CHEST_R]) * 0.25
	_mid[i] = Vector2(mid.x, mid.z)
	_on[i] = true
	if Vector2(m.x, m.z).distance_to(_mid[i]) > FAR:
		return
	# On his back he can kick up: who comes from there gets between his feet, within reach of them.
	var s: FighterCombatState = opp.combat
	var up := FollowUpSystem.lie_of(s) == &"back" and not s.ko
	_legs(HurtProxy.P_ANKLE_L, up)
	_legs(HurtProxy.P_KNEE_L, up and s.down_state == &"falling")
	_root = Vector2(o.x, o.z)
	_measure(i, m, me.height_scale, opp.height_scale, WON_R if (me.combat as FighterCombatState).won else HIPS_R)
	if _gap[i] >= 0.0:
		return
	var n := _out[i]
	# What he walked into him in this step he did not walk.
	var walked := (m.x - m.prev_x) * n.x + (m.z - m.prev_z) * n.y
	if walked < 0.0:
		var back := minf(-walked, -_gap[i])
		m.x += n.x * back
		m.z += n.y * back
		_gap[i] += back
	# The rest he steps back, as quickly as he is in the way.
	var speed := minf(-_gap[i] * ROOM_RATE, ROOM_SPEED)
	var v := m.vx * n.x + m.vz * n.y
	if v < speed:
		m.vx += n.x * (speed - v)
		m.vz += n.y * (speed - v)


## Both legs from point `k` of the left one on, `free`: not in the way.
func _legs(k: int, free: bool) -> void:
	_r[k] = -FAR if free else LEG_R
	_r[k + HurtProxy.P_HIP_R - HurtProxy.P_HIP_L] = _r[k]


## Gap and the way out: the direction in which the two outlines are furthest apart.
func _measure(i: int, m: FighterMovement, my_height: float, height: float, hips: float) -> void:
	var c := cos(m.yaw) * my_height
	var s := sin(m.yaw) * my_height
	var foot := FOOT_R * my_height + STRIDE * m.speed()
	var toes := Vector2(TOES.x * c + TOES.y * s, TOES.y * c - TOES.x * s)
	var heel := Vector2(HEEL.x * c + HEEL.y * s, HEEL.y * c - HEEL.x * s)
	var best := -INF
	var at := 0.0
	for k in DIRS:
		var a := TAU * k / DIRS
		var g := _apart(a, m, toes, heel, foot, hips * my_height, height)
		if g > best:
			best = g
			at = a
	var half := TAU / DIRS
	while half > 0.004:
		half *= 0.5
		for a: float in [at - half, at + half]:
			var g := _apart(a, m, toes, heel, foot, hips * my_height, height)
			if g > best:
				best = g
				at = a
	_gap[i] = best
	_out[i] = Vector2(sin(at), cos(at))


func _apart(a: float, m: FighterMovement, toes: Vector2, heel: Vector2, foot: float, hips: float, height: float) -> float:
	var x := sin(a)
	var z := cos(a)
	var body := -INF
	for k in HurtProxy.COUNT:
		var p := _w[k]
		if p.y < LOW * height:
			body = maxf(body, p.x * x + p.z * z + _r[k] * height)
	var feet := minf(toes.x * x + toes.y * z, heel.x * x + heel.y * z) - foot
	return m.x * x + m.z * z - maxf(body - minf(feet, -hips), _root.x * x + _root.y * z + 2.0 * FighterMovement.BODY_RADIUS)
