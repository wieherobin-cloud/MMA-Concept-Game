class_name FollowPoses
extends RefCounted
## Striking a fighter who falls or lies on the mat (FollowUpSystem), drawn: he steps to the spot the
## simulation gives him, bends hips and trunk exactly as far as his arm needs to reach the head or the
## body as it is drawn in this very frame, and strikes there. So one set of rules covers every way the
## other one can lie, and a head that is still on its way down.
## Goals in model space (FighterPose) with an identity root. The feet are pinned to the mat between
## steps. Owned by FighterAnimator (`follows`).

## Distance of the fist centre from the centre of the head / trunk at the contact (m).
const AT_HEAD := 0.155
const AT_BODY := 0.2
const AT_LEG := 0.13
## Share of the arm that is stretched at the contact.
const STRETCH := 0.9
## Wind-up of the arm until this share of the way to the impact.
const COCK := 0.5
## Deepest bend: hip height, how far the hips go back and the lean of hips and spine (rad).
const LOW_HIP := 0.56
const LOW_BACK := 0.16
const LOW_HIP_ROT := 0.78
const LOW_SPINE := 0.62
## The same dropping onto one knee behind an elbow.
const KNEE_HIP := 0.42
## Bend between two strikes and at the wind-up, as a share of what the strike needs.
const BEND_REST := 0.78
const BEND_COCK := 0.68
## A strike broken off on its way (the bell, or the other one is up again) goes back into the guard over this time (s).
const PULL_TIME := 0.28
## Feet about the spot (left foot; the right one mirrored in x, own z): beside him, astride, kicking.
const FEET := {
	&"over": [Vector3(0.19, 0.0, 0.17), Vector3(-0.21, 0.0, -0.27)],
	&"astride": [Vector3(0.33, 0.0, 0.1), Vector3(-0.33, 0.0, -0.08)],
}

var lib: PoseLibrary
var rig: FighterRig
## 0..1 how much of the bent pose shows.
var weight := 0.0
## Hand or foot at its contact point (model space) and the goal it was given, for tests.
var contact := Vector3.INF

var _seq := -1
var _last_t := 0.0
var _env := 0.0
var _env_from := 0.0
var _w_from := 0.0
var _hand_from := PackedVector3Array([Vector3.ZERO, Vector3.ZERO])
var _bend := 0.0
var _foot_from: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]  # world / height
var _foot_now: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _foot_to: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
## Height of each foot over the mat: a step that is cut short goes on from there.
var _lift_from := PackedFloat64Array([0.0, 0.0])
var _lift_now := PackedFloat64Array([0.0, 0.0])
var _first := 0
var _yaw_from: Array[float] = [0.0, 0.0]
var _yaw_now: Array[float] = [0.0, 0.0]
var _yaw_to := 0.0
var _elbow_down := 0.0
var _q := FighterPose.new()
## Rest of the strike that was broken off, and how long ago that was.
var _pull := FighterPose.new()
var _pull_t := PULL_TIME


func build(library: PoseLibrary) -> void:
	lib = library
	rig = lib.rig


static func _smooth(x: float) -> float:
	var v := clampf(x, 0.0, 1.0)
	return v * v * (3.0 - 2.0 * v)


## Writes the pose over the standing one in `p`. `last` / `last_node`: the frame drawn before (`fresh`:
## the first one of this follow-up), `node`: the fighter now, both in body units.
func evaluate(dt: float, a: CombatAnimState, p: FighterPose, last: FighterPose, last_node: Transform3D,
		node: Transform3D, fresh: bool, height: float) -> void:
	var inv := node.affine_inverse()
	var off := a.fu_stance == &"off"
	var pulled := off and not fresh and a.fu_seq != _seq
	if fresh or a.fu_seq != _seq:
		_begin(a, last, last_node, fresh, height)
		_pull_t = PULL_TIME
	_seq = a.fu_seq
	var t := a.fu_time
	var moving := a.fu_strike != &"" or off
	var way_len := a.fu_len if off else a.fu_windup * 0.85
	var way := clampf(t / maxf(way_len, 1e-3), 0.0, 1.0) if moving else 1.0
	# How much of it shows.
	if off:
		weight = _w_from * (1.0 - _smooth(t / maxf(a.fu_len, 1e-3)))
	else:
		weight = maxf(_w_from, _smooth(t / maxf(a.fu_windup * 0.8, 0.1))) if moving else 1.0
	var b := _q
	b.assign(lib.stance)
	var kick := a.fu_strike == &"fu_kick"
	var elbow := a.fu_strike == &"fu_elbow"
	var s := a.fu_side
	var hit := t / maxf(a.fu_windup, 1e-3) if moving and not off else 9.0
	var back := clampf((t - a.fu_windup) / maxf(a.fu_len - a.fu_windup, 1e-3), 0.0, 1.0) if moving and not off else 1.0
	# Bend: a share of what the arm needs to get there.
	if a.fu_strike != &"":
		if hit < COCK:
			_env = lerpf(_env_from, BEND_COCK, _smooth(hit / COCK))
		elif hit < 1.0:
			_env = lerpf(BEND_COCK, 1.0, _smooth((hit - COCK) / (1.0 - COCK)))
		else:
			_env = lerpf(1.0, BEND_REST, _smooth(back / 0.8))
	else:
		_env += (BEND_REST - _env) * (1.0 - exp(-8.0 * dt))
	var body := _opponent(a, height)
	var aim := _aim(a, body, s, kick)
	if not off:
		if kick:
			_bend += (0.12 - _bend) * (1.0 - exp(-14.0 * dt))
		elif aim != Vector3.INF and a.fu_strike != &"":
			var need := _solve_bend(a, b, aim, s, elbow)
			_bend = need if weight < 0.05 else lerpf(_bend, need, 1.0 - exp(-22.0 * dt))
	# Hips and trunk. The shoulder of the striking arm winds up and drives.
	var turn := 0.0
	if a.fu_strike != &"" and not kick:
		var sg := 1.0 if s == 1 else -1.0
		if hit < COCK:
			turn = -0.38 * _smooth(hit / COCK)
		elif hit < 1.0:
			turn = lerpf(-0.38, 0.42, _smooth((hit - COCK) / (1.0 - COCK)))
		else:
			turn = 0.42 * (1.0 - _smooth(back))
		turn *= sg
	_elbow_down += ((1.0 if elbow and hit > 0.3 and back < 0.6 else 0.0) - _elbow_down) * (1.0 - exp(-14.0 * dt))
	_trunk(b, _bend * _env, turn, _elbow_down)
	if kick:
		var sw := _smooth(hit) * (1.0 - _smooth(back))
		b.v[FighterPose.SPINE_ROT] += Vector3(-0.22, 0.25 if s == 1 else -0.25, 0.0) * sw
		b.v[FighterPose.HIP_ROT] += Vector3(-0.1, 0.5 if s == 1 else -0.5, 0.0) * sw
	# Looks at what he strikes.
	if aim != Vector3.INF:
		var hd := rig.fk_head(b)
		var d := aim - hd
		b.v[FighterPose.NECK_ROT] = Vector3(clampf(atan2(-d.y, Vector2(d.x, d.z).length()), -0.2, 1.15), clampf(atan2(d.x, maxf(d.z, 0.05)), -0.6, 0.6), 0.0)
		b.v[FighterPose.MISC] = Vector3(0.85, 0.0, 0.0)
	_arms(a, b, aim, s, hit, back, kick, elbow)
	for ch in FighterPose.COUNT:
		if ch < FighterPose.FOOT_L or ch > FighterPose.FOOT_R_ROT:
			p.v[ch] = p.v[ch].lerp(b.v[ch], weight)
	_feet(a, p, inv, way, kick, hit, back, aim, height)
	_reach(p)
	if pulled:
		_pull.diff(last, p)
		_pull_t = 0.0
	if _pull_t < PULL_TIME:
		_pull_t += dt
		p.add_scaled(_pull, 1.0 - _smooth(_pull_t / PULL_TIME))
	_last_t = t


func _begin(a: CombatAnimState, last: FighterPose, last_node: Transform3D, fresh: bool, height: float) -> void:
	_env_from = 0.35 if fresh else _env
	_w_from = 0.0 if fresh else weight
	if fresh:
		_bend = 0.0
		_elbow_down = 0.0
		_env = 0.35
	for s in 2:
		if fresh:
			_foot_from[s] = last_node * (last.v[FighterPose.FOOT_L + s] as Vector3)
			_lift_from[s] = maxf(0.0, _foot_from[s].y - PoseLibrary.ANKLE_Y)
			_foot_from[s].y = PoseLibrary.ANKLE_Y
			_yaw_from[s] = last_node.basis.get_euler().y + last.v[FighterPose.FOOT_L_ROT + s].y
		else:
			_foot_from[s] = _foot_now[s]
			_lift_from[s] = _lift_now[s]
			_yaw_from[s] = _yaw_now[s]
		_hand_from[s] = last.v[FighterPose.HAND_L + s]
	var spot := Transform3D(Basis(Vector3.UP, a.fu_spot.y), Vector3(a.fu_spot.x, 0.0, a.fu_spot.z) / height)
	_yaw_to = a.fu_spot.y
	for s in 2:
		var f: Vector3 = lib.stance.v[FighterPose.FOOT_L + s] if a.fu_stance == &"off" else FEET[a.fu_stance][s]
		_foot_to[s] = spot * Vector3(f.x, 0.0, f.z)
	# The foot with the longer way goes first.
	var d0 := Vector2(_foot_to[0].x - _foot_from[0].x, _foot_to[0].z - _foot_from[0].z).length()
	var d1 := Vector2(_foot_to[1].x - _foot_from[1].x, _foot_to[1].z - _foot_from[1].z).length()
	_first = 0 if d0 > d1 else 1


## The opponent as he is drawn, in this fighter's model space.
func _opponent(a: CombatAnimState, height: float) -> PackedVector3Array:
	var src := a.opp_down if not a.opp_down.is_empty() else a.opp_body
	var out := PackedVector3Array()
	if src.is_empty() or not a.opp_valid:
		return out
	var x := Transform3D(Basis(Vector3.UP, a.opp_yaw).scaled(Vector3.ONE * a.opp_height), a.opp_pos)
	for q in src:
		out.append(x * q / height)
	return out


## Centre of the target.
func _aim(a: CombatAnimState, body: PackedVector3Array, _s: int, _kick: bool) -> Vector3:
	if body.is_empty():
		return Vector3.INF
	return FollowUpSystem.target_point(body, a.fu_zone)


## Side the fist comes from, seen from the target.
func _approach(a: CombatAnimState, aim: Vector3, s: int, shoulder: Vector3) -> Vector3:
	var sg := 1.0 if s == 0 else -1.0
	var from := (shoulder - aim).normalized()
	match a.fu_strike:
		&"fu_hook":
			return (Vector3(sg, 0.12, 0.0) + from * 0.6).normalized()
		&"fu_upper":
			return Vector3(0.25 * sg, -1.0, -0.35).normalized()
		&"fu_hammer", &"fu_elbow":
			return (Vector3(0.25 * sg, 1.0, 0.0) + from * 0.3).normalized()
	return from


func _radius(a: CombatAnimState) -> float:
	return AT_HEAD if a.fu_zone == &"head" else (AT_BODY if a.fu_zone == &"body" else AT_LEG)


## Bend 0..1 with which the shoulder is one stretched arm away from the target.
func _solve_bend(a: CombatAnimState, b: FighterPose, aim: Vector3, s: int, elbow: bool) -> float:
	var arm := rig.arm_l1[s] + 0.02 if elbow else rig.max_arm_reach(s) * STRETCH
	var lo := 0.0
	var hi := 1.0
	for n in 9:
		var q := (lo + hi) * 0.5
		_trunk(b, q, 0.42 if s == 1 else -0.42, 1.0 if elbow else 0.0)
		var sh := rig.fk_shoulder(b, s)
		var at := aim + _approach(a, aim, s, sh) * (_radius(a) if not elbow else _radius(a) - 0.02)
		if sh.distance_to(at) > arm:
			lo = q
		else:
			hi = q
	return (lo + hi) * 0.5


func _trunk(b: FighterPose, q: float, turn: float, knee: float) -> void:
	var st := lib.stance
	var h0: Vector3 = st.v[FighterPose.HIP_POS]
	b.v[FighterPose.HIP_POS] = Vector3(h0.x * (1.0 - q), lerpf(h0.y, lerpf(LOW_HIP, KNEE_HIP, knee), q), lerpf(h0.z, -LOW_BACK * (1.0 - 0.6 * knee), q))
	var r0: Vector3 = st.v[FighterPose.HIP_ROT]
	var s0: Vector3 = st.v[FighterPose.SPINE_ROT]
	b.v[FighterPose.HIP_ROT] = r0.lerp(Vector3(LOW_HIP_ROT + 0.15 * knee, r0.y * 0.25, 0.0), q) + Vector3(0.0, turn * 0.35, 0.0)
	b.v[FighterPose.SPINE_ROT] = s0.lerp(Vector3(LOW_SPINE + 0.15 * knee, s0.y * 0.4, 0.0), q) + Vector3(0.0, turn * 0.65, 0.0)


func _arms(a: CombatAnimState, b: FighterPose, aim: Vector3, s: int, hit: float, back: float, kick: bool, elbow: bool) -> void:
	var st := lib.stance
	var c0 := rig.fk_chest(st.v[FighterPose.HIP_POS], st.v[FighterPose.HIP_ROT], st.v[FighterPose.SPINE_ROT])
	var c1 := rig.fk_chest(b.v[FighterPose.HIP_POS], b.v[FighterPose.HIP_ROT], b.v[FighterPose.SPINE_ROT])
	var ride := c1 * c0.affine_inverse()
	for k in 2:
		# The guard rides on the chest.
		b.v[FighterPose.HAND_L + k] = ride * (st.v[FighterPose.HAND_L + k] as Vector3)
		b.v[FighterPose.ELBOW_L + k] = ride.basis * (st.v[FighterPose.ELBOW_L + k] as Vector3)
	contact = Vector3.INF
	if kick or a.fu_strike == &"" or aim == Vector3.INF:
		return
	var sg := 1.0 if s == 0 else -1.0
	var sh := rig.fk_shoulder(b, s)
	var rest: Vector3 = b.v[FighterPose.HAND_L + s]
	var dir := _approach(a, aim, s, sh)
	var at := aim + dir * _radius(a)
	var cock := sh
	var via := Vector3.ZERO
	match a.fu_strike:
		&"fu_hook":
			cock = sh + Vector3(0.3 * sg, -0.02, -0.02)
			via = at + Vector3(0.24 * sg, 0.06, 0.0)
		&"fu_upper":
			cock = sh + Vector3(0.08 * sg, -0.42, -0.08)
			via = at + Vector3(0.05 * sg, -0.22, -0.18)
		&"fu_hammer":
			cock = sh + Vector3(0.1 * sg, 0.3, 0.1)
			via = at + Vector3(0.04 * sg, 0.34, 0.0)
		&"fu_elbow":
			cock = sh + Vector3(0.08 * sg, 0.24, 0.04)
			via = cock
		_:
			cock = sh + Vector3(0.08 * sg, 0.02, -0.1)
			via = cock.lerp(at, 0.5)
	var pole := Vector3(sg, -0.35, -0.5)
	if a.fu_strike == &"fu_hook":
		pole = Vector3(sg, 0.45, -0.3)
	elif a.fu_strike == &"fu_hammer":
		pole = Vector3(sg * 0.8, 0.3, -0.6)
	elif a.fu_strike == &"fu_upper":
		pole = Vector3(sg * 0.35, -0.6, -0.8)
	var land := at
	if elbow:
		# The point of the elbow comes down on him, the fist beside the ear.
		var l1 := rig.arm_l1[s]
		var e := sh + (at - sh).normalized() * l1
		var fold := (Vector3(-0.35 * sg, 0.75, 0.35)).normalized()
		land = e + fold * rig.arm_l2[s]
		pole = (e - (sh + land) * 0.5).normalized()
		contact = e
	else:
		contact = at
	var h: Vector3
	if hit < COCK:
		h = rest.lerp(cock, _smooth(hit / COCK))
	elif hit < 1.0:
		var v := (hit - COCK) / (1.0 - COCK)
		v = v * v * (1.6 - 0.6 * v)
		h = cock.lerp(via, v).lerp(via.lerp(land, v), v)
	else:
		# Stays on him for a moment, then back up into the guard.
		h = (land - dir * 0.03 * _smooth(back / 0.12) if not elbow else land).lerp(rest, _smooth((back - 0.18) / 0.82))
	b.v[FighterPose.HAND_L + s] = h
	var pw := _smooth(hit / 0.4) * (1.0 - _smooth((back - 0.3) / 0.7))
	b.v[FighterPose.ELBOW_L + s] = (b.v[FighterPose.ELBOW_L + s] as Vector3).normalized().slerp(pole.normalized(), pw)


func _feet(a: CombatAnimState, p: FighterPose, inv: Transform3D, way: float, kick: bool, hit: float, back: float,
		aim: Vector3, _height: float) -> void:
	var st := lib.stance
	for s in 2:
		var u := clampf(way / 0.62, 0.0, 1.0) if s == _first else clampf((way - 0.38) / 0.62, 0.0, 1.0)
		var w := _smooth(u)
		var d := Vector2(_foot_to[s].x - _foot_from[s].x, _foot_to[s].z - _foot_from[s].z).length()
		var g := _foot_from[s].lerp(_foot_to[s], w)
		var lift := sin(PI * u) * minf(d * 0.32, 0.24)
		lift = maxf(lift, _lift_from[s] * (1.0 - _smooth(way / 0.5)))
		_lift_now[s] = lift
		_foot_now[s] = Vector3(g.x, PoseLibrary.ANKLE_Y, g.z)
		_yaw_now[s] = lerp_angle(_yaw_from[s], _yaw_to + st.v[FighterPose.FOOT_L_ROT + s].y * (0.5 if a.fu_stance != &"off" else 1.0), w)
		var f := inv * Vector3(g.x, PoseLibrary.ANKLE_Y + lift, g.z)
		p.v[FighterPose.FOOT_L + s] = f
		p.v[FighterPose.FOOT_L_ROT + s] = Vector3(0.0, wrapf(_yaw_now[s] + inv.basis.get_euler().y, -PI, PI), 0.0)
		var out := 0.7 if a.fu_stance == &"astride" else 0.35
		var kn := Vector3(out if s == 0 else -out, 0.0, 1.0)
		p.v[FighterPose.KNEE_L + s] = (st.v[FighterPose.KNEE_L + s] as Vector3).normalized().slerp(kn.normalized(), weight)
	p.v[FighterPose.TOES] = p.v[FighterPose.TOES] * (1.0 - weight)
	p.v[FighterPose.MISC] = Vector3(p.v[FighterPose.MISC].x, 0.0, 0.0)
	if not kick or aim == Vector3.INF:
		return
	# The leg swings low into his ribs or his legs.
	var s := a.fu_side
	var sg := 1.0 if s == 0 else -1.0
	var home: Vector3 = p.v[FighterPose.FOOT_L + s]
	var hip := rig.fk_hip(p, s)
	var from := Vector3(hip.x - aim.x, 0.0, hip.z - aim.z).normalized()
	var at := aim + (from + Vector3(0.7 * sg, -0.25, 0.0)).normalized() * (_radius(a) + 0.02)
	at.y = maxf(at.y, PoseLibrary.ANKLE_Y + 0.02)
	var cock := home + Vector3(0.12 * sg, 0.2, -0.3)
	var via := at + Vector3(0.34 * sg, 0.1, -0.12)
	contact = at
	var h: Vector3
	if hit < 0.45:
		h = home.lerp(cock, _smooth(hit / 0.45))
	elif hit < 1.0:
		var v := (hit - 0.45) / 0.55
		v = v * v * (1.5 - 0.5 * v)
		h = cock.lerp(via, v).lerp(via.lerp(at, v), v)
	else:
		h = at.lerp(home, _smooth((back - 0.1) / 0.8)) + Vector3(0.0, 0.12 * sin(PI * clampf((back - 0.1) / 0.8, 0.0, 1.0)), 0.0)
	p.v[FighterPose.FOOT_L + s] = h
	var sw := _smooth(hit / 0.7) * (1.0 - _smooth(back / 0.8))
	p.v[FighterPose.MISC] = Vector3(p.v[FighterPose.MISC].x, sw if s == 0 else 0.0, sw if s == 1 else 0.0)
	p.v[FighterPose.FOOT_L_ROT + s] = p.v[FighterPose.FOOT_L_ROT + s] * (1.0 - sw) + Vector3(0.0, 0.0, 0.0)
	p.v[FighterPose.KNEE_L + s] = (p.v[FighterPose.KNEE_L + s] as Vector3).normalized().slerp(Vector3(0.35 * sg, 0.3, 1.0).normalized(), sw)


## Planted feet out of reach: the heel comes up, then the hips go to them.
func _reach(p: FighterPose) -> void:
	for n in 3:
		var pull := Vector3.ZERO
		for s in 2:
			var hip := rig.fk_hip(p, s)
			var d: Vector3 = p.v[FighterPose.FOOT_L + s] - hip
			var most := rig.max_leg_reach(s) * 0.985
			if d.length() > most:
				pull += d * (1.0 - most / d.length()) * 0.6
		if pull == Vector3.ZERO:
			return
		p.v[FighterPose.HIP_POS] += pull
		for s in 2:
			p.v[FighterPose.HAND_L + s] += pull * 0.0
