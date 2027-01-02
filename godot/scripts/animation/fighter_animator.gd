class_name FighterAnimator
extends RefCounted
## Procedural fighter animation at render frequency, fed by interpolated simulation state
## (CombatAnimState) and the fighter-local ground velocity. Port of the prototype's
## AnimationController, in goal space (FighterPose) instead of joint angles:
##   1. Base: the archetype's guard stance (PoseLibrary.stance) + lean into the movement.
##   2. Strike layer: hand-made keys on smooth curves (StrikePoses), evaluated from strike
##      time and fitted to the opponent as he is drawn (StrikeContact): the glove arrives on his
##      skin in the step in which the simulation registers the hit, with the body standing
##      where the arm is long. Strike start/change/cancel cross-fades over STRIKE_XFADE.
##   3. Block layer: high guard delta weighted by anim.block (damped while striking).
##   4. Locomotion: step-drag footwork (_locomotion). Planted feet are pinned to the mat, each
##      step is planned for where the body will be when the foot lands, hips, chest and guard
##      ride over the steps. Works for any direction (forward, back, lateral, pushed or held)
##      because it is driven by the way the body really made since the last frame.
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
## How much earlier / later (frames per frame) the moment of contact may be put while a strike is on
## its way.
const SHARE_HASTE := 0.3
const SHARE_WAIT := 0.6
## Cross-fade added per rad the hips have to turn back (a spinning kick cut short), s.
const XFADE_TURN := 0.06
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
## Striking a downed fighter, and the reactions of the one on the mat (_on_the_mat).
var follows := FollowPoses.new()
var _fu_on := false
var _mat_ko := false
var _mat_hit := 0.0
var _mat_seq := 0
var _mat_cover := 0.0
## How far the kick from the back has taken the foot and the hips: goes back from there when it is broken off.
var _mat_foot := Vector3.ZERO
var _mat_hips := Vector3.ZERO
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
var _xfade_len := STRIKE_XFADE
var _strike_env := 0.0
var _kick_env := 0.0
## 1 in a hold other than the clinch: its poses place the feet.
var _hold_env := 0.0
var _bounce_amp := 0.0
var _bounce_hz := 1.0
## Bounce on the balls of the feet: heel lift scale (style), tempo drift, ankle-to-ball
## distance and height of each foot (rest).
var _heels := 0.0
var _bounce_jitter := 1.6
var _ball_len: Array[float] = [0.13, 0.13]
var _ball_off: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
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
## The pose goes over this long (s) when it ends (draw, next round).
const LOST_OUT := 0.5
var _lost_t := 0.0
var _lost_w := 0.0
## At ease (CombatAnimState.at_ease, EasePose): weight (x) with its velocity, base pose of this
## frame, whether the feet stand and walk at ease, and how much each hand is on the hip.
var ease_pose := EasePose.new()
const EASE_IN := 5.5
const EASE_OUT := 11.0
const HIPS_AFTER := 0.6
var _ease_s := Vector2.ZERO
var _base := FighterPose.new()
var _loose := false
var _stand_t := 0.0
var _hips_s := Vector2.ZERO
## How far the right hand goes to the hip as well (some rest one hand only).
var _hips_r := 1.0
# Grapple bookkeeping (dead blend on changes, "was lying when the grapple started").
var _g_on := false
var _g_state: StringName = &""
var _g_role: StringName = &""
var _g_action: StringName = &""
## The last frame drawn: standing, lying or grappling.
var _g_last := FighterPose.new()
var _g_last_root := Transform3D.IDENTITY
## Fighter node (body units) at that frame, and the dead blend's start root in
## the world: when GrappleSystem moves the node at a state change (takedown landing in side
## control: 0.12 m and 14 deg in one frame) the blend starts from where the body really was.
var _g_last_node := Transform3D.IDENTITY
var _g_last_ok := false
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
## Knocked down out of a grapple he stood in (the clinch, a shot) or bent over the other one: the fall
## starts from the pose drawn last, not from the stance.
var _fall_held := false
var _fall_from := FighterPose.new()
const FALL_OFF_FENCE := 0.3
var _from_down := false
# Damage-state weights after a critically damped follow (x = value, y = velocity), so the
# rocked / doubled-over / limp layers ease in and out instead of switching in one frame,
# and fade into a fall instead of vanishing on its first frame.
var _rocked_s := Vector2.ZERO
var _body_s := Vector2.ZERO
var _limp_s := Vector2.ZERO
## Clock of the rocked wobble.
var _rock_t := 0.0
# Hit layer of this frame (delta pose); _hit_last_age detects a new hit (stagger start).
## Hit reactions (head / body / legs / blocked, body hurt and stun): scripts/animation/hit_reactions.gd.
var hit_reactions := HitReactions.new()
var _hit_d := FighterPose.new()
var _hit_prev := FighterPose.new()
var _hit_last_age := INF
# Strike: the fit to the opponent, his body as he was drawn last (his own frame; held while he
# slips a strike and from the moment it lands), the share of the active phase at which the
# strike arrives, the hip shift the feet step with and the curve's current values.
var strike_contact := StrikeContact.new()
var _opp_body := PackedVector3Array()
var _opp_stand := HurtProxy.new()
var _share := StrikeContact.SHARE_FREE
var _step_shift := Vector3.ZERO
var _smp := PackedVector3Array()
## Correction of the striking limb at the contact against its key pose (model space, for tests).
var contact_shift := Vector3.ZERO
## Hand / foot channel that lands, where it has to be and how exactly (_place_limb).
var _limb := -1
var _limb_goal := Vector3.ZERO
var _limb_w := 0.0
## Limb of the running strike (0 / 1 = left / right arm, 2 / 3 = left / right leg, -1 = none)
## and how much force is behind it (0..1): arms in its way are knocked aside (BodyCollision).
var strike_limb := -1
var strike_drive := 0.0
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
var clip_ko_enabled := false
var clip_layer_enabled := false
## UAL2 (docs/ual2_clips.md). `clip_getup_enabled`: LayToIdle as the get-up from the back
## (not after a KO); off by default, the hand-made get-up (DownPoses) measures better (max
## step 0.071 vs 0.104 m/frame, ends exactly on the stance). `clip_stagger_enabled`:
## Idle_Shield_Break on heavy unblocked head hits (strength >= STAGGER_MIN) and on the rocked
## onset (torso and neck only).
var clip_getup_enabled := false
var clip_stagger_enabled := false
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
	_hips_r = 0.0 if int(time_seed / 0.37 + 0.5) % 4 == 2 else 1.0
	_bounce_amp = float(lib.style.bounce)
	_bounce_hz = float(lib.style.bounce_hz)
	_heels = float(lib.style.get("heels", 0.0))
	_bounce_jitter = float(lib.style.get("jitter", 1.6))
	for s in 2:
		var bo: Vector3 = rig.rest_g[rig.b_ball[s]].origin - rig.rest_g[rig.b_foot[s]].origin
		_ball_off[s] = bo
		_ball_len[s] = maxf(Vector2(bo.x, bo.z).length(), 0.05)
		_ball_h[s] = bo.y
	downs.build(lib)
	grapples.build(lib, downs)
	follows.build(lib)
	ease_pose.build(lib)
	_base.assign(lib.stance)
	hit_reactions.setup(lib)
	pose.assign(lib.stance)
	_smp.resize(FighterPose.COUNT)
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
	return _follow_at(s, target, dt, 6.0 if slow else (11.0 if target > s.x else 9.0))


static func _follow_at(s: Vector2, target: float, dt: float, w: float) -> Vector2:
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
	_way = vel * dt
	if anim != null:
		_yaw_now = anim.self_yaw
		# In the cage: the way the body really went (shooting in, pushed, held by the fence,
		# between two simulation steps), so that planted feet stay on their spot and the steps
		# fit whatever moves him.
		if anim.cage_inradius > 0.0:
			if _pos_prev != Vector3.INF:
				_way = Basis(Vector3.UP, -anim.self_yaw) * (anim.self_pos - _pos_prev) / _height
				if dt > 1e-3 and _way.length() < SET_SPEED / _height * dt:
					vel = _way / dt
			_pos_prev = anim.self_pos
		_g_node = Transform3D(Basis(Vector3.UP, anim.self_yaw), anim.self_pos / _height)
	_loco_vel = vel
	# Shooting in: the way that is left to the opponent's legs.
	_lunge = Vector3.ZERO
	_level = anim != null and anim.grapple_action in [&"shoot", &"stuffed", &"sprawl"]
	if anim != null and anim.grapple_action == &"shoot" and anim.opp_valid:
		var gap := anim.opp_pos.length()
		var left := minf(gap - maxf(GrappleData.SHOOT_STOP, 2.0 * FighterMovement.BODY_RADIUS),
				GrappleData.SHOOT_SPEED * (anim.grapple_action_len - anim.grapple_action_time))
		if left > 0.001:
			_lunge = anim.opp_pos * (left / (gap * _height))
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
	var hold := anim != null and anim.grapple != &"" and anim.grapple != &"clinch"
	_hold_env += ((1.0 if hold else 0.0) - _hold_env) * ke
	_strike_hold = 1.0 if striking else _strike_hold * exp(-dt / 0.1)
	var block := clampf(anim.block, 0.0, 1.0) if anim != null else 0.0

	# 1. Base stance + lean.
	var p := pose
	_at_ease(dt, speed, anim)
	p.assign(_base)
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
	# The clock of the simulation: the hurt volumes wobble along (HurtProxy.T_ROCKED).
	_rock_t = anim.rocked_time if anim != null and anim.rocked_time >= 0.0 else _rock_t + dt
	_limp_s = _follow(_limp_s, 0.0 if anim == null else clampf(anim.limp, 0.0, 1.0), dt, false)

	# 4. Locomotion (limp: asymmetric gait).
	_limp = clampf(_limp_s.x, 0.0, 1.0)
	if anim != null:
		_limp_leg = anim.limp_leg
	_calm = 1.0 - block
	_locomotion(dt, speed, p)

	if _ease_s.x > 0.001:
		# Going backwards the arms hardly swing.
		var on_hips := clampf(_hips_s.x, 0.0, 1.0)
		ease_pose.arms(p, clampf(_ease_s.x, 0.0, 1.0), (_off(0).z - _off(1).z) * (0.65 + 0.35 * _dir.z),
				Vector2(on_hips, on_hips * _hips_r))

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
	_place_limb(p)

	# 8. Down states replace the pose.
	if anim != null and anim.down_state != &"":
		if not _was_down:
			# New down episode. Only one that starts with a fall gets the Death01 collapse;
			# one that starts lying (a ground TKO from a grapple state) is DownPoses' grounded
			# variant, crossfaded from the last grapple pose (world root kept).
			_dn_fell = anim.down_state == &"falling"
			_dn_x = 0.0 if (_g_on and not _dn_fell) else DOWN_XFADE
			_fall_held = _dn_fell and _g_last_ok and (_g_on or _fu_on or _g_fix_t < GRAPPLE_FIX_TIME)
			if _fall_held:
				_fall_from.assign(_g_last)
				_upright(_fall_from, _g_node.affine_inverse() * _g_last_node * _g_last_root)
			if _dn_x < DOWN_XFADE:
				_dn_from.assign(_g_last)
				_dn_from_world = _g_last_node * _g_last_root
		elif anim.ko and not _mat_ko:
			# Knocked out on the mat (or on the way down): goes limp from the pose he has.
			_dn_fell = false
			_dn_x = 0.0
			_dn_from.assign(_g_last)
			_dn_from_world = _g_last_node * _g_last_root
		_mat_ko = anim.ko
		_g_on = false
		_g_fix_t = GRAPPLE_FIX_TIME
		_was_down = true
		_ease_on = false
		_standing.assign(_fall_from if _fall_held and anim.down_state != &"getting_up" else p)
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
		_on_the_mat(dt, p, anim)
		if anim.down_state != &"falling":
			_reset_steps()
		_keep_goals_above_floor(p)
		rig.floor_on = true
		rig.floor_plane = Plane(root_xf.basis.transposed() * Vector3.UP, -root_xf.origin.y)
		rig.apply(p)
		rig.floor_on = false
		_lift_root()
		_keep_in_cage(anim)
		_drawn(p)
		return

	# 8b. Bent over a downed opponent.
	if anim != null and anim.fu_stance != &"" and anim.grapple == &"" and _g_last_ok:
		follows.evaluate(dt, anim, p, _g_last, _g_last_node, _g_node, not _fu_on, _height)
		_fu_on = true
		_g_on = false
		_g_fix_t = GRAPPLE_FIX_TIME
		_was_down = false
		_reset_steps()
		if anim.fu_strike != &"":
			strike_limb = anim.fu_side + (2 if anim.fu_strike == &"fu_kick" else 0)
			strike_drive = smoothstep(0.5, 1.0, anim.fu_time / maxf(anim.fu_windup, 0.01))
		_keep_goals_above_floor(p)
		rig.floor_on = true
		rig.floor_plane = Plane(Vector3.UP, 0.0)
		rig.apply(p)
		rig.floor_on = false
		_lift_root()
		_drawn(p)
		return
	if _fu_on:
		_fu_on = false
		if anim == null or anim.grapple == &"":
			_start_fix(p)

	# 9. Grappling replaces the pose (standing layers added back by weight).
	var g_on := anim != null and (anim.grapple != &"" or GrapplePoses.is_free_action(anim.grapple_action))
	_keep_feet_in_reach(p, dt, g_on)
	var low := false
	var limbs := 4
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
		elif _ease_on and _ease_rest and anim != null and (anim.at_ease > 0.0 or anim.strike == &""):
			# An elbow may still be on its way: after the bell the arms go on down, and out of a clinch it
			# can have further to go than the hand. (The legs walk already.)
			limbs = 4 if anim.at_ease > 0.0 else 2
			low = true
	if low:
		_keep_goals_above_floor(p)
		_ease_limbs(dt, p, anim, limbs)
		if g_on:
			grapples.clinch.fence_arms(p)
		rig.floor_on = true
		rig.floor_plane = Plane(root_xf.basis.transposed() * Vector3.UP, -root_xf.origin.y)
		rig.apply(p)
		rig.floor_on = false
		_lift_root()
	else:
		_ease_on = false
		rig.apply(p)
		floor_clearance = 1.0
		_drawn(p)


## On the mat (FollowUpSystem): hands up in front of the head, the head knocked about by the strikes
## that land, a kick up from the back.
func _on_the_mat(dt: float, p: FighterPose, a: CombatAnimState) -> void:
	var cover := a.block if a.down_state == &"down" and not a.ko else 0.0
	_mat_cover += (cover - _mat_cover) * (1.0 - exp(-14.0 * dt))
	if _mat_cover > 0.01:
		downs.cover(p, _mat_cover)
	if a.hit_seq != _mat_seq:
		_mat_seq = a.hit_seq
	# (The hit that dropped him belongs to the fall.)
	var since := a.down_time + (DownPoses.FALL_TIME if a.down_state != &"falling" else 0.0)
	if a.hit_zone != &"" and a.hit_age < 0.45 and a.hit_age < since - 0.02:
		var e := _smooth(a.hit_age / 0.04) * exp(-maxf(a.hit_age - 0.04, 0.0) / 0.11) * (0.5 + a.hit_strength) \
				* (0.35 if a.hit_blocked else 1.0)
		if a.hit_zone == &"head":
			var sg := signf(a.hit_side) if absf(a.hit_side) > 0.05 else 1.0
			p.v[FighterPose.NECK_ROT] += Vector3(-0.12, -0.75 * sg, -0.35 * sg) * e
			p.v[FighterPose.SPINE_ROT] += Vector3(0.05, -0.16 * sg, -0.08 * sg) * e
		else:
			p.v[FighterPose.SPINE_ROT] += Vector3(0.38, 0.0, 0.0) * e
			p.v[FighterPose.NECK_ROT] += Vector3(0.3, 0.0, 0.0) * e
	if a.fu_strike == &"fu_upkick" and a.opp_valid:
		var u := a.fu_time / maxf(a.fu_windup, 0.01)
		var back := clampf((a.fu_time - a.fu_windup) / maxf(a.fu_len - a.fu_windup, 0.01), 0.0, 1.0)
		var inv := root_xf.affine_inverse()
		var home: Vector3 = p.v[FighterPose.FOOT_R]
		var hip := rig.fk_hip(p, 1)
		var hip_w := root_xf * hip
		var at := (a.opp_pos + Vector3(0.0, 0.98 * a.opp_height, 0.0)) / _height
		at += (hip_w - at).normalized() * 0.17
		var knee := hip_w + (at - hip_w).normalized() * 0.34
		var h := home.lerp(inv * knee, _smooth(u / 0.5)) if u < 0.5 else (inv * knee).lerp(inv * at, _smooth((u - 0.5) / 0.5))
		if u >= 1.0:
			h = (inv * at).lerp(home, _smooth(back))
		_mat_foot = h - home
		_mat_hips = inv.basis * Vector3(0.0, 0.09, 0.0) * sin(PI * clampf(a.fu_time / maxf(a.fu_len, 0.01), 0.0, 1.0))
	else:
		_mat_foot *= exp(-12.0 * dt)
		_mat_hips *= exp(-12.0 * dt)
	p.v[FighterPose.FOOT_R] += _mat_foot
	p.v[FighterPose.HIP_POS] += _mat_hips


## Grapple pose: key pose from GrapplePoses + live standing layers + ground layers + the
## dead blend after state / role / action changes.
func _grapple(dt: float, p: FighterPose, a: CombatAnimState) -> void:
	if not _g_on and _was_down:
		_from_down = true
	if _g_last_ok and (not _g_on or a.grapple != _g_state):
		grapples.start_from(_g_last, _g_last_root, _g_last_node, _time)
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
	if lw < 0.5:
		_reset_steps()  # on the ground: he gets up into the stance
	_apply_fix(dt, p)
	grapples.clinch.fence(a, p)
	_drawn(p)


## Keeps the frame just drawn: the next grapple state starts from there.
func _drawn(p: FighterPose) -> void:
	_g_last.assign(p)
	_g_last_root = root_xf
	_g_last_node = _g_node
	_g_last_ok = true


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
## (forward: lead foot, backward: rear foot, sideways and diagonally: the outside foot), the
## other foot follows and closes the stance again. Planted feet are pinned to the world: they
## move exactly against the body's way and turn, so they never slide.
##
## Rhythm (_gait): a step takes about 0.2 s, a whole cycle 0.5 s at a slow walk and 0.3 s at a
## run. The faster he goes, the longer the steps and the closer the second foot follows the
## first (at a run both are off the mat for a moment, a shuffle). Each step is planned for
## where the body will be when it lands (_ahead: speed and acceleration; _spin: turning), so
## the feet land in the stance when he stops; what is left over is set right a moment later.
const STEP_TIME := 0.15
const PIVOT_STEP := 0.45
## Walking at ease: time with both feet on the mat between two steps (s), and how far a standing
## foot lets the body turn over it before it turns along on its ball (rad).
const STROLL_BOTH := 0.07
const STROLL_TWIST := 0.6
## A planted foot further than this from its stance spot must step (leg reach).
const REACH_STEP := 0.35
## The second foot follows at the latest when it is this far off (m): no splits.
const DRAG_REACH := 0.22
## Share of a foot's way over the mat that lies in front of its stance spot.
const LEAD_AHEAD := 0.55
## Gap that stays between the feet along the way when the second foot closes the stance and
## the width that is kept (m): the feet never cross.
const FEET_GAP := 0.16
const MIN_WIDTH := 0.13
## Longest stride: the hips sink by this much at most to land a step (m).
const STRIDE_SINK := 0.045
## How fast a foot is pulled along in a shot (1/s).
const PULL := 8.0
## Off its stance spot by less than this a foot stays where it is when he stops (m); a bit more
## is set right after a moment.
const STOP_OFF := 0.065
const REST_OFF := 0.045
## Top walking speed (m/s) an acceleration is expected to lead to, braking (m/s2) when he stops
## and the deceleration from which on it counts as stopping.
const TOP_SPEED := 2.2
const BRAKE := 10.0
const STOP_AT := 6.0
## A longer way than this in one frame is a teleport (m). Faster than this (m/s) he did not walk
## but was set aside (a broken clinch): the feet stay on the mat and he steps after.
const TELEPORT := 0.4
const SET_SPEED := 6.0
## Heel lift of the foot that pushes off (m) and toe lift of the lead foot before it lands (rad).
const HEEL_PUSH := 0.045
const TOE_UP := 0.2
## Push-off of a step at ease, x HEEL_PUSH.
const STROLL_HEEL := 1.6
var _step_time := STEP_TIME
var _plant_time := 0.2
var _lag := 0.1
## Offset of each foot from its stance spot (body frame) and its turn against the body.
var _fo: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _f_yaw: Array[float] = [0.0, 0.0]
## Swing progress (-1 = planted), lift-off spot (pinned like a planted foot) and landing spot:
## _f_to = offset at the landing, _f_spot = where that is on the mat (pinned as well).
var _f_u: Array[float] = [-1.0, -1.0]
var _f_from: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _f_to: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _f_spot: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _f_yaw_from: Array[float] = [0.0, 0.0]
var _f_home: Array[bool] = [false, false]
var _moved: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _moved_yaw: Array[float] = [0.0, 0.0]
## Roll of each foot: 1 = heel up (push-off), -1 = toes up (before the landing).
var _f_roll: Array[float] = [0.0, 0.0]
## Stance spot shift of each foot asked by a punch (its reach-assist step), and the shift
## the last strike step went to.
var _strike_home: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _sh_land: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
## Step time of a strike step (lands by contact) and the second foot of a strike step
## (drags in once the first is DRAG_AT through its swing).
var _strike_step_t := -1.0
var _strike_drag := -1
const DRAG_AT := 0.25
## Per step: spot shift captured at lift-off, frames done / total (a step lasts a whole
## number of frames, so touchdown lands exactly on its planned world spot).
var _f_sh: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
## Step clock: elapsed and total swing time (s). The total is a whole number of frames at
## the lift-off dt (no partial last frame at a steady rate); progress runs on real time, so
## a short or time-scaled frame at lift-off (hit-stop, slow motion) cannot stretch a step.
var _f_e: Array[float] = [0.0, 0.0]
var _f_T: Array[float] = [1.0, 1.0]
## Strike shift each foot's current spot carries (blends from the old to the new one
## during a step); the hips' support centre leaves it out (the strike keys move the hips).
var _f_sh_from: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _sp: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _loco_dt := 1.0 / 60.0
## Leading foot of the current direction, time since it last lifted, the foot that follows it
## and how long ago the leader lifted; time without any step.
var _lead := 0
var _lead_dir := Vector3.ZERO
var _since := INF
var _drag := -1
var _drag_t := 0.0
var _rest_t := 0.0
var _both_t := 0.0
var _land := 0.0
## Roll towards the standing leg (-1..1) and the give of trunk and guard at a landing (m, m/s).
var _roll := 0.0
var _dip := 0.0
var _dip_v := 0.0
## 1 = loose guard, 0 = blocking.
var _calm := 1.0
const DIP_W := 21.0
const DIP_Z := 0.32
const DIP_KICK := 0.36
const HIP_TIP := 0.05
var _mid_s := Vector3.ZERO
var _sink := 0.0
## Body velocity and (smoothed) acceleration, its real way since the last frame (body frame)
## and its turn rate (rad/s).
var _loco_vel := Vector3.ZERO
var _loco_acc := Vector3.ZERO
var _vel_prev := Vector3.ZERO
var _way := Vector3.ZERO
var _spin := 0.0
## Braking: way of the body until it stands still (_stopping).
var _stopping := false
var _end := Vector3.ZERO
var _pos_prev := Vector3.INF
## Way that is left in a takedown shot (zero outside of one); down on the knees or sprawled in a
## shot, so no steps.
var _lunge := Vector3.ZERO
var _level := false
var _shot_step := false
var _pulled: Array[bool] = [false, false]
var _pull_v: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
## Lean into a start and back in a stop (acceleration as a share of the full one).
var _push := Vector3.ZERO
var _yaw_prev := INF
var _yaw_now := 0.0


## Rhythm at `v` m/s (`lat` = share of sideways travel, shorter steps): swing time, time on the
## mat and how long after the leading foot the other one lifts.
func _gait(v: float, lat: float) -> void:
	if _loose:
		# A stroll: one foot after the other, both on the mat for a moment in between.
		_step_time = clampf(0.45 - 0.04 * v, 0.34, 0.43) - 0.1 * clampf(absf(_spin) / 3.0, 0.0, 1.0)
		_plant_time = _step_time + 2.0 * STROLL_BOTH
		return
	_step_time = maxf(0.21 - 0.02 * v, 0.15)
	_plant_time = _plant_for(v) * (1.0 - 0.12 * lat)
	_lag = clampf(0.215 - 0.06 * v, 0.06, 0.19)


static func _plant_for(v: float) -> float:
	return maxf(0.35 - 0.1 * v, 0.12)


## Way of the body in the next `t` s: braking to a stand, speeding up to walking speed, or on
## as he goes.
func _ahead(t: float) -> Vector3:
	var v := _loco_vel
	var a := _loco_acc
	var s := v.length()
	if t <= 0.0 or s < 0.01:
		return Vector3.ZERO
	if _lunge != Vector3.ZERO:
		return _lunge.limit_length(GrappleData.SHOOT_SPEED / _height * t)
	if _stopping:
		var stop := minf(t, s * _height / BRAKE)
		return v * (stop - 0.5 * stop * stop * BRAKE / (_height * s))
	if a.length_squared() < 4.0 or a.dot(v) <= 0.0:
		return v * t
	var up := minf(t, maxf(TOP_SPEED / _height - s, 0.0) / a.length())
	return (v + a * (0.5 * up)) * up + (v + a * up) * (t - up)


## Speed of the body in `t` s (see _ahead).
func _speed_in(t: float) -> float:
	var s := _loco_vel.length()
	if s < 0.01:
		return s
	if _stopping:
		return maxf(s - BRAKE / _height * t, 0.0)
	return clampf(s + maxf(_loco_acc.dot(_loco_vel) / s, 0.0) * t, 0.0, maxf(s, TOP_SPEED / _height))


## Stance spot of foot `s` (on the mat, body frame) and its velocity as the body turns.
func _home(s: int) -> Vector3:
	var h: Vector3 = (ease_pose.pose if _loose else lib.stance).v[FighterPose.FOOT_L + s]
	return Vector3(h.x, 0.0, h.z)


## Way of a foot off its stance spot as the body rides with it: without the step of a punch, and
## without the jump of the spot itself when he goes at ease (that part goes with `_moved`).
func _off(s: int) -> Vector3:
	return _fo[s] - _sp[s] - _moved[s]


func _yaw_off(s: int) -> float:
	return _f_yaw[s] - _moved_yaw[s]


## Weight of the pose at ease and the base pose of this frame. The feet stay on the mat and step
## to their new spots.
func _at_ease(dt: float, speed: float, a: CombatAnimState) -> void:
	var free := a != null and a.down_state == &"" and a.grapple == &"" and a.fu_stance == &""
	var want := free and a.at_ease > 0.5 and a.strike == &""
	if not free:
		_ease_s = Vector2.ZERO
		_loose = false
	elif want != _loose:
		for s in 2:
			var ch := FighterPose.FOOT_L + s
			var from := lib.stance if want else ease_pose.pose
			var to := ease_pose.pose if want else lib.stance
			var d: Vector3 = from.v[ch] - to.v[ch]
			d.y = 0.0
			var dy: float = from.v[ch + 4].y - to.v[ch + 4].y
			_fo[s] += d
			_f_from[s] += d
			_f_spot[s] += d
			_moved[s] += d
			_f_yaw[s] += dy
			_f_yaw_from[s] += dy
			_moved_yaw[s] += dy
		_loose = want
	_ease_s = _follow_at(_ease_s, 1.0 if want else 0.0, dt, EASE_IN if want else EASE_OUT)
	if not want and _ease_s.x < 0.002:
		_ease_s = Vector2.ZERO
	for s in 2:
		_moved[s] *= exp(-(EASE_IN if want else EASE_OUT) * dt)
		_moved_yaw[s] *= exp(-(EASE_IN if want else EASE_OUT) * dt)
	_stand_t = _stand_t + dt if want and speed < 0.1 and absf(_spin) < 0.3 and _f_u[0] < 0.0 and _f_u[1] < 0.0 else 0.0
	_hips_s = _follow_at(_hips_s, 1.0 if _stand_t > HIPS_AFTER else 0.0, dt, 4.0)
	if _ease_s.x <= 0.0:
		_base.assign(lib.stance)
	else:
		ease_pose.body(_base, lib.stance, clampf(_ease_s.x, 0.0, 1.0), ease_pose.pose if _loose else lib.stance)


func _turn_vel(s: int) -> Vector3:
	var h := _home(s)
	return Vector3(h.z, 0.0, -h.x) * _spin


## Way of a stepping foot at `u` of its swing: off and onto the mat at no speed, even in between.
static func _swing(u: float) -> float:
	const R := 0.3
	const M := 1.0 / (1.0 - R)
	if u < R:
		return u * u * M / (2.0 * R)
	if u > 1.0 - R:
		return 1.0 - (1.0 - u) * (1.0 - u) * M / (2.0 * R)
	return (u - R * 0.5) * M


func _locomotion(dt: float, speed: float, p: FighterPose) -> void:
	var vel := _loco_vel
	_loco_dt = maxf(dt, 1e-4)
	# Kicks take the legs (the kick keys move the feet and return them to the stance), and so
	# do the holds.
	var free := (1.0 - _kick_env) * (1.0 - _hold_env)
	# Yaw since the last frame: planted feet stay where they are in the world (pivot).
	var dyaw := 0.0
	if _yaw_prev != INF:
		dyaw = wrapf(_yaw_now - _yaw_prev, -PI, PI)
	_yaw_prev = _yaw_now
	if absf(dyaw) > 0.6 or _way.length_squared() > TELEPORT * TELEPORT:
		# Teleport / reset: start from the stance.
		dyaw = 0.0
		_way = Vector3.ZERO
		_reset_steps()
	if dt > 1e-3:
		var acc := ((vel - _vel_prev) / dt).limit_length(40.0)
		_loco_acc += (acc - _loco_acc) * (1.0 - exp(-dt / 0.045))
		_vel_prev = vel
		_push += (_loco_acc.limit_length(12.0) / 11.0 - _push) * (1.0 - exp(-9.0 * dt))
		_spin += (clampf(dyaw / dt, -5.0, 5.0) - _spin) * (1.0 - exp(-dt / 0.05))
	var moving := speed > 0.05
	_stopping = moving and -_loco_acc.dot(vel) > STOP_AT / _height * speed
	_end = vel * (0.5 * speed * _height / BRAKE) if _stopping else Vector3.ZERO
	if _lunge != Vector3.ZERO:
		_stopping = true
		_end = _lunge
	var turn := Basis(Vector3.UP, -dyaw)
	var dirn := vel / speed if moving else Vector3.ZERO
	var sl := _home(0) - _home(1)
	_gait(speed, absf(dirn.x))
	_since += dt
	if moving:
		# Sideways counts more: diagonally the outside foot goes first and the stance opens
		# instead of the feet coming onto one line.
		var side := dirn.x * sl.x * 3.0 + dirn.z * sl.z
		if absf(side) > 0.06:
			_lead = 0 if side > 0.0 else 1
		if dirn.dot(_lead_dir) < 0.5:
			_since = INF
		_lead_dir = dirn
	else:
		_since = INF
	for s in 2:
		var home := _home(s)
		_f_from[s] = turn * (home + _f_from[s]) - home - _way
		_f_spot[s] = turn * (home + _f_spot[s]) - home - _way
		if _f_u[s] < 0.0:
			if _level and free > 0.5 and (s == 1 or _lunge == Vector3.ZERO or _shot_step and _fo[s].dot(_way) <= 0.0):
				# The rear foot of a shot is pulled in on its toes, the lead one after its step:
				# a critically damped spring that takes over at the speed of the mat.
				if not _pulled[s]:
					_pulled[s] = true
					_pull_v[s] = -_way / _loco_dt
				_pull_v[s] = (_pull_v[s] - _fo[s] * (PULL * PULL * dt)) / ((1.0 + PULL * dt) * (1.0 + PULL * dt))
				_fo[s] += _pull_v[s] * dt
				_f_yaw[s] *= exp(-PULL * dt)
				continue
			# Planted: pinned to the mat.
			_pulled[s] = false
			_fo[s] = turn * (home + _fo[s]) - home - _way
			_f_yaw[s] -= dyaw
			if _loose:
				var far := _yaw_off(s) - clampf(_yaw_off(s), -STROLL_TWIST, STROLL_TWIST)
				if far != 0.0:
					# He turns on the ball of the foot, so that stays where it is.
					var at := Basis(Vector3.UP, _base.v[FighterPose.FOOT_L_ROT + s].y + _f_yaw[s]) * _ball_off[s]
					var by := -far * (1.0 - exp(-10.0 * dt))
					_f_yaw[s] += by
					at -= Basis(Vector3.UP, by) * at
					_fo[s] += Vector3(at.x, 0.0, at.z)
			if free < 0.5:
				_fo[s] *= 1.0 - minf(1.0, 12.0 * dt)
				_f_yaw[s] *= 1.0 - minf(1.0, 12.0 * dt)
	if free > 0.5:
		_plan_steps(dt, speed, dirn)
	# Swing.
	for s in 2:
		var lift := 0.0
		if _f_u[s] >= 0.0:
			_f_e[s] += dt
			_f_u[s] = _f_e[s] / _f_T[s] if _f_T[s] - _f_e[s] > 1e-5 else 1.0
			var u := minf(_f_u[s], 1.0)
			var t_left := maxf(_f_T[s] - _f_e[s], 0.0)
			var ahead := _ahead(t_left)
			# The swing goes from the lift-off spot to the landing spot on the mat. A new plan
			# (change of speed or direction) moves that spot smoothly.
			var home := _home(s)
			var later := Basis(Vector3.UP, _spin * t_left)
			var spot := later * (home + _landing(s, t_left, ahead, dirn)) - home + ahead
			var to_spot := (spot - _f_spot[s]) * (1.0 - exp(-dt / 0.05))
			if _f_e[s] <= dt * 1.5:
				_f_spot[s] = spot
			elif _level:
				_f_spot[s] += to_spot
			else:
				_f_spot[s] += to_spot.limit_length(2.5 * dt * clampf((1.0 - u) / 0.4, 0.0, 1.0))
			_f_to[s] = later.transposed() * (home + _f_spot[s] - ahead) - home
			var w := _swing(u)
			_fo[s] = _f_from[s].lerp(_f_spot[s], w)
			_sp[s] = _f_sh_from[s].lerp(_f_sh[s], w)
			_f_yaw[s] = lerpf(_f_yaw_from[s], 0.0, _smooth(u))
			lift = sin(PI * pow(u, 0.85)) * (0.035 + 0.011 * minf(speed, 3.0)) * (1.0 if s == _lead else 0.65)
			if _loose and _f_home[s]:
				lift *= 0.6
			if _f_u[s] >= 1.0:
				_f_u[s] = -1.0
				_land = 1.0
				_dip_v -= DIP_KICK * clampf(speed / 1.5, 0.35, 1.0)
		if _f_u[s] < 0.0:
			_sp[s] = _f_sh[s]
		p.v[FighterPose.FOOT_L + s] += (_fo[s] + Vector3(0.0, lift, 0.0)) * free
		p.v[FighterPose.FOOT_L_ROT + s] += Vector3(0.0, _f_yaw[s] * free, 0.0)
		_roll_foot(dt, s, speed, dirn, free, p)
	_ride(dt, speed, sl, free, p)


## Both feet on their stance spots.
func _reset_steps() -> void:
	for s in 2:
		_fo[s] = Vector3.ZERO
		_f_yaw[s] = 0.0
		_f_u[s] = -1.0
		_f_roll[s] = 0.0
	_drag = -1
	_sink = 0.0


## Where the stepping foot `s` lands (offset from its stance spot, body frame at the landing in
## `t_left` s; `ahead` = way of the body until then).
func _landing(s: int, t_left: float, ahead: Vector3, dirn: Vector3) -> Vector3:
	var to := _f_sh[s]
	if _f_home[s]:
		return to
	if _level and (s == 1 or _lunge == Vector3.ZERO):
		return to
	if _stopping:
		# Into the stance where he comes to stand.
		return to + _end - ahead
	var o := 1 - s
	var v := _speed_in(t_left)
	var plant := _plant_time if _loose else _plant_for(v) * (1.0 - 0.12 * absf(dirn.x))
	# Offset of the other foot at that time.
	var ho := _home(o)
	var there := Basis(Vector3.UP, -_spin * t_left) * (ho + _fo[o] - ahead) - ho
	if _f_u[o] >= 0.0:
		var t_o := maxf(_f_T[o] - _f_e[o], 0.0)
		there = _f_to[o] - (ahead - _ahead(t_o)) if t_left > t_o else _f_to[o]
	to += _turn_vel(s) * (LEAD_AHEAD * plant)
	var stride := LEAD_AHEAD * v * plant
	if s != _lead and not _loose:
		# The second foot closes the stance.
		stride = minf(stride, (there - _f_sh[o]).dot(dirn) + maxf(absf((_home(0) - _home(1)).dot(dirn)) - FEET_GAP, 0.0))
	to += dirn * stride
	# Side by side at the closest, not onto the line of the other foot.
	var sgn := 1.0 if s == 0 else -1.0
	var hs := _home(s)
	to.x += maxf(MIN_WIDTH - sgn * (hs.x + to.x - ho.x - there.x), 0.0) * sgn
	# No further than the leg reaches with the hips a little lower.
	var hip: Vector3 = _base.v[FighterPose.HIP_POS] + (rig.hip_joint_pos[s] - rig.pelvis_pos)
	var h: float = hip.y - STRIDE_SINK - _base.v[FighterPose.FOOT_L + s].y
	var reach := rig.max_leg_reach(s) * REACH_KEEP
	var out := Vector3(hs.x + to.x - hip.x, 0.0, hs.z + to.z - hip.z)
	var far := out.length() - sqrt(maxf(reach * reach - h * h, 0.01))
	if far > 0.0:
		to -= out.normalized() * far
	return to


## Starts the steps that are due.
func _plan_steps(dt: float, speed: float, dirn: Vector3) -> void:
	# Errors are measured from each foot's spot: the stance spot shifted by a punch's step.
	var sh := _strike_home
	var swinging := _f_u[0] >= 0.0 or _f_u[1] >= 0.0
	var moving := speed > 0.05
	_rest_t = 0.0 if moving or swinging else _rest_t + dt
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
		return
	if not swinging and (want[0] or want[1]):
		# The lead foot (larger shift) first.
		var s := 0 if (want[0] and (not want[1] or sh[0].length() - _sh_land[0].length() >= sh[1].length() - _sh_land[1].length())) else 1
		_sh_land[s] = sh[s]
		_start_step(s, false, _strike_step_t)
		if want[1 - s]:
			_strike_drag = 1 - s
		_drag = -1
		return
	if _drag >= 0 and not _level:
		# The second foot of a step: _lag after the first, or once that one has landed.
		_drag_t += dt
		if _f_u[_drag] < 0.0:
			var e := _fo[_drag] - sh[_drag]
			if _drag_t >= (0.08 if _stopping else _lag) or _f_u[1 - _drag] < 0.0 or e.length() > DRAG_REACH:
				if not _stopping or (e - _end).length() > STOP_OFF:
					_start_step(_drag, moving)
				_drag = -1
			return
		_drag = -1
	var err := [_fo[0] - sh[0], _fo[1] - sh[1]]
	if _level:
		# Shot: one deep step of the lead foot to where the shot ends.
		var left := _lunge.length() * _height / GrappleData.SHOOT_SPEED
		if _f_u[0] < 0.0 and left > 0.05 and not _shot_step:
			_start_step(0, true, clampf(left * 0.7, 0.1, 0.25))
			_shot_step = true
		return
	_shot_step = false
	if swinging:
		_both_t = 0.0
		return
	_both_t += dt
	if _loose and moving and not _stopping:
		# At ease: the foot that is further behind goes next.
		var b0 := (err[0] as Vector3).dot(dirn)
		var b1 := (err[1] as Vector3).dot(dirn)
		var s := 0 if b0 < b1 else 1
		if minf(b0, b1) < -0.03 and _both_t >= STROLL_BOTH - dt * 0.5:
			_lead = s
			_start_step(s, true)
		elif absf(_f_yaw[0]) > PIVOT_STEP or absf(_f_yaw[1]) > PIVOT_STEP:
			_start_step(0 if absf(_f_yaw[0]) > absf(_f_yaw[1]) else 1, true)
		return
	if moving and not _stopping:
		# The leader goes again when its time on the mat is over (the body has moved on past
		# it); at once when he starts to move or turns round. The other foot goes on its own
		# only when it was left far behind.
		for k in 2:
			var s := _lead if k == 0 else 1 - _lead
			var e: Vector3 = err[s]
			var v := _loco_vel + _turn_vel(s)
			var along := e.dot(v.normalized())
			var off := (e - v.normalized() * along).length()
			var due := along < -0.26
			if k == 0:
				due = along < -(1.0 - LEAD_AHEAD) * v.length() * _plant_time \
						or (along < -0.03 and _since > _step_time + _plant_time) \
						or (along < -0.015 and _since == INF)
			if due or off > 0.14 or absf(_f_yaw[s]) > PIVOT_STEP or e.length() > REACH_STEP - 0.07 * absf(dirn.x):
				_start_step(s, true)
				_since = 0.0
				if k == 0:
					_drag = 1 - s
					_drag_t = 0.0
				return
		return
	# Standing, or coming to a stand (_end = the way that is left): a foot far off its stance
	# spot steps there, the further one first; small leftovers wait a moment.
	var off0 := (err[0] - _end as Vector3).length() + absf(_f_yaw[0]) * 0.1
	var off1 := (err[1] - _end as Vector3).length() + absf(_f_yaw[1]) * 0.1
	var limit := STOP_OFF if _rest_t < 0.3 else REST_OFF
	if maxf(off0, off1) > limit:
		var s := 0 if off0 >= off1 else 1
		var turning := absf(_spin) > 0.3
		_start_step(s, _stopping or turning)
		if minf(off0, off1) > limit and not turning:
			_drag = 1 - s
			_drag_t = 0.0


## Roll of a foot: the heel leaves the mat as the body moves on over the ball (push-off) and
## the lead foot comes down heel first when he steps forward.
func _roll_foot(dt: float, s: int, speed: float, dirn: Vector3, free: float, p: FighterPose) -> void:
	var want := 0.0
	var u := _f_u[s]
	if u < 0.0:
		if _loose:
			want = clampf((-_off(s).dot(dirn) - 0.1) / 0.2, 0.0, 1.0) * STROLL_HEEL
		else:
			var behind := -(_fo[s] - _moved[s]).z
			if s != _lead:
				behind = maxf(behind, -(_fo[s] - _moved[s]).dot(dirn) * 0.7)
			want = clampf((behind - 0.04) / 0.13, 0.0, 1.0)
	elif u < 0.4:
		want = maxf(_f_roll[s], 0.0)
	elif u > 0.6 and (s == 0 or _loose) and dirn.z > 0.3 and not _f_home[s]:
		want = -dirn.z * minf(speed / 1.6, 1.0)
	_f_roll[s] += (want - _f_roll[s]) * (1.0 - exp(-26.0 * dt))
	var r := _f_roll[s] * free
	if r > 0.01:
		_heel_up(p, s, HEEL_PUSH * r)
	elif r < -0.01:
		p.v[FighterPose.FOOT_L_ROT + s] += Vector3(TOE_UP * r, 0.0, 0.0)
		p.v[FighterPose.FOOT_L + s] += Vector3(0.0, 0.05 * sin(-TOE_UP * r), 0.0)


## The body over the steps: the weight goes onto the foot that stands, the hips rise while he
## is between two steps and sink as a foot takes the weight, they turn with the stepping leg
## and the chest turns against them; he leans into a start and back in a stop.
func _ride(dt: float, speed: float, sl: Vector3, free: float, p: FighterPose) -> void:
	var sw0 := 0.15 if _f_u[0] >= 0.0 else 1.0
	var sw1 := 0.15 if _f_u[1] >= 0.0 else 1.0
	# Support centre: a swinging foot carries little weight, so the hips move over the
	# planted one (keeps it in reach).
	var mid := (_off(0) * sw0 + _off(1) * sw1) / (sw0 + sw1)
	_mid_s = _mid_s.lerp(mid, 1.0 - exp(-18.0 * dt))
	mid = _mid_s * lerpf(0.6, 0.25, _gait_w)
	var body := free * (1.0 - _strike_env)
	var air := 0.0
	for s in 2:
		if _f_u[s] >= 0.0:
			air += sin(PI * _f_u[s]) * 0.5
	var bob := (0.014 + 0.006 * minf(speed, 3.0)) * (air - 0.35) * _gait_w
	var side := (sw0 - sw1) / (sw0 + sw1)
	var sway := sl * (0.03 * side)
	if _loose:
		# The hips go over the standing foot, side to side.
		sway = Vector3(0.026 * side * _gait_w, 0.0, 0.0)
	p.v[FighterPose.ADD_HIP_POS] += Vector3(mid.x, -0.012 * _land, mid.z) * free
	p.v[FighterPose.ADD_HIP_POS] += (Vector3(0.0, bob, 0.0) + sway - _push * 0.02) * body
	# Stepping leg forward: that hip goes with it.
	var twist := clampf(_off(0).z - _off(1).z, -0.35, 0.35) * body
	p.v[FighterPose.ADD_HIP_ROT] += Vector3(0.0, (_yaw_off(0) + _yaw_off(1)) * 0.35 * free - twist * 0.3, 0.0)
	p.v[FighterPose.ADD_SPINE_ROT] += Vector3(_push.z * 0.07 * body,
			-(_yaw_off(0) + _yaw_off(1)) * 0.15 * free + twist * 0.2, -_push.x * 0.06 * body)
	# The upper body lives with the steps: the hips tip over the standing leg and the chest
	# rolls against them, trunk and guard give a little as a foot lands and swing back.
	_roll += (side - _roll) * (1.0 - exp(-16.0 * dt))
	_dip_v += (-_dip * DIP_W * DIP_W - 2.0 * DIP_Z * DIP_W * _dip_v) * minf(dt, 0.034)
	_dip += _dip_v * minf(dt, 0.034)
	var arms := body * _calm * (1.0 - clampf(_ease_s.x, 0.0, 1.0))
	p.v[FighterPose.ADD_HIP_ROT] += Vector3(0.0, 0.0, HIP_TIP * _roll * body)
	p.v[FighterPose.ADD_SPINE_ROT] += Vector3(-_dip * 1.6, 0.0, -1.7 * HIP_TIP * _roll) * body
	p.v[FighterPose.NECK_ROT] += Vector3(_dip * 1.2, 0.0, HIP_TIP * 0.7 * _roll) * body
	for s in 2:
		# The hand opposite to the stepping leg goes forward.
		var pump := twist * (-0.045 if s == 0 else 0.045)
		p.v[FighterPose.HAND_L + s] += Vector3(0.0, _dip, pump) * arms
	_land *= exp(-dt / 0.09)


## Planted feet out of leg reach (long stride, lunge, the pelvis riding over the other
## foot) would make the IK lift the ankle off the mat and drag it. Instead the pelvis sinks just
## enough that both planted feet can be reached (the knees take it), and it is down there
## already when a stepping foot lands. The heel of a foot behind him comes up first
## (HEEL_REACH at most). In a hold (`held`) the hold's pose has the hips down: only ease out.
const REACH_KEEP := 0.985
const HEEL_REACH := 0.06


func _keep_feet_in_reach(p: FighterPose, dt: float, held: bool) -> void:
	var hip: Vector3 = p.v[FighterPose.HIP_POS] + p.v[FighterPose.ADD_HIP_POS]
	var now := 0.0
	var soon := 0.0
	for s in 2:
		var foot: Vector3 = p.v[FighterPose.FOOT_L + s]
		var y0: float = _base.v[FighterPose.FOOT_L + s].y
		if held:
			break
		if _f_u[s] < 0.0:
			if foot.y - y0 > 0.11 or _reach_drop(hip, foot, s) <= 0.0:
				continue
			if foot.z < hip.z:
				# The smallest lift that reaches (halving steps).
				var rot: Vector3 = p.v[FighterPose.FOOT_L_ROT + s]
				var lo := 0.0
				var hi := HEEL_REACH
				for i in 6:
					var m := _heel(rot, s, (lo + hi) * 0.5)
					if _reach_drop(hip, foot + Vector3(m.x, m.y, m.z), s) > 0.0:
						lo = (lo + hi) * 0.5
					else:
						hi = (lo + hi) * 0.5
				_heel_up(p, s, hi)
				foot = p.v[FighterPose.FOOT_L + s]
			now = maxf(now, _reach_drop(hip, foot, s) * (1.0 - _smooth((foot.y - y0 - 0.1) / 0.06)))
		elif _f_u[s] > 0.25 and not _f_home[s]:
			var at := _home(s) + _f_to[s]
			soon = maxf(soon, _reach_drop(hip, Vector3(at.x, y0, at.z), s) * _smooth((_f_u[s] - 0.25) / 0.6))
	# Down in time, up again without haste.
	var want := maxf(now, soon)
	_sink += (want - _sink) * (1.0 - exp(-(45.0 if want > _sink else 20.0) * dt))
	_sink = maxf(_sink, now)
	if _sink > 1e-4:
		p.v[FighterPose.ADD_HIP_POS] += Vector3(0.0, -minf(_sink, 0.12), 0.0)


## How much lower the hips (`hip` = pelvis) have to be for leg `s` to reach `foot`.
func _reach_drop(hip: Vector3, foot: Vector3, s: int) -> float:
	var reach := rig.max_leg_reach(s) * REACH_KEEP
	var d := foot - hip - (rig.hip_joint_pos[s] - rig.pelvis_pos)
	var h2 := d.x * d.x + d.z * d.z
	if h2 >= reach * reach or d.length_squared() <= reach * reach:
		return 0.0
	return -d.y - sqrt(reach * reach - h2)


## A sore leg carries him only briefly: the other foot hurries, the sore one is slow.
func _start_step(s: int, moving: bool, t_step := -1.0) -> void:
	_f_u[s] = 0.0
	_f_sh_from[s] = _f_sh[s]
	_f_e[s] = 0.0
	var fdt := clampf(_loco_dt, 1.0 / 240.0, 1.0 / 30.0)
	var t := t_step if t_step > 0.0 else _step_time * (1.0 + _limp * (0.15 if s == _limp_leg else -0.25))
	_f_T[s] = maxf(1.0, roundf(t / fdt)) * fdt
	_f_sh[s] = _strike_home[s]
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
	var tense := 1.0 - clampf(_ease_s.x, 0.0, 1.0)
	var amp := _bounce_amp * tense * (1.0 + _bounce_jitter * 0.28 * nz.get_noise_1d(t * 0.17 + 31.0))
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
	if tense < 1.0:
		# Out of breath: chest and shoulders go with every breath.
		var deep := sin(t * TAU * 0.55) * (1.0 - tense)
		p.v[FighterPose.ADD_SPINE_ROT] += Vector3(-0.03 * deep, 0.0, 0.0)
		p.v[FighterPose.CLAV_L] += Vector3(0.0, 0.05 * deep, 0.0)
		p.v[FighterPose.CLAV_R] += Vector3(0.0, 0.05 * deep, 0.0)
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
		_heel_up(p, s, (HEEL_BASE + HEEL_BOUNCE * h) * _heels * w * (1.0 - clampf(_ease_s.x, 0.0, 1.0)))


## Raises the heel of foot `s` by `lift` (m) over the ball.
func _heel_up(p: FighterPose, s: int, lift: float) -> void:
	var m := _heel(p.v[FighterPose.FOOT_L_ROT + s], s, lift)
	p.v[FighterPose.FOOT_L + s] += Vector3(m.x, m.y, m.z)
	p.v[FighterPose.FOOT_L_ROT + s] += Vector3(m.w, 0.0, 0.0)
	var tz: Vector3 = p.v[FighterPose.TOES]
	if s == 0:
		tz.x += TOE_SIGN * m.w
	else:
		tz.y += TOE_SIGN * m.w
	p.v[FighterPose.TOES] = tz


## Way of the ankle (xyz) and change of the pitch (w) as the heel of foot `s` (turned by
## `rot`) comes up by `lift` over the ball.
func _heel(rot: Vector3, s: int, lift: float) -> Vector4:
	var L := _ball_len[s]
	var hb := _ball_h[s]
	# Pitch already in the pose (rear foot): extra pitch so the ankle rises by `lift`.
	var th0 := rot.x
	var y0 := L * sin(th0) + hb * (1.0 - cos(th0))
	var th := asin(clampf((y0 + lift) / L, -0.9, 0.9))
	var y1 := L * sin(th) + hb * (1.0 - cos(th))
	var z0 := -hb * sin(th0) + L * (1.0 - cos(th0))
	var z1 := -hb * sin(th) + L * (1.0 - cos(th))
	return Vector4(sin(rot.y) * (z1 - z0), y1 - y0, cos(rot.y) * (z1 - z0), th - th0)


const TOE_SIGN := -1.0


## How much of a strike's follow-through is played: it hits nothing, lands clean, is blocked.
## A shin stays on the leg or the ribs it landed on, a fist goes on with the head. A sole or a
## heel pushes him away: the target moves with him, on top of that it only sinks in a little.
const FOLLOW: Array[float] = [1.5, 1.0, 0.3]
const FOLLOW_SHIN: Array[float] = [1.5, 0.45, 0.2]
const FOLLOW_PUSH: Array[float] = [1.5, 0.5, 0.2]
## The ankle of a push kick bends at most this much to keep the sole flat on him (rad).
const ANKLE_GIVE := 0.6
## Smallest step a punch makes (m).
const PUNCH_STEP_MIN := 0.03
## Lift of a kick's support foot on its way out and back, x the way.
const KICK_STEP_LIFT := 0.45


## Remembers the opponent as he is drawn and places him in front of the strike. False when
## there is none to aim at.
func _see_opponent(anim: CombatAnimState) -> bool:
	if anim == null or not anim.opp_valid or anim.grapple != &"":
		return false
	if _opp_body.is_empty() or (anim.opp_evade <= 0.0 and (anim.strike == &"" or anim.strike_landed == 0)):
		if anim.opp_body.is_empty():
			_opp_stand.stand(anim.opp_guard)
			_opp_body = _opp_stand.body
		else:
			_opp_body = anim.opp_body.duplicate()
	if anim.strike == &"":
		return false
	var c := strike_contact
	c.place(_opp_body, anim.opp_pos, anim.opp_yaw, anim.opp_height, _height)
	# Once it has landed it is clear whether on the guard or past it.
	c.guard = anim.opp_guard if anim.strike_landed == 0 else anim.strike_landed - 1.0
	c.evade = anim.opp_evade
	return true


## Strike layer: delta from the stance, evaluated directly from strike time, cross-faded
## from the previous output when the strike starts, changes or ends.
func _build_strike(dt: float, anim: CombatAnimState) -> void:
	var id: StringName = anim.strike if anim != null else &""
	var low: bool = id != &"" and anim.level == &"body" and bool(StrikeData.STRIKES[id].can_target_body)
	var time: float = anim.strike_time if anim != null else 0.0
	var out := _strike_out
	var from := _strike_from
	var fresh: bool = id != _last_strike or low != _last_body or (id != &"" and time < _last_time - 1e-4)
	if fresh:
		from.assign(out)
		_xfade = 0.0
		_xfade_len = STRIKE_XFADE + XFADE_TURN * absf(_unwind(from))
		_last_strike = id
		_last_body = low
	_last_time = time
	_xfade += dt
	var xw := _smooth(_xfade / _xfade_len)
	contact_shift = Vector3.ZERO
	_limb = -1
	strike_limb = -1
	strike_drive = 0.0
	var seen := _see_opponent(anim)
	if id == &"":
		out.set_zero()
		if xw < 1.0:
			out.add_scaled(from, 1.0 - xw)
		return

	var def: Dictionary = StrikeData.STRIKES[id]
	var keys: StrikePoses.Keys = lib.strikes[id]
	if low and keys.body != null:
		keys = keys.body
	var sc := strike_contact
	var ts := maxf(0.05, anim.strike_time_scale)
	# When it arrives: in the step in which the simulation registers the hit.
	if anim.strike_share >= 0.0:
		_share = anim.strike_share
	elif fresh or time < StrikeContact.contact_time(def, ts, _share):
		var to := sc.sim_share(def, low, ts) if seen else StrikeContact.SHARE_FREE
		if not fresh:
			# The forecast goes in whole steps and may waver by one while the limb is on its way:
			# he does not skip ahead for that, or the limb would do two frames' way in one.
			var frame := dt / (float(def.active) * ts)
			to = clampf(to, _share - SHARE_HASTE * frame, _share + SHARE_WAIT * frame)
		_share = to
	var u := StrikeContact.phase_u(def, ts, time, _share)
	var push: bool = keys.is_kick and float(StrikeContact.SPEC[id].up) <= 0.0
	var w := keys.track.sample(StrikeContact.time_at(def, 1.0, u), _smp, push and anim.strike_landed > 0)
	# Where it lands and how far the body goes with it.
	var shift := Vector3.ZERO
	var rest := Vector3.ZERO
	if seen:
		sc.solve(def, low, keys.root, keys.target, keys.lunge)
		shift = sc.shift
		rest = sc.target - keys.target - shift
	if fresh:
		_step_shift = shift
	contact_shift = (shift + rest) * w.x

	var st := lib.stance
	var side := keys.side
	var share := FOLLOW_PUSH if push else (FOLLOW_SHIN if keys.is_kick else FOLLOW)
	var follow: float = w.w * (share[anim.strike_landed] - 1.0)
	for i in FighterPose.COUNT:
		out.v[i] = _smp[i] + keys.follow[i] * follow
	out.v[FighterPose.HIP_POS] += shift * w.y
	var hip: Vector3 = st.v[FighterPose.HIP_POS] + out.v[FighterPose.HIP_POS]
	var hip_rot: Vector3 = st.v[FighterPose.HIP_ROT] + out.v[FighterPose.HIP_ROT]
	# The hands ride on the chest.
	var ch := rig.fk_chest(hip, hip_rot, st.v[FighterPose.SPINE_ROT] + out.v[FighterPose.SPINE_ROT])
	for s in 2:
		var hand := ch * (keys.base[FighterPose.HAND_L + s] + out.v[FighterPose.HAND_L + s])
		var pole := ch.basis * (keys.base[FighterPose.ELBOW_L + s] + out.v[FighterPose.ELBOW_L + s])
		if s == side and not keys.is_kick:
			if keys.is_elbow:
				# The point of the elbow goes there: the folded arm turns about the shoulder.
				var sh := rig.fk_shoulder_at(ch, st.v[FighterPose.CLAV_L + s] + out.v[FighterPose.CLAV_L + s], s)
				var q := Quaternion.IDENTITY.slerp(Quaternion((keys.target - keys.root).normalized(),
						(keys.target + rest - keys.root).normalized()), clampf(w.x, 0.0, 1.0))
				hand = sh + q * (hand - sh)
				pole = q * pole
			else:
				hand += rest * w.x
		out.v[FighterPose.HAND_L + s] = hand - st.v[FighterPose.HAND_L + s]
		out.v[FighterPose.ELBOW_L + s] = pole - st.v[FighterPose.ELBOW_L + s]
	var step: Vector2 = StrikeContact.SPEC[id].step
	if keys.is_kick:
		# Kicking foot from its hip; the support foot steps out and turns in the keys, lifted
		# while it travels.
		var way: Vector3 = keys.base[FighterPose.FOOT_L + side] + out.v[FighterPose.FOOT_L + side]
		if StrikeContact.TOE_IDS.has(id) and w.x > 0.0:
			# The sole lies flat on him from any distance: the ankle takes up the turn of the shin
			# and the lean of his trunk.
			var pole: Vector3 = st.v[FighterPose.KNEE_L + side] + out.v[FighterPose.KNEE_L + side]
			var a := rig.fk_shin(way, pole, side)
			var b := rig.fk_shin(way + rest * w.x, pole, side)
			var flex := wrapf(atan2(a.z, a.y) - atan2(b.z, b.y), -PI, PI) - sc.sole * w.x
			out.v[FighterPose.FOOT_L_ROT + side].x += clampf(flex, -ANKLE_GIVE, ANKLE_GIVE)
		out.v[FighterPose.FOOT_L + side] = rig.fk_hip_at(hip, hip_rot, side) + way + rest * w.x - st.v[FighterPose.FOOT_L + side]
		var o := 1 - side
		var stride: Vector3 = keys.feet[o]
		var adj := Vector3(shift.x, 0.0, maxf(shift.z * step.x, -stride.z))
		out.v[FighterPose.FOOT_L + o] += adj * w.z \
				+ Vector3(0.0, 4.0 * w.z * maxf(1.0 - w.z, 0.0) * (stride + adj).length() * KICK_STEP_LIFT, 0.0)
	elif def.get("airborne", false):
		# Both feet are in the air: they hang from the hips.
		for s in 2:
			out.v[FighterPose.FOOT_L + s] += shift * w.y
	else:
		# The step goes through the step planner (_locomotion): lifted and then planted in the
		# world. Only its horizontal part; heel and turn stay in the keys (the foot turns on its
		# ball, the ankle goes round it).
		var stepping := time < (float(def.startup) + float(def.active) + 0.35 * float(def.recovery)) * ts
		for s in 2:
			var fd := Vector3.ZERO
			if stepping:
				fd = keys.feet[s] + Vector3(_step_shift.x, 0.0, _step_shift.z) * step[s]
				fd.z = maxf(fd.z, 0.0)
				if fd.length() < PUNCH_STEP_MIN:
					fd = Vector3.ZERO
			_strike_home[s] = fd
			var r0: Vector3 = st.v[FighterPose.FOOT_L_ROT + s]
			var r1: Vector3 = r0 + out.v[FighterPose.FOOT_L_ROT + s]
			var about := Basis.from_euler(r0, EULER_ORDER_YXZ) * _ball_off[s] - Basis.from_euler(r1, EULER_ORDER_YXZ) * _ball_off[s]
			out.v[FighterPose.FOOT_L + s] = Vector3(about.x, out.v[FighterPose.FOOT_L + s].y, about.z)
		var tc := StrikeContact.contact_time(def, ts, _share)
		_strike_step_t = clampf(0.85 * (tc - time), 0.06, 0.2) if time < tc else -1.0
	if xw < 1.0:
		for i in FighterPose.COUNT:
			out.v[i] = from.v[i].lerp(out.v[i], xw)
	strike_limb = side + (2 if keys.is_kick else 0)
	strike_drive = smoothstep(0.2, 0.6, u) * (1.0 - smoothstep(2.2, 2.8, u))
	if not keys.is_elbow:
		_limb = (FighterPose.FOOT_L if keys.is_kick else FighterPose.HAND_L) + side
		_limb_goal = st.v[_limb] + out.v[_limb]
		_limb_w = clampf(w.x, 0.0, 1.0)


## The striking hand or foot lands where the strike layer put it: hit reactions, idle sway and
## footwork move the body under it, not the glove off the opponent's face.
func _place_limb(p: FighterPose) -> void:
	if _limb >= 0:
		p.v[_limb] = p.v[_limb].lerp(_limb_goal, _limb_w)


## Takes full turns (spinning back kick) out of a strike delta, so that it fades out the short
## way; the springs of _secondary turn back with it. Returns the hip turn that is left (rad).
func _unwind(d: FighterPose) -> float:
	for ch: int in [FighterPose.HIP_ROT, FighterPose.NECK_ROT, FighterPose.FOOT_L_ROT, FighterPose.FOOT_R_ROT]:
		var full := Vector3(0.0, TAU * roundf(d.v[ch].y / TAU), 0.0)
		if full.y != 0.0:
			d.v[ch] -= full
			_sec_x[ch] -= full
	return d.v[FighterPose.HIP_ROT].y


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


## The same for a whole pose that is still on its feet: the gaze turns along as well.
static func _upright(q: FighterPose, r: Transform3D) -> void:
	_reroot(q, r)
	q.v[FighterPose.NECK_ROT] = (r.basis * Basis.from_euler(q.v[FighterPose.NECK_ROT], EULER_ORDER_YXZ)).get_euler(EULER_ORDER_YXZ)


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
	var t := fmod(_rock_t, HurtProxy.ROCK_LOOP)
	var guard_w := 1.0 - 0.7 * _strike_env
	# Rocked: unsteady knees and torso, drooping guard, now and then a stumble step.
	var r := clampf(_rocked_s.x, 0.0, 1.0)
	if r > 0.001:
		# Whole waves per round, so it repeats without a jump.
		var wave := TAU / HurtProxy.ROCK_LOOP
		var s1 := sin(t * 3.0 * wave)
		var s2 := sin(t * 2.0 * wave + 1.0)
		var s3 := sin(t * 5.0 * wave + 2.0)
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
		var from: Vector3 = p.v[ch]
		p.v[ch] = from.lerp(sh + hand, c)
		if _ease_s.x > 0.0:
			# From hanging or from the hip: up in front of the body in a wide arc, not past the shoulder.
			from -= sh
			var w := _smooth(c)
			var way := from.normalized() * ((1.0 - w) * (1.0 - w)) + Vector3(0.45 * sg, 0.0, 0.9) * (2.0 * w * (1.0 - w)) \
					+ hand.normalized() * (w * w)
			var arc := sh + way.normalized() * lerpf(from.length(), hand.length(), w)
			p.v[ch] = p.v[ch].lerp(arc, minf(_ease_s.x, 1.0))
		p.v[FighterPose.ELBOW_L + s] = (p.v[FighterPose.ELBOW_L + s] as Vector3).lerp(pole.normalized(), c)
		p.v[FighterPose.WRIST_L + s] = (p.v[FighterPose.WRIST_L + s] as Vector3).lerp(Vector3(-sg, 0.0, 0.0) * up[s], c)


# Minimum height above the mat (model units) of each tracked joint: body-part radius.
const R_FIST := 0.055
const R_WRIST := 0.085
const R_FOOT := 0.065
const R_KNEE := 0.055
const R_ELBOW := 0.045
const R_PELVIS := 0.11
## Sitting upright, the seat is only this far below the pelvis joint.
const R_SEAT := 0.045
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


## Whatever poses are blended while grappling, a joint never snaps to its other side: elbows
## and knees swing about the line shoulder-hand / hip-foot no faster than this (rad/s;
## strikes need more).
const SWING_RATE := 14.0
const SWING_RATE_STRIKE := 32.0
## A folded arm keeps the fist this far from its own shoulder (fraction of the arm); a hand
## goal on its way past the shoulder is led round the front of it.
const MIN_FOLD := 0.26
## A limb that is almost straight counts as bent this much (sine) for the side its joint is on:
## the joint itself lies on the line and says nothing about it (the arm used to turn over).
const MIN_SIDE := 0.3
## Joint and end of a limb move at most this far in one step (1/60 s, model units, seen from the chest /
## pelvis) while he comes out of a submission (SubmissionPoses.leaving): the legs lie across the other one
## then, and the straight way into the next pose leads past the own hip.
const CALM_STEP := 0.075
var _ease_on := false
## An elbow or knee has not got to its goal yet.
var _ease_rest := false
## Hand / foot last frame, seen from its joint in the frame of the chest / pelvis; and whether it still
## lags behind its goal.
var _ease_end: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO]
var _ease_lag: Array[bool] = [false, false, false, false]
## Direction joint -> elbow / knee last frame, in the frame of the chest / pelvis.
var _ease_mid: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO]


func _ease_limbs(dt: float, p: FighterPose, a: CombatAnimState, limbs := 4) -> void:
	var rate := SWING_RATE_STRIKE if a != null and GrapplePoses.STRIKES.has(a.grapple_action) else SWING_RATE
	var lim := rate * minf(dt, 1.0 / 30.0)
	var calm := a != null and a.grapple != &"" and grapples.subs.leaving(_time)
	var step := CALM_STEP * minf(dt, 1.0 / 30.0) * 60.0 * rate / SWING_RATE
	var hip_rot: Vector3 = p.v[FighterPose.HIP_ROT]
	var chest := rig.fk_chest(p.v[FighterPose.HIP_POS], hip_rot, p.v[FighterPose.SPINE_ROT]).basis
	var pelvis := Basis.from_euler(hip_rot, EULER_ORDER_YXZ)
	_ease_rest = false
	for i in limbs:
		var s := i & 1
		var arm := i < 2
		var b := chest if arm else pelvis
		var joint := rig.fk_shoulder(p, s) if arm else rig.fk_hip(p, s)
		var l1 := rig.arm_l1[s] if arm else rig.leg_l1[s]
		var l2 := rig.arm_l2[s] if arm else rig.leg_l2[s]
		var gc := (FighterPose.HAND_L if arm else FighterPose.FOOT_L) + s
		var pc := (FighterPose.ELBOW_L if arm else FighterPose.KNEE_L) + s
		var to: Vector3 = (p.v[gc] as Vector3) - joint
		var fold := MIN_FOLD * (l1 + l2)
		if arm and to.length() < fold and a != null and a.grapple != &"clinch":
			var k := to.length() / fold
			var front := b * Vector3(0.35 if s == 0 else -0.35, 0.1, 0.93)
			to = (to / fold + front * (1.5 * (1.0 - k))).normalized() * fold
			p.v[gc] = joint + to
		if _ease_on and dt > 0.0 and (calm or _ease_lag[i]):
			var held := _calm_way(b * _ease_end[i], to, b * _ease_mid[i], p.v[pc], l1, l2, lim, step)
			_ease_lag[i] = held != to
			to = held
			p.v[gc] = joint + to
		else:
			_ease_lag[i] = false
		_ease_end[i] = b.inverse() * to
		var d := clampf(to.length(), absf(l1 - l2) + 1e-3, (l1 + l2) * 0.9995)
		var u := to.normalized()
		var pole: Vector3 = p.v[pc]
		var e := pole - u * u.dot(pole)
		if e.length_squared() < 1e-8:
			_ease_mid[i] = b.inverse() * u
			continue
		e = e.normalized()
		if _ease_on and dt > 0.0:
			# Where the joint would stay closest to its last place on the new line.
			var last := b * _ease_mid[i]
			var e0 := last - u * u.dot(last)
			if e0.length_squared() > 1e-4:
				e0 = e0.normalized()
				var ang := e0.signed_angle_to(e, u)
				if absf(ang) > lim:
					e = e0.rotated(u, signf(ang) * lim)
					p.v[pc] = e
					_ease_rest = true
		var c := clampf((l1 * l1 + d * d - l2 * l2) / (2.0 * l1 * d), -1.0, 1.0)
		_ease_mid[i] = b.inverse() * (u * c + e * maxf(sqrt(1.0 - c * c), MIN_SIDE))
	_ease_on = true


## Where a limb gets to on its way from `from` to `to` (both seen from its joint) if neither its end nor
## its elbow / knee may move further than `step`. It swings round the joint instead of passing through it.
static func _calm_way(from: Vector3, to: Vector3, mid: Vector3, pole: Vector3, l1: float, l2: float, lim: float,
		step: float) -> Vector3:
	var d0 := from.length()
	var d1 := to.length()
	if d0 < 1e-3 or d1 < 1e-3:
		return to
	var k0 := _limb_mid(from, mid, mid, l1, l2, PI) * l1
	if from.distance_to(to) <= step and k0.distance_to(_limb_mid(to, mid, pole, l1, l2, lim) * l1) <= step:
		return to
	var u0 := from / d0
	var axis := u0.cross(to / d1)
	if axis.length_squared() < 1e-6:
		axis = u0.cross(Vector3.UP if absf(u0.y) < 0.9 else Vector3.RIGHT)
	axis = axis.normalized()
	var turn := u0.angle_to(to / d1)
	var lo := 0.0
	var hi := 1.0
	var best := from
	for n in 9:
		var q := (lo + hi) * 0.5
		var at := u0.rotated(axis, turn * q) * lerpf(d0, d1, q)
		if from.distance_to(at) <= step and k0.distance_to(_limb_mid(at, mid, pole, l1, l2, lim) * l1) <= step:
			lo = q
			best = at
		else:
			hi = q
	return best


## Direction joint -> elbow / knee of a limb that reaches `to`, turned from `mid` towards `pole` by at most `lim`.
static func _limb_mid(to: Vector3, mid: Vector3, pole: Vector3, l1: float, l2: float, lim: float) -> Vector3:
	var u := to.normalized()
	var e := pole - u * u.dot(pole)
	var e0 := mid - u * u.dot(mid)
	if e.length_squared() < 1e-8 or e0.length_squared() < 1e-8:
		return mid
	e = e.normalized()
	e0 = e0.normalized()
	var ang := e0.signed_angle_to(e, u)
	if absf(ang) > lim:
		e = e0.rotated(u, signf(ang) * lim)
	var d := clampf(to.length(), absf(l1 - l2) + 1e-3, (l1 + l2) * 0.9995)
	var c := clampf((l1 * l1 + d * d - l2 * l2) / (2.0 * l1 * d), -1.0, 1.0)
	return u * c + e * sqrt(1.0 - c * c)


## Lifts the root so that no tracked joint (with its radius) is below the mat.
func _lift_root() -> void:
	var r := root_xf
	var upright := maxf(0.0, (r.basis * rig.pelvis_basis.y).y)
	var m := (r * rig.pelvis_pos).y - lerpf(R_PELVIS, R_SEAT, upright)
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
	if _fall_held and anim.down_state == &"falling":
		# (Out of the clinch his arms are round the other one, up to the fence: it moves him away bit by bit.)
		shift *= _smooth(anim.down_time / FALL_OFF_FENCE)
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
	var on := lv != null and float(lv) > 0.0
	if not on and _lost_w <= 0.0:
		_lost_t = 0.0
		return
	_lost_t += dt
	var t := _lost_t - LOST_DELAY
	if t <= 0.0 and on:
		return
	_lost_w = clampf(t / LOST_RAMP, _lost_w, 1.0) if on else maxf(_lost_w - dt / LOST_OUT, 0.0)
	var w := _smooth(_lost_w)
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
	p.v[FighterPose.ADD_HIP_POS] += Vector3(0.03 * shuffle, 0.035 * (1.0 - clampf(_ease_s.x, 0.0, 1.0)) - 0.01 * absf(shuffle), 0.0) * w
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
