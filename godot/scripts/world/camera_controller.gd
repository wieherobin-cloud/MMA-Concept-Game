class_name CameraController
extends Camera3D
## Broadcast-style camera (originally a port of src/world/CameraController.ts).
##
## Free fight:
## - Close: a fighter fills a good half of the picture height up to PULL_BACK_SEPARATION. The
##   camera backs off when they are further apart, or when one of them is nearer to it than the
##   other, so the nearer one keeps his feet in the picture.
## - Sits perpendicular to the fighter line (profile view of both fighters) and keeps the
##   side it is on (hysteresis, no flipping). Small turns do not move it (FREE_ANGLE_SLACK).
## - The distance follows the separation through a critically damped spring, so zooming
##   in and out eases in and out instead of starting abruptly.
## - When the fight is far out on the camera's own side (MAX_OUTSIDE) it swings to the
##   arena-interior side, so the near rail never crosses the fighters. Arena fades the near cage
##   inside the picture (focus_half_width / focus_half_height).
##
## Grappling (set_grapple, call every frame before update_camera):
## - clinch: a slightly tighter, slightly lower shot.
## - takedown: drops towards the ground framing while staying perpendicular.
## - guard / half_guard / mount / side_control: low 3/4 shot from the bottom fighter's head
##   side, so the top fighter's back never hides the bottom fighter. In side control the
##   camera takes the side away from the top fighter.
## - back (and the choke): 3/4 front shot of both seated fighters, so the choke arm reads.
## - standup: eases back to the free framing.
## - Every parameter (angle, distance, height, look height, FOV) is a critically damped
##   spring, so state changes ease in and out over roughly 0.6-0.8 s. There are no cuts.
##
## Finish (play_finish): a slow push-in plus orbit for FINISH_DURATION seconds of real time. After
## a knockout it opens again before the winner raises his arms, so both bodies stay in the picture.
## A submission ends on two seated fighters; when the winner gets up to celebrate, the shot
## opens to the standing one. reset() cancels it.
##
## Time: the camera always runs on real (unscaled) time. update_camera() is fed the scaled
## _process delta, so it divides it by Engine.time_scale (capped at 0.1 s). During the finish it
## uses the wall clock instead (Time.get_ticks_usec, see use_wall_clock), so hitches do not
## stretch the 2.5 s shot. The camera therefore keeps moving at normal speed during the 0.3x
## finish slow motion.
##
## Cage: ground, back and finish shots keep the camera inside the cage (octagon radius at most
## INSIDE_RADIUS 4.15; when the nominal distance does not fit, the camera moves closer and
## widens the FOV). The camera body never enters the fence band. Inside or near the fence (octagon
## inradius 4.6) the minimum camera height rises smoothly to FENCE_CLEAR_HEIGHT. When the
## camera stands outside the cage, it is lifted so its line of sight clears the fence top.
##
## Also: low-amplitude handheld drift, and the decaying impact shake().
## ground_basis() is frozen while the fighters are grounded (and during the finish), then
## blends back to the live camera basis, so the movement controls never flip.

const HEIGHT := 2.7
const BASE_DISTANCE := 5.4
const MIN_DISTANCE := 5.2
const MAX_DISTANCE := 10.5
## Up to about this separation (m) the framing stays; beyond it the camera pulls back.
const PULL_BACK_SEPARATION := 2.9
const DISTANCE_PER_METRE_SEPARATION := 1.15
const FOV := 28.5
const LOOK_HEIGHT := 0.98
const MAX_SWING_RATE := 1.4  ## rad/s, free fight
const GRAPPLE_SWING_RATE := 1.6  ## rad/s, grapple and finish
const MAX_ORBIT_SPEED := 7.0  ## m/s: caps the swing rate at long distances
const MAX_DOLLY_SPEED := 4.0  ## m/s: caps zoom (distance) changes
## The camera changes to the arena-interior side when the fight is this far (m) out on its own
## side: from there on the near rail would cross the fighters.
const MAX_OUTSIDE := 1.5
const OUTSIDE_HYSTERESIS := 0.5  ## m: a change of sides that has begun is not taken back at once
## Soft dead zone (rad) of the profile view: small turns of the fighters do not move the camera.
const FREE_ANGLE_SLACK := 0.15
const MAX_RADIUS_FROM_CENTRE := 8.6
const GRAPPLE_DISTANCE_BONUS := 0.6  ## legacy `grappling` flag only

## Spring smooth times (s). A critically damped spring settles in about 2.4x its smooth time.
const FREE_POS_T := 0.42
const FREE_LOOK_T := 0.2
const FREE_ANGLE_T := 0.75
const FREE_DIST_T := 0.55
const SHOT_T := 0.28  ## height / look height / fov / distance in grapple transitions
const FINISH_DIST_T := 0.2  ## quicker dolly so the push-in reads early
const GRAPPLE_POS_T := 0.3
const GRAPPLE_LOOK_T := 0.22
const GRAPPLE_ANGLE_T := 0.34

## Cage geometry (see Arena).
const CAGE_INRADIUS := 4.6
const FENCE_HEIGHT := 1.75
const FENCE_BAND := 0.35  ## camera body keep-out around the fence plane
const FENCE_CLEAR_HEIGHT := 2.2  ## min camera height near / outside the fence (post tops ~1.85)
const SIGHT_CLEARANCE := 0.12  ## line of sight passes at least this far above the fence top
const MIN_INSIDE_HEIGHT := 0.6
const MAX_LIFT := 1.2

## Shot table: [height, distance, look height, fov].
const SHOT_CLINCH := [2.55, 5.0, 1.05, 28.0]
const SHOT_TAKEDOWN := [2.45, 4.7, 0.76, 30.5]
const SHOT_GROUND := [1.98, 3.5, 0.44, 33.0]
const SHOT_BACK := [1.76, 3.3, 0.46, 34.0]
const SHOT_STANDUP := [2.6, 5.3, 0.95, 29.0]
const GROUND_HEAD_ANGLE := 0.61  ## rad (35 deg): rotation from the body's side towards the head
const BACK_FRONT_ANGLE := 0.52  ## rad (30 deg): 3/4 front on back control
const CANDIDATE_HYSTERESIS := 0.3  ## score units
const BACK_CAND_ANGLES: PackedFloat32Array = [BACK_FRONT_ANGLE, 1.13, 1.75]  ## from the front
const BACK_CAND_PENALTY: PackedFloat32Array = [0.0, 0.4, 1.2]
## Ground and back shots stay inside the cage: the camera may come at most this far out
## (octagon radius). When the nominal distance does not fit, the camera moves closer and
## widens the FOV (and lowers its height) so the framing stays the same.
const INSIDE_RADIUS := CAGE_INRADIUS - FENCE_BAND - 0.1
const MIN_INSIDE_DIST := 2.4  ## below this a candidate counts as not fitting
const MAX_FIT_FOV := 50.0
const FENCE_OUTSIDE_PENALTY := 6.0  ## score for a candidate that has to film through the fence

## Finish cinematic.
const FINISH_DURATION := 2.5  ## s real time
const FINISH_ASPECT := 16.0 / 9.0
## KO / TKO end shot: fitted to the standing winner and the downed loser.
const FINISH_KO_FOV := 30.0
const FINISH_KO_LOOK := 0.72
const FINISH_KO_TALL := 3.4  ## m of vertical frame (winner with raised arms ~2.2 m, loser falling towards the camera)
const FINISH_KO_BODY := 2.8  ## m added to the separation for the horizontal fit
const FINISH_KO_PITCH := 0.3  ## height above the look point per metre of distance
const FINISH_KO_ORBIT := 0.42  ## rad
## Until the winner raises his arms the KO shot is tighter: it pushes in on the falling loser,
## then opens to the end shot (s of real time).
const FINISH_PUSH_TALL := 2.55
const FINISH_PUSH_BODY := 2.5
const FINISH_PUSH_LOOK := 0.82
const FINISH_OPEN_FROM := 1.5
const FINISH_OPEN_TO := 2.8
## Submission end shot: both seated.
const FINISH_SUB_FOV := 31.0
const FINISH_SUB_LOOK := 0.32
const FINISH_SUB_TALL := 2.1
const FINISH_SUB_BODY := 2.0
const FINISH_SUB_PITCH := 0.4
const FINISH_SUB_ORBIT := 0.3
const FINISH_MIN_DIST := 3.2
## The winner of a submission gets up (GrappleData.POST_FIGHT_STANDUP_TIME 1.3 s): from the
## seated shot to the standing one in this time (s).
const FINISH_RISE_TIME := 1.2
## Wall-clock steps during the finish are capped at this (s) for the smoothing.
const FINISH_MAX_STEP := 0.25

## Input basis blend after the fighters stand up.
const BASIS_BLEND_T := 0.3
const BASIS_BLEND_RATE := 2.4  ## rad/s

const HANDHELD_POS := 0.022  ## m
const HANDHELD_LOOK := 0.012  ## m
const HANDHELD_ROLL := 0.0018  ## rad

const SHAKE_DECAY := 6.0  ## 1/s, exponential
const SHAKE_MAX_OFFSET := 0.06  ## m
const SHAKE_MAX_ROLL := 0.012  ## rad
## Drift and shake are for this field of view (deg) and shrink with a longer lens, which would
## show them larger.
const SHAKE_FOV := 35.0


## Legacy flag: slightly wider free framing. set_grapple() keeps it in sync.
var grappling := false
## Set false to switch the handheld drift off (tests, screenshots).
var handheld := true
## The finish runs on the wall clock (Time.get_ticks_usec), so engine hitches do not stretch
## it. Tests set this false to drive it with the deltas they pass.
var use_wall_clock := true

var _grapple: StringName = &""
var _g_top := Vector3.ZERO
var _g_bottom := Vector3.ZERO
var _psi := 0.0  ## bottom fighter yaw (hips -> feet when lying, facing when seated)
var _cand_sign := 1.0
var _cand_idx := -1
var _last_usec := -1
var _fin_dt := 0.0
var _fin_start_usec := 0
var _cand_state: StringName = &""

var _finish_active := false
var _finish_kind: StringName = &""
var _finish_t := 0.0
var _finish_captured := false
var _fin_up := 0.0  ## 0 = the winner of a submission is still seated, 1 = on his feet
var _finish_winner := Vector3.ZERO
var _finish_loser := Vector3.ZERO
var _finish_loser_is_b := true
var _fin_angle0 := 0.0
var _fin_dist0 := 7.0
var _fin_h0 := HEIGHT
var _fin_ly0 := LOOK_HEIGHT
var _fin_fov0 := FOV
var _fin_dir := 1.0

# Smoothed state.
var _pos := Vector3.ZERO  ## camera position before drift and shake
var _look := Vector3.ZERO
var _pc := Vector3.ZERO  ## position centre (lags more than the look centre)
var _pc_vel := Vector3.ZERO
var _look_vel := Vector3.ZERO
var _side_angle := 0.0
var _ang_vel := 0.0
var _side_x := 0.0
var _side_z := 1.0
var _dist := BASE_DISTANCE
var _dist_vel := 0.0
var _height := HEIGHT
var _height_vel := 0.0
var _look_y := LOOK_HEIGHT
var _look_y_vel := 0.0
var _fov := FOV
var _fov_vel := 0.0
var _lift := 0.0
var _lift_vel := 0.0
var _initialised := false
var _real_time := 0.0
var _shake := 0.0
## Zoom punch of a heavy hit (0..1, eases in fast and out slowly) and its target.
var _zoom := 0.0
var _zoom_to := 0.0
const ZOOM_SHARE := 0.06  ## of the field of view, at full strength
const ZOOM_IN := 14.0
const ZOOM_OUT := 5.0
var _shake_time := 0.0
var _sep := 2.0
var _side_change := false  ## on the way to the arena-interior side

# Desired shot of this frame.
var _d_cx := 0.0
var _d_cz := 0.0
var _d_angle := 0.0
var _d_dist := BASE_DISTANCE
var _d_h := HEIGHT
var _d_ly := LOOK_HEIGHT
var _d_fov := FOV
var _ang_t := FREE_ANGLE_T
var _ang_max := MAX_SWING_RATE
var _dist_t := FREE_DIST_T
var _pos_t := FREE_POS_T
var _look_t := FREE_LOOK_T

# Input basis.
var _bf := Vector2(0.0, -1.0)  ## stored forward (x, z)
var _basis_valid := false
var _basis_blending := false
var _basis_vel := 0.0
var _basis_out := PackedFloat32Array([1.0, 0.0, 0.0, -1.0])
var _spring_v := 0.0
var _spring_v3 := Vector3.ZERO


func _init() -> void:
	fov = FOV
	near = 0.05
	far = 140.0


## Snap to the next frame's shot, cancel the finish cinematic and the shake.
func reset() -> void:
	_initialised = false
	_side_change = false
	_shake = 0.0
	_zoom = 0.0
	_zoom_to = 0.0
	_finish_active = false
	_finish_captured = false
	_basis_blending = false
	_basis_valid = false


## Add an impact shake (0..1). Strengths add up and are capped; decays exponentially.
func shake(strength: float) -> void:
	_shake = minf(1.0, _shake + maxf(0.0, strength))


## Short zoom towards the fighters on a heavy hit (0..1).
func punch(strength: float) -> void:
	_zoom_to = maxf(_zoom_to, clampf(strength, 0.0, 1.0))


## Grapple framing. Call every frame before update_camera().
## state: GrappleSystem.state (&"" = free). top_world_pos / bottom_world_pos: the top and
## bottom fighters' roots (in the clinch: control / held). bottom_yaw: the bottom fighter's
## yaw, GrappleSystem.anchor_yaw (hips -> feet when lying, facing when seated). If it is NAN,
## the camera estimates it from the two positions.
func set_grapple(state: StringName, top_world_pos: Vector3, bottom_world_pos: Vector3, bottom_yaw: float = NAN) -> void:
	_grapple = state
	grappling = state != &""
	_g_top = top_world_pos
	_g_bottom = bottom_world_pos
	if not is_nan(bottom_yaw):
		_psi = bottom_yaw
	else:
		var d := top_world_pos - bottom_world_pos
		if Vector2(d.x, d.z).length() > 0.2:
			if state == &"back":
				_psi = atan2(-d.x, -d.z)
			elif state != &"side_control" and state != &"mount":
				_psi = atan2(d.x, d.z)


## Current grapple state as last passed to set_grapple().
func grapple_state() -> StringName:
	return _grapple


## Finish cinematic: a slow push-in and orbit for FINISH_DURATION s of real time.
## kind: &"ko", &"tko" or &"submission". The camera keeps tracking the live fighters passed to
## update_camera(); the positions given here only tell which one is the loser. reset() cancels.
func play_finish(kind: StringName, winner_pos: Vector3, loser_pos: Vector3) -> void:
	_finish_active = true
	_finish_kind = kind
	_finish_t = 0.0
	_finish_captured = false
	_fin_up = 0.0
	_finish_winner = winner_pos
	_finish_loser = loser_pos
	_fin_start_usec = Time.get_ticks_usec()


func finish_active() -> bool:
	return _finish_active


## Seconds of real time since play_finish() (0 when inactive).
func finish_time() -> float:
	return _finish_t if _finish_active else 0.0


## Screen-relative input basis on the ground plane: [right_x, right_z, forward_x, forward_z].
## Frozen while grounded and during the finish; blends back afterwards.
## Returns the same PackedFloat32Array every call (no allocation); copy if you keep it.
func ground_basis() -> PackedFloat32Array:
	var fx := _bf.x
	var fz := _bf.y
	if not _basis_valid:
		fx = -_side_x
		fz = -_side_z
	# Godot camera right = forward x up = (-fz, fx) in (x, z)
	_basis_out[0] = -fz
	_basis_out[1] = fx
	_basis_out[2] = fx
	_basis_out[3] = fz
	return _basis_out


## Smoothed fight centre the camera looks at (used by Arena's near-cage fade).
func focus_point() -> Vector3:
	return Vector3(_look.x, 1.0, _look.z)


## Half width and height (m, at the fight) of the area in front of which Arena fades the near
## cage: the whole picture, corners included, and at least the fighters.
func focus_half_width() -> float:
	return maxf(_sep * 0.5 + 1.2, focus_half_height() * FINISH_ASPECT)


func focus_half_height() -> float:
	return maxf(1.5, tan(deg_to_rad(fov) * 0.5) * _pos.distance_to(_look) * 1.45)


## Camera position without handheld drift and shake (for tests and tools).
func base_position() -> Vector3:
	return _pos


func base_look() -> Vector3:
	return _look


func update_camera(dt: float, a: Vector3, b: Vector3) -> void:
	var rdt := clampf(dt / maxf(Engine.time_scale, 0.05), 0.0, 0.1)
	var now := Time.get_ticks_usec()
	var wall := 0.0 if _last_usec < 0 else float(now - _last_usec) / 1e6
	_last_usec = now
	_fin_dt = rdt
	if _finish_active and use_wall_clock:
		# Hitches (250-300 ms frames) must not stretch the finish shot.
		_fin_dt = clampf(wall, 0.0, 1.0)
		rdt = minf(_fin_dt, FINISH_MAX_STEP)
	_real_time += rdt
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

	if _finish_active:
		_finish_shot(a, b, mid_x, mid_z, lx, lz, sep)
	elif _grapple == &"" or _grapple == &"clinch" or _grapple == &"takedown" or _grapple == &"standup":
		_free_shot(mid_x, mid_z, lx, lz, sep)
	else:
		_ground_shot()

	if not _initialised:
		_side_angle = _d_angle
		_ang_vel = 0.0
		_dist = _d_dist
		_height = _d_h
		_look_y = _d_ly
		_fov = _d_fov
		_dist_vel = 0.0
		_height_vel = 0.0
		_look_y_vel = 0.0
		_fov_vel = 0.0
		_pc = Vector3(_d_cx, 0.0, _d_cz)
		_pc_vel = Vector3.ZERO
		_look = Vector3(_d_cx, _d_ly, _d_cz)
		_look_vel = Vector3.ZERO
		_lift = 0.0
		_lift_vel = 0.0
	else:
		var target := _side_angle + wrapf(_d_angle - _side_angle, -PI, PI)
		var amax := minf(_ang_max, MAX_ORBIT_SPEED / maxf(_dist, 1.0))
		var na := _sd(_side_angle, target, _ang_vel, _ang_t, rdt)
		_ang_vel = clampf(_spring_v, -amax, amax)
		_side_angle = wrapf(_side_angle + clampf(na - _side_angle, -amax * rdt, amax * rdt), -PI, PI)
		var nd := _sd(_dist, _d_dist, _dist_vel, _dist_t, rdt)
		_dist += clampf(nd - _dist, -MAX_DOLLY_SPEED * rdt, MAX_DOLLY_SPEED * rdt)
		_dist_vel = clampf(_spring_v, -MAX_DOLLY_SPEED, MAX_DOLLY_SPEED)
		_height = _sd(_height, _d_h, _height_vel, SHOT_T, rdt)
		_height_vel = _spring_v
		_look_y = _sd(_look_y, _d_ly, _look_y_vel, SHOT_T, rdt)
		_look_y_vel = _spring_v
		_fov = _sd(_fov, _d_fov, _fov_vel, SHOT_T, rdt)
		_fov_vel = _spring_v
		_pc = _sd3(_pc, Vector3(_d_cx, 0.0, _d_cz), _pc_vel, _pos_t, rdt)
		_pc_vel = _spring_v3
		var lt := Vector3(_d_cx, _look_y, _d_cz)
		_look = _sd3(_look, lt, _look_vel, _look_t, rdt)
		_look_vel = _spring_v3
		_look.y = _look_y
	_side_x = sin(_side_angle)
	_side_z = cos(_side_angle)

	var cx := _pc.x + _side_x * _dist
	var cz := _pc.z + _side_z * _dist
	var r := sqrt(cx * cx + cz * cz)
	if r > MAX_RADIUS_FROM_CENTRE:
		cx *= MAX_RADIUS_FROM_CENTRE / r
		cz *= MAX_RADIUS_FROM_CENTRE / r
	var p := Vector3(cx, _height, cz)
	# Line of sight over the fence when the camera stands outside the cage.
	var lift_target := _sight_lift(p, _look)
	if not _initialised:
		_lift = lift_target
	else:
		_lift = _sd(_lift, lift_target, _lift_vel, 0.25, rdt)
		_lift_vel = _spring_v
	p.y += _lift
	p.y = maxf(p.y, min_height_at(p.x, p.z))
	_pos = p
	_initialised = true
	_zoom += (_zoom_to - _zoom) * (1.0 - exp(-ZOOM_IN * rdt))
	_zoom_to *= exp(-ZOOM_OUT * rdt)
	fov = _fov * (1.0 - ZOOM_SHARE * _zoom)

	_update_basis(rdt)

	var lk := _look
	var roll := 0.0
	var lens := _fov / SHAKE_FOV
	if handheld:
		var t := _real_time
		var amp := (1.35 if _finish_active else 1.0) * lens
		p += Vector3(sin(t * 0.71 + 0.3) * 0.6 + sin(t * 1.37 + 1.9) * 0.4,
			sin(t * 0.53 + 2.2) * 0.6 + sin(t * 1.11 + 0.4) * 0.4,
			sin(t * 0.61 + 4.1) * 0.6 + sin(t * 1.29 + 2.7) * 0.4) * (HANDHELD_POS * amp)
		lk += Vector3(sin(t * 0.83 + 1.1), sin(t * 0.67 + 3.3), sin(t * 0.77 + 5.2)) * (HANDHELD_LOOK * amp)
		roll = sin(t * 0.47 + 0.9) * HANDHELD_ROLL * amp
	if _shake > 0.001:
		_shake *= exp(-SHAKE_DECAY * rdt)
		_shake_time += rdt
		var s := _shake * _shake
		var st := _shake_time
		p += Vector3(sin(st * 47.0) + sin(st * 23.0) * 0.5, sin(st * 53.0 + 1.3) + sin(st * 29.0) * 0.5, sin(st * 41.0 + 2.1)) * (SHAKE_MAX_OFFSET * 0.67 * s * lens)
		roll += sin(st * 37.0 + 0.7) * SHAKE_MAX_ROLL * s
	else:
		_shake = 0.0
	look_at_from_position(p, lk, Vector3.UP)
	if roll != 0.0:
		rotate_object_local(Vector3.FORWARD, roll)


# --- shots --------------------------------------------------------------------------------

func _free_angle(mid_x: float, mid_z: float, lx: float, lz: float) -> float:
	# Candidate sides: perpendicular to the fighter line.
	var cand_a := atan2(-lz, lx)
	var cand_b := wrapf(cand_a + PI, -PI, PI)
	var target := cand_a if absf(wrapf(cand_a - _side_angle, -PI, PI)) <= absf(wrapf(cand_b - _side_angle, -PI, PI)) else cand_b
	if not _initialised:
		target = cand_a if _oct_r(mid_x + sin(cand_a), mid_z + cos(cand_a)) <= _oct_r(mid_x + sin(cand_b), mid_z + cos(cand_b)) else cand_b
	# Fight far out on the camera's side: the near rail would cross the fighters, film from inside.
	var outside := sin(target) * mid_x + cos(target) * mid_z
	_side_change = outside > MAX_OUTSIDE - (OUTSIDE_HYSTERESIS if _side_change else 0.0)
	if _side_change:
		target = wrapf(target + PI, -PI, PI)
	return target


## `target` with the soft dead zone: within FREE_ANGLE_SLACK of it the camera stays where it is,
## from twice that on it goes for the exact angle.
func _with_slack(target: float) -> float:
	var off := wrapf(target - _side_angle, -PI, PI)
	var slack := FREE_ANGLE_SLACK * (1.0 - smoothstep(2.0, 3.0, absf(off) / FREE_ANGLE_SLACK))
	return _side_angle + signf(off) * maxf(0.0, absf(off) - slack)


func _free_shot(mid_x: float, mid_z: float, lx: float, lz: float, sep: float) -> void:
	_d_cx = mid_x
	_d_cz = mid_z
	_d_angle = _free_angle(mid_x, mid_z, lx, lz)
	if _initialised:
		_d_angle = _with_slack(_d_angle)
	var dist := BASE_DISTANCE + _soft_plus(sep - PULL_BACK_SEPARATION, 0.4) * DISTANCE_PER_METRE_SEPARATION
	if _initialised:
		# The nearer fighter keeps his feet in the picture: back off by what he is closer than the
		# centre (the pair stands at an angle to the camera, or it moves towards the camera).
		dist += 0.5 * sep * absf(lx * _side_x + lz * _side_z)
		dist += maxf(0.0, (mid_x - _pc.x) * _side_x + (mid_z - _pc.z) * _side_z)
	if grappling and _grapple == &"":
		dist += GRAPPLE_DISTANCE_BONUS
	dist = clampf(dist, MIN_DISTANCE, MAX_DISTANCE)
	_d_dist = dist
	_d_h = HEIGHT + (dist - BASE_DISTANCE) * 0.12
	_d_ly = LOOK_HEIGHT
	_d_fov = FOV
	_ang_t = FREE_ANGLE_T
	_ang_max = MAX_SWING_RATE
	_dist_t = FREE_DIST_T
	_pos_t = FREE_POS_T
	_look_t = FREE_LOOK_T
	var shot: Array = []
	match _grapple:
		&"clinch":
			shot = SHOT_CLINCH
		&"takedown":
			shot = SHOT_TAKEDOWN
		&"standup":
			shot = SHOT_STANDUP
	if not shot.is_empty():
		_d_h = shot[0]
		_d_dist = shot[1]
		_d_ly = shot[2]
		_d_fov = shot[3]
		_dist_t = SHOT_T
		_pos_t = GRAPPLE_POS_T
		_look_t = GRAPPLE_LOOK_T
		if _grapple == &"takedown":
			_ang_t = GRAPPLE_ANGLE_T
			_ang_max = GRAPPLE_SWING_RATE


func _ground_shot() -> void:
	var fx := sin(_psi)
	var fz := cos(_psi)
	var lfx := cos(_psi)  # bottom fighter's left = local +X
	var lfz := -sin(_psi)
	var back := _grapple == &"back"
	var shot: Array = SHOT_BACK if back else SHOT_GROUND
	var cx := (_g_top.x + _g_bottom.x) * 0.5
	var cz := (_g_top.z + _g_bottom.z) * 0.5
	if back:
		cx += fx * 0.15
		cz += fz * 0.15
	_d_cx = cx
	_d_cz = cz
	var d0: float = shot[1]
	# Top fighter's lateral side (side control: film from the other side).
	var lat := (_g_top.x - _g_bottom.x) * lfx + (_g_top.z - _g_bottom.z) * lfz
	if _cand_state != _grapple:
		_cand_idx = -1
	var best := -1
	var best_score := INF
	var best_ang := 0.0
	var best_d := d0
	var cur_score := INF
	var cur_ang := 0.0
	var cur_d := d0
	var n := 6 if back else 4
	for i in n:
		# Candidate direction from the fight centre to the camera.
		var s := 1.0 if i % 2 == 0 else -1.0
		var ux := 0.0
		var uz := 0.0
		var pen := 0.0
		if back:
			# 3/4 front, wider front, then side views of the seated pair.
			var th: float = BACK_CAND_ANGLES[i >> 1]
			ux = fx * cos(th) + s * lfx * sin(th)
			uz = fz * cos(th) + s * lfz * sin(th)
			pen = BACK_CAND_PENALTY[i >> 1]
		else:
			# Side of the body, rotated towards the head (i < 2) or the feet (mirrored).
			var toward := -1.0 if i < 2 else 1.0
			ux = s * lfx * cos(GROUND_HEAD_ANGLE) + toward * fx * sin(GROUND_HEAD_ANGLE)
			uz = s * lfz * cos(GROUND_HEAD_ANGLE) + toward * fz * sin(GROUND_HEAD_ANGLE)
			if _grapple == &"side_control":
				if s * lat > 0.0:
					pen += 4.0  # looking at the top fighter's back
				if toward > 0.0:
					pen += 0.2
			elif toward > 0.0:
				pen += 0.9  # the top fighter faces the head: feet side sees more of his back
		var ang := atan2(ux, uz)
		var d := d0
		var limit := _ray_limit(cx, cz, ux, uz)
		if limit < d0:
			if limit >= MIN_INSIDE_DIST:
				d = limit
				pen += 1.2 * (d0 - limit) / d0
			else:
				pen += FENCE_OUTSIDE_PENALTY
		var score := 0.35 * absf(wrapf(ang - _side_angle, -PI, PI)) + pen
		if i == _cand_idx:
			cur_score = score
			cur_ang = ang
			cur_d = d
		if score < best_score:
			best_score = score
			best = i
			best_ang = ang
			best_d = d
	if _cand_idx >= 0 and cur_score <= best_score + CANDIDATE_HYSTERESIS:
		best = _cand_idx
		best_ang = cur_ang
		best_d = cur_d
	_cand_idx = best
	_cand_state = _grapple
	_d_angle = best_ang
	_fit_shot(shot[0], d0, shot[2], shot[3], best_d)
	_ang_t = GRAPPLE_ANGLE_T
	_ang_max = GRAPPLE_SWING_RATE
	_dist_t = SHOT_T
	_pos_t = GRAPPLE_POS_T
	_look_t = GRAPPLE_LOOK_T


## Desired height / distance / fov for a shot designed at distance d0 but placed at d:
## same elevation angle and the same framed width.
func _fit_shot(h0: float, d0: float, ly: float, fov0: float, d: float) -> void:
	_d_dist = d
	_d_ly = ly
	if d >= d0 - 1e-4:
		_d_h = h0
		_d_fov = fov0
		return
	_d_h = ly + (h0 - ly) * d / d0
	_d_fov = minf(MAX_FIT_FOV, rad_to_deg(2.0 * atan(tan(deg_to_rad(fov0) * 0.5) * d0 / d)))


func _finish_shot(a: Vector3, b: Vector3, mid_x: float, mid_z: float, lx: float, lz: float, sep: float) -> void:
	var sub := _finish_kind == &"submission"
	var orbit := FINISH_SUB_ORBIT if sub else FINISH_KO_ORBIT
	if not _finish_captured or not _initialised:
		_finish_captured = true
		_finish_t = 0.0
		_finish_loser_is_b = b.distance_squared_to(_finish_loser) <= a.distance_squared_to(_finish_loser)
		if not _initialised:
			_free_shot(mid_x, mid_z, lx, lz, sep)
			_side_angle = _d_angle
			_dist = _d_dist
			_height = _d_h
			_look_y = _d_ly
			_fov = _d_fov
		_fin_angle0 = _side_angle
		_fin_dist0 = _dist
		_fin_h0 = _height
		_fin_ly0 = _look_y
		_fin_fov0 = _fov
		# Orbit towards the side with more room inside the cage.
		var l_plus := _ray_limit(mid_x, mid_z, sin(_fin_angle0 + orbit), cos(_fin_angle0 + orbit))
		var l_minus := _ray_limit(mid_x, mid_z, sin(_fin_angle0 - orbit), cos(_fin_angle0 - orbit))
		_fin_dir = 1.0 if l_plus >= l_minus else -1.0
	elif use_wall_clock:
		_finish_t = float(Time.get_ticks_usec() - _fin_start_usec) / 1e6
	else:
		_finish_t += _fin_dt
	var u := clampf(_finish_t / FINISH_DURATION, 0.0, 1.0)
	var v := 1.0 - u
	var e := 1.0 - v * v * v * v  # quartic ease-out: the push-in reads from the first frames
	var loser := b if _finish_loser_is_b else a
	var winner := a if _finish_loser_is_b else b
	# Live end shot, fitted to both bodies every frame (also after FINISH_DURATION).
	var cx := mid_x
	var cz := mid_z
	if not sub:
		cx = lerpf(winner.x, loser.x, 0.55)  # the downed loser's body reaches further
		cz = lerpf(winner.z, loser.z, 0.55)
	var up := 1.0
	if sub:
		if not GrappleData.is_ground_state(_grapple):
			_fin_up = minf(1.0, _fin_up + _fin_dt / FINISH_RISE_TIME)
		up = smoothstep(0.0, 1.0, _fin_up)
	var open := 1.0 if sub else smoothstep(FINISH_OPEN_FROM, FINISH_OPEN_TO, _finish_t)
	var fov_e := lerpf(FINISH_SUB_FOV, FINISH_KO_FOV, up)
	var tall := lerpf(FINISH_SUB_TALL, lerpf(FINISH_PUSH_TALL, FINISH_KO_TALL, open), up)
	var width := sep + lerpf(FINISH_SUB_BODY, lerpf(FINISH_PUSH_BODY, FINISH_KO_BODY, open), up)
	var tv := tan(deg_to_rad(fov_e) * 0.5)
	var d_end := maxf(FINISH_MIN_DIST, maxf(tall * 0.5 / tv, width * 0.5 / (tv * FINISH_ASPECT)))
	var ly_e := lerpf(FINISH_SUB_LOOK, lerpf(FINISH_PUSH_LOOK, FINISH_KO_LOOK, open), up)
	var h_e := ly_e + d_end * lerpf(FINISH_SUB_PITCH, FINISH_KO_PITCH, up)
	var ang_e := wrapf(_fin_angle0 + _fin_dir * orbit, -PI, PI)
	# Stay inside the cage at the end when there is room; else film over the fence.
	var limit := _ray_limit(cx, cz, sin(ang_e), cos(ang_e))
	var d_fit := d_end
	if limit < d_end and limit >= MIN_INSIDE_DIST:
		d_fit = limit
	_fit_shot(h_e, d_end, ly_e, fov_e, d_fit)
	_d_cx = cx
	_d_cz = cz
	_d_angle = wrapf(_fin_angle0 + _fin_dir * orbit * e, -PI, PI)
	_d_dist = lerpf(_fin_dist0, _d_dist, e)
	_d_h = lerpf(_fin_h0, _d_h, e)
	_d_ly = lerpf(_fin_ly0, _d_ly, e)
	_d_fov = lerpf(_fin_fov0, _d_fov, e)
	_ang_t = GRAPPLE_ANGLE_T
	_ang_max = GRAPPLE_SWING_RATE
	_dist_t = FINISH_DIST_T
	_pos_t = GRAPPLE_POS_T
	_look_t = GRAPPLE_LOOK_T


## Distance along (ux, uz) from (cx, cz) before the octagon radius reaches INSIDE_RADIUS.
static func _ray_limit(cx: float, cz: float, ux: float, uz: float) -> float:
	var t := INF
	for k in 8:
		var ang := k * PI / 4.0
		var nx := sin(ang)
		var nz := cos(ang)
		var un := ux * nx + uz * nz
		if un > 1e-5:
			t = minf(t, (INSIDE_RADIUS - (cx * nx + cz * nz)) / un)
	return maxf(t, 0.0)


# --- input basis --------------------------------------------------------------------------

func _update_basis(rdt: float) -> void:
	var fx := _look.x - _pos.x
	var fz := _look.z - _pos.z
	var l := sqrt(fx * fx + fz * fz)
	if l < 1e-4:
		fx = -_side_x
		fz = -_side_z
	else:
		fx /= l
		fz /= l
	var frozen := _finish_active or (_grapple != &"" and _grapple != &"clinch")
	if not _basis_valid:
		_bf = Vector2(fx, fz)
		_basis_valid = true
		_basis_blending = false
		return
	if frozen:
		_basis_blending = true  # blend back once the fighters are up
		_basis_vel = 0.0
		return
	if _basis_blending:
		var cur := atan2(_bf.x, _bf.y)
		var diff := wrapf(atan2(fx, fz) - cur, -PI, PI)
		if absf(diff) < 0.01 and absf(_basis_vel) < 0.05:
			_basis_blending = false
			_bf = Vector2(fx, fz)
		else:
			# Eases in and out, never faster than BASIS_BLEND_RATE.
			var na := _sd(cur, cur + diff, _basis_vel, BASIS_BLEND_T, rdt)
			_basis_vel = clampf(_spring_v, -BASIS_BLEND_RATE, BASIS_BLEND_RATE)
			na = cur + clampf(na - cur, -BASIS_BLEND_RATE * rdt, BASIS_BLEND_RATE * rdt)
			_bf = Vector2(sin(na), cos(na))
	else:
		_bf = Vector2(fx, fz)


# --- cage ---------------------------------------------------------------------------------

## Octagon "radius" of a ground point: the largest distance along the 8 face normals
## (faces at angles k * PI/4, corners between them, as in Arena).
static func _oct_r(x: float, z: float) -> float:
	var ax := absf(x)
	var az := absf(z)
	return maxf(maxf(ax, az), (ax + az) * 0.70710678)


## Lowest allowed camera height at (x, z): low inside the cage, rising smoothly to clear the
## fence and posts near and outside it.
static func min_height_at(x: float, z: float) -> float:
	var r := _oct_r(x, z)
	var t := clampf((r - INSIDE_RADIUS) / 0.3, 0.0, 1.0)
	t = t * t * (3.0 - 2.0 * t)
	return lerpf(MIN_INSIDE_HEIGHT, FENCE_CLEAR_HEIGHT, t)


## Extra height so the line of sight from p to look clears the fence top (0 when p is inside).
static func _sight_lift(p: Vector3, look: Vector3) -> float:
	var r_out := CAGE_INRADIUS + 0.1
	if _oct_r(p.x, p.z) <= r_out:
		return 0.0
	var look_r := _oct_r(look.x, look.z)
	var fade := clampf((CAGE_INRADIUS - 0.3 - look_r) / 0.5, 0.0, 1.0)
	if fade <= 0.0:
		return 0.0
	# Along the segment the octagon radius is max_i(a_i + b_i s); find where it enters r_out.
	var s_in := 0.0
	var dx := look.x - p.x
	var dz := look.z - p.z
	for k in 8:
		var ang := k * PI / 4.0
		var nx := sin(ang)
		var nz := cos(ang)
		var ai := p.x * nx + p.z * nz
		var bi := dx * nx + dz * nz
		if bi < 0.0 and ai > r_out:
			s_in = maxf(s_in, (ai - r_out) / -bi)
	s_in = clampf(s_in, 0.0, 0.95)
	var need := (FENCE_HEIGHT + SIGHT_CLEARANCE - look.y * s_in) / (1.0 - s_in)
	return clampf(need - p.y, 0.0, MAX_LIFT) * fade


# --- springs ------------------------------------------------------------------------------

## Smooth version of max(0, x) (softness k), so the zoom has no kink at the threshold.
static func _soft_plus(x: float, k: float) -> float:
	return 0.5 * (x + sqrt(x * x + k * k))


## Critically damped spring (Game Programming Gems 4, 1.10). New velocity in _spring_v.
func _sd(cur: float, target: float, vel: float, t: float, dt: float) -> float:
	var omega := 2.0 / maxf(t, 1e-4)
	var x := omega * dt
	var ex := 1.0 / (1.0 + x + 0.48 * x * x + 0.235 * x * x * x)
	var change := cur - target
	var temp := (vel + omega * change) * dt
	_spring_v = (vel - omega * temp) * ex
	return target + (change + temp) * ex


func _sd3(cur: Vector3, target: Vector3, vel: Vector3, t: float, dt: float) -> Vector3:
	var omega := 2.0 / maxf(t, 1e-4)
	var x := omega * dt
	var ex := 1.0 / (1.0 + x + 0.48 * x * x + 0.235 * x * x * x)
	var change := cur - target
	var temp := (vel + change * omega) * dt
	_spring_v3 = (vel - temp * omega) * ex
	return target + (change + temp) * ex
