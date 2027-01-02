class_name DownPoses
extends RefCounted
## Full-body knockdown / KO / get-up animation (Phase 3), plus the standing leg-kick reaction.
##
## A down pose = body-space goals (FighterPose, same space as the standing poses) + a ROOT
## transform for the whole model. The root is never interpolated as a transform: every key
## stores a root ROTATION and the WORLD position of the pelvis, and the root origin is solved
## each frame so the pelvis follows its own path (root.origin = pelvis - R x body hip). A roll
## onto the back therefore pivots about the seat, a face-first collapse about the knees, and
## keys with an identity root keep planted feet exactly where they are.
##
## Key poses are hand-placed on the real skeleton: knees, hands and seats that touch the mat
## are solved through FighterRig's forward kinematics at build time (see _kneel / _post), so a
## kneeling knee is exactly R_KNEE above the mat and a posted fist exactly R_FIST.
## FighterAnimator still clamps goals above the mat and lifts the root if a joint goes below.
##
## Falls are a fall TIMELINE that starts in &"falling" (DamageSystem.FALL_TIME) and finishes
## its landing / settle in the first fraction of a second of &"down", then the lying pose with
## its "life" (breathing, attempts to move) takes over. The simulation timing is untouched.
## Variants (latched once per fall from the state at its start, see _latch):
##   back     head knockdown: knees go first, sits down, reflexive hand post, rolls onto the back.
##   back_ko  head KO: the tone goes at once, the knees fold and the body drops (accelerating,
##            nothing brakes it): seat, shoulders, head and limbs hit the mat one after the
##            other (KO_SEAT .. KO_LIMBS), see _fall_back_ko.
##   body     body knockdown: rear knee, lead knee, folds over the liver, posts a hand, curls
##            onto the side.
##   leg      leg knockdown: the dead leg buckles, its knee hits the mat, hands catch: ends on
##            hands and knees clutching the leg.
##   face_ko  KO that goes forward (front TKO): loss of tone, knees, falls face first with a
##            twist, no arm braking.
## Get-ups (DamageSystem.GETUP_TIME, end exactly in the live stance):
##   from the back: technical stand-up (sit up, post a hand, base foot, hips up, rear leg
##   swings back into the stance). From the side / hands and knees: to hands and knees, rock
##   back (anticipation), post the lead foot, push off the knee, rise into the stance with a
##   small settle.

const FALL_TIME := DamageSystem.FALL_TIME
const GETUP_TIME := DamageSystem.GETUP_TIME
## Contact radii (same values as FighterAnimator's floor clamp).
const R_KNEE := 0.055
const R_FIST := 0.055
const R_PELVIS := 0.11
## Fist centre height of a hand posted on the mat (the curled fingers just touch it).
const POST_Y := 0.072
## Kneeling ankle height (instep / tucked toes behind the knee).
const KNEEL_ANKLE := 0.075
const FOOT_SOFT_MIN := 0.066
## Elbow radius (FighterAnimator.R_ELBOW).
const R_ELBOW := 0.045
## Back knockdown: how far (m) the posted hand swings out (and up) round the hip on its way off the mat.
const ROUND_HIP := Vector2(0.14, 0.05)
## Fencing response (back KO): arm held up, then drops onto the mat (s).
const FENCE_HOLD := 1.3
const FENCE_DROP := 0.42
## Soft mat floor for hands between keys (a posted hand rests <= 4 mm above POST_Y).
const HAND_SOFT_R := 0.01
const FOOT_SOFT_R := KNEEL_ANKLE - FOOT_SOFT_MIN

const V_BACK := &"back"
const V_BACK_KO := &"back_ko"
const V_BODY := &"body"
const V_LEG := &"leg"
const V_FACE_KO := &"face_ko"
## Flash knockdown to the front (head shot, fall_kind &"front"): a knee and a glove touch the
## mat, quick get-up.
const V_FLASH := &"flash"
## Knocked out from underneath while on top (grapple_prev_role &"top"): slumps off sideways.
const V_TOP_KO := &"top_ko"
## Back fall that would cross the fence: against the fence, sliding down into a sit.
const V_FENCE := &"fence"
## After a KO: seconds after the landing at which the fighter comes round (sits up).
const COME_AT := 5.0

## Easings for a segment (see _ease).
const E_SMOOTH := 0
const E_OUT := 1
const E_IN := 2
const E_LINEAR := 3
const E_SMOOTHER := 4
## Accelerating like a fall but not a hard x^2 (end speed 1.2 x the mean).
const E_FALL := 5

var lib: PoseLibrary
var rig: FighterRig
## Legacy pose kept for GrapplePoses (td_fall starts from it).
var buckle := FighterPose.new()
## Lying poses (body space) and the other key poses.
var lie_back := FighterPose.new()
var lie_back_ko := FighterPose.new()
var side := FighterPose.new()
var side_on: Array[FighterPose] = [FighterPose.new(), FighterPose.new()]
var quad := FighterPose.new()
var quad_leg: Array[FighterPose] = [FighterPose.new(), FighterPose.new()]
var prone_ko := FighterPose.new()
var bk_buckle := FighterPose.new()
var bk_sit: Array[FighterPose] = [FighterPose.new(), FighterPose.new()]
## Back KO, in the order of the fall: lights out, buckling, seat on the mat, rolling back,
## shoulders on the mat, head on the mat (limbs of the last three: KO_LIMB_AT).
var ko_out := FighterPose.new()
var ko_buckle := FighterPose.new()
var ko_seat := FighterPose.new()
var ko_roll := FighterPose.new()
var ko_flat := FighterPose.new()
var ko_head := FighterPose.new()
var fb_knee := FighterPose.new()
var fb_kneel := FighterPose.new()
var fb_post := FighterPose.new()
var fl_buckle: Array[FighterPose] = [FighterPose.new(), FighterPose.new()]
var fl_knee: Array[FighterPose] = [FighterPose.new(), FighterPose.new()]
var fk_buckle := FighterPose.new()
var fk_knees := FighterPose.new()
var gk_rock := FighterPose.new()
var gk_post := FighterPose.new()
var gk_rise := FighterPose.new()
var gb_sit := FighterPose.new()
var gb_lift := FighterPose.new()
var gb_base := FighterPose.new()
# After the fight (come round / ground stoppage) and the front flash knockdown.
var cr_hand := FighterPose.new()
var cr_sit := FighterPose.new()
var cr_push := FighterPose.new()
var gt_cover := FighterPose.new()
var turtle := FighterPose.new()
var ff_dip := FighterPose.new()
var ff_touch := FighterPose.new()
var ff_up := FighterPose.new()
## Flash knockdown: the rear knee down first, trunk still up (before the glove touch).
var ff_knee := FighterPose.new()
## Height of the flash touch glove above the mat (0 = it reaches the mat; > 0 = short of it).
var flash_glove_gap := 0.0
## Top fighter knocked out from underneath: astride (start), folding off, limp on the side.
var top_kneel := FighterPose.new()
var top_slump := FighterPose.new()
var ko_side: Array[FighterPose] = [FighterPose.new(), FighterPose.new()]
## Build report: contact points that could not be placed exactly (name -> metres off).
var contact_errors := {}
## Knee midpoint of fk_knees (pivot of the face-first fall).
var _fk_knee_mid := Vector3.ZERO

# Latched per fall.
var variant: StringName = V_BACK
var hurt_leg := 0
var fall_sgn := 1.0
var _fall_side := 0.0
var _feet := PackedVector3Array([Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO])
var _have_feet := false
var _last_state: StringName = &""
var _last_dt := 0.0
var _last_down_dt := 0.0
var _latched := false
var _l_kind: StringName = &""
var _l_ko := false
var _last_t := -1.0
var _latch_id := 0
var _grounded := false

# Scratch.
var _a := FighterPose.new()
var _b := FighterPose.new()
var _c := FighterPose.new()
var _lie := FighterPose.new()


func build(library: PoseLibrary) -> void:
	lib = library
	rig = lib.rig
	contact_errors.clear()
	var st := lib.stance
	_build_legacy_buckle(st)
	_build_back(st)
	_build_front(st)
	_build_face(st)
	_build_getup(st)
	_build_after(st)


# -----------------------------------------------------------------------------
# Construction helpers (model space at height scale 1, x = left, z = forward)
# -----------------------------------------------------------------------------

static func _s(p: FighterPose, ch: int, v: Vector3) -> void:
	p.v[ch] = v


func _torso(p: FighterPose, hip: Vector3, hip_rot: Vector3, spine: Vector3, neck: Vector3, gaze: float) -> void:
	p.v[FighterPose.HIP_POS] = hip
	p.v[FighterPose.HIP_ROT] = hip_rot
	p.v[FighterPose.SPINE_ROT] = spine
	p.v[FighterPose.NECK_ROT] = neck
	var m: Vector3 = p.v[FighterPose.MISC]
	p.v[FighterPose.MISC] = Vector3(gaze, m.y, m.z)
	p.v[FighterPose.ADD_HIP_POS] = Vector3.ZERO
	p.v[FighterPose.ADD_HIP_ROT] = Vector3.ZERO
	p.v[FighterPose.ADD_SPINE_ROT] = Vector3.ZERO


## Moves the pelvis vertically so the mean thigh-root height is `joint_y`.
func _fit_hip_y(p: FighterPose, joint_y: float, only := -1) -> void:
	var y := (rig.fk_hip(p, 0).y + rig.fk_hip(p, 1).y) * 0.5
	if only >= 0:
		y = rig.fk_hip(p, only).y
	p.v[FighterPose.HIP_POS] += Vector3(0.0, joint_y - y, 0.0)


## Thigh-root height at which a kneeling thigh leans `ang` rad off vertical.
func _kneel_height(ang: float) -> float:
	return R_KNEE + rig.leg_l1[0] * cos(ang)


## Kneeling leg: the knee goes on the mat (exactly R_KNEE high) in horizontal direction
## `kdir` from the thigh root, the shin lies along `shin` (horizontal direction from the knee
## to the ankle) with the ankle `ankle_y` high; the foot follows the shin (instep down).
func _kneel(p: FighterPose, s: int, kdir: Vector2, shin: Vector2, ankle_y := KNEEL_ANKLE, name := "",
		tucked := false) -> Vector3:
	var t := rig.fk_hip(p, s)
	var l1 := rig.leg_l1[s]
	var dy := t.y - R_KNEE
	if dy > l1 * 1.001:
		contact_errors["%s knee %d" % [name, s]] = dy - l1
	dy = minf(dy, l1 * 0.999)
	var h := sqrt(maxf(l1 * l1 - dy * dy, 0.0))
	var kd := kdir.normalized() if kdir.length() > 1e-4 else Vector2.ZERO
	var k := Vector3(t.x + kd.x * h, t.y - dy, t.z + kd.y * h)
	_kneel_at(p, s, k, shin, ankle_y, tucked)
	return k


## Moves the pelvis vertically so the thighs reach knees K0 / K1 on the mat (mean fit).
func _fit_hip_to_knees(p: FighterPose, k0: Vector3, k1: Vector3, only := -1) -> void:
	var dsum := 0.0
	var n := 0
	var ks: Array[Vector3] = [k0, k1]
	for s in 2:
		if only >= 0 and s != only:
			continue
		var t := rig.fk_hip(p, s)
		var hd := Vector2(t.x - ks[s].x, t.z - ks[s].z).length()
		var l1 := rig.leg_l1[s]
		var want := ks[s].y + sqrt(maxf(l1 * l1 - hd * hd, 0.0))
		dsum += want - t.y
		n += 1
	p.v[FighterPose.HIP_POS] += Vector3(0.0, dsum / maxf(n, 1), 0.0)


## Kneeling leg with the knee at a given mat point `k` (the hip must already fit, see
## _fit_hip_to_knees); shin and foot as in _kneel.
## `tucked`: on the ball of the foot, toes bent flat on the mat (foot nearly vertical)
## instead of the instep down.
func _kneel_at(p: FighterPose, s: int, k: Vector3, shin: Vector2, ankle_y := KNEEL_ANKLE, tucked := false) -> void:
	var t := rig.fk_hip(p, s)
	var l2 := rig.leg_l2[s]
	var sd := shin.normalized()
	var sh := sqrt(maxf(l2 * l2 - (ankle_y - k.y) * (ankle_y - k.y), 0.0))
	var a := Vector3(k.x + sd.x * sh, ankle_y, k.z + sd.y * sh)
	p.v[FighterPose.FOOT_L + s] = a
	p.v[FighterPose.KNEE_L + s] = (k - (t + a) * 0.5).normalized()
	p.v[FighterPose.FOOT_L_ROT + s] = Vector3(1.25, 0.0, 0.0) if tucked else Vector3.ZERO
	var tz: Vector3 = p.v[FighterPose.TOES]
	if s == 0:
		tz.x = -0.9 if tucked else 0.0
	else:
		tz.y = -0.9 if tucked else 0.0
	p.v[FighterPose.TOES] = tz
	var m: Vector3 = p.v[FighterPose.MISC]
	var f := 0.0 if tucked else 1.0
	if s == 0:
		m.y = f
	else:
		m.z = f
	p.v[FighterPose.MISC] = m


## Planted / free leg: ankle goal, knee pole, foot rotation, follow 0 (flat foot).
func _leg(p: FighterPose, s: int, ankle: Vector3, pole: Vector3, rot := Vector3.ZERO, follow := 0.0) -> void:
	p.v[FighterPose.FOOT_L + s] = ankle
	p.v[FighterPose.KNEE_L + s] = pole
	p.v[FighterPose.FOOT_L_ROT + s] = rot
	var m: Vector3 = p.v[FighterPose.MISC]
	if s == 0:
		m.y = follow
	else:
		m.z = follow
	p.v[FighterPose.MISC] = m


## Arm goal. The elbow pole is kept well off the shoulder-hand line (a pole along the arm
## leaves the elbow undefined and it flips between frames): its along-arm part is removed
## and an out-and-back component added when it is too close.
func _arm(p: FighterPose, s: int, hand: Vector3, pole: Vector3, wrist := Vector3.ZERO) -> void:
	p.v[FighterPose.HAND_L + s] = hand
	p.v[FighterPose.ELBOW_L + s] = pole.normalized()
	p.v[FighterPose.WRIST_L + s] = wrist
	_safe_pole(p, s)


## Removes the along-arm part of the elbow pole and blends in an out-and-back direction the
## closer the pole comes to the shoulder-hand line (continuous in the pose, no threshold).
func _safe_pole(p: FighterPose, s: int) -> void:
	var axis := (p.v[FighterPose.HAND_L + s] as Vector3) - rig.fk_shoulder(p, s)
	if axis.length_squared() < 1e-6:
		return
	axis = axis.normalized()
	var pn: Vector3 = p.v[FighterPose.ELBOW_L + s]
	if pn.length_squared() < 1e-8:
		pn = Vector3(0.0, -1.0, 0.0)
	pn = pn.normalized()
	var d := pn.dot(axis)
	var perp := pn - axis * d
	var sg := 1.0 if s == 0 else -1.0
	var ob := Vector3(sg, -0.3, -0.7)
	ob = (ob - axis * ob.dot(axis)).normalized()
	var k := _smooth((absf(d) - 0.3) / 0.6)
	p.v[FighterPose.ELBOW_L + s] = perp + ob * k


## Hand posted on the mat: fist exactly R_FIST high, horizontally `off` from the shoulder,
## pulled in if the arm cannot reach that far.
func _post(p: FighterPose, s: int, off: Vector2, pole: Vector3, name := "") -> void:
	var sh := rig.fk_shoulder(p, s)
	var reach := (rig.arm_l1[s] + rig.arm_l2[s]) * 0.985
	var dy := sh.y - POST_Y
	if dy > reach:
		contact_errors["%s hand %d" % [name, s]] = dy - reach
	var hmax := sqrt(maxf(reach * reach - dy * dy, 0.0))
	var o := off
	if o.length() > hmax:
		o = o.normalized() * hmax
	_arm(p, s, Vector3(sh.x + o.x, POST_Y, sh.z + o.y), pole, Vector3(0.0, 0.9, 0.0))


## Knee position the leg IK will produce for a pose (same formula as FighterRig._solve_limb).
func _knee_point(p: FighterPose, s: int) -> Vector3:
	var root := rig.fk_hip(p, s)
	var target: Vector3 = p.v[FighterPose.FOOT_L + s]
	var l1 := rig.leg_l1[s]
	var l2 := rig.leg_l2[s]
	var to := target - root
	var d := clampf(to.length(), absf(l1 - l2) + 1e-3, (l1 + l2) * 0.9995)
	var u := to.normalized()
	var pole: Vector3 = p.v[FighterPose.KNEE_L + s]
	var v := (pole - u * u.dot(pole)).normalized()
	var ca := clampf((l1 * l1 + d * d - l2 * l2) / (2.0 * l1 * d), -1.0, 1.0)
	return root + (u * ca + v * sqrt(1.0 - ca * ca)) * l1


# -----------------------------------------------------------------------------
# Key poses
# -----------------------------------------------------------------------------

## The previous buckle pose, unchanged: GrapplePoses builds its takedown fall from it.
func _build_legacy_buckle(st: FighterPose) -> void:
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


## Back falls (head): flash knockdown and KO, and the lying poses.
func _build_back(st: FighterPose) -> void:
	var lead: Vector3 = st.v[FighterPose.FOOT_L]
	# Flash knockdown, 0.18 s: the knees go before anything else, the head snaps back, the
	# guard falls open. Feet stay planted (replaced by the live feet at run time).
	var p := bk_buckle
	p.assign(st)
	_torso(p, Vector3(0.0, 0.66, -0.12), Vector3(-0.08, -0.3, 0.0), Vector3(-0.22, -0.05, 0.0),
			Vector3(-0.55, 0.0, 0.0), 0.15)
	_s(p, FighterPose.KNEE_L, Vector3(0.35, 0.0, 1.0))
	_s(p, FighterPose.KNEE_R, Vector3(-0.5, 0.0, 1.0))
	_s(p, FighterPose.TOES, Vector3.ZERO)
	_arm(p, 0, Vector3(0.34, 1.12, 0.1), Vector3(1.0, -0.4, -0.2))
	_arm(p, 1, Vector3(-0.34, 1.06, 0.03), Vector3(-1.0, -0.4, -0.2))
	_s(p, FighterPose.CLAV_L, Vector3(0.0, 0.12, 0.0))
	_s(p, FighterPose.CLAV_R, Vector3(0.0, 0.12, 0.0))

	# Seat hits the mat behind the heels, torso falling back, chin tucked (reflex), one hand
	# posted behind (index = posting hand), the other forearm up by the face. The lead foot
	# is still where it stood; the unloaded rear foot has slid forward under the knee.
	for s in 2:
		p = bk_sit[s]
		p.assign(st)
		var sg := 1.0 if s == 0 else -1.0
		_torso(p, Vector3(0.03 * sg, 0.13, -0.38), Vector3(-0.62, -0.2 * sg, 0.08 * sg),
				Vector3(0.2, 0.15 * sg, 0.0), Vector3(0.35, 0.0, 0.0), 0.5)
		_fit_seat(p)
		_leg(p, 0, Vector3(lead.x, PoseLibrary.ANKLE_Y, lead.z), Vector3(0.45, 0.2, 1.0), Vector3(-0.2, -0.3, 0.0))
		_leg(p, 1, Vector3(-0.24, 0.085, -0.02), Vector3(-0.9, 0.4, 0.5), Vector3(-0.1, -0.5, -0.4))
		_s(p, FighterPose.TOES, Vector3.ZERO)
		_post(p, s, Vector2(0.14 * sg, -0.3), Vector3(0.6 * sg, 0.0, -1.0), "bk_sit")
		var o := 1 - s
		var og := 1.0 if o == 0 else -1.0
		_arm(p, o, Vector3(0.08 * og, 0.66, -0.12), Vector3(0.8 * og, -0.6, -0.2))

	# Lying on the back (body space; root pitched -90 deg about the seat): one knee up, the
	# other leg out, one forearm by the face, the other arm out on the mat. A fist on the mat
	# has body z = -(pelvis height - R_FIST) relative to the pelvis.
	var hp := Vector3(0.0, 0.92, 0.0)
	var mat := -(R_PELVIS - POST_Y)
	p = lie_back
	p.assign(st)
	_torso(p, hp, Vector3(0.0, 0.0, 0.0), Vector3(-0.08, 0.0, 0.0), Vector3(0.35, 0.0, 0.0), 0.6)
	_s(p, FighterPose.CLAV_L, Vector3.ZERO)
	_s(p, FighterPose.CLAV_R, Vector3.ZERO)
	_leg(p, 0, Vector3(0.2, 0.08, -0.04), Vector3(0.3, 0.0, 1.0), Vector3(0.9, 0.5, 0.0))
	_leg(p, 1, Vector3(-0.16, 0.42, -0.04), Vector3(-0.3, 0.0, 1.0), Vector3(0.0, -0.3, 0.0))
	_s(p, FighterPose.TOES, Vector3.ZERO)
	_arm(p, 0, Vector3(0.1, 1.5, 0.2), Vector3(1.0, -0.3, 0.3), Vector3(0.4, 0.3, 0.0))
	_arm(p, 1, Vector3(-0.46, 1.08, mat), Vector3(-1.0, -0.3, 0.1), Vector3(-0.6, 0.0, 0.0))

	_build_back_ko(st)


## Times (s after the hit) at which the parts of a KO'd body reach the mat.
const KO_SEAT := 0.45
const KO_FLAT := 0.66
const KO_HEAD := 0.74
const KO_LIMBS := 0.96
## Pelvis on the mat (z): seat first contact, lying.
const KO_PEL_Z := Vector2(-0.34, -0.42)


## Lying rotation of a KO: like back_basis, more turned away from the strike (`sd`); `tip` =
## how far the body has gone over (rad), `roll` = how far it is rolled onto the far shoulder,
## `over` = the same without a side (over the collapsed rear leg: onto the right shoulder).
static func ko_basis(sd: float, tip := PI * 0.5, roll := 0.2, yaw := 0.5, over := 0.0) -> Basis:
	return Basis(Vector3.UP, sd * yaw) * Basis(Vector3.RIGHT, -tip) * Basis(Vector3.UP, -sd * roll - over)


## Limbs of the last keys of a KO (rolling back, shoulders down, head down): ankle and knee
## direction of the lead / rear leg, fist and elbow direction of the left / right arm. In the
## heading of the falling body, seen from the pelvis: x = his left, y = height ABOVE THE MAT,
## z = towards the feet. Placed at run time: the body may be rolled onto a shoulder, the limbs
## must not follow that roll into the mat. KO_LIMB_N entries per key (flat on purpose: packed
## arrays nested in a constant are read as garbage).
const KO_LIMB_N := 8
const KO_LIMB_AT: Array[Vector3] = [
	Vector3(0.2, 0.24, 0.68), Vector3(0.35, 0.8, 0.5), Vector3(-0.26, 0.2, 0.44), Vector3(-0.9, 0.7, 0.3),
		Vector3(0.42, 0.62, -0.24), Vector3(0.9, -0.3, -0.3), Vector3(-0.5, 0.52, -0.28), Vector3(-0.9, -0.3, -0.3),
	Vector3(0.22, 0.3, 0.8), Vector3(0.4, 1.0, 0.0), Vector3(-0.24, 0.2, 0.54), Vector3(-1.0, 0.9, 0.0),
		Vector3(0.44, 0.48, -0.56), Vector3(1.0, -0.2, 0.0), Vector3(-0.58, 0.29, -0.52), Vector3(-1.0, -0.2, 0.0),
	Vector3(0.24, 0.22, 0.84), Vector3(0.5, 1.0, 0.0), Vector3(-0.22, 0.15, 0.58), Vector3(-1.0, 0.6, 0.0),
		Vector3(0.36, 0.42, -0.66), Vector3(1.0, -0.1, 0.0), Vector3(-0.6, 0.15, -0.54), Vector3(-1.0, 0.1, 0.0),
]


## Key `i` of KO_LIMB_AT on the trunk pose `src` (scratch pose `k`) for a body with root
## rotation `rot`, heading `yaw` and pelvis `pel`.
func _ko_key(k: int, src: FighterPose, i: int, rot: Basis, yaw: float, pel: Vector3) -> FighterPose:
	var p := _pool[k]
	p.assign(src)
	var n: Vector3 = p.v[FighterPose.NECK_ROT]
	p.v[FighterPose.NECK_ROT] = Vector3(n.x, n.y * fall_sgn, n.z * fall_sgn)
	var h := Basis(Vector3.UP, yaw)
	var inv := rot.transposed()
	var o := _pel(p)
	var drop := Vector3(0.0, pel.y, 0.0)
	for s in 2:
		var j := i * KO_LIMB_N + s * 2
		p.v[FighterPose.FOOT_L + s] = o + inv * (h * KO_LIMB_AT[j] - drop)
		p.v[FighterPose.KNEE_L + s] = inv * (h * KO_LIMB_AT[j + 1])
		p.v[FighterPose.HAND_L + s] = o + inv * (h * KO_LIMB_AT[j + 4] - drop)
		p.v[FighterPose.ELBOW_L + s] = inv * (h * KO_LIMB_AT[j + 5])
		_safe_pole(p, s)
	return p


## Head KO, backwards. Nothing is braked or posted: the body is in free fall from the moment
## the lights go out, so the arms float up beside it instead of hanging.
func _build_back_ko(st: FighterPose) -> void:
	var lead: Vector3 = st.v[FighterPose.FOOT_L]
	# Lights out (0.13 s): the head is still on its way back from the strike, the knees give,
	# the guard opens. Feet as they stood (replaced by the live feet at run time).
	var p := ko_out
	p.assign(st)
	_torso(p, Vector3(-0.01, 0.78, -0.085), Vector3(-0.13, -0.42, 0.04), Vector3(-0.14, -0.08, 0.0),
			Vector3(-0.62, 0.0, 0.0), 0.0)
	_s(p, FighterPose.KNEE_L, Vector3(0.2, 0.0, 1.0))
	_s(p, FighterPose.KNEE_R, Vector3(-0.35, 0.0, 1.0))
	_arm(p, 0, rig.fk_shoulder(p, 0) + Vector3(0.1, -0.16, 0.28), Vector3(0.7, -0.7, -0.2), Vector3(0.0, 0.2, 0.0))
	_arm(p, 1, rig.fk_shoulder(p, 1) + Vector3(-0.08, -0.2, 0.26), Vector3(-0.7, -0.7, -0.2), Vector3(0.0, 0.2, 0.0))
	_s(p, FighterPose.CLAV_L, Vector3(0.0, 0.06, 0.0))
	_s(p, FighterPose.CLAV_R, Vector3(0.0, 0.06, 0.0))
	# Buckling (0.29 s): the hips drop between the feet, the trunk slumps, the head lolls.
	p = ko_buckle
	p.assign(ko_out)
	_torso(p, Vector3(-0.04, 0.5, -0.2), Vector3(-0.42, -0.34, 0.16), Vector3(0.24, -0.05, 0.1),
			Vector3(0.06, 0.1, 0.24), 0.0)
	_s(p, FighterPose.KNEE_L, Vector3(0.45, 0.0, 1.0))
	_s(p, FighterPose.KNEE_R, Vector3(-0.75, 0.0, 0.8))
	_arm(p, 0, rig.fk_shoulder(p, 0) + Vector3(0.2, -0.16, 0.3), Vector3(0.8, -0.7, -0.2), Vector3(0.0, 0.6, 0.0))
	_arm(p, 1, rig.fk_shoulder(p, 1) + Vector3(-0.22, -0.2, 0.26), Vector3(-0.8, -0.7, -0.2), Vector3(0.0, 0.6, 0.0))
	_s(p, FighterPose.CLAV_L, Vector3(0.05, 0.16, 0.0))
	_s(p, FighterPose.CLAV_R, Vector3(0.05, 0.16, 0.0))
	# Seat on the mat (KO_SEAT): the trunk is well past upright, it folds under the jolt and
	# the chin drops to the chest. Lead foot still where it stood, the rear leg collapsed
	# outwards with the foot under the thigh.
	p = ko_seat
	p.assign(ko_buckle)
	_torso(p, Vector3(-0.05, 0.13, KO_PEL_Z.x), Vector3(-0.86, -0.22, 0.16), Vector3(0.44, 0.0, 0.06),
			Vector3(0.5, 0.1, 0.28), 0.0)
	_fit_seat(p)
	_leg(p, 0, Vector3(lead.x, PoseLibrary.ANKLE_Y, lead.z), Vector3(0.5, 0.5, 1.0), Vector3(-0.1, -0.3, 0.0))
	_leg(p, 1, Vector3(-0.28, 0.085, -0.02), Vector3(-1.0, 0.35, 0.35), Vector3(0.5, -0.6, -0.4), 0.4)
	_arm(p, 0, rig.fk_shoulder(p, 0) + Vector3(0.28, -0.04, 0.3), Vector3(0.8, -0.8, -0.1), Vector3(0.0, 0.9, 0.0))
	_arm(p, 1, rig.fk_shoulder(p, 1) + Vector3(-0.32, -0.1, 0.22), Vector3(-0.8, -0.8, -0.1), Vector3(0.0, 0.9, 0.0))

	# Lying: limp, one arm thrown out, the other forearm still stiffly up (it drops later, see
	# _fence), the head rolled to the side, the lead leg out, the rear knee fallen outwards.
	var hp := Vector3(0.0, 0.92, 0.0)
	var mat := -(R_PELVIS - POST_Y)
	p = lie_back_ko
	p.assign(lie_back)
	# (Neck: for a strike from his left, the head falls to the right; mirrored by fall_sgn.)
	_torso(p, hp, Vector3(0.0, 0.0, 0.0), Vector3(-0.05, 0.0, 0.0), Vector3(0.2, -0.75, -0.3), 1.0)
	_arm(p, 0, Vector3(0.3, 1.62, 0.3), Vector3(1.0, 0.2, -0.3), Vector3(1.2, 0.6, 0.0))
	_arm(p, 1, Vector3(-0.56, 1.42, mat), Vector3(-1.0, 0.3, 0.1), Vector3(-1.4, 0.4, 0.0))
	_leg(p, 0, Vector3(0.25, 0.06, -0.05), Vector3(0.5, 0.0, 1.0), Vector3(0.9, 0.9, 0.0))
	_leg(p, 1, Vector3(-0.17, 0.3, -0.04), Vector3(-1.0, 0.0, 0.25), Vector3(0.7, -1.1, 0.0))

	# Rolling back over the seat: the legs are thrown up, the arms float overhead.
	p = ko_roll
	p.assign(lie_back_ko)
	_torso(p, hp, Vector3.ZERO, Vector3(0.24, 0.0, 0.0), Vector3(0.42, -0.1, 0.0), 0.0)
	_s(p, FighterPose.FOOT_L_ROT, Vector3(0.3, 0.2, 0.0))
	_s(p, FighterPose.FOOT_R_ROT, Vector3(0.3, -0.4, 0.0))
	_s(p, FighterPose.MISC, Vector3(0.0, 0.6, 0.6))
	_s(p, FighterPose.WRIST_L, Vector3(0.4, 0.9, 0.0))
	_s(p, FighterPose.WRIST_R, Vector3(-0.4, 0.9, 0.0))
	# Shoulders on the mat: the head is still off it (the neck lags), legs at their highest.
	p = ko_flat
	p.assign(ko_roll)
	_torso(p, hp, Vector3.ZERO, Vector3(-0.02, 0.0, 0.0), Vector3(0.36, -0.15, -0.1), 0.0)
	_s(p, FighterPose.FOOT_L_ROT, Vector3(0.6, 0.4, 0.0))
	_s(p, FighterPose.FOOT_R_ROT, Vector3(0.6, -0.7, 0.0))
	_s(p, FighterPose.MISC, Vector3(0.0, 0.5, 0.5))
	_s(p, FighterPose.WRIST_L, Vector3(0.9, 0.7, 0.0))
	_s(p, FighterPose.WRIST_R, Vector3(-1.0, 0.6, 0.0))
	# Head on the mat (whipped back over the shoulders), the loose arm slaps down.
	p = ko_head
	p.assign(ko_flat)
	_torso(p, hp, Vector3.ZERO, Vector3(-0.07, 0.0, 0.0), Vector3(-0.02, -0.3, -0.2), 0.5)
	_s(p, FighterPose.FOOT_L_ROT, Vector3(0.8, 0.6, 0.0))
	_s(p, FighterPose.FOOT_R_ROT, Vector3(0.7, -0.9, 0.0))
	_s(p, FighterPose.MISC, Vector3(0.5, 0.3, 0.3))
	_s(p, FighterPose.WRIST_L, Vector3(1.1, 0.6, 0.0))
	_s(p, FighterPose.WRIST_R, Vector3(-1.3, 0.5, 0.0))


## Puts a seated pose's pelvis on the mat (pelvis centre R_PELVIS high).
func _fit_seat(p: FighterPose) -> void:
	var hp: Vector3 = p.v[FighterPose.HIP_POS]
	p.v[FighterPose.HIP_POS] = Vector3(hp.x, R_PELVIS + 0.005, hp.z)


## Front falls (body / leg knockdowns) and hands and knees.
func _build_front(st: FighterPose) -> void:
	var lead: Vector3 = st.v[FighterPose.FOOT_L]
	# Hands and knees, slightly sat back, back rounded, head hanging, square to the opponent.
	var p := quad
	p.assign(st)
	_torso(p, Vector3(0.0, 0.5, -0.12), Vector3(1.2, 0.0, 0.0), Vector3(0.25, 0.0, 0.0),
			Vector3(0.75, 0.0, 0.0), 0.35)
	_fit_hip_y(p, _kneel_height(0.25))
	_kneel(p, 0, Vector2(0.15, 1.0), Vector2(0.05, -1.0), KNEEL_ANKLE, "quad")
	_kneel(p, 1, Vector2(-0.15, 1.0), Vector2(-0.05, -1.0), KNEEL_ANKLE, "quad")
	_s(p, FighterPose.CLAV_L, Vector3(0.15, 0.1, 0.0))
	_s(p, FighterPose.CLAV_R, Vector3(0.15, 0.1, 0.0))
	_s(p, FighterPose.TOES, Vector3.ZERO)
	_post(p, 0, Vector2(0.02, 0.1), Vector3(0.5, 0.2, -1.0), "quad")
	_post(p, 1, Vector2(-0.02, 0.08), Vector3(-0.5, 0.2, -1.0), "quad")

	# Leg knockdown, on hands and knees: the dead leg's hip sags, that knee further out, the
	# same-side hand holds the thigh; the other hand carries the weight.
	for s in 2:
		var sg := 1.0 if s == 0 else -1.0
		p = quad_leg[s]
		p.assign(st)
		_torso(p, Vector3(-0.04 * sg, 0.5, -0.1), Vector3(1.1, 0.12 * sg, -0.12 * sg),
				Vector3(0.3, 0.1 * sg, -0.1 * sg), Vector3(0.6, 0.2 * sg, 0.0), 0.45)
		_fit_hip_y(p, _kneel_height(0.3))
		var o := 1 - s
		_kneel(p, s, Vector2(0.45 * sg, 1.0), Vector2(0.2 * sg, -1.0), KNEEL_ANKLE, "quad_leg")
		_kneel(p, o, Vector2(-0.1 * sg, 1.0), Vector2(-0.05 * sg, -1.0), KNEEL_ANKLE, "quad_leg")
		_s(p, FighterPose.TOES, Vector3.ZERO)
		_s(p, FighterPose.CLAV_L + o, Vector3(0.2, 0.15, 0.0))
		_post(p, o, Vector2(0.05 * sg, 0.12), Vector3(-0.5 * sg, 0.2, -1.0), "quad_leg")
		var thigh := (rig.fk_hip(p, s) + _knee_point(p, s)) * 0.5
		_arm(p, s, thigh + Vector3(0.1 * sg, 0.11, 0.05), Vector3(0.6 * sg, -0.3, -0.6), Vector3(0.0, 0.5, 0.0))

	# Leg knockdown, 0.15 s: the dead leg folds (knee in and down), the weight lurches onto
	# the other leg, the arms come out for balance.
	for s in 2:
		var sg := 1.0 if s == 0 else -1.0
		var o := 1 - s
		p = fl_buckle[s]
		p.assign(st)
		_torso(p, Vector3(-0.07 * sg, 0.7, -0.04), Vector3(0.25, -0.3, -0.22 * sg),
				Vector3(0.2, 0.0, 0.18 * sg), Vector3(0.1, 0.0, 0.0), 0.6)
		_s(p, FighterPose.KNEE_L + s, Vector3(-0.6 * sg, -0.3, 1.0))
		_s(p, FighterPose.KNEE_L + o, Vector3(-0.1 * sg, 0.0, 1.0))
		_s(p, FighterPose.TOES, Vector3.ZERO)
		# Balance reflex: the arm on the dead-leg side swings out and down, the other guard drops.
		_arm(p, s, rig.fk_shoulder(p, s) + Vector3(0.2 * sg, -0.3, 0.12), Vector3(1.0 * sg, -0.3, -0.5))
		_arm(p, o, rig.fk_shoulder(p, o) + Vector3(-0.04 * sg, -0.12, 0.22), Vector3(-1.0 * sg, -0.5, -0.4))

		# The dead leg's knee on the mat, the other foot still planted (deep lunge), the hand on
		# that side reaching down for the mat.
		p = fl_knee[s]
		p.assign(st)
		_torso(p, Vector3(-0.02 * sg, 0.5, -0.02), Vector3(0.6, -0.15 * sg, -0.15 * sg),
				Vector3(0.3, 0.0, 0.1 * sg), Vector3(0.45, 0.0, 0.0), 0.5)
		_fit_hip_y(p, _kneel_height(0.15))
		_kneel(p, s, Vector2(0.35 * sg, 1.0), Vector2(0.15 * sg, -1.0), KNEEL_ANKLE, "fl_knee")
		var other: Vector3 = st.v[FighterPose.FOOT_L + o]
		_leg(p, o, Vector3(other.x, PoseLibrary.ANKLE_Y, other.z), Vector3(-0.4 * sg, 0.3, 1.0),
				st.v[FighterPose.FOOT_L_ROT + o])
		_s(p, FighterPose.TOES, Vector3.ZERO)
		_arm(p, s, rig.fk_shoulder(p, s) + Vector3(0.12 * sg, -0.42, 0.18), Vector3(0.7 * sg, 0.0, -1.0))
		_arm(p, o, Vector3(-0.3 * sg, 0.8, 0.3), Vector3(-0.9 * sg, -0.4, -0.4))

	# Body knockdown, 0.25 s: the rear knee drops, folding over the liver (fighter's right),
	# right elbow clamped on it, left hand going for the mat; lead foot still planted.
	p = fb_knee
	p.assign(st)
	_torso(p, Vector3(-0.03, 0.5, 0.02), Vector3(0.55, -0.35, -0.08), Vector3(0.55, 0.0, -0.2),
			Vector3(0.5, 0.0, 0.0), 0.5)
	# The rear foot stays on its ball where it stood (heel comes up), the knee lands a shin
	# length in front of it and the pelvis comes down over that knee.
	_s(p, FighterPose.TOES, Vector3.ZERO)
	var rear: Vector3 = st.v[FighterPose.FOOT_R]
	var ay := 0.15
	var kr := Vector3(rear.x + 0.02, R_KNEE, rear.z + sqrt(pow(rig.leg_l2[1], 2.0) - pow(ay - R_KNEE, 2.0)))
	var tr := rig.fk_hip(p, 1)
	p.v[FighterPose.HIP_POS] += Vector3(kr.x - tr.x, 0.0, kr.z - tr.z - 0.08)
	_fit_hip_to_knees(p, kr, kr, 1)
	_kneel_at(p, 1, kr, Vector2(rear.x - kr.x, rear.z - kr.z), ay, true)
	_leg(p, 0, Vector3(lead.x, PoseLibrary.ANKLE_Y, lead.z), Vector3(0.45, 0.4, 1.0), st.v[FighterPose.FOOT_L_ROT])
	var liver := _belly_point(p, -0.08, 0.02)
	_arm(p, 1, liver, Vector3(-0.6, -1.0, -0.2), Vector3(0.0, 0.8, 0.0))
	_hand_on_body(p, 1)
	_arm(p, 0, rig.fk_shoulder(p, 0) + Vector3(0.14, -0.36, 0.22), Vector3(1.0, -0.2, -0.6))

	# Both knees down, folded deeper, still clutching the body.
	p = fb_kneel
	p.assign(st)
	_torso(p, Vector3(0.0, 0.5, -0.06), Vector3(0.85, -0.15, -0.08), Vector3(0.55, 0.0, -0.2),
			Vector3(0.7, 0.0, 0.0), 0.35)
	_fit_hip_y(p, _kneel_height(0.2))
	_kneel(p, 0, Vector2(0.15, 1.0), Vector2(0.05, -1.0), KNEEL_ANKLE, "fb_kneel")
	_kneel(p, 1, Vector2(-0.15, 1.0), Vector2(-0.05, -1.0), KNEEL_ANKLE, "fb_kneel")
	_s(p, FighterPose.TOES, Vector3.ZERO)
	liver = _belly_point(p, -0.08, 0.0)
	_arm(p, 1, liver, Vector3(-0.6, -1.0, -0.2), Vector3(0.0, 0.8, 0.0))
	_hand_on_body(p, 1)
	_arm(p, 0, rig.fk_shoulder(p, 0) + Vector3(0.0, -0.36, 0.15), Vector3(0.6, 0.0, -1.0))

	# Left hand posted, forehead towards the mat, right arm still on the liver.
	p = fb_post
	p.assign(fb_kneel)
	_torso(p, Vector3(0.0, 0.5, -0.1), Vector3(1.15, -0.1, -0.05), Vector3(0.45, 0.0, -0.15),
			Vector3(0.9, 0.0, 0.0), 0.2)
	_fit_hip_y(p, _kneel_height(0.25))
	_kneel(p, 0, Vector2(0.15, 1.0), Vector2(0.05, -1.0), KNEEL_ANKLE, "fb_post")
	_kneel(p, 1, Vector2(-0.15, 1.0), Vector2(-0.05, -1.0), KNEEL_ANKLE, "fb_post")
	_post(p, 0, Vector2(-0.04, 0.12), Vector3(0.6, 0.2, -1.0), "fb_post")
	liver = _belly_point(p, -0.09, -0.02)
	_arm(p, 1, liver, Vector3(-0.6, -1.0, -0.2), Vector3(0.0, 0.8, 0.0))
	_hand_on_body(p, 1)

	# Curled up on the side (body space; the root rolls it over), one pose per side lain on
	# (b = the leg / arm underneath). Knees drawn up but split: the under leg less bent and
	# further back, its knee on the mat beside the hip; the upper knee pulled higher towards
	# the chest in front of it (no stacked thighs, an open silhouette from every side). The
	# upper hand holds the belly (on its surface), the under forearm lies on the mat in front
	# of the face, chin tucked.
	for b in 2:
		var sb := 1.0 if b == 0 else -1.0
		var tp := 1 - b
		p = side_on[b]
		p.assign(st)
		_torso(p, Vector3(0.0, 0.92, -0.03), Vector3(0.4, 0.0, 0.0), Vector3(0.45, 0.0, sb * 0.3),
				Vector3(0.45, 0.0, -sb * 0.8), 0.8)
		_s(p, FighterPose.CLAV_L, Vector3(0.2, 0.0, 0.0))
		_s(p, FighterPose.CLAV_R, Vector3(0.2, 0.0, 0.0))
		_leg(p, b, Vector3(sb * 0.035, 0.4, -0.12), Vector3(-sb * 0.03, 0.2, 1.0), Vector3(0.5, 0.0, 0.0), 0.6)
		_leg(p, tp, Vector3(-sb * 0.09, 0.44, 0.04), Vector3(-sb * 0.05, 0.3, 1.0), Vector3(0.8, 0.0, 0.0), 0.6)
		_s(p, FighterPose.TOES, Vector3.ZERO)
		# The right hand stays on the liver (it held it all the way down); the left arm lies
		# on the mat in front of the face when it is underneath, else it holds the ribs above.
		_arm(p, 1, _belly_point(p, -0.07, 0.07 if b == 0 else 0.0), Vector3(-1.0, -0.6, -0.1), Vector3(0.0, 0.8, 0.0))
		_hand_on_body(p, 1)
		if b == 0:
			var hb := rig.fk_head(p) + Vector3(0.0, -0.1, 0.36)
			hb.x = R_PELVIS - POST_Y
			_arm(p, 0, hb, Vector3(0.4, -1.0, -0.3), Vector3(0.0, 0.3, 0.0))
		else:
			_arm(p, 0, _belly_point(p, 0.06, 0.1), Vector3(1.0, -0.6, -0.1), Vector3(0.0, 0.8, 0.0))
			_hand_on_body(p, 0)
	side.assign(side_on[0])


## KO that goes forward: buckle, knees, face first.
func _build_face(st: FighterPose) -> void:
	var p := fk_buckle
	p.assign(st)
	_torso(p, Vector3(0.0, 0.6, 0.02), Vector3(0.3, -0.3, 0.0), Vector3(0.3, 0.0, 0.0),
			Vector3(0.6, 0.0, 0.2), 0.0)
	_s(p, FighterPose.KNEE_L, Vector3(0.15, -0.2, 1.0))
	_s(p, FighterPose.KNEE_R, Vector3(-0.15, -0.2, 1.0))
	_s(p, FighterPose.TOES, Vector3.ZERO)
	# Tone gone: the guard drops, the arms start to hang (slightly forward from the momentum).
	for s in 2:
		var sg := 1.0 if s == 0 else -1.0
		_arm(p, s, rig.fk_shoulder(p, s) + Vector3(0.08 * sg, -0.3, 0.08), Vector3(0.4 * sg, -0.3, -1.0),
				Vector3(0.0, 0.6, 0.0))
	_s(p, FighterPose.CLAV_L, Vector3(-0.1, -0.1, 0.0))
	_s(p, FighterPose.CLAV_R, Vector3(-0.1, -0.1, 0.0))

	# Knees hit the mat, hips ahead of the knees (still falling), arms hanging dead.
	p = fk_knees
	p.assign(fk_buckle)
	_torso(p, Vector3(0.0, 0.5, 0.12), Vector3(0.75, -0.15, 0.05), Vector3(0.35, 0.0, 0.0),
			Vector3(0.9, 0.0, 0.3), 0.0)
	_fit_hip_y(p, _kneel_height(0.4))
	var k0 := _kneel(p, 0, Vector2(0.1, -1.0), Vector2(0.05, -1.0), 0.1, "fk_knees")
	var k1 := _kneel(p, 1, Vector2(-0.1, -1.0), Vector2(-0.05, -1.0), 0.1, "fk_knees")
	_fk_knee_mid = (k0 + k1) * 0.5
	_s(p, FighterPose.TOES, Vector3.ZERO)
	for s in 2:
		var sg := 1.0 if s == 0 else -1.0
		_arm(p, s, rig.fk_shoulder(p, s) + Vector3(0.1 * sg, -0.36, -0.24), Vector3(0.3 * sg, -0.3, -1.0),
				Vector3(0.0, 0.7, 0.0))

	# Face down (body space; the root pitches it +90 deg): legs out behind, tops of the feet
	# on the mat, arms limp by the sides, head turned to the side. Body front = -y in the
	# world, so a point on the mat has body z = pelvis z + (pelvis height - its radius).
	p = prone_ko
	p.assign(st)
	_torso(p, Vector3(0.0, 0.92, 0.0), Vector3(0.0, 0.0, 0.0), Vector3(-0.12, 0.0, 0.0),
			Vector3(-0.35, 1.15, 0.0), 1.0)
	_s(p, FighterPose.CLAV_L, Vector3(-0.05, 0.05, 0.0))
	_s(p, FighterPose.CLAV_R, Vector3(-0.05, 0.05, 0.0))
	_leg(p, 0, Vector3(0.17, 0.08, 0.03), Vector3(0.1, 0.0, 1.0), Vector3(0.0, 0.3, 0.0), 1.0)
	_leg(p, 1, Vector3(-0.2, 0.1, 0.04), Vector3(-0.1, 0.0, 1.0), Vector3(0.0, -0.3, 0.0), 1.0)
	_s(p, FighterPose.TOES, Vector3.ZERO)
	var mat := R_PELVIS - POST_Y
	_arm(p, 0, Vector3(0.3, 0.86, mat), Vector3(0.5, 0.0, -1.0), Vector3(1.4, 0.3, 0.0))
	_arm(p, 1, Vector3(-0.32, 0.9, mat), Vector3(-0.5, 0.0, -1.0), Vector3(-1.4, 0.3, 0.0))


## Get-up keys.
func _build_getup(st: FighterPose) -> void:
	var lead: Vector3 = st.v[FighterPose.FOOT_L]
	var rear: Vector3 = st.v[FighterPose.FOOT_R]
	# Anticipation: from hands and knees the hips rock back over the heels, hands stay posted,
	# eyes come up to the opponent.
	var p := gk_rock
	p.assign(quad)
	# The knees stay exactly where they were on hands and knees; the hips go back as far as
	# the posted hands still reach (the torso tilts up as they do).
	var kq0 := _knee_point(quad, 0)
	var kq1 := _knee_point(quad, 1)
	var back := 0.0
	var pitch := 1.2
	while back < 0.2:
		_torso(p, Vector3(0.0, 0.5, -0.12 - back), Vector3(pitch, -0.1, 0.0), Vector3(0.2, 0.0, 0.0),
				Vector3(0.1, 0.0, 0.0), 0.8)
		_fit_hip_to_knees(p, kq0, kq1)
		var ok := true
		for s in 2:
			var reach := (rig.arm_l1[s] + rig.arm_l2[s]) * 0.97
			if rig.fk_shoulder(p, s).distance_to(quad.v[FighterPose.HAND_L + s]) > reach:
				ok = false
		if not ok:
			back -= 0.01
			_torso(p, Vector3(0.0, 0.5, -0.12 - back), Vector3(pitch + 0.02, -0.1, 0.0), Vector3(0.2, 0.0, 0.0),
					Vector3(0.1, 0.0, 0.0), 0.8)
			_fit_hip_to_knees(p, kq0, kq1)
			break
		back += 0.01
		pitch -= 0.02
	_kneel_at(p, 0, kq0, Vector2(0.05, -1.0), KNEEL_ANKLE)
	_kneel_at(p, 1, kq1, Vector2(-0.05, -1.0), KNEEL_ANKLE)
	for s in 2:
		var sg := 1.0 if s == 0 else -1.0
		_arm(p, s, quad.v[FighterPose.HAND_L + s], Vector3(0.5 * sg, 0.2, -1.0), Vector3(0.0, 0.9, 0.0))

	# Lead foot posted exactly on its stance spot, rear knee still down, lead hand pushing on
	# the lead knee, rear hand leaving the mat.
	p = gk_post
	p.assign(st)
	_torso(p, Vector3(-0.02, 0.5, -0.06), Vector3(0.65, -0.3, 0.0), Vector3(0.3, -0.05, 0.0),
			Vector3(0.05, 0.0, 0.0), 0.9)
	_fit_hip_to_knees(p, kq1, kq1, 1)
	_s(p, FighterPose.TOES, Vector3.ZERO)
	_kneel_at(p, 1, kq1, Vector2(-0.05, -1.0), 0.13, true)
	_leg(p, 0, lead, Vector3(0.3, 0.2, 1.0), st.v[FighterPose.FOOT_L_ROT])
	var kl := _knee_point(p, 0)
	_arm(p, 0, kl + Vector3(0.05, 0.1, 0.05), Vector3(0.7, -0.3, -0.6), Vector3(0.0, 0.8, 0.0))
	_arm(p, 1, rig.fk_shoulder(p, 1) + Vector3(-0.05, -0.32, 0.22), Vector3(-0.7, -0.6, -0.3))

	# Both feet on their stance spots, rising out of a deep crouch, guard coming back.
	p = gk_rise
	p.assign(st)
	_torso(p, Vector3(-0.01, 0.66, -0.06), Vector3(0.5, -0.45, 0.0), Vector3(0.25, -0.1, 0.0),
			Vector3(0.1, 0.0, 0.0), 0.9)
	_leg(p, 0, lead, Vector3(0.3, 0.0, 1.0), st.v[FighterPose.FOOT_L_ROT])
	_leg(p, 1, rear, st.v[FighterPose.KNEE_R], st.v[FighterPose.FOOT_R_ROT])
	_s(p, FighterPose.TOES, st.v[FighterPose.TOES])
	var hd := rig.fk_head(p)
	_arm(p, 0, hd + Vector3(0.12, -0.3, 0.22), Vector3(0.5, -1.0, -0.2))
	_arm(p, 1, hd + Vector3(-0.1, -0.3, 0.14), Vector3(-0.5, -1.0, -0.1))

	# Technical stand-up from the back. Sitting up (pivoting about the seat): right hand
	# posted behind, left foot planted on its stance spot (base), right leg out, left forearm
	# guarding the face, eyes on the opponent.
	p = gb_sit
	p.assign(st)
	_torso(p, Vector3(0.0, 0.12, -0.3), Vector3(-0.62, 0.25, -0.1), Vector3(0.15, -0.1, 0.0),
			Vector3(0.0, 0.0, 0.0), 0.9)
	_fit_seat(p)
	_leg(p, 0, lead, Vector3(0.4, 0.3, 1.0), Vector3(-0.15, -0.2, 0.0))
	_leg(p, 1, Vector3(-0.2, 0.09, 0.38), Vector3(-0.3, 1.0, 0.2), Vector3(-0.4, -0.2, 0.0))
	_s(p, FighterPose.TOES, Vector3.ZERO)
	_post(p, 1, Vector2(-0.12, -0.28), Vector3(-0.6, 0.0, -1.0), "gb_sit")
	_arm(p, 0, rig.fk_head(p) + Vector3(0.06, -0.18, 0.16), Vector3(0.8, -0.6, -0.2))

	# Hips up off the mat on the posted hand and the base foot; the right leg swings back
	# underneath (foot off the mat).
	p = gb_lift
	p.assign(gb_sit)
	_torso(p, Vector3(-0.04, 0.4, -0.3), Vector3(0.15, 0.1, -0.2), Vector3(0.25, -0.1, 0.0),
			Vector3(0.05, 0.0, 0.0), 0.9)
	_leg(p, 1, Vector3(-0.18, 0.16, -0.22), Vector3(-0.3, 0.2, 1.0), Vector3(0.6, -0.3, 0.0))
	var hpost: Vector3 = gb_sit.v[FighterPose.HAND_R]
	_arm(p, 1, hpost, Vector3(-0.6, 0.0, -1.0), Vector3(0.0, 0.9, 0.0))
	_arm(p, 0, rig.fk_head(p) + Vector3(0.1, -0.25, 0.2), Vector3(0.8, -0.6, -0.2))

	# Rear foot planted on its stance spot, hand off the mat, low base, guard up.
	p = gb_base
	p.assign(st)
	_torso(p, Vector3(-0.02, 0.6, -0.12), Vector3(0.45, -0.4, 0.0), Vector3(0.22, -0.1, 0.0),
			Vector3(0.1, 0.0, 0.0), 0.9)
	_leg(p, 0, lead, Vector3(0.35, 0.1, 1.0), st.v[FighterPose.FOOT_L_ROT])
	_leg(p, 1, rear, st.v[FighterPose.KNEE_R], st.v[FighterPose.FOOT_R_ROT])
	_s(p, FighterPose.TOES, st.v[FighterPose.TOES])
	hd = rig.fk_head(p)
	_arm(p, 0, hd + Vector3(0.12, -0.26, 0.2), Vector3(0.5, -1.0, -0.2))
	# The posting hand is only on its way up (it left the mat late): the guard closes in the rise.
	_arm(p, 1, hd + Vector3(-0.2, -0.5, 0.02), Vector3(-0.6, -0.4, -1.0))


# -----------------------------------------------------------------------------
# Easing and root
# -----------------------------------------------------------------------------

static func _smooth(x: float) -> float:
	if x <= 0.0:
		return 0.0
	if x >= 1.0:
		return 1.0
	return x * x * (3.0 - 2.0 * x)


static func _ease(e: int, x: float) -> float:
	x = clampf(x, 0.0, 1.0)
	match e:
		E_OUT:
			return 1.0 - (1.0 - x) * (1.0 - x)
		E_IN:
			return x * x
		E_LINEAR:
			return x
		E_FALL:
			return 0.6 * x * x + 0.4 * x * x * (3.0 - 2.0 * x)
		E_SMOOTHER:
			return x * x * x * (x * (x * 6.0 - 15.0) + 10.0)
	return x * x * (3.0 - 2.0 * x)


static func _blend_root(a: Transform3D, b: Transform3D, t: float) -> Transform3D:
	var q := a.basis.get_rotation_quaternion().slerp(b.basis.get_rotation_quaternion(), t)
	return Transform3D(Basis(q), a.origin.lerp(b.origin, t))


## Root that puts pose p's pelvis at world position `pel` with rotation `rot`. The model
## origin goes on the mat right under the pelvis (so the skeleton's root bone never ends up
## below the mat when the body is tipped); p's positional goals are shifted to match (a pure
## translation of the body-space pose, nothing moves in the world).
static func _root_at(rot: Basis, pel: Vector3, p: FighterPose) -> Transform3D:
	var o := Vector3(pel.x, 0.0, pel.z)
	var want := rot.inverse() * (pel - o)
	var d := want - (p.v[FighterPose.HIP_POS] + p.v[FighterPose.ADD_HIP_POS])
	if d.length_squared() > 1e-12:
		for ch: int in POS_CHANNELS:
			p.v[ch] += d
	return Transform3D(rot, o)


const POS_CHANNELS: Array[int] = [FighterPose.HIP_POS, FighterPose.HAND_L, FighterPose.HAND_R,
		FighterPose.FOOT_L, FighterPose.FOOT_R]


static func _pel(p: FighterPose) -> Vector3:
	return p.v[FighterPose.HIP_POS] + p.v[FighterPose.ADD_HIP_POS]


## Lying-on-the-back rotation: tipped back, yawed and rolled onto a hip towards `sd`.
static func back_basis(sd: float) -> Basis:
	return Basis(Vector3.UP, sd * 0.35) * Basis(Vector3.RIGHT, -PI * 0.5) * Basis(Vector3.UP, -sd * 0.3)


## Face-down rotation, twisted by `sgn` (falls turning away from the opponent's line).
static func face_basis(sgn: float) -> Basis:
	return Basis(Vector3.UP, sgn * 0.8) * Basis(Vector3.RIGHT, PI * 0.5) * Basis(Vector3.UP, sgn * 0.35)


## On the side (sgn +1: on the left side, head to the fighter's left).
static func side_basis(sgn: float) -> Basis:
	return Basis(Vector3.UP, -0.25 * sgn) * Basis(Vector3.BACK, -PI * 0.5 * sgn)


## Kept for callers of the old API: root of the plain back-lying pose.
static func back_root(side_amt: float) -> Transform3D:
	return Transform3D(Basis.from_euler(Vector3(-PI * 0.5, side_amt * 0.3, 0.0), EULER_ORDER_YXZ),
			Vector3(side_amt * 0.35, 0.14, 0.0))


static func side_root(sgn: float) -> Transform3D:
	return Transform3D(side_basis(sgn), Vector3(-0.92 * sgn, 0.26, 0.22))


# -----------------------------------------------------------------------------
# Variant selection
# -----------------------------------------------------------------------------

## Picks the fall variant once per fall, from the state at its start (the hit that caused it
## is still in hit_zone for the whole fall: HIT_MEMORY > FALL_TIME).
func _latch(anim: CombatAnimState, standing: FighterPose, t := -1.0) -> void:
	var st := anim.down_state
	var dt := maxf(anim.down_time, 0.0)
	# Not evaluated for a while (standing in between, a fight reset): a new fall.
	var gap := t >= 0.0 and (t - _last_t > 0.1 or t < _last_t - 1e-6)
	if t >= 0.0:
		_last_t = t
	var fresh := st == &"falling" and (_last_state != &"falling" or dt + 1e-4 < _last_dt or gap)
	var changed := _latched and (anim.fall_kind != _l_kind or anim.ko != _l_ko)
	if fresh or changed or gap or not _latched or (st != &"" and _last_state == &"" and st != &"falling"):
		_latched = true
		_latch_id += 1
		_l_kind = anim.fall_kind
		_l_ko = anim.ko
		_fall_side = clampf(anim.fall_side, -1.0, 1.0)
		fall_sgn = 1.0 if _fall_side >= 0.0 else -1.0
		hurt_leg = clampi(anim.limp_leg, 0, 1)
		if anim.fall_kind == &"front":
			if anim.ko:
				variant = V_FACE_KO
			elif anim.hit_zone == &"head":
				variant = V_FLASH
			elif anim.hit_zone == &"legs" or (anim.hit_zone != &"body" and anim.limp >= 0.99):
				variant = V_LEG
			else:
				variant = V_BODY
		else:
			variant = V_BACK_KO if anim.ko else V_BACK
		# Stopped on the ground (referee stoppage in a grapple position): the sim puts the
		# fighter straight into &"down" without a fall; the down timeline skips the fall.
		_grounded = st == &"down" and dt < 0.5 and anim.ko \
				and (anim.grapple != &"" or anim.grapple_prev != &"")
		# Knocked out from underneath while on top: released into &"down", slumps off onto
		# his side (no come-round, no grounded start).
		if st == &"down" and dt < 0.5 and anim.ko and anim.grapple == &"" and anim.grapple_prev_role == &"top":
			variant = V_TOP_KO
			_grounded = false
		_have_feet = standing != null and st == &"falling"
		if _have_feet:
			for s in 2:
				_feet[s] = standing.v[FighterPose.FOOT_L + s]
				_feet[2 + s] = standing.v[FighterPose.FOOT_L_ROT + s]
			var tz: Vector3 = standing.v[FighterPose.TOES]
			_feet[4] = tz
	if st == &"down":
		_last_down_dt = dt
	_last_state = st
	_last_dt = dt


## Key pose with the feet replaced by the ones the fighter stood on when the fall began
## (planted feet do not move while the knees give).
func _planted(src: FighterPose, dst: FighterPose, mask: int) -> FighterPose:
	dst.assign(src)
	if not _have_feet:
		return dst
	for s in 2:
		if mask & (1 << s):
			dst.v[FighterPose.FOOT_L + s] = _feet[s]
			dst.v[FighterPose.FOOT_L_ROT + s] = _feet[2 + s]
	if mask == 3:
		dst.v[FighterPose.TOES] = _feet[4]
	return dst


# -----------------------------------------------------------------------------
# Lying poses
# -----------------------------------------------------------------------------

## Lying pose (end of the fall) into `out`, returns its root transform.
func lying(anim: CombatAnimState, out: FighterPose) -> Transform3D:
	_latch(anim, null)
	return _lying(out)


func _lying(out: FighterPose) -> Transform3D:
	var rt := _lying_raw(out)
	# Elbows and knees rest ON the mat (turned about the limb axis) instead of propping the
	# body up off it; built into the lying key, so falls and get-ups blend from it.
	for s in 2:
		_limb_floor(out, rt, s, false)
		_limb_floor(out, rt, s, true)
	return rt


func _lying_raw(out: FighterPose) -> Transform3D:
	match variant:
		V_BODY:
			out.assign(side_on[0 if fall_sgn > 0.0 else 1])
			return _root_at(side_basis(fall_sgn), Vector3(-0.28 * fall_sgn, R_PELVIS, -0.02), out)
		V_TOP_KO:
			out.assign(ko_side[0 if fall_sgn > 0.0 else 1])
			return _root_at(side_basis(fall_sgn), Vector3(0.3 * fall_sgn, R_PELVIS, -0.05), out)
		V_FLASH:
			out.assign(ff_touch)
			return Transform3D.IDENTITY
		V_LEG:
			out.assign(quad_leg[hurt_leg])
			return Transform3D.IDENTITY
		V_FACE_KO:
			out.assign(prone_ko)
			return _root_at(face_basis(fall_sgn), _face_pel(), out)
		V_BACK_KO:
			out.assign(lie_back_ko)
			var nk: Vector3 = out.v[FighterPose.NECK_ROT]
			out.v[FighterPose.NECK_ROT] = Vector3(nk.x, nk.y * fall_sgn, nk.z * fall_sgn)
			return _root_at(ko_basis(_fall_side), Vector3(_fall_side * 0.14, R_PELVIS - 0.01, KO_PEL_Z.y), out)
	out.assign(lie_back)
	return _root_at(back_basis(_fall_side), Vector3(_fall_side * 0.12, R_PELVIS - 0.01, -0.42), out)


## Face-down pelvis: a thigh's length ahead of the knees along the twisted fall direction.
func _face_pel() -> Vector3:
	var d := Basis(Vector3.UP, fall_sgn * 0.8) * Vector3(0.0, 0.0, 1.0)
	var k := _fk_knee_mid
	return Vector3(k.x + d.x * 0.42, R_PELVIS - 0.01, k.z + d.z * 0.42)


# -----------------------------------------------------------------------------
# Evaluation
# -----------------------------------------------------------------------------

## Fall timeline length (s) per variant: FALL_TIME plus the landing / settle in &"down".
func fall_length() -> float:
	match variant:
		V_BODY:
			return 1.45
		V_LEG:
			return 0.98
		V_TOP_KO:
			return 1.15
		V_FACE_KO:
			return 1.05
		V_FLASH:
			return 0.68
		V_BACK_KO:
			return 1.3
	return 1.1


## Evaluates the down pose for the current down_state. `standing` is the live standing pose
## (start of the fall / end of the get-up). Writes the body pose into `out` and returns the
## root transform. `t` = animation time (breathing / attempts).
func evaluate(anim: CombatAnimState, standing: FighterPose, out: FighterPose, t: float) -> Transform3D:
	_latch(anim, standing, t)
	var dt := maxf(anim.down_time, 0.0)
	var root := Transform3D.IDENTITY
	# Hands kept off the own body while lying and getting up (falls are left to their keys:
	# the parts move too fast there for a push-off without pops).
	_off_body = anim.down_state == &"getting_up" or (anim.down_state == &"down" and (_grounded or FALL_TIME + dt >= fall_length()))
	# KO looseness: springs run on the fall timeline (before the keys are evaluated for this
	# frame: the integration evaluates the timeline itself).
	var sec_tau := -1.0
	if _sec_active() and not _grounded and (anim.down_state == &"falling" or anim.down_state == &"down"):
		sec_tau = dt if anim.down_state == &"falling" else FALL_TIME + dt
		if sec_tau < fall_length() + SEC_TAIL:
			_sec_advance(standing, sec_tau, t, _latch_id)
		else:
			sec_tau = -1.0
	match anim.down_state:
		&"falling":
			root = _fall(standing, out, dt, t)
		&"down":
			var fl := fall_length()
			# Stopped on the ground (no fall): the timeline starts at the lying pose.
			# (A top fighter knocked out from underneath slumps off from the grapple pose: his
			# timeline starts at the release.)
			var tau := fl + dt if _grounded else (dt if variant == V_TOP_KO else FALL_TIME + dt)
			var since := tau - fl
			if tau < fl:
				root = _fall(standing, out, tau, t)
			elif anim.ko and (variant == V_BACK_KO or variant == V_FACE_KO) and since >= _come_at():
				# After the fight: comes round, sits up and stays sitting.
				root = _come_round(out, since)
				_down_life(anim, out, t, dt)
			else:
				root = _lying(out)
				_down_life(anim, out, t, dt, _smooth(since / 0.4))
				if variant == V_BACK_KO and not _grounded:
					_fence(out, root, since)
		&"getting_up":
			if anim.ko:
				root = _lying(out)
			else:
				var u := clampf(dt / GETUP_TIME, 0.0, 1.0)
				root = _getup(anim, standing, out, u, t)
		_:
			out.assign(standing)
			return Transform3D.IDENTITY
	if sec_tau >= 0.0:
		_sec_apply(out, root, sec_tau)
	for s in 2:
		_safe_pole(out, s)
		# Reach: an interpolated hand beyond arm length would leave the arm locked straight and
		# the elbow would snap when it comes back into reach; it is eased in (C1) instead.
		var sh := rig.fk_shoulder(out, s)
		var hv: Vector3 = (out.v[FighterPose.HAND_L + s] as Vector3) - sh
		var reach := (rig.arm_l1[s] + rig.arm_l2[s]) * 0.98
		var knee := 0.06
		var hd := hv.length()
		if hd > reach - knee:
			out.v[FighterPose.HAND_L + s] = sh + hv * ((reach - knee * exp(-(hd - reach + knee) / knee)) / hd)
		var hip := rig.fk_hip(out, s)
		var fv: Vector3 = (out.v[FighterPose.FOOT_L + s] as Vector3) - hip
		var lreach := (rig.leg_l1[s] + rig.leg_l2[s]) * 0.995
		var lk := 0.03
		var fd := fv.length()
		if fd > lreach - lk:
			out.v[FighterPose.FOOT_L + s] = hip + fv * ((lreach - lk * exp(-(fd - lreach + lk) / lk)) / fd)
		if _off_body:
			_hand_off_body(out, s)
		# A hand never goes through the mat between keys (the fingers reach below the fist).
		var hw: Vector3 = root * (out.v[FighterPose.HAND_L + s] as Vector3)
		if hw.y < POST_Y + HAND_SOFT_R:
			# C1 soft floor: the hand eases onto the mat height instead of being clipped.
			hw.y = POST_Y + HAND_SOFT_R * exp((hw.y - POST_Y) / HAND_SOFT_R - 1.0)
			out.v[FighterPose.HAND_L + s] = root.affine_inverse() * hw
		# Feet swinging down onto the mat touch down softly instead of being clipped by the
		# floor clamp (C1 soft floor below the lowest legitimate ankle height, KNEEL_ANKLE).
		var fw: Vector3 = root * (out.v[FighterPose.FOOT_L + s] as Vector3)
		if fw.y < FOOT_SOFT_MIN + FOOT_SOFT_R:
			fw.y = FOOT_SOFT_MIN + FOOT_SOFT_R * exp((fw.y - FOOT_SOFT_MIN) / FOOT_SOFT_R - 1.0)
			out.v[FighterPose.FOOT_L + s] = root.affine_inverse() * fw
		if variant == V_BACK_KO and sec_tau >= KO_SEAT:
			# Loose limbs land ON the mat: an elbow or a knee that would go under it turns up
			# (otherwise the whole body would be lifted off the mat to clear it).
			_limb_floor(out, root, s, false)
			_limb_floor(out, root, s, true)
	return root


# -----------------------------------------------------------------------------
# Key track: cubic Hermite (Catmull-Rom) through timed keys, continuous velocity through
# every key except where a key says stop (a contact: velocity zero there).
# -----------------------------------------------------------------------------

const STOP_ALL := 1
## The pelvis stops vertically at this key (seat / knees hit the mat), the rest flows on.
const STOP_PEL := 2
## The segment ending at this key turns the body about the knees (see _tk_eval).
const ARC_KNEES := 4
## The pelvis FALLS onto the mat at this key: it comes in with IMPACT_PEL x the mean speed of
## the segment and stops dead (vertically), instead of easing to a stop.
const HIT_PEL := 8
## The same for the rotation of the body (the back slaps the mat) and for the neck (the head
## whips back onto it).
const HIT_ROT := 16
const HIT_NECK := 32
const IMPACT := 1.5
const IMPACT_PEL := 1.22
const TK_MAX := 8
var _tk_t := PackedFloat32Array()
var _tk_p: Array[FighterPose] = []
var _tk_q: Array[Quaternion] = []
var _tk_pel := PackedVector3Array()
var _tk_f := PackedInt32Array()
var _tk_n := 0
var _tk_rel := PackedVector3Array()
var _pool: Array[FighterPose] = []


func _tk_clear() -> void:
	if _tk_t.size() < TK_MAX:
		_tk_t.resize(TK_MAX)
		_tk_pel.resize(TK_MAX)
		_tk_f.resize(TK_MAX)
		_tk_rel.resize(TK_MAX * 2)
		_tk_p.resize(TK_MAX)
		_tk_q.resize(TK_MAX)
		for i in 6:
			_pool.append(FighterPose.new())
	_tk_n = 0


func _tk_add(time: float, p: FighterPose, rot: Basis, pel: Vector3, flags := 0) -> void:
	var i := _tk_n
	_tk_t[i] = time
	_tk_p[i] = p
	_tk_q[i] = rot.get_rotation_quaternion()
	_tk_pel[i] = pel
	_tk_f[i] = flags
	_tk_n += 1


## Hermite through p1 -> p2 (knot times t0..t3) at x. Tangents are Catmull-Rom, limited per
## component so a key that is a turning point is not overshot (monotone between keys).
static func _herm(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, t0: float, t1: float, t2: float,
		t3: float, x: float, z1: bool, z2: bool) -> Vector3:
	if p1.is_equal_approx(p2):
		return p1
	var h := t2 - t1
	var m1 := Vector3.ZERO if z1 or t2 - t0 < 1e-5 else (p2 - p0) / (t2 - t0)
	var m2 := Vector3.ZERO if z2 or t3 - t1 < 1e-5 else (p3 - p1) / (t3 - t1)
	var dl := (p2 - p1) / maxf(h, 1e-5)
	for k in 3:
		m1[k] = _limit_tan(m1[k], (p1[k] - p0[k]), dl[k])
		m2[k] = _limit_tan(m2[k], dl[k], (p3[k] - p2[k]))
	var x2 := x * x
	var x3 := x2 * x
	return p1 * (2.0 * x3 - 3.0 * x2 + 1.0) + m1 * (h * (x3 - 2.0 * x2 + x)) \
			+ p2 * (-2.0 * x3 + 3.0 * x2) + m2 * (h * (x3 - x2))


## Segment p1 -> p2 that starts from rest after a hit (from_hit) and / or runs into one
## (into_hit: end speed `gain` x the mean speed, no braking).
static func _hit(p0: Vector3, p1: Vector3, p2: Vector3, t0: float, t1: float, t2: float, x: float,
		from_hit: bool, into_hit: bool, gain := IMPACT) -> Vector3:
	var h := maxf(t2 - t1, 1e-5)
	var dl := (p2 - p1) / h
	var m1 := Vector3.ZERO if from_hit or t2 - t0 < 1e-5 or t1 - t0 < 1e-5 else (p2 - p0) / (t2 - t0)
	for k in 3:
		m1[k] = _limit_tan(m1[k], p1[k] - p0[k], dl[k])
	var m2 := dl * gain if into_hit else Vector3.ZERO
	var x2 := x * x
	var x3 := x2 * x
	return p1 * (2.0 * x3 - 3.0 * x2 + 1.0) + m1 * (h * (x3 - 2.0 * x2 + x)) \
			+ p2 * (-2.0 * x3 + 3.0 * x2) + m2 * (h * (x3 - x2))


static func _limit_tan(m: float, before: float, after_slope: float) -> float:
	# Turning point (direction changes) or flat neighbour: stop there.
	if before * after_slope <= 0.0:
		return 0.0
	# Never steeper than 2x the chord slope of the segment (no overshoot).
	return clampf(m, -2.0 * absf(after_slope), 2.0 * absf(after_slope))


## Evaluates the track at time `tau` into `out`; returns the root.
func _tk_eval(out: FighterPose, tau: float) -> Transform3D:
	var n := _tk_n
	if tau >= _tk_t[n - 1]:
		out.assign(_tk_p[n - 1])
		return _root_at(Basis(_tk_q[n - 1]), _tk_pel[n - 1], out)
	var i := 0
	while i < n - 2 and tau >= _tk_t[i + 1]:
		i += 1
	var i0 := maxi(i - 1, 0)
	var i3 := mini(i + 2, n - 1)
	var t0 := _tk_t[i0]
	var t1 := _tk_t[i]
	var t2 := _tk_t[i + 1]
	var t3 := _tk_t[i3]
	var x := clampf((tau - t1) / maxf(t2 - t1, 1e-5), 0.0, 1.0)
	var a0 := _tk_p[i0]
	var a1 := _tk_p[i]
	var a2 := _tk_p[i + 1]
	var a3 := _tk_p[i3]
	var z1 := i == 0 or (_tk_f[i] & STOP_ALL) != 0
	var z2 := i + 1 == n - 1 or (_tk_f[i + 1] & STOP_ALL) != 0
	# Raw channels (all keys are in the unshifted body frame; _root_at shifts the result).
	for c in FighterPose.COUNT:
		out.v[c] = _herm(a0.v[c], a1.v[c], a2.v[c], a3.v[c], t0, t1, t2, t3, x, z1, z2)
	if (_tk_f[i] | _tk_f[i + 1]) & HIT_NECK:
		out.v[FighterPose.NECK_ROT] = _hit(a0.v[FighterPose.NECK_ROT], a1.v[FighterPose.NECK_ROT],
				a2.v[FighterPose.NECK_ROT], t0, t1, t2, x, (_tk_f[i] & HIT_NECK) != 0, (_tk_f[i + 1] & HIT_NECK) != 0)
	# Elbow / knee poles: directions, turned (slerp) rather than blended through zero.
	var xs := x * x * (3.0 - 2.0 * x)
	for pc: int in [FighterPose.ELBOW_L, FighterPose.ELBOW_R, FighterPose.KNEE_L, FighterPose.KNEE_R]:
		var pa := (a1.v[pc] as Vector3)
		var pb := (a2.v[pc] as Vector3)
		if pa.length_squared() > 1e-8 and pb.length_squared() > 1e-8:
			pa = pa.normalized()
			pb = pb.normalized()
			if pa.dot(pb) > -0.999:
				out.v[pc] = pa.slerp(pb, xs)
	# Hands: relative to their shoulder, so a swinging arm goes around the body; a hand
	# planted on the mat (same world spot in both keys, identity roots) stays put.
	for s in 2:
		var ch := FighterPose.HAND_L + s
		var ha: Vector3 = a1.v[ch]
		var hb: Vector3 = a2.v[ch]
		if absf(ha.y - POST_Y) < 0.01 and absf(hb.y - POST_Y) < 0.01 \
				and Vector2(ha.x - hb.x, ha.z - hb.z).length() < 0.03:
			continue
		var r0: Vector3 = (a0.v[ch] as Vector3) - rig.fk_shoulder(a0, s)
		var r1: Vector3 = (a1.v[ch] as Vector3) - rig.fk_shoulder(a1, s)
		var r2: Vector3 = (a2.v[ch] as Vector3) - rig.fk_shoulder(a2, s)
		var r3: Vector3 = (a3.v[ch] as Vector3) - rig.fk_shoulder(a3, s)
		# Direction and reach interpolated apart: the hand arcs around the shoulder instead
		# of cutting in towards it (a folded-up arm leaves the elbow undefined).
		var rh := _herm(r0, r1, r2, r3, t0, t1, t2, t3, x, z1, z2)
		var ln := _herm(Vector3(r0.length(), 0, 0), Vector3(r1.length(), 0, 0), Vector3(r2.length(), 0, 0),
				Vector3(r3.length(), 0, 0), t0, t1, t2, t3, x, z1, z2).x
		if rh.length() > 0.02:
			rh = rh.normalized() * ln
		out.v[ch] = rig.fk_shoulder(out, s) + rh
	# Root rotation: slerp with a Hermite-shaped parameter (angular speed carried through).
	var q1 := _tk_q[i]
	var q2 := _tk_q[i + 1]
	var ang := q1.angle_to(q2)
	var s := x
	if ang > 1e-4:
		var v1 := 0.0 if z1 or t2 - t0 < 1e-5 else (_tk_q[i0].angle_to(q1) + ang) / (t2 - t0)
		var v2 := 0.0 if z2 or t3 - t1 < 1e-5 else (ang + q2.angle_to(_tk_q[i3])) / (t3 - t1)
		var h := t2 - t1
		if _tk_f[i] & HIT_ROT:
			v1 = 0.0
		if _tk_f[i + 1] & HIT_ROT:
			v2 = IMPACT * ang / h
		var x2 := x * x
		var x3 := x2 * x
		s = (-2.0 * x3 + 3.0 * x2) + (v1 * h / ang) * (x3 - 2.0 * x2 + x) + (v2 * h / ang) * (x3 - x2)
	var q := q1.slerp(q2, s)
	# Pelvis world path.
	var zp2 := z2 or (_tk_f[i + 1] & STOP_PEL) != 0
	var zp1 := z1 or (_tk_f[i] & STOP_PEL) != 0
	var pel := _herm(_tk_pel[i0], _tk_pel[i], _tk_pel[i + 1], _tk_pel[i3], t0, t1, t2, t3, x, zp1, zp2)
	if zp1 != z1 or zp2 != z2:
		# STOP_PEL only stops the vertical motion: horizontal flows on.
		var pf := _herm(_tk_pel[i0], _tk_pel[i], _tk_pel[i + 1], _tk_pel[i3], t0, t1, t2, t3, x, z1, z2)
		pel = Vector3(pf.x, pel.y, pf.z)
	if (_tk_f[i] | _tk_f[i + 1]) & HIT_PEL:
		pel.y = _hit(_tk_pel[i0], _tk_pel[i], _tk_pel[i + 1], t0, t1, t2, x, (_tk_f[i] & HIT_PEL) != 0,
				(_tk_f[i + 1] & HIT_PEL) != 0, IMPACT_PEL).y
	if (_tk_f[i + 1] & ARC_KNEES) != 0:
		# Rolling up onto the knees: the body turns about the knees (they stay near the mat),
		# so the pelvis travels on an arc around them instead of the knees swinging through
		# the floor about the pelvis.
		var ka := Basis(q1) * (_knee_mid(a1) - _pel(a1)) + _tk_pel[i]
		var kb := Basis(q2) * (_knee_mid(a2) - _pel(a2)) + _tk_pel[i + 1]
		var kw := ka.lerp(kb, s)
		pel = kw + (_tk_pel[i] - ka).slerp(_tk_pel[i + 1] - kb, s)
	if q1.is_equal_approx(Quaternion.IDENTITY) and q2.is_equal_approx(Quaternion.IDENTITY):
		# Upright keys: the pelvis is exactly where the body-space pose puts it, so planted
		# feet stay planted (separately limited curves would drift apart).
		if (_tk_f[i] | _tk_f[i + 1]) & HIT_PEL:
			out.v[FighterPose.HIP_POS] = pel - (out.v[FighterPose.ADD_HIP_POS] as Vector3)
		pel = _pel(out)
	return _root_at(Basis(q), pel, out)


func _scratch(k: int, src: FighterPose, mask: int) -> FighterPose:
	return _planted(src, _pool[k], mask)


func _fall(standing: FighterPose, out: FighterPose, tau: float, t: float) -> Transform3D:
	var I := Basis.IDENTITY
	var lr := _lying(_c)
	var lp := lr * _pel(_c)
	var land := 0.0
	var amp := 1.0
	_tk_clear()
	var s0 := top_kneel if variant == V_TOP_KO else standing
	_tk_add(0.0, s0, I, _pel(s0))
	match variant:
		V_BACK_KO:
			return _fall_back_ko(out, tau, lr, lp)
		V_BACK:
			# Knees first (no anticipation in a knockdown), drops onto the seat, posts a hand,
			# rolls back over the seat.
			var k1 := _scratch(0, bk_buckle, 3)
			var k2 := _scratch(1, bk_sit[1 if _fall_side < 0.0 else 0], 1)
			_tk_add(0.2, k1, I, _pel(k1))
			_tk_add(0.52, k2, I, _pel(k2), STOP_PEL)
			land = 0.9
		V_BODY:
			# Rear knee, lead knee, folds over the liver, posts a hand, topples onto the side.
			var k1 := _scratch(0, fb_knee, 1)
			_tk_add(0.3, k1, I, _pel(k1), STOP_PEL)
			_tk_add(0.56, fb_kneel, I, _pel(fb_kneel), STOP_PEL)
			_tk_add(0.8, fb_post, I, _pel(fb_post))
			land = 1.22
			amp = 0.6
		V_LEG:
			# The dead leg folds, its knee hits, the hands catch.
			var s := hurt_leg
			var k1 := _scratch(0, fl_buckle[s], 3)
			var k2 := _scratch(1, fl_knee[s], 2 if s == 0 else 1)
			_tk_add(0.16, k1, I, _pel(k1))
			_tk_add(0.44, k2, I, _pel(k2), STOP_PEL)
			land = 0.74
			amp = 0.5
		V_FLASH:
			# Head shot, the legs go for an instant: dips, the rear knee lands first (the
			# pelvis stops on it), then the trunk folds a little and the lead glove reaches
			# down (no collapse), head up.
			# (From one knee, at the other one's legs in the clinch, there is nothing left to dip.)
			var k1 := _scratch(0, ff_dip, 3)
			if _pel(s0).y > _pel(k1).y:
				_tk_add(0.17, k1, I, _pel(k1))
			_tk_add(0.34, ff_knee, I, _pel(ff_knee), STOP_PEL)
			land = 0.52
			amp = 0.3
		V_TOP_KO:
			# Knocked out from underneath while on top: the trunk folds forward and topples
			# off to the side (fall_sgn, away from the winner), limp, onto that side.
			var sg := fall_sgn
			var tip := Basis(Vector3(0.0, 0.0, 1.0), -sg * 0.75) * Basis(Vector3(1.0, 0.0, 0.0), 0.3)
			_tk_add(0.4, top_slump, tip, _pel(top_slump) + Vector3(0.12 * sg, -0.1, 0.04))
			land = 0.85
			amp = 0.9
		V_FACE_KO:
			# Knees buckle, knees hit, timbers face first over them (the pelvis swings on an
			# arc about the knees), no arm braking.
			var k1 := _scratch(0, fk_buckle, 3)
			if _pel(s0).y > _pel(k1).y:
				_tk_add(0.15, k1, I, _pel(k1))
			_tk_add(0.36, fk_knees, I, _pel(fk_knees), STOP_PEL)
			var mid := _pool[2]
			_lerp(mid, fk_knees, _c, 0.45)
			var k := _fk_knee_mid
			var q := Quaternion.IDENTITY.slerp(lr.basis.get_rotation_quaternion(), 0.4)
			var pm := k + (_pel(fk_knees) - k).slerp(lp - k, 0.4)
			_tk_add(0.56, mid, Basis(q), pm)
			land = 0.7
			amp = 1.2
	_tk_add(land, _c, lr.basis, lp, STOP_ALL)
	if tau < land:
		var root := _tk_eval(out, tau)
		if variant == V_BACK and tau > 0.52:
			# The posted hand comes round the hip on its way up, not through it.
			var h := 1 if _fall_side < 0.0 else 0
			var up := sin(PI * (tau - 0.52) / (land - 0.52))
			out.v[FighterPose.HAND_L + h] += Vector3(ROUND_HIP.x * (1.0 - 2.0 * h), ROUND_HIP.y, 0.0) * up * up
		return root
	# Landing: the head rebounds off the mat, the limbs flop and settle.
	out.assign(_c)
	_impact(out, (tau - land) / maxf(fall_length() - land, 0.01), amp)
	return _root_at(lr.basis, lp, out)


## Back KO (the first key, the standing pose, is already in the track; `lr`, `lp` = root and
## pelvis of the lying pose in _c). Turned and tipped away from the strike by _fall_side: a
## straight shot drops him on the spot, a hook spins him down onto the far shoulder, from
## which he rolls onto his back while the limbs settle.
func _fall_back_ko(out: FighterPose, tau: float, lr: Transform3D, lp: Vector3) -> Transform3D:
	var I := Basis.IDENTITY
	var sd := _fall_side
	var k1 := _scratch(0, ko_out, 3)
	k1.v[FighterPose.NECK_ROT] += Vector3(0.0, -0.5 * sd, 0.2 * sd)
	k1.v[FighterPose.HIP_ROT] += Vector3(0.0, -0.1 * sd, 0.05 * sd)
	var k2 := _scratch(1, ko_buckle, 3)
	k2.v[FighterPose.HIP_ROT] += Vector3(0.0, -0.25 * sd, 0.14 * sd)
	k2.v[FighterPose.NECK_ROT] += Vector3(0.0, -0.3 * sd, 0.2 * sd)
	var k3 := _scratch(2, ko_seat, 1)
	k3.v[FighterPose.HIP_ROT] += Vector3(0.0, -0.25 * sd, 0.24 * sd)
	k3.v[FighterPose.HIP_POS] += Vector3(0.08 * sd, 0.0, 0.0)
	_tk_add(0.13, k1, I, _pel(k1))
	_tk_add(0.29, k2, I, _pel(k2))
	_tk_add(KO_SEAT, k3, I, _pel(k3), HIT_PEL)
	# Rolling back: he goes over the collapsed rear leg, so also a straight shot lands on that
	# shoulder first. A rolled trunk lies higher (its shoulder is under it).
	var y1 := sd * 0.35
	var r1 := ko_basis(sd, 1.18, 0.38, 0.35, 0.14)
	var p1 := Vector3(0.11 * sd - 0.03, R_PELVIS + 0.01, lerpf(KO_PEL_Z.x, KO_PEL_Z.y, 0.5))
	_tk_add(lerpf(KO_SEAT, KO_FLAT, 0.52), _ko_key(3, ko_roll, 0, r1, y1, p1), r1, p1)
	var up := 0.1 * absf(sd * 0.38 + 0.14)
	var y2 := sd * 0.46
	var r2 := ko_basis(sd, PI * 0.5, 0.38, 0.46, 0.14)
	var p2 := Vector3(lp.x, lp.y + up, KO_PEL_Z.y)
	_tk_add(KO_FLAT, _ko_key(4, ko_flat, 1, r2, y2, p2), r2, p2, HIT_ROT)
	var r3 := ko_basis(sd, PI * 0.5, 0.36, 0.48, 0.12)
	_tk_add(KO_HEAD, _ko_key(5, ko_head, 2, r3, sd * 0.48, p2), r3, p2, HIT_NECK)
	_tk_add(KO_LIMBS, _c, lr.basis, lp, STOP_ALL)
	var root := _tk_eval(out, tau)
	if tau > KO_SEAT:
		_ko_bounce(out, tau)
	return root


## What the mat gives back: the head rebounds twice, the ribcage jolts, all of it over at
## fall_length().
func _ko_bounce(p: FighterPose, tau: float) -> void:
	var h := _hop(tau - KO_HEAD, 0.17) + 0.3 * _hop(tau - KO_HEAD - 0.17, 0.12)
	p.v[FighterPose.NECK_ROT] += Vector3(0.24 * h, 0.0, 0.0)
	var c := _hop(tau - KO_FLAT, 0.16)
	p.v[FighterPose.SPINE_ROT] += Vector3(-0.07 * c, 0.0, 0.0)
	p.v[FighterPose.CLAV_L] += Vector3(0.0, 0.1 * c, 0.0)
	p.v[FighterPose.CLAV_R] += Vector3(0.0, 0.1 * c, 0.0)


## One bounce: a parabola of height 1 over `len` s, 0 outside.
static func _hop(t: float, len: float) -> float:
	if t <= 0.0 or t >= len:
		return 0.0
	var x := t / len
	return 4.0 * x * (1.0 - x)


## Landing secondary motion (x = 0..1 over the settle): the head rebounds off the mat, the
## limbs flop and come to rest. Decays to exactly zero at x = 1.
func _impact(p: FighterPose, x: float, k: float) -> void:
	var e := (1.0 - _smooth(x)) * sin(x * PI * 2.5) * k
	if absf(e) < 1e-5:
		return
	p.v[FighterPose.NECK_ROT] += Vector3(0.22 * e, 0.0, 0.0)
	p.v[FighterPose.SPINE_ROT] += Vector3(0.06 * e, 0.0, 0.0)
	p.v[FighterPose.HAND_L] += Vector3(0.0, 0.0, 0.03 * e)
	p.v[FighterPose.HAND_R] += Vector3(0.0, 0.0, 0.03 * e)
	p.v[FighterPose.CLAV_L] += Vector3(0.0, 0.08 * e, 0.0)
	p.v[FighterPose.CLAV_R] += Vector3(0.0, 0.08 * e, 0.0)


func _getup(anim: CombatAnimState, standing: FighterPose, out: FighterPose, u: float, t: float) -> Transform3D:
	var I := Basis.IDENTITY
	# Starts from the lying pose WITH the life it had on the last down frame (no pop).
	var lr := _lying(_lie)
	_down_life(anim, _lie, t, _last_down_dt, _smooth((FALL_TIME + _last_down_dt - fall_length()) / 0.4))
	var lp := lr * _pel(_lie)
	var g := GETUP_TIME
	_tk_clear()
	_tk_add(0.0, _lie, lr.basis, lp, STOP_ALL)
	var rise_from := 0.0
	if variant == V_BACK or variant == V_BACK_KO:
		# Technical stand-up: sit up over the seat, hips up on the posted hand and the base
		# foot (slow while loading), rear leg swings back, rise.
		_tk_add(0.27 * g, gb_sit, I, _pel(gb_sit), STOP_PEL)
		_tk_add(0.52 * g, gb_lift, I, _pel(gb_lift))
		_tk_add(0.76 * g, gb_base, I, _pel(gb_base))
		rise_from = 0.76
	elif variant == V_FLASH:
		# From the knee: glove off the mat, push off the knee, rise (quick).
		_tk_add(0.34 * g, ff_up, I, _pel(ff_up), STOP_PEL)
		_tk_add(0.7 * g, gk_rise, I, _pel(gk_rise))
		rise_from = 0.7
	else:
		if variant == V_BODY:
			_tk_add(0.3 * g, quad, I, _pel(quad), ARC_KNEES)
		# Rock back over the heels (anticipation), post the lead foot, push off the knee.
		_tk_add((0.47 if variant == V_BODY else 0.32) * g, gk_rock, I, _pel(gk_rock), STOP_ALL)
		_tk_add(0.64 * g, gk_post, I, _pel(gk_post))
		_tk_add(0.82 * g, gk_rise, I, _pel(gk_rise))
		rise_from = 0.82
	_tk_add(g, standing, I, _pel(standing), STOP_ALL)
	var root := _tk_eval(out, u * g)
	# Contact lift: where the interpolated body would dip into the mat (knees swinging under
	# while the trunk turns upright), it is carried up. The needed lift is dilated over
	# +-0.1 s with a smooth window, so the body is already rising when a knee arrives rather
	# than being stopped by the floor in one frame.
	var need := 0.0
	for k in LIFT_TAPS:
		var dl := (float(k) / float(LIFT_TAPS - 1) * 2.0 - 1.0) * LIFT_WIN
		var tau := clampf(u * g + dl, 0.0, g)
		var r2 := root if dl == 0.0 else _tk_eval(_lift_tmp, tau)
		var pp := out if dl == 0.0 else _lift_tmp
		var wgt := 1.0 - (dl / LIFT_WIN) * (dl / LIFT_WIN)
		need = maxf(need, _sink(pp, r2) * wgt * wgt)
	root.origin.y += need * _smooth(u * g / LIFT_WIN)
	if u > rise_from:
		# Settle: sinks a little into the knees as the stance arrives, exactly back at u = 1.
		var sx := _smooth((u - rise_from) / (1.0 - rise_from) * 1.4 - 0.4)
		var dip := sin(PI * sx)
		dip *= dip
		out.v[FighterPose.HIP_POS] += Vector3(0.0, -0.022 * dip, 0.0)
		out.v[FighterPose.SPINE_ROT] += Vector3(0.05 * dip, 0.0, 0.0)
	return root


## Pose lerp in which a moving hand travels around its shoulder (offset from the shoulder
## slerped), so an arm swinging from the guard to the mat does not cut through the body;
## a hand planted on the mat in both keys stays put.
func _lerp(out: FighterPose, a: FighterPose, b: FighterPose, w: float) -> void:
	out.lerp_poses(a, b, w)
	for s in 2:
		_arm_lerp(out, a, b, s, w)


func _arm_lerp(out: FighterPose, a: FighterPose, b: FighterPose, s: int, w: float) -> void:
	var ch := FighterPose.HAND_L + s
	var ha: Vector3 = a.v[ch]
	var hb: Vector3 = b.v[ch]
	if absf(ha.y - POST_Y) < 0.01 and absf(hb.y - POST_Y) < 0.01 \
			and Vector2(ha.x - hb.x, ha.z - hb.z).length() < 0.03:
		out.v[ch] = ha.lerp(hb, w)
		return
	var ra := ha - rig.fk_shoulder(a, s)
	var rb := hb - rig.fk_shoulder(b, s)
	out.v[ch] = rig.fk_shoulder(out, s) + ra.slerp(rb, w)


## Breathing while down, plus small attempts to move when not knocked out. `w` fades the
## whole layer in after the landing.
func _down_life(anim: CombatAnimState, p: FighterPose, t: float, dt: float, w := 1.0) -> void:
	if w <= 0.0:
		return
	var breath := sin(t * TAU * (0.5 if anim.ko else 0.75)) * w
	p.v[FighterPose.CLAV_L] += Vector3(0.0, breath * 0.03, 0.0)
	p.v[FighterPose.CLAV_R] += Vector3(0.0, breath * 0.03, 0.0)
	# The KO clip path (FighterAnimator) lies on the back without evaluate(): back life then.
	var v := variant
	if anim.fall_kind != &"front" and v != V_BACK and v != V_BACK_KO:
		v = V_BACK_KO if anim.ko else V_BACK
	match v:
		V_LEG:
			# Heavy breathing on hands and knees (back rises), every ~1.6 s the hand on the
			# dead leg squeezes it and the head comes up to look.
			p.v[FighterPose.SPINE_ROT] += Vector3(-breath * 0.05, 0.0, 0.0)
			var cyc := fmod(dt + 0.4, 1.6)
			var a := sin(PI * clampf(cyc / 0.9, 0.0, 1.0))
			a *= a * w
			p.v[FighterPose.NECK_ROT] += Vector3(-0.5 * a, 0.0, 0.0)
			p.v[FighterPose.MISC] += Vector3(0.4 * a, 0.0, 0.0)
			p.v[FighterPose.HAND_L + hurt_leg] += Vector3(0.0, -0.015, 0.02) * a
			return
		V_BODY:
			# Curled on the side: rocking, knees pulled in tighter now and then.
			p.v[FighterPose.SPINE_ROT] += Vector3(breath * 0.04, 0.0, 0.0)
			var cyc := fmod(dt, 1.4)
			var a := sin(PI * clampf(cyc / 0.8, 0.0, 1.0))
			a *= a * w
			p.v[FighterPose.HIP_ROT] += Vector3(0.12 * a, 0.0, 0.0)
			p.v[FighterPose.FOOT_L] += Vector3(0.0, 0.0, 0.05) * a
			p.v[FighterPose.FOOT_R] += Vector3(0.0, 0.0, 0.05) * a
			p.v[FighterPose.NECK_ROT] += Vector3(0.15 * a, 0.0, 0.0)
			return
		V_FLASH:
			# On one knee, dazed: shakes the head, glove on the mat.
			p.v[FighterPose.SPINE_ROT] += Vector3(-breath * 0.03, 0.0, 0.0)
			var sh := sin(PI * clampf(fmod(dt, 1.2) / 0.7, 0.0, 1.0))
			p.v[FighterPose.NECK_ROT] += Vector3(0.0, 0.25 * sin(dt * TAU * 2.2) * sh * w, 0.0)
			return
		V_FACE_KO:
			p.v[FighterPose.SPINE_ROT] += Vector3(breath * 0.02, 0.0, 0.0)
			return
	p.v[FighterPose.SPINE_ROT] += Vector3(breath * 0.03, 0.0, 0.0)
	if anim.ko:
		return
	# On the back, every ~1.8 s: a knee comes up, a hand pushes on the mat, the head lifts.
	var cyc := fmod(dt + 0.6, 1.8)
	var a := 0.0
	if cyc < 0.9:
		a = sin(PI * cyc / 0.9)
		a *= a * w
	var leg := int((dt + 0.6) / 1.8) % 2
	p.v[FighterPose.FOOT_L + leg] += Vector3(0.0, 0.12, 0.0) * a
	p.v[FighterPose.NECK_ROT] += Vector3(0.35, 0.1 * (1 - 2 * leg), 0.0) * a
	p.v[FighterPose.SPINE_ROT] += Vector3(0.12, 0.0, 0.0) * a


# -----------------------------------------------------------------------------
# Standing leg-kick reaction
# -----------------------------------------------------------------------------

## Leg-kick reaction window (s); HIT_MEMORY (1 s) keeps the hit visible this long.
const LEG_HIT_END := 0.85


## Additive leg-kick reaction into the hit delta `d` (FighterAnimator._hit). The kicked leg
## (the limping leg if there is one, else the lead leg for kicks from the left) is knocked
## off the mat and buckles, the weight jolts onto the other leg, the foot comes down a little
## inside its spot, then a short reset step (hurt legs: a hop on the good leg instead) puts it
## back exactly. A foot is only moved while it is off the mat, so nothing slides. Heavier
## and longer with leg damage (`limp` 0..1). `hv` = reaction variant 0..2.
static func leg_hit(d: FighterPose, cs: CombatAnimState, hv: int, limp: float) -> void:
	if cs == null or cs.hit_zone != &"legs" or cs.hit_blocked or cs.hit_age < 0.0 or cs.hit_age >= LEG_HIT_END:
		return
	var age := cs.hit_age
	var s := clampf(cs.hit_strength, 0.0, 1.0)
	var hurt := clampf(limp, 0.0, 1.0)
	var k := 0
	if hurt > 0.05:
		k = clampi(cs.limp_leg, 0, 1)
	else:
		k = 0 if cs.hit_side >= 0.0 else 1
	var o := 1 - k
	var sg := 1.0 if k == 0 else -1.0
	var heavy := clampf(0.45 + 0.55 * s + 0.6 * hurt, 0.0, 1.4)
	# Envelope: hard attack (the kick knocks the leg out), hold, ease back by ~0.6 s.
	var env := _smooth(age / 0.05) * (1.0 - _smooth((age - 0.22) / (0.6 + 0.15 * hurt - 0.22)))
	var e := env * heavy
	# Foot: up and swept in (variant 1 swept further and back), down at ~0.3 s, reset step.
	var sweep := Vector3(-0.05 * sg, 0.0, -0.03) if hv != 1 else Vector3(-0.09 * sg, 0.0, -0.07)
	var lift_h := 0.06 + 0.05 * hurt
	var up := _smooth(age / 0.06) * (1.0 - _smooth((age - 0.2) / 0.1))
	var off := _smooth(age / 0.08)
	# Reset step 0.42..0.62: lift and return to the stance spot.
	var r := clampf((age - 0.42) / 0.2, 0.0, 1.0)
	var step_up := sin(PI * r) * 0.035
	off *= 1.0 - _smooth(r)
	d.v[FighterPose.FOOT_L + k] += sweep * off * heavy + Vector3(0.0, lift_h * up * heavy + step_up, 0.0)
	d.v[FighterPose.FOOT_L_ROT + k] += Vector3(0.35 * up * heavy, 0.0, 0.0)
	d.v[FighterPose.KNEE_L + k] += Vector3(-0.5 * sg, -0.25, 0.0) * e * (1.3 if hv == 2 else 1.0)
	# Pelvis: drops and shifts over the standing leg, hurt side sags, torso counter-leans.
	var dip := 0.06 + (0.05 if hv == 2 else 0.0) + 0.04 * hurt
	d.v[FighterPose.ADD_HIP_POS] += Vector3(-0.045 * sg, -dip, -0.015) * e
	d.v[FighterPose.ADD_HIP_ROT] += Vector3(0.04, 0.08 * sg, -0.16 * sg) * e
	d.v[FighterPose.ADD_SPINE_ROT] += Vector3(0.08 + (0.1 if hv == 2 else 0.0), -0.05 * sg, 0.13 * sg) * e
	d.v[FighterPose.NECK_ROT] += Vector3(0.1, 0.0, -0.1 * sg) * e
	# Arms: out for balance on the kicked side; variant 2 the lead hand drops towards the leg.
	d.v[FighterPose.HAND_L + k] += Vector3(0.07 * sg, -0.06, 0.0) * e
	d.v[FighterPose.HAND_L + o] += Vector3(-0.03 * sg, -0.02, 0.02) * e
	if hv == 2:
		d.v[FighterPose.HAND_L] += Vector3(0.0, -0.1, 0.03) * e
	# Hurt legs: a small hop on the good leg while the bad one is held up (0.3..0.5 s).
	if hurt > 0.3:
		var h := clampf((age - 0.3) / 0.2, 0.0, 1.0)
		var hop := sin(PI * h) * 0.03 * (hurt - 0.3) / 0.7
		d.v[FighterPose.FOOT_L + o] += Vector3(0.0, hop, 0.0)
		d.v[FighterPose.ADD_HIP_POS] += Vector3(0.0, hop * 0.8, 0.0)


const LIFT_TAPS := 9
const LIFT_WIN := 0.12
var _lift_tmp := FighterPose.new()


## How far pose p under root `r` reaches into the mat (knees, feet, hands, pelvis, with the
## same radii the animator uses), 0 when clear.
func _sink(p: FighterPose, r: Transform3D) -> float:
	var m := (r * _pel(p)).y - R_PELVIS
	for s in 2:
		m = minf(m, (r * _knee_point(p, s)).y - R_KNEE)
		m = minf(m, (r * (p.v[FighterPose.FOOT_L + s] as Vector3)).y - FOOT_SOFT_MIN)
		m = minf(m, (r * (p.v[FighterPose.HAND_L + s] as Vector3)).y - R_FIST)
	return maxf(-m, 0.0)


func _knee_mid(p: FighterPose) -> Vector3:
	return (_knee_point(p, 0) + _knee_point(p, 1)) * 0.5


## Keeps a hand (glove) out of its own chest, belly and thighs: the glove centre is held at
## least the summed capsule radii (BodyCollision RADIUS: chest .13, abdomen .105, thigh .083,
## glove .05) off each part's axis, eased in with a C1 soft margin. Body space.
func _hand_off_body(p: FighterPose, s: int) -> void:
	if _c0_y < 0.0:
		_c0 = rig.skeleton.get_bone_global_rest(rig.b_spine[2]).origin
		_c0_y = 1.0
	var cx := rig.fk_chest(p.v[FighterPose.HIP_POS] + p.v[FighterPose.ADD_HIP_POS],
			p.v[FighterPose.HIP_ROT] + p.v[FighterPose.ADD_HIP_ROT],
			p.v[FighterPose.SPINE_ROT] + p.v[FighterPose.ADD_SPINE_ROT])
	var ca := cx * (Vector3(0.08, 1.355, -0.02) - _c0)
	var cb := cx * (Vector3(-0.08, 1.355, -0.02) - _c0)
	var pel := _pel(p)
	var ch := FighterPose.HAND_L + s
	var h: Vector3 = p.v[ch]
	h = _push_off(h, ca, cb, 0.185)
	h = _push_off(h, pel.lerp(ca, 0.5), pel.lerp(cb, 0.5), 0.16)
	for k in 2:
		h = _push_off(h, rig.fk_hip(p, k), _knee_point(p, k), 0.138)
	p.v[ch] = h


var _c0 := Vector3.ZERO
var _off_body := false
var _c0_y := -1.0


static func _push_off(h: Vector3, a: Vector3, b: Vector3, need: float) -> Vector3:
	var ab := b - a
	var x := clampf((h - a).dot(ab) / maxf(ab.length_squared(), 1e-8), 0.0, 1.0)
	var q := a + ab * x
	var d := h - q
	var dl := d.length()
	var k := 0.04
	if dl >= need + k or dl < 1e-5:
		return h
	var nd := need + k * exp((dl - need) / k - 1.0)
	return q + d * (nd / dl)


## Key-pose version of _hand_off_body: a hand that holds the body (liver clutch, arms wrapped
## round the trunk) sits ON the surface of the chest / belly / thighs, not inside it. Done in
## the keys, so the interpolation between them carries no correction (no pops).
func _hand_on_body(p: FighterPose, s: int) -> void:
	_hand_off_body(p, s)
	_safe_pole(p, s)


## Middle joint (elbow / knee) the rig's two-bone IK produces (FighterRig._solve_limb).
static func _mid_joint(r: Vector3, target: Vector3, pole: Vector3, l1: float, l2: float) -> Vector3:
	var to := target - r
	var d := clampf(to.length(), absf(l1 - l2) + 1e-3, (l1 + l2) * 0.9995)
	var u := to.normalized()
	var v := pole - u * u.dot(pole)
	if v.length_squared() < 1e-8:
		return r + u * l1
	v = v.normalized()
	var ca := clampf((l1 * l1 + d * d - l2 * l2) / (2.0 * l1 * d), -1.0, 1.0)
	return r + (u * ca + v * sqrt(1.0 - ca * ca)) * l1


## If the elbow (leg: knee) of pose p under root `rt` would be below the mat, its pole is
## turned towards up just far enough that it rests on the mat (radius of the joint).
func _limb_floor(p: FighterPose, rt: Transform3D, s: int, leg: bool) -> void:
	var r0 := rig.fk_hip(p, s) if leg else rig.fk_shoulder(p, s)
	var tgt: Vector3 = p.v[(FighterPose.FOOT_L if leg else FighterPose.HAND_L) + s]
	var ch := (FighterPose.KNEE_L if leg else FighterPose.ELBOW_L) + s
	var l1: float = rig.leg_l1[s] if leg else rig.arm_l1[s]
	var l2: float = rig.leg_l2[s] if leg else rig.arm_l2[s]
	var need := (R_KNEE if leg else R_ELBOW) + 0.004
	var pole: Vector3 = (p.v[ch] as Vector3).normalized()
	if (rt * _mid_joint(r0, tgt, pole, l1, l2)).y >= need:
		return
	var upb := (rt.basis.inverse() * Vector3.UP).normalized()
	if (rt * _mid_joint(r0, tgt, upb, l1, l2)).y < need:
		_set_perp_pole(p, ch, upb, tgt - r0)
		return
	var lo := 0.0
	var hi := 1.0
	for i in 8:
		var m := (lo + hi) * 0.5
		if (rt * _mid_joint(r0, tgt, pole.slerp(upb, m) if absf(pole.dot(upb)) < 0.999 else upb, l1, l2)).y >= need:
			hi = m
		else:
			lo = m
	var fin := pole.slerp(upb, hi) if absf(pole.dot(upb)) < 0.999 else upb
	_set_perp_pole(p, ch, fin, tgt - r0)


## A point ON the front of the belly (right side: side_off < 0), for a hand holding it: the
## glove centre sits the summed radii (abdomen .105 + glove .05) in front of the belly axis,
## in the chest frame of pose p (follows the fold of the trunk).
func _belly_point(p: FighterPose, side_off: float, up_off: float) -> Vector3:
	if _c0_y < 0.0:
		_c0 = rig.skeleton.get_bone_global_rest(rig.b_spine[2]).origin
		_c0_y = 1.0
	var cx := rig.fk_chest(p.v[FighterPose.HIP_POS] + p.v[FighterPose.ADD_HIP_POS],
			p.v[FighterPose.HIP_ROT] + p.v[FighterPose.ADD_HIP_ROT],
			p.v[FighterPose.SPINE_ROT] + p.v[FighterPose.ADD_SPINE_ROT])
	var chest := cx * (Vector3(0.0, 1.355, -0.02) - _c0)
	var belly := _pel(p).lerp(chest, 0.5)
	return belly + cx.basis * Vector3(side_off, up_off, 0.165)


## Stores only the part of the pole across the limb (what the IK uses), so _safe_pole leaves
## it as it is.
static func _set_perp_pole(p: FighterPose, ch: int, pole: Vector3, axis: Vector3) -> void:
	var u := axis.normalized()
	var v := pole - u * u.dot(pole)
	p.v[ch] = v.normalized() if v.length_squared() > 1e-8 else pole


# -----------------------------------------------------------------------------
# KO secondary motion: the limbs and the head follow the keyed fall on damped springs
# (lag, overshoot when the body stops on the mat, then rest). Render only and deterministic:
# a fixed-step (SEC_H) integration of the fall timeline from its start, so the result at a
# given fall time is the same at any frame rate; the output is interpolated between steps.
# Points: 0/1 fists, 2/3 ankles (world), 4 head (a point rigid with the chest, its lag turns
# into a nod / whip of the head). Each point bounces off the mat (stiff damped contact)
# instead of going through it.
# -----------------------------------------------------------------------------

const SEC_H := 1.0 / 120.0
const SEC_N := 5
## Angular frequency, damping ratio per point (fists loose, ankles heavier, head on the neck).
const SEC_W: Array[float] = [11.0, 11.0, 15.0, 15.0, 17.0]
const SEC_Z: Array[float] = [0.3, 0.3, 0.42, 0.42, 0.3]
## Fall time (s) at which each point goes loose.
const SEC_START: Array[float] = [0.2, 0.2, 0.4, 0.4, 0.0]
## Mat contact: frequency, damping ratio (0.35: restitution about 0.3), friction.
const SEC_KW := 30.0
const SEC_KZ := 0.35
const SEC_FRICTION := 12.0
## Settle window after the fall timeline (s): the springs fade out over its last SEC_FADE.
const SEC_TAIL := 1.1
const SEC_FADE := 0.5
## Head point above the chest joint and the neck pivot (chest frame).
const SEC_HEAD := Vector3(0.0, 0.32, 0.03)
const SEC_NECK := Vector3(0.0, 0.18, 0.0)
const SEC_MAX_NOD := 0.55
const SEC_MAX_OFF := 0.3
const SEC_DIG := 0.15

var ko_secondary := true
## Debug: which spring points are applied (bit i = point i).
var sec_mask := 31
var _sec_x := PackedVector3Array()
var _sec_v := PackedVector3Array()
var _sec_tp := PackedVector3Array()
var _sec_o0 := PackedVector3Array()
var _sec_o1 := PackedVector3Array()
var _sec_n := -1
var _sec_key := -1
var _sec_p := FighterPose.new()
var _sec_T := PackedVector3Array()
var _sec_floor := PackedFloat32Array()


func _sec_active() -> bool:
	return ko_secondary and (variant == V_BACK_KO or variant == V_FACE_KO)


## Keyed targets (world) at fall time ts into _sec_T, the mat floor per point into _sec_floor.
func _sec_target(standing: FighterPose, ts: float, t: float) -> void:
	var p := _sec_p
	var r: Transform3D
	if ts < fall_length():
		r = _fall(standing, p, ts, t)
	else:
		r = _lying(p)
	for s in 2:
		_sec_T[s] = r * (p.v[FighterPose.HAND_L + s] as Vector3)
		_sec_T[2 + s] = r * (p.v[FighterPose.FOOT_L + s] as Vector3)
	var cx := r * _sec_chest(p)
	_sec_T[4] = cx * SEC_HEAD
	for i in 4:
		var fl := POST_Y if i < 2 else KNEEL_ANKLE
		_sec_floor[i] = minf(fl, _sec_T[i].y)
	_sec_floor[4] = minf(0.12, _sec_T[4].y)


func _sec_chest(p: FighterPose) -> Transform3D:
	return rig.fk_chest(p.v[FighterPose.HIP_POS] + p.v[FighterPose.ADD_HIP_POS],
			p.v[FighterPose.HIP_ROT] + p.v[FighterPose.ADD_HIP_ROT],
			p.v[FighterPose.SPINE_ROT] + p.v[FighterPose.ADD_SPINE_ROT])


## Advances the springs to fall time tau (fixed steps); `key` identifies the fall (a new
## fall or a jump back in time restarts from the standing start).
func _sec_advance(standing: FighterPose, tau: float, t: float, key: int) -> void:
	if _sec_x.size() != SEC_N:
		for a: PackedVector3Array in [_sec_x, _sec_v, _sec_tp, _sec_o0, _sec_o1, _sec_T]:
			a.resize(SEC_N)
		_sec_floor.resize(SEC_N)
	var want := int(floor(tau / SEC_H)) + 1
	if key != _sec_key or want < _sec_n:
		_sec_key = key
		_sec_n = 0
		_sec_target(standing, 0.0, t)
		for i in SEC_N:
			_sec_x[i] = _sec_T[i]
			_sec_v[i] = Vector3.ZERO
			_sec_tp[i] = _sec_T[i]
			_sec_o0[i] = Vector3.ZERO
			_sec_o1[i] = Vector3.ZERO
	while _sec_n < want:
		_sec_n += 1
		_sec_target(standing, _sec_n * SEC_H, t)
		for i in SEC_N:
			var tv := (_sec_T[i] - _sec_tp[i]) / SEC_H
			if _sec_n * SEC_H <= SEC_START[i]:
				# Not loose yet (the keyed arm drop of the first instants is already a
				# gravity drop): tracks its target exactly, so the spring starts with no
				# offset and no relative speed.
				_sec_x[i] = _sec_T[i]
				_sec_v[i] = tv
				_sec_tp[i] = _sec_T[i]
				_sec_o0[i] = _sec_o1[i]
				_sec_o1[i] = Vector3.ZERO
				continue
			var w: float = SEC_W[i]
			var a := (_sec_T[i] - _sec_x[i]) * (w * w) + (tv - _sec_v[i]) * (2.0 * SEC_Z[i] * w)
			var pen := _sec_floor[i] - _sec_x[i].y
			if pen > 0.0:
				# Mat contact: a stiff damped spring (restitution about 0.4 over a few
				# steps, no velocity step: no pop) plus friction against sliding.
				a.y += pen * (SEC_KW * SEC_KW) - _sec_v[i].y * (2.0 * SEC_KZ * SEC_KW)
				var rel := _sec_v[i] - tv
				a.x -= rel.x * SEC_FRICTION
				a.z -= rel.z * SEC_FRICTION
			var v := _sec_v[i] + a * SEC_H
			var x := _sec_x[i] + v * SEC_H
			_sec_x[i] = x
			_sec_v[i] = v
			_sec_tp[i] = _sec_T[i]
			_sec_o0[i] = _sec_o1[i]
			_sec_o1[i] = x - _sec_T[i]


## Adds the spring offsets (faded out after the settle) to the evaluated pose.
func _sec_apply(out: FighterPose, root: Transform3D, tau: float) -> void:
	var end := fall_length() + SEC_TAIL
	var w := 1.0 - _smooth((tau - (end - SEC_FADE)) / SEC_FADE)
	if w <= 0.0:
		return
	var f := clampf(tau / SEC_H - float(_sec_n - 1), 0.0, 1.0)
	var inv := root.affine_inverse()
	for i in SEC_N:
		# Face down the legs lie on the knees: a swinging ankle would dig a knee into the mat.
		# (Back KO: the head is keyed, it leads the fall instead of lagging.)
		var vm := 0x13 if variant == V_FACE_KO else 0x0f
		if not (sec_mask & vm & (1 << i)):
			continue
		var o := _sec_o0[i].lerp(_sec_o1[i], f) * w
		var ol := o.length()
		if ol > 1e-6:
			# Soft cap on the lag (C1).
			o *= SEC_MAX_OFF * tanh(ol / SEC_MAX_OFF) / ol
		if i < 2:
			var ch := FighterPose.HAND_L + i
			var pw := root * (out.v[ch] as Vector3)
			out.v[ch] = inv * (pw + _sec_no_dig(o, pw.y, POST_Y))
		elif i < 4:
			var ch := FighterPose.FOOT_L + i - 2
			var pw := root * (out.v[ch] as Vector3)
			out.v[ch] = inv * (pw + _sec_no_dig(o, pw.y, KNEEL_ANKLE))
		else:
			# Head: the lag of the head point across the neck becomes a nod (positive =
			# chin down) on top of the keyed head orientation.
			var cx := root * _sec_chest(out)
			o = _sec_no_dig(o, (cx * SEC_HEAD).y, 0.14)
			var lo := cx.basis.inverse() * o
			var arm := (SEC_HEAD - SEC_NECK).length()
			var nod := SEC_MAX_NOD * tanh(atan2(lo.z, arm) / SEC_MAX_NOD)
			if absf(nod) < 1e-5:
				continue
			var g := clampf(out.v[FighterPose.MISC].x, 0.0, 1.0)
			var qc := _sec_chest(out).basis.get_rotation_quaternion()
			var qd := qc.slerp(Quaternion.from_euler(out.v[FighterPose.NECK_ROT]), g)
			qd = qd * Quaternion(Vector3.RIGHT, nod)
			out.v[FighterPose.NECK_ROT] = Basis(qd).get_euler(EULER_ORDER_YXZ)
			var m: Vector3 = out.v[FighterPose.MISC]
			out.v[FighterPose.MISC] = Vector3(1.0, m.y, m.z)


## A spring offset never pushes a point that is on the mat into it (the rig would lift the
## whole body off the mat to keep the joint above it): the downward part fades out over the
## last SEC_DIG above the mat.
static func _sec_no_dig(o: Vector3, y: float, floor_y: float) -> Vector3:
	if o.y < 0.0:
		o.y *= _smooth(clampf((y - floor_y) / SEC_DIG, 0.0, 1.0))
	return o


# -----------------------------------------------------------------------------
# After the fight and the front flash knockdown
# -----------------------------------------------------------------------------

var _cr0 := FighterPose.new()
var _cr1 := FighterPose.new()


func _build_after(st: FighterPose) -> void:
	var lead: Vector3 = st.v[FighterPose.FOOT_L]
	var rear: Vector3 = st.v[FighterPose.FOOT_R]
	var hp := Vector3(0.0, 0.92, 0.0)
	var mat := -(R_PELVIS - POST_Y)

	# Coming round on the back (body space as lie_back): head to the middle, right hand to the
	# forehead, right knee drawn up, left arm out on the mat.
	var p := cr_hand
	p.assign(lie_back_ko)
	_torso(p, hp, Vector3.ZERO, Vector3(-0.05, 0.0, 0.0), Vector3(0.3, 0.25, 0.1), 1.0)
	_leg(p, 1, Vector3(-0.16, 0.42, -0.04), Vector3(-0.3, 0.0, 1.0), Vector3(0.0, -0.3, 0.0))
	_arm(p, 0, Vector3(0.44, 1.3, mat), Vector3(1.0, 0.3, 0.1), Vector3(1.0, 0.4, 0.0))
	_arm(p, 1, rig.fk_head(p) + Vector3(-0.03, 0.06, 0.15), Vector3(-1.0, 0.0, -0.4), Vector3(0.0, 0.6, 0.0))

	# Sitting, dazed: leaning back on the posted left hand, knees up, right hand on the head,
	# head hanging forward a little (identity root: body height = height above the mat).
	p = cr_sit
	p.assign(gb_sit)
	_torso(p, Vector3(0.0, 0.12, -0.3), Vector3(-0.58, 0.1, 0.0), Vector3(0.3, 0.0, 0.0),
			Vector3(0.45, 0.15, 0.0), 0.7)
	_fit_seat(p)
	_leg(p, 0, Vector3(0.2, PoseLibrary.ANKLE_Y, 0.26), Vector3(0.4, 0.6, 1.0), Vector3(-0.2, -0.2, 0.0))
	_leg(p, 1, Vector3(-0.18, PoseLibrary.ANKLE_Y, 0.4), Vector3(-0.4, 0.6, 1.0), Vector3(-0.2, 0.2, 0.0))
	_s(p, FighterPose.TOES, Vector3.ZERO)
	_post(p, 0, Vector2(0.12, -0.28), Vector3(0.6, 0.0, -1.0), "cr_sit")
	_arm(p, 1, rig.fk_head(p) + Vector3(-0.03, 0.06, 0.15), Vector3(-0.5, -0.5, 0.7), Vector3(0.0, 0.6, 0.0))

	# Face down, coming round: hands under the shoulders, head up (body space as prone_ko:
	# body +z points into the mat).
	p = cr_push
	p.assign(prone_ko)
	_torso(p, hp, Vector3.ZERO, Vector3(-0.2, 0.0, 0.0), Vector3(-0.6, 0.2, 0.0), 1.0)
	for s in 2:
		var sg := 1.0 if s == 0 else -1.0
		_arm(p, s, Vector3(0.26 * sg, 1.28, R_PELVIS - POST_Y), Vector3(0.6 * sg, -0.2, -1.0), Vector3(0.0, 0.9, 0.0))

	# Covering after the ground stoppage, on the back: forearms over the face, chin tucked,
	# both knees up.
	p = gt_cover
	p.assign(lie_back)
	_torso(p, hp, Vector3.ZERO, Vector3(0.18, 0.0, 0.0), Vector3(0.55, 0.3, 0.0), 1.0)
	_leg(p, 0, Vector3(0.18, 0.4, -0.04), Vector3(0.4, 0.0, 1.0), Vector3(0.0, 0.3, 0.0))
	_leg(p, 1, Vector3(-0.16, 0.42, -0.04), Vector3(-0.4, 0.0, 1.0), Vector3(0.0, -0.3, 0.0))
	var hd := rig.fk_head(p)
	_arm(p, 0, hd + Vector3(-0.03, 0.02, 0.17), Vector3(1.0, -0.4, -0.2), Vector3(0.3, 0.3, 0.0))
	_arm(p, 1, hd + Vector3(0.03, 0.1, 0.16), Vector3(-1.0, -0.4, -0.2), Vector3(-0.3, 0.3, 0.0))

	# Turtle (under ground and pound, on the knees): hips back towards the heels, trunk
	# folded forward over the knees, forearms over the ears, elbows down to the knees.
	p = turtle
	p.assign(st)
	_torso(p, Vector3(0.0, 0.4, -0.1), Vector3(0.95, 0.0, 0.0), Vector3(0.4, 0.0, 0.0),
			Vector3(1.1, 0.0, 0.0), 0.6)
	_fit_hip_y(p, _kneel_height(0.9))
	_kneel(p, 0, Vector2(0.12, 1.0), Vector2(0.05, -1.0), KNEEL_ANKLE, "turtle")
	_kneel(p, 1, Vector2(-0.12, 1.0), Vector2(-0.05, -1.0), KNEEL_ANKLE, "turtle")
	_s(p, FighterPose.TOES, Vector3.ZERO)
	hd = rig.fk_head(p)
	for s in 2:
		var sg := 1.0 if s == 0 else -1.0
		_arm(p, s, hd + Vector3(0.13 * sg, 0.03, 0.02), Vector3(0.3 * sg, -1.0, 0.3), Vector3(0.0, 0.5, 0.0))

	# Front flash knockdown. The dip: knees give for an instant, head snapped back.
	p = ff_dip
	p.assign(st)
	_torso(p, Vector3(0.0, 0.74, 0.02), Vector3(0.35, -0.3, 0.0), Vector3(0.25, 0.0, 0.0),
			Vector3(-0.2, 0.0, 0.0), 0.3)
	_arm(p, 0, rig.fk_shoulder(p, 0) + Vector3(0.1, -0.32, 0.2), Vector3(0.8, -0.4, -0.4))
	_arm(p, 1, rig.fk_head(p) + Vector3(-0.1, -0.16, 0.15), Vector3(-0.6, -0.8, -0.2))

	# The knee lands first: rear knee on the mat, lead foot planted, trunk still fairly upright,
	# the lead hand on its way down from the guard, rear hand by the face.
	var ay := 0.15
	var kr := Vector3(rear.x + 0.02, R_KNEE, rear.z + sqrt(pow(rig.leg_l2[1], 2.0) - pow(ay - R_KNEE, 2.0)))
	p = ff_knee
	_ff_kneel(p, st, kr, ay, Vector3(0.32, -0.3, -0.05), Vector3(0.2, 0.0, 0.0), Vector3(0.2, 0.0, 0.0), 0.8, 0.06)
	_arm(p, 0, rig.fk_shoulder(p, 0) + Vector3(0.06, -0.4, 0.22), Vector3(0.8, -0.4, -0.5))
	_arm(p, 1, rig.fk_head(p) + Vector3(-0.1, -0.14, 0.16), Vector3(-0.6, -0.8, -0.2))

	# The touch: a moderate fold over the front knee (not a dive), the lead glove reaches down
	# beside the lead foot only as far as the kneeling shoulder allows (touches the mat when it
	# can reach it, no stretch), rear hand by the face.
	p = ff_touch
	_ff_kneel(p, st, kr, ay, Vector3(0.62, -0.3, -0.12), Vector3(0.36, 0.0, -0.1), Vector3(0.4, 0.0, 0.0), 0.75, 0.24)
	_reach_down(p, 0, Vector2(0.06, 0.2), Vector3(0.8, -0.2, -0.6))
	_arm(p, 1, rig.fk_head(p) + Vector3(-0.1, -0.14, 0.16), Vector3(-0.6, -0.8, -0.2))

	# Up on the knee: glove off the mat, trunk up, guard back, eyes on the opponent.
	p = ff_up
	p.assign(ff_touch)
	var hip0: Vector3 = ff_touch.v[FighterPose.HIP_POS]
	_torso(p, hip0, Vector3(0.45, -0.3, -0.05), Vector3(0.25, 0.0, 0.0), Vector3(0.1, 0.0, 0.0), 0.9)
	_fit_hip_to_knees(p, kr, kr, 1)
	_kneel_at(p, 1, kr, Vector2(rear.x - kr.x, rear.z - kr.z), ay, true)
	_leg(p, 0, Vector3(lead.x, PoseLibrary.ANKLE_Y, lead.z), Vector3(0.45, 0.4, 1.0), st.v[FighterPose.FOOT_L_ROT])
	hd = rig.fk_head(p)
	_arm(p, 0, hd + Vector3(0.12, -0.28, 0.2), Vector3(0.5, -1.0, -0.2))
	_arm(p, 1, hd + Vector3(-0.1, -0.28, 0.14), Vector3(-0.5, -1.0, -0.1))
	_build_situp()
	_build_round7()


## Flash knockdown kneel: rear knee on the mat at `kr`, lead foot planted where it stood, the
## trunk folded by hip_rot / spine; `back` moves the hips behind the knee (sitting back a little).
func _ff_kneel(p: FighterPose, st: FighterPose, kr: Vector3, ay: float, hip_rot: Vector3, spine: Vector3,
		neck: Vector3, gaze: float, back: float) -> void:
	var lead: Vector3 = st.v[FighterPose.FOOT_L]
	var rear: Vector3 = st.v[FighterPose.FOOT_R]
	p.assign(st)
	_torso(p, Vector3(-0.02, 0.5, 0.02), hip_rot, spine, neck, gaze)
	_s(p, FighterPose.TOES, Vector3.ZERO)
	var tr := rig.fk_hip(p, 1)
	p.v[FighterPose.HIP_POS] += Vector3(kr.x - tr.x, 0.0, kr.z - tr.z - back)
	_fit_hip_to_knees(p, kr, kr, 1)
	_kneel_at(p, 1, kr, Vector2(rear.x - kr.x, rear.z - kr.z), ay, true)
	_leg(p, 0, Vector3(lead.x, PoseLibrary.ANKLE_Y, lead.z), Vector3(0.45, 0.4, 1.0), st.v[FighterPose.FOOT_L_ROT])


## Hand s reaches down to the mat at the horizontal offset `off` from the shoulder, but only as
## low as the arm (slightly bent) reaches from where the shoulder is: on the mat if it can,
## else hanging short of it. Never a contact error (a reach, not a post).
func _reach_down(p: FighterPose, s: int, off: Vector2, pole: Vector3) -> void:
	var sh := rig.fk_shoulder(p, s)
	var reach := (rig.arm_l1[s] + rig.arm_l2[s]) * 0.97
	var o := off
	if o.length() > reach * 0.7:
		o = o.normalized() * reach * 0.7
	var y := maxf(POST_Y, sh.y - sqrt(maxf(reach * reach - o.length_squared(), 0.0)))
	_arm(p, s, Vector3(sh.x + o.x, y, sh.z + o.y), pole, Vector3(0.0, 0.9, 0.0))
	flash_glove_gap = y - POST_Y


## Fencing response (back KO, `since` = seconds after the landing): the forearm stays stiffly
## raised (tonic posture, a fine tremor that fades) for FENCE_HOLD, then the tone goes and the
## arm drops under its own weight onto the mat (accelerating), with a small rebound.
func _fence(out: FighterPose, root: Transform3D, since: float) -> void:
	var drop := clampf((since - FENCE_HOLD) / FENCE_DROP, 0.0, 1.0)
	var r := drop * drop
	# World space: the fist falls from where the pose holds it to the mat just outside it (it
	# swings down about the elbow, a little away from the head).
	var h0: Vector3 = root * (out.v[FighterPose.HAND_L] as Vector3)
	var sh: Vector3 = root * rig.fk_shoulder(out, 0)
	var away := Vector3(h0.x - sh.x, 0.0, h0.z - sh.z)
	away = away.normalized() * 0.1 if away.length() > 1e-3 else Vector3.ZERO
	var h1 := Vector3(h0.x, POST_Y, h0.z) + away
	var hw := h0.lerp(h1, r)
	if since < FENCE_HOLD:
		var tr := (1.0 - _smooth(since / FENCE_HOLD)) * 0.006
		hw.y += tr * sin(since * 2.0 * PI * 9.0)
	elif drop >= 1.0:
		var bt := since - FENCE_HOLD - FENCE_DROP
		hw.y += 0.02 * maxf(0.0, sin(bt * PI / 0.16)) * exp(-bt * 10.0) * float(bt < 0.32)
	out.v[FighterPose.HAND_L] = root.affine_inverse() * hw
	_limb_floor(out, root, 0, false)


## Seconds after the landing at which a KO'd fighter starts to come round (right away after a
## stoppage on the ground: he was not unconscious).
func _come_round_at() -> float:
	return 0.0 if _grounded else COME_AT


func _come_at() -> float:
	return _come_round_at()


## Coming round after the fight (`since` = seconds after the landing). On the back: the head
## comes to the middle, a hand goes to the forehead, a knee comes up, then he sits up under
## his own weight (see _situp) and stays sitting on the posted hand. Face down: hands under
## the shoulders, pushes up to hands and knees, rocks back over the knees, drops the hips to
## the side onto the mat and swings the legs round in front: sitting, like the back variant.
## After a ground stoppage the start is the cover (forearms over the face). Deterministic in
## `since`; ends holding the sitting pose.
func _come_round(out: FighterPose, since: float) -> Transform3D:
	var c := _come_round_at()
	var lr := _lying(_c)
	var lp := lr * _pel(_c)
	var t_end := 0.0
	var head_till := 0.0
	_su_on = false
	_sw_on = false
	_tk_clear()
	if variant == V_FACE_KO:
		var yaw := Basis(Vector3.UP, fall_sgn * 0.8)
		var d := yaw * Vector3(0.0, 0.0, 1.0)
		var qp := _pel(quad)
		var pq := Vector3(lp.x - d.x * 0.3, qp.y, lp.z - d.z * 0.3)
		var pk := pq + yaw * (_pel(gk_rock) - qp)
		# The seat lands beside the heels (to the posting side, a little back).
		var ps := Vector3(pk.x, R_PELVIS + 0.005, pk.z) + yaw * FACE_SEAT
		var p0 := _pel(cr_sit)
		_tk_add(c, _c, lr.basis, lp, STOP_ALL)
		_tk_add(c + 1.4, cr_push, lr.basis, lp, STOP_PEL)
		_tk_add(c + 2.8, quad, yaw, pq, ARC_KNEES)
		_tk_add(c + 4.0, gk_rock, yaw, pk, STOP_ALL)
		# The side sit, held (SW_HOLD s: getting the breath), then the right leg swings round
		# in front on an arc (_swing) into the sit.
		_tk_add(c + 5.2, zsit, yaw, ps + yaw * (_pel(zsit) - p0), STOP_ALL)
		_sw_on = true
		_sw_t0 = c + 5.2 + SW_HOLD
		_sw_a = _root_at(yaw, ps + yaw * (_pel(zsit) - p0), zsit)
		_sw_b = _root_at(yaw, ps, cr_sit)
		_sw_pa = ps + yaw * (_pel(zsit) - p0)
		_sw_pb = ps
		_sw_yaw = yaw
		t_end = _sw_t0 + SW_LEN
		head_till = c + 1.4
	else:
		var k0 := _cr0
		if _grounded:
			k0.assign(gt_cover)
		else:
			k0.assign(_c)
			_fence(k0, lr, 1e3)
		var ys := Basis(Vector3.UP, _fall_side * 0.35)
		var ps := Vector3(lp.x, R_PELVIS + 0.005, lp.z)
		var t1 := c + (1.5 if _grounded else 1.6)
		_tk_add(c, k0, lr.basis, lp, STOP_ALL)
		_tk_add(t1, cr_hand, lr.basis, lp, STOP_ALL)
		_su_on = true
		_su_t1 = t1
		_su_a = _root_at(lr.basis, lp, cr_hand)
		_su_b = _root_at(ys, ps, cr_sit)
		_su_pa = lp
		_su_pb = ps
		t_end = t1 + SU_KT[SU_KT.size() - 1]
		head_till = t1
	var root := _cr_eval(out, since)
	# Contact lift (as in the get-up): where the blend between keys would dip a joint into
	# the mat, the body is carried up, dilated over +-LIFT_WIN so it rises smoothly.
	if since < t_end + LIFT_WIN:
		var need := 0.0
		for k in LIFT_TAPS:
			var dl := (float(k) / float(LIFT_TAPS - 1) * 2.0 - 1.0) * LIFT_WIN
			var tau := clampf(since + dl, c, t_end)
			var r2 := root if dl == 0.0 else _cr_eval(_lift_tmp, tau)
			var pp := out if dl == 0.0 else _lift_tmp
			var wgt := 1.0 - (dl / LIFT_WIN) * (dl / LIFT_WIN)
			need = maxf(need, _sink(pp, r2) * wgt * wgt)
		root.origin.y += need
	# Coming to: the head rolls from side to side before the hand comes up.
	if since < head_till:
		var u := (since - c) / maxf(head_till - c, 0.01)
		var env := sin(PI * u)
		out.v[FighterPose.NECK_ROT] += Vector3(0.0, 0.35 * sin(u * TAU * 1.5) * env, 0.0)
	return root


## Come-round evaluation at `x`: the key track, or the weight-driven sit-up after _su_t1.
func _cr_eval(out: FighterPose, x: float) -> Transform3D:
	if _sw_on and x > _sw_t0:
		return _swing(out, x - _sw_t0)
	if _su_on and x > _su_t1:
		return _situp(out, x - _su_t1)
	return _tk_eval(out, x)


# Weight-driven sit-up (back come-round), `tau` seconds after the hand reached the head. Not a
# straight blend: the left hand is planted on the mat beside the ribs first (SU_HAND s), the head
# lifts and the chin tucks (it leads), then the trunk comes up about the seat as the pivot,
# rolled a little over the posting arm. Progress follows SU_KT / SU_KV / SU_KM: it hangs (the
# weight has to come over the elbow), accelerates through the middle of the arc and brakes
# into the sit. The pelvis stays on the mat, the feet slide in on the mat, the posting hand
# stays where it was planted (the arm unbends as the shoulder rises over it).
const SU_KT: Array[float] = [0.0, 0.4, 1.0, 1.8, 2.7]
const SU_KV: Array[float] = [0.0, 0.0, 0.08, 0.6, 1.0]
const SU_KM: Array[float] = [0.0, 0.0, 0.25, 1.1, 0.0]
const SU_HAND := 0.55
const SU_ROLL := 0.28
const SU_CURL := 0.22
const SU_CHIN := 0.4
## Face-down come-round: the seat relative to the kneeling pelvis (yaw frame).
const FACE_SEAT := Vector3(0.18, 0.0, -0.12)
var _su_on := false
var _su_t1 := 0.0
var _su_a := Transform3D.IDENTITY
var _su_b := Transform3D.IDENTITY
var _su_pa := Vector3.ZERO
var _su_pb := Vector3.ZERO
var zsit := FighterPose.new()
var zsit2 := FighterPose.new()


## Monotone-ish cubic Hermite through (SU_KT, SU_KV) with slopes SU_KM; clamped at the ends.
static func _su_progress(tau: float) -> float:
	var n := SU_KT.size()
	if tau <= SU_KT[0]:
		return SU_KV[0]
	if tau >= SU_KT[n - 1]:
		return SU_KV[n - 1]
	var i := 0
	while tau > SU_KT[i + 1]:
		i += 1
	var h := SU_KT[i + 1] - SU_KT[i]
	var u := (tau - SU_KT[i]) / h
	var u2 := u * u
	var u3 := u2 * u
	return (2.0 * u3 - 3.0 * u2 + 1.0) * SU_KV[i] + (u3 - 2.0 * u2 + u) * h * SU_KM[i] \
			+ (-2.0 * u3 + 3.0 * u2) * SU_KV[i + 1] + (u3 - u2) * h * SU_KM[i + 1]


func _situp(out: FighterPose, tau: float) -> Transform3D:
	var w := clampf(_su_progress(tau), 0.0, 1.0)
	_lerp(out, cr_hand, cr_sit, w)
	var bump := sin(PI * w)
	# The trunk curls through the sit-up; the head leads (lifts and tucks early, lets go late).
	out.v[FighterPose.SPINE_ROT] += Vector3(SU_CURL * bump, 0.0, 0.0)
	var lead := _smooth(clampf(tau / 0.9, 0.0, 1.0)) * (1.0 - _smooth(clampf((w - 0.5) / 0.5, 0.0, 1.0)))
	out.v[FighterPose.NECK_ROT] += Vector3(SU_CHIN * lead, 0.0, 0.0)
	# Root: about the seat, rolled over the posting (left) arm on the way up.
	var q := _su_a.basis.get_rotation_quaternion().slerp(_su_b.basis.get_rotation_quaternion(), w)
	var bq := Basis(q)
	var roll := SU_ROLL * sin(PI * clampf(w / 0.85, 0.0, 1.0))
	bq = Basis((bq * Vector3.UP).normalized(), roll) * bq
	var root := _root_at(bq, _su_pa.lerp(_su_pb, w), out)
	var inv := root.affine_inverse()
	# The feet slide in on the mat (heels drawn up), no lift with the turning root.
	var wf := _smooth(clampf((w - 0.05) / 0.8, 0.0, 1.0))
	for ch: int in [FighterPose.FOOT_L, FighterPose.FOOT_R]:
		var fw := (_su_a * (cr_hand.v[ch] as Vector3)).lerp(_su_b * (cr_sit.v[ch] as Vector3), wf)
		fw.y = lerpf(fw.y, maxf(fw.y, PoseLibrary.ANKLE_Y), wf)
		out.v[ch] = inv * fw
	# The posting hand: planted early, then it stays put.
	var hp := _smooth(clampf(tau / SU_HAND, 0.0, 1.0))
	var hw := (_su_a * (cr_hand.v[FighterPose.HAND_L] as Vector3)).lerp(_su_b * (cr_sit.v[FighterPose.HAND_L] as Vector3), hp)
	hw.y = lerpf(hw.y, maxf(hw.y, POST_Y), hp) + 0.08 * sin(PI * hp)
	out.v[FighterPose.HAND_L] = inv * hw
	var h0: Vector3 = out.v[FighterPose.HAND_L]
	var e0: Vector3 = out.v[FighterPose.ELBOW_L]
	_limb_floor(out, root, 0, false)
	# (Faded in with the hand move: the first frame is exactly the key pose.)
	out.v[FighterPose.HAND_L] = h0.lerp(out.v[FighterPose.HAND_L], hp)
	out.v[FighterPose.ELBOW_L] = e0.lerp(out.v[FighterPose.ELBOW_L], hp)
	# The other hand stays on the head.
	out.v[FighterPose.HAND_R] = rig.fk_head(out) + Vector3(-0.03, 0.06, 0.15)
	return root


## Face-down come-round poses (identity root, the frame of cr_sit): the side sit (the hips
## dropped to the left of the heels, both shins folded to the right, posted on the left hand)
## and half way round (the right leg swinging out and up to come in front).
func _build_situp() -> void:
	var p := zsit
	p.assign(cr_sit)
	var h0: Vector3 = cr_sit.v[FighterPose.HIP_POS]
	_torso(p, h0, Vector3(-0.55, -0.3, 0.0), Vector3(0.18, -0.15, 0.0), Vector3(0.4, -0.2, 0.0), 0.7)
	_fit_seat(p)
	var hc: Vector3 = p.v[FighterPose.HIP_POS]
	_leg(p, 0, Vector3(hc.x - 0.36, PoseLibrary.ANKLE_Y, hc.z + 0.3), Vector3(0.1, -0.2, 1.0), cr_sit.v[FighterPose.FOOT_L_ROT])
	_leg(p, 1, Vector3(hc.x - 0.5, PoseLibrary.ANKLE_Y, hc.z - 0.2), Vector3(-1.0, -0.2, 0.4), cr_sit.v[FighterPose.FOOT_R_ROT])
	_post(p, 0, Vector2(0.2, -0.14), Vector3(0.8, 0.0, -0.8), "zsit")
	_arm(p, 1, _knee_point(p, 1) + Vector3(0.0, 0.1, 0.05), Vector3(-0.5, -0.6, 0.4), Vector3(0.0, 0.4, 0.0))
	p = zsit2
	_lerp(p, zsit, cr_sit, 0.5)
	hc = p.v[FighterPose.HIP_POS]
	_leg(p, 1, Vector3(hc.x - 0.5, PoseLibrary.ANKLE_Y + 0.02, hc.z + 0.12), Vector3(-0.7, 0.6, 0.5),
			cr_sit.v[FighterPose.FOOT_R_ROT])
	_post(p, 0, Vector2(0.13, -0.26), Vector3(0.6, 0.0, -1.0), "zsit2")
	_arm(p, 1, rig.fk_head(p) + Vector3(-0.03, 0.02, 0.2), Vector3(-0.5, -0.5, 0.7), Vector3(0.0, 0.5, 0.0))


## Ground and pound cover (render-side hook for a hurt fighter under ground and pound, any
## body orientation): both forearms come over the face, blended in by `amount` (0..1). The
## hands travel around the shoulders (no cut through the head).
func cover(p: FighterPose, amount: float) -> void:
	var a := _smooth(amount)
	if a <= 0.0:
		return
	var hd := rig.fk_head(p)
	for s in 2:
		var sg := 1.0 if s == 0 else -1.0
		var sh := rig.fk_shoulder(p, s)
		var cur := (p.v[FighterPose.HAND_L + s] as Vector3) - sh
		var tgt := hd + Vector3(-0.03 * sg, 0.02 + 0.08 * float(s), 0.17) - sh
		p.v[FighterPose.HAND_L + s] = sh + cur.slerp(tgt, a)
		var pole: Vector3 = p.v[FighterPose.ELBOW_L + s]
		p.v[FighterPose.ELBOW_L + s] = pole.normalized().slerp(Vector3(sg, -0.4, -0.2).normalized(), a)
		_safe_pole(p, s)


# -----------------------------------------------------------------------------
# Round 7: top fighter knocked out from underneath, knockdowns against the fence
# -----------------------------------------------------------------------------

## Builds the top-KO poses (identity root; the side lie is body space as side_on).
func _build_round7() -> void:
	var st := lib.stance
	# Astride, just knocked out: knees wide on the mat, hips up off the heels (sitting on the
	# opponent), trunk upright but gone, head dropped, arms hanging.
	var p := top_kneel
	p.assign(st)
	_torso(p, Vector3(0.0, 0.6, 0.0), Vector3(0.15, 0.0, 0.0), Vector3(0.2, 0.0, 0.0), Vector3(0.75, 0.0, 0.15), 0.0)
	_fit_hip_y(p, _kneel_height(0.45))
	_kneel(p, 0, Vector2(0.55, 0.85), Vector2(0.15, -1.0), KNEEL_ANKLE, "top_kneel")
	_kneel(p, 1, Vector2(-0.55, 0.85), Vector2(-0.15, -1.0), KNEEL_ANKLE, "top_kneel")
	_s(p, FighterPose.TOES, Vector3.ZERO)
	for s in 2:
		var sg := 1.0 if s == 0 else -1.0
		_arm(p, s, rig.fk_shoulder(p, s) + Vector3(0.06 * sg, -0.5, 0.14), Vector3(0.6 * sg, -0.3, -0.6))
	# Folding off: trunk over the knees, head hanging, arms trailing.
	p = top_slump
	p.assign(top_kneel)
	_torso(p, top_kneel.v[FighterPose.HIP_POS], Vector3(0.45, 0.0, 0.0), Vector3(0.5, 0.0, 0.0), Vector3(0.9, 0.0, 0.25), 0.0)
	for s in 2:
		var sg := 1.0 if s == 0 else -1.0
		_arm(p, s, rig.fk_shoulder(p, s) + Vector3(0.1 * sg, -0.45, 0.25), Vector3(0.6 * sg, -0.3, -0.6))
	# Limp on the side (b = the side lain on): as the curled side lie, but nothing held: the
	# upper arm falls along the flank, the hand onto the front of the thigh, the head on the mat.
	for b in 2:
		var sb := 1.0 if b == 0 else -1.0
		var tp := 1 - b
		p = ko_side[b]
		p.assign(side_on[b])
		_torso(p, side_on[b].v[FighterPose.HIP_POS], Vector3(0.25, 0.0, 0.0), Vector3(0.3, 0.0, sb * 0.3),
				Vector3(0.3, 0.0, -sb * 0.9), 0.0)
		_arm(p, tp, Vector3(-sb * 0.02, -0.02, 0.2), Vector3(-sb * 0.6, 0.2, -0.5), Vector3(0.0, 0.3, 0.0))
		var hb := rig.fk_head(p) + Vector3(0.0, -0.05, 0.32)
		hb.x = sb * (R_PELVIS - POST_Y)
		_arm(p, b, hb, Vector3(sb * 0.4, -1.0, -0.3), Vector3(0.0, 0.3, 0.0))


# Face-down come-round, the leg swing out of the side sit (`tau` s after the hold): the right
# foot travels on an arc on the mat round the right hip (outside, never through the body),
# drawn in a little towards the hip half way with the knee lifted, from behind to in front;
# the trunk turns square, the left foot and the posted hand slide to their sitting spots.
const SW_HOLD := 0.6
const SW_LEN := 1.7
var _sw_on := false
var _sw_t0 := 0.0
var _sw_a := Transform3D.IDENTITY
var _sw_b := Transform3D.IDENTITY
var _sw_pa := Vector3.ZERO
var _sw_pb := Vector3.ZERO
var _sw_yaw := Basis.IDENTITY


func _swing(out: FighterPose, tau: float) -> Transform3D:
	var w := _smooth(clampf(tau / SW_LEN, 0.0, 1.0))
	var bump := sin(PI * w)
	_lerp(out, zsit, cr_sit, w)
	var root := _root_at(_sw_yaw, _sw_pa.lerp(_sw_pb, w), out)
	var inv := root.affine_inverse()
	# Left foot and posted hand: on the mat, straight to their sitting spots.
	var fl := (_sw_a * (zsit.v[FighterPose.FOOT_L] as Vector3)).lerp(_sw_b * (cr_sit.v[FighterPose.FOOT_L] as Vector3), w)
	fl.y = maxf(fl.y, PoseLibrary.ANKLE_Y)
	out.v[FighterPose.FOOT_L] = inv * fl
	var hl := (_sw_a * (zsit.v[FighterPose.HAND_L] as Vector3)).lerp(_sw_b * (cr_sit.v[FighterPose.HAND_L] as Vector3), w)
	hl.y = maxf(hl.y, POST_Y)
	out.v[FighterPose.HAND_L] = inv * hl
	# Right foot: polar about the right hip's mat point, the short way round the outside.
	var fa := _sw_a * (zsit.v[FighterPose.FOOT_R] as Vector3)
	var fb := _sw_b * (cr_sit.v[FighterPose.FOOT_R] as Vector3)
	var ca := _sw_a * rig.fk_hip(zsit, 1)
	var cb := _sw_b * rig.fk_hip(cr_sit, 1)
	var c := ca.lerp(cb, w)
	var va := Vector2(fa.x - ca.x, fa.z - ca.z)
	var vb := Vector2(fb.x - cb.x, fb.z - cb.z)
	var d := wrapf(vb.angle() - va.angle(), -PI, PI)
	# Outside = away from the pelvis (the hip is on the right of it).
	var pm := _sw_pa.lerp(_sw_pb, 0.5)
	var outv := Vector2(ca.x - pm.x, ca.z - pm.z)
	if Vector2.RIGHT.rotated(va.angle() + d * 0.5).dot(outv) < 0.0:
		d -= signf(d) * TAU
	var r := lerpf(va.length(), vb.length(), w) * (1.0 - 0.22 * bump)
	var ang := va.angle() + d * w
	var fr := Vector3(c.x + cos(ang) * r, lerpf(fa.y, fb.y, w) + 0.02 * bump, c.z + sin(ang) * r)
	fr.y = maxf(fr.y, PoseLibrary.ANKLE_Y)
	out.v[FighterPose.FOOT_R] = inv * fr
	# The knee lifts as the foot comes round.
	var kp: Vector3 = out.v[FighterPose.KNEE_R]
	out.v[FighterPose.KNEE_R] = (kp.normalized() + Vector3(0.0, 1.3 * bump, 0.0)).normalized()
	return root
