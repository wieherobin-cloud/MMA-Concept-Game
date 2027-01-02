class_name HitDetection
extends RefCounted
## Hit detection geometry. Pure math, no per-call allocations.
##
## Fighter-local frame: +X = fighter's LEFT, +Y = up, +Z = forward. With
## forward = (sin yaw, cos yaw) and right = (-cos yaw, sin yaw) (FighterMovement),
## left = (cos yaw, -sin yaw), so a local point (lx, ly, lz) maps to world
##   x = px + lx*cos(yaw) + lz*sin(yaw)
##   z = pz - lx*sin(yaw) + lz*cos(yaw)
##   y = ly * height_scale
## Strike paths (StrikeData) scale only their heights with the fighter's height.
##
## Hurt volumes (HurtVolumes, placed by the HurtProxy from simulation state): capsules
## shaped like the rendered body, radii measured on the character mesh (height scale 1, the
## radii scale with the height because the model is scaled uniformly):
##   head capsule r HEAD_R (skull), neck capsule r NECK_R            -> head zone
##   chest capsule (across the ribcage) r CHEST_R, abdomen capsule r ABDOMEN_R -> body zone
##   per leg: thigh capsule r THIGH_R, shin capsule r SHIN_R        -> that leg
##   arms (upper arm, forearm, glove) are not hurt volumes: blocking stays the guard-weight
##   rule of DefenseSystem; arm_contact() gives the glove / forearm point of a blocked strike.
## The old fixed volumes (constants below, still used by FighterAnimator's visual contact and
## HurtVolumes.update_legacy) were:
##   head  sphere  centre (0, 1.68, +0.02), r 0.12
##   torso capsule (0, 1.0 -> 1.45, 0), r 0.17
##   lead (left) leg  capsule (+0.11, 0.05 -> 0.85, +0.12), r 0.085
##   rear (right) leg capsule (-0.11, 0.05 -> 0.85, -0.12), r 0.085
##
## Strikes are tested as a swept sphere (capsule along the segment the hit sphere moved
## during the step), so the 3-5 step active windows cannot tunnel.
## Target rules: head strikes test the head (head + neck), then the torso (chest + abdomen)
## as a fallback (&"body" zone, reduced damage, see CombatSystem); body strikes test the torso
## only; leg kicks test both legs (thigh + shin) and take the deeper contact.
##
## Usage: geometry helpers are static; test_strike() is an instance method that writes the
## world impact point into `impact` (each instance owns its scratch objects).

const HEAD_Y := 1.68
const HEAD_Z := 0.02
const HEAD_RADIUS := 0.12
const TORSO_Y0 := 1.0
const TORSO_Y1 := 1.45
const TORSO_RADIUS := 0.17
const LEG_X := 0.11
const LEG_Z := 0.12
const LEG_Y0 := 0.05
const LEG_Y1 := 0.85
const LEG_RADIUS := 0.085

## Body-shaped volume radii (m at height scale 1), from the Superhero_Male mesh: distance
## of the skin vertices of each part from the volume axis, ~75th percentile (so the capsule
## surface sits on the skin, not on the outermost bulge).
const HEAD_R := 0.11
const NECK_R := 0.065
const CHEST_R := 0.155
const ABDOMEN_R := 0.14
const THIGH_R := 0.085
const SHIN_R := 0.06
const UPPER_ARM_R := 0.065
const FOREARM_R := 0.05
const GLOVE_R := 0.065
## Largest vertical aim shift of a head / body strike path towards its target (m, x height).
const AIM_MAX := 0.2
## Largest sideways aim shift (m, x height).
const AIM_SIDE_MAX := 0.15
## Punching arm of hooks / uppercuts (arm_root, _inner_arm): shoulder in the attacker frame
## (x towards the punching side), forearm radius (m, x height).
const SHOULDER_X := 0.17
const SHOULDER_Y := 1.42
const SHOULDER_Z := 0.08
const ARM_R := 0.05

## Hurt part ids returned by test_strike().
const PART_NONE := 0
const PART_HEAD := 1
const PART_TORSO := 2
const PART_LEG_L := 3
const PART_LEG_R := 4

## World impact point of the last successful test_strike().
var impact: Vector3 = Vector3.ZERO
var _scratch := ClosestPair.new()


## Transform a fighter-local point to world space.
static func local_to_world(px: float, pz: float, yaw: float, lx: float, ly: float, lz: float,
		height_scale: float) -> Vector3:
	var c := cos(yaw)
	var s := sin(yaw)
	return Vector3(px + lx * c + lz * s, ly * height_scale, pz - lx * s + lz * c)


## Closest point on segment p0-p1 to q (written to out.a; out.b = q). Returns squared distance.
static func closest_segment_point(out: ClosestPair, p0: Vector3, p1: Vector3, q: Vector3) -> float:
	var dx := p1.x - p0.x
	var dy := p1.y - p0.y
	var dz := p1.z - p0.z
	var len2 := dx * dx + dy * dy + dz * dz
	var t := 0.0
	if len2 > 1e-12:
		t = clampf(((q.x - p0.x) * dx + (q.y - p0.y) * dy + (q.z - p0.z) * dz) / len2, 0.0, 1.0)
	var ax := p0.x + dx * t
	var ay := p0.y + dy * t
	var az := p0.z + dz * t
	out.a = Vector3(ax, ay, az)
	out.b = q
	var ex := ax - q.x
	var ey := ay - q.y
	var ez := az - q.z
	return ex * ex + ey * ey + ez * ez


## Closest points between segments p0-p1 and q0-q1 (Ericson, RTCD 5.1.9).
## Returns squared distance.
static func closest_segment_segment(out: ClosestPair, p0: Vector3, p1: Vector3, q0: Vector3,
		q1: Vector3) -> float:
	var d1x := p1.x - p0.x
	var d1y := p1.y - p0.y
	var d1z := p1.z - p0.z
	var d2x := q1.x - q0.x
	var d2y := q1.y - q0.y
	var d2z := q1.z - q0.z
	var rx := p0.x - q0.x
	var ry := p0.y - q0.y
	var rz := p0.z - q0.z
	var a := d1x * d1x + d1y * d1y + d1z * d1z
	var e := d2x * d2x + d2y * d2y + d2z * d2z
	var f := d2x * rx + d2y * ry + d2z * rz
	const EPS := 1e-12
	var s: float
	var t: float
	if a <= EPS and e <= EPS:
		s = 0.0
		t = 0.0
	elif a <= EPS:
		s = 0.0
		t = clampf(f / e, 0.0, 1.0)
	else:
		var c := d1x * rx + d1y * ry + d1z * rz
		if e <= EPS:
			t = 0.0
			s = clampf(-c / a, 0.0, 1.0)
		else:
			var b := d1x * d2x + d1y * d2y + d1z * d2z
			var denom := a * e - b * b
			s = clampf((b * f - c * e) / denom, 0.0, 1.0) if denom > EPS else 0.0
			t = (b * s + f) / e
			if t < 0.0:
				t = 0.0
				s = clampf(-c / a, 0.0, 1.0)
			elif t > 1.0:
				t = 1.0
				s = clampf((b - c) / a, 0.0, 1.0)
	var ax := p0.x + d1x * s
	var ay := p0.y + d1y * s
	var az := p0.z + d1z * s
	var bx := q0.x + d2x * t
	var by := q0.y + d2y * t
	var bz := q0.z + d2z * t
	out.a = Vector3(ax, ay, az)
	out.b = Vector3(bx, by, bz)
	var ex := ax - bx
	var ey := ay - by
	var ez := az - bz
	return ex * ex + ey * ey + ez * ez


## Test a swept strike sphere (p0 -> p1, radius r) against a fighter's hurt volumes for a
## target (&"head", &"body" or &"legs"). On a hit writes the world impact point into
## `impact` and returns the hurt part (PART_*); PART_NONE on a miss.
## `guard_arms`: the defender's block applies to this strike (DefenseSystem.is_blocked for the
## target zone): the raised gloves / forearms cover the head and body then, and a strike that
## meets them counts as reaching the target zone (the block rules then make it a block).
## Head and body strikes track the real height of their target (AIM_MAX): the StrikeData paths
## are laid out for the legacy head / torso heights, and like the animation (which aims the
## glove at the target) a punch at a crouched head goes lower; with `aim_from` (attacker root)
## also sideways towards a head / torso that leans off the line (AIM_SIDE_MAX). Reach is not
## adjusted: a body that leans in is really closer. `arm_from` (arm_root: hooks, uppercut) also
## tests the punching arm, shoulder -> glove (_inner_arm), for a target inside the arc.
func test_strike(vol: HurtVolumes, target: StringName, p0: Vector3, p1: Vector3, r: float,
		guard_arms := false, aim_from := Vector3.INF, arm_from := Vector3.INF) -> int:
	var q := vol.p
	var k := vol.scale
	var old := vol.legacy_shape
	if target == &"legs":
		var rt := (LEG_RADIUS if old else THIGH_R * k)
		var rs := (LEG_RADIUS if old else SHIN_R * k)
		var dl := _deepest2(p0, p1, r, q[HurtProxy.P_HIP_L], q[HurtProxy.P_KNEE_L], rt,
				q[HurtProxy.P_KNEE_L], q[HurtProxy.P_ANKLE_L], rs)
		var dr := _deepest2(p0, p1, r, q[HurtProxy.P_HIP_R], q[HurtProxy.P_KNEE_R], rt,
				q[HurtProxy.P_KNEE_R], q[HurtProxy.P_ANKLE_R], rs)
		if dl < 0.0 and dr < 0.0:
			return PART_NONE
		if dl >= dr:
			_deepest2(p0, p1, r, q[HurtProxy.P_HIP_L], q[HurtProxy.P_KNEE_L], rt,
					q[HurtProxy.P_KNEE_L], q[HurtProxy.P_ANKLE_L], rs)
			_write_impact(_last_r)
			return PART_LEG_L
		# _scratch / _last_r still hold the right-leg result.
		_write_impact(_last_r)
		return PART_LEG_R
	if not old:
		var aim := aim_offset(vol, target, aim_from)
		p0 += aim
		p1 += aim
	if target == &"head":
		if _deepest2(p0, p1, r, q[HurtProxy.P_HEAD_A], q[HurtProxy.P_HEAD_B], HEAD_RADIUS if old else HEAD_R * k,
				q[HurtProxy.P_NECK_A], q[HurtProxy.P_NECK_B], HEAD_RADIUS if old else NECK_R * k) >= 0.0:
			_write_impact(_last_r)
			return PART_HEAD
		if guard_arms and not old and _arms(vol, p0, p1, r) >= 0.0:
			return PART_HEAD
		if not old and arm_from.is_finite() and _inner_arm(vol, arm_from, p0, p1, guard_arms, true):
			return PART_HEAD
	if _deepest2(p0, p1, r, q[HurtProxy.P_CHEST_L], q[HurtProxy.P_CHEST_R], TORSO_RADIUS if old else CHEST_R * k,
			q[HurtProxy.P_ABD_A], q[HurtProxy.P_ABD_B], TORSO_RADIUS if old else ABDOMEN_R * k) >= 0.0:
		_write_impact(_last_r)
		return PART_TORSO
	if target == &"body" and guard_arms and not old and _arms(vol, p0, p1, r) >= 0.0:
		return PART_TORSO
	if target == &"body" and not old and arm_from.is_finite() and _inner_arm(vol, arm_from, p0, p1, guard_arms, false):
		return PART_TORSO
	return PART_NONE


## Deepest contact of a strike path with the gloves / forearms (writes `impact`); < 0 = clear.
func _arms(vol: HurtVolumes, p0: Vector3, p1: Vector3, r: float) -> float:
	var q := vol.p
	var k := vol.scale
	var best := -INF
	var out := Vector3.ZERO
	for s in 2:
		var el := q[HurtProxy.P_EL_L + s * 3]
		var fi := q[HurtProxy.P_FIST_L + s * 3]
		var d := _sweep_vs_sphere(p0, p1, r, fi, GLOVE_R * k)
		if d > best:
			best = d
			_write_impact(GLOVE_R * k)
			out = impact
		d = _sweep_vs_capsule(p0, p1, r, el, fi, FOREARM_R * k)
		if d > best:
			best = d
			_write_impact(FOREARM_R * k)
			out = impact
	impact = out
	return best


## Point on the defender's raised guard (glove spheres, forearm capsules) closest to a strike
## path (p0 -> p1): where a blocked strike lands, for effects. Returns the impact on the
## arm's surface; the hit rules do not depend on it.
func arm_contact(vol: HurtVolumes, p0: Vector3, p1: Vector3, r: float) -> Vector3:
	_arms(vol, p0, p1, r)
	return impact


var _last_r := 0.0


## Deeper of two capsules (penetration depth, < 0 = miss); leaves the deeper one's closest
## points in _scratch and its radius in _last_r.
func _deepest2(p0: Vector3, p1: Vector3, r: float, a0: Vector3, a1: Vector3, ra: float, b0: Vector3,
		b1: Vector3, rb: float) -> float:
	var da := _sweep_vs_capsule(p0, p1, r, a0, a1, ra)
	var pa := _scratch.a
	var pb := _scratch.b
	var db := _sweep_vs_capsule(p0, p1, r, b0, b1, rb)
	if da >= db:
		_scratch.a = pa
		_scratch.b = pb
		_last_r = ra
		return da
	_last_r = rb
	return db


## Impact point on the hurt volume surface: from the hurt-volume closest point (b) towards
## the strike's closest point (a) by `radius`.
func _write_impact(radius: float) -> void:
	var pa := _scratch.a
	var pb := _scratch.b
	var dx := pa.x - pb.x
	var dy := pa.y - pb.y
	var dz := pa.z - pb.z
	var length := sqrt(dx * dx + dy * dy + dz * dz)
	var k := minf(radius, length) / length if length > 1e-6 else 0.0
	impact = Vector3(pb.x + dx * k, pb.y + dy * k, pb.z + dz * k)


## Swept strike sphere against a sphere. Returns penetration depth (< 0 = miss).
func _sweep_vs_sphere(p0: Vector3, p1: Vector3, r: float, c: Vector3, big_r: float) -> float:
	return r + big_r - sqrt(closest_segment_point(_scratch, p0, p1, c))


## Swept strike sphere against a capsule (a -> b, radius big_r). Returns penetration depth (< 0 = miss).
func _sweep_vs_capsule(p0: Vector3, p1: Vector3, r: float, a: Vector3, b: Vector3, big_r: float) -> float:
	return r + big_r - sqrt(closest_segment_segment(_scratch, p0, p1, a, b))


## Aim shift of a head / body strike path at this target (see test_strike): vertical towards
## the target's real height, sideways (with `aim_from`, the attacker root) towards its offset
## across the attacker -> defender line. ZERO for legacy volumes and leg strikes.
static func aim_offset(vol: HurtVolumes, target: StringName, aim_from := Vector3.INF) -> Vector3:
	if vol.legacy_shape or target == &"legs":
		return Vector3.ZERO
	var q := vol.p
	var k := vol.scale
	var c: Vector3
	var ref_y: float
	if target == &"head":
		c = (q[HurtProxy.P_HEAD_A] + q[HurtProxy.P_HEAD_B]) * 0.5 - vol.evade_head
		ref_y = HEAD_Y * k
	else:
		c = (q[HurtProxy.P_CHEST_L] + q[HurtProxy.P_CHEST_R] + q[HurtProxy.P_ABD_A] + q[HurtProxy.P_ABD_B]) * 0.25 - vol.evade_trunk
		ref_y = (TORSO_Y0 + TORSO_Y1) * 0.5 * k
	var aim := Vector3(0.0, clampf(c.y - ref_y, -AIM_MAX * k, AIM_MAX * k), 0.0)
	if aim_from.is_finite():
		var fw := Vector3(vol.origin.x - aim_from.x, 0.0, vol.origin.z - aim_from.z)
		if fw.length_squared() > 1e-6:
			fw = fw.normalized()
			var side := Vector3(-fw.z, 0.0, fw.x)
			aim += side * clampf((c - vol.origin).dot(side), -AIM_SIDE_MAX * k, AIM_SIDE_MAX * k)
	return aim


## How squarely a head strike lands, 0..1: 1 when its whole path (`p0` -> `p1`, before the aim
## shift, radius r) goes through the middle of the head, 0 when it only brushes it (end of the
## reach, or the forearm of a hook got there instead of the glove).
func head_flush(vol: HurtVolumes, p0: Vector3, p1: Vector3, r: float, aim_from := Vector3.INF) -> float:
	var aim := aim_offset(vol, &"head", aim_from)
	var miss := sqrt(closest_segment_point(_scratch, p0 + aim, p1 + aim, vol.head))
	return clampf(1.0 - miss / (r + (HEAD_RADIUS if vol.legacy_shape else HEAD_R * vol.scale)), 0.0, 1.0)


## Surface distance (< 0 = inside) from a strike sphere at `p` (radius r, BEFORE the aim shift)
## to the volumes test_strike checks for `target` (head strikes: head, neck, chest, abdomen;
## body: chest, abdomen; legs: thighs, shins). For near-miss effects (WhiffTracker).
static func surface_gap(vol: HurtVolumes, target: StringName, p: Vector3, r: float,
		aim_from := Vector3.INF) -> float:
	var q := vol.p
	var k := vol.scale
	var old := vol.legacy_shape
	p += aim_offset(vol, target, aim_from)
	var d := INF
	if target == &"legs":
		for s in 2:
			var o := s * 3
			d = minf(d, _sd(p, q[HurtProxy.P_HIP_L + o], q[HurtProxy.P_KNEE_L + o]) - (LEG_RADIUS if old else THIGH_R * k))
			d = minf(d, _sd(p, q[HurtProxy.P_KNEE_L + o], q[HurtProxy.P_ANKLE_L + o]) - (LEG_RADIUS if old else SHIN_R * k))
		return d - r
	d = minf(_sd(p, q[HurtProxy.P_CHEST_L], q[HurtProxy.P_CHEST_R]) - (TORSO_RADIUS if old else CHEST_R * k),
			_sd(p, q[HurtProxy.P_ABD_A], q[HurtProxy.P_ABD_B]) - (TORSO_RADIUS if old else ABDOMEN_R * k))
	if target == &"head":
		d = minf(d, _sd(p, q[HurtProxy.P_HEAD_A], q[HurtProxy.P_HEAD_B]) - (HEAD_RADIUS if old else HEAD_R * k))
		d = minf(d, _sd(p, q[HurtProxy.P_NECK_A], q[HurtProxy.P_NECK_B]) - (HEAD_RADIUS if old else NECK_R * k))
	return d - r


static func _sd(p: Vector3, a: Vector3, b: Vector3) -> float:
	var ab := b - a
	var t := clampf((p - a).dot(ab) / maxf(ab.length_squared(), 1e-9), 0.0, 1.0)
	return p.distance_to(a + ab * t)


## Shoulder of the punching arm of a curved punch (hooks, uppercut), world; INF for straight
## punches and kicks. With it test_strike also tests the arm (shoulder -> glove), so a head
## that sits inside a hook's arc at very close range is caught by the forearm / inner elbow
## the way the real arm wraps round it, instead of the glove path passing outside it.
static func arm_root(def: Dictionary, m: FighterMovement, height_scale: float) -> Vector3:
	if def.kind != &"punch" or (def.path != &"hook" and def.path != &"uppercut"):
		return Vector3.INF
	var lx := SHOULDER_X if def.limb == &"hand_l" else -SHOULDER_X
	return local_to_world(m.x, m.z, m.yaw, lx, SHOULDER_Y, SHOULDER_Z, height_scale)


## Arm (shoulder `s` -> glove at p0 / mid / p1, radius ARM_R) against the target zone. With
## `guard_arms` the defender's gloves / forearms are tested first (the block rules decide).
## Writes `impact`. True on contact.
func _inner_arm(vol: HurtVolumes, s: Vector3, p0: Vector3, p1: Vector3, guard_arms: bool, head: bool) -> bool:
	var q := vol.p
	var k := vol.scale
	var ar := ARM_R * k
	for i in 3:
		var g := p0.lerp(p1, i * 0.5)
		if guard_arms and _arms(vol, s, g, ar) >= 0.0:
			return true
		var d: float
		if head:
			d = _deepest2(s, g, ar, q[HurtProxy.P_HEAD_A], q[HurtProxy.P_HEAD_B], HEAD_R * k,
					q[HurtProxy.P_NECK_A], q[HurtProxy.P_NECK_B], NECK_R * k)
		else:
			d = _deepest2(s, g, ar, q[HurtProxy.P_CHEST_L], q[HurtProxy.P_CHEST_R], CHEST_R * k,
					q[HurtProxy.P_ABD_A], q[HurtProxy.P_ABD_B], ABDOMEN_R * k)
		if d >= 0.0:
			_write_impact(_last_r)
			return true
	return false
