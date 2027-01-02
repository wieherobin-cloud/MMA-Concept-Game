class_name HurtProxy
extends RefCounted
## Deterministic kinematic proxy of a fighter's body for the hurt volumes (HurtVolumes).
##
## The rendered body (FighterAnimator -> FighterRig) is a function of the simulation state,
## so the simulation can know where the body is without asking the renderer: the key poses
## of the animation were baked once into a HurtPoseBank (tools/hitbox/hurt_bake.gd measures
## the rendered skeleton: bone-attached points HurtProxy.REST_POINTS), and this class looks
## them up from SIMULATION STATE ONLY - archetype, strike id + phase + elapsed time, guard
## weight, hit zone / side / age / strength, body hurt timers, rocked level, down state +
## timer + fall kind / side, grapple state / role / time / action. No springs, no noise, no
## render time, no Node access; the bank is const data, so the same seed still gives the same
## fight. Allocation-free per call (fixed scratch buffers).
##
## Points (P_*) in the body frame at height scale 1 (x = fighter's LEFT, y up, z forward,
## origin = movement.x / z), placed in the world with the fighter's position, yaw and height
## scale (the model is scaled uniformly by height_scale, so all three axes scale).
##
## Composition (standing): a strike track (phase-normalised time) or stance -> guard lerp by
## the guard weight; then the doubled-over body-hurt track (time since the body hurt
## started), the rocked loop (T_ROCKED, on the clock rocked_time) x rocked level, the hit-reaction delta (zone, side, age) x hit
## strength. Down: fall / lying / get-up tracks (kind and side). Grapple: hold poses per
## state and role (blended from the previous hold pose over HOLD_BLEND), takedown, stand-up
## and the standing grapple actions (shoot, sprawl, ...). What is NOT reproduced (render-only
## motion, see tests/test_hurt_volumes.gd and ARCHITECTURE.md): idle sway, the walk cycle's foot swing,
## ground actions. Hit-reaction variants are sim-side (hit_seq, hit_var) and baked apart.
##
## When the animation changes, re-bake: tests/test_hurt_volumes.gd fails when the proxy no
## longer matches the rendered skeleton.

const BANK_PATH := "res://scripts/combat/data/hurt_poses.res"

const P_HEAD_A := 0
const P_HEAD_B := 1
const P_NECK_A := 2
const P_NECK_B := 3
const P_CHEST_L := 4
const P_CHEST_R := 5
const P_ABD_A := 6
const P_ABD_B := 7
const P_HIP_L := 8
const P_KNEE_L := 9
const P_ANKLE_L := 10
const P_HIP_R := 11
const P_KNEE_R := 12
const P_ANKLE_R := 13
const P_SH_L := 14
const P_EL_L := 15
const P_FIST_L := 16
const P_SH_R := 17
const P_EL_R := 18
const P_FIST_R := 19
const COUNT := 20

## Rest-pose (T-pose) model-space position of each point on its bone (HurtBodyRef.BONES);
## J = the bone's joint origin. Measured from the Superhero_Male mesh: head capsule through
## the skull centre (crown to jaw), neck from the base of the neck to the skull base, chest
## across the ribcage at nipple height, abdomen from the belt line to the lower ribs.
const J := Vector3(INF, INF, INF)
const REST_POINTS: Array[Vector3] = [
	Vector3(0.0, 1.68, 0.0), Vector3(0.0, 1.715, 0.012), Vector3(0.0, 1.525, -0.035), Vector3(0.0, 1.605, -0.012),
	Vector3(0.07, 1.4, -0.02), Vector3(-0.07, 1.4, -0.02), Vector3(0.0, 1.0, -0.02), Vector3(0.0, 1.22, 0.0),
	J, J, J, J, J, J,
	J, J, J, J, J, J,
]

# --- Tracks (per archetype) ----------------------------------------------------------------
const ARCH_IDS: Array[StringName] = [&"striker", &"wrestler", &"bjj"]
const T_STANCE := 0
const T_BLOCK := 1
## Doubled over, time since the body hurt started (s).
const T_BODY_HURT := 2
## Rocked: wobble and stumble over one round (ROCK_LOOP s) of the wobble's clock.
const T_ROCKED := 3
## + strike index * 2 + (0 head / 1 body level); time = phases (0..3: startup, active, recovery).
const T_STRIKE := 4
## Hit reaction DELTAS (pose - stance): + zone * 3 + side bin (zone head / body / legs; side
## -1, 0, +1); time = hit age (s).
const T_HIT := T_STRIKE + HIT_STRIKES * 2
## Blocked hit reaction delta (pose - guard pose), time = hit age.
const T_HIT_BLOCKED := T_HIT + 9
## Down tracks: + kind * 3 + side bin (kind 0 back, 1 KO, 2 front; side -1, 0, +1).
const T_FALL := T_HIT + 10
const T_LIE := T_HIT + 19
const T_GETUP := T_HIT + 28
## Grapple hold poses: + state index (HOLD_STATES) * 2 + role (0 top / control, 1 bottom / held).
const T_HOLD := T_HIT + 37
## Takedown: + variant (0 shoot, 1 trip, 2 dive) * 2 + role; time = grapple time (s; dive:
## progress x DIVE_TIME).
const T_TAKEDOWN := T_HIT + 49
const T_STANDUP := T_HIT + 55
## Standing grapple actions (FREE_ACTIONS), time = action time (s).
const T_ACTION := T_HIT + 57
## Walking: mean pose DELTA over the gait cycle at WALK_REF m/s, + direction (0 forward,
## 1 back, 2 left, 3 right); scaled by the local velocity (the foot swing itself is render phase).
const T_WALK := T_HIT + 63
const WALK_REF := 2.0
## Strike-specific hit reactions (HitReactions): + (strike index * 4 + zone (HIT_ZONES; 3 =
## blocked)) * HIT_VARS + variant (hit_var); deltas per unit strength over ages 0..HIT2_END.
## Fallback: the T_HIT / T_HIT_BLOCKED tracks.
const T_HITS := T_HIT + 67
## HitReactions variants (posmod(hit_seq + int(strength * 7) + (side < 0), 3)), baked apart.
const HIT_VARS := 3
## StrikeData.STRIKE_IDS.size() (checked by test_hurt_volumes).
const HIT_STRIKES := 12
const HIT2_END := 1.0
## Size of a reaction = x + y * strength of the hit (HitReactions._amp and _blocked_reaction),
## per zone (HIT_ZONES; 3 = blocked): a light hit still moves the body by more than half.
const HIT_AMP: Array[Vector2] = [Vector2(0.7, 0.7), Vector2(0.75, 0.7), Vector2(0.7, 0.8), Vector2(0.6, 1.1)]
## Strength the T_HITS tracks are baked at (a fresh striker's hit; StrikeData.STRIKE_IDS x zone,
## 0 = not baked), and the one of the T_HIT / T_HIT_BLOCKED tracks.
const HITS_AT: Array[float] = [
	0.21, 0.19, 0.0, 0.105,
	0.42, 0.375, 0.0, 0.21,
	0.525, 0.47, 0.0, 0.263,
	0.63, 0.563, 0.0, 0.316,
	0.58, 0.0, 0.0, 0.29,
	0.0, 0.0, 0.357, 0.0,
	0.0, 0.655, 0.0, 0.327,
	1.0, 0.0, 0.0, 0.508,
	0.736, 0.0, 0.0, 0.368,
	0.634, 0.0, 0.0, 0.316,
	0.0, 0.403, 0.0, 0.201,
	0.0, 0.957, 0.0, 0.478,
]
const HIT_AT := 0.5
## HitReactions.COUNTER_MUL.
const HIT_COUNTER_MUL := 1.35
## Body hurt with its hit (HitReactions doubled-over posture, crossfading the reaction):
## full poses over time since onset; + (blow (HURT_BY) * 3 + 0 liver, 1 hurt side right (-),
## 2 hurt side left (+)) * HIT_VARS + variant.
const T_BH_VAR := T_HITS + HIT_STRIKES * 4 * HIT_VARS
## A round kick folds him over sideways, a straight one shoves the hips back, a punch doubles
## him over at once: the strikes these are baked with.
const HURT_BY: Array[StringName] = [&"body_kick", &"spin_kick", &"cross"]
## Body-shot stun: pose DELTA (stunned minus not stunned, same body hit) over time since onset,
## + (blow (HURT_BY) * 3 + length index (STUN_LENS)) * HIT_VARS + variant.
const T_STUN := T_BH_VAR + 9 * HIT_VARS
const STUN_TRACK := 1.2
## Stun lengths of the baked stun tracks (DamageSystem STUN_TIME_MIN..MAX by damage).
const STUN_LENS: Array[float] = [0.4, 0.5, 0.6]
## The sprawl's "flattened" key of a shooter (GrapplePoses RX_FLATTEN): full pose, static.
const T_FLAT := T_STUN + 9 * HIT_VARS
## Face-down KO (fall_kind front + ko: DownPoses V_FACE_KO, e.g. a head KO while doubled over
## or stunned): + 0 / 1 fall (fall_side < 0 / >= 0), + 2 / 3 lying (same sides).
const T_FACE_KO := T_FLAT + 1
## A knockdown from the start of the fall until he lies still, one timeline (s since it began) per way
## of falling, for striking him (FollowUpSystem): + 0..2 on the back (side bins), 3 / 4 body shot (left /
## right), 5 on one knee (head shot, forwards), 6 / 7 leg gave way (lead / rear).
const T_MAT := T_FACE_KO + 4
const MATS := 8
const MAT_LEN := 2.2
const TRACKS := T_MAT + MATS

const HOLD_STATES: Array[StringName] = [&"clinch", &"guard", &"half_guard", &"side_control", &"mount", &"back"]
const FREE_ACTIONS: Array[StringName] = [&"clinch_reach", &"whiff", &"shoot", &"sprawl", &"stuffed", &"dive"]
const HIT_ZONES: Array[StringName] = [&"head", &"body", &"legs"]
## Hit reaction length (FighterAnimator.HIT_END).
const HIT_END := 0.5
## Body hurt track length: BODY_HURT_TIME plus the ease out.
const BODY_HURT_TRACK := 1.5
## Rate (1/s) at which the posture eases out (HitReactions._sustained).
const BODY_HURT_EASE := 4.5
## Blend from the previous grapple hold pose after a state / role change (s).
const HOLD_BLEND := 0.3
## The rocked wobble repeats after this time (s): four stumbles.
const ROCK_LOOP := 9.2
## Rate (1/s) at which the wobble sets in (FighterAnimator._follow).
const ROCK_ONSET := 11.0

static var _bank: HurtPoseBank = null
static var _arch_cache: Dictionary = {}

## Body-frame points of the last evaluate() (height scale 1).
var body := PackedVector3Array()
var _tmp := PackedVector3Array()
var _next := PackedVector3Array()
## Kicking leg as baked: knee pole, thigh and shin length (_fold_knee), and how much of its way
## out the kick has done.
var _pole := Vector3.ZERO
var _out := 0.0
var _leg_len := Vector2.ZERO
## Fit of the own strike to the opponent (StrikeContact, as FighterAnimator) and his proxy.
var _fit: StrikeContact = null
var _opp: HurtProxy = null
var _deep := SEE_DEPTH


func _init() -> void:
	body.resize(COUNT)
	_tmp.resize(COUNT)
	_next.resize(COUNT)


static func bank() -> HurtPoseBank:
	if _bank == null:
		_bank = load(BANK_PATH) as HurtPoseBank
		if _bank == null or _bank.count.size() != ARCH_IDS.size() * TRACKS or _bank.fit.size() * COUNT * 3 != _bank.pts.size():
			# Missing or baked for another track layout: fall back to the legacy volumes.
			push_warning("HurtProxy: hurt pose bank missing or stale, re-run tools/hitbox/hurt_bake.gd")
			_bank = HurtPoseBank.new()

	return _bank


## Replaces the bank (bake tool).
static func set_bank(b: HurtPoseBank) -> void:
	_bank = b


static func arch_index(attrs: Dictionary) -> int:
	for i in ARCH_IDS.size():
		if is_same(attrs, FighterAttributes.ARCHETYPES[ARCH_IDS[i]].attributes):
			return i
	var id: int = _arch_cache.get(attrs.hash(), -1)
	if id >= 0:
		return id
	id = 0
	for i in ARCH_IDS.size():
		if attrs == FighterAttributes.ARCHETYPES[ARCH_IDS[i]].attributes:
			id = i
	_arch_cache[attrs.hash()] = id
	return id


static func _smooth(x: float) -> float:
	if x <= 0.0:
		return 0.0
	if x >= 1.0:
		return 1.0
	return x * x * (3.0 - 2.0 * x)


## Seconds since the current / last body hurt started (INF when none is running or easing out).
static func body_hurt_time(s: FighterCombatState) -> float:
	if s.body_hurt > 0.0:
		return DamageSystem.BODY_HURT_TIME - s.body_hurt
	if s.body_hurt_cooldown > 0.0:
		var e := DamageSystem.BODY_HURT_TIME + DamageSystem.BODY_HURT_COOLDOWN - s.body_hurt_cooldown
		return e if e < BODY_HURT_TRACK else INF
	return INF


## Side bin pair and weight for a side value in -1..1: bins (0 = -1, 1 = 0, 2 = +1).
static func _side_bins(side: float) -> Vector3:
	var sd := clampf(side, -1.0, 1.0)
	if sd < 0.0:
		return Vector3(0, 1, sd + 1.0)
	return Vector3(1, 2, sd)


## Body-frame points (`body`) of a fighter `since` s after he began to fall.
func on_the_mat(c: Variant, since: float) -> bool:
	var b := bank()
	if b.count.is_empty():
		return false
	var s: FighterCombatState = c.combat
	var base := arch_index(c.attributes) * TRACKS + T_MAT
	if s.fall_kind != &"front":
		var sb := _side_bins(s.fall_side)
		_sample(b, base + int(sb.x), since, body)
		_sample(b, base + int(sb.y), since, _tmp)
		_mix(_tmp, sb.z)
		return true
	var k := 5
	if s.down_zone() == &"body":
		k = 3 if s.fall_side >= 0.0 else 4
	elif s.down_zone() == &"legs":
		k = 6 + s.limp_leg
	_sample(b, base + k, since, body)
	return true


## The body of a fighter on the mat right now, however he got there: knocked down, knocked out, getting up, or
## finished on the ground (he stays in the position he was finished in). False without a bank.
func lying(c: Variant) -> bool:
	var s: FighterCombatState = c.combat
	if s.down_state != &"" and not s.ko and s.down_state != &"getting_up":
		return on_the_mat(c, s.down_timer + (DamageSystem.FALL_TIME if s.down_state == &"down" else 0.0))
	var hold := HOLD_STATES.find(s.g_prev_state) if s.ko and s.g_state == &"" else -1
	if hold > 0:
		var b := bank()
		if b.count.is_empty():
			return false
		_sample(b, arch_index(c.attributes) * TRACKS + T_HOLD + hold * 2 + (0 if s.g_prev_role == &"top" else 1), 0.0, body)
		return true
	return evaluate(c)


## Main (replacing) track of a non-standing fighter: Vector3(track, time, -1), or track -1
## for "standing" (composed in evaluate). `opp` may be null. Shared with the bake tool, which
## records the rendered skeleton under the same keys.
static func select_track(s: FighterCombatState, opp_s: FighterCombatState) -> Vector2:
	if s.g_state != &"":
		var role := 0 if (s.g_role == &"top" or s.g_role == &"control") else 1
		if s.g_state == &"takedown":
			var v := 0
			var diver := s if s.g_action == &"dive" else opp_s
			if diver != null and diver.g_action == &"dive":
				# (A longer dive plays slower.)
				return Vector2(T_TAKEDOWN + 4 + role, action_u(s.g_time, diver.g_action_len) * GrappleData.DIVE_TIME)
			if s.g_prev_state == &"clinch":
				v = 1
			return Vector2(T_TAKEDOWN + v * 2 + role, s.g_time)
		if s.g_state == &"standup":
			return Vector2(T_STANDUP + role, s.g_time)
		var hi := HOLD_STATES.find(s.g_state)
		if hi >= 0:
			return Vector2(T_HOLD + hi * 2 + role, 0.0)
		return Vector2(-1, 0.0)
	if s.g_action != &"":
		var ai := FREE_ACTIONS.find(s.g_action)
		if ai >= 0:
			# Normalised action time (GrapplePoses: u = time / length; the length varies).
			return Vector2(T_ACTION + ai, action_u(s.g_action_time, s.g_action_len))
	if s.down_state != &"":
		if s.ko and s.fall_kind == &"front":
			var fs := 0 if s.fall_side < 0.0 else 1
			if s.down_state == &"falling":
				return Vector2(T_FACE_KO + fs, s.down_timer)
			return Vector2(T_FACE_KO + 2 + fs, 0.0)
		var kind := 1 if s.ko else (2 if s.fall_kind == &"front" else 0)
		var side := 1
		if kind == 2:
			side = 2 if s.fall_side >= 0.0 else 0
		else:
			side = 0 if s.fall_side < -0.33 else (2 if s.fall_side > 0.33 else 1)
		var k := kind * 3 + side
		match s.down_state:
			&"falling":
				return Vector2(T_FALL + k, s.down_timer)
			&"down":
				return Vector2(T_LIE + k, 0.0)
			_:
				if s.ko:
					return Vector2(T_LIE + k, 0.0)
				return Vector2(T_GETUP + k, s.down_timer)
	return Vector2(-1, 0.0)


## Evaluates the body-frame points (`body`) of combatant `c` (opponent `opp` optional, for
## the takedown variant and the fit of a strike to him). `react` = false leaves out the
## reaction to the last hit, `back` > 0 shows a standing fighter as he was that long ago (his
## strikes and hurt states). `deep`: see SEE_DEPTH.
## Returns false when the bank has no data (then `body` is the stance of the default rest
## geometry, see HurtVolumes).
func evaluate(c: Variant, opp: Variant = null, react := true, back := 0.0, deep := SEE_DEPTH) -> bool:
	var b := bank()
	if b.count.is_empty():
		return false
	_deep = deep
	var s: FighterCombatState = c.combat
	var os: FighterCombatState = opp.combat if opp != null else null
	var base := arch_index(c.attributes) * TRACKS
	var sel := select_track(s, os)
	var tr := int(sel.x)
	if tr >= 0:
		_sample(b, base + tr, sel.y, body)
		if tr >= T_FALL and tr < T_HOLD and not (s.fall_kind == &"front" and not s.ko):
			# Back falls drift and turn with fall_side continuously: blend the two side bins.
			var k0 := tr - ((tr - T_FALL) % 3)
			var sb := _side_bins(s.fall_side)
			_sample(b, base + k0 + int(sb.x), sel.y, body)
			_sample(b, base + k0 + int(sb.y), sel.y, _tmp)
			_mix(_tmp, sb.z)
		if tr >= T_HOLD and tr < T_HOLD + HOLD_STATES.size() * 2 and s.g_time < HOLD_BLEND:
			# Blend in from the previous hold pose (state or role change on the ground).
			var pi := HOLD_STATES.find(s.g_prev_state)
			if pi >= 0:
				var pr := 0 if (s.g_prev_role == &"top" or s.g_prev_role == &"control") else 1
				var ptr := T_HOLD + pi * 2 + pr
				if ptr != tr and b.count[base + ptr] > 0:
					_sample(b, base + ptr, 0.0, _tmp)
					_mix(_tmp, 1.0 - _smooth(s.g_time / HOLD_BLEND))
		if tr >= T_ACTION and tr < T_ACTION + FREE_ACTIONS.size() and b.count.size() > base + T_FLAT \
				and b.count[base + T_FLAT] > 0:
			var fw := flatten_w(s, os)
			if fw > 0.0:
				_sample(b, base + T_FLAT, 0.0, _tmp)
				_mix(_tmp, fw)
		return true
	# Standing.
	var id := s.strike
	var el := s.elapsed - back
	var gone := s.cut_age - back  # since the strike before it was cut off
	if id != &"" and el > 1e-6:
		_strike_pose(b, base, c, opp, id, s.level, el, s.time_scale, s.has_hit and back <= 0.0, s.contact_share, s.hit_guard, 0.0)
	elif s.cut_strike != &"" and gone < 0.0 and s.cut_elapsed + gone > 1e-6:
		id = s.cut_strike
		_strike_pose(b, base, c, opp, id, s.cut_level, s.cut_elapsed + gone, s.cut_scale, false, s.cut_share, false, 0.0)
		gone = INF
	else:
		id = &""
		_sample(b, base + T_STANCE, 0.0, body)
		if s.guard > 0.001:
			_sample(b, base + T_BLOCK, 0.0, _tmp)
			_mix(_tmp, clampf(s.guard, 0.0, 1.0))
	var kick: bool = id != &"" and StrikeData.STRIKES[id].kind == &"kick"
	var out_w := 1.0  # how far he is out of it
	if s.cut_strike != &"" and gone >= 0.0 and gone < STRIKE_XFADE + XFADE_TURN * PI:
		out_w = _leave_cut(b, base, c, opp, s, gone, back)
	# Walking lean and mean stride (not while a kick takes the legs).
	var m: FighterMovement = c.movement
	if b.count.size() > base + T_WALK + 3 and not kick:
		var fwd := m.local_forward_speed() / WALK_REF
		var rgt := m.local_right_speed() / WALK_REF
		_add_static(b, base + T_WALK + (0 if fwd >= 0.0 else 1), clampf(absf(fwd), 0.0, 1.6))
		_add_static(b, base + T_WALK + (3 if rgt >= 0.0 else 2), clampf(absf(rgt), 0.0, 1.6))
	var bh := body_hurt_time(s) - back
	if bh < 0.0:
		bh = INF
	var bh_full := false
	var free := 1.0
	if bh < BODY_HURT_TRACK:
		var bv := s.body_hurt_side if s.body_hurt_side >= 0 else hurt_side(s)
		var by := s.body_hurt_by if s.body_hurt_side >= 0 else hurt_by(s)
		var bt := base + T_BH_VAR + (by * 3 + bv) * HIT_VARS + (s.body_hurt_var if s.body_hurt_side >= 0 else hit_var(s))
		if b.count[bt] <= 0:
			bt = base + T_BODY_HURT
		if b.count[bt] > 0:
			_sample(b, bt, bh, _tmp)
			_double_over(b, base, id != &"", out_w)
		# The track carries the reaction to the shot itself. Hit again since: the new reaction
		# shows as far as he is out of the posture.
		bh_full = bt != base + T_BODY_HURT
		if s.last_hit_zone != &"" and s.last_hit_age - back < bh - 1e-4:
			bh_full = false
			var e := maxf(0.0, bh - DamageSystem.BODY_HURT_TIME) * BODY_HURT_EASE
			free = 1.0 - (1.0 + e) * exp(-e)
	elif s.rocked_anim > 0.001:
		var rt := maxf(s.rocked_time - back, 0.0)
		_sample(b, base + T_ROCKED, fmod(s.rocked_from + rt, ROCK_LOOP), _tmp)
		_bend(b, base + T_STANCE, clampf(s.rocked_anim, 0.0, 1.0) * (1.0 - (1.0 + ROCK_ONSET * rt) * exp(-ROCK_ONSET * rt)))
	# Body-shot stun: time since its onset (stun counts down from stun_len, then the cooldown
	# counts down from STUN_COOLDOWN); the two nearest baked stun lengths blended.
	var st_t := s.stun_len - s.stun if s.stun > 0.0 else s.stun_len + DamageSystem.STUN_COOLDOWN - s.stun_cooldown
	st_t -= back
	if not bh_full and bh >= BODY_HURT_TRACK and (s.stun > 0.0 or s.stun_cooldown > 0.0) and st_t >= 0.0 and st_t < STUN_TRACK:
		var lf := clampf((s.stun_len - STUN_LENS[0]) / (STUN_LENS[1] - STUN_LENS[0]), 0.0, STUN_LENS.size() - 1.0)
		var l0 := mini(int(lf), STUN_LENS.size() - 2)
		var hv := hit_var(s)
		var t0 := base + T_STUN + (hurt_by(s) * 3 + l0) * HIT_VARS + hv
		if b.count[t0] > 0 and b.count[t0 + HIT_VARS] > 0:
			_react(b, base + T_STANCE, t0, st_t, 1.0, 1.0 - (lf - l0))
			_react(b, base + T_STANCE, t0 + HIT_VARS, st_t, 1.0, lf - l0)
	if not react:
		return true
	var hs := StrikeData.STRIKE_IDS.find(s.last_hit_strike) if s.last_hit_zone != &"" else -1
	var zi := 3 if s.last_hit_blocked else HIT_ZONES.find(s.last_hit_zone)
	var htr := -1
	if hs >= 0 and zi >= 0:
		if HITS_AT[hs * 4 + zi] <= 0.0:
			hs = _like(hs, zi)
		htr = base + hits_track(hs, zi, hit_var(s))
		if b.count[htr] <= 0:
			htr = -1
	if bh_full:
		pass
	elif htr >= 0:
		if s.last_hit_age < HIT2_END:
			var sth := hit_weight(zi, HITS_AT[hs * 4 + zi], s.last_hit_strength)
			if s.last_hit_counter and not s.last_hit_blocked:
				sth *= HIT_COUNTER_MUL
			_react(b, base + (T_BLOCK if zi == 3 else T_STANCE), htr, s.last_hit_age, HITS_AT[hs * 4 + zi], sth * free)
	elif s.last_hit_zone != &"" and s.last_hit_age < HIT_END:
		if s.last_hit_blocked:
			_react(b, base + T_BLOCK, base + T_HIT_BLOCKED, s.last_hit_age, HIT_AT, hit_weight(3, HIT_AT, s.last_hit_strength) * free)
		else:
			var z := HIT_ZONES.find(s.last_hit_zone)
			if z >= 0:
				var st := hit_weight(z, HIT_AT, s.last_hit_strength) * free
				var sb := _side_bins(s.last_hit_side)
				var t0 := base + T_HIT + z * 3
				_react(b, base + T_STANCE, t0 + int(sb.x), s.last_hit_age, HIT_AT, st * (1.0 - sb.z))
				_react(b, base + T_STANCE, t0 + int(sb.y), s.last_hit_age, HIT_AT, st * sb.z)
	if kick:
		_fold_knee()
	return true


## Pose of strike `id`, `el` seconds after its start, fitted to the opponent as he was `back`
## seconds ago, into `body`.
func _strike_pose(b: HurtPoseBank, base: int, c: Variant, opp: Variant, id: StringName, level: StringName, el: float,
		ts: float, hit: bool, share: float, on_guard: bool, back: float) -> void:
	var def: Dictionary = StrikeData.STRIKES[id]
	var low: bool = level == &"body" and bool(def.can_target_body)
	var track := base + T_STRIKE + StrikeData.STRIKE_IDS.find(id) * 2 + (1 if level == &"body" else 0)
	if hit:
		# The body stays on the spot it landed on, as he stood in the step before.
		back += el - StrikeContact.contact_time(def, ts, share) + StrikeContact.STEP
	var seen := opp != null and _see(c, opp, hit, on_guard, back)
	if share < 0.0:
		share = _fit.sim_share(def, low, ts) if seen else StrikeContact.SHARE_FREE
	var u := StrikeContact.phase_u(def, ts, el, share)
	_sample(b, track, u, body)
	if def.kind == &"kick":
		_store_leg()
		_out = _smooth(minf(u, 3.0 - u))
	if seen:
		_apply_contact(b, base, track, u, def, el, low)


## Fades out the strike that was cut off `gone` seconds ago (FighterAnimator._build_strike).
## Returns how far it is gone, 0..1.
func _leave_cut(b: HurtPoseBank, base: int, c: Variant, opp: Variant, s: FighterCombatState, gone: float, back: float) -> float:
	for k in COUNT:
		_next[k] = body[k]
	var pole := _pole
	var leg := _leg_len
	var way := _out
	_strike_pose(b, base, c, opp, s.cut_strike, s.cut_level, s.cut_elapsed, s.cut_scale, s.cut_hit, s.cut_share, s.cut_guard, s.cut_age)
	if StrikeData.STRIKES[s.cut_strike].kind == &"kick":
		_fold_knee()
	_pole = pole
	_leg_len = leg
	_out = way
	# The further the hips are turned, the longer it takes.
	_sample(b, base + T_STANCE, 0.0, _tmp)
	var h0 := _tmp[P_HIP_L] - _tmp[P_HIP_R]
	var h1 := body[P_HIP_L] - body[P_HIP_R]
	var turn := absf(wrapf(atan2(h1.z, h1.x) - atan2(h0.z, h0.x), -PI, PI))
	var w := _smooth((gone + StrikeContact.STEP) / (STRIKE_XFADE + XFADE_TURN * turn))
	_mix(_next, w)
	return w


## The doubled-over pose in _tmp takes over: on top of a strike that still runs, otherwise as far
## as he is out of the one that was cut off.
func _double_over(b: HurtPoseBank, base: int, striking: bool, w: float) -> void:
	if not striking:
		_mix(_tmp, w)
		return
	_bend(b, base + T_STANCE, 1.0)


## Striker's stance with the guard at `guard_w`: a default opponent (previews, tests).
func stand(guard_w: float) -> void:
	var b := bank()
	if b.count.is_empty():
		return
	_sample(b, T_STANCE, 0.0, body)
	if guard_w > 0.001:
		_sample(b, T_BLOCK, 0.0, _tmp)
		_mix(_tmp, clampf(guard_w, 0.0, 1.0))


## Moves the upper body of the last evaluate() off the line (EvadeSystem). The feet stay
## planted, the knees follow the hips half way. Returns the head shift (body frame).
func apply_evade(kind: StringName, w: float) -> Vector3:
	if w <= 0.0:
		return Vector3.ZERO
	var head: Vector3 = EvadeSystem.HEAD_SHIFT[kind] * w
	var chest := head * EvadeSystem.CHEST_SHARE
	var hips := head * (EvadeSystem.DUCK_HIP_SHARE if kind == &"duck" else EvadeSystem.HIP_SHARE)
	if kind == &"duck":
		chest = head * 0.9
	body[P_HEAD_A] += head
	body[P_HEAD_B] += head
	body[P_NECK_A] += chest.lerp(head, 0.5)
	body[P_NECK_B] += chest.lerp(head, 0.85)
	body[P_CHEST_L] += chest
	body[P_CHEST_R] += chest
	body[P_ABD_A] += hips
	body[P_ABD_B] += hips.lerp(chest, 0.5)
	for i in 2:
		var o := i * 3
		body[P_HIP_L + o] += hips
		body[P_KNEE_L + o] += hips * 0.5
		body[P_SH_L + o] += chest
		body[P_EL_L + o] += chest
		body[P_FIST_L + o] += chest
	return head


## World-space points of the last evaluate() for a fighter at (x, z), yaw, height scale.
func to_world(x: float, z: float, yaw: float, height_scale: float, out: PackedVector3Array) -> void:
	var c := cos(yaw) * height_scale
	var sn := sin(yaw) * height_scale
	for i in COUNT:
		var p := body[i]
		out[i] = Vector3(x + p.x * c + p.z * sn, p.y * height_scale, z - p.x * sn + p.z * c)


# --- Bank access -----------------------------------------------------------------------------

## Pose of `track` at time `t` (linear between samples, clamped) into `out`.
func _sample(b: HurtPoseBank, track: int, t: float, out: PackedVector3Array) -> void:
	var n := b.count[track]
	if n <= 0:
		# Not baked: the stance of the same archetype (always baked).
		track = track - (track % TRACKS) + T_STANCE
		n = b.count[track]
	var f := maxf(t, 0.0) * b.rate[track]
	var i0 := mini(int(f), n - 1)
	var i1 := mini(i0 + 1, n - 1)
	var w := clampf(f - i0, 0.0, 1.0)
	var o0 := (b.offset[track] + i0) * COUNT * 3
	var o1 := (b.offset[track] + i1) * COUNT * 3
	var d := b.pts
	for k in COUNT:
		var j0 := o0 + k * 3
		var j1 := o1 + k * 3
		out[k] = Vector3(d[j0] + (d[j1] - d[j0]) * w, d[j0 + 1] + (d[j1 + 1] - d[j0 + 1]) * w,
				d[j0 + 2] + (d[j1 + 2] - d[j0 + 2]) * w)


## body = lerp(body, _tmp / q, w).
func _mix(q: PackedVector3Array, w: float) -> void:
	for k in COUNT:
		body[k] = body[k].lerp(q[k], w)


## Orthonormal frame of the torso: x along the shoulders, y from the hips to the chest.
static func _torso_frame(p: PackedVector3Array) -> Basis:
	var up := (p[P_CHEST_L] + p[P_CHEST_R] - p[P_HIP_L] - p[P_HIP_R]).normalized()
	var x := p[P_CHEST_L] - p[P_CHEST_R]
	x = (x - up * up.dot(x)).normalized()
	return Basis(x, up, x.cross(up))


## Knee pole and lengths of the kicking (right) leg as baked, before contact and reactions.
func _store_leg() -> void:
	var r := body[P_HIP_R]
	var u := (body[P_ANKLE_R] - r).normalized()
	var k := body[P_KNEE_R] - r
	_pole = k - u * u.dot(k)
	_leg_len = Vector2(k.length(), body[P_KNEE_R].distance_to(body[P_ANKLE_R]))


## A kick stopped short, or thrown with the hips displaced by a reaction, folds at the knee:
## same two-bone solution as the rig (the ankle is an absolute goal).
func _fold_knee() -> void:
	var r := body[P_HIP_R]
	var to := body[P_ANKLE_R] - r
	var l1 := _leg_len.x
	var l2 := _leg_len.y
	var d := clampf(to.length(), absf(l1 - l2) + 0.01, l1 + l2 - 0.001)
	var u := to.normalized()
	# On its way out and back the knee is still where stance and reactions have it.
	var pole := (body[P_KNEE_R] - r).lerp(_pole, _out)
	pole -= u * u.dot(pole)
	if pole.length_squared() < 1e-6:
		return
	var ca := clampf((l1 * l1 + d * d - l2 * l2) / (2.0 * l1 * d), -1.0, 1.0)
	body[P_KNEE_R] = r + (u * ca + pole.normalized() * sqrt(1.0 - ca * ca)) * l1


## Adds the reaction `track` (pose - pose `rest`, per unit of a strength it was baked at `at`)
## at time `t` with weight `w`.
func _react(b: HurtPoseBank, rest: int, track: int, t: float, at: float, w: float) -> void:
	if w < 1e-4 or b.count[track] <= 0:
		return
	_sample(b, rest, 0.0, _next)
	_sample(b, track, t, _tmp)
	for k in COUNT:
		_tmp[k] = _next[k] + _tmp[k] * at
	_bend(b, rest, w / at)


## Bends `body` by what the pose _tmp differs from the pose `rest`, `w` times: the trunk turns
## about the hips wherever a strike has taken it, as the animator adds a reaction to the joint
## turns of the strike. (Added as straight ways a hard fold left the head up to 13 cm too high.)
func _bend(b: HurtPoseBank, rest: int, w: float) -> void:
	if w < 1e-4 or b.count[rest] <= 0:
		return
	_sample(b, rest, 0.0, _next)
	var h0 := (_next[P_HIP_L] + _next[P_HIP_R]) * 0.5
	var h1 := (_tmp[P_HIP_L] + _tmp[P_HIP_R]) * 0.5
	var h := (body[P_HIP_L] + body[P_HIP_R]) * 0.5
	var f0 := _torso_frame(_next).transposed()
	var f1 := _torso_frame(_tmp)
	var f := _torso_frame(body)
	var inv := f.transposed()
	var q := (f0 * f1).get_rotation_quaternion()
	var axis := Vector3(q.x, q.y, q.z)
	var to := f
	if axis.length_squared() > 1e-10:
		to = f * Basis(axis.normalized(), wrapf(2.0 * atan2(axis.length(), q.w), -PI, PI) * w)
	f1 = f1.transposed()
	var at := h + (h1 - h0) * w
	for k in COUNT:
		if k >= P_HIP_L and k <= P_ANKLE_R:
			body[k] += (_tmp[k] - _next[k]) * w
		else:
			body[k] = at + to * (inv * (body[k] - h) + (f1 * (_tmp[k] - h1) - f0 * (_next[k] - h0)) * w)


# --- Fit of the own strike to the opponent (StrikeContact, the same as FighterAnimator) ----

## Two who strike at the same time each go by where the other one is going: so many times this is
## followed back and forth.
const SEE_DEPTH := 2
## FighterAnimator.STRIKE_XFADE, XFADE_TURN.
const STRIKE_XFADE := 0.08
const XFADE_TURN := 0.06
## FighterAnimator.REACH_KEEP and the most the hips give way (m).
const SINK_REACH := 0.985
const SINK_MAX := 0.12


## Places the opponent's proxy in front of the strike: where his body is before he evades, and
## without his reaction once this strike has landed (FighterAnimator._see_opponent).
func _see(c: Variant, opp: Variant, hit: bool, on_guard: bool, back: float) -> bool:
	if c.combat.g_state != &"" or bank().fit.is_empty():
		return false
	if _opp == null:
		_opp = HurtProxy.new()
		_fit = StrikeContact.new()
	if not _opp.evaluate(opp, c if _deep > 0 else null, not hit, back, _deep - 1):
		return false
	var m: FighterMovement = c.movement
	var om: FighterMovement = opp.movement
	# Opponent in this fighter's local frame (Fighter._fill_opponent).
	var dx := om.x - m.x
	var dz := om.z - m.z
	var cy := cos(m.yaw)
	var sy := sin(m.yaw)
	_fit.place(_opp.body, Vector3(dx * cy - dz * sy, 0.0, dx * sy + dz * cy), wrapf(om.yaw - m.yaw, -PI, PI),
			opp.height_scale, c.height_scale)
	_fit.guard = opp.combat.guard if not hit else (1.0 if on_guard else 0.0)
	_fit.evade = EvadeSystem.weight(opp.combat.evade_time) if opp.combat.evade != &"" else 0.0
	return true


func _sample_fit(b: HurtPoseBank, track: int, t: float) -> Vector4:
	var n := b.count[track]
	if n <= 0:
		return Vector4.ZERO
	var f := maxf(t, 0.0) * b.rate[track]
	var i0 := mini(int(f), n - 1)
	var i1 := mini(i0 + 1, n - 1)
	return b.fit[b.offset[track] + i0].lerp(b.fit[b.offset[track] + i1], clampf(f - i0, 0.0, 1.0))


## Moves the baked strike pose onto the opponent: hips and everything on them by the hip shift,
## the striking limb the rest of the way, the feet by their share.
func _apply_contact(b: HurtPoseBank, base: int, track: int, u: float, def: Dictionary, el: float, low: bool) -> void:
	# The strike layer cross-fades in over STRIKE_XFADE from its start.
	var w := _sample_fit(b, track, u) * _smooth(el / STRIKE_XFADE)
	if w == Vector4.ZERO:
		return
	var side := 0 if (def.limb == &"hand_l" or def.limb == &"foot_l") else 1
	var kick: bool = def.kind == &"kick"
	var o := side * 3
	var tip := (P_ANKLE_L if kick else (P_EL_L if def.limb == &"elbow_r" else P_FIST_L)) + o
	_sample(b, base + T_STANCE, 0.0, _tmp)
	var lunge := -(_tmp[P_HIP_L] + _tmp[P_HIP_R]) * 0.5
	var from := Vector2(_tmp[P_ANKLE_L].z, _tmp[P_ANKLE_R].z)
	var leg := _tmp[P_HIP_L + 3 - o].distance_to(_tmp[P_KNEE_L + 3 - o]) + _tmp[P_KNEE_L + 3 - o].distance_to(_tmp[P_ANKLE_L + 3 - o])
	_sample(b, track, 1.0, _tmp)
	lunge += (_tmp[P_HIP_L] + _tmp[P_HIP_R]) * 0.5
	_fit.solve(def, low, _tmp[(P_HIP_L if kick else P_SH_L) + o], _tmp[tip], lunge)
	var hips := _fit.shift * w.y
	var rest := (_fit.target - _tmp[tip] - _fit.shift) * w.x
	var step: Vector2 = StrikeContact.SPEC[def.id].step
	for k in COUNT:
		if k == P_ANKLE_L or k == P_ANKLE_R:
			continue
		body[k] += hips * (0.5 if k == P_KNEE_L or k == P_KNEE_R else 1.0)
	for j in 2:
		if kick and j == side:
			continue
		# In the air the feet hang from the hips; on the mat he may step less far than in the key
		# pose, not backwards.
		var ft := _fit.shift * w.y
		if not def.get("airborne", false):
			ft = Vector3(_fit.shift.x * (1.0 if kick else step[j]), 0.0,
					maxf(_fit.shift.z * step[j], minf(from[j] - _tmp[P_ANKLE_L + j * 3].z, 0.0))) * w.z
		body[P_ANKLE_L + j * 3] += ft
		body[P_KNEE_L + j * 3] += ft * 0.5
	body[tip] += rest
	if kick:
		body[tip] += hips
		body[P_KNEE_L + o] += hips * 0.5 + rest * 0.5
		_sink(3 - o, leg)
	else:
		body[P_EL_L + o] += rest * 0.5


## A support foot that stays further ahead than the hips can reach pulls them down
## (FighterAnimator._keep_feet_in_reach). `leg` = length of that leg.
func _sink(o: int, leg: float) -> void:
	var reach := leg * SINK_REACH
	var d := body[P_ANKLE_L + o] - body[P_HIP_L + o]
	var h2 := d.x * d.x + d.z * d.z
	if h2 >= reach * reach or d.length_squared() <= reach * reach:
		return
	var drop := minf(-d.y - sqrt(reach * reach - h2), SINK_MAX)
	for k in COUNT:
		if k < P_HIP_L or k > P_ANKLE_R or k == P_HIP_L or k == P_HIP_R:
			body[k].y -= drop
	body[P_KNEE_L + o].y -= drop * 0.5


## body += static delta track x w.
func _add_static(b: HurtPoseBank, track: int, w: float) -> void:
	if w < 1e-3 or b.count[track] <= 0:
		return
	var o := b.offset[track] * COUNT * 3
	var d := b.pts
	for k in COUNT:
		var j := o + k * 3
		body[k] += Vector3(d[j], d[j + 1], d[j + 2]) * w


## Normalised action time as GrapplePoses computes it (length <= 0 -> 0.5 s).
static func action_u(t: float, length: float) -> float:
	return clampf(maxf(t, 0.0) / (length if length > 0.0 else 0.5), 0.0, 1.0)


## Weight of the shooter's "flattened" reaction to the partner's sprawl (GrapplePoses
## _react_curve, RX_FLATTEN); 0 when it does not apply.
static func flatten_w(s: FighterCombatState, opp_s: FighterCombatState) -> float:
	if opp_s == null or s.g_state != &"" or opp_s.g_action != &"sprawl" or opp_s.g_action_ok:
		return 0.0
	if s.g_action != &"shoot" and s.g_action != &"stuffed":
		return 0.0
	var u := action_u(opp_s.g_action_time, opp_s.g_action_len)
	return _smooth(u / 0.6) * (1.0 - _smooth((u - 0.6) / 0.4))


## Track (from an archetype's base) of the strike-specific reaction: strike index `si`, zone
## `zi` (HIT_ZONES, 3 = blocked), HitReactions variant `hv`.
static func hits_track(si: int, zi: int, hv: int) -> int:
	return T_HITS + (si * 4 + zi) * HIT_VARS + hv


## A strike that never lands in zone `zi` when it was baked (a head kick caught by the ribs) shows
## the reaction of the one like it (HitReactions: kicks to the body, punches to the body).
static func _like(si: int, zi: int) -> int:
	var id: StringName = StrikeData.STRIKE_IDS[si]
	if zi == 1:
		id = &"body_kick" if StrikeData.STRIKES[id].kind == &"kick" else (&"rear_hook" if id == &"elbow" else &"cross")
	elif zi == 2:
		id = &"leg_kick"
	elif zi == 3:
		id = &"body_kick" if StrikeData.STRIKES[id].kind == &"kick" else &"cross"
	return StrikeData.STRIKE_IDS.find(id)


## Side that hurts after the hit in last_hit_*: 0 liver, 1 his right, 2 his left.
static func hurt_side(s: FighterCombatState) -> int:
	return 0 if s.last_hit_liver else (1 if (s.last_hit_side < 0.0 or s.last_hit_zone != &"body") else 2)


## What doubled him over (HURT_BY): 0 a round kick, 1 a straight kick, 2 a punch.
static func hurt_by(s: FighterCombatState) -> int:
	if s.last_hit_strike == &"front_kick" or s.last_hit_strike == &"spin_kick":
		return 1
	if StrikeData.STRIKES.has(s.last_hit_strike) and StrikeData.STRIKES[s.last_hit_strike].kind != &"kick" and not s.last_hit_liver:
		return 2
	return 0


## Weight of a reaction track (per unit strength, baked at strength `at`) for a hit of `strength`.
static func hit_weight(zone: int, at: float, strength: float) -> float:
	var a := HIT_AMP[zone]
	return at * (a.x + a.y * clampf(strength, 0.0, 1.0)) / (a.x + a.y * at)


## HitReactions' variant of the last hit, from simulation state only (same formula).
static func hit_var(s: FighterCombatState) -> int:
	var st := clampf(s.last_hit_strength, 0.0, 1.0)
	return posmod(s.last_hit_seq + int(st * 7.0) + (1 if clampf(s.last_hit_side, -1.0, 1.0) < 0.0 else 0), 3)
