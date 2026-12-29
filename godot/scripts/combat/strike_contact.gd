class_name StrikeContact
extends RefCounted
## Where a strike meets the opponent, and how far the striker's body goes with it. One
## implementation for the picture (FighterAnimator) and for the simulation's body proxy
## (HurtProxy), so what is seen and what is hit cannot drift apart.
##
## All points are in the striker's MODEL space (x = left, y = up, z = forward, metres divided
## by his height scale). `body` holds the opponent as HurtProxy points (HurtProxy.P_*): in the
## game the opponent as he is drawn, in the simulation his proxy.
##
##  1. aim_point(): the spot the strike is thrown at (chin, jaw, short ribs, belly, thigh).
##  2. solve(): comes in along the strike's own approach line (straights from the shoulder,
##     hooks from the side, kicks across) and stops where the striking surface first touches
##     the skin: `target` is where the glove / elbow / ankle goes.
##  3. The body stands where the limb is as long at contact as in the strike's key pose
##     (`shift`, added to the hips): a jab from close in does not lunge into a bent elbow.
##
## Time: the glove arrives in the step in which the simulation registers the hit (sim_share),
## not at the start of the active phase; phase_u / time_at convert between seconds and phases.

const M_HEAD := 1
const M_TORSO := 2
const M_LEGS := 4
const M_ARMS := 8

## Per strike:
##  aim   - spot on the opponent (see aim_point), aim_b at body level
##  dir   - approach direction at contact; x + = towards the side opposite the striking limb;
##          ZERO = straight out from the shoulder / hip
##  r     - radius of the striking surface round the glove / elbow / shin point (m); under the
##          heel 1.5 to 2.5 cm less than drawn, as far as the belly's volume stands off the skin
##  up    - how far up the shin the contact lies (m from the ankle)
##  step  - share of a hip shift the lead / rear foot steps with
##  back  - how far (m) the hips may go behind the stance to make room for a long limb
const SPEC := {
	&"jab": { aim = &"mouth", aim_b = &"plexus", dir = Vector3.ZERO, r = 0.055, up = 0.0, step = Vector2(0.8, 0.35), back = 0.03 },
	&"cross": { aim = &"chin", aim_b = &"plexus", dir = Vector3.ZERO, r = 0.055, up = 0.0, step = Vector2(0.5, 0.6), back = 0.0 },
	&"lead_hook": { aim = &"jaw", aim_b = &"ribs", dir = Vector3(0.80, 0.0, 0.60), r = 0.055, up = 0.0, step = Vector2(0.8, 0.35), back = 0.02 },
	&"rear_hook": { aim = &"jaw", aim_b = &"ribs", dir = Vector3(0.76, -0.08, 0.645), r = 0.055, up = 0.0, step = Vector2(0.5, 0.6), back = 0.0 },
	&"uppercut": { aim = &"under_chin", aim_b = &"plexus", dir = Vector3(0.08, 0.93, 0.36), r = 0.055, up = 0.0, step = Vector2(0.6, 0.5), back = 0.02 },
	&"superman": { aim = &"chin", aim_b = &"plexus", dir = Vector3.ZERO, r = 0.055, up = 0.0, step = Vector2(1.0, 1.0), back = 0.16 },
	&"elbow": { aim = &"cheek", aim_b = &"ribs", dir = Vector3(0.72, -0.05, 0.69), r = 0.045, up = 0.0, step = Vector2(0.8, 0.5), back = 0.02 },
	&"leg_kick": { aim = &"thigh", aim_b = &"thigh", dir = Vector3(0.96, -0.10, 0.26), r = 0.05, up = 0.13, step = Vector2(0.7, 0.7), back = 0.10 },
	&"body_kick": { aim = &"side", aim_b = &"side", dir = Vector3(0.97, 0.10, 0.22), r = 0.05, up = 0.11, step = Vector2(0.7, 0.7), back = 0.10 },
	&"head_kick": { aim = &"jaw", aim_b = &"jaw", dir = Vector3(0.95, 0.20, 0.24), r = 0.05, up = 0.05, step = Vector2(0.7, 0.7), back = 0.10 },
	&"front_kick": { aim = &"belly", aim_b = &"belly", dir = Vector3.ZERO, r = 0.075, up = 0.0, step = Vector2(0.6, 0.6), back = 0.12 },
	&"spin_kick": { aim = &"belly", aim_b = &"belly", dir = Vector3.ZERO, r = 0.065, up = 0.0, step = Vector2(0.55, 0.55), back = 0.12 },
}

## Hips further forward than in the key pose, to reach a target at the end of the range (m):
## the simulation's hit spheres are that much bigger than a glove or a shin.
const FORWARD_EXTRA := 0.07
## Share of a sideways or vertical miss that the hips take over, and at most how much (m).
const SHIFT_SHARE := 0.35
const SHIFT_SIDE := 0.06
const SHIFT_DOWN := 0.07
const SHIFT_UP := 0.03
## Opponents further to the side than in front are not aimed at (blended out over this, m).
const FRONT_BLEND := 0.25
## Search range of the touch along the approach line (m), and how far past the aim point it
## may lie.
const TOUCH_RANGE := 0.5
const TOUCH_PAST := 0.1
## Push kicks land with the whole sole, its middle on the spot aimed at. Toes from the ankle with
## the sole upright (striker's model space, m) and their radius; the sole leans back with the trunk
## it lands on by at most SOLE_MAX (rad), as far as an ankle bends.
const TOE_IDS: Array[StringName] = [&"front_kick"]
const TOE := Vector3(-0.02, 0.21, 0.075)
const TOE_R := 0.01
const SOLE_MAX := 0.5
## Raised arms stop a strike at most this far short of the spot it is thrown at (m). A kick
## meets them with the whole shin: tested this far up from its contact point (m).
const GUARD_RANGE := 0.24
const SHIN_POINTS: Array[float] = [0.09, 0.18, 0.27]
## Guard weights between which raised gloves and forearms start to stop a strike.
const GUARD_FROM := 0.2
const GUARD_TO := 0.6
## Share of the active phase after which a strike that hits nothing is fully out, and the range
## in which the arrival follows the simulation's hit (the step in which the active phase ends
## still counts).
const SHARE_FREE := 0.5
const SHARE_MIN := 0.0
const SHARE_MAX := 1.35
## The limb sinks in for at least this long before it comes back (s).
const SINK := 0.03
## Simulation step (s): hits are registered at the end of a step.
const STEP := 1.0 / 60.0
## Visible thigh radius at the height kicks land (the hurt capsule is wider at the hip).
const THIGH_SKIN := 0.075

## Opponent (HurtProxy points, striker's model space), radius scale, guard and evade weights.
var body := PackedVector3Array()
var k := 1.0
var guard := 0.0
var evade := 0.0
## The striker's height scale.
var h := 1.0
## Where the opponent stands (on the mat, striker's model space).
var root_pos := Vector3(0.0, 0.0, 1.0)

# Results of solve().
## Where the glove / elbow point / ankle goes.
var target := Vector3.ZERO
## Hip shift relative to the key pose.
var shift := Vector3.ZERO
## Approach direction at contact (unit).
var dir := Vector3.FORWARD
## The spot aimed at, the volumes the strike lands on and the radius of the striking surface.
var aim := Vector3.ZERO
var mask := 0
var radius := 0.055
## Lean of the sole of a push kick (rad, + = toes back towards the striker).
var sole := 0.0


func _init() -> void:
	body.resize(HurtProxy.COUNT)


# -----------------------------------------------------------------------------
# Opponent
# -----------------------------------------------------------------------------

## Places the opponent: `src` = his body points in his own frame at height scale 1
## (HurtProxy.body, FighterRig.body_points), `op` / `oyaw` = his position and yaw in the
## striker's local frame (metres), `oh` / `own_h` = the two height scales.
func place(src: PackedVector3Array, op: Vector3, oyaw: float, oh: float, own_h: float) -> void:
	h = own_h
	k = oh / own_h
	var c := cos(oyaw) * k
	var s := sin(oyaw) * k
	var ox := op.x / own_h
	var oz := op.z / own_h
	root_pos = Vector3(ox, 0.0, oz)
	for i in HurtProxy.COUNT:
		var p := src[i]
		body[i] = Vector3(ox + p.x * c + p.z * s, p.y * k, oz - p.x * s + p.z * c)


## Volumes a strike is stopped by.
static func zone_mask(def: Dictionary, body_level: bool) -> int:
	if def.zone == &"legs":
		return M_LEGS
	if body_level or def.zone == &"body":
		return M_TORSO | M_ARMS
	return M_HEAD | M_ARMS


## The spot `what` on the opponent's body.
func aim_point(what: StringName) -> Vector3:
	var hd := (body[HurtProxy.P_HEAD_A] + body[HurtProxy.P_HEAD_B]) * 0.5
	var up := (hd - body[HurtProxy.P_NECK_A]).normalized() * k
	match what:
		&"mouth":
			return hd - up * 0.045
		&"chin":
			return hd - up * 0.06
		&"jaw":
			return hd - up * 0.055
		&"cheek":
			return hd - up * 0.02
		&"under_chin":
			var to_me := Vector3(-hd.x, 0.0, -hd.z).normalized() * k
			return hd - up * 0.075 + to_me * 0.05
		&"thigh":
			# The leg that is nearer to the striker (the lead leg).
			var l := HurtProxy.P_HIP_L if body[HurtProxy.P_KNEE_L].z < body[HurtProxy.P_KNEE_R].z else HurtProxy.P_HIP_R
			return body[l].lerp(body[l + 1], 0.7)
	var ab := body[HurtProxy.P_ABD_B]
	var ch := (body[HurtProxy.P_CHEST_L] + body[HurtProxy.P_CHEST_R]) * 0.5
	match what:
		&"plexus":
			return ab.lerp(ch, 0.2)
		&"ribs":
			return ab.lerp(ch, 0.15)
		&"side":
			return ab.lerp(ch, 0.25)
	return body[HurtProxy.P_ABD_A].lerp(ab, 0.75)  # belly


## Distance (m, model scale) from `p` to the skin of the volumes in `m`; < 0 = inside.
func skin(p: Vector3, m: int) -> float:
	var d := INF
	var b := body
	if m & M_HEAD:
		d = _cap(p, b[HurtProxy.P_HEAD_A], b[HurtProxy.P_HEAD_B], HitDetection.HEAD_R * k)
		d = minf(d, _cap(p, b[HurtProxy.P_NECK_A], b[HurtProxy.P_NECK_B], HitDetection.NECK_R * k))
	if m & M_TORSO:
		d = minf(d, _cap(p, b[HurtProxy.P_CHEST_L], b[HurtProxy.P_CHEST_R], HitDetection.CHEST_R * k))
		d = minf(d, _cap(p, b[HurtProxy.P_ABD_A], b[HurtProxy.P_ABD_B], HitDetection.ABDOMEN_R * k))
	if m & M_LEGS:
		for o: int in [0, 3]:
			d = minf(d, _cap(p, b[HurtProxy.P_HIP_L + o], b[HurtProxy.P_KNEE_L + o], THIGH_SKIN * k))
			d = minf(d, _cap(p, b[HurtProxy.P_KNEE_L + o], b[HurtProxy.P_ANKLE_L + o], HitDetection.SHIN_R * k))
	if m & M_ARMS:
		for o: int in [0, 3]:
			d = minf(d, _cap(p, b[HurtProxy.P_EL_L + o], b[HurtProxy.P_FIST_L + o], HitDetection.FOREARM_R * k))
			d = minf(d, p.distance_to(b[HurtProxy.P_FIST_L + o]) - HitDetection.GLOVE_R * k)
	return d


static func _cap(p: Vector3, a: Vector3, b: Vector3, r: float) -> float:
	var ab := b - a
	var t := clampf((p - a).dot(ab) / maxf(ab.length_squared(), 1e-9), 0.0, 1.0)
	return p.distance_to(a + ab * t) - r


# -----------------------------------------------------------------------------
# Contact
# -----------------------------------------------------------------------------

## Way along the ray (`ro`, unit `rd`) until a sphere of radius `r` touches the volumes in
## `m`; 0 when it starts in touch, INF when it passes them.
func enter(ro: Vector3, rd: Vector3, r: float, m: int) -> float:
	var d := INF
	var b := body
	if m & M_HEAD:
		d = _ray(ro, rd, b[HurtProxy.P_HEAD_A], b[HurtProxy.P_HEAD_B], HitDetection.HEAD_R * k + r)
		d = minf(d, _ray(ro, rd, b[HurtProxy.P_NECK_A], b[HurtProxy.P_NECK_B], HitDetection.NECK_R * k + r))
	if m & M_TORSO:
		d = minf(d, _ray(ro, rd, b[HurtProxy.P_CHEST_L], b[HurtProxy.P_CHEST_R], HitDetection.CHEST_R * k + r))
		d = minf(d, _ray(ro, rd, b[HurtProxy.P_ABD_A], b[HurtProxy.P_ABD_B], HitDetection.ABDOMEN_R * k + r))
	if m & M_LEGS:
		for o: int in [0, 3]:
			d = minf(d, _ray(ro, rd, b[HurtProxy.P_HIP_L + o], b[HurtProxy.P_KNEE_L + o], THIGH_SKIN * k + r))
			d = minf(d, _ray(ro, rd, b[HurtProxy.P_KNEE_L + o], b[HurtProxy.P_ANKLE_L + o], HitDetection.SHIN_R * k + r))
	if m & M_ARMS:
		for o: int in [0, 3]:
			d = minf(d, _ray(ro, rd, b[HurtProxy.P_EL_L + o], b[HurtProxy.P_FIST_L + o], HitDetection.FOREARM_R * k + r))
			d = minf(d, _ray_ball(ro, rd, b[HurtProxy.P_FIST_L + o], HitDetection.GLOVE_R * k + r))
	return d


## Way along a ray until it enters the capsule a - b of radius r (0 inside, INF past it).
static func _ray(ro: Vector3, rd: Vector3, a: Vector3, b: Vector3, r: float) -> float:
	if _cap(ro, a, b, r) <= 0.0:
		return 0.0
	var ba := b - a
	var oa := ro - a
	var baba := ba.length_squared()
	var bard := ba.dot(rd)
	var baoa := ba.dot(oa)
	var qa := baba - bard * bard
	if qa > 1e-9:
		var qb := baba * rd.dot(oa) - baoa * bard
		var qc := baba * oa.length_squared() - baoa * baoa - r * r * baba
		var q := qb * qb - qa * qc
		if q < 0.0:
			return INF
		var t := (-qb - sqrt(q)) / qa
		var y := baoa + t * bard
		if y > 0.0 and y < baba:
			return t if t >= 0.0 else INF
	return minf(_ray_ball(ro, rd, a, r), _ray_ball(ro, rd, b, r))


static func _ray_ball(ro: Vector3, rd: Vector3, c: Vector3, r: float) -> float:
	var oc := ro - c
	var qb := rd.dot(oc)
	var qc := oc.length_squared() - r * r
	if qc <= 0.0:
		return 0.0
	var q := qb * qb - qc
	if q < 0.0 or qb > 0.0:
		return INF
	return -qb - sqrt(q)


## How far back from `at` along the approach line `d` a sphere of radius `r` first touches
## the volumes in `m` (< 0 = past `at`, 0 = nothing in the way).
func touch_back(at: Vector3, d: Vector3, r: float, m: int, range_m := TOUCH_RANGE) -> float:
	var t := enter(at - d * range_m, d, r, m)
	return range_m - t if t <= range_m + TOUCH_PAST else 0.0


## Fits a strike to the placed opponent. Key pose of the strike: `root` = shoulder (punches)
## or hip joint (kicks), `tip` = glove / elbow point / ankle, `lunge` = its hip position
## relative to the stance.
func solve(def: Dictionary, body_level: bool, root: Vector3, tip: Vector3, lunge: Vector3) -> void:
	var spec: Dictionary = SPEC[def.id]
	target = tip
	shift = Vector3.ZERO
	mask = zone_mask(def, body_level)
	radius = float(spec.r) / h
	aim = aim_point(spec.aim_b if body_level else spec.aim)
	sole = 0.0
	if TOE_IDS.has(def.id):
		aim.y -= TOE.y * 0.5 / h
	var front := clampf((aim.z - absf(aim.x)) / FRONT_BLEND, 0.0, 1.0)
	if front <= 0.0:
		return
	var want := root.distance_to(tip)
	var v := aim - root
	var sgn := -1.0 if (def.limb == &"hand_l" or def.limb == &"foot_l") else 1.0
	var sd: Vector3 = spec.dir
	if sd == Vector3.ZERO:
		# From the shoulder (hip) as it will stand at contact, a limb's length away.
		var side := Vector2(v.x, v.y).limit_length(want * 0.8)
		dir = Vector3(side.x, side.y, sqrt(maxf(want * want - side.length_squared(), 1e-4))).normalized()
	else:
		dir = Vector3(sd.x * sgn, sd.y, sd.z).normalized()
	var back := touch_back(aim, dir, radius, mask & ~M_ARMS)
	if TOE_IDS.has(def.id):
		var toes := touch_back(aim + TOE / h, dir, TOE_R / h, mask & ~M_ARMS)
		if toes != 0.0:
			# Upright the toes would touch this much before the heel: the sole leans back by it.
			sole = clampf(atan2(toes - back, TOE.y / h), -SOLE_MAX, SOLE_MAX)
			toes = touch_back(aim + TOE.rotated(Vector3.RIGHT, -sole) / h, dir, TOE_R / h, mask & ~M_ARMS)
			if toes != 0.0:
				back = maxf(back, toes)
	var gw := smoothstep(GUARD_FROM, GUARD_TO, guard) if mask & M_ARMS else 0.0
	var up := float(spec.up) / h
	if gw > 0.0:
		var stop := maxf(back, touch_back(aim, dir, radius, M_ARMS, GUARD_RANGE))
		if up > 0.0:
			var leg := root - aim
			var l := leg.length()
			for o in SHIN_POINTS:
				# The leg turns about the hip: further up it travels less.
				var q := o / h
				stop = maxf(stop, minf(touch_back(aim + leg * (q / l), dir, radius, M_ARMS, GUARD_RANGE) * l / (l - q), GUARD_RANGE))
		back = lerpf(back, stop, gw)
	# A slipped strike goes on past the place where the head was.
	if evade > 0.0:
		back = lerpf(back, -0.12, evade)
	var p := aim - dir * back
	if up > 0.0:
		p += (p - root).normalized() * up
	shift = body_shift(root, tip, p, lunge, float(spec.back) / h) * front
	# Out of range: the strike goes towards the target as far as the limb reaches.
	var r0 := root + shift
	target = (tip + shift).lerp(r0 + (p - r0).limit_length(want * 1.015), front)


## Hip shift for which the limb is as long as in the key pose (`root` -> `tip`) and the
## shoulder / hip joint stands behind the target: forward by at most FORWARD_EXTRA, back until
## the lunge of the key pose is undone (plus `back`), a little to the side, down or up.
static func body_shift(root: Vector3, tip: Vector3, tgt: Vector3, lunge: Vector3, back: float) -> Vector3:
	var arm := tip - root
	var v := tgt - root
	var sx := clampf((v.x - arm.x) * SHIFT_SHARE, -SHIFT_SIDE, SHIFT_SIDE)
	var sy := clampf((v.y - arm.y) * SHIFT_SHARE, -SHIFT_DOWN, SHIFT_UP)
	var l2 := arm.length_squared()
	var across := (v.x - sx) * (v.x - sx) + (v.y - sy) * (v.y - sy)
	var sz := v.z - sqrt(maxf(l2 - across, 0.1 * l2))
	return Vector3(sx, sy, clampf(sz, -(maxf(lunge.z, 0.0) + back), FORWARD_EXTRA))


## Displacement that takes a sphere at `p` out of the volumes in `m` (curved paths on their
## way to the target).
func push_out(p: Vector3, r: float, m: int) -> Vector3:
	var d := skin(p, m) - r
	if d >= 0.0:
		return Vector3.ZERO
	const E := 0.004
	var g := Vector3(skin(p + Vector3(E, 0, 0), m) - skin(p - Vector3(E, 0, 0), m),
			skin(p + Vector3(0, E, 0), m) - skin(p - Vector3(0, E, 0), m),
			skin(p + Vector3(0, 0, E), m) - skin(p - Vector3(0, 0, E), m))
	if g.length_squared() < 1e-10:
		g = -dir
	return g.normalized() * -d


# -----------------------------------------------------------------------------
# Time
# -----------------------------------------------------------------------------

## Share of the active phase after which the simulation registers the hit on the placed
## opponent (StrikeSystem.strike_sphere_position, HitDetection.aim_offset); SHARE_FREE when it
## does not reach him.
func sim_share(def: Dictionary, body_level: bool, time_scale: float) -> float:
	var m := zone_mask(def, body_level)
	if guard < 0.5:
		m &= ~M_ARMS
	var c := Vector3.ZERO
	var off := Vector3.ZERO
	if m & (M_HEAD | M_TORSO):
		var ref_y: float
		if m & M_HEAD:
			c = (body[HurtProxy.P_HEAD_A] + body[HurtProxy.P_HEAD_B]) * 0.5
			ref_y = HitDetection.HEAD_Y * k
		else:
			c = (body[HurtProxy.P_CHEST_L] + body[HurtProxy.P_CHEST_R] + body[HurtProxy.P_ABD_A] + body[HurtProxy.P_ABD_B]) * 0.25
			ref_y = (HitDetection.TORSO_Y0 + HitDetection.TORSO_Y1) * 0.5 * k
		# Across the line between the two fighters, and up to the target's real height.
		var fw := root_pos.normalized()
		var side := Vector3(-fw.z, 0.0, fw.x)
		off = side * clampf((c - root_pos).dot(side), -HitDetection.AIM_SIDE_MAX * k, HitDetection.AIM_SIDE_MAX * k)
		off.y = clampf(c.y - ref_y, -HitDetection.AIM_MAX * k, HitDetection.AIM_MAX * k)
	if body_level:
		off.y += float(def.body_drop)
	var from: Vector3 = def.from
	var to: Vector3 = def.to
	if def.kind == &"kick" and def.zone == &"head" and root_pos.z * h < to.z:
		to = Vector3(0.0, to.y, root_pos.length() * h)
	var a := Vector3(from.x / h, from.y, from.z / h) + off
	var way := Vector3(to.x / h, to.y, to.z / h) + off - a
	var l := way.length()
	var p := enter(a, way / l, float(def.hit_radius) / h, m) / l
	if p > 1.0:
		return SHARE_FREE
	# Registered at the end of the step it falls into.
	var t0 := float(def.startup) * time_scale
	var t1 := float(def.active) * time_scale
	return clampf((ceilf((t0 + t1 * p) / STEP - 0.01) * STEP - t0) / t1, SHARE_MIN, SHARE_MAX)


## Seconds after the start of a strike at which it is fully out.
static func contact_time(def: Dictionary, time_scale: float, share := SHARE_FREE) -> float:
	return (float(def.startup) + float(def.active) * share) * time_scale


## Phase of a strike `t` seconds after its start: 0..1 on the way out, 1..2 from the contact to
## the end of the active phase, 2..3 recovery.
static func phase_u(def: Dictionary, time_scale: float, t: float, share := SHARE_FREE) -> float:
	var ts := maxf(time_scale, 1e-6)
	var tc := contact_time(def, ts, share)
	var te := _back_time(def, ts, tc)
	if t < tc:
		return maxf(t, 0.0) / tc
	if t < te:
		return 1.0 + (t - tc) / (te - tc)
	return minf(2.0 + (t - te) / (StrikeData.strike_duration(def, ts) - te), 3.0)


## Start of the way back: the end of the active phase, later when the strike arrived late.
static func _back_time(def: Dictionary, time_scale: float, tc: float) -> float:
	return maxf((float(def.startup) + float(def.active)) * time_scale, tc + SINK * time_scale)


## Inverse of phase_u.
static func time_at(def: Dictionary, time_scale: float, u: float, share := SHARE_FREE) -> float:
	var tc := contact_time(def, time_scale, share)
	var te := _back_time(def, time_scale, tc)
	if u < 1.0:
		return u * tc
	if u < 2.0:
		return tc + (u - 1.0) * (te - tc)
	return te + (u - 2.0) * (StrikeData.strike_duration(def, time_scale) - te)
