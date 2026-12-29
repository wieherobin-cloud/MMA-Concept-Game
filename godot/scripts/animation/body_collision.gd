class_name BodyCollision
extends RefCounted
## Render-side body collision correction (no gameplay effect). After both fighters' animators
## posed their skeletons, a capsule body model of each fighter (17 capsules sized to the
## character mesh, see tools/body/body_fit.gd) is tested for
##  - self-penetration: gloves / forearms / elbows through the own head, neck, torso or legs,
##    knees / shins / feet through the other leg, arms through the other arm;
##  - inter-fighter penetration: any part of one fighter inside any part of the other (heads
##    in the rear-naked choke, torsos in the clinch and on the ground, limbs, gloves).
## Penetrations are resolved by moving IK goals (hand goal, elbow pole, knee pole, foot goal
## of a lifted foot), a small head rotation (FighterRig.head_push) and, between the two
## torsos, a pelvis shift (FighterPose.ADD_HIP_POS). The goals are moved in a small
## Gauss-Seidel loop on the capsule model, then FighterRig re-solves the IK once per body
## that has a correction. Contact at the surface stays allowed (a landed glove, grips, the
## choking arm round the neck, chest-to-chest pressure); only the part inside the surface is
## removed. At close range (pelvis distance < CLOSE_DIST: clinch, ground, choke) only the heads
## are kept apart between the fighters, by head turns and, when the turns cannot reach, a hip
## shift (_separate_heads).
##
## State carried from frame to frame (per fighter and reset when its visual changes, except the
## head side memory, which belongs to the pair):
##  - rate limiter (_limit): the correction of each node and the torso shift change by at most
##    MAX_RATE per second (4 cm per frame), unless the raw node itself moves faster than
##    FAST_RATE; arms whose raw elbow moves faster than WILD_RATE are left alone;
##  - knocked arms (_hold): an arm that a strike pushed aside starts the next frame from there
##    and swings back over about ten frames;
##  - elbow guard (_guard_elbows): last frame's hand / elbow goals, so an elbow never flips by
##    more than ELBOW_JUMP in a frame; a held correction decays by GUARD_DECAY per frame and the
##    body keeps being re-solved until it has faded;
##  - the raw node positions of the last frame (speeds for the two rules above) and the stuck
##    tracking of CLOSE_FULL;
##  - head side memory (_hn): the side the two heads met on, kept for HEAD_SIDE_FRAMES, so
##    heads that the raw poses swing through each other are pushed back the way they came.
## Nothing is fed back into the animator: the raw pose of every frame is the animator's own.
## Allocation-free per frame (packed arrays sized once, value types only).
##
## Use: `var bc := BodyCollision.new()`, every render frame after both fighters updated:
## `bc.resolve(visual_a, visual_b, delta)` (visual_b may be null: self collision only).
## `measure(va, vb)` only measures (fills worst_self / worst_inter and their part names).

# --- Body parts (capsules) ---------------------------------------------------------------
const HEAD := 0
const NECK := 1
const CHEST := 2
const ABDOMEN := 3
const PELVIS := 4
const UPPER_L := 5
const UPPER_R := 6
const FORE_L := 7
const FORE_R := 8
const GLOVE_L := 9
const GLOVE_R := 10
const THIGH_L := 11
const THIGH_R := 12
const SHIN_L := 13
const SHIN_R := 14
const FOOT_L := 15
const FOOT_R := 16
const N := 17
const NAMES: Array[StringName] = [&"head", &"neck", &"chest", &"abdomen", &"pelvis", &"upper_l", &"upper_r",
		&"fore_l", &"fore_r", &"glove_l", &"glove_r", &"thigh_l", &"thigh_r", &"shin_l", &"shin_r",
		&"foot_l", &"foot_r"]

## Capsule radii (m, model scale 1). Fitted to the Superhero_Male mesh with
## tools/body/body_fit.gd (rest pose): torso parts are horizontal capsules matched to the
## measured half width / depth of their slices, limbs use about the median vertex distance to
## the bone (soft tissue compresses; bulges sit on one side only).
const RADIUS: Array[float] = [0.09, 0.055, 0.13, 0.105, 0.11, 0.056, 0.056, 0.045, 0.045,
		0.05, 0.05, 0.083, 0.083, 0.052, 0.052, 0.04, 0.04]

## Torso / head capsule end points in the rest pose (model space, m). Pelvis and chest are
## horizontal (left-right) capsules; the abdomen blends the pelvis and chest frames.
const REST_PELVIS: Array[Vector3] = [Vector3(0.05, 1.0, -0.025), Vector3(-0.05, 1.0, -0.025)]
const REST_ABDOMEN: Array[Vector3] = [Vector3(0.04, 1.135, 0.0), Vector3(-0.04, 1.135, 0.0)]
const REST_CHEST: Array[Vector3] = [Vector3(0.08, 1.355, -0.02), Vector3(-0.08, 1.355, -0.02)]
const REST_HEAD: Array[Vector3] = [Vector3(0.0, 1.665, 0.008), Vector3(0.0, 1.72, 0.008)]
## The foot capsule ends this share of the way from the ankle to the toe tip: its round end then
## closes with the toes instead of standing 4 cm in front of them.
const FOOT_LEN := 0.85
## Glove capsule along the hand: from the wrist + GLOVE_A to the fist centre + GLOVE_B.
const GLOVE_A := 0.03
const GLOVE_B := 0.022

# --- Movable nodes ---------------------------------------------------------------------------
const N_HAND_L := 0
const N_HAND_R := 1
const N_ELBOW_L := 2
const N_ELBOW_R := 3
const N_KNEE_L := 4
const N_KNEE_R := 5
const N_FOOT_L := 6
const N_FOOT_R := 7
const N_HEAD := 8
const NODES := 9
## The two capsules that use each node.
const NODE_CAPS: Array[int] = [FORE_L, GLOVE_L, FORE_R, GLOVE_R, UPPER_L, FORE_L, UPPER_R, FORE_R,
		THIGH_L, SHIN_L, THIGH_R, SHIN_R, SHIN_L, FOOT_L, SHIN_R, FOOT_R, HEAD, NECK]
## Node at end a / end b of each capsule (-1 = fixed: torso, shoulder, hip joint).
const CAP_NA: Array[int] = [N_HEAD, -1, -1, -1, -1, -1, -1, N_ELBOW_L, N_ELBOW_R, N_HAND_L, N_HAND_R,
		-1, -1, N_KNEE_L, N_KNEE_R, N_FOOT_L, N_FOOT_R]
const CAP_NB: Array[int] = [N_HEAD, N_HEAD, -1, -1, -1, N_ELBOW_L, N_ELBOW_R, N_HAND_L, N_HAND_R, N_HAND_L, N_HAND_R,
		N_KNEE_L, N_KNEE_R, N_FOOT_L, N_FOOT_R, N_FOOT_L, N_FOOT_R]
## Capsules that ride with a torso shift (everything above the hips plus the thigh roots).
const CAP_TORSO_A: Array[bool] = [true, true, true, true, true, true, true, true, true, true, true,
		true, true, false, false, false, false]
const CAP_TORSO_B: Array[bool] = [true, true, true, true, true, true, true, true, true, true, true,
		false, false, false, false, false, false]
## Node mobility (share of a correction a node takes). The head turns only a little.
const MOB_HAND := 1.0
const MOB_ELBOW := 1.0
const MOB_KNEE := 1.0
const MOB_HEAD := 0.6
## A foot moves only when lifted: mobility 0 at the planted ankle height, 1 from FOOT_FREE_H
## (m above the mat, sim scale). Planted feet never slide.
const FOOT_PLANT_H := 0.11
const FOOT_FREE_H := 0.17

## Self pairs (non-adjacent parts that may not overlap), flattened [i, j, ...].
const SELF_PAIRS: Array[int] = [
	# Gloves.
	GLOVE_L, HEAD, GLOVE_L, NECK, GLOVE_L, CHEST, GLOVE_L, ABDOMEN, GLOVE_L, PELVIS,
	GLOVE_L, THIGH_L, GLOVE_L, THIGH_R, GLOVE_L, SHIN_L, GLOVE_L, SHIN_R,
	GLOVE_R, HEAD, GLOVE_R, NECK, GLOVE_R, CHEST, GLOVE_R, ABDOMEN, GLOVE_R, PELVIS,
	GLOVE_R, THIGH_L, GLOVE_R, THIGH_R, GLOVE_R, SHIN_L, GLOVE_R, SHIN_R,
	GLOVE_L, GLOVE_R, GLOVE_L, FORE_R, GLOVE_L, UPPER_R, GLOVE_R, FORE_L, GLOVE_R, UPPER_L,
	# Forearms (incl. the elbow end).
	FORE_L, HEAD, FORE_L, NECK, FORE_L, CHEST, FORE_L, ABDOMEN, FORE_L, PELVIS, FORE_L, THIGH_L, FORE_L, THIGH_R,
	FORE_R, HEAD, FORE_R, NECK, FORE_R, CHEST, FORE_R, ABDOMEN, FORE_R, PELVIS, FORE_R, THIGH_L, FORE_R, THIGH_R,
	FORE_L, FORE_R, FORE_L, UPPER_R, FORE_R, UPPER_L,
	# Upper arms.
	UPPER_L, HEAD, UPPER_R, HEAD, UPPER_L, PELVIS, UPPER_R, PELVIS,
	# Legs.
	THIGH_L, THIGH_R, THIGH_L, SHIN_R, THIGH_R, SHIN_L, SHIN_L, SHIN_R,
	FOOT_L, FOOT_R, FOOT_L, SHIN_R, FOOT_R, SHIN_L, FOOT_L, THIGH_R, FOOT_R, THIGH_L,
	SHIN_L, CHEST, SHIN_R, CHEST, SHIN_L, ABDOMEN, SHIN_R, ABDOMEN, THIGH_L, CHEST, THIGH_R, CHEST,
	SHIN_L, HEAD, SHIN_R, HEAD,
]

## Penetration left on purpose (m, world): soft tissue, and the solver stops there.
const SLACK := 0.004
## Gauss-Seidel sweeps over the capsule model per IK solve.
const SWEEPS := 3
## Candidate pairs are collected once per IK round with this margin (m): parts that come
## within it may be pushed into contact by the sweeps.
const CAND_MARGIN := 0.04
## Torso shift limit per fighter (m) and head turn limit (rad).
const MAX_SHIFT := 0.12
const MAX_HEAD_TURN := 0.5
## Push share of a head at its turn limit (see _head_free).
const HEAD_SAT_W := 0.15
## Share of the heads' turn reach counted on before the hips are shifted (_separate_heads).
const HEAD_TURN_SHARE := 0.6
## Head side memory: kept this many frames after the heads were last near each other, and
## used when the contact normal turned further than acos(HEAD_SIDE_COS) away from it.
const HEAD_SIDE_FRAMES := 6
const HEAD_SIDE_COS := 0.3
## Largest correction of one node (m, sim scale), and the weight floor of a push (see _push).
const MAX_NODE := 0.15
const MIN_WEIGHT := 0.3
## Stuck limbs: depth (m) from which the torsos give way, integration gain (1/s), decay (1/s).
const STUCK_MIN := 0.01
const STUCK_GAIN := 4.0
const STUCK_DECAY := 1.5
## A bend (distance of the elbow / knee from the limb axis, m) below which its pole is not
## turned: a nearly straight limb has no stable bend direction.
const MIN_BEND := 0.05
## Elbow guard: a corrected elbow may move at most this much (m, sim scale) more per frame
## than the raw elbow; else the arm's hand correction is cut (GUARD_T, then none) and the
## elbow pole restored, with one more IK solve each (only on those frames).
const ELBOW_JUMP := 0.08
const GUARD_T := 0.35
## Per frame decay of a correction the guard holds (hand share, elbow pole turn in rad).
const GUARD_DECAY := 0.25
const GUARD_POLE_TURN := 0.25
## Rate limit of the corrections (m/s, sim scale): 4 cm per frame at 60 Hz.
const MAX_RATE := 2.4
## A strike at full force takes only this share of a push against the partner's arms: they are
## knocked aside, it keeps its line and lands where it was thrown. The arms it hits may move
## KNOCK_RATE times as fast as other corrections and get this many sweeps more.
const STRIKE_GIVE := 0.05
const KNOCK_RATE := 2.2
const KNOCK_SWEEPS := 3
## A knocked arm starts the next frame from where the strike pushed it, this share of the way
## (after 1/60 s): it stays on that side of the strike and swings back over about ten frames
## instead of flicking out and back within two. Below HOLD_MIN (m) it is let go.
const KNOCK_HOLD := 0.8
const HOLD_MIN := 0.004
## Raw node speed (m/s, sim scale) above which the rate limit is lifted: 10 cm per frame.
const FAST_RATE := 6.0
## Raw elbow speed (m/s) from which an arm is left uncorrected (15 cm per frame: the authored
## bend flips, any goal change lands the elbow anywhere).
const WILD_RATE := 9.0
## Second node pass on the corrected pose, on smoothly moving bodies only (hands, feet, head
## and torso; a second pole
## turn in the same frame flings the elbow).
const SECOND_ROUND := false
## Largest turn (rad) of an elbow / knee bend direction by the correction.
const MAX_POLE_TURN := 0.5
## Torso separation parts, and how far along an upper arm (from the shoulder) it counts.
const TORSO_SEP: Array[int] = [HEAD, NECK, CHEST, ABDOMEN, PELVIS, UPPER_L, UPPER_R]
const SHOULDER_PART := 0.4
## A glove this close (m) to the partner's torso, head, upper arms or thighs holds on: it follows
## the partner through the torso separation.
const GRIP_GAP := 0.03
## Mobility of a holding glove against anything but the partner.
const GRIP_MOB := 0.1
## Mobility of the elbow of a holding arm (the arm keeps its line to the hold).
const GRIP_ELBOW_MOB := 0.35
## Pelvis distance (m) below which holds count (clinch, ground).
const GRIP_TORSO_DIST := 0.75
## Clinch and ground (pelvis distance below CLOSE_DIST, m): the authored grapple poses hold
## each other on purpose (grips, the choking arm, chest to chest). Measured: a full
## inter-fighter pass there loosens the grips by 3-14 cm and the torsos are 10-22 cm inside
## each other by design of the poses, so only the heads are kept apart (head against the
## partner's head, neck, torso and upper arms); self collision runs as everywhere.
const CLOSE_DIST := 0.75
const CLOSE_FULL := false
const GRIP_PARTS: Array[int] = [HEAD, NECK, CHEST, ABDOMEN, PELVIS, UPPER_L, UPPER_R, FORE_L, FORE_R, THIGH_L, THIGH_R, SHIN_L, SHIN_R]

## Correction on / off (off: resolve() only measures, for before / after numbers).
var enabled := true
## Results of the last resolve() / measure() (m, world, measured after the correction).
var worst_self: Array[float] = [0.0, 0.0]
## Part indices [i, j] of the worst pair (see NAMES, pair_name()).
var worst_self_pair := PackedInt32Array([0, 0, 0, 0])
var worst_inter := 0.0
## Head against head (m), included in worst_inter.
var worst_head := 0.0
## Extra IK solves of the elbow guard in the last resolve().
var guards := 0
## Clinch / ground transitions (a grapple action playing on either fighter): limbs of one
## fighter passing through the other are pushed out too (holding gloves stay on their hold).
## Off by default, see the report numbers in tests/test_body_collision.gd.
var transition_limbs := false
var worst_inter_pair := PackedInt32Array([0, 0])
## Number of IK re-solves of the last resolve() (0 when nothing touched).
var resolves := 0
## Torso shifts of the last IK round (world m, for reports).
var last_shift: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
## Measure after resolve() (tests, QA). Off in the game: worst_* are not updated then.
var measure_after := true

var _bodies: Array[Body] = [Body.new(), Body.new()]
# Closest-point parameters of the last _seg_seg().
# Candidate pairs [kind, i, j] of the current round, and part subsets (scratch).
var _cand := PackedInt32Array()
var _cand_n := 0
var _close := false
var _trans := false
var _sub_x := PackedInt32Array()
var _sub_y := PackedInt32Array()
var _act := PackedInt32Array()
var _act_n := 0
var _self_pairs := PackedInt32Array(SELF_PAIRS)
## Head / head side memory (unit, fighter A minus fighter B, world): the side the heads met on.
## When the raw poses swing one head through the other (back entry: the centres cross in two
## frames), the heads are kept on that side instead of the push flipping with the normal.
var _hn := Vector3.ZERO
var _hn_new := Vector3.ZERO
var _hn_idle := 0
var _s := 0.0
var _t := 0.0


## One fighter's capsule model in world space plus its node corrections.
class Body:
	var v: FighterVisual
	var on := false
	var a := PackedVector3Array()
	var b := PackedVector3Array()
	var base_a := PackedVector3Array()
	var base_b := PackedVector3Array()
	var r := PackedFloat32Array()
	var c := PackedVector3Array()
	var ext := PackedFloat32Array()
	var d := PackedVector3Array()
	var mob := PackedFloat32Array()
	var shift := Vector3.ZERO
	var shift_mob := 1.0
	var xf := Transform3D.IDENTITY
	var inv := Basis.IDENTITY
	var lo := Vector3.ZERO
	var hi := Vector3.ZERO
	var h := 1.0
	var touched := false
	var live := false
	var rest_ok := false
	var p0 := Vector3.ZERO
	var c0 := Vector3.ZERO
	var h0 := Vector3.ZERO
	var pv: FighterVisual = null
	var stuck := Vector3.ZERO
	var pd := PackedVector3Array()
	var pshift := Vector3.ZERO
	var limited := false
	var jumped := false
	var jump_mask := 0
	var raw_n := PackedVector3Array()
	## Elbow guard: raw elbow of the last frame, corrected elbow of the last frame (model space).
	var praw_el: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
	var pel: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
	var pel_ok := false
	var ph: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
	var pe: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
	var pe_mod: Array[bool] = [false, false]
	var hpush := Quaternion.IDENTITY
	## Head node reach of this IK round (world m): a turn about the neck moves the head centre
	## only across the neck axis `harm`, by at most the turn left under MAX_HEAD_TURN x lever.
	var hreach := 0.0
	var harm := Vector3.UP
	var grip: Array[bool] = [false, false]
	## Share of a push each capsule takes against a movable part of the partner (STRIKE_GIVE for
	## a striking limb), and the nodes that a strike knocked aside in this round (bit mask).
	var give := PackedFloat32Array()
	var knocked := 0
	## Nodes that a strike knocked aside in the last frames and that swing back (bit mask).
	var held := 0

	func _init() -> void:
		give.resize(BodyCollision.N)
		a.resize(BodyCollision.N)
		b.resize(BodyCollision.N)
		base_a.resize(BodyCollision.N)
		base_b.resize(BodyCollision.N)
		r.resize(BodyCollision.N)
		c.resize(BodyCollision.N)
		ext.resize(BodyCollision.N)
		d.resize(BodyCollision.NODES)
		mob.resize(BodyCollision.NODES)
		pd.resize(BodyCollision.NODES)
		raw_n.resize(BodyCollision.NODES)


# =============================================================================
# Public
# =============================================================================

func resolve(va: FighterVisual, vb: FighterVisual, dt := 1.0 / 60.0) -> void:
	resolves = 0
	guards = 0
	last_shift[0] = Vector3.ZERO
	last_shift[1] = Vector3.ZERO
	for bd in _bodies:
		bd.grip[0] = false
		bd.grip[1] = false
	_hn_new = Vector3.ZERO
	var na := _load(0, va)
	var nb := _load(1, vb)
	_close = na and nb and _bodies[0].base_a[PELVIS].distance_squared_to(_bodies[1].base_a[PELVIS]) \
			< CLOSE_DIST * CLOSE_DIST * _bodies[0].h * _bodies[1].h
	_trans = _close and transition_limbs and (_acting(va) or _acting(vb))
	if enabled and (na or nb):
		_hold(_bodies[0], dt)
		_hold(_bodies[1], dt)
		_candidates(na, nb, CAND_MARGIN)
		if _cand_n > 0:
			if _trans:
				_grips(_bodies[0], _bodies[1])
				_grips(_bodies[1], _bodies[0])
			if na and nb and (not _close or CLOSE_FULL):
				# Gloves holding the partner keep their place against everything but the partner.
				_grips(_bodies[0], _bodies[1])
				_grips(_bodies[1], _bodies[0])
				_apply_stuck(_bodies[0], _bodies[1])
				_separate_torsos(_bodies[0], _bodies[1])
			if na and nb and _close and not CLOSE_FULL:
				_separate_heads(_bodies[0], _bodies[1])
			_act_n = 0
			_sweep_fix(true)
			_chain(_bodies[0])
			_chain(_bodies[1])
			# An arm knocked against its own chest needs a few more rounds to settle, and it has come
			# so far that the parts near it are looked up again.
			var more := KNOCK_SWEEPS if (_bodies[0].knocked | _bodies[1].knocked) != 0 else 0
			for sweep in SWEEPS - 1 + more:
				if more > 0 and sweep == 0:
					_act_n = 0
					_sweep_fix(true)
				else:
					_sweep_fix(false)
				_chain(_bodies[0])
				_chain(_bodies[1])
			if more > 0:
				# Caught between a strike and the own ribs it overlaps with the strike that flies
				# past, not with the ribs.
				_sweep_fix(false, true)
				_chain(_bodies[0])
				_chain(_bodies[1])

		for i in 2:
			var bd := _bodies[i]
			if not bd.on:
				continue
			_limit(bd, dt)
			# Arms corrected last frame are re-checked by the elbow guard even without contacts.
			if bd.live or bd.pe_mod[0] or bd.pe_mod[1] or bd.ph[0] != Vector3.ZERO or bd.ph[1] != Vector3.ZERO:
				_apply(bd)
				_build(bd)
				resolves += 1
		for i in 2:
			var bd := _bodies[i]
			if bd.on:
				bd.pel[0] = bd.v.rig.elbow_pos[0]
				bd.pel[1] = bd.v.rig.elbow_pos[1]
				bd.pel_ok = true
		# Second round on the corrected pose: the IK cannot place an elbow / knee exactly where
		# the node pass wanted it, so what is left (mostly fast transitions) is pushed once more.
		if SECOND_ROUND and _cand_n > 0 and _act_n > 0 and resolves > 0:
			if na and nb:
				_grips(_bodies[0], _bodies[1])
				_grips(_bodies[1], _bodies[0])
			_sweep_fix(false)
			for i in 2:
				var bd := _bodies[i]
				if bd.on and bd.touched and not bd.limited and not bd.jumped:
					_chain(bd)
					var st2 := 0.5 * MAX_RATE * clampf(dt, 0.0, 0.1) * bd.h
					for k in NODES:
						bd.d[k] = bd.d[k].limit_length(st2)
						bd.pd[k] += bd.inv * bd.d[k]
					_apply(bd, false)
					_build(bd)
					resolves += 1
	if enabled and na and nb and (not _close or CLOSE_FULL):
		if _cand_n > 0 and _act_n > 0:
			_update_stuck(_bodies[0], _bodies[1], dt)
		else:
			_bodies[0].stuck *= 1.0 - STUCK_DECAY * clampf(dt, 0.0, 0.1)
			_bodies[1].stuck *= 1.0 - STUCK_DECAY * clampf(dt, 0.0, 0.1)
	if _hn_new != Vector3.ZERO:
		_hn = _hn_new
		_hn_idle = 0
	elif _hn != Vector3.ZERO:
		_hn_idle += 1
		if _hn_idle > HEAD_SIDE_FRAMES:
			_hn = Vector3.ZERO
	if measure_after or not enabled:
		_measure(na, nb)


## Measures only (no correction).
func measure(va: FighterVisual, vb: FighterVisual) -> void:
	var na := _load(0, va)
	var nb := _load(1, vb)
	_measure(na, nb)


func _measure(na: bool, nb: bool) -> void:
	var cl := _close
	var tr := _trans
	_trans = false
	_close = false
	_clear(_bodies[0])
	_clear(_bodies[1])
	_candidates(na, nb, 0.0)
	worst_self[0] = 0.0
	worst_self[1] = 0.0
	worst_inter = 0.0
	worst_head = 0.0
	for n in _cand_n:
		var o := n * 3
		var kind := _cand[o]
		var i := _cand[o + 1]
		var j := _cand[o + 2]
		var x := _bodies[0] if kind != 1 else _bodies[1]
		var y := x if kind != 2 else _bodies[1]
		var dp := x.r[i] + y.r[j] - _seg_seg(x.a[i], x.b[i], y.a[j], y.b[j])
		if kind == 2:
			if i == HEAD and j == HEAD and dp > worst_head:
				worst_head = dp
			if dp > worst_inter:
				worst_inter = dp
				worst_inter_pair[0] = i
				worst_inter_pair[1] = j
		elif dp > worst_self[kind]:
			worst_self[kind] = dp
			worst_self_pair[kind * 2] = i
			worst_self_pair[kind * 2 + 1] = j
	_close = cl
	_trans = tr


# =============================================================================
# Capsule model
# =============================================================================

func _load(i: int, v: FighterVisual) -> bool:
	var bd := _bodies[i]
	bd.v = v
	bd.hpush = Quaternion.IDENTITY
	bd.on = v != null and is_instance_valid(v) and v.rig.skeleton != null and v.model != null
	if bd.on:
		_build(bd)
	return bd.on


## Capsules from the rig's last solve, in world space.
func _build(bd: Body) -> void:
	var v := bd.v
	var rig := v.rig
	var xf := world_xf(v) * v.model.transform
	bd.xf = xf
	bd.inv = xf.basis.inverse()
	var h := xf.basis.get_scale().x
	if h != bd.h or bd.r[HEAD] == 0.0:
		bd.h = h
		for k in N:
			bd.r[k] = RADIUS[k] * h
	if not bd.rest_ok:
		var rg := rig.rest_g
		bd.p0 = rg[rig.b_pelvis].origin
		bd.c0 = rg[rig.b_spine[2]].origin
		bd.h0 = rg[rig.b_head].origin
		bd.rest_ok = true
	var ba := bd.base_a
	var bb := bd.base_b
	var pel := Transform3D(rig.pelvis_basis, rig.pelvis_pos)
	var ch := rig.chest_xf
	var hd := Transform3D(rig.head_basis, rig.head_pos)
	var p0 := bd.p0
	var c0 := bd.c0
	var h0 := bd.h0
	ba[PELVIS] = xf * (pel * (REST_PELVIS[0] - p0))
	bb[PELVIS] = xf * (pel * (REST_PELVIS[1] - p0))
	ba[ABDOMEN] = xf * ((pel * (REST_ABDOMEN[0] - p0) + ch * (REST_ABDOMEN[0] - c0)) * 0.5)
	bb[ABDOMEN] = xf * ((pel * (REST_ABDOMEN[1] - p0) + ch * (REST_ABDOMEN[1] - c0)) * 0.5)
	ba[CHEST] = xf * (ch * (REST_CHEST[0] - c0))
	bb[CHEST] = xf * (ch * (REST_CHEST[1] - c0))
	ba[HEAD] = xf * (hd * (REST_HEAD[0] - h0))
	bb[HEAD] = xf * (hd * (REST_HEAD[1] - h0))
	ba[NECK] = xf * rig.neck_pos
	bb[NECK] = xf * rig.head_pos
	var mob := bd.mob
	for s in 2:
		var fist := rig.fist_pos[s]
		var wr := rig.wrist_pos[s]
		var ax := (fist - wr) * (1.0 / FighterRig.FIST_OFFSET)
		var el := xf * rig.elbow_pos[s]
		var kn := xf * rig.knee_pos[s]
		var an := xf * rig.ankle_pos[s]
		var w := xf * wr
		ba[UPPER_L + s] = xf * rig.shoulder_pos[s]
		bb[UPPER_L + s] = el
		ba[FORE_L + s] = el
		bb[FORE_L + s] = w
		ba[GLOVE_L + s] = xf * (wr + ax * GLOVE_A)
		bb[GLOVE_L + s] = xf * (fist + ax * GLOVE_B)
		ba[THIGH_L + s] = xf * rig.hip_joint_pos[s]
		bb[THIGH_L + s] = kn
		ba[SHIN_L + s] = kn
		bb[SHIN_L + s] = an
		ba[FOOT_L + s] = an
		bb[FOOT_L + s] = an.lerp(xf * rig.toe_pos[s], FOOT_LEN)
		mob[N_HAND_L + s] = MOB_HAND
		mob[N_ELBOW_L + s] = MOB_ELBOW
		mob[N_KNEE_L + s] = MOB_KNEE
		mob[N_FOOT_L + s] = clampf((an.y - FOOT_PLANT_H) / (FOOT_FREE_H - FOOT_PLANT_H), 0.0, 1.0)
	mob[N_HEAD] = MOB_HEAD
	bd.give.fill(1.0)
	bd.knocked = 0
	var sl := v.animator.strike_limb
	if sl >= 0:
		var g := lerpf(1.0, STRIKE_GIVE, v.animator.strike_drive)
		var k0 := UPPER_L + sl if sl < 2 else THIGH_L + sl - 2
		bd.give[k0] = g
		bd.give[k0 + 2] = g
		bd.give[k0 + 4] = g
	_head_reach(bd)
	# (His back is on the fence: the other one gives way.)
	bd.shift_mob = 1.0 - v.animator.grapples.clinch.back if v.animator._g_on else 1.0
	_clear(bd)


func _clear(bd: Body) -> void:
	var d := bd.d
	for k in NODES:
		d[k] = Vector3.ZERO
	bd.shift = Vector3.ZERO
	bd.touched = false
	if not bd.on:
		return
	var ba := bd.base_a
	var bb := bd.base_b
	var a := bd.a
	var b := bd.b
	var c := bd.c
	var ext := bd.ext
	var r := bd.r
	var lo := Vector3(INF, INF, INF)
	var hi := -lo
	for k in N:
		var pa := ba[k]
		var pb := bb[k]
		a[k] = pa
		b[k] = pb
		var cc := (pa + pb) * 0.5
		c[k] = cc
		var e := pa.distance_to(pb) * 0.5 + r[k]
		ext[k] = e
		var ev := Vector3(e, e, e)
		lo = lo.min(cc - ev)
		hi = hi.max(cc + ev)
	bd.lo = lo
	bd.hi = hi


## Current end points of capsule k = base + node corrections (+ torso shift).
func _cap(bd: Body, k: int) -> void:
	var pa := bd.base_a[k]
	var pb := bd.base_b[k]
	if CAP_TORSO_A[k]:
		pa += bd.shift
	if CAP_TORSO_B[k]:
		pb += bd.shift
	var na: int = CAP_NA[k]
	var nb: int = CAP_NB[k]
	if na >= 0:
		pa += bd.d[na]
	if nb >= 0:
		pb += bd.d[nb]
	bd.a[k] = pa
	bd.b[k] = pb
	bd.c[k] = (pa + pb) * 0.5
	bd.ext[k] = pa.distance_to(pb) * 0.5 + bd.r[k]


func _bounds(bd: Body) -> void:
	var lo := Vector3(INF, INF, INF)
	var hi := -lo
	for k in N:
		var e := Vector3.ONE * bd.ext[k]
		lo = lo.min(bd.c[k] - e)
		hi = hi.max(bd.c[k] + e)
	bd.lo = lo
	bd.hi = hi


## Refreshes the capsules that use node `nd`.
func _refresh_node(bd: Body, nd: int) -> void:
	var k0: int = NODE_CAPS[nd * 2]
	var k1: int = NODE_CAPS[nd * 2 + 1]
	_cap(bd, k0)
	_cap(bd, k1)


# =============================================================================
# Solver
# =============================================================================

## Candidate pairs (bounding spheres closer than `margin`), as [kind, i, j] triples:
## kind 0 / 1 = self pair of fighter 0 / 1, kind 2 = fighter 0 part i against fighter 1 part j.
func _candidates(na: bool, nb: bool, margin: float) -> void:
	_cand_n = 0
	var sp := _self_pairs
	var np := sp.size()
	for f in 2:
		if not (na if f == 0 else nb):
			continue
		var bd := _bodies[f]
		var c := bd.c
		var ext := bd.ext
		var k := 0
		while k < np:
			var i := sp[k]
			var j := sp[k + 1]
			k += 2
			var lim := ext[i] + ext[j] + margin
			if c[i].distance_squared_to(c[j]) < lim * lim:
				_add_cand(f, i, j)
	if not (na and nb):
		return
	var x := _bodies[0]
	var y := _bodies[1]
	var m := Vector3.ONE * margin
	var xlo := x.lo - m
	var xhi := x.hi + m
	var ylo := y.lo - m
	var yhi := y.hi + m
	if xlo.x > yhi.x or ylo.x > xhi.x or xlo.y > yhi.y or ylo.y > xhi.y or xlo.z > yhi.z or ylo.z > xhi.z:
		return
	# Parts of x inside y's box and parts of y inside x's box.
	var nx := 0
	var ny := 0
	var xc := x.c
	var yc := y.c
	var xe := x.ext
	var ye := y.ext
	for k in N:
		var e := xe[k] + margin
		var c := xc[k]
		if c.x + e >= ylo.x and c.x - e <= yhi.x and c.y + e >= ylo.y and c.y - e <= yhi.y \
				and c.z + e >= ylo.z and c.z - e <= yhi.z:
			_sub_x[nx] = k
			nx += 1
		e = ye[k] + margin
		c = yc[k]
		if c.x + e >= xlo.x and c.x - e <= xhi.x and c.y + e >= xlo.y and c.y - e <= xhi.y \
				and c.z + e >= xlo.z and c.z - e <= xhi.z:
			_sub_y[ny] = k
			ny += 1
	for a in nx:
		var i := _sub_x[a]
		var ci := xc[i]
		var ei := xe[i] + margin
		for b in ny:
			var j := _sub_y[b]
			var lim := ei + ye[j]
			if ci.distance_squared_to(yc[j]) < lim * lim:
				_add_cand(2, i, j)


func _add_cand(kind: int, i: int, j: int) -> void:
	if kind == 2 and _close and not (_close_pair(i, j) or (_trans and _limb_pair(i, j))):
		return
	var o := _cand_n * 3
	if o + 3 > _cand.size():
		return
	_cand[o] = kind
	_cand[o + 1] = i
	_cand[o + 2] = j
	_cand_n += 1


## A fixing pass. `all`: over every candidate, remembering the touching ones in the active
## list; else over the active list only. `own`: only the pairs within one body.
func _sweep_fix(all: bool, own := false) -> void:
	var n_items := _cand_n if all else _act_n
	for n in n_items:
		var o := (n if all else _act[n]) * 3
		var kind := _cand[o]
		if own and kind == 2:
			continue
		var i := _cand[o + 1]
		var j := _cand[o + 2]
		var x := _bodies[0] if kind != 1 else _bodies[1]
		var y := x if kind != 2 else _bodies[1]
		var dp := x.r[i] + y.r[j] - _seg_seg(x.a[i], x.b[i], y.a[j], y.b[j])
		if all and dp > -CAND_MARGIN * 0.5 and _act_n < _act.size():
			_act[_act_n] = n
			_act_n += 1
		if kind == 2 and i == HEAD and j == HEAD:
			var hn := _head_side(x, y, dp)
			if hn != Vector3.ZERO:
				dp = x.r[i] + y.r[j] - (x.a[i].lerp(x.b[i], _s) - y.a[j].lerp(y.b[j], _t)).dot(hn)
				if dp > SLACK:
					_push(x, i, y, j, dp, hn)
				continue
		if dp > SLACK:
			_push(x, i, y, j, dp)


## Closest points of segments p1-q1 and p2-q2: parameters in _s / _t, returns the distance.
func _seg_seg(p1: Vector3, q1: Vector3, p2: Vector3, q2: Vector3) -> float:
	var d1 := q1 - p1
	var d2 := q2 - p2
	var rr := p1 - p2
	var a := d1.dot(d1)
	var e := d2.dot(d2)
	var f := d2.dot(rr)
	var s := 0.0
	var t := 0.0
	if a <= 1e-10 and e <= 1e-10:
		pass
	elif a <= 1e-10:
		t = clampf(f / e, 0.0, 1.0)
	else:
		var c := d1.dot(rr)
		if e <= 1e-10:
			s = clampf(-c / a, 0.0, 1.0)
		else:
			var b := d1.dot(d2)
			var den := a * e - b * b
			s = clampf((b * f - c * e) / den, 0.0, 1.0) if den > 1e-10 else 0.0
			t = (b * s + f) / e
			if t < 0.0:
				t = 0.0
				s = clampf(-c / a, 0.0, 1.0)
			elif t > 1.0:
				t = 1.0
				s = clampf((b - c) / a, 0.0, 1.0)
	_s = s
	_t = t
	return (p1 + d1 * s).distance_to(p2 + d2 * t)


## Pushes capsule i of x and j of y apart along their closest-point normal, through the
## movable nodes of both (minimum-norm split by mobility and position along the capsule).
func _push(x: Body, i: int, y: Body, j: int, depth: float, nrm := Vector3.ZERO) -> bool:
	var xa: int = CAP_NA[i]
	var xb: int = CAP_NB[i]
	var ya: int = CAP_NA[j]
	var yb: int = CAP_NB[j]
	var xm := x.mob
	var ym := y.mob
	var wxa := 0.0
	var wxb := 0.0
	var wya := 0.0
	var wyb := 0.0
	var wya_full := false
	if xa == xb:
		if xa >= 0:
			wxa = xm[xa]
	else:
		if xa >= 0:
			wxa = (1.0 - _s) * xm[xa]
		if xb >= 0:
			wxb = _s * xm[xb]
	# A holding glove stays on its hold (transition limb pass, see transition_limbs).
	if _trans and x != y and ((i >= GLOVE_L and i <= GLOVE_R and x.grip[i - GLOVE_L]) or (j >= GLOVE_L and j <= GLOVE_R and y.grip[j - GLOVE_L])):
		return false
	if x != y:
		# A glove against the partner always moves (to the surface it holds or hits).
		# (A holding glove keeps its authored place: GRIP_MOB, see _grips.)
		if (i == GLOVE_L or i == GLOVE_R) and not x.grip[i - GLOVE_L]:
			wxa = 1.0
		if (j == GLOVE_L or j == GLOVE_R) and not y.grip[j - GLOVE_L]:
			wya_full = true
	if ya == yb:
		if ya >= 0:
			wya = ym[ya]
	else:
		if ya >= 0:
			wya = (1.0 - _t) * ym[ya]
		if yb >= 0:
			wyb = _t * ym[yb]
	if wya_full:
		wya = 1.0
	if x != y:
		if xa == N_HEAD and xb == N_HEAD:
			wxa *= _head_free(x)
		if ya == N_HEAD and yb == N_HEAD:
			wya *= _head_free(y)
		var gx := x.give[i]
		var gy := y.give[j]
		if gx != gy:
			# A strike against an arm: the arm gives way (an upper arm only to a kick, there is
			# little room between it and the chest).
			if gx < gy and j >= (UPPER_L if i >= THIGH_L else FORE_L) and j <= GLOVE_R:
				wxa *= gx
				wxb *= gx
				y.knocked |= (1 << ya if ya >= 0 else 0) | (1 << yb if yb >= 0 else 0)
			elif gy < gx and i >= (UPPER_L if j >= THIGH_L else FORE_L) and i <= GLOVE_R:
				wya *= gy
				wyb *= gy
				x.knocked |= (1 << xa if xa >= 0 else 0) | (1 << xb if xb >= 0 else 0)
	var sum := wxa * wxa + wxb * wxb + wya * wya + wyb * wyb
	if sum < 1e-3:
		return false
	# Contacts near a fixed joint (a shoulder, a hip) or on a barely movable node are only
	# partly resolved here: a tiny weight must not turn into a huge node move.
	sum = maxf(sum, MIN_WEIGHT)
	var px := x.a[i].lerp(x.b[i], _s)
	var py := y.a[j].lerp(y.b[j], _t)
	var n := px - py
	var dl := n.length()
	if nrm != Vector3.ZERO:
		n = nrm
	elif dl > 1e-6:
		n /= dl
	else:
		# Axes cross: push apart from the other capsule's centre (or up as the last resort).
		n = x.c[i] - y.c[j]
		if n.length_squared() < 1e-10:
			n = Vector3.UP
		n = n.normalized()
	var lam := (depth - SLACK) / sum
	if wxa > 0.0:
		_move(x, xa, n * (lam * wxa))
	if wxb > 0.0:
		_move(x, xb, n * (lam * wxb))
	if wya > 0.0:
		_move(y, ya, n * (-lam * wya))
	if wyb > 0.0:
		_move(y, yb, n * (-lam * wyb))
	return true


## Arms that a strike knocked aside in the last frames start from there (see KNOCK_HOLD). The
## own strike of such an arm is not held back.
func _hold(bd: Body, dt: float) -> void:
	if bd.held == 0 or not bd.on or bd.v != bd.pv:
		return
	var keep := pow(KNOCK_HOLD, clampf(dt, 0.0, 0.1) * 60.0)
	for k in N_ELBOW_R + 1:
		if bd.held & (1 << k):
			var side := k % 2  # hand l / r, elbow l / r
			bd.d[k] = bd.xf.basis * (bd.pd[k] * (keep * bd.give[FORE_L + side]))
			_refresh_node(bd, k)
			bd.touched = true
	_bounds(bd)


## Head node limits of this round (see Body.hreach), from the capsules of the last solve.
func _head_reach(bd: Body) -> void:
	var hc := (bd.base_a[HEAD] + bd.base_b[HEAD]) * 0.5
	var arm := hc - bd.base_a[NECK]
	if arm.length_squared() < 1e-8:
		bd.hreach = 0.0
		return
	var lever := arm.length() * 0.45 + hc.distance_to(bd.base_b[NECK]) * 0.55
	bd.harm = arm.normalized()
	bd.hreach = maxf(MAX_HEAD_TURN - bd.hpush.get_angle(), 0.0) * lever


## Share of a push the head still takes: 1 while it can turn, down to HEAD_SAT_W at its
## reach, so the Gauss-Seidel sweeps hand the rest of a head / head contact to the partner.
func _head_free(bd: Body) -> float:
	if bd.hreach < 1e-4:
		return HEAD_SAT_W
	return lerpf(1.0, HEAD_SAT_W, clampf(bd.d[N_HEAD].length() / bd.hreach, 0.0, 1.0))


## Moves node `nd` by `dv`, keeping gloves, knees and feet above the mat, and refreshes its
## capsules.
func _move(bd: Body, nd: int, dv: Vector3) -> void:
	var dd := bd.d[nd] + dv
	if nd != N_HEAD and nd != N_ELBOW_L and nd != N_ELBOW_R:
		var cap: int = NODE_CAPS[nd * 2 + 1]  # glove / shin / foot
		var y0 := bd.base_b[cap].y if nd <= N_HAND_R else bd.base_a[cap].y
		var lim := minf(y0, bd.r[cap])
		if y0 + dd.y < lim:
			dd.y = lim - y0
	if nd == N_HEAD:
		dd -= bd.harm * bd.harm.dot(dd)
		dd = dd.limit_length(bd.hreach)
	bd.d[nd] = dd.limit_length(MAX_NODE * bd.h)
	bd.touched = true
	_cap(bd, NODE_CAPS[nd * 2])
	_cap(bd, NODE_CAPS[nd * 2 + 1])


## Torso against torso (neck, chest, abdomen, pelvis; head against torso): shifts the hips
## of both fighters apart (split by shift_mob), which carries the upper body, arms and hands.
func _separate_torsos(x: Body, y: Body) -> void:
	if x.lo.x > y.hi.x or y.lo.x > x.hi.x or x.lo.z > y.hi.z or y.lo.z > x.hi.z:
		return
	for it in 2:
		var best := SLACK
		var bn := Vector3.ZERO
		for i in TORSO_SEP:
			for j in TORSO_SEP:
				if i == HEAD and j == HEAD:
					continue  # head against head: the heads turn (node pass)
				var lim := x.ext[i] + y.ext[j]
				if x.c[i].distance_squared_to(y.c[j]) >= lim * lim:
					continue
				var dp := x.r[i] + y.r[j] - _seg_seg(x.a[i], x.b[i], y.a[j], y.b[j])
				# Upper arms count as torso only at the shoulder.
				if (i >= UPPER_L and _s > SHOULDER_PART) or (j >= UPPER_L and _t > SHOULDER_PART):
					continue
				if dp > best:
					best = dp
					bn = _normal(x, i, y, j)
		if bn == Vector3.ZERO:
			break
		_shift_apart(x, y, bn, best - SLACK)


func _normal(x: Body, i: int, y: Body, j: int) -> Vector3:
	var bn := x.a[i].lerp(x.b[i], _s) - y.a[j].lerp(y.b[j], _t)
	if bn.length_squared() < 1e-10:
		bn = x.c[PELVIS] - y.c[PELVIS]
	if bn.length_squared() < 1e-10:
		return Vector3.UP
	return bn.normalized()


## Shifts both torsos apart by `mv` along `bn` (split by shift_mob). Gloves that held the
## partner keep holding: they follow the partner's shift.
func _shift_apart(x: Body, y: Body, bn: Vector3, mv: float) -> void:
	var wx := x.shift_mob
	var wy := y.shift_mob
	var sum := wx + wy
	if sum < 1e-6 or mv <= 0.0:
		return
	var ox := x.shift
	var oy := y.shift
	x.shift = (x.shift + bn * (mv * wx / sum)).limit_length(MAX_SHIFT * x.h)
	y.shift = (y.shift - bn * (mv * wy / sum)).limit_length(MAX_SHIFT * y.h)
	var dx := x.shift - ox
	var dy := y.shift - oy
	for s in 2:
		if x.grip[s]:
			x.d[N_HAND_L + s] += dy - dx
		if y.grip[s]:
			y.d[N_HAND_L + s] += dx - dy
	x.touched = true
	y.touched = true
	for k in N:
		_cap(x, k)
		_cap(y, k)


## Head / head normal (x minus y) to push along, from the side memory: ZERO = use the contact
## normal (and remember it). Call right after _seg_seg of the two heads (uses _s / _t).
func _head_side(x: Body, y: Body, dp: float) -> Vector3:
	var sgn := 1.0 if x == _bodies[0] else -1.0
	var n := x.a[HEAD].lerp(x.b[HEAD], _s) - y.a[HEAD].lerp(y.b[HEAD], _t)
	var nl := n.length()
	var mem := _hn * sgn
	if mem != Vector3.ZERO and (nl < 1e-4 or n.dot(mem) < HEAD_SIDE_COS * nl):
		return mem
	if dp > -CAND_MARGIN and nl > 1e-4:
		_hn_new = n * (sgn / nl)
	return Vector3.ZERO


## Close range (no torso pass there): a head / head overlap deeper than the two heads can turn
## out of (HEAD_TURN_SHARE of their reach) shifts the hips apart horizontally by the rest.
func _separate_heads(x: Body, y: Body) -> void:
	var lim := x.ext[HEAD] + y.ext[HEAD]
	if x.c[HEAD].distance_squared_to(y.c[HEAD]) >= lim * lim:
		return
	var dp := x.r[HEAD] + y.r[HEAD] - _seg_seg(x.a[HEAD], x.b[HEAD], y.a[HEAD], y.b[HEAD])
	var hn := _head_side(x, y, dp)
	if hn != Vector3.ZERO:
		dp = x.r[HEAD] + y.r[HEAD] - (x.a[HEAD].lerp(x.b[HEAD], _s) - y.a[HEAD].lerp(y.b[HEAD], _t)).dot(hn)
	var mv := dp - SLACK - HEAD_TURN_SHARE * (x.hreach + y.hreach)
	if mv <= 0.0:
		return
	var bn := hn if hn != Vector3.ZERO else _normal(x, HEAD, y, HEAD)
	bn.y = 0.0
	if bn.length_squared() < 0.04:
		return
	_shift_apart(x, y, bn.normalized(), mv)


## The part of an elbow / knee correction along the shoulder-hand (hip-ankle) line cannot be
## reached by turning the pole: the hand (lifted foot) moves instead, twice as far.
func _chain(bd: Body) -> void:
	for s in 2:
		var de := bd.d[N_ELBOW_L + s]
		if de != Vector3.ZERO:
			var u := bd.b[FORE_L + s] - bd.a[UPPER_L + s]
			if u.length_squared() > 1e-8:
				u = u.normalized()
				var par := u.dot(de)
				bd.d[N_ELBOW_L + s] = de - u * par
				bd.d[N_HAND_L + s] = (bd.d[N_HAND_L + s] + u * (par * 2.0 * bd.mob[N_HAND_L + s])).limit_length(MAX_NODE * bd.h)
				_refresh_node(bd, N_ELBOW_L + s)
				_refresh_node(bd, N_HAND_L + s)
		var dk := bd.d[N_KNEE_L + s]
		var fm := bd.mob[N_FOOT_L + s]
		if dk != Vector3.ZERO and fm > 0.0:
			var u := bd.b[SHIN_L + s] - bd.a[THIGH_L + s]
			if u.length_squared() > 1e-8:
				u = u.normalized()
				var par := u.dot(dk) * fm
				bd.d[N_KNEE_L + s] = dk - u * par
				bd.d[N_FOOT_L + s] = (bd.d[N_FOOT_L + s] + u * (par * 2.0)).limit_length(MAX_NODE * bd.h)
				_refresh_node(bd, N_KNEE_L + s)
				_refresh_node(bd, N_FOOT_L + s)


## Marks the gloves of x that touch y's torso, head, upper arms or thighs (gap < GRIP_GAP).
func _grips(x: Body, y: Body) -> void:
	# Only in the clinch and on the ground (torsos close), not between strikers.
	if x.base_a[PELVIS].distance_squared_to(y.base_a[PELVIS]) > GRIP_TORSO_DIST * GRIP_TORSO_DIST * x.h * y.h:
		return
	for s in 2:
		var g := GLOVE_L + s
		x.grip[s] = false
		for j in GRIP_PARTS:
			var lim := x.ext[g] + y.ext[j] + GRIP_GAP
			if x.c[g].distance_squared_to(y.c[j]) >= lim * lim:
				continue
			if _seg_seg(x.a[g], x.b[g], y.a[j], y.b[j]) - x.r[g] - y.r[j] < GRIP_GAP:
				x.grip[s] = true
				x.mob[N_HAND_L + s] = GRIP_MOB
				x.mob[N_ELBOW_L + s] = GRIP_ELBOW_MOB
				break



## Rate limit of the corrections: a node correction (and the torso shift) changes by at most
## MAX_RATE (m/s, sim scale) per frame, in model space (it moves with the fighter). A contact
## that appears or ends in one frame (a strike snapping back through the chest) is answered
## over a few frames instead of flinging the elbow: a brief overlap is less visible than a pop.
func _limit(bd: Body, dt: float) -> void:
	var fresh := bd.v != bd.pv
	if fresh:
		bd.pel_ok = false
		bd.ph[0] = Vector3.ZERO
		bd.ph[1] = Vector3.ZERO
		bd.pe_mod[0] = false
		bd.pe_mod[1] = false
	if bd.v != bd.pv:
		bd.pv = bd.v
		for k in NODES:
			bd.pd[k] = Vector3.ZERO
		bd.pshift = Vector3.ZERO
		bd.stuck = Vector3.ZERO
		bd.held = 0
	bd.held |= bd.knocked
	var step := MAX_RATE * clampf(dt, 0.0, 0.1) / bd.h
	var fast := FAST_RATE * clampf(dt, 0.0, 0.1) / bd.h
	var wild := WILD_RATE * clampf(dt, 0.0, 0.1) / bd.h
	var rig := bd.v.rig
	var rn := bd.raw_n
	var live := false
	bd.limited = false
	bd.jumped = false
	bd.jump_mask = 0
	var basis := bd.xf.basis
	for k in NODES:
		# Raw node of this frame (the rig still holds the uncorrected solve).
		var q: Vector3
		if k <= N_HAND_R:
			q = rig.fist_pos[k]
		elif k <= N_ELBOW_R:
			q = rig.elbow_pos[k - N_ELBOW_L]
		elif k <= N_KNEE_R:
			q = rig.knee_pos[k - N_KNEE_L]
		elif k <= N_FOOT_R:
			q = rig.ankle_pos[k - N_FOOT_L]
		else:
			q = rig.head_pos
		var d2 := 0.0 if fresh else q.distance_squared_to(rn[k])
		var jump := d2 > fast * fast
		if k == N_ELBOW_L or k == N_ELBOW_R:
			bd.praw_el[k - N_ELBOW_L] = rn[k]
		rn[k] = q
		if d2 > wild * wild:
			bd.jump_mask |= 1 << k
		if jump:
			bd.jumped = true
		var prev := bd.pd[k]
		var want := bd.inv * bd.d[k]
		if want == Vector3.ZERO and prev == Vector3.ZERO:
			bd.held &= ~(1 << k)
			continue
		var dw := want - prev
		var st := step * KNOCK_RATE if bd.knocked & (1 << k) else step
		if not jump and dw.length_squared() > st * st:
			bd.limited = true
		# Where the animation itself jumps (a fast strike), a jump of the correction is not seen:
		# the limit only smooths contacts on smoothly moving limbs.
		var got := want if jump else prev + dw.limit_length(st)
		if got.length_squared() < 1e-10:
			got = Vector3.ZERO
		else:
			live = true
		if got.length_squared() < HOLD_MIN * HOLD_MIN:
			bd.held &= ~(1 << k)
		bd.pd[k] = got
		bd.d[k] = basis * got
	var ws := bd.inv * bd.shift
	var gs := bd.pshift + (ws - bd.pshift).limit_length(step)
	if gs.length_squared() < 1e-10:
		gs = Vector3.ZERO
	else:
		live = true
	bd.pshift = gs
	bd.shift = basis * gs
	bd.live = live


## Limbs that the node pass could not get out of the partner's torso (arms caught between two
## chests, an elbow in the partner's shoulder, a straight arm): measured after the IK, the
## torsos give way over the next frames (an integrating shift, decaying when free).
func _update_stuck(x: Body, y: Body, dt: float) -> void:
	var k := clampf(dt, 0.0, 0.1)
	# Only in the clinch and on the ground: strikers never shove each other.
	if x.base_a[PELVIS].distance_squared_to(y.base_a[PELVIS]) > GRIP_TORSO_DIST * GRIP_TORSO_DIST * x.h * y.h:
		x.stuck *= 1.0 - STUCK_DECAY * k
		y.stuck *= 1.0 - STUCK_DECAY * k
		return
	var best := STUCK_MIN
	var bn := Vector3.ZERO
	for n in _act_n:
		var o := _act[n] * 3
		if _cand[o] != 2:
			continue
		var i := _cand[o + 1]
		var j := _cand[o + 2]
		var dp := x.r[i] + y.r[j] - _seg_seg(x.a[i], x.b[i], y.a[j], y.b[j])
		if dp <= best:
			continue
		var ti := (i >= NECK and i <= PELVIS) or ((i == UPPER_L or i == UPPER_R) and _s <= SHOULDER_PART)
		var tj := (j >= NECK and j <= PELVIS) or ((j == UPPER_L or j == UPPER_R) and _t <= SHOULDER_PART)
		if not (ti or tj):
			continue
		best = dp
		bn = _normal(x, i, y, j)
	if bn == Vector3.ZERO:
		var dec := 1.0 - STUCK_DECAY * k
		x.stuck *= dec
		y.stuck *= dec
		return
	var mv := (best - STUCK_MIN) * STUCK_GAIN * k * 0.5
	x.stuck = (x.stuck + x.inv * (bn * mv)).limit_length(MAX_SHIFT)
	y.stuck = (y.stuck - y.inv * (bn * mv)).limit_length(MAX_SHIFT)


# =============================================================================
# Capsule corrections -> pose goals -> IK
# =============================================================================

func _apply(bd: Body, poles := true) -> void:
	var v := bd.v
	var rig := v.rig
	var p := v.animator.pose
	var inv := bd.inv
	var carry_t := rig.carry_xf.basis.transposed()
	var pre_h0: Vector3 = p.v[FighterPose.HAND_L]
	var pre_h1: Vector3 = p.v[FighterPose.HAND_R]
	var pre_e0: Vector3 = p.v[FighterPose.ELBOW_L]
	var pre_e1: Vector3 = p.v[FighterPose.ELBOW_R]
	last_shift[0 if bd == _bodies[0] else 1] += bd.shift
	# Torso shift.
	if bd.shift != Vector3.ZERO:
		p.v[FighterPose.ADD_HIP_POS] += inv * bd.shift
	var sh_m := inv * bd.shift
	for s in 2:
		# Hand goal (the IK goal is in the chest-carried frame).
		# An arm whose raw elbow jumps this frame (an unstable authored bend, see the report)
		# is left alone: any change of its goals lands the elbow anywhere.
		var arm_ok := (bd.jump_mask & (1 << (N_ELBOW_L + s))) == 0
		var dh := bd.d[N_HAND_L + s] if arm_ok else Vector3.ZERO
		var target := rig.fist_pos[s] + sh_m
		if dh != Vector3.ZERO:
			var dm := inv * dh
			p.v[FighterPose.HAND_L + s] += carry_t * dm
			target += dm
		# Elbow pole: points from the shoulder-target line to the corrected elbow. Also set when
		# only the hand moves: the bend plane then stays where it is (an authored pole close to
		# the arm line would let a small hand move swing the elbow).
		var de := bd.d[N_ELBOW_L + s]
		if arm_ok and (dh != Vector3.ZERO or (poles and de != Vector3.ZERO)):
			var sh := rig.shoulder_pos[s] + sh_m
			var el := rig.elbow_pos[s] + sh_m + (inv * de if poles else Vector3.ZERO)
			var pole := _pole(sh, target, el, rig.elbow_pos[s] + sh_m)
			if pole != Vector3.ZERO:
				var old: Vector3 = p.v[FighterPose.ELBOW_L + s]
				p.v[FighterPose.ELBOW_L + s] = carry_t * pole * maxf(old.length(), 1e-3)
		# Foot goal (lifted feet only, see mob).
		var df := bd.d[N_FOOT_L + s]
		var ankle := rig.ankle_pos[s]
		if df != Vector3.ZERO:
			var dm := inv * df
			p.v[FighterPose.FOOT_L + s] += dm
			ankle += dm
		var dk := bd.d[N_KNEE_L + s]
		if poles and dk != Vector3.ZERO:
			var hp := rig.hip_joint_pos[s] + sh_m
			var kn := rig.knee_pos[s] + inv * dk
			var pole := _pole(hp, ankle, kn, rig.knee_pos[s] + sh_m)
			if pole != Vector3.ZERO:
				var old: Vector3 = p.v[FighterPose.KNEE_L + s]
				p.v[FighterPose.KNEE_L + s] = pole * maxf(old.length(), 1e-3)
	# Head: a turn about the neck that moves the head centre by the correction.
	var dhd := bd.d[N_HEAD]
	var push := Quaternion.IDENTITY
	if dhd != Vector3.ZERO:
		var hc := (bd.base_a[HEAD] + bd.base_b[HEAD]) * 0.5
		var arm := hc - bd.base_a[NECK]
		var lever := arm.length() * 0.45 + hc.distance_to(bd.base_b[NECK]) * 0.55
		var perp := dhd - arm.normalized() * arm.normalized().dot(dhd) if arm.length_squared() > 1e-8 else dhd
		var ax := arm.cross(perp)
		if ax.length_squared() > 1e-12 and lever > 1e-4:
			var ang := minf(perp.length() / lever, MAX_HEAD_TURN)
			push = Quaternion((inv * ax).normalized(), ang)
	bd.hpush = push * bd.hpush
	rig.head_push = bd.hpush
	rig.reapply(p)
	if poles:
		_guard_elbows(bd, p, pre_h0, pre_h1, pre_e0, pre_e1)
	rig.head_push = Quaternion.IDENTITY


## Pole direction (unit, model space) that puts the middle joint of a two-bone chain
## root -> end at `mid` (projected onto the bend circle), turned at most MAX_POLE_TURN away
## from the current middle joint `cur` (the bend never flips through the limb axis), or ZERO.
static func _pole(root: Vector3, end: Vector3, mid: Vector3, cur: Vector3) -> Vector3:
	var u := end - root
	if u.length_squared() < 1e-8:
		return Vector3.ZERO
	u = u.normalized()
	var w := mid - root
	w -= u * u.dot(w)
	var w0 := cur - root
	w0 -= u * u.dot(w0)
	var lw0 := w0.length()
	if lw0 < MIN_BEND:
		return Vector3.ZERO
	w0 /= lw0
	var lw := w.length()
	if lw < 1e-6:
		return w0
	w /= lw
	var ang := w0.angle_to(w)
	# The turn fades out where its direction is unstable: a correction that pushes the middle
	# joint toward the limb line (|w| well below the current bend) or through it to the other
	# side. There a few mm would decide the side; the bend plane stays instead.
	var k := smoothstep(0.3, 0.7, lw / lw0) * (1.0 - smoothstep(2.4, 3.0, ang))
	if k <= 0.0:
		return w0
	var ax := w0.cross(w)
	if ax.length_squared() < 1e-10:
		return w0
	return w0.rotated(ax.normalized(), minf(ang, MAX_POLE_TURN) * k)


## "part_a/part_b" for a pair of part indices (reports only).
static func pair_name(i: int, j: int) -> String:
	return "%s/%s" % [NAMES[i], NAMES[j]]


## World transform of a Node3D from its parents' local transforms (also valid outside the
## scene tree, e.g. in headless tests; two or three levels in the game).
static func world_xf(n: Node3D) -> Transform3D:
	var t := n.transform
	var p := n.get_parent() as Node3D
	while p != null:
		t = p.transform * t
		p = p.get_parent() as Node3D
	return t


func _init() -> void:
	_cand.resize(3 * (SELF_PAIRS.size() + N * N))
	_sub_x.resize(N)
	_sub_y.resize(N)
	_act.resize(SELF_PAIRS.size() + N * N)


## Starts the torso shift from the stuck shift of the last frames (grips follow the partner).
func _apply_stuck(x: Body, y: Body) -> void:
	if x.stuck == Vector3.ZERO and y.stuck == Vector3.ZERO:
		return
	var dx := x.xf.basis * x.stuck
	var dy := y.xf.basis * y.stuck
	x.shift += dx
	y.shift += dy
	for s in 2:
		if x.grip[s]:
			x.d[N_HAND_L + s] += dy - dx
		if y.grip[s]:
			y.d[N_HAND_L + s] += dx - dy
	x.touched = true
	y.touched = true
	for k in N:
		_cap(x, k)
		_cap(y, k)


## Inter-fighter pairs kept in the clinch / on the ground (see CLOSE_DIST): head against the
## partner's head, neck, torso and upper arms.
static func _close_pair(i: int, j: int) -> bool:
	if i == HEAD:
		return j <= PELVIS or j == UPPER_L or j == UPPER_R
	if j == HEAD:
		return i <= PELVIS or i == UPPER_L or i == UPPER_R
	return false


## Transition limb pass: every pair but torso against torso (the torsos stay as authored).
static func _limb_pair(i: int, j: int) -> bool:
	return not (i >= NECK and i <= PELVIS and j >= NECK and j <= PELVIS)


static func _acting(v: FighterVisual) -> bool:
	return v != null and v.animator._g_on and v.animator._g_action != &""


## Elbow guard (see ELBOW_JUMP): checks both elbows after the IK. An arm whose corrected
## elbow jumped tries, one IK solve each: GUARD_T of the way from last frame's corrected goals
## (hand delta and elbow pole) to this frame's, last frame's goals, and the uncorrected arm;
## it keeps the candidate with the smallest jump (only on those frames). Afterwards records
## this frame's arm corrections for the next frame.
func _guard_elbows(bd: Body, p: FighterPose, h0: Vector3, h1: Vector3, e0: Vector3, e1: Vector3) -> void:
	var rig := bd.v.rig
	var lim := ELBOW_JUMP / bd.h
	if bd.pel_ok:
		var bad := 0
		var best_x: Array[float] = [0.0, 0.0]
		var best_h: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
		var best_e: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
		var full_h: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
		for s in 2:
			var x := _elbow_excess(bd, s)
			if x > lim:
				bad |= 1 << s
				best_x[s] = x
				best_h[s] = p.v[FighterPose.HAND_L + s]
				best_e[s] = p.v[FighterPose.ELBOW_L + s]
				full_h[s] = best_h[s]
		if bad != 0:
			var last := -1
			for c in 3:
				for s in 2:
					if (bad & (1 << s)) == 0:
						continue
					var h := h0 if s == 0 else h1
					var e := e0 if s == 0 else e1
					var prev := bd.ph[s]
					if c == 0:
						p.v[FighterPose.HAND_L + s] = h + prev + (full_h[s] - h - prev) * GUARD_T
						p.v[FighterPose.ELBOW_L + s] = bd.pe[s] if bd.pe_mod[s] else e
					elif c == 1:
						# Last frame's goals, decaying toward the uncorrected arm (a held correction must
						# end smoothly too).
						p.v[FighterPose.HAND_L + s] = h + prev * (1.0 - GUARD_DECAY)
						if bd.pe_mod[s]:
							p.v[FighterPose.ELBOW_L + s] = _turn_toward(bd.pe[s], e, GUARD_POLE_TURN)
					else:
						p.v[FighterPose.HAND_L + s] = h
						p.v[FighterPose.ELBOW_L + s] = e
				guards += 1
				rig.reapply(p)
				last = c
				var all_ok := true
				for s in 2:
					if (bad & (1 << s)) == 0:
						continue
					var x := _elbow_excess(bd, s)
					if x < best_x[s]:
						best_x[s] = x
						best_h[s] = p.v[FighterPose.HAND_L + s]
						best_e[s] = p.v[FighterPose.ELBOW_L + s]
					if best_x[s] > lim:
						all_ok = false
				if all_ok:
					break
			# Put every arm on its best candidate (one more solve if the last one was not it).
			var again := false
			for s in 2:
				if (bad & (1 << s)) == 0:
					continue
				if p.v[FighterPose.HAND_L + s] != best_h[s] or p.v[FighterPose.ELBOW_L + s] != best_e[s]:
					p.v[FighterPose.HAND_L + s] = best_h[s]
					p.v[FighterPose.ELBOW_L + s] = best_e[s]
					again = true
			if again:
				guards += 1
				rig.reapply(p)
	for s in 2:
		var e := e0 if s == 0 else e1
		bd.ph[s] = p.v[FighterPose.HAND_L + s] - (h0 if s == 0 else h1)
		bd.pe[s] = p.v[FighterPose.ELBOW_L + s]
		if bd.ph[s].length_squared() < 1e-8:
			bd.ph[s] = Vector3.ZERO
		bd.pe_mod[s] = bd.pe[s].angle_to(e) > 0.01


## How much farther the corrected elbow of arm s moved since last frame than the raw elbow.
func _elbow_excess(bd: Body, s: int) -> float:
	var raw_step := bd.raw_n[N_ELBOW_L + s].distance_to(bd.praw_el[s])
	return bd.v.rig.elbow_pos[s].distance_to(bd.pel[s]) - raw_step


## `a` turned toward `b` by at most `ang` (rad), keeping a's length.
static func _turn_toward(a: Vector3, b: Vector3, ang: float) -> Vector3:
	var t := a.angle_to(b)
	if t <= ang:
		return b.normalized() * a.length()
	var ax := a.cross(b)
	if ax.length_squared() < 1e-10:
		return a
	return a.rotated(ax.normalized(), ang)
