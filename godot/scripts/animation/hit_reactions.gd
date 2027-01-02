class_name HitReactions
extends RefCounted
## Hand-authored hit reactions (additive FighterPose delta), driven only by CombatAnimState.
## Replaces FighterAnimator's three generic variants per zone with strike-specific reactions,
## the body-hurt posture and the body-shot stun. Passive motion: no anticipation, the onset
## starts on the frame of the hit, then follow-through (head first, torso, hips, guard last) and
## a settle back to zero. Feet stay on their goals (the knockback's own steps come from
## locomotion); only a swept leg lifts its foot and puts it back where it was.
##
## Physiology the curves follow (timings measured from the hit):
## - Head, straight shots: the head snaps back along the punch line (peak ~45 ms), the torso
##   follows ~20 ms later, the weight goes onto the rear foot; the chin then tucks and the guard
##   comes back up as a reflex once hitstun ends. Cross: deeper, the hips go back.
## - Hooks: the head rotates away from the punching hand (lead hook: from the defender's right,
##   head turns to his left), the neck tilts, the shoulders follow, the hips shift away and the
##   shoulder on the impact side shrugs up. Uppercut: the chin is driven up, the torso extends
##   back and the weight rocks onto the heels.
## - Counters and heavy shots scale every channel up (x1.35) and dip the knees.
## - Body punches: an immediate fold around the impact (towards the hit side), forced exhale
##   (shoulders round forwards, chin drops) and the elbow on that side drops to cover.
## - Body kicks and liver shots: a short absorb, then the pain arrives late (~0.12 s, liver
##   ~0.18 s, as the nerve response is delayed): the knees dip, the hand clutches the side, the
##   torso folds over the hit and half-turns the hurt side away.
## - Body hurt (DamageSystem): doubled over, a hand on the hurt side (liver: right), the other
##   arm half up, laboured breathing, slow recovery.
## - Stun (DamageSystem body-shot stun): heavy, sunk posture, the guard drifts down, the knees
##   wobble and the head lags behind the torso's sway.
## - Leg kicks: the kicked knee is driven in (outside kick) or out (inside kick), the weight
##   comes off that leg, its hip drops; a hard kick sweeps the foot (lifted, set back down in
##   place). Grows with the leg damage (anim.limp).
## - Blocked: the arms absorb the shot and are driven back into the head / ribs, the shoulders
##   are pushed back, the knees give a little.
## No allocations in evaluate().

## Carry-over of a still running reaction when the next hit lands (s).
const CARRY := 0.16
## Hit memory of the simulation (FighterCombatState.HIT_MEMORY): reactions end before it.
const MAX_AGE := 1.0
## Counters and heavy hits: every channel x this.
const COUNTER_MUL := 1.35
## Readability at broadcast distance (QA of AI fights): head reactions x HEAD_GAIN with a hold
## of HEAD_HOLD s at the peak; body punches fold deeper and stay folded for BODY_HOLD s; leg
## kicks buckle the knee and leave a short limp (weight off the leg, on its toes).
const HEAD_GAIN := 1.4
const HEAD_HOLD := 0.07
const BODY_FOLD := 0.44
const BODY_HOLD := 0.12
## Share of the doubled-over posture of a body-hurt man that is left in the clinch.
const BENT_IN_CLINCH := 0.3
const LEG_GAIN := 1.35

## Output delta pose (valid until the next evaluate()).
var delta := FighterPose.new()

var _carry := FighterPose.new()
var _carry_t := 1.0
var _prev := FighterPose.new()
var _sus := FighterPose.new()
var _last_age := INF
var _count := 0
var _time := 0.0

# Snapshot of the current hit.
var _zone: StringName = &""
var _strike: StringName = &""
var _kind: StringName = &""
var _side := 0.0
var _str := 0.0
var _counter := false
var _blocked := false
var _liver := false
var _leg := -1
var _hs0 := 0.2
var _var := 0
var _limp := 0.0

# Body hurt and stun weights (critically damped follows: x value, y velocity), hurt side.
var _bh := Vector2.ZERO
var _bh_age := 0.0
var _bh_side := -1.0
var _bh_liver := false
var _bh_room := 1.0
var _st := Vector2.ZERO

# From the stance (set in setup): guard tightening delta per hand, hand-to-side clutch deltas
# [hand][side: 0 = own left ribs, 1 = own right ribs / liver].
var _guard_d: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _clutch_d: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]


func setup(lib: PoseLibrary) -> void:
	var st := lib.stance
	var hip: Vector3 = st.v[FighterPose.HIP_POS]
	for s in 2:
		_guard_d[s] = (lib.block.v[FighterPose.HAND_L + s] - st.v[FighterPose.HAND_L + s]) * 0.55
	# Lower ribs in the bladed stance (torso turned ~0.6 rad to the right): the left ribs are
	# forward, the liver (right) is back. Fist centre just outside the skin.
	_clutch_d[0] = hip + Vector3(0.08, 0.27, 0.24) - st.v[FighterPose.HAND_L]
	_clutch_d[1] = hip + Vector3(-0.19, 0.25, 0.12) - st.v[FighterPose.HAND_R]
	reset()


func reset() -> void:
	delta.set_zero()
	_prev.set_zero()
	_carry.set_zero()
	_carry_t = 1.0
	_last_age = INF
	_count = 0
	_zone = &""
	_bh = Vector2.ZERO
	_bh_age = 0.0
	_st = Vector2.ZERO


static func _smooth(x: float) -> float:
	if x <= 0.0:
		return 0.0
	if x >= 1.0:
		return 1.0
	return x * x * (3.0 - 2.0 * x)


## Rise over `a` s, hold `h` s, release over `r` s (smoothstep edges); 0 before t = 0.
static func _env(t: float, a: float, h: float, r: float) -> float:
	if t <= 0.0:
		return 0.0
	if t < a:
		return _smooth(t / a)
	return 1.0 - _smooth((t - a - h) / r)


## Like _env, but at full speed from the first frame (ease-out rise): the head is struck, it
## does not start moving by itself.
static func _env_hit(t: float, a: float, h: float, r: float) -> float:
	if t <= 0.0:
		return 0.0
	if t < a:
		return sin(t / a * PI * 0.5)
	return 1.0 - _smooth((t - a - h) / r)


## Critically damped follow (same closed form as FighterAnimator._follow), rate w (1/s).
static func _follow(s: Vector2, target: float, dt: float, w: float) -> Vector2:
	var a := s.x - target
	var b := s.y + w * a
	var e := exp(-w * dt)
	return Vector2(target + (a + b * dt) * e, (s.y - w * b * dt) * e)


## Additive reaction for this frame. `guard_w` (1 idle .. 0.3 striking) scales the hand
## channels of the sustained layers (body hurt, stun) so a strike thrown out of them is not
## pulled down.
func evaluate(dt: float, cs: CombatAnimState, guard_w: float = 1.0) -> FighterPose:
	_time += dt
	if _time > 10000.0:
		_time -= 10000.0
	var d := delta
	d.set_zero()
	var down := cs == null or cs.down_state != &""
	if cs != null and cs.hit_zone != &"" and cs.hit_age >= 0.0 and not down:
		if cs.hit_age + 1e-4 < _last_age:
			_new_hit(cs)
		_last_age = cs.hit_age
		_reaction(cs.hit_age, d)
		# Hit memory ends at MAX_AGE: whatever still runs fades out before it (no pop).
		if cs.hit_age > 0.8:
			var f := 1.0 - _smooth((cs.hit_age - 0.8) / 0.17)
			for i in FighterPose.COUNT:
				d.v[i] *= f
	else:
		_last_age = INF
	if _carry_t < CARRY:
		d.add_scaled(_carry, 1.0 - _smooth(_carry_t / CARRY))
		_carry_t += dt
	_prev.assign(d)
	# Sustained states take over from the hit's own reaction (a crossfade, not a sum: the
	# liver shot's delayed fold becomes the doubled-over posture).
	_sus.set_zero()
	var w := _sustained(dt, cs, down, guard_w, _sus)
	if w > 0.0:
		for i in FighterPose.COUNT:
			d.v[i] *= 1.0 - w
	d.add_scaled(_sus, 1.0)
	return d


func _new_hit(cs: CombatAnimState) -> void:
	_carry.assign(_prev)
	_carry_t = 0.0
	_zone = cs.hit_zone
	# Grapple strikes leave the strike detail of the last standing hit: generic reactions.
	var standing := cs.grapple == &""
	_strike = cs.hit_strike if standing else &""
	_kind = StrikeData.STRIKES[_strike].kind if StrikeData.STRIKES.has(_strike) else &""
	_side = clampf(cs.hit_side, -1.0, 1.0)
	_str = clampf(cs.hit_strength, 0.0, 1.0)
	_counter = cs.hit_counter and standing
	_blocked = cs.hit_blocked
	_liver = cs.hit_liver
	_leg = cs.hit_leg if standing else -1
	_hs0 = clampf(cs.hitstun, 0.12, 0.5) if cs.hitstun > 0.0 else 0.25
	_limp = clampf(cs.limp, 0.0, 1.0)
	# Variant from simulation values only (hit_seq: clean hits taken), so the hurt volumes
	# can be baked per variant.
	_var = posmod(cs.hit_seq + int(_str * 7.0) + (1 if _side < 0.0 else 0), 3)
	_count += 1


## Direction of the blow in the defender's frame: -1 from his right, +1 from his left. Hooks
## and kicks take it from the hitting limb (orthodox: lead hand = defender's right side).
func _blow_side() -> float:
	match _strike:
		&"lead_hook":
			return -1.0
		&"rear_hook", &"elbow", &"head_kick", &"body_kick", &"leg_kick":
			return 1.0 if absf(_side) < 0.35 else signf(_side)
		&"front_kick", &"spin_kick":
			# Down the middle with the right leg: always folds the same way (the tiny lateral
			# offset must not decide the side).
			return 1.0
	return _side


## Base amplitude: grows with the strength, x COUNTER_MUL on counters.
func _amp(lo: float, gain: float) -> float:
	var k := lo + gain * _str
	if _counter:
		k *= COUNTER_MUL
	return k


func _reaction(t: float, d: FighterPose) -> void:
	if t >= MAX_AGE:
		return
	if _blocked:
		_blocked_reaction(t, d)
		return
	match _zone:
		&"head":
			_head(t, d)
		&"body":
			if _kind == &"kick" or _liver:
				_body_delayed(t, d)
			else:
				_body_punch(t, d)
		&"legs":
			_legs(t, d)


# -----------------------------------------------------------------------------
# Head
# -----------------------------------------------------------------------------

func _head(t: float, d: FighterPose) -> void:
	var sgn := _blow_side()
	var k := _amp(0.7, 0.7)
	# Per strike: snap back, head turn, neck tilt, torso back, torso turn, hips back,
	# hips sideways, chin lift (uppercut), duration.
	var snap := 0.36
	var turn := 0.12
	var tilt := 0.06
	var t_back := 0.08
	var t_turn := 0.04
	var h_back := 0.015
	var h_side := 0.0
	var lift := 0.0
	var dur := 0.3
	var shrug := 0.0
	match _strike:
		&"cross":
			snap = 0.52; turn = 0.2; tilt = 0.12; t_back = 0.2; t_turn = 0.12; h_back = 0.06; dur = 0.42
		&"superman":
			snap = 0.58; turn = 0.2; tilt = 0.12; t_back = 0.24; t_turn = 0.06; h_back = 0.08; dur = 0.32
		&"lead_hook", &"rear_hook", &"elbow":
			snap = 0.1; turn = 0.58; tilt = 0.34; t_back = 0.05; t_turn = 0.28; h_back = 0.02
			h_side = 0.06; dur = 0.48; shrug = 0.1
			if _strike == &"rear_hook":
				k *= 1.1
		&"uppercut":
			snap = 0.12; turn = 0.08; tilt = 0.05; t_back = 0.2; h_back = 0.05; lift = 0.5; dur = 0.52
		&"head_kick":
			snap = 0.16; turn = 0.55; tilt = 0.42; t_back = 0.12; t_turn = 0.26; h_back = 0.05
			h_side = 0.09; dur = 0.45; shrug = 0.12
		&"":
			# Unknown strike (grapple / older state): straight shots snap, side shots turn.
			var straight := 1.0 - absf(_side)
			snap = 0.15 + 0.25 * straight; turn = 0.55 * (1.0 - straight); tilt = 0.3 * (1.0 - straight)
			t_back = 0.08; t_turn = 0.15 * (1.0 - straight); dur = 0.42
	# Variation (0..2): more neck / more shoulders / more knees.
	var vn := 1.0 if _var == 0 else (0.85 if _var == 1 else 1.1)
	var vt := 1.0 if _var == 0 else (1.3 if _var == 1 else 0.9)
	var heavy := clampf((k - 1.05) / 0.5, 0.0, 1.0)
	# Timing does not depend on the strength (only the amplitude does): the hitbox bank
	# scales one baked track per strike linearly with the strength, and a strength-dependent
	# hold or release put the volumes out of step late in the reaction (jab 0.5..1 s after a
	# head hit: head p95 16.7 cm). Attack and hold are the heavy hit's (no pop at any
	# strength); the release is not stretched: what is left of a reaction 0.5..1 s later runs
	# under the next strike, where the bank cannot follow it (rocked jab head p95 27 cm with
	# a x1.3 release).
	# Broadcast readability: a bigger snap with a short hold at the peak (the head stays
	# knocked back for a beat before it comes back). A flat gain: the bank scales linearly.
	k *= HEAD_GAIN
	var hold := HEAD_HOLD + 0.03
	var a_h := 0.07
	var e_head := _env_hit(t, a_h, hold + 0.015, dur)
	var e_torso := _env_hit(t, 0.1, hold + 0.02, dur * 1.1)
	var e_hips := _env(t - 0.01, 0.13, hold + 0.02, dur * 1.25)
	# Guard reflex: hands back up and tighter as hitstun runs out, then relax.
	var e_guard := _env(t - _hs0 * 0.6, 0.1, 0.12, 0.3)
	# Chin tucks after the snap ("eyes back on the opponent").
	var e_tuck := _env(t - dur * 0.55, 0.12, 0.08, 0.3)

	var kh := k * vn
	var kt := k * vt
	d.v[FighterPose.NECK_ROT] += Vector3(-(snap + lift) * kh * e_head + 0.1 * k * e_tuck,
			-sgn * turn * kh * e_head, sgn * tilt * kh * e_head)
	d.v[FighterPose.ADD_SPINE_ROT] += Vector3(-t_back * kt * e_torso, -sgn * t_turn * kt * e_torso,
			sgn * 0.05 * kt * e_torso)
	var dip := 0.02 * heavy + (0.015 if _var == 2 else 0.0)
	d.v[FighterPose.ADD_HIP_POS] += Vector3(-sgn * h_side * k * e_hips,
			(0.012 * lift * k - dip * k) * e_hips, -h_back * k * e_hips)
	d.v[FighterPose.ADD_HIP_ROT] += Vector3(-0.04 * lift * k * e_hips, -sgn * 0.06 * t_turn / 0.26 * k * e_hips, 0.0)
	if shrug > 0.0:
		d.v[FighterPose.CLAV_R if sgn < 0.0 else FighterPose.CLAV_L] += Vector3(0.0, shrug * k * e_torso, 0.0)
	# Arms are loose for a moment (the guard lags the snapped head), then the reflex.
	var lag := Vector3(0.0, -0.03, -0.02) * k * e_torso
	if lift > 0.0:
		lag = Vector3(0.0, 0.03, -0.03) * k * e_torso  # uppercut opens the guard upwards
	for s in 2:
		d.v[FighterPose.HAND_L + s] += lag + _guard_d[s] * e_guard
	if heavy > 0.0:
		# Knees give: the weight drops onto the heels.
		d.v[FighterPose.KNEE_L] += Vector3(-0.15, 0.0, 0.0) * heavy * e_hips
		d.v[FighterPose.KNEE_R] += Vector3(0.15, 0.0, 0.0) * heavy * e_hips


# -----------------------------------------------------------------------------
# Body
# -----------------------------------------------------------------------------

## Body punch: immediate fold over the impact, exhale, the elbow on that side covers.
func _body_punch(t: float, d: FighterPose) -> void:
	var sgn := _blow_side()
	if absf(sgn) < 0.2:
		sgn = 0.2 if sgn >= 0.0 else -0.2
	var k := _amp(0.75, 0.7)
	var dur := 0.5
	# Strength-independent timing (see _head), the heavy fold's attack (no pop).
	var hold := BODY_HOLD + 0.04
	var e_torso := _env(t, 0.18, hold, dur)
	var e_hips := _env(t - 0.02, 0.18, hold + 0.01, dur * 1.15)
	# Arm attack 0.15 s: at 0.1 s the forearm dropped 0.076 m/frame (with the torso fold).
	var e_arm := _env(t - 0.03, 0.15, 0.1, dur)
	var e_guard := _env(t - _hs0 * 0.7, 0.1, 0.1, 0.3)
	var fold := BODY_FOLD * (1.15 if _var == 2 else 1.0)
	d.v[FighterPose.ADD_SPINE_ROT] += Vector3(fold * k * e_torso, sgn * 0.12 * k * e_torso, -sgn * 0.17 * k * e_torso)
	d.v[FighterPose.ADD_HIP_ROT] += Vector3(0.07 * k * e_hips, sgn * 0.04 * k * e_hips, 0.0)
	d.v[FighterPose.ADD_HIP_POS] += Vector3(sgn * 0.012 * k, -0.055 * k, -0.06 * k) * e_hips
	# Knees give under the fold (doubled over, not just bent at the waist).
	d.v[FighterPose.KNEE_L] += Vector3(-0.12 * k, 0.0, 0.0) * e_hips
	d.v[FighterPose.KNEE_R] += Vector3(0.12 * k, 0.0, 0.0) * e_hips
	d.v[FighterPose.NECK_ROT] += Vector3(0.14 * k * e_torso, 0.0, 0.0)
	d.v[FighterPose.MISC] += Vector3(-0.2 * e_torso, 0.0, 0.0)
	# Forced exhale: shoulders round forwards and drop.
	for c: int in [FighterPose.CLAV_L, FighterPose.CLAV_R]:
		d.v[c] += Vector3(0.07 * k, -0.04 * k, 0.0) * e_torso
	# Elbow on the hit side drops onto the ribs; the other hand comes back up.
	var hs := 1 if sgn < 0.0 else 0
	var mid := 1.0 if hs == 1 else -1.0  # towards the body's midline (+x for the right hand)
	d.v[FighterPose.HAND_L + hs] += Vector3(mid * 0.02, -0.11, -0.05) * k * e_arm
	d.v[FighterPose.ELBOW_L + hs] += Vector3(mid * 0.25, -0.2, 0.0) * k * e_arm
	d.v[FighterPose.HAND_L + (1 - hs)] += _guard_d[1 - hs] * e_guard


## Body kick / liver shot: absorb, then the pain arrives late and visibly.
func _body_delayed(t: float, d: FighterPose) -> void:
	var sgn := _blow_side()
	if _liver:
		sgn = -1.0
	if absf(sgn) < 0.2:
		sgn = 1.0 if sgn >= 0.0 else -1.0
	sgn = signf(sgn)
	var k := _amp(0.75, 0.7)
	if _liver:
		k = maxf(k, 1.15)
	# Kicks down the middle fold him forward, not sideways.
	var lat := 0.0 if _strike == &"front_kick" or _strike == &"spin_kick" else 1.0
	# 1. Impact: pushed away from the kick, short crunch around it.
	var e1 := _env(t, 0.06, 0.03, 0.22)
	d.v[FighterPose.ADD_HIP_POS] += Vector3(-sgn * 0.04 * k * lat, -0.01 * k, -0.015 * k) * e1
	d.v[FighterPose.ADD_SPINE_ROT] += Vector3(0.1 * k, 0.0, -sgn * 0.1 * k * lat) * e1
	if _strike == &"front_kick" or _strike == &"spin_kick":
		# Straight kick: the hips are shoved back under the folding torso.
		d.v[FighterPose.ADD_HIP_POS] += Vector3(0.0, -0.01, -0.07) * k * e1
		d.v[FighterPose.ADD_SPINE_ROT] += Vector3(0.12 * k, 0.0, 0.0) * e1
	var hs := 1 if sgn < 0.0 else 0
	d.v[FighterPose.HAND_L + hs] += Vector3(0.0, -0.05, -0.02) * k * e1
	# 2. Delayed pain.
	var tp := 0.18 if _liver else 0.12
	var hold := 0.14 + 0.1 * _str
	var e2 := _env(t - tp, 0.2 if _liver else 0.17, hold, 0.38)
	var e_arm := _env(t - tp - 0.03, 0.24 if _liver else 0.17, hold, 0.38)
	var e_knee := _env(t - tp + 0.02, 0.14, hold, 0.4)
	var fold := 0.39 * (1.12 if _var == 2 else 1.0)
	d.v[FighterPose.ADD_SPINE_ROT] += Vector3(fold * k, sgn * 0.22 * k * lat, -sgn * 0.2 * k * lat) * e2
	d.v[FighterPose.ADD_HIP_ROT] += Vector3(0.1 * k, sgn * 0.1 * k * lat, -sgn * 0.03 * k * lat) * e2
	d.v[FighterPose.ADD_HIP_POS] += Vector3(sgn * 0.01 * k, -0.075 * k, -0.05 * k) * e_knee
	d.v[FighterPose.KNEE_L] += Vector3(-0.16 * k, 0.0, 0.0) * e_knee
	d.v[FighterPose.KNEE_R] += Vector3(0.16 * k, 0.0, 0.0) * e_knee
	d.v[FighterPose.NECK_ROT] += Vector3(0.2 * k, -sgn * 0.08 * k, 0.0) * e2
	d.v[FighterPose.MISC] += Vector3(-0.32 * e2, 0.0, 0.0)
	for c: int in [FighterPose.CLAV_L, FighterPose.CLAV_R]:
		d.v[c] += Vector3(0.08 * k, -0.05 * k, 0.0) * e2
	# The hand on the hurt side clutches the ribs / liver, elbow tucked; the other arm
	# half-guards (lower, a little forward).
	var side_i := 1 if sgn < 0.0 else 0
	d.v[FighterPose.HAND_L + hs] += _clutch_d[side_i] * minf(1.0, 0.75 * k) * e_arm
	var mid := 1.0 if hs == 1 else -1.0
	d.v[FighterPose.ELBOW_L + hs] += Vector3(-mid * 0.15, -0.3, -0.25) * e_arm
	d.v[FighterPose.HAND_L + (1 - hs)] += Vector3(0.0, -0.08, 0.03) * k * e2


# -----------------------------------------------------------------------------
# Legs
# -----------------------------------------------------------------------------

func _legs(t: float, d: FighterPose) -> void:
	var leg := _leg
	if leg < 0:
		leg = 0 if _side >= -0.1 else 1
	# Lead (left) leg: its outside is the fighter's left (+x); rear (right) leg: -x.
	var out_dir := 1.0 if leg == 0 else -1.0
	var outside := (_side >= 0.0) == (leg == 0)
	var k := _amp(0.7, 0.8) * (1.0 + 0.5 * _limp)
	var dur := 0.5 + 0.15 * k
	# Buckle: held at the bottom for a beat (readable at broadcast distance).
	var e := _env(t, 0.1, 0.1, dur)
	var e_hips := _env(t - 0.02, 0.09, 0.11, dur * 1.15)
	var kb := k * LEG_GAIN
	# Limp: after the buckle the weight stays off the leg, which is on its toes, then
	# comes back (ends before the hit memory fades at 0.8 s).
	var e_limp := _env(t - 0.14, 0.12, 0.22, 0.3)
	d.v[FighterPose.ADD_HIP_POS] += Vector3(-out_dir * 0.03, -0.025, -0.02) * minf(k, 1.3) * e_limp
	d.v[FighterPose.FOOT_L_ROT + leg] += Vector3(0.14 * minf(k, 1.3) * e_limp, 0.0, 0.0)
	d.v[FighterPose.ADD_SPINE_ROT] += Vector3(0.0, 0.0, out_dir * 0.05 * minf(k, 1.3) * e_limp)
	# Knee driven in (outside kick) or out (inside kick), and down.
	var push := -out_dir if outside else out_dir
	d.v[FighterPose.KNEE_L + leg] += Vector3(push * 0.42, -0.25, 0.0) * k * e
	# Heel lift kept small: it drives the shin forward, into the kicking leg still on it.
	d.v[FighterPose.FOOT_L_ROT + leg] += Vector3(0.18 * k * e, 0.0, 0.0)
	# Weight off that leg: hips over the other one, the kicked side drops; the hips go back
	# with the dip so the bending knee does not come forward into the kick.
	d.v[FighterPose.ADD_HIP_POS] += Vector3(-out_dir * 0.035 * k, -0.06 * kb, -0.04 * kb) * e_hips
	d.v[FighterPose.ADD_HIP_ROT] += Vector3(0.04 * k, 0.0, -out_dir * 0.11 * kb) * e_hips
	d.v[FighterPose.ADD_SPINE_ROT] += Vector3(0.07 * k, 0.0, out_dir * 0.09 * k) * e_hips
	d.v[FighterPose.NECK_ROT] += Vector3(0.08 * k * e_hips, 0.0, 0.0)
	# Hard kick: the foot is swept (lifted and pushed the way of the kick, then set back
	# down where it was: it only moves while it is off the mat).
	var sweep := clampf((k - 0.85) / 0.4, 0.0, 1.0)
	if sweep > 0.0:
		var es := _env(t - 0.01, 0.07, 0.05, 0.22)
		d.v[FighterPose.FOOT_L + leg] += Vector3(push * 0.085, 0.06, -0.03) * sweep * es
		# Arms come out for balance.
		d.v[FighterPose.HAND_L] += Vector3(0.04, -0.03, 0.0) * sweep * e_hips
		d.v[FighterPose.HAND_R] += Vector3(-0.04, -0.03, 0.0) * sweep * e_hips


# -----------------------------------------------------------------------------
# Blocked
# -----------------------------------------------------------------------------

func _blocked_reaction(t: float, d: FighterPose) -> void:
	var sgn := _blow_side()
	var j := 0.6 + 1.1 * _str
	var kick := _kind == &"kick"
	if kick:
		j *= 1.25
	# Attack 0.1 s: at 0.035 s the gloves jumped 0.087 m/frame (test_block_absorbs_the_impact).
	var e := _env(t, 0.1, 0.03, 0.24 + 0.1 * _str)
	var e_b := _env(t - 0.02, 0.06, 0.04, 0.3)
	var side_hit := absf(sgn) > 0.35 and _strike != &"jab" and _strike != &"cross"
	if _zone == &"legs":
		# Checked / absorbed leg kick: the lead knee takes it, small sink.
		d.v[FighterPose.KNEE_L] += Vector3(-0.15, 0.0, 0.0) * j * e
		d.v[FighterPose.ADD_HIP_POS] += Vector3(-0.015, -0.02, -0.01) * j * e_b
		return
	if side_hit:
		# The arm on the impact side is driven in against the head / ribs.
		var hs := 1 if sgn < 0.0 else 0
		var mid := 1.0 if hs == 1 else -1.0
		var low := _zone == &"body"
		d.v[FighterPose.HAND_L + hs] += Vector3(mid * 0.05, -0.02 if low else 0.01, -0.05) * j * e
		d.v[FighterPose.HAND_L + (1 - hs)] += Vector3(0.0, 0.01, -0.02) * j * e
		d.v[FighterPose.ADD_SPINE_ROT] += Vector3(-0.03 * j, -sgn * 0.1 * j, sgn * 0.05 * j) * e_b
		d.v[FighterPose.ADD_HIP_POS] += Vector3(-sgn * 0.02 * j, -0.02 * j, -0.01 * j) * e_b
		d.v[FighterPose.NECK_ROT] += Vector3(-0.04 * j, -sgn * 0.12 * j, sgn * 0.05 * j) * e
	else:
		# Straight shot into the gloves: both forearms driven back into the face.
		for s in 2:
			d.v[FighterPose.HAND_L + s] += Vector3(0.0, 0.012, -0.065) * j * e
		d.v[FighterPose.ADD_SPINE_ROT] += Vector3(-0.07 * j, 0.0, 0.0) * e_b
		d.v[FighterPose.ADD_HIP_POS] += Vector3(0.0, -0.018 * j, -0.03 * j) * e_b
		d.v[FighterPose.NECK_ROT] += Vector3(-0.13 * j, -_side * 0.06 * j, 0.0) * e
	for c: int in [FighterPose.CLAV_L, FighterPose.CLAV_R]:
		d.v[c] += Vector3(-0.05 * j, 0.0, 0.0) * e


# -----------------------------------------------------------------------------
# Sustained states: body hurt and stun
# -----------------------------------------------------------------------------

## Writes the body-hurt / stun layers into `d`; returns how much of the hit reaction they
## replace (0..1).
func _sustained(dt: float, cs: CombatAnimState, down: bool, guard_w: float, d: FighterPose) -> float:
	var bh_on := cs != null and not down and cs.body_hurt > 0.0
	if bh_on:
		if _bh_age == 0.0:
			_bh_liver = cs.hit_liver
			_bh_side = -1.0 if (cs.hit_liver or cs.hit_side < 0.0 or cs.hit_zone != &"body") else 1.0
		_bh_age += dt
	else:
		_bh_age = 0.0
	# Liver: the collapse waits for the delayed pain; a slow, heavy recovery.
	var delay := 0.16 if _bh_liver else 0.06
	var bt := clampf(cs.body_hurt, 0.0, 1.0) if (bh_on and _bh_age >= delay) else 0.0
	_bh = _follow(_bh, bt, dt, 5.5 if bt > _bh.x else (4.5 if not down else 6.0))
	var st_on := cs != null and not down and cs.stun > 0.0 and cs.stun_time >= 0.08
	_st = _follow(_st, clampf(cs.stun, 0.0, 1.0) if st_on else 0.0, dt, 10.0 if st_on else 5.0)
	var b := clampf(_bh.x, 0.0, 1.0)
	var hurt := b
	var s := clampf(_st.x, 0.0, 1.0) * (1.0 - b)
	var t := _time
	# In the clinch he bends over already and the other one is in the way: only a part of it on top (nothing
	# at his legs, where he is down on one knee).
	var room := 1.0
	if cs != null and cs.grapple == &"clinch":
		room = 0.0 if cs.grapple_action == &"legs" else BENT_IN_CLINCH
	_bh_room = room if b <= 0.001 else move_toward(_bh_room, room, 3.0 * dt)
	b *= _bh_room
	if b > 0.001:
		var sg := _bh_side
		var hs := 1 if sg < 0.0 else 0
		var breath := sin(t * 4.4)
		d.v[FighterPose.ADD_SPINE_ROT] += Vector3(0.66 + 0.05 * breath, sg * 0.18, -sg * 0.25) * b
		d.v[FighterPose.ADD_HIP_ROT] += Vector3(0.17, sg * 0.06, -sg * 0.04) * b
		d.v[FighterPose.ADD_HIP_POS] += Vector3(sg * 0.015, -0.1 - 0.01 * breath, -0.08) * b
		d.v[FighterPose.KNEE_L] += Vector3(-0.14, 0.0, 0.0) * b
		d.v[FighterPose.KNEE_R] += Vector3(0.14, 0.0, 0.0) * b
		d.v[FighterPose.NECK_ROT] += Vector3(0.12, -sg * 0.06, 0.0) * b
		d.v[FighterPose.MISC] += Vector3(-0.35 * b, 0.0, 0.0)
		for c: int in [FighterPose.CLAV_L, FighterPose.CLAV_R]:
			d.v[c] += Vector3(0.08, -0.04 + 0.03 * breath, 0.0) * b
		var side_i := 1 if sg < 0.0 else 0
		var mid := 1.0 if hs == 1 else -1.0
		d.v[FighterPose.HAND_L + hs] += _clutch_d[side_i] * b * guard_w
		d.v[FighterPose.ELBOW_L + hs] += Vector3(-mid * 0.15, -0.3, -0.25) * b
		d.v[FighterPose.HAND_L + (1 - hs)] += Vector3(0.0, -0.1, 0.02) * b * guard_w
	if s > 0.001:
		# Heavy, sunk posture; the head lags the torso's sway (same frequencies, later phase).
		var s1 := sin(t * 2.3)
		var s2 := sin(t * 1.7 + 0.6)
		var lag1 := sin(t * 2.3 - 0.9)
		var lag2 := sin(t * 1.7 + 0.6 - 0.9)
		d.v[FighterPose.ADD_SPINE_ROT] += Vector3(0.16 + 0.03 * sin(t * 5.0), 0.05 * s2, -0.06 * s1) * s
		d.v[FighterPose.ADD_HIP_ROT] += Vector3(0.05, 0.0, 0.04 * s1) * s
		d.v[FighterPose.ADD_HIP_POS] += Vector3(0.025 * s1, -0.05, -0.02) * s
		d.v[FighterPose.KNEE_L] += Vector3(-0.12 * (0.6 + 0.4 * s1), 0.0, 0.0) * s
		d.v[FighterPose.KNEE_R] += Vector3(0.12 * (0.6 - 0.4 * s1), 0.0, 0.0) * s
		d.v[FighterPose.MISC] += Vector3(-0.45 * s, 0.0, 0.0)
		d.v[FighterPose.NECK_ROT] += Vector3(0.1 + 0.05 * lag2, 0.08 * lag2, 0.07 * lag1) * s
		# Guard drifts down and the elbows sag.
		d.v[FighterPose.HAND_L] += Vector3(0.01, -0.14, -0.06) * s * guard_w
		d.v[FighterPose.HAND_R] += Vector3(-0.01, -0.12, -0.04) * s * guard_w
		d.v[FighterPose.ELBOW_L] += Vector3(0.0, -0.3, 0.0) * s
		d.v[FighterPose.ELBOW_R] += Vector3(0.0, -0.3, 0.0) * s
	return maxf(hurt, 0.5 * s)
