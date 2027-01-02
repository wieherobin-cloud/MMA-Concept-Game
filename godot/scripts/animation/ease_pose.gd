class_name EasePose
extends RefCounted
## At ease (CombatAnimState.at_ease, render only): the fight is not on, between the bell and the
## next round and after the last bell. He stands upright on both feet, the arms hang and swing
## against the legs as he walks; once he has stood for a moment the hands go to the hips. The
## legs are walked by FighterAnimator (_locomotion, `_loose`).

## Way of the hanging fist from the shoulder (left side, model units) and its elbow.
const HANG := Vector3(0.085, -0.535, 0.05)
const HANG_ELBOW := Vector3(0.35, 0.0, -1.0)
## Swing of an arm (rad) per metre the other foot is ahead, how much more it swings forward than
## back, and how far the elbow bends on the way forward (share of the arm's length).
const SWING := 0.85
const SWING_FORWARD := 1.15
const SWING_BEND := 0.07
## Hand on the hip, from the hip joint (left side): thumb back, fingers forward.
const HIP_HAND := Vector3(0.11, 0.11, -0.01)

var pose := FighterPose.new()
var rig: FighterRig


func build(lib: PoseLibrary) -> void:
	rig = lib.rig
	pose.assign(lib.stance)
	var v := pose.v
	v[FighterPose.HIP_POS] = Vector3(0.0, 0.945, -0.035)
	v[FighterPose.HIP_ROT] = Vector3(0.03, 0.0, 0.0)
	v[FighterPose.SPINE_ROT] = Vector3(0.07, 0.0, 0.0)
	v[FighterPose.NECK_ROT] = Vector3(0.1, 0.0, 0.0)
	v[FighterPose.TOES] = Vector3.ZERO
	var y := PoseLibrary.ANKLE_Y
	for s in 2:
		var sg := 1.0 if s == 0 else -1.0
		v[FighterPose.CLAV_L + s] = Vector3(0.05, -0.02, 0.0)
		v[FighterPose.FOOT_L + s] = Vector3(0.105 * sg, y, -0.08 + 0.025 * sg)
		v[FighterPose.FOOT_L_ROT + s] = Vector3(0.0, 0.16 * sg, 0.0)
		v[FighterPose.KNEE_L + s] = Vector3(0.12 * sg, 0.0, 1.0)
		v[FighterPose.ELBOW_L + s] = Vector3(HANG_ELBOW.x * sg, HANG_ELBOW.y, HANG_ELBOW.z).normalized()
		v[FighterPose.WRIST_L + s] = Vector3.ZERO
	pose.v = v
	for s in 2:
		pose.v[FighterPose.HAND_L + s] = rig.fk_shoulder(pose, s) + _hang(s, 0.0)


static func _hang(s: int, angle: float) -> Vector3:
	var sg := 1.0 if s == 0 else -1.0
	var at := Vector3(HANG.x * sg, HANG.y, HANG.z) * (1.0 - SWING_BEND * clampf(angle / 0.4, 0.0, 1.0))
	return Basis(Vector3.RIGHT, -angle) * at


## Everything but the arms, `w` of the way from `stance`. The feet stand where they belong at
## once (`feet`): FighterAnimator lets them step there.
func body(p: FighterPose, stance: FighterPose, w: float, feet: FighterPose) -> void:
	p.lerp_poses(stance, pose, w)
	for ch: int in [FighterPose.FOOT_L, FighterPose.FOOT_R]:
		var at: Vector3 = p.v[ch]
		var to: Vector3 = feet.v[ch]
		p.v[ch] = Vector3(to.x, at.y, to.z)
	for ch: int in [FighterPose.HAND_L, FighterPose.HAND_R, FighterPose.ELBOW_L, FighterPose.ELBOW_R]:
		p.v[ch] = stance.v[ch]


## The arms, `w` of the way from where they are: the hand goes round the shoulder, not straight
## through the body. `ahead` = how far the left foot is in front of the right one (m), `hips` =
## how much of each hand is on the hip.
func arms(p: FighterPose, w: float, ahead: float, hips: Vector2) -> void:
	for s in 2:
		var sg := 1.0 if s == 0 else -1.0
		var sh := rig.fk_shoulder(p, s)
		var angle := -ahead * sg * SWING
		if angle > 0.0:
			angle *= SWING_FORWARD
		var ch := FighterPose.HAND_L + s
		var from: Vector3 = p.v[ch] - sh
		var to := _hang(s, angle)
		var lf := maxf(from.length(), 0.01)
		var lt := to.length()
		var hand := sh + (from / lf).slerp(to / lt, w) * lerpf(lf, lt, w)
		var pole: Vector3 = (p.v[FighterPose.ELBOW_L + s] as Vector3).normalized().slerp(
				pose.v[FighterPose.ELBOW_L + s] as Vector3, w)
		var h := (hips.x if s == 0 else hips.y) * w
		if h > 0.0:
			var on_hip := rig.fk_hip(p, s) + Vector3(HIP_HAND.x * sg, HIP_HAND.y, HIP_HAND.z)
			# Round the hip bone, not through it.
			hand = hand.lerp(on_hip, h) + Vector3(0.05 * sg * sin(PI * h), 0.0, 0.0)
			pole = pole.lerp(Vector3(sg, 0.0, -0.45).normalized(), h)
			p.v[FighterPose.WRIST_L + s] = (p.v[FighterPose.WRIST_L + s] as Vector3).lerp(Vector3(-0.5 * sg, 0.0, 0.0), h)
		p.v[ch] = hand
		p.v[FighterPose.ELBOW_L + s] = pole
