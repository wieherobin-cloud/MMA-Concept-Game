class_name FighterAnimator
extends RefCounted
## Procedural fighter animation at render frequency, fed by interpolated simulation state
## (CombatAnimState) and the fighter-local ground velocity. Port of the prototype's
## AnimationController, in goal space (FighterPose) instead of joint angles:
##   1. Base: the archetype's guard stance (PoseLibrary.stance) + lean into the movement.
##   2. Strike layer: delta (key - stance) curves evaluated directly from strike time:
##      wind-up -> full extension exactly at the START of the active phase -> hold through
##      active -> optional re-chamber -> guard. Hooks/uppercuts/kicks bulge along an arc.
##      Strike start/change/cancel cross-fades over STRIKE_XFADE.
##   3. Block layer: high guard delta weighted by anim.block (damped while striking).
##   4. Locomotion: procedural shuffle step. Each foot is planted for half a cycle and moves
##      backwards at exactly the body speed (no skating), then swings forward with a lift.
##      Works for any direction (forward, back, lateral) because it is driven by the
##      fighter-local velocity vector.
##   5. Idle life: bounce, breathing, guard sway (damped while busy).
##   6. Hit reaction: additive head snap / body crunch / knee buckle / guard jolt with a fast
##      attack and smooth decay.
##   7. Damage states (Phase 3): rocked wobble + drooping guard + stumble steps, body-hurt
##      doubled-over crouch, limp (asymmetric gait, weight off the hurt leg), celebration.
##   8. Down states: falls, lying, KO and get-up REPLACE the pose (DownPoses) and set the
##      root transform of the model (`root_xf`); hand/foot goals are kept above the mat and
##      the root is lifted so no joint goes through the floor.
##   9. Grappling (Phase 5): clinch, takedowns, ground positions, ground strikes, the choke
##      and the standing grapple actions (GrapplePoses). The grapple key pose replaces the
##      pose; the live standing layers (idle, block, hit, damage = standing - stance) are
##      added back with GrapplePoses.live (1 standing, 0 on the ground), the ground layers
##      with 1 - live. Changes of grapple state / role / action, and leaving a standing
##      grapple, get a short dead blend from the last rendered pose.
## No allocations in update().

const STRIKE_XFADE := 0.08
const HIT_ATTACK := 0.05
const HIT_END := 0.5
## Dead blend after a grapple state / role / action change and when leaving the grapple (s).
const GRAPPLE_FIX_TIME := 0.2

var rig: FighterRig
var lib: PoseLibrary
var pose := FighterPose.new()
## When false, idle motion (bounce, sway, breathing) is disabled (deterministic tests).
var idle_enabled := true
## Model root transform in body space (height scale 1): falls, lying, celebration turn.
var root_xf := Transform3D.IDENTITY
var downs := DownPoses.new()
var grapples := GrapplePoses.new()
## Dead blend on grapple changes (tests switch it off to check the contract blends alone).
var grapple_dead_blend := true
## Lowest joint height (minus its body-part radius) of the last frame, for tests.
var floor_clearance := 0.0

var _strike_out := FighterPose.new()
var _strike_from := FighterPose.new()
var _height := 1.0
var _time := 0.0
var _phase := 0.0
var _gait_w := 0.0
var _dir := Vector3(0, 0, 1)
var _lean := Vector2.ZERO
var _step_len := 0.3
var _last_strike: StringName = &""
var _last_body := false
var _last_time := 0.0
var _xfade := STRIKE_XFADE
var _strike_env := 0.0
var _kick_env := 0.0
var _bounce_amp := 0.0
var _bounce_hz := 1.0
## Bounce on the balls of the feet: heel lift scale (style), tempo drift, ankle-to-ball
## distance and height of each foot (rest).
var _heels := 0.0
var _bounce_jitter := 1.6
var _ball_len: Array[float] = [0.13, 0.13]
var _ball_h: Array[float] = [-0.06, -0.06]
const HEEL_BASE := 0.012
const HEEL_BOUNCE := 0.02
var _standing := FighterPose.new()
var _limp := 0.0
var _limp_leg := 0
## Celebration clock, variant (see _celebrate) and kneeling pose.
## -1: chosen when the celebration starts; 0 / 1 forces a variant.
var celebrate_variant := -1
const CEL_SEG := 3.0
const CEL_KNEEL_CYCLE := 5.5
var _cel_t := 0.0
var _cel_var := 0
var _cel_k := FighterPose.new()
## Loser after the fight (see _lost): own clock and eased weight.
const LOST_DELAY := 0.8
const LOST_RAMP := 1.4
var _lost_t := 0.0
# Grapple bookkeeping (dead blend on changes, "was lying when the grapple started").
var _g_on := false
var _g_state: StringName = &""
var _g_role: StringName = &""
var _g_action: StringName = &""
var _g_last := FighterPose.new()
var _g_last_root := Transform3D.IDENTITY
## Fighter node (body units) at the last grapple frame, and the dead blend's start root in
## the world: when GrappleSystem moves the node at a state change (takedown landing in side
## control: 0.12 m and 14 deg in one frame) the blend starts from where the body really was.
var _g_last_node := Transform3D.IDENTITY
var _g_fix_world := Transform3D.IDENTITY
var _g_node := Transform3D.IDENTITY
var _g_fix := FighterPose.new()
var _g_fix_root := Transform3D.IDENTITY
var _g_fix_t := 1.0
var _g_last_live := 1.0
var _was_down := false
## Down episode: began with a fall (Death01 allowed), and the crossfade from the last grapple
## pose when it began lying (ground TKO).
const DOWN_XFADE := 0.6
var _dn_fell := true
var _dn_x := DOWN_XFADE
var _dn_from := FighterPose.new()
var _dn_from_world := Transform3D.IDENTITY
var _from_down := false
# Damage-state weights after a critically damped follow (x = value, y = velocity), so the
# rocked / doubled-over / limp layers ease in and out instead of switching in one frame,
# and fade into a fall instead of vanishing on its first frame.
var _rocked_s := Vector2.ZERO
var _body_s := Vector2.ZERO
var _limp_s := Vector2.ZERO
# Hit layer of this frame (delta pose); _hit_last_age detects a new hit (stagger start).
## Hit reactions (head / body / legs / blocked, body hurt and stun): scripts/animation/hit_reactions.gd.
var hit_reactions := HitReactions.new()
var _hit_d := FighterPose.new()
var _hit_prev := FighterPose.new()
var _hit_last_age := INF
# Strike channel groups: 1 = moves with the striking limb, 0 = moves with the torso.
var _mask_punch := PackedByteArray()
var _mask_kick: Array[PackedByteArray] = [PackedByteArray(), PackedByteArray()]
# Contact: scratch opponent volumes in this fighter's model space.
var _o_head := Vector3.ZERO
var _o_torso_a := Vector3.ZERO
var _o_torso_b := Vector3.ZERO
var _o_leg_a: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _o_leg_b: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _o_gloves := Vector3.ZERO
var _o_guard := 0.0
## Last visual contact correction of the strike effector (model space, for tests).
var contact_shift := Vector3.ZERO
var _c_dir := Vector3.FORWARD
var _c_mask := 0
# Secondary motion: spring-filtered torso / head channels (x = filtered value, v = velocity).
var secondary_enabled := true
var _sec_x := PackedVector3Array()
var _sec_v := PackedVector3Array()
var _sec_init := false
# 1 while a strike runs (the strike keys own the torso), then fades out over ~0.1 s.
var _strike_hold := 0.0
# Idle noise (layered simplex noise, seeded per fighter).
var _noise := FastNoiseLite.new()
## Hybrid clip layer (UAL1 clips in goal space, docs/ual1_hybrid_plan.md), baked on first
## use. `clip_ko_enabled`: Death01 as the KO fall (on: knees fold and the body collapses
## instead of tipping over like a plank, see build/loops/compare_before_clips_ko.png).
## `clip_layer_enabled`: also hit recoil detail and idle torso micro-motion (off: no visible
## gain over the procedural layers in the loops).
var clip_ko_enabled := true
var clip_layer_enabled := false
## UAL2 (docs/ual2_clips.md). `clip_getup_enabled`: LayToIdle as the get-up from the back
## (not after a KO); off by default, the hand-made get-up (DownPoses) measures better (max
## step 0.071 vs 0.104 m/frame, ends exactly on the stance). `clip_stagger_enabled`:
## Idle_Shield_Break on heavy unblocked head hits (strength >= STAGGER_MIN) and on the rocked
## onset (torso and neck only).
var clip_getup_enabled := false
var clip_stagger_enabled := false
## Kicking foot at contact (see _build_strike): extra pitch (pointed) and twist about the shin.
## Measured at contact (striker): shin-foot angle 26 -> 40 deg (anatomical pointed foot), body
## kick toes level (y 0.20 -> 0.00) with the instep facing the direction of travel.
var kick_plantar := -0.25
var kick_turn := 0.5
## Head kick: the shin rises steeply into the target, so the foot needs more twist for
## level toes (with the knee turned over flat, pose_library _build_kick): toes y +0.48 ->
## +0.05 at contact, ankle path unchanged.
var kick_turn_head := 1.0
var clips := ClipLayer.new()
var _clip_tried := false
var _ko_t := 0.0
## Clip KO -> DownPoses coming-round crossfade (s) and the DownPoses pose evaluated alongside.
## 1 s rather than 0.6: the clip's arms lie far from DownPoses' (0.6 s: 0.072 m/frame).
const KO_COME_XFADE := 1.0
var _ko_d := FighterPose.new()


func setup(r: FighterRig, library: PoseLibrary, height_scale: float, time_seed: float) -> void:
	rig = r
	lib = library
	_height = height_scale
	_time = time_seed
	_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise.frequency = 1.0
	_noise.seed = int(time_seed * 1000.0) + 17
	_bounce_amp = float(lib.style.bounce)
	_bounce_hz = float(lib.style.bounce_hz)
	_heels = float(lib.style.get("heels", 0.0))
	_bounce_jitter = float(lib.style.get("jitter", 1.6))
	for s in 2:
		var bo: Vector3 = rig.rest_g[rig.b_ball[s]].origin - rig.rest_g[rig.b_foot[s]].origin
		_ball_len[s] = maxf(Vector2(bo.x, bo.z).length(), 0.05)
		_ball_h[s] = bo.y
	downs.build(lib)
	grapples.build(lib, downs)
	hit_reactions.setup(lib)
	pose.assign(lib.stance)
	_mask_punch.resize(FighterPose.COUNT)
	for s in 2:
		_mask_kick[s] = PackedByteArray()
		_mask_kick[s].resize(FighterPose.COUNT)
		_mask_kick[s][FighterPose.FOOT_L + s] = 1
		_mask_kick[s][FighterPose.KNEE_L + s] = 1
		_mask_kick[s][FighterPose.FOOT_L_ROT + s] = 1
		_mask_kick[s][FighterPose.MISC] = 1
	for ch: int in [FighterPose.HAND_L, FighterPose.HAND_R, FighterPose.ELBOW_L, FighterPose.ELBOW_R,
			FighterPose.WRIST_L, FighterPose.WRIST_R]:
		_mask_punch[ch] = 1
	_sec_x.resize(FighterPose.COUNT)
	_sec_v.resize(FighterPose.COUNT)
	_sec_init = false


static func _smooth(x: float) -> float:
	if x <= 0.0:
		return 0.0
	if x >= 1.0:
		return 1.0
	return x * x * (3.0 - 2.0 * x)


## Critically damped follow of a 0..1 weight (s.x = value, s.y = velocity): no velocity jump
## when the target switches. Onset ~0.3 s, release ~0.35 s, `slow` (falling / down) ~0.5 s.
## One exact step per frame (closed form, target held over the frame).
static func _follow(s: Vector2, target: float, dt: float, slow: bool) -> Vector2:
	var w := 6.0 if slow else (11.0 if target > s.x else 9.0)
	var a := s.x - target
	var b := s.y + w * a
	var e := exp(-w * dt)
	return Vector2(target + (a + b * dt) * e, (s.y - w * b * dt) * e)


## Secondary-motion springs: torso and head channels only (hands and feet are absolute IK
## goals and stay exact). Frequency (Hz) and damping ratio per channel.
## A clean hit drives the head and trunk springs harder for HIT_SNAP_TIME s (x HIT_SNAP), so
## they do not swallow the impact.
const HIT_SNAP := 2.6
const HIT_SNAP_TIME := 0.14
const SEC_CHANNELS: Array[int] = [FighterPose.ADD_HIP_POS, FighterPose.ADD_SPINE_ROT, FighterPose.ADD_HIP_ROT,
		FighterPose.NECK_ROT, FighterPose.SPINE_ROT, FighterPose.HIP_ROT, FighterPose.CLAV_L, FighterPose.CLAV_R]
const SEC_HZ: Array[float] = [4.5, 4.5, 4.5, 5.0, 7.0, 7.0, 6.0, 6.0]
const SEC_ZETA: Array[float] = [0.5, 0.5, 0.5, 0.55, 0.7, 0.7, 0.6, 0.6]
## Channels the strike keys own (filtered only outside strikes).
const SEC_STRIKE_OWNED: Array[bool] = [false, false, false, false, true, true, true, true]


## Secondary motion: spring-filters the torso / head channels of the standing pose. The
## main torso rotation is only filtered outside strikes (strike keys must land exactly).
## Each spring advances by one exact under-damped step per frame (closed form).
func _secondary(dt: float, p: FighterPose) -> void:
	if not secondary_enabled:
		return
	if not _sec_init:
		_sec_init = true
		for i in FighterPose.COUNT:
			_sec_x[i] = p.v[i]
			_sec_v[i] = Vector3.ZERO
	var snap := lerpf(HIT_SNAP, 1.0, _smooth((_hit_last_age - 0.08) / (HIT_SNAP_TIME - 0.08))) if _hit_snap else 1.0
	for k in SEC_CHANNELS.size():
		var i := SEC_CHANNELS[k]
		var w := TAU * SEC_HZ[k] * snap
		var z := SEC_ZETA[k]
		var wd := w * sqrt(1.0 - z * z)
		var e := exp(-z * w * dt)
		var c := cos(wd * dt)
		var sn := sin(wd * dt)
		var target: Vector3 = p.v[i]
		var a: Vector3 = _sec_x[i] - target
		var v: Vector3 = _sec_v[i]
		var b := (v + a * (z * w)) / wd
		var x := target + (a * c + b * sn) * e
		_sec_v[i] = ((-z * w) * a + wd * b) * (c * e) + ((-z * w) * b - wd * a) * (sn * e)
		_sec_x[i] = x
		var fw := 1.0 - _strike_hold if SEC_STRIKE_OWNED[k] else 1.0
		p.v[i] = target.lerp(x, fw)


## Head movement (EvadeSystem): additive hip shift and trunk bend per kind, on the clock of the
## simulation so the drawn head is where the hurt volumes are (test_evade measures it). Runs
## after the secondary springs, which would lag behind the volumes.
const EVADE_HIP := {
	&"slip_l": Vector3(0.12, -0.05, 0.02), &"slip_r": Vector3(-0.12, -0.05, 0.02),
	&"duck": Vector3(0.0, -0.33, -0.02), &"lean": Vector3(0.0, -0.06, -0.16),
}
## In the pelvis frame, which the bladed stance turns: a straight bend needs pitch and roll.
const EVADE_SPINE := {
	&"slip_l": Vector3(-0.28, -0.12, -0.48), &"slip_r": Vector3(0.33, 0.12, 0.44),
	&"duck": Vector3(0.27, 0.0, -0.19), &"lean": Vector3(-0.41, 0.0, 0.30),
}
var _hit_snap := false
var _ev_hip := Vector3.ZERO
var _ev_spine := Vector3.ZERO


func _evade(dt: float, p: FighterPose, a: CombatAnimState) -> void:
	if a != null and a.evade != &"" and a.grapple == &"" and a.down_state == &"":
		var w := EvadeSystem.weight(a.evade_time)
		_ev_hip = EVADE_HIP[a.evade] * w
		_ev_spine = EVADE_SPINE[a.evade] * w
	elif _ev_hip != Vector3.ZERO:
		# Cut short (a shot, a knockdown): ease out.
		var k := exp(-14.0 * dt)
		_ev_hip = _ev_hip * k if _ev_hip.length_squared() > 1e-6 else Vector3.ZERO
		_ev_spine *= k
	else:
		return
	p.v[FighterPose.ADD_HIP_POS] += _ev_hip
	p.v[FighterPose.ADD_SPINE_ROT] += _ev_spine


func update(dt: float, loco_forward: float, loco_right: float, anim: CombatAnimState) -> void:
	_time += dt
	if _clips_wanted() and not _clip_tried:
		_clip_tried = true
		clips.setup(rig)
	if _time > 10000.0:
		_time -= 10000.0
	# Fighter-local velocity -> model space (x = left = -right).
	var vel := Vector3(-loco_right, 0.0, loco_forward) / _height
	_loco_vel = vel
	if anim != null:
		_yaw_now = anim.self_yaw
		_g_node = Transform3D(Basis(Vector3.UP, anim.self_yaw), anim.self_pos / _height)
	var speed := vel.length()
	var k_move := 1.0 - exp(-10.0 * dt)
	_gait_w += (clampf(speed / 0.25, 0.0, 1.0) - _gait_w) * k_move
	if speed > 0.05:
		# Turn the stride direction on the ground circle (a plain lerp between opposite
		# directions never crosses over: walking backwards kept the forward gait).
		var cur := atan2(_dir.x, _dir.z)
		var want := atan2(vel.x, vel.z)
		cur += wrapf(want - cur, -PI, PI) * (1.0 - exp(-14.0 * dt))
		_dir = Vector3(sin(cur), 0.0, cos(cur))
	_lean += (Vector2(clampf(loco_forward / 3.0, -1, 1), clampf(loco_right / 3.0, -1, 1)) - _lean) * k_move

	var striking := anim != null and anim.strike != &""
	# Leaping strikes take the legs like a kick.
	var kicking: bool = striking and (StrikeData.STRIKES[anim.strike].kind == &"kick" or bool(StrikeData.STRIKES[anim.strike].get("airborne", false)))
	var ke := 1.0 - exp(-20.0 * dt)
	_strike_env += ((1.0 if striking else 0.0) - _strike_env) * ke
	_kick_env += ((1.0 if kicking else 0.0) - _kick_env) * ke
	_strike_hold = 1.0 if striking else _strike_hold * exp(-dt / 0.1)
	var block := clampf(anim.block, 0.0, 1.0) if anim != null else 0.0

	# 1. Base stance + lean.
	var p := pose
	p.assign(lib.stance)
	p.v[FighterPose.SPINE_ROT] += Vector3(_lean.x * 0.09, 0.0, _lean.y * 0.07)
	p.v[FighterPose.HIP_POS] += Vector3(0.0, -absf(_lean.x) * 0.015, 0.0)

	# 2. Strike layer.
	_strike_home[0] = Vector3.ZERO
	_strike_home[1] = Vector3.ZERO
	_strike_step_t = -1.0
	_build_strike(dt, anim)
	p.add_scaled(_strike_out, 1.0)

	# 3. Block.
	var bw := block * (1.0 - _strike_env)
	if bw > 0.001:
		p.add_delta(lib.stance, lib.block, bw)

	# Damage-state weights: eased in and out (no one-frame switches). While down they fade
	# slowly, so a fall starts from the pose the fighter really had (rocked, doubled over).
	var down := anim != null and anim.down_state != &""
	_rocked_s = _follow(_rocked_s, 0.0 if (anim == null or down) else clampf(anim.rocked, 0.0, 1.0), dt, down)
	_body_s = _follow(_body_s, 0.0 if (anim == null or down) else clampf(anim.body_hurt, 0.0, 1.0), dt, down)
	_limp_s = _follow(_limp_s, 0.0 if anim == null else clampf(anim.limp, 0.0, 1.0), dt, false)

	# 4. Locomotion (limp: asymmetric gait).
	_limp = clampf(_limp_s.x, 0.0, 1.0)
	if anim != null:
		_limp_leg = anim.limp_leg
	_locomotion(dt, speed, p)

	# 5. Idle.
	if idle_enabled:
		_idle(p, 1.0 - maxf(_strike_env, block) * 0.9)

	# 6. Hit reaction.
	_hit(dt, p, anim)
	# Blocked hits: HitReactions._blocked_reaction (the old _block_absorb layer is unused).

	# 7. Damage states and celebration.
	root_xf = Transform3D.IDENTITY
	if anim != null:
		_damage(p, anim)
		_celebrate(dt, p, anim)
		if anim.grapple == &"" and anim.down_state == &"" and not GrapplePoses.is_free_action(anim.grapple_action):
			_lost(dt, p, anim, false)

	# Secondary motion: the torso and head follow their targets through springs (lag,
	# overshoot, settle), so hits recoil and stance changes carry weight.
	_secondary(dt, p)
	_evade(dt, p, anim)

	# 8. Down states replace the pose.
	if anim != null and anim.down_state != &"":
		if not _was_down:
			# New down episode. Only one that starts with a fall gets the Death01 collapse;
			# one that starts lying (a ground TKO from a grapple state) is DownPoses' grounded
			# variant, crossfaded from the last grapple pose (world root kept).
			_dn_fell = anim.down_state == &"falling"
			_dn_x = 0.0 if (_g_on and not _dn_fell) else DOWN_XFADE
			if _dn_x < DOWN_XFADE:
				_dn_from.assign(_g_last)
				_dn_from_world = _g_last_node * _g_last_root
		_g_on = false
		_g_fix_t = GRAPPLE_FIX_TIME
		_was_down = true
		_standing.assign(p)
		if (clip_layer_enabled or clip_ko_enabled) and clips.ready and anim.ko and anim.fall_kind != &"front" \
				and _dn_fell:
			# KO: Death01 (buckling knees, collapse with weight), then lying as the clip ends.
			var falling := anim.down_state == &"falling"
			if falling:
				_ko_t = maxf(anim.down_time, 0.0)
			else:
				_ko_t += dt
			var u := clampf(_ko_t / DownPoses.FALL_TIME, 0.0, 1.0)
			clips.ko_fall(u, _ko_t, _standing, p)
			root_xf = Transform3D.IDENTITY
			if not falling:
				downs._down_life(anim, p, _time, maxf(anim.down_time, 0.0))
			# DownPoses runs alongside (its latch follows the same fall); once the fighter
			# comes round (COME_AT after the landing) its pose takes over from the clip
			# with a KO_COME_XFADE crossfade (Death01 has no coming-round).
			var root_d := downs.evaluate(anim, _standing, _ko_d, _time)
			var come := downs.fall_length() + DownPoses.COME_AT - DamageSystem.FALL_TIME
			if not falling and anim.down_time >= come:
				var w := _smooth(clampf((anim.down_time - come) / KO_COME_XFADE, 0.0, 1.0))
				for i in FighterPose.COUNT:
					p.v[i] = p.v[i].lerp(_ko_d.v[i], w)
				root_xf = Transform3D.IDENTITY.interpolate_with(root_d, w)
		elif clip_getup_enabled and clips.ready2 and not anim.ko and anim.fall_kind == &"back" \
				and anim.down_state == &"getting_up":
			root_xf = _clip_getup(anim, p)
		else:
			root_xf = downs.evaluate(anim, _standing, p, _time)
			if _dn_x < DOWN_XFADE:
				var w := _smooth(_dn_x / DOWN_XFADE)
				_blend_from(_dn_from, p, w)
				root_xf = GrapplePoses.blend_xf(_g_node.affine_inverse() * _dn_from_world, root_xf, w)
				_dn_x += dt
		_keep_goals_above_floor(p)
		rig.floor_on = true
		rig.floor_plane = Plane(root_xf.basis.transposed() * Vector3.UP, -root_xf.origin.y)
		rig.apply(p)
		rig.floor_on = false
		_lift_root()
		_keep_in_cage(anim)
		return

	# 9. Grappling replaces the pose (standing layers added back by weight).
	var g_on := anim != null and (anim.grapple != &"" or GrapplePoses.is_free_action(anim.grapple_action))
	var low := false
	if g_on:
		_grapple(dt, p, anim)
		_lost(dt, p, anim, true)
		low = true
	else:
		if _g_on:
			# Leaving a standing grapple (clinch break, end of a shoot / sprawl): fade out.
			# Leaving a ground state without a stand-up (fight reset) snaps.
			if _g_last_live > 0.5:
				_start_fix(p)
			else:
				_g_fix_t = GRAPPLE_FIX_TIME
			_g_on = false
		_was_down = false
		_from_down = false
		if _g_fix_t < GRAPPLE_FIX_TIME:
			_apply_fix(dt, p)
			low = true
	if low:
		_keep_goals_above_floor(p)
		rig.floor_on = true
		rig.floor_plane = Plane(root_xf.basis.transposed() * Vector3.UP, -root_xf.origin.y)
		rig.apply(p)
		rig.floor_on = false
		_lift_root()
	else:
		_keep_feet_in_reach(p)
		rig.apply(p)
		floor_clearance = 1.0


## Grapple pose: key pose from GrapplePoses + live standing layers + ground layers + the
## dead blend after state / role / action changes.
func _grapple(dt: float, p: FighterPose, a: CombatAnimState) -> void:
	if not _g_on and _was_down:
		_from_down = true
	if a.grapple == &"":
		_from_down = false
	var changed := a.grapple != _g_state or a.grapple_role != _g_role or a.grapple_action != _g_action
	_standing.assign(p)
	root_xf = grapples.evaluate(a, p, _time, _from_down)
	var lw := grapples.live
	if lw > 0.0:
		p.add_delta(lib.stance, _standing, lw)
	grapples.ground_layers(a, p, 1.0 - lw, _time, dt)
	_cover(dt, p, a)
	if changed and _g_on:
		_start_fix(p)
	_g_on = true
	_was_down = false
	_g_state = a.grapple
	_g_role = a.grapple_role
	_g_action = a.grapple_action
	_g_last_live = lw
	_apply_fix(dt, p)
	_g_last.assign(p)
	_g_last_root = root_xf
	_g_last_node = _g_node


## Starts a dead blend from the last rendered grapple pose to the new pose `p`.
func _start_fix(p: FighterPose) -> void:
	if not grapple_dead_blend:
		_g_fix_t = GRAPPLE_FIX_TIME
		return
	_g_fix.diff(_g_last, p)
	_g_fix_root = _g_last_root
	_g_fix_world = _g_last_node * _g_last_root
	_g_fix_t = 0.0


func _apply_fix(dt: float, p: FighterPose) -> void:
	if _g_fix_t >= GRAPPLE_FIX_TIME:
		return
	var w := _smooth(_g_fix_t / GRAPPLE_FIX_TIME)
	p.add_scaled(_g_fix, 1.0 - w)
	# Start root re-expressed relative to the node as it is now.
	_g_fix_root = _g_node.affine_inverse() * _g_fix_world
	root_xf = GrapplePoses.blend_xf(_g_fix_root, root_xf, w)
	_g_fix_t += dt


## MMA footwork: step-drag. The foot on the side of the travel direction steps first
## (forward: lead foot, backward: rear foot, sideways: the outside foot), the other foot
## follows right after it lands and restores the stance; between the steps both feet are
## planted. Planted feet are pinned to the world: they move exactly against the body's
## velocity and turn with the fighter's yaw (pivot), so they never slide; a foot whose
## position or angle has drifted too far takes a step. When the fighter stops, a recovery
## step (bigger error first) brings both feet back to the stance. Feet never cross: both
## take the same step, the leader first, and lateral steps are shorter.
const STEP_TIME := 0.15
const STEP_DRAG_DELAY := 0.02
const PIVOT_STEP := 0.45
## A planted foot further than this from its stance spot must step (leg reach).
const REACH_STEP := 0.35
var _step_time := STEP_TIME
var _fo: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _f_yaw: Array[float] = [0.0, 0.0]
var _f_u: Array[float] = [-1.0, -1.0]
var _f_from: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _f_yaw_from: Array[float] = [0.0, 0.0]
var _f_home: Array[bool] = [false, false]
var _f_disp: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
## Stance spot shift of each foot asked by a punch (its reach-assist step), and the shift
## the last strike step went to.
var _strike_home: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _sh_land: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
## Step time of a strike step (lands by contact) and the second foot of a strike step
## (drags in once the first is DRAG_AT through its swing).
var _strike_step_t := -1.0
var _strike_drag := -1
## Per step: spot shift captured at lift-off, frames done / total (a step lasts a whole
## number of frames, so touchdown lands exactly on its planned world spot).
var _f_sh: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
## Step clock: elapsed and total swing time (s). The total is a whole number of frames at
## the lift-off dt (no partial last frame at a steady rate); progress runs on real time, so
## a short or time-scaled frame at lift-off (hit-stop, slow motion) cannot stretch a step.
var _f_e: Array[float] = [0.0, 0.0]
var _f_T: Array[float] = [1.0, 1.0]
var _f_to: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
## Strike shift each foot's current spot carries (blends from the old to the new one
## during a step); the hips' support centre leaves it out (the strike keys move the hips).
var _f_sh_from: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _sp: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
## Leader swing progress at which the follower lifts.
const DRAG_AT := 0.25
## Double support between step-drag cycles (s) and where the leader goes again (fraction
## of the half stride still ahead of the stance spot).
const STEP_GAP := 0.05
const LEAD_TRIGGER := 0.2
var _loco_dt := 1.0 / 60.0
var _drag := -1
var _drag_t := 0.0
var _land := 0.0
var _mid_s := Vector3.ZERO
var _loco_vel := Vector3.ZERO
var _yaw_prev := INF
var _yaw_now := 0.0


func _locomotion(dt: float, speed: float, p: FighterPose) -> void:
	var vel := _loco_vel
	_loco_dt = maxf(dt, 1e-4)
	# Kicks take the legs (the kick keys move the feet and return them to the stance).
	var free := 1.0 - _kick_env
	# Yaw since the last frame: planted feet stay where they are in the world (pivot).
	var dyaw := 0.0
	if _yaw_prev != INF:
		dyaw = wrapf(_yaw_now - _yaw_prev, -PI, PI)
	_yaw_prev = _yaw_now
	if absf(dyaw) > 0.6:
		# Teleport / reset: start from the stance.
		dyaw = 0.0
		for s in 2:
			_fo[s] = Vector3.ZERO
			_f_yaw[s] = 0.0
			_f_u[s] = -1.0
		_drag = -1
	var turn := Basis(Vector3.UP, -dyaw)
	var dirn := vel.normalized() if speed > 0.05 else Vector3.ZERO
	# Step: half a stride each side of the stance spot; shorter sideways.
	# Step time shortens with speed; the stride is long enough that one leader + follower
	# pair (plus a short double support) covers the distance the body travels meanwhile.
	var lat := absf(dirn.x)
	_step_time = clampf(0.16 - 0.04 * speed, 0.09, 0.16)
	# Step-drag cadence: the follower lifts at DRAG_AT of the leader's swing and the leader
	# goes again soon after it lands, so one cycle is ~(1 + DRAG_AT) step times plus a short
	# double support. Short strides at a high cadence keep the stance length (no lunge).
	var half := clampf(0.5 * speed * ((1.0 + DRAG_AT) * _step_time + STEP_GAP), 0.06, 0.15 - 0.03 * lat)
	var lead_s := 0
	if speed > 0.05:
		var sl: Vector3 = lib.stance.v[FighterPose.FOOT_L] - lib.stance.v[FighterPose.FOOT_R]
		lead_s = 0 if dirn.dot(Vector3(sl.x, 0.0, sl.z)) >= 0.0 else 1
	var swinging := _f_u[0] >= 0.0 or _f_u[1] >= 0.0
	for s in 2:
		var home: Vector3 = lib.stance.v[FighterPose.FOOT_L + s]
		home.y = 0.0
		if _f_u[s] < 0.0:
			# Planted: pinned to the mat.
			_fo[s] = turn * (home + _fo[s]) - home - vel * dt
			_f_yaw[s] -= dyaw
			if free < 0.5:
				_fo[s] *= 1.0 - minf(1.0, 12.0 * dt)
				_f_yaw[s] *= 1.0 - minf(1.0, 12.0 * dt)
	# Start steps. Errors are measured from each foot's spot: the stance spot shifted by a
	# punch's step (_strike_home).
	var sh := _strike_home
	var strike_step := false
	if free > 0.5:
		# A punch moved a foot's spot (step-in jab, cross pivot): that foot steps there now
		# (timed to land by contact), and back in the recovery. The second foot drags in
		# behind the first.
		var want := [false, false]
		for s in 2:
			want[s] = (sh[s] - _sh_land[s]).length() > 0.03
		if _strike_drag >= 0:
			var o := 1 - _strike_drag
			if _f_u[_strike_drag] < 0.0 and (_f_u[o] < 0.0 or _f_u[o] >= DRAG_AT):
				if want[_strike_drag]:
					_sh_land[_strike_drag] = sh[_strike_drag]
					_start_step(_strike_drag, false, _strike_step_t)
				_strike_drag = -1
			strike_step = true
		elif not swinging and (want[0] or want[1]):
			# The lead foot (larger shift) first.
			var s := 0 if (want[0] and (not want[1] or sh[0].length() - _sh_land[0].length() >= sh[1].length() - _sh_land[1].length())) else 1
			_sh_land[s] = sh[s]
			_start_step(s, false, _strike_step_t)
			if want[1 - s]:
				_strike_drag = 1 - s
			_drag = -1
			strike_step = true
		swinging = _f_u[0] >= 0.0 or _f_u[1] >= 0.0
	# The follower (drag) lifts when the leader is DRAG_AT through its swing: overlapping
	# steps keep the stance length nearly constant.
	if _drag >= 0 and free > 0.5 and _f_u[_drag] < 0.0:
		var lo := 1 - _drag
		if _f_u[lo] < 0.0 or _f_u[lo] >= DRAG_AT:
			_start_step(_drag, speed > 0.05)
			_drag = -1
		swinging = true
	if free > 0.5 and not swinging and not strike_step and _drag < 0:
		if speed > 0.05:
			# The leader steps when it has fallen half a stride behind or drifted sideways;
			# the follower when it is far behind on its own (after a change of direction).
			for k in 2:
				var s := lead_s if k == 0 else 1 - lead_s
				var es := _fo[s] - sh[s]
				var along := es.dot(dirn)
				var off := (es - dirn * along).length()
				var limit := -half * LEAD_TRIGGER if k == 0 else half * 1.6
				if along < -limit or off > half * 1.2 or absf(_f_yaw[s]) > PIVOT_STEP \
						or es.length() > REACH_STEP - 0.07 * lat:
					_start_step(s, true)
					if k == 0:
						_drag = 1 - s
						_drag_t = 0.0
					break
		else:
			# Recovery: the foot furthest from its stance spot steps home first.
			var e0 := (_fo[0] - sh[0]).length() + absf(_f_yaw[0]) * 0.1
			var e1 := (_fo[1] - sh[1]).length() + absf(_f_yaw[1]) * 0.1
			var s := 0 if e0 >= e1 else 1
			if maxf(e0, e1) > 0.03:
				_start_step(s, false)
				if minf(e0, e1) > 0.03:
					_drag = 1 - s
					_drag_t = 0.0
	# Swing.
	var lift_h := 0.022 + 0.012 * minf(speed, 3.0)
	for s in 2:
		var lift := 0.0
		if _f_u[s] >= 0.0:
			_f_e[s] += dt
			_f_u[s] = _f_e[s] / _f_T[s] if _f_T[s] - _f_e[s] > 1e-5 else 1.0
			var u := minf(_f_u[s], 1.0)
			var t_left := maxf(_f_T[s] - _f_e[s], 0.0)
			var to := _f_sh[s]
			if not _f_home[s]:
				var o := 1 - s
				if s != lead_s and _f_u[o] < 0.0:
					# Follower, leader down: lands where the stance is restored next to it.
					to = _fo[o] - _f_sh[o] + _f_sh[s] - vel * t_left
				elif s != lead_s and not _f_home[o]:
					# Follower, leader still in the air: next to where it will land.
					var t_left_o := maxf(_f_T[o] - _f_e[o], 0.0)
					to = _f_to[o] - _f_sh[o] + _f_sh[s] - vel * maxf(t_left - t_left_o, 0.0)
				else:
					to = dirn * half + _f_sh[s]
			# The swing is planned in the world (relative to the lift-off point): smootherstep,
			# so the foot leaves and settles onto the mat at zero world speed and acceleration.
			# _f_disp = body travel since lift-off; at touchdown it will be d_land.
			var su := _smooth(u)
			_f_disp[s] += vel * dt
			_f_to[s] = to
			var d_land := _f_disp[s] + vel * t_left
			# Time warp: the travel is mostly done early and the foot settles (the frame
			# before touchdown is within a few mm of the spot).
			var uw := 1.0 - pow(1.0 - u, 1.4)
			var ss := uw * uw * uw * (uw * (uw * 6.0 - 15.0) + 10.0)
			_fo[s] = _f_from[s] - _f_disp[s] + (to - _f_from[s] + d_land) * ss
			_sp[s] = _f_sh_from[s].lerp(_f_sh[s], ss)
			_f_yaw[s] = lerpf(_f_yaw_from[s], 0.0, su)
			lift = sin(PI * u) * lift_h
			if _f_u[s] >= 1.0:
				_f_u[s] = -1.0
				_land = 1.0
		if _f_u[s] < 0.0:
			_sp[s] = _f_sh[s]
		var ch := FighterPose.FOOT_L + s
		p.v[ch] += (_fo[s] + Vector3(0.0, lift, 0.0)) * free
		p.v[FighterPose.FOOT_L_ROT + s] += Vector3(0.0, _f_yaw[s] * free, 0.0)
	# Hips ride over the feet: the weight goes onto the stepping side, the pelvis dips when
	# a foot lands and turns a little with the feet's pivot.
	# Support centre: a swinging foot carries little weight, so the hips move over the
	# planted one (keeps it in reach and reads as a weight transfer).
	var sw0 := 0.15 if _f_u[0] >= 0.0 else 1.0
	var sw1 := 0.15 if _f_u[1] >= 0.0 else 1.0
	var mid := ((_fo[0] - _sp[0]) * sw0 + (_fo[1] - _sp[1]) * sw1) / (sw0 + sw1)
	_mid_s = _mid_s.lerp(mid, 1.0 - exp(-18.0 * dt))
	mid = _mid_s
	p.v[FighterPose.ADD_HIP_POS] += Vector3(mid.x * 0.6, -0.014 * _land, mid.z * 0.6) * free
	p.v[FighterPose.ADD_HIP_ROT] += Vector3(0.0, (_f_yaw[0] + _f_yaw[1]) * 0.35 * free, 0.0)
	p.v[FighterPose.ADD_SPINE_ROT] += Vector3(0.0, -(_f_yaw[0] + _f_yaw[1]) * 0.15 * free, 0.0)
	_land *= exp(-dt / 0.09)


## Planted feet out of leg reach (long stride, lunge, the pelvis riding over the other
## foot) would make the IK lift the ankle off the mat and drag it. Instead the pelvis
## sinks just enough that both planted feet can be reached (the knees take it).
const REACH_KEEP := 0.985


func _keep_feet_in_reach(p: FighterPose) -> void:
	var hip: Vector3 = p.v[FighterPose.HIP_POS] + p.v[FighterPose.ADD_HIP_POS]
	var drop := 0.0
	for s in 2:
		var foot: Vector3 = p.v[FighterPose.FOOT_L + s]
		if foot.y > lib.stance.v[FighterPose.FOOT_L + s].y + 0.03:
			continue
		var hp := hip + (rig.hip_joint_pos[s] - rig.pelvis_pos)
		var reach := rig.max_leg_reach(s) * REACH_KEEP
		var d := foot - hp
		var h2 := d.x * d.x + d.z * d.z
		if h2 >= reach * reach or d.length_squared() <= reach * reach:
			continue
		drop = maxf(drop, -d.y - sqrt(reach * reach - h2))
	if drop > 0.0:
		p.v[FighterPose.ADD_HIP_POS] += Vector3(0.0, -minf(drop, 0.12), 0.0)


func _start_step(s: int, moving: bool, t_step := -1.0) -> void:
	_f_u[s] = 0.0
	_f_sh_from[s] = _f_sh[s]
	_f_e[s] = 0.0
	var fdt := clampf(_loco_dt, 1.0 / 240.0, 1.0 / 30.0)
	_f_T[s] = maxf(1.0, roundf((t_step if t_step > 0.0 else _step_time) / fdt)) * fdt
	_f_sh[s] = _strike_home[s]
	_f_disp[s] = Vector3.ZERO
	_f_from[s] = _fo[s]
	_f_yaw_from[s] = _f_yaw[s]
	_f_home[s] = not moving


## Idle: layered noise instead of fixed sines, so the motion never visibly repeats. The
## bounce keeps the style's rhythm but drifts in tempo and height; weight shifts side to
## side and fore-aft, the hips and shoulders turn a little, head and gloves drift. Only
## additive channels and small hand offsets: stance and guard are kept.
func _idle(p: FighterPose, sway: float) -> void:
	var t := _time
	var idle := (1.0 - _gait_w * 0.6) * sway
	var nz := _noise
	# Bounce: phase jitter (tempo drifts +-15 %) and amplitude 0.55..1.2 of the style's.
	# A light style (striker) keeps a steady rhythm; heavy ones drift more.
	var ph := t * PI * _bounce_hz + _bounce_jitter * nz.get_noise_1d(t * 0.22)
	var sb := sin(ph)
	var amp := _bounce_amp * (1.0 + _bounce_jitter * 0.28 * nz.get_noise_1d(t * 0.17 + 31.0))
	var h := sb * sb
	var bounce := (h - 0.5) * amp * idle
	if _heels > 0.0:
		_bounce_heels(p, h, idle * (1.0 - _kick_env))
	# Weight shift: slow wander plus a faster settle component.
	var wx := 0.016 * nz.get_noise_1d(t * 0.21 + 57.0) + 0.005 * nz.get_noise_1d(t * 0.9 + 83.0)
	var wz := 0.01 * nz.get_noise_1d(t * 0.27 + 101.0)
	p.v[FighterPose.ADD_HIP_POS] += Vector3(wx * sway * 1.6, bounce, wz * sway)
	# Breathing (slightly irregular) and small torso turns.
	var breath := sin(t * TAU * 0.42 + 0.8 * nz.get_noise_1d(t * 0.13 + 7.0))
	p.v[FighterPose.ADD_SPINE_ROT] += Vector3(breath * 0.012 + 0.015 * nz.get_noise_1d(t * 0.31 + 140.0) * sway,
			0.035 * nz.get_noise_1d(t * 0.33 + 160.0) * sway, -wx * 0.8)
	p.v[FighterPose.ADD_HIP_ROT] += Vector3(0.0, 0.05 * nz.get_noise_1d(t * 0.29 + 180.0) * sway, wx * 1.2)
	p.v[FighterPose.HAND_L] += Vector3(0.012 * nz.get_noise_1d(t * 0.7 + 200.0), 0.016 * nz.get_noise_1d(t * 0.9 + 220.0),
			0.022 * nz.get_noise_1d(t * 0.6 + 240.0)) * sway
	p.v[FighterPose.HAND_R] += Vector3(0.01 * nz.get_noise_1d(t * 0.75 + 260.0), 0.012 * nz.get_noise_1d(t * 0.85 + 280.0),
			0.014 * nz.get_noise_1d(t * 0.65 + 300.0)) * sway
	p.v[FighterPose.NECK_ROT] += Vector3(0.025 * nz.get_noise_1d(t * 0.4 + 320.0), 0.05 * nz.get_noise_1d(t * 0.35 + 340.0), 0.0) * sway
	if clip_layer_enabled and clips.ready:
		clips.idle_delta(t, 0.5 * sway, p)


## On the balls of the feet: the heels come off the mat (a little always, more at the top
## of each bounce). The foot pitches about the ball, so the ball stays where it is on the
## mat and the ankle rises; the toes bend back to stay flat.
func _bounce_heels(p: FighterPose, h: float, w: float) -> void:
	if w <= 0.001:
		return
	for s in 2:
		var lift := (HEEL_BASE + HEEL_BOUNCE * h) * _heels * w
		var rot: Vector3 = p.v[FighterPose.FOOT_L_ROT + s]
		var L := _ball_len[s]
		var hb := _ball_h[s]
		# Pitch already in the pose (rear foot): extra pitch so the ankle rises by `lift`.
		var th0 := rot.x
		var y0 := L * sin(th0) + hb * (1.0 - cos(th0))
		var th := asin(clampf((y0 + lift) / L, -0.9, 0.9))
		var y1 := L * sin(th) + hb * (1.0 - cos(th))
		var z0 := -hb * sin(th0) + L * (1.0 - cos(th0))
		var z1 := -hb * sin(th) + L * (1.0 - cos(th))
		var fwd := Basis(Vector3.UP, rot.y) * Vector3(0.0, 0.0, 1.0)
		p.v[FighterPose.FOOT_L + s] += Vector3(0.0, y1 - y0, 0.0) + fwd * (z1 - z0)
		p.v[FighterPose.FOOT_L_ROT + s] += Vector3(th - th0, 0.0, 0.0)
		var tz: Vector3 = p.v[FighterPose.TOES]
		if s == 0:
			tz.x += TOE_SIGN * (th - th0)
		else:
			tz.y += TOE_SIGN * (th - th0)
		p.v[FighterPose.TOES] = tz


const TOE_SIGN := -1.0


## Strike curve tuning (shape only; the simulation's phase times are untouched).
## Extension accelerates into contact; a small recoil runs through the active phase.
const RECOIL_PUNCH := 0.07
const RECOIL_KICK := 0.03
## Punches are back in guard after this fraction of the recovery. Kicks use KICK_RETURN of
## it and re-chamber over KICK_RECHAMBER of that, then the leg is set down.
const PUNCH_RETURN := 0.55
const KICK_RETURN := 0.75
const KICK_RECHAMBER := 0.4
## Higher kicks: a weighted return (swing through, eased re-chamber, set down under control).
## Return peak foot speed (striker): head kick 16.6 -> 9.7 m/s, body kick 15.8 -> 10.7.
## The leg kick keeps the quick return (it stays clear of the kicked leg).
const KICK_RETURN_HEAD := Vector2(0.95, 0.55)
const KICK_RETURN_BODY := Vector2(0.9, 0.5)
## Kinetic chain: torso lead into the strike (fraction of startup) and lag after it (s).
const TORSO_LEAD := 0.22
const TORSO_LAG := 0.045


## Strike weights at strike time `time`: x = wind-up / re-chamber key, y = extension key,
## z = arc bulge. Extension is exactly 1 at the start of the active phase.
static func _strike_weights(time: float, t_s: float, t_a: float, t_r: float, wind_frac: float,
		retract: bool, recoil: float, ret := Vector2(KICK_RETURN, KICK_RECHAMBER)) -> Vector3:
	var wa := 0.0
	var wb := 0.0
	var arc := 0.0
	if time < t_s:
		var u := maxf(0.0, time) / t_s
		if u < wind_frac:
			wa = _smooth(u / wind_frac)
		else:
			# Leaves the wind-up smoothly, accelerates into contact (slope 1.4 at the end).
			var x := (u - wind_frac) / (1.0 - wind_frac)
			var v := 0.3 * _smooth(x) + 0.7 * x * x
			wa = 1.0 - v
			wb = v
			arc = 4.0 * v * (1.0 - v)
	elif time < t_s + t_a:
		wb = 1.0 - recoil * _smooth((time - t_s) / t_a)
	else:
		var v := minf(1.0, (time - t_s - t_a) / t_r)
		var e := 1.0 - recoil
		if retract:
			var q := minf(1.0, v / ret.x)
			if q < ret.y:
				var r := _smooth(q / ret.y)
				wb = e * (1.0 - r)
				wa = r
				arc = 4.0 * r * (1.0 - r) * 0.6
			else:
				wa = 1.0 - _smooth((q - ret.y) / (1.0 - ret.y))
		else:
			# Snaps back (fastest right after contact) and settles into the guard.
			var q := minf(1.0, v / PUNCH_RETURN)
			wb = e * (1.0 - q) * (1.0 - q)
	return Vector3(wa, wb, arc)


## Opponent volumes a strike can stop on (bit mask for _touch).
const VOL_HEAD := 1
const VOL_TORSO := 2
const VOL_LEGS := 4
const VOL_GLOVES := 8


## Model-space point where the glove / foot surface first touches the strike's target zone
## (or the raised gloves in front of the head); INF vector if the path is clear.
## The path runs from the strike's start point towards its key target, but ends at the
## centre of the zone when that is nearer (opponent closer than the key's reach): the
## strike is fitted to the target (a close body kick folds and lands on the torso instead of
## wrapping behind it, a close jab lands on the face). Sets _c_dir and _c_mask.
func _contact_point(def: Dictionary, body: bool, tgt: Vector3, a: CombatAnimState) -> Vector3:
	var h := _height
	var oh := a.opp_height
	var op := a.opp_pos
	var oy := a.opp_yaw
	_o_head = HitDetection.local_to_world(op.x, op.z, oy, 0.0, HitDetection.HEAD_Y, HitDetection.HEAD_Z, oh) / h
	_o_torso_a = HitDetection.local_to_world(op.x, op.z, oy, 0.0, HitDetection.TORSO_Y0, 0.0, oh) / h
	_o_torso_b = HitDetection.local_to_world(op.x, op.z, oy, 0.0, HitDetection.TORSO_Y1, 0.0, oh) / h
	for s in 2:
		var lx := HitDetection.LEG_X if s == 0 else -HitDetection.LEG_X
		var lz := HitDetection.LEG_Z if s == 0 else -HitDetection.LEG_Z
		_o_leg_a[s] = HitDetection.local_to_world(op.x, op.z, oy, lx, HitDetection.LEG_Y0, lz, oh) / h
		_o_leg_b[s] = HitDetection.local_to_world(op.x, op.z, oy, lx, HitDetection.LEG_Y1, lz, oh) / h
	_o_gloves = HitDetection.local_to_world(op.x, op.z, oy, 0.0, 1.6, 0.16, oh) / h
	_o_guard = a.opp_guard
	var kick: bool = def.kind == &"kick"
	var r := (0.075 if kick else 0.055) / h
	var from := lib.to_model(def.from)
	if body and def.can_target_body:
		from.y += float(def.body_drop) * 0.5
	# Target zone and its centre nearest to the key target.
	var zone: StringName = &"body" if body else def.zone
	var centre: Vector3
	match zone:
		&"head":
			_c_mask = VOL_HEAD | VOL_GLOVES
			if def.path == &"uppercut":
				# Rises along the chest: must not cut through it on the way up.
				_c_mask |= VOL_TORSO
			centre = _o_head
		&"legs":
			_c_mask = VOL_LEGS
			var lead := 0 if _seg_dist(tgt, _o_leg_a[0], _o_leg_b[0]) < _seg_dist(tgt, _o_leg_a[1], _o_leg_b[1]) else 1
			centre = _seg_point(tgt, _o_leg_a[lead], _o_leg_b[lead])
		_:
			_c_mask = VOL_TORSO
			centre = _seg_point(tgt, _o_torso_a, _o_torso_b)
	var end := tgt
	_c_dir = (tgt - from).normalized()
	if (centre - from).dot(_c_dir) < (tgt - from).length():
		end = centre
		_c_dir = (centre - from).normalized()
	if _touch(from, r, _c_mask) <= 0.0:
		return from
	# First touch along from -> end: coarse march (volumes are >= 0.17 m thick, so a 1/12
	# step cannot jump over one), then bisection.
	var lo := 0.0
	var hi := -1.0
	for i in range(1, 13):
		var m := i / 12.0
		if _touch(from.lerp(end, m), r, _c_mask) <= 0.0:
			hi = m
			break
		lo = m
	if hi < 0.0:
		return Vector3.INF
	for i in 14:
		var m := (lo + hi) * 0.5
		if _touch(from.lerp(end, m), r, _c_mask) > 0.0:
			lo = m
		else:
			hi = m
	return from.lerp(end, lo)


## Surface distance from a sphere (centre p, radius r, model space) to the opponent volumes
## in `mask` (VOL_*; the gloves only count while the guard is up).
func _touch(p: Vector3, r: float, mask: int) -> float:
	var h := _height
	var d := INF
	if mask & VOL_HEAD:
		d = p.distance_to(_o_head) - HitDetection.HEAD_RADIUS / h
	if mask & VOL_TORSO:
		d = minf(d, _seg_dist(p, _o_torso_a, _o_torso_b) - HitDetection.TORSO_RADIUS / h)
	if mask & VOL_LEGS:
		for s in 2:
			d = minf(d, _seg_dist(p, _o_leg_a[s], _o_leg_b[s]) - HitDetection.LEG_RADIUS / h)
	if mask & VOL_GLOVES and _o_guard > 0.3:
		d = minf(d, p.distance_to(_o_gloves) - 0.1 / h)
	return d - r


static func _seg_point(p: Vector3, a: Vector3, b: Vector3) -> Vector3:
	var ab := b - a
	var t := clampf((p - a).dot(ab) / maxf(ab.length_squared(), 1e-9), 0.0, 1.0)
	return a + ab * t


static func _seg_dist(p: Vector3, a: Vector3, b: Vector3) -> float:
	var ab := b - a
	var t := clampf((p - a).dot(ab) / maxf(ab.length_squared(), 1e-9), 0.0, 1.0)
	return p.distance_to(a + ab * t)


## Strike layer: delta from the stance, evaluated directly from strike time, cross-faded
## from the previous output when the strike starts, changes or ends.
func _build_strike(dt: float, anim: CombatAnimState) -> void:
	var id: StringName = anim.strike if anim != null else &""
	var body: bool = id != &"" and anim.level == &"body" and bool(StrikeData.STRIKES[id].can_target_body)
	var time: float = anim.strike_time if anim != null else 0.0
	var out := _strike_out
	var from := _strike_from
	if id != _last_strike or body != _last_body or (id != &"" and time < _last_time - 1e-4):
		from.assign(out)
		_xfade = 0.0
		_last_strike = id
		_last_body = body
	_last_time = time
	_xfade += dt
	var xw := _smooth(_xfade / STRIKE_XFADE)

	if id == &"":
		if xw >= 1.0:
			out.set_zero()
		else:
			out.set_zero()
			out.add_scaled(from, 1.0 - xw)
		return

	var def: Dictionary = StrikeData.STRIKES[id]
	var keys: PoseLibrary.StrikeKeys = lib.strikes[id]
	var sc := maxf(0.05, anim.strike_time_scale)
	var t_s := float(def.startup) * sc
	var t_a := float(def.active) * sc
	var t_r := float(def.recovery) * sc
	var ext: FighterPose = keys.extend_body if body and keys.extend_body != null else keys.extend
	var is_kick: bool = def.kind == &"kick"
	var wind_frac := 0.5 if is_kick else (0.35 if def.path == &"straight" else 0.45)

	var retract := keys.retract != null
	var recoil := RECOIL_KICK if is_kick else RECOIL_PUNCH
	# Kinetic chain: the torso (hips, spine, legs) leads the limb into the strike and lags
	# behind it on the way back (follow-through). Both are exactly on the key at contact.
	var t_torso := time
	if time < t_s:
		t_torso = time + TORSO_LEAD * t_s * sin(PI * clampf(time / t_s, 0.0, 1.0))
	elif time >= t_s + t_a:
		t_torso = maxf(t_s + t_a, time - TORSO_LAG)
	var ret := Vector2(KICK_RETURN, KICK_RECHAMBER)
	if id == &"head_kick" or id == &"spin_kick":
		ret = KICK_RETURN_HEAD
	elif id == &"body_kick" or id == &"front_kick":
		ret = KICK_RETURN_BODY
	var wl := _strike_weights(time, t_s, t_a, t_r, wind_frac, retract, recoil, ret)
	var wt := _strike_weights(t_torso, t_s, t_a, t_r, wind_frac, retract, recoil, ret)
	var a_l: FighterPose = keys.retract if retract and time >= t_s + t_a else keys.windup
	var a_t: FighterPose = keys.retract if retract and t_torso >= t_s + t_a else keys.windup
	var b: FighterPose = ext
	var mask: PackedByteArray = _mask_kick[keys.side] if is_kick else _mask_punch
	var st := lib.stance
	var n := FighterPose.COUNT
	for i in n:
		var s: Vector3 = st.v[i]
		if mask[i] == 1:
			out.v[i] = (a_l.v[i] - s) * wl.x + (b.v[i] - s) * wl.y
		else:
			out.v[i] = (a_t.v[i] - s) * wt.x + (b.v[i] - s) * wt.y
	if not is_kick and time >= t_s + t_a and wt.y > wl.y:
		# Punch recovery: the torso lags (follow-through) and the shoulder is still rolled
		# forward, so a hand already back in guard would sit on the shoulder (folded arm, the
		# elbow flipped across the chest in one frame). The arm returns no faster than the torso.
		for i: int in [FighterPose.HAND_L + keys.side, FighterPose.ELBOW_L + keys.side, FighterPose.WRIST_L + keys.side]:
			var s: Vector3 = st.v[i]
			out.v[i] = (a_t.v[i] - s) * wt.x + (b.v[i] - s) * wt.y
	var ch := (FighterPose.FOOT_L if is_kick else FighterPose.HAND_L) + keys.side
	if wl.z > 0.0:
		out.v[ch] += keys.arc * wl.z
	if is_kick and def.path == &"kick":
		# Striking surface: the foot is pointed (plantar flexion) so the instep / shin, not
		# the toes, meets the target, and turned about the shin so the instep faces it.
		# Rotation only (about the ankle): the ankle path and the hit are unchanged.
		var turn := kick_turn_head if anim.strike == &"head_kick" else kick_turn
		out.v[FighterPose.FOOT_L_ROT + keys.side] += Vector3(kick_plantar, 0.0, turn * (1.0 if keys.side == 0 else -1.0)) * wl.y
	if def.get("airborne", false):
		pass  # both feet are in the air: straight from the keys
	elif not is_kick:
		# The reach assist's foot step goes through the step planner (_locomotion): a real
		# step, lifted and then planted in the world, instead of the feet gliding over the
		# mat with the strike weights. Only the horizontal part; heights stay in the keys.
		for s in 2:
			var fd: Vector3 = b.v[FighterPose.FOOT_L + s] - st.v[FighterPose.FOOT_L + s]
			fd.y = 0.0
			var wf: float = wl.y if mask[FighterPose.FOOT_L + s] == 1 else wt.y
			var o: Vector3 = out.v[FighterPose.FOOT_L + s]
			out.v[FighterPose.FOOT_L + s] = Vector3(0.0, o.y, 0.0)
			# In from the start of the strike (lands by contact), back home in the recovery.
			var stepping_in := time < t_s + t_a + 0.35 * t_r
			_strike_home[s] = fd if stepping_in and fd.length() > 0.001 else Vector3.ZERO
		_strike_step_t = clampf(0.85 * (t_s - time), 0.06, 0.2) if time < t_s else -1.0
	else:
		# Kicks: the support foot steps out / pivots in the keys; lift it while it travels
		# (a small step on the ball) instead of gliding. The head kick also gives a little
		# knee on the support leg (pelvis 2 cm lower; the kicking ankle goal is absolute, so
		# the hit path is unchanged).
		var sup := 1 - keys.side
		var wsup: float = wl.y if mask[FighterPose.FOOT_L + sup] == 1 else wt.y
		var fd2: Vector3 = b.v[FighterPose.FOOT_L + sup] - st.v[FighterPose.FOOT_L + sup]
		out.v[FighterPose.FOOT_L + sup].y += 4.0 * wsup * (1.0 - wsup) * Vector2(fd2.x, fd2.z).length() * 0.45
		if def.id == &"head_kick":
			out.v[FighterPose.ADD_HIP_POS] += Vector3(0.0, -0.02 * wl.y, 0.0)
	# Visual contact: the glove / foot stops on the opponent's surface instead of going
	# through it (the hit itself is decided by the simulation, unchanged).
	contact_shift = Vector3.ZERO
	if anim.opp_valid and anim.grapple == &"" and wl.y > 0.0:
		var tgt := keys.target_body if body and keys.extend_body != null else keys.target
		var c := _contact_point(def, body, tgt, anim)
		if c.is_finite():
			contact_shift = (c - tgt) * wl.y
			if not body and def.zone == &"head":
				contact_shift *= 1.0 - anim.opp_evade
			out.v[ch] += contact_shift
		# Curved paths (hooks, uppercut, kicks) can still cut into the target on the way:
		# back the goal out along the strike direction until it is clear.
		var goal: Vector3 = lib.stance.v[ch] + out.v[ch]
		if def.limb == &"elbow_r":
			goal = lib.to_model(def.from).lerp(tgt, wl.y) + contact_shift
		var r_e := (0.075 if is_kick else 0.055) / _height
		var back := 0.0
		while back < 0.4 and _touch(goal - _c_dir * back, r_e, _c_mask) < 0.0:
			back += 0.01
		if back > 0.0:
			out.v[ch] -= _c_dir * back
			contact_shift -= _c_dir * back
		# The body does not lunge as far either.
		out.v[FighterPose.HIP_POS] += Vector3(contact_shift.x, 0.0, contact_shift.z) * StrikeData.contact_hip(def)
		if StrikeData.straight_kick(def):
			out.v[FighterPose.FOOT_L + 1 - keys.side] += Vector3(contact_shift.x, 0.0, contact_shift.z) * StrikeData.contact_hip(def)
	if keys.spin:
		_spin_hands(out, keys, time >= t_s + t_a, wt)
	if xw < 1.0:
		for i in n:
			out.v[i] = from.v[i].lerp(out.v[i], xw)


## Spinning strikes: the guard is carried round by the chest (blended in the chest's frame; a
## straight blend of the goals would take the gloves through the body).
func _spin_hands(out: FighterPose, keys: PoseLibrary.StrikeKeys, back: bool, w: Vector3) -> void:
	var st := lib.stance
	var ch := rig.fk_chest(st.v[FighterPose.HIP_POS] + out.v[FighterPose.HIP_POS],
			st.v[FighterPose.HIP_ROT] + out.v[FighterPose.HIP_ROT], st.v[FighterPose.SPINE_ROT] + out.v[FighterPose.SPINE_ROT])
	var a := 3 if back else 1
	for s in 2:
		var h: Vector3 = keys.hand_c[0][s] * (1.0 - w.x - w.y) + keys.hand_c[a][s] * w.x + keys.hand_c[2][s] * w.y
		var pl: Vector3 = keys.pole_c[0][s] * (1.0 - w.x - w.y) + keys.pole_c[a][s] * w.x + keys.pole_c[2][s] * w.y
		out.v[FighterPose.HAND_L + s] = ch * h - st.v[FighterPose.HAND_L + s]
		out.v[FighterPose.ELBOW_L + s] = ch.basis * pl - st.v[FighterPose.ELBOW_L + s]


func _clips_wanted() -> bool:
	return clip_layer_enabled or clip_ko_enabled or clip_getup_enabled or clip_stagger_enabled


## Clip get-up (LayToIdle) blend times, as fractions of the get-up / seconds.
const GETUP_ENTER := 0.25
const GETUP_ARMS_FROM := 0.6
const GETUP_FEET_FROM := 0.72
const GETUP_EXIT_FROM := 0.86
var _gu_clip := FighterPose.new()
var _gu_lie := FighterPose.new()
var _gu_zero := FighterPose.new()


## Get-up from the back with LayToIdle, retimed into GETUP_TIME. Enters from the procedural
## lying pose (goals and root) over GETUP_ENTER s while the clip is still lying; the planar
## pelvis offset between that lying pose and the clip fades to zero over the get-up (no
## slide, no teleport); the arms go back to the guard from u = 0.7 and everything blends
## into the live standing pose over u 0.86..1 (ends exactly in the stance).
func _clip_getup(anim: CombatAnimState, p: FighterPose) -> Transform3D:
	var gt := maxf(anim.down_time, 0.0)
	var u := clampf(gt / DownPoses.GETUP_TIME, 0.0, 1.0)
	clips.getup(u * clips.getup_length(), _gu_clip)
	var lie_root := downs.lying(anim, _gu_lie)
	clips.getup(0.0, _gu_zero)
	var lp: Vector3 = lie_root * (_gu_lie.v[FighterPose.HIP_POS] as Vector3)
	var cp: Vector3 = _gu_zero.v[FighterPose.HIP_POS]
	var off := Vector3(lp.x - cp.x, 0.0, lp.z - cp.z) * (1.0 - _smooth(u))
	var wa := _smooth((u - GETUP_ARMS_FROM) / (1.0 - GETUP_ARMS_FROM))
	if wa > 0.0:
		for base: int in [FighterPose.CLAV_L, FighterPose.HAND_L, FighterPose.ELBOW_L, FighterPose.WRIST_L]:
			for s in 2:
				_gu_clip.v[base + s] = _blend_ch(base, _gu_clip.v[base + s], _standing.v[base + s], wa)
	# Our style: the guard comes up as soon as the posting hand leaves the mat, and the
	# feet blade into the stance while rising instead of standing up square.
	var wf := _smooth((u - GETUP_FEET_FROM) / (1.0 - GETUP_FEET_FROM))
	if wf > 0.0:
		for base: int in [FighterPose.FOOT_L, FighterPose.KNEE_L, FighterPose.FOOT_L_ROT]:
			for s in 2:
				_gu_clip.v[base + s] = _blend_ch(base, _gu_clip.v[base + s], _standing.v[base + s], wf)
	var we := _smooth((u - GETUP_EXIT_FROM) / (1.0 - GETUP_EXIT_FROM))
	if we > 0.0:
		_gu_clip.lerp_poses(_gu_clip, _standing, we)
	var root := Transform3D(Basis.IDENTITY, off)
	var wi := _smooth(gt / GETUP_ENTER)
	if wi < 1.0:
		# The lying pose re-expressed in the identity root (the clip's frame), then blended;
		# rotations through quaternions (pitch -90 deg is the Euler singularity).
		# (shifted by -off: under the returned root it stays exactly where it was lying).
		_reroot(_gu_lie, Transform3D(lie_root.basis, lie_root.origin - off))
		p.lerp_poses(_gu_lie, _gu_clip, wi)
		for ch: int in [FighterPose.HIP_ROT, FighterPose.FOOT_L_ROT, FighterPose.FOOT_R_ROT]:
			var qa := Basis.from_euler(_gu_lie.v[ch], EULER_ORDER_YXZ).get_rotation_quaternion()
			var qb := Basis.from_euler(_gu_clip.v[ch], EULER_ORDER_YXZ).get_rotation_quaternion()
			p.v[ch] = Basis(qa.slerp(qb, wi)).get_euler(EULER_ORDER_YXZ)
		return root
	p.assign(_gu_clip)
	return root


## Blends one channel: pole directions (elbow / knee) turn on the sphere instead of
## passing through zero (a straight lerp of opposite poles flips the joint); everything
## else lerps.
static func _blend_ch(base: int, a: Vector3, b: Vector3, w: float) -> Vector3:
	if base == FighterPose.ELBOW_L or base == FighterPose.KNEE_L:
		var la := a.length()
		var lb := b.length()
		if la > 1e-5 and lb > 1e-5:
			var na := a / la
			var nb := b / lb
			if na.dot(nb) > -0.999:
				return na.slerp(nb, w) * lerpf(la, lb, w)
	return a.lerp(b, w)


## Re-expresses pose `q` (goals under root `r`) in the identity root: positions and pole
## directions are transformed, model-axis rotations composed with the root's rotation.
static func _reroot(q: FighterPose, r: Transform3D) -> void:
	var b := r.basis
	for ch: int in [FighterPose.HIP_POS, FighterPose.HAND_L, FighterPose.HAND_R,
			FighterPose.FOOT_L, FighterPose.FOOT_R]:
		q.v[ch] = r * (q.v[ch] as Vector3)
	for ch: int in [FighterPose.ELBOW_L, FighterPose.ELBOW_R, FighterPose.KNEE_L,
			FighterPose.KNEE_R, FighterPose.ADD_HIP_POS]:
		q.v[ch] = b * (q.v[ch] as Vector3)
	for ch: int in [FighterPose.HIP_ROT, FighterPose.FOOT_L_ROT, FighterPose.FOOT_R_ROT]:
		q.v[ch] = (b * Basis.from_euler(q.v[ch], EULER_ORDER_YXZ)).get_euler(EULER_ORDER_YXZ)


## Hit layer: the HitReactions delta, the UAL2 stagger (heavy head hits) and the optional
## UAL1 recoil detail.
func _hit(dt: float, p: FighterPose, cs: CombatAnimState) -> void:
	var d := _hit_d
	d.set_zero()
	# HitReactions runs every frame (it owns the reaction blends and the sustained states).
	d.add_scaled(hit_reactions.evaluate(dt, cs, 1.0 - 0.7 * _strike_env), 1.0)
	_leg_reset(d, cs)
	if cs != null and cs.hit_zone != &"" and cs.hit_age >= 0.0:
		if cs.hit_age + 1e-4 < _hit_last_age:
			if cs.hit_zone == &"head" and not cs.hit_blocked and cs.hit_strength >= STAGGER_MIN:
				_stag_t = cs.hit_age
				_stag_side = cs.hit_side
				_stag_w_to = clampf((cs.hit_strength - 0.6) / 0.4, 0.0, 1.0)
				_stag_w = _stag_w_to
				_stag_a = 0.0
				_stag_a_to = 0.0
		_hit_last_age = cs.hit_age
		_hit_snap = cs.hit_zone == &"head" and not cs.hit_blocked and cs.hit_age < HIT_SNAP_TIME
		if clip_layer_enabled and clips.ready and cs.hit_age < HIT_END:
			# Clip recoil detail (the clips start at the peak: ramp in with HIT_ATTACK).
			var cw := _smooth(cs.hit_age / HIT_ATTACK) * clampf(cs.hit_strength, 0.0, 1.0)
			cw *= 0.3 if cs.hit_blocked else 0.7
			clips.hit_delta(cs.hit_zone == &"head", cs.hit_age, cs.hit_side, cw, d)
	else:
		_hit_last_age = INF
		_hit_snap = false
	_stagger(dt, d, cs)
	_hit_prev.assign(d)
	p.add_scaled(d, 1.0)


## Leg kick, after the HitReactions impact (knee driven in / out, sweep): the kicked foot is
## set back with a small reset step, and a badly hurt leg is held up while the fighter hops
## on the good one (the part of DownPoses.leg_hit HitReactions does not have; its knee buckle
## and hips are left out, HitReactions owns those). Vertical only: nothing slides.
func _leg_reset(d: FighterPose, cs: CombatAnimState) -> void:
	if cs == null or cs.hit_zone != &"legs" or cs.hit_blocked or cs.hit_age < 0.0 \
			or cs.hit_age >= DownPoses.LEG_HIT_END or cs.grapple != &"" or cs.down_state != &"":
		return
	var age := cs.hit_age
	var hurt := clampf(_limp_s.x, 0.0, 1.0)
	var k := cs.hit_leg if cs.hit_leg >= 0 else (0 if cs.hit_side >= -0.1 else 1)
	# Reset step 0.42..0.62 s.
	var r := clampf((age - 0.42) / 0.2, 0.0, 1.0)
	d.v[FighterPose.FOOT_L + k] += Vector3(0.0, sin(PI * r) * 0.035 * clampf(cs.hit_strength + hurt, 0.3, 1.0), 0.0)
	if hurt > 0.3:
		# Hop on the good leg (0.3..0.5 s) while the hurt one stays light.
		var h := clampf((age - 0.3) / 0.2, 0.0, 1.0)
		var hop := sin(PI * h) * 0.03 * (hurt - 0.3) / 0.7
		d.v[FighterPose.FOOT_L + 1 - k] += Vector3(0.0, hop, 0.0)
		d.v[FighterPose.ADD_HIP_POS] += Vector3(0.0, hop * 0.8, 0.0)


## Heavy-hit stagger (UAL2 Idle_Shield_Break, see clip_stagger_enabled).
const STAGGER_MIN := 0.75
## Arms of the clip (flung wide, a shield break) stay off: the guard stays up, and even at
## 0.25 they made a 0.13 m/frame pop.
const STAGGER_ARMS := 0.0
## The clip is a shield-break stagger (head thrown back 0.43 m): scaled to a fighter who
## keeps his guard and stance (0.35 -> 0.28 when the HitReactions head snap grew x1.4).
const STAGGER_GAIN := 0.28
## Clip seconds per hit second (0..0.6 s of the clip over the 0.5 s hit window).
const STAGGER_RATE := 1.2
var _stag_t := INF
var _stag_side := 0.0
var _stag_w := 0.0
var _stag_w_to := 0.0
var _stag_a := 0.0
var _stag_a_to := 0.0
var _rock_prev := false


## Adds the stagger to the hit delta `d`. Started by a heavy head hit (in _hit) or by the
## rocked onset; a rocked onset during a running stagger only raises its weights (eased,
## no restart, no pop). Fades out over the end of the hit window.
func _stagger(dt: float, d: FighterPose, cs: CombatAnimState) -> void:
	var rk := cs != null and cs.rocked > 0.5 and cs.down_state == &"" and cs.grapple == &""
	if rk and not _rock_prev and clip_stagger_enabled:
		if _stag_t >= HIT_END:
			_stag_t = 0.0
			_stag_side = cs.hit_side if cs.hit_zone != &"" else 0.0
			_stag_w = 0.0
			_stag_a = 0.0
		_stag_w_to = 1.0
		_stag_a_to = STAGGER_ARMS
	_rock_prev = rk
	if _stag_t >= HIT_END or not clip_stagger_enabled or not clips.ready2:
		_stag_t = INF
		return
	var k := 1.0 - exp(-20.0 * dt)
	_stag_w += (_stag_w_to - _stag_w) * k
	_stag_a += (_stag_a_to - _stag_a) * k
	var fade := 1.0 - _smooth((_stag_t - 0.3) / (HIT_END - 0.3))
	clips.stagger_delta(minf(_stag_t * STAGGER_RATE, ClipLayer.STAGGER_TO), _stag_side,
			_stag_w * fade * STAGGER_GAIN, _stag_a * fade, d)
	_stag_t += dt


## Phase 3 standing damage layers (additive, layer with strikes and locomotion).
func _damage(p: FighterPose, a: CombatAnimState) -> void:
	var t := _time
	var guard_w := 1.0 - 0.7 * _strike_env
	# Rocked: unsteady knees and torso, drooping guard, now and then a stumble step.
	var r := clampf(_rocked_s.x, 0.0, 1.0)
	if r > 0.001:
		var s1 := sin(t * 2.1)
		var s2 := sin(t * 1.3 + 1.0)
		var s3 := sin(t * 3.3 + 2.0)
		p.v[FighterPose.ADD_HIP_POS] += Vector3(s1 * 0.045, -0.05 - 0.02 * s3, s2 * 0.03) * r
		p.v[FighterPose.ADD_HIP_ROT] += Vector3(0.0, s2 * 0.08, s1 * 0.07) * r
		p.v[FighterPose.ADD_SPINE_ROT] += Vector3(0.06 + s3 * 0.05, s1 * 0.06, -s1 * 0.12) * r
		p.v[FighterPose.NECK_ROT] += Vector3(0.12 + s2 * 0.12, s3 * 0.1, s1 * 0.18) * r
		p.v[FighterPose.MISC] += Vector3(-0.4 * r, 0.0, 0.0)
		# Knees wobble inwards.
		p.v[FighterPose.KNEE_L] += Vector3(-0.35 * (0.6 + 0.4 * s1), 0.0, 0.0) * r
		p.v[FighterPose.KNEE_R] += Vector3(0.35 * (0.6 - 0.4 * s1), 0.0, 0.0) * r
		# Guard droops ~40 %: hands sink from the chin towards the chest.
		p.v[FighterPose.HAND_L] += Vector3(0.01, -0.13, -0.05) * r * guard_w
		p.v[FighterPose.HAND_R] += Vector3(-0.01, -0.12, -0.04) * r * guard_w
		# Stumble: every ~2.3 s one foot comes up and is put down again (catch step) while
		# the hips lurch over it.
		var cyc := fmod(t, 2.3)
		if cyc < 0.45:
			# Not in the middle of his own strike (a kicker cannot lift the other foot).
			var w := sin(PI * cyc / 0.45) * (1.0 - 0.8 * _strike_env)
			var foot := int(t / 2.3) % 2
			var sgn := 1.0 if foot == 0 else -1.0
			p.v[FighterPose.FOOT_L + foot] += Vector3(0.0, 0.07 * w * r, 0.0)
			p.v[FighterPose.ADD_HIP_POS] += Vector3(sgn * 0.07, -0.04, 0.0) * w * r
			p.v[FighterPose.ADD_SPINE_ROT] += Vector3(0.0, 0.0, -sgn * 0.12) * w * r
	# Limp: weight shifted off the hurt leg (pelvis over the healthy one, hurt side drops),
	# hurt heel lighter on the mat.
	if _limp > 0.001:
		var sgn := 1.0 if _limp_leg == 0 else -1.0
		p.v[FighterPose.ADD_HIP_POS] += Vector3(-sgn * 0.045, -0.015, 0.0) * _limp
		p.v[FighterPose.ADD_HIP_ROT] += Vector3(0.0, 0.0, -sgn * 0.07) * _limp
		p.v[FighterPose.ADD_SPINE_ROT] += Vector3(0.0, 0.0, sgn * 0.08) * _limp
		p.v[FighterPose.FOOT_L_ROT + _limp_leg] += Vector3(0.15, 0.0, 0.0) * _limp
		p.v[FighterPose.FOOT_L + _limp_leg] += Vector3(0.0, 0.012, 0.0) * _limp


## Winner's celebration: both arms up, bouncing, slowly turning (root yaw); blends with
## walking (feet keep their gait).
## Winner's celebration (hand-authored, sequenced; no root spin): a roar first (dip, then
## up onto the toes, arms thrown up in a V, head back), then one of two variants, chosen when
## the celebration starts:
##   0 "to the crowd": the torso turns to alternate sides with the weight shifted, one fist
##     high, the other arm pointing at the crowd;
##   1 "on the knees": sinks to the knees (one leg after the other), roars with the arms up,
##     then hands on the thighs and head bowed, and up again, in a cycle.
## Arms are placed relative to the shoulders, so they follow the body down.
func _celebrate(dt: float, p: FighterPose, a: CombatAnimState) -> void:
	var c := clampf(a.celebrate, 0.0, 1.0)
	if c <= 0.001:
		_cel_t = 0.0
		return
	if _cel_t == 0.0:
		_cel_var = int(floorf(_time * 7.0)) % 2 if celebrate_variant < 0 else celebrate_variant
	_cel_t += dt
	var t := _cel_t
	# Roar: dip (0..0.25 s), drive up onto the toes (0.25..0.6 s), settle.
	var dip := _smooth(t / 0.25) - _smooth((t - 0.25) / 0.35)
	var rise := _smooth((t - 0.25) / 0.35) * (1.0 - 0.6 * _smooth((t - 1.2) / 0.8))
	var roar := 1.0 - 0.6 * _smooth((t - 1.4) / 0.8)  # head back, chest out
	var up: Array[float] = [1.0, 1.0]  # weight of the V (else the variant's arm target)
	var aim: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]  # shoulder-relative variant arm targets
	var aim_pole: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
	var turn := 0.0
	var kneel: Array[float] = [0.0, 0.0]
	var bow := 0.0
	if _cel_var == 0:
		var seg := (t - 1.3) / CEL_SEG
		if seg > 0.0:
			var k := int(floorf(seg))
			var u := (seg - k) * CEL_SEG
			var side := 1.0 if k % 2 == 0 else -1.0
			var prev := 0.0 if k == 0 else -side
			turn = lerpf(prev, side, _smooth(u / 1.0))
			# Arm on the far side points at the crowd the torso faces.
			var s := 1 if side > 0.0 else 0
			var pw := _smooth((u - 0.35) / 0.5) * (1.0 - _smooth((u - CEL_SEG + 0.7) / 0.6))
			up[s] = 1.0 - pw
			var sg := 1.0 if s == 0 else -1.0
			aim[s] = Vector3(0.12 * sg, 0.16, 0.56)
			aim_pole[s] = Vector3(sg, -0.6, 0.0)
	else:
		kneel.assign([_smooth((t - 0.8) / 0.9), _smooth((t - 1.05) / 0.9)])
		var u := fposmod(t - 2.2, CEL_KNEEL_CYCLE) if t > 2.2 else -1.0
		if u >= 0.0:
			bow = _smooth((u - 1.6) / 0.9) * (1.0 - _smooth((u - CEL_KNEEL_CYCLE + 1.0) / 0.9))
		for s in 2:
			var sg := 1.0 if s == 0 else -1.0
			up[s] = 1.0 - bow
			aim[s] = Vector3(0.08 * sg, -0.48, 0.2)
			aim_pole[s] = Vector3(sg, 0.0, -0.4)

	# Body.
	var kw := (kneel[0] + kneel[1]) * 0.5
	var b := FighterPose.HIP_POS
	p.v[FighterPose.ADD_HIP_POS] += Vector3(0.035 * turn, -0.05 * dip + 0.025 * rise * (1.0 - kw), 0.0) * c
	p.v[FighterPose.HIP_ROT] += Vector3(0.0, 0.3 * turn, 0.0) * c
	p.v[FighterPose.SPINE_ROT] += Vector3(-0.14 * roar * (1.0 - bow) + 0.35 * bow, 0.4 * turn, 0.0) * c
	p.v[FighterPose.NECK_ROT] += Vector3(-0.38 * roar * (1.0 - bow) + 0.5 * bow, 0.25 * turn, 0.0) * c
	p.v[FighterPose.CLAV_L] += Vector3(0.0, 0.22, 0.0) * c * (1.0 - bow)
	p.v[FighterPose.CLAV_R] += Vector3(0.0, 0.22, 0.0) * c * (1.0 - bow)
	for s in 2:  # up onto the toes in the roar, the weight onto the leg on the turn side
		var heel := 0.14 * rise * (1.0 - kw) + 0.08 * maxf((-turn if s == 0 else turn), 0.0)
		p.v[FighterPose.FOOT_L_ROT + s] += Vector3(heel, 0.0, 0.0) * c
	if kw > 0.0:
		_cel_k.assign(p)
		_cel_k.v[FighterPose.ADD_HIP_POS] = Vector3.ZERO
		_cel_k.v[FighterPose.HIP_ROT] = Vector3(0.05, 0.0, 0.0)
		_cel_k.v[b].z = p.v[b].z - 0.05
		downs._fit_hip_y(_cel_k, downs._kneel_height(0.12))
		downs._kneel(_cel_k, 0, Vector2(0.06, 1.0), Vector2(0.04, -1.0), 0.1, "", true)
		downs._kneel(_cel_k, 1, Vector2(-0.06, 1.0), Vector2(-0.04, -1.0), 0.1, "", true)
		# Knees go forward over the toes (the feet stay where they stand, no hop back).
		var dz := ((p.v[FighterPose.FOOT_L] as Vector3).z + (p.v[FighterPose.FOOT_R] as Vector3).z
				- (_cel_k.v[FighterPose.FOOT_L] as Vector3).z - (_cel_k.v[FighterPose.FOOT_R] as Vector3).z) * 0.5
		for ch: int in [b, FighterPose.FOOT_L, FighterPose.FOOT_R]:
			_cel_k.v[ch] += Vector3(0.0, 0.0, dz)
		var mw := kw * c
		for ch: int in [b, FighterPose.HIP_ROT, FighterPose.ADD_HIP_POS]:
			p.v[ch] = p.v[ch].lerp(_cel_k.v[ch], mw)
		var misc: Vector3 = p.v[FighterPose.MISC]
		var km: Vector3 = _cel_k.v[FighterPose.MISC]
		var toes: Vector3 = p.v[FighterPose.TOES]
		var kt: Vector3 = _cel_k.v[FighterPose.TOES]
		for s in 2:
			var w: float = kneel[s] * c
			for ch: int in [FighterPose.FOOT_L + s, FighterPose.KNEE_L + s, FighterPose.FOOT_L_ROT + s]:
				p.v[ch] = p.v[ch].lerp(_cel_k.v[ch], w)
			if s == 0:
				misc.y = lerpf(misc.y, km.y, w)
				toes.x = lerpf(toes.x, kt.x, w)
			else:
				misc.z = lerpf(misc.z, km.z, w)
				toes.y = lerpf(toes.y, kt.y, w)
		p.v[FighterPose.MISC] = misc
		p.v[FighterPose.TOES] = toes

	# Arms (shoulder-relative): the V, or the variant's target.
	for s in 2:
		var sg := 1.0 if s == 0 else -1.0
		var sh := rig.fk_shoulder(p, s)
		var v_up := Vector3(0.26 * sg, 0.56, 0.02 + 0.04 * dip)
		var hand: Vector3 = (aim[s] as Vector3).lerp(v_up, up[s])
		var pole: Vector3 = (aim_pole[s] as Vector3).lerp(Vector3(sg, 0.0, -0.3), up[s])
		var ch := FighterPose.HAND_L + s
		p.v[ch] = p.v[ch].lerp(sh + hand, c)
		p.v[FighterPose.ELBOW_L + s] = (p.v[FighterPose.ELBOW_L + s] as Vector3).lerp(pole.normalized(), c)
		p.v[FighterPose.WRIST_L + s] = (p.v[FighterPose.WRIST_L + s] as Vector3).lerp(Vector3(-sg, 0.0, 0.0) * up[s], c)


# Minimum height above the mat (model units) of each tracked joint: body-part radius.
const R_FIST := 0.055
const R_WRIST := 0.085
const R_FOOT := 0.065
const R_KNEE := 0.055
const R_ELBOW := 0.045
const R_PELVIS := 0.11
const R_CHEST := 0.11
const R_HEAD := 0.12


## Keeps hand and foot goals above the mat (in world, i.e. after the root transform).
func _keep_goals_above_floor(p: FighterPose) -> void:
	var inv := root_xf.affine_inverse()
	for s in 2:
		var ch := FighterPose.HAND_L + s
		var w: Vector3 = root_xf * p.v[ch]
		if w.y < R_FIST:
			w.y = R_FIST
			p.v[ch] = inv * w
		ch = FighterPose.FOOT_L + s
		w = root_xf * p.v[ch]
		if w.y < R_FOOT:
			w.y = R_FOOT
			p.v[ch] = inv * w


## Lifts the root so that no tracked joint (with its radius) is below the mat.
func _lift_root() -> void:
	var r := root_xf
	var m := (r * rig.pelvis_pos).y - R_PELVIS
	m = minf(m, (r * rig.chest_xf.origin).y - R_CHEST)
	m = minf(m, (r * rig.head_pos).y - R_HEAD)
	for s in 2:
		m = minf(m, (r * rig.fist_pos[s]).y - R_FIST)
		m = minf(m, (r * rig.elbow_pos[s]).y - R_ELBOW)
		m = minf(m, (r * rig.wrist_pos[s]).y - R_WRIST)
		m = minf(m, (r * rig.knee_pos[s]).y - R_KNEE)
		m = minf(m, (r * rig.ankle_pos[s]).y - R_FOOT)
	if m < 0.0:
		root_xf.origin.y -= m
		m = 0.0
	floor_clearance = m


## Body joints (beyond the pelvis) keep this far inside the fence.
const CAGE_MARGIN := 0.18
const _CAGE_N := 8


## A fighter lying near the fence: the simulation only keeps the root inside the cage, so a
## body falling towards the fence would lie through it. Slides the visual root inwards until
## every joint is CAGE_MARGIN inside the octagon (normals at k x 45 deg, see OctagonBounds).
## A function of the current pose only, so it grows and shrinks smoothly with the fall and
## the get-up; the simulation position is not touched.
func _keep_in_cage(anim: CombatAnimState) -> void:
	var cage := anim.cage_inradius
	if cage <= 0.0:
		return
	var limit := cage - CAGE_MARGIN
	var c := cos(anim.self_yaw)
	var s := sin(anim.self_yaw)
	var px := anim.self_pos.x
	var pz := anim.self_pos.z
	var h := _height
	var shift := Vector2.ZERO
	for i in _CAGE_N:
		var a := float(i) * PI / 4.0
		var nx := sin(a)
		var nz := cos(a)
		var worst := 0.0
		for k in 13:
			var q: Vector3
			match k:
				0: q = rig.pelvis_pos
				1: q = rig.chest_xf.origin
				2: q = rig.head_pos
				3, 4: q = rig.fist_pos[k - 3]
				5, 6: q = rig.elbow_pos[k - 5]
				7, 8: q = rig.knee_pos[k - 7]
				9, 10: q = rig.ankle_pos[k - 9]
				_: q = rig.wrist_pos[k - 11]
			var lp := (root_xf * q) * h
			var wx := px + shift.x + lp.x * c + lp.z * s
			var wz := pz + shift.y - lp.x * s + lp.z * c
			worst = maxf(worst, wx * nx + wz * nz - limit)
		if worst > 0.0:
			shift -= Vector2(nx, nz) * worst
	if shift == Vector2.ZERO:
		return
	# World offset -> model space (inverse yaw, height scale).
	root_xf.origin += Vector3(shift.x * c - shift.y * s, 0.0, shift.x * s + shift.y * c) / h


## Grapple bottom while hurt (CombatAnimState.ground_hurt: rocked or the referee's count of
## unanswered ground strikes, 1 once stopped): the forearms come over the face
## (DownPoses.cover; works for any body orientation, also the turtle / on the knees bottom of
## back control). The amount follows its target with a critically damped spring and moves at
## most COVER_SPEED per second: the cover is steep around amount 0.6..0.75 (the gloves travel
## ~0.3 m there), a faster change pops the elbows.
const COVER_RATE := 9.0
const COVER_SPEED := 1.2
var _cover_s := Vector2.ZERO
var _cover_a := 0.0


func _cover(dt: float, p: FighterPose, a: CombatAnimState) -> void:
	var want := 0.0
	if a.grapple_role == &"bottom" and GrappleData.is_ground_state(a.grapple):
		# (read by name: the field is new in CombatAnimState)
		var gh: Variant = a.get(&"ground_hurt")
		want = clampf(float(gh), 0.0, 1.0) if gh != null else 0.0
		# A ground strike that just landed: the hands come up for a moment as well.
		if a.hit_zone != &"" and a.hit_age >= 0.0 and a.hit_age < 0.8:
			want = maxf(want, 0.6 * (1.0 - _smooth(a.hit_age / 0.8)))
	_cover_s = HitReactions._follow(_cover_s, want, dt, COVER_RATE)
	var to := clampf(_cover_s.x, 0.0, 1.0)
	_cover_a += clampf(to - _cover_a, -COVER_SPEED * dt, COVER_SPEED * dt)
	if _cover_a > 0.002:
		downs.cover(p, _cover_a)


## out = a -> out by w, arms in an arc about the shoulders and elbow poles by slerp (a plain
## lerp swings the hands through the body when the arms change a lot, e.g. framing hands up
## -> KO arms flung overhead, and an opposite pole passes through zero).
func _blend_from(a: FighterPose, out: FighterPose, w: float) -> void:
	var sh: Array[Vector3] = [rig.fk_shoulder(a, 0), rig.fk_shoulder(a, 1)]
	var hb: Array[Vector3] = [out.v[FighterPose.HAND_L] - rig.fk_shoulder(out, 0),
			out.v[FighterPose.HAND_R] - rig.fk_shoulder(out, 1)]
	var ha: Array[Vector3] = [a.v[FighterPose.HAND_L] - sh[0], a.v[FighterPose.HAND_R] - sh[1]]
	var pb: Array[Vector3] = [out.v[FighterPose.ELBOW_L], out.v[FighterPose.ELBOW_R]]
	for i in FighterPose.COUNT:
		out.v[i] = a.v[i].lerp(out.v[i], w)
	for s in 2:
		var la := ha[s].length()
		var lb := hb[s].length()
		if la > 1e-3 and lb > 1e-3:
			out.v[FighterPose.HAND_L + s] = rig.fk_shoulder(out, s) \
					+ (ha[s] / la).slerp(hb[s] / lb, w) * lerpf(la, lb, w)
		var pa: Vector3 = a.v[FighterPose.ELBOW_L + s]
		if pa.length() > 1e-3 and pb[s].length() > 1e-3:
			out.v[FighterPose.ELBOW_L + s] = pa.normalized().slerp(pb[s].normalized(), w)


## Loser after the fight (CombatAnimState.lost, render only), hand-authored:
##   standing: hands on the hips, head down, shoulders slumped, a slow weight shuffle from
##     foot to foot and a shake of the head at first (disbelief);
##   sitting in the grapple after a tap (the frozen bottom of the stand-up): one hand to the
##     throat, the other resting on the thigh, head bowed, slow heavy breathing.
## Starts LOST_DELAY s after the end, over LOST_RAMP s.
func _lost(dt: float, p: FighterPose, a: CombatAnimState, grappled: bool) -> void:
	var lv: Variant = a.get(&"lost")
	if lv == null or float(lv) <= 0.0:
		_lost_t = 0.0
		return
	_lost_t += dt
	var t := _lost_t - LOST_DELAY
	if t <= 0.0:
		return
	var w := _smooth(t / LOST_RAMP)
	var breath := sin(_time * 2.2) * 0.5 + 0.5
	if grappled:
		if a.grapple_role != &"bottom":
			return
		p.v[FighterPose.NECK_ROT] += Vector3(0.42 + 0.04 * breath, 0.0, 0.0) * w
		p.v[FighterPose.SPINE_ROT] += Vector3(0.12 + 0.03 * breath, 0.0, 0.0) * w
		# Left hand onto the left thigh (between the thigh root and the foot goal).
		var hip := rig.fk_hip(p, 0)
		var thigh := hip.lerp(p.v[FighterPose.FOOT_L] as Vector3, 0.45) + Vector3(0.03, 0.09, 0.0)
		p.v[FighterPose.HAND_L] = (p.v[FighterPose.HAND_L] as Vector3).lerp(thigh, w)
		p.v[FighterPose.ELBOW_L] = (p.v[FighterPose.ELBOW_L] as Vector3).lerp(Vector3(0.8, 0.0, -0.6).normalized(), w)
		p.v[FighterPose.WRIST_L] = (p.v[FighterPose.WRIST_L] as Vector3).lerp(Vector3(0.4, 0.0, 0.0), w)
		# Right hand rubs the throat (below the chin, in front of the neck).
		var sh := rig.fk_shoulder(p, 1)
		var throat := sh + Vector3(0.12 + 0.015 * sin(_time * 3.1), 0.14, 0.14)
		p.v[FighterPose.HAND_R] = (p.v[FighterPose.HAND_R] as Vector3).lerp(throat, w)
		p.v[FighterPose.ELBOW_R] = (p.v[FighterPose.ELBOW_R] as Vector3).lerp(Vector3(-0.7, -0.7, 0.1).normalized(), w)
		return
	# Standing.
	var shake := sin(t * 5.0) * 0.22 * (1.0 - _smooth((t - 0.6) / 1.2)) * _smooth(t / 0.3)
	var shuffle := sin(t * TAU / 3.6)
	p.v[FighterPose.NECK_ROT] += Vector3(0.62, shake, 0.0) * w
	p.v[FighterPose.SPINE_ROT] += Vector3(0.14 + 0.03 * breath, 0.0, 0.0) * w
	p.v[FighterPose.CLAV_L] += Vector3(0.0, -0.05, 0.03) * w
	p.v[FighterPose.CLAV_R] += Vector3(0.0, -0.05, 0.03) * w
	p.v[FighterPose.ADD_HIP_POS] += Vector3(0.03 * shuffle, 0.035 - 0.01 * absf(shuffle), 0.0) * w
	p.v[FighterPose.ADD_HIP_ROT] += Vector3(0.0, 0.0, -0.04 * shuffle) * w
	for s in 2:
		var sg := 1.0 if s == 0 else -1.0
		# Unloaded foot comes onto its toes.
		p.v[FighterPose.FOOT_L_ROT + s] += Vector3(0.12 * maxf(-shuffle * sg, 0.0), 0.0, 0.0) * w
		# Hands on the hips (thumbs back, fingers forward), elbows out and back.
		var on_hip := rig.fk_hip(p, s) + Vector3(0.11 * sg, 0.11, -0.01)
		var ch := FighterPose.HAND_L + s
		p.v[ch] = (p.v[ch] as Vector3).lerp(on_hip, w)
		p.v[FighterPose.ELBOW_L + s] = (p.v[FighterPose.ELBOW_L + s] as Vector3).lerp(Vector3(sg, 0.0, -0.45).normalized(), w)
		p.v[FighterPose.WRIST_L + s] = (p.v[FighterPose.WRIST_L + s] as Vector3).lerp(Vector3(-0.5 * sg, 0.0, 0.0), w)
