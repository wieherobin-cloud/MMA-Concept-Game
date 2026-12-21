class_name CameraController
extends Camera3D
## Broadcast-style camera, port of src/world/CameraController.ts.
##
## - Sits perpendicular to the fighter line (profile view of both fighters) and keeps the
##   side it is on (hysteresis, no flipping).
## - Distance grows with separation; height 3.5 m keeps it above the 1.75 m fence top.
## - Near the fence it swings to the arena-interior side so it never looks through the
##   fence; the orbit speed is capped at 1.4 rad/s.
## - All motion is exponentially damped (frame-rate independent).
## - shake(strength): optional decaying, frame-rate independent impact shake.

const HEIGHT := 3.5
const BASE_DISTANCE := 7.0
const MIN_DISTANCE := 6.2
const MAX_DISTANCE := 10.5
const DISTANCE_PER_METRE_SEPARATION := 0.9
const FOV := 35.0  ## tighter than the prototype (45) so the fighters fill more of the frame
const LOOK_HEIGHT := 1.15
const POSITION_DAMPING := 2.6
const TARGET_DAMPING := 5.0
const SIDE_DAMPING := 1.1
const MAX_SWING_RATE := 1.4  ## rad/s
const FENCE_AWARE_RADIUS := 2.6
const MAX_RADIUS_FROM_CENTRE := 8.6
const GRAPPLE_DISTANCE_BONUS := 0.6

const SHAKE_DECAY := 6.0  ## 1/s, exponential
const SHAKE_MAX_OFFSET := 0.06  ## m
const SHAKE_MAX_ROLL := 0.012  ## rad

var grappling := false

var _pos := Vector3.ZERO
var _look := Vector3.ZERO
var _side_angle := 0.0
var _side_x := 0.0
var _side_z := 1.0
var _initialised := false
var _shake := 0.0
var _shake_time := 0.0
var _sep := 2.0
var _basis_out := PackedFloat32Array([1.0, 0.0, 0.0, -1.0])


func _init() -> void:
	fov = FOV
	near = 0.05
	far = 140.0


func reset() -> void:
	_initialised = false
	_shake = 0.0


## Add an impact shake (0..1). Strengths add up and are capped; decays exponentially.
func shake(strength: float) -> void:
	_shake = minf(1.0, _shake + maxf(0.0, strength))


## Screen-relative input basis on the ground plane: [right_x, right_z, forward_x, forward_z].
## Returns the same PackedFloat32Array every call (no allocation); copy if you keep it.
func ground_basis() -> PackedFloat32Array:
	var fx := _look.x - _pos.x
	var fz := _look.z - _pos.z
	var l := sqrt(fx * fx + fz * fz)
	if l < 1e-4:
		fx = -_side_x
		fz = -_side_z
	else:
		fx /= l
		fz /= l
	# Godot camera right = forward x up = (-fz, fx) in (x, z)
	_basis_out[0] = -fz
	_basis_out[1] = fx
	_basis_out[2] = fx
	_basis_out[3] = fz
	return _basis_out


## Smoothed fight centre the camera looks at (used by Arena's near-cage fade).
func focus_point() -> Vector3:
	return Vector3(_look.x, 1.0, _look.z)


## Horizontal half extent of the fight (half the separation + body/limb reach).
func focus_half_width() -> float:
	return _sep * 0.5 + 1.2


func update_camera(dt: float, a: Vector3, b: Vector3) -> void:
	var mid_x := (a.x + b.x) * 0.5
	var mid_z := (a.z + b.z) * 0.5
	var lx := b.x - a.x
	var lz := b.z - a.z
	var sep := sqrt(lx * lx + lz * lz)
	_sep = sep
	if sep > 1e-4:
		lx /= sep
		lz /= sep
	else:
		lx = 1.0
		lz = 0.0
	# Candidate sides: perpendicular to the fighter line.
	var cand_a := atan2(-lz, lx)
	var cand_b := wrapf(cand_a + PI, -PI, PI)
	var target := cand_a if absf(wrapf(cand_a - _side_angle, -PI, PI)) <= absf(wrapf(cand_b - _side_angle, -PI, PI)) else cand_b
	# Near the fence: never look through it from outside; prefer the interior side.
	var mid_r := sqrt(mid_x * mid_x + mid_z * mid_z)
	var near_fence := clampf((mid_r - FENCE_AWARE_RADIUS) / 1.2, 0.0, 1.0)
	if near_fence > 0.5:
		var outward := (sin(target) * mid_x + cos(target) * mid_z) / mid_r
		if outward > 0.2:
			target = wrapf(target + PI, -PI, PI)
	if not _initialised:
		_side_angle = target
	else:
		var diff := wrapf(target - _side_angle, -PI, PI)
		var max_step := MAX_SWING_RATE * dt
		var step := clampf(diff * (1.0 - exp(-SIDE_DAMPING * dt)), -max_step, max_step)
		_side_angle = wrapf(_side_angle + step, -PI, PI)
	_side_x = sin(_side_angle)
	_side_z = cos(_side_angle)

	var dist := BASE_DISTANCE + maxf(0.0, sep - 1.5) * DISTANCE_PER_METRE_SEPARATION
	if grappling:
		dist += GRAPPLE_DISTANCE_BONUS
	dist = clampf(dist, MIN_DISTANCE, MAX_DISTANCE)

	var cx := mid_x + _side_x * dist
	var cz := mid_z + _side_z * dist
	var r := sqrt(cx * cx + cz * cz)
	if r > MAX_RADIUS_FROM_CENTRE:
		cx *= MAX_RADIUS_FROM_CENTRE / r
		cz *= MAX_RADIUS_FROM_CENTRE / r
	var desired_pos := Vector3(cx, HEIGHT, cz)
	var desired_look := Vector3(mid_x, LOOK_HEIGHT, mid_z)

	if not _initialised:
		_pos = desired_pos
		_look = desired_look
		_initialised = true
	else:
		_pos = _pos.lerp(desired_pos, 1.0 - exp(-POSITION_DAMPING * dt))
		_look = _look.lerp(desired_look, 1.0 - exp(-TARGET_DAMPING * dt))

	var p := _pos
	var roll := 0.0
	if _shake > 0.001:
		_shake *= exp(-SHAKE_DECAY * dt)
		_shake_time += dt
		var s := _shake * _shake
		var t := _shake_time
		p += Vector3(sin(t * 47.0) + sin(t * 23.0) * 0.5, sin(t * 53.0 + 1.3) + sin(t * 29.0) * 0.5, sin(t * 41.0 + 2.1)) * (SHAKE_MAX_OFFSET * 0.67 * s)
		roll = sin(t * 37.0 + 0.7) * SHAKE_MAX_ROLL * s
	else:
		_shake = 0.0
	look_at_from_position(p, _look, Vector3.UP)
	if roll != 0.0:
		rotate_object_local(Vector3.FORWARD, roll)
