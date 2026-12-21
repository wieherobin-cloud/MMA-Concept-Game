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
## Only heights scale with the fighter's height; horizontal offsets and radii do not.
##
## Hurt volumes (height scale 1):
##   head  sphere  centre (0, 1.68, +0.02), r 0.12
##   torso capsule (0, 1.0 -> 1.45, 0), r 0.17
##   lead (left) leg  capsule (+0.11, 0.05 -> 0.85, +0.12), r 0.085
##   rear (right) leg capsule (-0.11, 0.05 -> 0.85, -0.12), r 0.085
##
## Strikes are tested as a swept sphere (capsule along the segment the hit sphere moved
## during the step), so the 3-5 step active windows cannot tunnel.
## Target rules: head strikes test the head, then the torso as a fallback (&"body" zone,
## reduced damage, see CombatSystem); body strikes test the torso only; leg kicks test
## both legs and take the deeper contact.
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
func test_strike(vol: HurtVolumes, target: StringName, p0: Vector3, p1: Vector3, r: float) -> int:
	if target == &"legs":
		var dl := _sweep_vs_capsule(p0, p1, r, vol.leg_l_a, vol.leg_l_b, LEG_RADIUS)
		var dr := _sweep_vs_capsule(p0, p1, r, vol.leg_r_a, vol.leg_r_b, LEG_RADIUS)
		if dl < 0.0 and dr < 0.0:
			return PART_NONE
		if dl >= dr:
			_sweep_vs_capsule(p0, p1, r, vol.leg_l_a, vol.leg_l_b, LEG_RADIUS)
			_write_impact(LEG_RADIUS)
			return PART_LEG_L
		# _scratch still holds the right-leg result.
		_write_impact(LEG_RADIUS)
		return PART_LEG_R
	if target == &"head":
		if _sweep_vs_sphere(p0, p1, r, vol.head, HEAD_RADIUS) >= 0.0:
			_write_impact(HEAD_RADIUS)
			return PART_HEAD
	if _sweep_vs_capsule(p0, p1, r, vol.torso_a, vol.torso_b, TORSO_RADIUS) >= 0.0:
		_write_impact(TORSO_RADIUS)
		return PART_TORSO
	return PART_NONE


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
