class_name DownPoses
extends RefCounted
## Full-body knockdown / KO / get-up animation (Phase 3).
##
## A down pose = body-space goals (FighterPose, same space as the standing poses) + a ROOT
## transform for the whole model (pivot = the fighter's simulation position, i.e. where
## the feet were when the fall started). Key poses are interpolated (pose lerp, root
## position lerp, root rotation slerp); the first key of a fall and the last key of the
## get-up are the live standing pose, so there is no pop at either end.
## FighterAnimator then clamps hand/foot goals above the mat and lifts the root so no
## joint (with a body-part radius) goes below y = 0.
##
## Back fall (head knockdown / KO): knees buckle, then the body tips over backwards and lands
## on its back, head ~1.6 m behind the feet, drifting sideways by fall_side.
## Front fall (body / leg knockdown): drops to the knees, then the hands, then rolls onto
## the side (towards fall_side).
## Get-up: back to hands and knees (from the back: sits up and comes forward onto the
## knees), lead foot up, push up, finish exactly in the live fighting stance.

const FALL_TIME := DamageSystem.FALL_TIME
const GETUP_TIME := DamageSystem.GETUP_TIME

var lib: PoseLibrary
var buckle := FighterPose.new()
var lie_back := FighterPose.new()
var lie_back_ko := FighterPose.new()
var kneel := FighterPose.new()
var hands_fall := FighterPose.new()
var side := FighterPose.new()
var getup_hk := FighterPose.new()
var getup_push := FighterPose.new()

var _a := FighterPose.new()
var _b := FighterPose.new()


func build(library: PoseLibrary) -> void:
	lib = library
	var st := lib.stance
	# --- Back fall -----------------------------------------------------------------
	var p := buckle
	p.assign(st)
	_s(p, FighterPose.HIP_POS, Vector3(0.0, 0.64, -0.1))
	_s(p, FighterPose.HIP_ROT, Vector3(-0.3, -0.25, 0.0))
	_s(p, FighterPose.SPINE_ROT, Vector3(-0.15, 0.0, 0.0))
	_s(p, FighterPose.NECK_ROT, Vector3(-0.45, 0.0, 0.0))
	_s(p, FighterPose.HAND_L, Vector3(0.38, 1.2, 0.18))
	_s(p, FighterPose.HAND_R, Vector3(-0.36, 1.15, 0.12))
	_s(p, FighterPose.ELBOW_L, Vector3(1.0, -0.5, -0.3))
	_s(p, FighterPose.ELBOW_R, Vector3(-1.0, -0.5, -0.3))
	_s(p, FighterPose.KNEE_L, Vector3(0.25, 0.0, 1.0))
	_s(p, FighterPose.KNEE_R, Vector3(-0.25, 0.0, 1.0))
	_s(p, FighterPose.FOOT_R_ROT, Vector3(0.0, -0.4, 0.0))
	_s(p, FighterPose.FOOT_R, Vector3(-0.17, PoseLibrary.ANKLE_Y, -0.2))
	_s(p, FighterPose.TOES, Vector3.ZERO)
	_s(p, FighterPose.MISC, Vector3(0.3, 0.0, 0.0))

	p = lie_back
	p.assign(st)
	_s(p, FighterPose.HIP_POS, Vector3(0.0, 0.92, -0.02))
	_s(p, FighterPose.HIP_ROT, Vector3(0.0, 0.0, 0.0))
	_s(p, FighterPose.SPINE_ROT, Vector3(-0.05, 0.0, 0.0))
	_s(p, FighterPose.NECK_ROT, Vector3(0.25, 0.0, 0.0))
	_s(p, FighterPose.CLAV_L, Vector3.ZERO)
	_s(p, FighterPose.CLAV_R, Vector3.ZERO)
	_s(p, FighterPose.HAND_L, Vector3(0.42, 1.12, -0.07))
	_s(p, FighterPose.HAND_R, Vector3(-0.4, 1.18, -0.07))
	_s(p, FighterPose.ELBOW_L, Vector3(1.0, -0.2, 0.15))
	_s(p, FighterPose.ELBOW_R, Vector3(-1.0, -0.2, 0.15))
	_s(p, FighterPose.WRIST_L, Vector3(0.6, 0.0, 0.0))
	_s(p, FighterPose.WRIST_R, Vector3(-0.6, 0.0, 0.0))
	_s(p, FighterPose.FOOT_L, Vector3(0.17, 0.2, -0.05))
	_s(p, FighterPose.FOOT_R, Vector3(-0.2, 0.1, -0.06))
	_s(p, FighterPose.FOOT_L_ROT, Vector3(0.6, 0.4, 0.0))
	_s(p, FighterPose.FOOT_R_ROT, Vector3(0.7, -0.45, 0.0))
	_s(p, FighterPose.KNEE_L, Vector3(0.3, 0.0, 1.0))
	_s(p, FighterPose.KNEE_R, Vector3(-0.4, 0.0, 1.0))
	_s(p, FighterPose.TOES, Vector3.ZERO)
	_s(p, FighterPose.MISC, Vector3(0.35, 0.0, 0.0))

	# KO: arms thrown out loose above the shoulders, head lolled to the side, no gaze.
	p = lie_back_ko
	p.assign(lie_back)
	_s(p, FighterPose.HAND_L, Vector3(0.55, 1.5, -0.07))
	_s(p, FighterPose.HAND_R, Vector3(-0.6, 1.38, -0.07))
	_s(p, FighterPose.ELBOW_L, Vector3(0.6, 1.0, 0.1))
	_s(p, FighterPose.ELBOW_R, Vector3(-0.8, 0.6, 0.1))
	_s(p, FighterPose.WRIST_L, Vector3(1.4, 0.0, 0.0))
	_s(p, FighterPose.WRIST_R, Vector3(-1.4, 0.0, 0.0))
	_s(p, FighterPose.NECK_ROT, Vector3(0.1, 0.5, 0.35))
	_s(p, FighterPose.FOOT_L, Vector3(0.24, 0.1, -0.06))
	_s(p, FighterPose.FOOT_R, Vector3(-0.26, 0.1, -0.06))
	_s(p, FighterPose.FOOT_L_ROT, Vector3(0.8, 0.8, 0.0))
	_s(p, FighterPose.FOOT_R_ROT, Vector3(0.8, -0.9, 0.0))
	_s(p, FighterPose.MISC, Vector3(0.0, 0.0, 0.0))

	# --- Front fall ----------------------------------------------------------------
	p = kneel
	p.assign(st)
	_s(p, FighterPose.HIP_POS, Vector3(0.0, 0.5, -0.08))
	_s(p, FighterPose.HIP_ROT, Vector3(0.15, -0.1, 0.0))
	_s(p, FighterPose.SPINE_ROT, Vector3(0.4, 0.0, 0.0))
	_s(p, FighterPose.NECK_ROT, Vector3(0.35, 0.0, 0.0))
	_s(p, FighterPose.FOOT_L, Vector3(0.14, 0.09, -0.42))
	_s(p, FighterPose.FOOT_R, Vector3(-0.15, 0.09, -0.45))
	_s(p, FighterPose.KNEE_L, Vector3(0.1, -0.7, 1.0))
	_s(p, FighterPose.KNEE_R, Vector3(-0.1, -0.7, 1.0))
	_s(p, FighterPose.FOOT_L_ROT, Vector3(0.9, 0.0, 0.0))
	_s(p, FighterPose.FOOT_R_ROT, Vector3(0.9, 0.0, 0.0))
	_s(p, FighterPose.TOES, Vector3.ZERO)
	_s(p, FighterPose.HAND_L, Vector3(0.2, 0.62, 0.22))
	_s(p, FighterPose.HAND_R, Vector3(-0.2, 0.62, 0.18))
	_s(p, FighterPose.ELBOW_L, Vector3(0.4, -0.3, -1.0))
	_s(p, FighterPose.ELBOW_R, Vector3(-0.4, -0.3, -1.0))
	_s(p, FighterPose.MISC, Vector3(0.3, 1.0, 1.0))

	p = hands_fall
	p.assign(kneel)
	_s(p, FighterPose.HIP_POS, Vector3(0.0, 0.52, -0.12))
	_s(p, FighterPose.HIP_ROT, Vector3(0.9, -0.05, 0.0))
	_s(p, FighterPose.SPINE_ROT, Vector3(0.35, 0.0, 0.0))
	_s(p, FighterPose.NECK_ROT, Vector3(0.6, 0.0, 0.0))
	_s(p, FighterPose.HAND_L, Vector3(0.22, 0.06, 0.5))
	_s(p, FighterPose.HAND_R, Vector3(-0.22, 0.06, 0.48))
	_s(p, FighterPose.ELBOW_L, Vector3(0.3, 0.2, -1.0))
	_s(p, FighterPose.ELBOW_R, Vector3(-0.3, 0.2, -1.0))
	_s(p, FighterPose.WRIST_L, Vector3(0.0, 1.0, 0.0))
	_s(p, FighterPose.WRIST_R, Vector3(0.0, 1.0, 0.0))
	_s(p, FighterPose.MISC, Vector3(0.6, 1.0, 1.0))

	# Lying on the side, curled up (fetal), in body space; the root rolls it over.
	p = side
	p.assign(st)
	_s(p, FighterPose.HIP_POS, Vector3(0.0, 0.9, -0.03))
	_s(p, FighterPose.HIP_ROT, Vector3(0.25, 0.0, 0.0))
	_s(p, FighterPose.SPINE_ROT, Vector3(0.35, 0.0, 0.0))
	_s(p, FighterPose.NECK_ROT, Vector3(0.3, 0.0, 0.0))
	_s(p, FighterPose.CLAV_L, Vector3(0.2, 0.0, 0.0))
	_s(p, FighterPose.CLAV_R, Vector3(0.2, 0.0, 0.0))
	_s(p, FighterPose.FOOT_L, Vector3(0.14, 0.42, 0.12))
	_s(p, FighterPose.FOOT_R, Vector3(-0.1, 0.36, -0.02))
	_s(p, FighterPose.KNEE_L, Vector3(0.1, 0.3, 1.0))
	_s(p, FighterPose.KNEE_R, Vector3(-0.1, 0.3, 1.0))
	_s(p, FighterPose.FOOT_L_ROT, Vector3(0.6, 0.0, 0.0))
	_s(p, FighterPose.FOOT_R_ROT, Vector3(0.6, 0.0, 0.0))
	_s(p, FighterPose.TOES, Vector3.ZERO)
	_s(p, FighterPose.HAND_L, Vector3(0.12, 1.3, 0.36))
	_s(p, FighterPose.HAND_R, Vector3(-0.08, 1.22, 0.34))
	_s(p, FighterPose.ELBOW_L, Vector3(0.3, -1.0, 0.2))
	_s(p, FighterPose.ELBOW_R, Vector3(-0.3, -1.0, 0.2))
	_s(p, FighterPose.MISC, Vector3(0.3, 1.0, 1.0))

	# --- Get-up --------------------------------------------------------------------
	p = getup_hk
	p.assign(hands_fall)
	_s(p, FighterPose.HIP_POS, Vector3(0.0, 0.55, -0.15))
	_s(p, FighterPose.HIP_ROT, Vector3(0.95, -0.2, 0.0))
	_s(p, FighterPose.NECK_ROT, Vector3(0.3, 0.0, 0.0))
	_s(p, FighterPose.HAND_L, Vector3(0.22, 0.06, 0.45))
	_s(p, FighterPose.HAND_R, Vector3(-0.22, 0.06, 0.42))
	_s(p, FighterPose.MISC, Vector3(0.7, 1.0, 1.0))

	p = getup_push
	p.assign(st)
	_s(p, FighterPose.HIP_POS, Vector3(0.0, 0.66, -0.08))
	_s(p, FighterPose.HIP_ROT, Vector3(0.55, -0.35, 0.0))
	_s(p, FighterPose.SPINE_ROT, Vector3(0.3, -0.1, 0.0))
	_s(p, FighterPose.NECK_ROT, Vector3(0.0, 0.0, 0.0))
	# Lead foot planted, rear knee still on the mat.
	_s(p, FighterPose.FOOT_L, Vector3(0.14, PoseLibrary.ANKLE_Y, 0.26))
	_s(p, FighterPose.KNEE_L, Vector3(0.15, 0.0, 1.0))
	_s(p, FighterPose.FOOT_L_ROT, Vector3(0.0, -0.2, 0.0))
	_s(p, FighterPose.FOOT_R, Vector3(-0.16, 0.1, -0.5))
	_s(p, FighterPose.KNEE_R, Vector3(-0.1, -0.8, 1.0))
	_s(p, FighterPose.FOOT_R_ROT, Vector3(0.9, 0.0, 0.0))
	_s(p, FighterPose.TOES, Vector3.ZERO)
	# Lead hand pushes on the knee, rear hand leaves the mat.
	_s(p, FighterPose.HAND_L, Vector3(0.18, 0.58, 0.34))
	_s(p, FighterPose.HAND_R, Vector3(-0.2, 0.75, 0.25))
	_s(p, FighterPose.ELBOW_L, Vector3(0.6, 0.0, -1.0))
	_s(p, FighterPose.ELBOW_R, Vector3(-0.6, -0.5, -1.0))
	_s(p, FighterPose.MISC, Vector3(0.8, 0.0, 1.0))


static func _s(p: FighterPose, ch: int, v: Vector3) -> void:
	p.v[ch] = v


static func _smooth(x: float) -> float:
	if x <= 0.0:
		return 0.0
	if x >= 1.0:
		return 1.0
	return x * x * (3.0 - 2.0 * x)


## Root transform of the back-lying pose (head ~1.6 m behind the feet).
static func back_root(side_amt: float) -> Transform3D:
	return Transform3D(Basis.from_euler(Vector3(-PI * 0.5, side_amt * 0.3, 0.0), EULER_ORDER_YXZ),
			Vector3(side_amt * 0.35, 0.14, 0.0))


## Root transform of lying on the side (sgn +1: on the left side, head to the left).
static func side_root(sgn: float) -> Transform3D:
	return Transform3D(Basis.from_euler(Vector3(0.0, 0.0, -PI * 0.5 * sgn), EULER_ORDER_YXZ),
			Vector3(-0.92 * sgn, 0.26, 0.22))


## Lying pose (end of the fall) into `out`, returns its root transform.
func lying(anim: CombatAnimState, out: FighterPose) -> Transform3D:
	if anim.fall_kind == &"front" and not anim.ko:
		out.assign(side)
		return side_root(1.0 if anim.fall_side >= 0.0 else -1.0)
	out.assign(lie_back_ko if anim.ko else lie_back)
	return back_root(clampf(anim.fall_side, -1.0, 1.0))


## Evaluates the down pose for the current down_state. `standing` is the live standing pose
## (start of the fall / end of the get-up). Writes the body pose into `out` and returns the
## root transform. `t` = animation time (breathing / attempts).
func evaluate(anim: CombatAnimState, standing: FighterPose, out: FighterPose, t: float) -> Transform3D:
	var root := Transform3D.IDENTITY
	var dt := maxf(anim.down_time, 0.0)
	match anim.down_state:
		&"falling":
			var u := clampf(dt / FALL_TIME, 0.0, 1.0)
			var end_root := lying(anim, _b)
			if anim.fall_kind == &"front" and not anim.ko:
				if u < 0.35:
					out.lerp_poses(standing, kneel, _smooth(u / 0.35))
				elif u < 0.65:
					out.lerp_poses(kneel, hands_fall, _smooth((u - 0.35) / 0.3))
				else:
					var v := _smooth((u - 0.65) / 0.35)
					out.lerp_poses(hands_fall, _b, v)
					root = _blend_root(Transform3D.IDENTITY, end_root, v)
			else:
				if u < 0.3:
					out.lerp_poses(standing, buckle, _smooth(u / 0.3))
					root = Transform3D(Basis.from_euler(Vector3(-0.12 * _smooth(u / 0.3), 0, 0)), Vector3.ZERO)
				else:
					# Tipping over backwards accelerates (gravity): ease-in.
					var v := (u - 0.3) / 0.7
					var g := v * v
					out.lerp_poses(buckle, _b, _smooth(v))
					var start := Transform3D(Basis.from_euler(Vector3(-0.12, 0, 0)), Vector3.ZERO)
					root = _blend_root(start, end_root, g)
		&"down":
			root = lying(anim, out)
			_down_life(anim, out, t, dt)
		&"getting_up":
			if anim.ko:
				root = lying(anim, out)
				return root
			var u := clampf(dt / GETUP_TIME, 0.0, 1.0)
			var lie_root := lying(anim, _a)
			if u < 0.4:
				var v := _smooth(u / 0.4)
				out.lerp_poses(_a, getup_hk, v)
				root = _blend_root(lie_root, Transform3D.IDENTITY, v)
			elif u < 0.72:
				out.lerp_poses(getup_hk, getup_push, _smooth((u - 0.4) / 0.32))
			else:
				out.lerp_poses(getup_push, standing, _smooth((u - 0.72) / 0.28))
		_:
			out.assign(standing)
	return root


## Breathing while down, plus small attempts to move when not knocked out.
func _down_life(anim: CombatAnimState, p: FighterPose, t: float, dt: float) -> void:
	var breath := sin(t * TAU * (0.5 if anim.ko else 0.7))
	p.v[FighterPose.SPINE_ROT] += Vector3(breath * 0.03, 0.0, 0.0)
	p.v[FighterPose.CLAV_L] += Vector3(0.0, breath * 0.03, 0.0)
	p.v[FighterPose.CLAV_R] += Vector3(0.0, breath * 0.03, 0.0)
	if anim.ko:
		return
	# Every ~1.8 s: a knee comes up, a hand pushes on the mat, the head lifts.
	var cyc := fmod(dt + 0.6, 1.8)
	var w := 0.0
	if cyc < 0.9:
		w = sin(PI * cyc / 0.9)
		w *= w
	var leg := int((dt + 0.6) / 1.8) % 2
	p.v[FighterPose.FOOT_L + leg] += Vector3(0.0, 0.0, -0.18) * w
	p.v[FighterPose.HAND_R - leg] += Vector3(0.0, -0.05, -0.06) * w
	p.v[FighterPose.NECK_ROT] += Vector3(0.35, 0.1 * (1 - 2 * leg), 0.0) * w
	p.v[FighterPose.SPINE_ROT] += Vector3(0.12, 0.0, 0.0) * w


static func _blend_root(a: Transform3D, b: Transform3D, t: float) -> Transform3D:
	var q := a.basis.get_rotation_quaternion().slerp(b.basis.get_rotation_quaternion(), t)
	return Transform3D(Basis(q), a.origin.lerp(b.origin, t))
