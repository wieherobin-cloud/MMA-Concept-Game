class_name FighterMovement
extends RefCounted
## Fixed-step fighter locomotion on the XZ plane (metres, seconds). Port of
## src/fighter/FighterMovement.ts.
##
## - Velocity approaches a target velocity with limited acceleration/deceleration
##   (no instant position changes, no animation-locked movement).
## - Fighters automatically turn to face their opponent at a capped turn rate.
## - Previous-step state is kept for interpolated rendering.
##
## Pure math, no per-step allocations.

const FORWARD_SPEED := 2.2
const BACKWARD_SPEED := 1.8
const LATERAL_SPEED := 2.0
const FAST_SPEED := 3.2
const ACCELERATION := 11.0
const DECELERATION := 10.0
## 360 deg/s.
const MAX_TURN_RATE := TAU
const BODY_RADIUS := 0.34

static var _default_mods := MoveModifiers.new()

var x: float = 0.0
var z: float = 0.0
var vx: float = 0.0
var vz: float = 0.0
## Facing angle: 0 = +Z. Forward vector = (sin yaw, cos yaw).
var yaw: float = 0.0
var prev_x: float = 0.0
var prev_z: float = 0.0
var prev_yaw: float = 0.0
## Attribute-derived base speed multiplier.
var attribute_speed_mul: float = 1.0


## Wrap an angle to [-PI, PI).
static func wrap_angle(a: float) -> float:
	return fposmod(a + PI, TAU) - PI


func reset(nx: float, nz: float, nyaw: float) -> void:
	x = nx
	prev_x = nx
	z = nz
	prev_z = nz
	yaw = nyaw
	prev_yaw = nyaw
	vx = 0.0
	vz = 0.0


## Forward component of velocity in the fighter's own frame.
func local_forward_speed() -> float:
	return vx * sin(yaw) + vz * cos(yaw)


## Rightward component of velocity in the fighter's own frame (right = (-cos yaw, sin yaw)).
func local_right_speed() -> float:
	return -vx * cos(yaw) + vz * sin(yaw)


func speed() -> float:
	return sqrt(vx * vx + vz * vz)


func step(dt: float, intent: MoveIntent, target_x: float, target_z: float, mods: MoveModifiers = null) -> void:
	if mods == null:
		mods = _default_mods
	prev_x = x
	prev_z = z
	prev_yaw = yaw

	# 1. Face the opponent with a capped turn rate.
	if mods.can_rotate:
		var dx := target_x - x
		var dz := target_z - z
		if dx * dx + dz * dz > 1e-6:
			var desired := atan2(dx, dz)
			var diff := wrap_angle(desired - yaw)
			var max_turn := MAX_TURN_RATE * dt
			yaw = wrap_angle(yaw + clampf(diff, -max_turn, max_turn))

	# 2. Convert intent into a local-frame target velocity with direction-dependent speeds.
	var sin_y := sin(yaw)
	var cos_y := cos(yaw)
	var ix := intent.x
	var iz := intent.z
	var mag := sqrt(ix * ix + iz * iz)
	if mag > 1.0:
		ix /= mag
		iz /= mag
	var f := ix * sin_y + iz * cos_y  # forward component
	var r := -ix * cos_y + iz * sin_y  # right component

	var fwd_speed: float
	var back_speed: float
	var lat_speed: float
	if intent.fast:
		fwd_speed = lerpf(FORWARD_SPEED, FAST_SPEED, mods.sprint)
		back_speed = fwd_speed * (BACKWARD_SPEED / FORWARD_SPEED)
		lat_speed = fwd_speed * (LATERAL_SPEED / FORWARD_SPEED)
	else:
		fwd_speed = FORWARD_SPEED
		back_speed = BACKWARD_SPEED
		lat_speed = LATERAL_SPEED
	var speed_mul := attribute_speed_mul * mods.speed_mul
	var tf := f * (fwd_speed if f >= 0.0 else back_speed) * speed_mul
	var tr := r * lat_speed * speed_mul
	var tvx := sin_y * tf - cos_y * tr
	var tvz := cos_y * tf + sin_y * tr

	# 3. Accelerate towards the target velocity (accelerate when speeding up along the
	#    current direction, decelerate otherwise).
	var dvx := tvx - vx
	var dvz := tvz - vz
	var dv_len := sqrt(dvx * dvx + dvz * dvz)
	if dv_len > 1e-9:
		var target_speed := sqrt(tvx * tvx + tvz * tvz)
		var cur_speed := sqrt(vx * vx + vz * vz)
		var speeding_up := target_speed >= cur_speed and tvx * vx + tvz * vz >= 0.0
		var rate := ACCELERATION * mods.accel_mul if speeding_up else DECELERATION
		var max_delta := rate * dt
		if dv_len <= max_delta:
			vx = tvx
			vz = tvz
		else:
			var k := max_delta / dv_len
			vx += dvx * k
			vz += dvz * k

	# 4. Integrate.
	x += vx * dt
	z += vz * dt


## Push two fighters apart so their body circles do not overlap, and remove the closing
## component of their velocities. Mass split is equal.
static func separate_fighters(a: FighterMovement, b: FighterMovement, min_dist: float = BODY_RADIUS * 2.0) -> void:
	var dx := b.x - a.x
	var dz := b.z - a.z
	var dist := sqrt(dx * dx + dz * dz)
	if dist >= min_dist:
		return
	if dist < 1e-6:
		dx = 1.0
		dz = 0.0
		dist = 1e-6
	var nx := dx / dist
	var nz := dz / dist
	var push := (min_dist - dist) * 0.5
	a.x -= nx * push
	a.z -= nz * push
	b.x += nx * push
	b.z += nz * push
	# Relative velocity along the normal: remove the approaching part.
	var rel := (b.vx - a.vx) * nx + (b.vz - a.vz) * nz
	if rel < 0.0:
		var imp := rel * 0.5
		a.vx += nx * imp
		a.vz += nz * imp
		b.vx -= nx * imp
		b.vz -= nz * imp


## Both fighters out of each other and inside the cage. Twice, because the fence can push one
## of them back into the other.
static func keep_apart(a: FighterMovement, b: FighterMovement, bounds: OctagonBounds) -> void:
	for i in 2:
		separate_fighters(a, b)
		bounds.constrain(a)
		bounds.constrain(b)
