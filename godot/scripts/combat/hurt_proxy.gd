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
## started), the rocked delta x rocked level, the hit-reaction delta (zone, side, age) x hit
## strength. Down: fall / lying / get-up tracks (kind and side). Grapple: hold poses per
## state and role (blended from the previous hold pose over HOLD_BLEND), takedown, stand-up
## and the standing grapple actions (shoot, sprawl, ...). What is NOT reproduced (render-only
## motion, see tests/test_hurt_volumes.gd and ARCHITECTURE.md): idle sway, the walk cycle's foot swing, the
## rocked wobble (its phase is render time), the fade-out of a strike cut off by a hit,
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
## Takedown: + variant (0 shoot, 1 trip, 2 dive) * 2 + role; time = grapple time (s).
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
## HitReactions.COUNTER_MUL.
const HIT_COUNTER_MUL := 1.35
## Body hurt with its hit (HitReactions doubled-over posture, crossfading the reaction):
## full poses over time since onset; + (0 liver, 1 hurt side right (-), 2 hurt side left (+))
## * HIT_VARS + variant.
const T_BH_VAR := T_HITS + HIT_STRIKES * 4 * HIT_VARS
## Body-shot stun: pose DELTA (stunned minus not stunned, same body hit) over time since onset,
## + length index (STUN_LENS) * HIT_VARS + variant.
const T_STUN := T_BH_VAR + 3 * HIT_VARS
const STUN_TRACK := 1.2
## Stun lengths of the baked stun tracks (DamageSystem STUN_TIME_MIN..MAX by damage).
const STUN_LENS: Array[float] = [0.4, 0.5, 0.6]
## The sprawl's "flattened" key of a shooter (GrapplePoses RX_FLATTEN): full pose, static.
const T_FLAT := T_STUN + 3 * HIT_VARS
## Face-down KO (fall_kind front + ko: DownPoses V_FACE_KO, e.g. a head KO while doubled over
## or stunned): + 0 / 1 fall (fall_side < 0 / >= 0), + 2 / 3 lying (same sides).
const T_FACE_KO := T_FLAT + 1
const TRACKS := T_FACE_KO + 4

const HOLD_STATES: Array[StringName] = [&"clinch", &"guard", &"half_guard", &"side_control", &"mount", &"back"]
const FREE_ACTIONS: Array[StringName] = [&"clinch_reach", &"whiff", &"shoot", &"sprawl", &"stuffed", &"dive"]
const HIT_ZONES: Array[StringName] = [&"head", &"body", &"legs"]
## Hit reaction length (FighterAnimator.HIT_END).
const HIT_END := 0.5
## Body hurt track length: BODY_HURT_TIME plus the ease out.
const BODY_HURT_TRACK := 1.5
## Blend from the previous grapple hold pose after a state / role change (s).
const HOLD_BLEND := 0.3

static var _bank: HurtPoseBank = null
static var _arch_cache: Dictionary = {}

## Body-frame points of the last evaluate() (height scale 1).
var body := PackedVector3Array()
var _tmp := PackedVector3Array()
var _hit_rot := Basis.IDENTITY
## Kicking leg of a straight kick as baked: knee pole, thigh and shin length (_fold_knee).
var _pole := Vector3.ZERO
var _leg_len := Vector2.ZERO


func _init() -> void:
	body.resize(COUNT)
	_tmp.resize(COUNT)


static func bank() -> HurtPoseBank:
	if _bank == null:
		_bank = load(BANK_PATH) as HurtPoseBank
		if _bank == null or _bank.count.size() != ARCH_IDS.size() * TRACKS or _bank.ext.size() * COUNT * 3 != _bank.pts.size():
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


## Phase-normalised strike time: 0..1 startup, 1..2 active, 2..3 recovery.
static func strike_phase_time(def: Dictionary, time_scale: float, elapsed: float) -> float:
	var ts := maxf(time_scale, 1e-6)
	var t_s := float(def.startup) * ts
	var t_a := float(def.active) * ts
	var t_r := float(def.recovery) * ts
	if elapsed < t_s:
		return maxf(elapsed, 0.0) / t_s
	if elapsed < t_s + t_a:
		return 1.0 + (elapsed - t_s) / t_a
	return minf(2.0 + (elapsed - t_s - t_a) / t_r, 3.0)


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


## Main (replacing) track of a non-standing fighter: Vector3(track, time, -1), or track -1
## for "standing" (composed in evaluate). `opp` may be null. Shared with the bake tool, which
## records the rendered skeleton under the same keys.
static func select_track(s: FighterCombatState, opp_s: FighterCombatState) -> Vector2:
	if s.g_state != &"":
		var role := 0 if (s.g_role == &"top" or s.g_role == &"control") else 1
		if s.g_state == &"takedown":
			var v := 0
			if s.g_action == &"dive" or (opp_s != null and opp_s.g_action == &"dive"):
				v = 2
			elif s.g_prev_state == &"clinch":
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
## the takedown variant). Returns false when the bank has no data (then `body` is the
## stance of the default rest geometry, see HurtVolumes).
func evaluate(c: Variant, opp: Variant = null) -> bool:
	var b := bank()
	if b.count.is_empty():
		return false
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
	if s.strike != &"":
		var si := StrikeData.STRIKE_IDS.find(s.strike)
		var lvl := 1 if s.level == &"body" else 0
		var tr_s := base + T_STRIKE + si * 2 + lvl
		var u := strike_phase_time(s.def, s.time_scale, s.elapsed)
		_sample(b, tr_s, u, body)
		if StrikeData.straight_kick(s.def):
			_store_leg()
		if opp != null and s.g_state == &"" and not b.ext.is_empty():
			_apply_contact(c, opp, s, lvl == 1 and bool(s.def.can_target_body), _sample_ext(b, tr_s, u))
	else:
		_sample(b, base + T_STANCE, 0.0, body)
		if s.guard > 0.001:
			_sample(b, base + T_BLOCK, 0.0, _tmp)
			_mix(_tmp, clampf(s.guard, 0.0, 1.0))
	# During the own strike the wobble and the reactions act on the turned and leaning torso
	# (the animator adds them to the strike pose's joint rotations): turn the baked deltas with it.
	_hit_rot = Basis.IDENTITY
	if s.strike != &"" and s.def.path != &"kick" and b.count[base + T_STANCE] > 0:
		_sample(b, base + T_STANCE, 0.0, _tmp)
		_hit_rot = _torso_frame(body) * _torso_frame(_tmp).transposed()
	# Walking lean and mean stride (not while a kick takes the legs).
	var m: FighterMovement = c.movement
	if b.count.size() > base + T_WALK + 3 and not (s.strike != &"" and s.def.kind == &"kick"):
		var fwd := m.local_forward_speed() / WALK_REF
		var rgt := m.local_right_speed() / WALK_REF
		_add_static(b, base + T_WALK + (0 if fwd >= 0.0 else 1), clampf(absf(fwd), 0.0, 1.6))
		_add_static(b, base + T_WALK + (3 if rgt >= 0.0 else 2), clampf(absf(rgt), 0.0, 1.6))
	var bh := body_hurt_time(s)
	var bh_full := false
	if bh < BODY_HURT_TRACK:
		var bv := 0 if s.last_hit_liver else (1 if (s.last_hit_side < 0.0 or s.last_hit_zone != &"body") else 2)
		var bt := base + T_BH_VAR + bv * HIT_VARS + hit_var(s)
		if b.count[bt] > 0:
			_sample(b, bt, bh, _tmp)
			_mix(_tmp, 1.0)
			bh_full = true  # the baked track carries the hit reaction as well
		elif b.count[base + T_BODY_HURT] > 0:
			_sample(b, base + T_BODY_HURT, bh, _tmp)
			_mix(_tmp, 1.0)
	elif s.rocked_anim > 0.001:
		_add_delta(b, base + T_ROCKED, base + T_STANCE, clampf(s.rocked_anim, 0.0, 1.0))
	# Body-shot stun: time since its onset (stun counts down from stun_len, then the cooldown
	# counts down from STUN_COOLDOWN); the two nearest baked stun lengths blended.
	var st_t := s.stun_len - s.stun if s.stun > 0.0 else s.stun_len + DamageSystem.STUN_COOLDOWN - s.stun_cooldown
	if not bh_full and bh >= BODY_HURT_TRACK and (s.stun > 0.0 or s.stun_cooldown > 0.0) and st_t < STUN_TRACK:
		var lf := clampf((s.stun_len - STUN_LENS[0]) / (STUN_LENS[1] - STUN_LENS[0]), 0.0, STUN_LENS.size() - 1.0)
		var l0 := mini(int(lf), STUN_LENS.size() - 2)
		var hv := hit_var(s)
		var t0 := base + T_STUN + l0 * HIT_VARS + hv
		if b.count[t0] > 0 and b.count[t0 + HIT_VARS] > 0:
			_add_track(b, t0, st_t, 1.0 - (lf - l0))
			_add_track(b, t0 + HIT_VARS, st_t, lf - l0)
	var hs := StrikeData.STRIKE_IDS.find(s.last_hit_strike) if s.last_hit_zone != &"" else -1
	var htr := -1
	if hs >= 0:
		var zi := 3 if s.last_hit_blocked else HIT_ZONES.find(s.last_hit_zone)
		htr = base + hits_track(hs, zi, hit_var(s)) if zi >= 0 else -1
		if htr >= 0 and b.count[htr] <= 0:
			htr = -1
	if bh_full:
		pass
	elif htr >= 0:
		if s.last_hit_age < HIT2_END:
			var sth := clampf(s.last_hit_strength, 0.0, 1.0) * (HIT_COUNTER_MUL if s.last_hit_counter else 1.0)
			_add_track(b, htr, s.last_hit_age, sth, true)
	elif s.last_hit_zone != &"" and s.last_hit_age < HIT_END:
		var st := clampf(s.last_hit_strength, 0.0, 1.0)
		if s.last_hit_blocked:
			_add_track(b, base + T_HIT_BLOCKED, s.last_hit_age, st)
		else:
			var z := HIT_ZONES.find(s.last_hit_zone)
			if z >= 0:
				var sb := _side_bins(s.last_hit_side)
				var t0 := base + T_HIT + z * 3
				_add_track(b, t0 + int(sb.x), s.last_hit_age, st * (1.0 - sb.z))
				_add_track(b, t0 + int(sb.y), s.last_hit_age, st * sb.z)
	if s.strike != &"" and StrikeData.straight_kick(s.def):
		_fold_knee()
	return true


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


## A straight kick stopped short, or thrown with the hips displaced by a reaction, folds at the
## knee: same two-bone solution as the rig (the ankle is an absolute goal).
func _fold_knee() -> void:
	var r := body[P_HIP_R]
	var to := body[P_ANKLE_R] - r
	var l1 := _leg_len.x
	var l2 := _leg_len.y
	var d := clampf(to.length(), absf(l1 - l2) + 0.01, l1 + l2 - 0.001)
	var u := to.normalized()
	var pole := _pole - u * u.dot(_pole)
	if pole.length_squared() < 1e-6:
		return
	var ca := clampf((l1 * l1 + d * d - l2 * l2) / (2.0 * l1 * d), -1.0, 1.0)
	body[P_KNEE_R] = r + (u * ca + pole.normalized() * sqrt(1.0 - ca * ca)) * l1


## body += track(t) x w (delta tracks).
func _add_track(b: HurtPoseBank, track: int, t: float, w: float, turn := false) -> void:
	if w < 1e-4 or b.count[track] <= 0:
		return
	_sample(b, track, t, _tmp)
	for k in COUNT:
		body[k] += (_hit_rot * _tmp[k] if turn and k < P_HIP_L else _tmp[k]) * w


## body += (track_a - track_b) x w (static tracks).
func _add_delta(b: HurtPoseBank, track_a: int, track_b: int, w: float) -> void:
	if b.count[track_a] <= 0:
		return
	var oa := b.offset[track_a] * COUNT * 3
	var ob := b.offset[track_b] * COUNT * 3
	var d := b.pts
	for k in COUNT:
		var ja := oa + k * 3
		var jb := ob + k * 3
		var v := Vector3(d[ja] - d[jb], d[ja + 1] - d[jb + 1], d[ja + 2] - d[jb + 2])
		body[k] += (_hit_rot * v if k < P_HIP_L else v) * w


# --- Visual contact stop of a strike (mirror of FighterAnimator._build_strike / _contact_point) --
#
# The renderer stops a landing glove / foot on the opponent's surface and pulls the body
# back by 40 % of that correction ("does not lunge as far"). That is a pure function of the
# strike key target, the extension weight (baked per sample) and the opponent's position,
# yaw, height and guard - all simulation state - so the proxy reproduces it exactly here.
# The surfaces used are the opponent's LEGACY volumes (HitDetection HEAD_* / TORSO_* / LEG_*),
# as the animator still uses them. strike_contact() is static and allocation-free, so the
# animator can call it instead of its own copy (then visual and sim contact cannot diverge).

const VOL_HEAD := 1
const VOL_TORSO := 2
const VOL_LEGS := 4
const VOL_GLOVES := 8

## FighterAnimator.STRIKE_XFADE.
const STRIKE_XFADE := 0.08

# Scratch: opponent contact volumes in the striker's model space.
var _o := PackedVector3Array([Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO,
		Vector3.ZERO, Vector3.ZERO, Vector3.ZERO])
var _o_guard := 0.0
var _o_h := 1.0
var _c_dir := Vector3.FORWARD
var _c_mask := 0


func _sample_ext(b: HurtPoseBank, track: int, t: float) -> float:
	var n := b.count[track]
	if n <= 0:
		return 0.0
	var f := maxf(t, 0.0) * b.rate[track]
	var i0 := mini(int(f), n - 1)
	var i1 := mini(i0 + 1, n - 1)
	var w := clampf(f - i0, 0.0, 1.0)
	return lerpf(b.ext[b.offset[track] + i0], b.ext[b.offset[track] + i1], w)


func _apply_contact(c: Variant, opp: Variant, s: FighterCombatState, body_lvl: bool, wl: float) -> void:
	if wl <= 0.0:
		return
	var h: float = c.height_scale
	var m: FighterMovement = c.movement
	var om: FighterMovement = opp.movement
	# Opponent in this fighter's local frame (Fighter._fill_opponent).
	var dx := om.x - m.x
	var dz := om.z - m.z
	var cy := cos(m.yaw)
	var sy := sin(m.yaw)
	var op := Vector3(dx * cy - dz * sy, 0.0, dx * sy + dz * cy)
	var oyaw := wrapf(om.yaw - m.yaw, -PI, PI)
	var side := 0 if (s.def.limb == &"hand_l" or s.def.limb == &"foot_l") else 1
	var kick: bool = s.def.kind == &"kick"
	# The animator backs its actual effector goal out of the target: the baked glove / ankle.
	var elbow: bool = s.def.limb == &"elbow_r"
	var eff := body[(P_ANKLE_L if kick else (P_EL_L if elbow else P_FIST_L)) + side * 3]
	var cs := strike_contact(s.def, body_lvl, wl, h, op, oyaw, opp.height_scale, opp.combat.guard, eff)
	# The strike layer (contact included) cross-fades in over STRIKE_XFADE from its start.
	cs *= _smooth(s.elapsed / STRIKE_XFADE)
	if not body_lvl and s.def.zone == &"head" and opp.combat.evade != &"":
		cs *= 1.0 - EvadeSystem.weight(opp.combat.evade_time)
	if cs == Vector3.ZERO:
		return
	var hip := Vector3(cs.x, 0.0, cs.z) * StrikeData.contact_hip(s.def)
	for k in COUNT:
		var w := 1.0
		if k == P_ANKLE_L or k == P_ANKLE_R or k == P_FIST_L or k == P_FIST_R:
			w = 0.0
		elif k == P_KNEE_L or k == P_KNEE_R or k == P_EL_L or k == P_EL_R:
			w = 0.5
		body[k] += hip * w
	if kick:
		if StrikeData.straight_kick(s.def):
			body[P_ANKLE_L + (1 - side) * 3] += hip
			body[P_KNEE_L + (1 - side) * 3] += hip * 0.5
		body[P_ANKLE_L + side * 3] += cs
		body[P_KNEE_L + side * 3] += cs * 0.5
	else:
		body[P_FIST_L + side * 3] += cs
		body[P_EL_L + side * 3] += cs * (1.0 if elbow else 0.5)


## Contact correction (model space of the striker, height scale 1 units) of a strike at
## extension weight `wl`: where the glove / foot surface first touches the opponent's target
## zone on its way to the key target, minus the key target, times `wl`, then backed out
## along the strike direction while still inside. ZERO when the path is clear.
## `op` / `oyaw` = opponent position / yaw in the striker's local frame (m), `oh` its height.
func strike_contact(def: Dictionary, body_lvl: bool, wl: float, h: float, op: Vector3, oyaw: float,
		oh: float, oguard: float, goal_pre := Vector3.INF) -> Vector3:
	_o_h = h
	_o[0] = HitDetection.local_to_world(op.x, op.z, oyaw, 0.0, HitDetection.HEAD_Y, HitDetection.HEAD_Z, oh) / h
	_o[1] = HitDetection.local_to_world(op.x, op.z, oyaw, 0.0, HitDetection.TORSO_Y0, 0.0, oh) / h
	_o[2] = HitDetection.local_to_world(op.x, op.z, oyaw, 0.0, HitDetection.TORSO_Y1, 0.0, oh) / h
	for s in 2:
		var lx := HitDetection.LEG_X if s == 0 else -HitDetection.LEG_X
		var lz := HitDetection.LEG_Z if s == 0 else -HitDetection.LEG_Z
		_o[3 + s * 2] = HitDetection.local_to_world(op.x, op.z, oyaw, lx, HitDetection.LEG_Y0, lz, oh) / h
		_o[4 + s * 2] = HitDetection.local_to_world(op.x, op.z, oyaw, lx, HitDetection.LEG_Y1, lz, oh) / h
	_o[7] = HitDetection.local_to_world(op.x, op.z, oyaw, 0.0, 1.6, 0.16, oh) / h
	_o_guard = oguard
	var kick: bool = def.kind == &"kick"
	var r := (0.075 if kick else 0.055) / h
	var fv: Vector3 = def.from
	var from := Vector3(fv.x / h, fv.y, fv.z / h)
	var tv: Vector3 = def.to
	if body_lvl:
		from.y += float(def.body_drop) * 0.5
		tv.y += float(def.body_drop)
	var tgt := Vector3(tv.x / h, tv.y, tv.z / h)
	var zone: StringName = &"body" if body_lvl else def.zone
	var centre: Vector3
	match zone:
		&"head":
			_c_mask = VOL_HEAD | VOL_GLOVES
			if def.path == &"uppercut":
				_c_mask |= VOL_TORSO
			centre = _o[0]
		&"legs":
			_c_mask = VOL_LEGS
			var lead := 0 if _seg_dist(tgt, _o[3], _o[4]) < _seg_dist(tgt, _o[5], _o[6]) else 1
			centre = _seg_point(tgt, _o[3 + lead * 2], _o[4 + lead * 2])
		_:
			_c_mask = VOL_TORSO
			centre = _seg_point(tgt, _o[1], _o[2])
	var end := tgt
	_c_dir = (tgt - from).normalized()
	if (centre - from).dot(_c_dir) < (tgt - from).length():
		end = centre
		_c_dir = (centre - from).normalized()
	var cs := Vector3.ZERO
	var cpt := Vector3.INF
	if _touch(from, r) <= 0.0:
		cpt = from
	else:
		var lo := 0.0
		var hi := -1.0
		for i in range(1, 13):
			var mm := i / 12.0
			if _touch(from.lerp(end, mm), r) <= 0.0:
				hi = mm
				break
			lo = mm
		if hi >= 0.0:
			for i in 14:
				var mm := (lo + hi) * 0.5
				if _touch(from.lerp(end, mm), r) > 0.0:
					lo = mm
				else:
					hi = mm
			cpt = from.lerp(end, lo)
	if cpt.is_finite():
		cs = (cpt - tgt) * wl
	# Back the goal out along the strike direction while it is still inside.
	var goal := (goal_pre if goal_pre.is_finite() else tgt) + cs
	var back := 0.0
	while back < 0.4 and _touch(goal - _c_dir * back, r) < 0.0:
		back += 0.01
	if back > 0.0:
		cs -= _c_dir * back
	return cs


func _touch(p: Vector3, r: float) -> float:
	var h := _o_h
	var d := INF
	if _c_mask & VOL_HEAD:
		d = p.distance_to(_o[0]) - HitDetection.HEAD_RADIUS / h
	if _c_mask & VOL_TORSO:
		d = minf(d, _seg_dist(p, _o[1], _o[2]) - HitDetection.TORSO_RADIUS / h)
	if _c_mask & VOL_LEGS:
		d = minf(d, _seg_dist(p, _o[3], _o[4]) - HitDetection.LEG_RADIUS / h)
		d = minf(d, _seg_dist(p, _o[5], _o[6]) - HitDetection.LEG_RADIUS / h)
	if _c_mask & VOL_GLOVES and _o_guard > 0.3:
		d = minf(d, p.distance_to(_o[7]) - 0.1 / h)
	return d - r


static func _seg_point(p: Vector3, a: Vector3, b: Vector3) -> Vector3:
	var ab := b - a
	var t := clampf((p - a).dot(ab) / maxf(ab.length_squared(), 1e-9), 0.0, 1.0)
	return a + ab * t


static func _seg_dist(p: Vector3, a: Vector3, b: Vector3) -> float:
	return p.distance_to(_seg_point(p, a, b))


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


## HitReactions' variant of the last hit, from simulation state only (same formula).
static func hit_var(s: FighterCombatState) -> int:
	var st := clampf(s.last_hit_strength, 0.0, 1.0)
	return posmod(s.last_hit_seq + int(st * 7.0) + (1 if clampf(s.last_hit_side, -1.0, 1.0) < 0.0 else 0), 3)
