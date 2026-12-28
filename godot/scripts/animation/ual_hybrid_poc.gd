class_name UalHybridPoc
extends RefCounted
## Proof of concept for the clip + procedural hybrid (docs/ual1_hybrid_plan.md).
##
## Two routes, both per frame and without touching FighterAnimator:
##
## A. Bone route (`ik_override_hand`): UalClipSampler has written the clip's bone poses;
##    one arm is then re-solved with FighterRig's own analytic two-bone IK so the fist hits
##    a procedural target (guard / jab), shoulder and clavicle still from the clip.
##
## B. Goal route (`extract_goals`): the sampled clip pose is converted into a FighterPose
##    (pelvis, spine, neck, clavicles, fist / ankle goals, elbow / knee poles, foot
##    rotations, toes). Procedural deltas are added to that pose like to lib.stance today,
##    and FighterRig.apply() solves it: base clip -> procedural deltas -> IK -> floor clamp.
##    This is the route the plan recommends, because FighterPose stays the only currency.
##
## Works in skeleton (= model, scale 1) space, like FighterRig. Allocation free after setup.

var rig: FighterRig
var skeleton: Skeleton3D
## Global bone poses of the last `refresh_globals()`.
var g: Array[Transform3D] = []
var _order := PackedInt32Array()


func setup(r: FighterRig) -> void:
	rig = r
	skeleton = r.skeleton
	g.resize(skeleton.get_bone_count())
	# Parents before children (Godot already stores bones that way; keep it explicit).
	_order.resize(0)
	var done := PackedByteArray()
	done.resize(skeleton.get_bone_count())
	for i in skeleton.get_bone_count():
		_push(i, done)


func _push(b: int, done: PackedByteArray) -> void:
	if done[b] == 1:
		return
	var p := skeleton.get_bone_parent(b)
	if p >= 0:
		_push(p, done)
	_order.append(b)
	done[b] = 1


## Global (skeleton space) bone poses from the current local poses. Computed by hand, not
## with Skeleton3D.get_bone_global_pose(), so it works on a skeleton outside the tree and
## never forces a skeleton update mid-frame.
func refresh_globals() -> void:
	var sk := skeleton
	for b in _order:
		var t := Transform3D(Basis(sk.get_bone_pose_rotation(b)).scaled(sk.get_bone_pose_scale(b)),
				sk.get_bone_pose_position(b))
		var p := sk.get_bone_parent(b)
		g[b] = t if p < 0 else g[p] * t


## Model-space rotation of bone b away from its rest (D = G * R^-1).
func _delta(b: int) -> Basis:
	return (g[b].basis.orthonormalized() * rig.rest_g[b].basis.orthonormalized().inverse()).orthonormalized()


# -----------------------------------------------------------------------------
# A. Bone route: IK override for one hand on top of a sampled clip
# -----------------------------------------------------------------------------

## Re-solves arm `side` (0 = left) so the fist centre reaches `target` (model space), with
## the elbow pole blended between the clip's elbow and `pole_hint`. `w` blends the IK
## result over the clip pose (0 = clip, 1 = IK). Call after UalClipSampler.sample().
func ik_override_hand(side: int, target: Vector3, pole_hint: Vector3, w: float,
		wrist := Vector3.ZERO) -> void:
	refresh_globals()
	var cb := rig.b_clav[side]
	var sh := g[rig.b_upper[side]].origin
	var clip_fist := fist_of(side)
	var clip_pole := g[rig.b_lower[side]].origin - sh
	var tgt := clip_fist.lerp(target, clampf(w, 0.0, 1.0))
	var pole := clip_pole.normalized().lerp(pole_hint.normalized(), clampf(w, 0.0, 1.0))
	rig._solve_limb(sh, tgt, pole, rig.arm_l1[side], rig.arm_l2[side], side, true,
			g[cb].basis.orthonormalized(), wrist, 0.0)


# -----------------------------------------------------------------------------
# B. Goal route: sampled clip -> FighterPose
# -----------------------------------------------------------------------------

## Converts the skeleton's current (clip) pose into FighterPose goals. ADD_* channels are
## zeroed (the clip already contains the bob); MISC.x = 1 (the neck channel is the clip's
## absolute head rotation); feet are planted-absolute (MISC.y/z = 0).
func extract_goals(out: FighterPose) -> void:
	refresh_globals()
	var v := out.v
	var d_pelvis := _delta(rig.b_pelvis)
	var d_chest := _delta(rig.b_spine[2])
	v[FighterPose.HIP_POS] = g[rig.b_pelvis].origin
	v[FighterPose.HIP_ROT] = d_pelvis.get_euler(EULER_ORDER_YXZ)
	v[FighterPose.SPINE_ROT] = (d_pelvis.inverse() * d_chest).get_euler(EULER_ORDER_YXZ)
	v[FighterPose.NECK_ROT] = _delta(rig.b_head).get_euler(EULER_ORDER_YXZ)
	v[FighterPose.ADD_HIP_POS] = Vector3.ZERO
	v[FighterPose.ADD_HIP_ROT] = Vector3.ZERO
	v[FighterPose.ADD_SPINE_ROT] = Vector3.ZERO
	var toes := Vector3.ZERO
	for s in 2:
		var sgn := 1.0 if s == 0 else -1.0
		# Clavicle relative to the chest: Basis.from_euler((0, -c.x*sgn, c.y*sgn)).
		var e := (d_chest.inverse() * _delta(rig.b_clav[s])).get_euler(EULER_ORDER_YXZ)
		v[FighterPose.CLAV_L + s] = Vector3(-e.y * sgn, e.z * sgn, 0.0)
		# Arm.
		var sh := g[rig.b_upper[s]].origin
		var el := g[rig.b_lower[s]].origin
		var fist := fist_of(s)
		v[FighterPose.HAND_L + s] = fist
		v[FighterPose.ELBOW_L + s] = _pole(sh, el, fist)
		v[FighterPose.WRIST_L + s] = _wrist(s, el, fist)
		# Leg.
		var hp := g[rig.b_thigh[s]].origin
		var kn := g[rig.b_calf[s]].origin
		var an := g[rig.b_foot[s]].origin
		v[FighterPose.FOOT_L + s] = an
		v[FighterPose.KNEE_L + s] = _pole(hp, kn, an)
		v[FighterPose.FOOT_L_ROT + s] = _delta(rig.b_foot[s]).get_euler(EULER_ORDER_YXZ)
		# Toes: ball rotation away from its rest about the rig's ball axis.
		var bb := rig.b_ball[s]
		var lq := (skeleton.get_bone_rest(bb).basis.inverse() * Basis(skeleton.get_bone_pose_rotation(bb))).get_rotation_quaternion()
		var ang := lq.get_angle()
		var ax := lq.get_axis() if ang > 1e-5 else Vector3.ZERO
		var tb := ang * ax.dot(rig._ball_axis[s])
		if s == 0:
			toes.x = tb
		else:
			toes.y = tb
	v[FighterPose.TOES] = toes
	v[FighterPose.MISC] = Vector3(1.0, 0.0, 0.0)


## Pole direction: the middle joint's offset from the root -> end line.
static func _pole(root: Vector3, mid: Vector3, end: Vector3) -> Vector3:
	var u := (end - root).normalized()
	var m := mid - root
	var p := m - u * u.dot(m)
	return p.normalized() if p.length_squared() > 1e-8 else Vector3(0, 0, -1)


## Wrist twist about the forearm that turns the clip's forearm frame into its hand frame
## (twist part of D_hand * D_forearm^-1).
func _wrist(side: int, el: Vector3, fist: Vector3) -> Vector3:
	var w := (_delta(rig.b_hand[side]) * _delta(rig.b_lower[side]).inverse()).get_rotation_quaternion()
	var c := (fist - el).normalized()
	var ang := w.get_angle()
	if ang < 1e-5:
		return Vector3.ZERO
	var ax := w.get_axis()
	# Twist only: the flex axis depends on the IK's elbow plane and the gloves hide it.
	return Vector3(ang * ax.dot(c), 0.0, 0.0)


## Fist centre as FighterRig defines it: FIST_OFFSET past the wrist along the forearm
## (uses the last refresh_globals()).
func fist_of(side: int) -> Vector3:
	var el := g[rig.b_lower[side]].origin
	var wr := g[rig.b_hand[side]].origin
	return wr + (wr - el).normalized() * FighterRig.FIST_OFFSET
