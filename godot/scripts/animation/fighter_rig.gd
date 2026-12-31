class_name FighterRig
extends RefCounted
## Turns a FighterPose (goals in model space) into bone poses on the Quaternius / UE5
## mannequin skeleton: pelvis + spine + neck forward kinematics, gaze stabilisation,
## clavicles, analytic two-bone IK for both arms (shoulder -> elbow -> fist centre) and both
## legs (hip -> knee -> ankle) with pole vectors, wrist and foot orientation, curled fingers.
##
## Works purely from the rest pose, so it does not depend on the bone axis conventions of
## the asset: an IK bone is rotated by the rotation that maps its rest (axis, bend)
## frame onto the solved one. Only Transform3D/Basis/Quaternion value types are used in
## apply(), no allocations.

## Fist (glove) centre in front of the wrist joint, along the hand (m, model scale 1).
const FIST_OFFSET := 0.075

## Spine yaw/pitch/roll distribution over spine_01..03.
const SPINE_W: Array[float] = [0.34, 0.33, 0.33]

var skeleton: Skeleton3D

var b_root := -1
var b_pelvis := -1
var b_spine: PackedInt32Array = []
var b_neck := -1
var b_head := -1
## Per side [0 = left, 1 = right].
var b_clav: PackedInt32Array = [-1, -1]
var b_upper: PackedInt32Array = [-1, -1]
var b_lower: PackedInt32Array = [-1, -1]
var b_hand: PackedInt32Array = [-1, -1]
var b_thigh: PackedInt32Array = [-1, -1]
var b_calf: PackedInt32Array = [-1, -1]
var b_foot: PackedInt32Array = [-1, -1]
var b_ball: PackedInt32Array = [-1, -1]

## Global (model space) rest transforms, indexed by bone.
var rest_g: Array[Transform3D] = []
# Rest-pose constants used every frame by apply() / the FK helpers (filled in setup).
var _c_root_inv := Transform3D()
var _c_spine_off := PackedVector3Array([Vector3.ZERO, Vector3.ZERO, Vector3.ZERO])
var _c_spine_pinv: Array[Basis] = [Basis(), Basis(), Basis()]
var _c_s3_inv := Basis()
var _c_neck_inv := Basis()
var _c_pelvis_inv := Basis()
var _c_neck_off := Vector3.ZERO
var _c_head_off := Vector3.ZERO
var _c_clav_off := PackedVector3Array([Vector3.ZERO, Vector3.ZERO])
var _c_sh_off := PackedVector3Array([Vector3.ZERO, Vector3.ZERO])
var _c_thigh_off := PackedVector3Array([Vector3.ZERO, Vector3.ZERO])

# Limb constants, per side.
var arm_l1 := PackedFloat32Array([0, 0])
var arm_l2 := PackedFloat32Array([0, 0])
var leg_l1 := PackedFloat32Array([0, 0])
var leg_l2 := PackedFloat32Array([0, 0])
## Rest frames of IK bones (columns: axis, bend/pole, cross) transposed = inverse.
var _arm_up0: Array[Basis] = [Basis(), Basis()]
var _arm_lo0: Array[Basis] = [Basis(), Basis()]
var _leg_up0: Array[Basis] = [Basis(), Basis()]
var _leg_lo0: Array[Basis] = [Basis(), Basis()]
var _ball_axis: Array[Vector3] = [Vector3.RIGHT, Vector3.RIGHT]

## Resulting model-space points of the last apply() (for tests, gloves and debugging).
var fist_pos: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var ankle_pos: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var head_pos := Vector3.ZERO
var pelvis_pos := Vector3.ZERO
var elbow_pos: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var wrist_pos: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var knee_pos: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var chest_xf := Transform3D.IDENTITY
## More outputs of the last apply() for the body collision model (BodyCollision):
## shoulder / hip joints, neck joint, toe tips, the pelvis and head delta rotations (model
## axes, relative to the rest pose) and the chest "carry" transform that maps the pose's
## hand goals / elbow poles to model space.
var shoulder_pos: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var hip_joint_pos: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var toe_pos: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var neck_pos := Vector3.ZERO
var pelvis_basis := Basis.IDENTITY
var head_basis := Basis.IDENTITY
var carry_xf := Transform3D.IDENTITY
## Render-side correction (BodyCollision): extra head rotation in model axes, applied on
## top of the gaze. Identity except during BodyCollision's re-apply.
var head_push := Quaternion.IDENTITY
## Floor settings of the last apply() (reapply() repeats them).
var _applied_floor_on := false
var _applied_floor_plane := Plane(Vector3.UP, 0.0)
## Optional floor (model space, set by the animator while a fighter is down): feet are pitched
## about the ankle so the toe tips stay at least FLOOR_TOE_MARGIN above it.
var floor_on := false
var floor_plane := Plane(Vector3.UP, 0.0)
const FLOOR_TOE_MARGIN := 0.012
var _toe_local: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]

# Scratch globals of the last apply (rotation part = global basis incl. rest).
var _g_pelvis := Transform3D.IDENTITY
var _g_s3 := Transform3D.IDENTITY
# Delta transforms (model axes) of the pelvis, spine_02 and the neck, for body_points().
var _d_pelvis := Basis.IDENTITY
var _d_s2 := Transform3D.IDENTITY
var _d_neck := Basis.IDENTITY


func setup(skel: Skeleton3D) -> void:
	skeleton = skel
	b_root = _bone("root")
	b_pelvis = _bone("pelvis")
	b_spine = PackedInt32Array([_bone("spine_01"), _bone("spine_02"), _bone("spine_03")])
	b_neck = _bone("neck_01")
	b_head = _bone("Head")
	var sfx := ["_l", "_r"]
	for s in 2:
		b_clav[s] = _bone("clavicle" + sfx[s])
		b_upper[s] = _bone("upperarm" + sfx[s])
		b_lower[s] = _bone("lowerarm" + sfx[s])
		b_hand[s] = _bone("hand" + sfx[s])
		b_thigh[s] = _bone("thigh" + sfx[s])
		b_calf[s] = _bone("calf" + sfx[s])
		b_foot[s] = _bone("foot" + sfx[s])
		b_ball[s] = _bone("ball" + sfx[s])
	skeleton.reset_bone_poses()
	rest_g.resize(skeleton.get_bone_count())
	# Computed from the local rests: calling Skeleton3D.get_bone_global_rest() in Godot 4.8
	# leaves the skeleton unable to refresh global poses on later pose changes.
	var done := PackedByteArray()
	done.resize(skeleton.get_bone_count())
	for i in skeleton.get_bone_count():
		_rest_global(i, done)
	for s in 2:
		var sh := rest_g[b_upper[s]].origin
		var el := rest_g[b_lower[s]].origin
		var wr := rest_g[b_hand[s]].origin
		arm_l1[s] = sh.distance_to(el)
		arm_l2[s] = el.distance_to(wr) + FIST_OFFSET
		# T-pose: the elbow points backwards (-Z).
		var a0 := (el - sh).normalized()
		var c0 := (wr - el).normalized()
		var p0 := _ortho(Vector3(0, 0, -1), a0)
		_arm_up0[s] = _frame(a0, p0).transposed()
		var n0 := a0.cross(p0).normalized()
		_arm_lo0[s] = _frame(c0, n0).transposed()
		var hp := rest_g[b_thigh[s]].origin
		var kn := rest_g[b_calf[s]].origin
		var an := rest_g[b_foot[s]].origin
		leg_l1[s] = hp.distance_to(kn)
		leg_l2[s] = kn.distance_to(an)
		var la0 := (kn - hp).normalized()
		var lc0 := (an - kn).normalized()
		# The knee points forward (+Z).
		var lp0 := _ortho(Vector3(0, 0, 1), la0)
		_leg_up0[s] = _frame(la0, lp0).transposed()
		var ln0 := la0.cross(lp0).normalized()
		_leg_lo0[s] = _frame(lc0, ln0).transposed()
		_ball_axis[s] = rest_g[b_ball[s]].basis.inverse() * Vector3.RIGHT
		var leaf := skeleton.find_bone("ball_leaf" + ("_l" if s == 0 else "_r"))
		var tip := rest_g[leaf].origin if leaf >= 0 else rest_g[b_ball[s]].origin + Vector3(0, 0, 0.06)
		_toe_local[s] = rest_g[b_foot[s]].basis.inverse() * (tip - an)
	_cache_rests()
	_curl_fingers()


func _bone(n: String) -> int:
	var i := skeleton.find_bone(n)
	assert(i >= 0, "bone missing: " + n)
	return i


static func _ortho(v: Vector3, axis: Vector3) -> Vector3:
	return (v - axis * axis.dot(v)).normalized()


## Orthonormal basis with columns (axis, bend, axis x bend).
static func _frame(axis: Vector3, bend: Vector3) -> Basis:
	return Basis(axis, bend, axis.cross(bend))


## Fingers curled into a fist (static; the gloves cover them).
func _curl_fingers() -> void:
	var names := ["index", "middle", "ring", "pinky"]
	var sfx := ["_l", "_r"]
	for s in 2:
		# Fingers curl towards the palm: in the T-pose the palms face down, so the curl is a
		# rotation about model Z (sign mirrors per side).
		var axis := Vector3(0, 0, -1.0 if s == 0 else 1.0)
		for f: String in names:
			var angles := [1.35, 1.5, 1.1]
			for k in 3:
				var b := skeleton.find_bone("%s_%02d%s" % [f, k + 1, sfx[s]])
				if b < 0:
					continue
				_rotate_rest_local(b, axis, angles[k])
		var t1 := skeleton.find_bone("thumb_01" + sfx[s])
		var t2 := skeleton.find_bone("thumb_02" + sfx[s])
		if t1 >= 0:
			_rotate_rest_local(t1, axis, 0.5)
			# The glove models the thumb; collapse the finger part of the thumb into it.
			skeleton.set_bone_pose_scale(t2, Vector3.ONE * 0.05)


## Rotates a bone's local rest rotation about a MODEL-space axis (evaluated at rest).
func _rotate_rest_local(b: int, model_axis: Vector3, angle: float) -> void:
	var local_axis := (rest_g[b].basis.inverse() * model_axis).normalized()
	var rl := skeleton.get_bone_rest(b).basis
	skeleton.set_bone_pose_rotation(b, (rl * Basis(local_axis, angle)).get_rotation_quaternion())


## Chest (spine_03) delta transform for given torso channels: basis = accumulated delta
## rotation Q (model axes), origin = spine_03 joint position.
func fk_chest(hip_pos: Vector3, hip_rot: Vector3, spine_rot: Vector3) -> Transform3D:
	var q := Basis.from_euler(hip_rot, EULER_ORDER_YXZ)
	pelvis_basis = q
	var o := hip_pos
	var prev := b_pelvis
	for i in 3:
		var b := b_spine[i]
		o += q * (_c_spine_off[i])
		q = q * Basis.from_euler(spine_rot * SPINE_W[i], EULER_ORDER_YXZ)
		prev = b
	return Transform3D(q, o)


## Model-space position of the shoulder (upperarm joint, side 0 = left) for a pose.
func fk_shoulder(p: FighterPose, side: int) -> Vector3:
	return fk_shoulder_at(fk_chest(p.v[FighterPose.HIP_POS], p.v[FighterPose.HIP_ROT], p.v[FighterPose.SPINE_ROT]),
			p.v[FighterPose.CLAV_L + side], side)


## The same for a chest transform (fk_chest) and clavicle channel.
func fk_shoulder_at(ch: Transform3D, clav: Vector3, side: int) -> Vector3:
	return ch.origin + ch.basis * _c_clav_off[side] + (ch.basis * _clav_basis(clav, side)) * _c_sh_off[side]


## Model-space position of the hip joint (thigh) for a pose.
func fk_hip(p: FighterPose, side: int) -> Vector3:
	return fk_hip_at(p.v[FighterPose.HIP_POS], p.v[FighterPose.HIP_ROT], side)


func fk_hip_at(hip_pos: Vector3, hip_rot: Vector3, side: int) -> Vector3:
	return hip_pos + Basis.from_euler(hip_rot, EULER_ORDER_YXZ) * _c_thigh_off[side]


## Model-space head centre (between the eyes, slightly back) for a pose without gaze effects.
func fk_head(p: FighterPose) -> Vector3:
	var ch := fk_chest(p.v[FighterPose.HIP_POS], p.v[FighterPose.HIP_ROT], p.v[FighterPose.SPINE_ROT])
	var n := ch.origin + ch.basis * _c_neck_off
	return n + _c_head_off + Vector3(0, 0.08, 0.02)


static func _clav_basis(c: Vector3, side: int) -> Basis:
	var sgn := 1.0 if side == 0 else -1.0
	return Basis.from_euler(Vector3(0.0, -c.x * sgn, c.y * sgn), EULER_ORDER_YXZ)


func max_arm_reach(side: int) -> float:
	return arm_l1[side] + arm_l2[side]


func max_leg_reach(side: int) -> float:
	return leg_l1[side] + leg_l2[side]


## Direction (unit) from the knee to the ankle of a leg that reaches `way` from its hip joint,
## the knee towards `pole` (the two-bone solution of _solve_limb).
func fk_shin(way: Vector3, pole: Vector3, side: int) -> Vector3:
	var l1 := leg_l1[side]
	var l2 := leg_l2[side]
	var d := clampf(way.length(), absf(l1 - l2) + 1e-3, (l1 + l2) * 0.9995)
	var u := way.normalized()
	var v := (pole - u * u.dot(pole)).normalized()
	var c := clampf((l1 * l1 + d * d - l2 * l2) / (2.0 * l1 * d), -1.0, 1.0)
	return (u * d - (u * c + v * sqrt(1.0 - c * c)) * l1).normalized()


## The same for the arm: direction of the forearm for a hand goal `way` from the shoulder.
func fk_fore(way: Vector3, pole: Vector3, side: int) -> Vector3:
	var l1 := arm_l1[side]
	var l2 := arm_l2[side]
	var d := clampf(way.length(), absf(l1 - l2) + 1e-3, (l1 + l2) * 0.9995)
	var u := way.normalized()
	var v := (pole - u * u.dot(pole)).normalized()
	var c := clampf((l1 * l1 + d * d - l2 * l2) / (2.0 * l1 * d), -1.0, 1.0)
	return (u * d - (u * c + v * sqrt(1.0 - c * c)) * l1).normalized()


## Hurt-volume points (HurtProxy.P_*, HurtProxy.REST_POINTS on their bones) of the last
## apply(), model space: the body as it is drawn, for the opponent's strikes (StrikeContact).
func body_points(out: PackedVector3Array) -> void:
	out.resize(HurtProxy.COUNT)
	for i: int in [HurtProxy.P_HEAD_A, HurtProxy.P_HEAD_B, HurtProxy.P_NECK_B]:
		out[i] = head_pos + head_basis * (HurtProxy.REST_POINTS[i] - rest_g[b_head].origin)
	out[HurtProxy.P_NECK_A] = neck_pos + _d_neck * (HurtProxy.REST_POINTS[HurtProxy.P_NECK_A] - rest_g[b_neck].origin)
	for i: int in [HurtProxy.P_CHEST_L, HurtProxy.P_CHEST_R]:
		out[i] = chest_xf * (HurtProxy.REST_POINTS[i] - rest_g[b_spine[2]].origin)
	out[HurtProxy.P_ABD_A] = pelvis_pos + _d_pelvis * (HurtProxy.REST_POINTS[HurtProxy.P_ABD_A] - rest_g[b_pelvis].origin)
	out[HurtProxy.P_ABD_B] = _d_s2 * (HurtProxy.REST_POINTS[HurtProxy.P_ABD_B] - rest_g[b_spine[1]].origin)
	for s in 2:
		var o := s * 3
		out[HurtProxy.P_HIP_L + o] = hip_joint_pos[s]
		out[HurtProxy.P_KNEE_L + o] = knee_pos[s]
		out[HurtProxy.P_ANKLE_L + o] = ankle_pos[s]
		out[HurtProxy.P_SH_L + o] = shoulder_pos[s]
		out[HurtProxy.P_EL_L + o] = elbow_pos[s]
		out[HurtProxy.P_FIST_L + o] = fist_pos[s]


## Applies the pose to the skeleton.
func apply(p: FighterPose) -> void:
	_applied_floor_on = floor_on
	_applied_floor_plane = floor_plane
	var sk := skeleton
	var hip_pos: Vector3 = p.v[FighterPose.HIP_POS]
	var hip_rot: Vector3 = p.v[FighterPose.HIP_ROT]
	var spine_rot: Vector3 = p.v[FighterPose.SPINE_ROT]
	var ref_chest := fk_chest(hip_pos, hip_rot, spine_rot)
	hip_pos += p.v[FighterPose.ADD_HIP_POS]
	hip_rot += p.v[FighterPose.ADD_HIP_ROT]
	spine_rot += p.v[FighterPose.ADD_SPINE_ROT]

	# Pelvis.
	var q := Basis.from_euler(hip_rot, EULER_ORDER_YXZ)
	_g_pelvis = Transform3D(q * rest_g[b_pelvis].basis, hip_pos)
	_d_pelvis = q
	pelvis_pos = hip_pos
	var local_pelvis := _c_root_inv * _g_pelvis
	sk.set_bone_pose_position(b_pelvis, local_pelvis.origin)
	sk.set_bone_pose_rotation(b_pelvis, local_pelvis.basis.get_rotation_quaternion())

	# Spine.
	var o := hip_pos
	var prev := b_pelvis
	for i in 3:
		var b := b_spine[i]
		o += q * (_c_spine_off[i])
		var e := Basis.from_euler(spine_rot * SPINE_W[i], EULER_ORDER_YXZ)
		q = q * e
		sk.set_bone_pose_rotation(b, (_c_spine_pinv[i] * e * rest_g[b].basis).get_rotation_quaternion())
		prev = b
		if i == 1:
			_d_s2 = Transform3D(q, o)
	chest_xf = Transform3D(q, o)
	var s3 := b_spine[2]
	_g_s3 = Transform3D(q * rest_g[s3].basis, o)
	# Hands/elbows ride with the chest's additive motion.
	var carry := chest_xf * ref_chest.affine_inverse()
	carry_xf = carry

	# Neck + head: stabilise the gaze towards model forward, plus extra rotation.
	var gaze := clampf(p.v[FighterPose.MISC].x, 0.0, 1.0)
	var q_chest := q.get_rotation_quaternion()
	var q_des := q_chest.slerp(Quaternion.from_euler(p.v[FighterPose.NECK_ROT]), gaze)
	q_des = head_push * q_des
	head_basis = Basis(q_des)
	var e_tot := q_chest.inverse() * q_des
	var e_neck := Quaternion.IDENTITY.slerp(e_tot, 0.45)
	var e_head := e_neck.inverse() * e_tot
	var bn := Basis(e_neck)
	sk.set_bone_pose_rotation(b_neck, (_c_s3_inv * bn * rest_g[b_neck].basis).get_rotation_quaternion())
	sk.set_bone_pose_rotation(b_head, (_c_neck_inv * Basis(e_head) * rest_g[b_head].basis).get_rotation_quaternion())
	var neck_o := o + q * _c_neck_off
	neck_pos = neck_o
	_d_neck = q * bn
	head_pos = neck_o + _d_neck * _c_head_off

	# Arms.
	for s in 2:
		var cb := b_clav[s]
		var ec := _clav_basis(p.v[FighterPose.CLAV_L + s], s)
		sk.set_bone_pose_rotation(cb, (_c_s3_inv * ec * rest_g[cb].basis).get_rotation_quaternion())
		var qc := q * ec
		var g_clav_b := qc * rest_g[cb].basis
		var c_o := o + q * _c_clav_off[s]
		var sh := c_o + qc * _c_sh_off[s]
		shoulder_pos[s] = sh
		var target: Vector3 = carry * p.v[FighterPose.HAND_L + s]
		var pole: Vector3 = carry.basis * p.v[FighterPose.ELBOW_L + s]
		_solve_limb(sh, target, pole, arm_l1[s], arm_l2[s], s, true, g_clav_b,
				p.v[FighterPose.WRIST_L + s], 0.0)

	# Legs.
	for s in 2:
		var hp := hip_pos + (_g_pelvis.basis * _c_pelvis_inv) * _c_thigh_off[s]
		hip_joint_pos[s] = hp
		_solve_limb(hp, p.v[FighterPose.FOOT_L + s], p.v[FighterPose.KNEE_L + s], leg_l1[s], leg_l2[s], s,
				false, _g_pelvis.basis, p.v[FighterPose.FOOT_L_ROT + s],
				p.v[FighterPose.MISC].y if s == 0 else p.v[FighterPose.MISC].z)
		var toes: float = p.v[FighterPose.TOES].x if s == 0 else p.v[FighterPose.TOES].y
		var bb := b_ball[s]
		sk.set_bone_pose_rotation(bb, (sk.get_bone_rest(bb).basis * Basis(_ball_axis[s], toes)).get_rotation_quaternion())


## Two-bone IK. `parent_b` = global basis of the upper bone's parent. For arms `extra` is the
## wrist (twist, flex, deviation); for legs it is the planted foot euler, `follow` blends to
## a foot that follows the shin (kicks).
func _solve_limb(root: Vector3, target: Vector3, pole_dir: Vector3, l1: float, l2: float, s: int,
		arm: bool, parent_b: Basis, extra: Vector3, follow: float) -> void:
	var sk := skeleton
	var b_up := b_upper[s] if arm else b_thigh[s]
	var b_lo := b_lower[s] if arm else b_calf[s]
	var b_end := b_hand[s] if arm else b_foot[s]
	var to := target - root
	var d := to.length()
	var u := to / maxf(d, 1e-5)
	d = clampf(d, absf(l1 - l2) + 1e-3, (l1 + l2) * 0.9995)
	var v := pole_dir - u * u.dot(pole_dir)
	if v.length_squared() < 1e-8:
		var fb := Vector3(0, 0, -1) if arm else Vector3(0, 0, 1)
		v = fb - u * u.dot(fb)
	v = v.normalized()
	var cos_a := clampf((l1 * l1 + d * d - l2 * l2) / (2.0 * l1 * d), -1.0, 1.0)
	var sin_a := sqrt(1.0 - cos_a * cos_a)
	var elbow := root + (u * cos_a + v * sin_a) * l1
	var end := root + u * d
	var a := (elbow - root) / l1
	# The outer side of the joint, in the plane of the limb: `a` turned on by 90 degrees. (Not
	# `v` made orthogonal to `a`: with the hand so close to the shoulder that the upper arm
	# points away from it, that is the inner side, and the whole arm turned over by 180 degrees
	# from one frame to the next.)
	var p := v * cos_a - u * sin_a
	var c := (end - elbow).normalized()
	var n := a.cross(p).normalized()
	var up0 := _arm_up0[s] if arm else _leg_up0[s]
	var lo0 := _arm_lo0[s] if arm else _leg_lo0[s]
	var g_up := _frame(a, p) * up0 * rest_g[b_up].basis
	var lo_delta := _frame(c, n) * lo0
	var g_lo := lo_delta * rest_g[b_lo].basis
	sk.set_bone_pose_rotation(b_up, (parent_b.inverse() * g_up).get_rotation_quaternion())
	sk.set_bone_pose_rotation(b_lo, (g_up.inverse() * g_lo).get_rotation_quaternion())
	var g_end: Basis
	if arm:
		g_end = Basis(c, extra.x) * Basis(n, extra.y) * lo_delta * rest_g[b_end].basis
		fist_pos[s] = end
		elbow_pos[s] = elbow
		wrist_pos[s] = end - c * FIST_OFFSET
	else:
		var planted := Basis.from_euler(extra, EULER_ORDER_YXZ) * rest_g[b_end].basis
		if follow > 0.001:
			# Pointed (kicking) foot: extra.x bends it about the knee axis, extra.z twists it
			# about the shin (turns the instep / shin to the target).
			var pointed := Basis(c, extra.z) * Basis(n, -extra.x) * lo_delta * rest_g[b_end].basis
			g_end = Basis(planted.get_rotation_quaternion().slerp(pointed.get_rotation_quaternion(), clampf(follow, 0.0, 1.0)))
		else:
			g_end = planted
		if floor_on:
			g_end = _keep_toes_up(end, g_end, s)
		ankle_pos[s] = end
		toe_pos[s] = end + g_end * _toe_local[s]
		knee_pos[s] = elbow
	sk.set_bone_pose_rotation(b_end, (g_lo.inverse() * g_end).get_rotation_quaternion())


func _rest_global(b: int, done: PackedByteArray) -> Transform3D:
	if done[b] == 1:
		return rest_g[b]
	var parent := skeleton.get_bone_parent(b)
	var r := skeleton.get_bone_rest(b)
	rest_g[b] = r if parent < 0 else _rest_global(parent, done) * r
	done[b] = 1
	return rest_g[b]


## Pitches the foot about the ankle so its toe tip stays above the floor plane.
func _keep_toes_up(ankle: Vector3, g_end: Basis, s: int) -> Basis:
	var r := g_end * _toe_local[s]
	var len := r.length()
	var n := floor_plane.normal
	var tip_h := floor_plane.distance_to(ankle + r)
	if tip_h >= FLOOR_TOE_MARGIN or len < 1e-4:
		return g_end
	var axis := r.cross(n)
	if axis.length_squared() < 1e-10:
		return g_end
	axis = axis.normalized()
	var e := asin(clampf(r.dot(n) / len, -1.0, 1.0))
	var e_t := asin(clampf((FLOOR_TOE_MARGIN - floor_plane.distance_to(ankle)) / len, -1.0, 1.0))
	return Basis(axis, e_t - e) * g_end


## Rest-pose constants of apply() / the FK helpers (they never change after setup).
func _cache_rests() -> void:
	_c_root_inv = rest_g[b_root].affine_inverse()
	var prev := b_pelvis
	for i in 3:
		var b := b_spine[i]
		_c_spine_off[i] = rest_g[b].origin - rest_g[prev].origin
		_c_spine_pinv[i] = rest_g[prev].basis.inverse()
		prev = b
	var s3 := b_spine[2]
	_c_s3_inv = rest_g[s3].basis.inverse()
	_c_neck_inv = rest_g[b_neck].basis.inverse()
	_c_pelvis_inv = rest_g[b_pelvis].basis.inverse()
	_c_neck_off = rest_g[b_neck].origin - rest_g[s3].origin
	_c_head_off = rest_g[b_head].origin - rest_g[b_neck].origin
	for s in 2:
		_c_clav_off[s] = rest_g[b_clav[s]].origin - rest_g[s3].origin
		_c_sh_off[s] = rest_g[b_upper[s]].origin - rest_g[b_clav[s]].origin
		_c_thigh_off[s] = rest_g[b_thigh[s]].origin - rest_g[b_pelvis].origin


## Applies `p` again with the floor settings of the last apply() (BodyCollision re-solves
## the IK after moving goals; the animator's floor state is gone by then).
func reapply(p: FighterPose) -> void:
	floor_on = _applied_floor_on
	floor_plane = _applied_floor_plane
	apply(p)
	floor_on = false
