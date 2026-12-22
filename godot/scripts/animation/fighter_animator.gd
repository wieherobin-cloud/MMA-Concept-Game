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
var _standing := FighterPose.new()
var _limp := 0.0
var _limp_leg := 0
var _cel_yaw := 0.0
# Grapple bookkeeping (dead blend on changes, "was lying when the grapple started").
var _g_on := false
var _g_state: StringName = &""
var _g_role: StringName = &""
var _g_action: StringName = &""
var _g_last := FighterPose.new()
var _g_last_root := Transform3D.IDENTITY
var _g_fix := FighterPose.new()
var _g_fix_root := Transform3D.IDENTITY
var _g_fix_t := 1.0
var _g_last_live := 1.0
var _was_down := false
var _from_down := false
# Damage-state weights after a critically damped follow (x = value, y = velocity), so the
# rocked / doubled-over / limp layers ease in and out instead of switching in one frame,
# and fade into a fall instead of vanishing on its first frame.
var _rocked_s := Vector2.ZERO
var _body_s := Vector2.ZERO
var _limp_s := Vector2.ZERO
# Hit reaction of this frame (delta pose); when the next hit lands, the reaction still
# running is carried and faded out under the new one.
var _hit_d := FighterPose.new()
var _hit_prev := FighterPose.new()
var _hit_carry := FighterPose.new()
var _hit_carry_t := 1.0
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
# Secondary motion: spring-filtered torso / head channels (x = filtered value, v = velocity).
var secondary_enabled := true
var _sec_x := PackedVector3Array()
var _sec_v := PackedVector3Array()
var _sec_init := false
# 1 while a strike runs (the strike keys own the torso), then fades out over ~0.1 s.
var _strike_hold := 0.0
# Idle noise (layered simplex noise, seeded per fighter).
var _noise := FastNoiseLite.new()
## Hybrid clip layer (UAL1 clips in goal space, docs/ual1_hybrid_plan.md): KO fall, hit
## recoil detail, idle torso micro-motion. Baked on first use.
var clip_layer_enabled := false
var clips := ClipLayer.new()
var _clip_tried := false
var _ko_t := 0.0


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
	downs.build(lib)
	grapples.build(lib, downs)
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
	for k in SEC_CHANNELS.size():
		var i := SEC_CHANNELS[k]
		var w := TAU * SEC_HZ[k]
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


func update(dt: float, loco_forward: float, loco_right: float, anim: CombatAnimState) -> void:
	_time += dt
	if clip_layer_enabled and not _clip_tried:
		_clip_tried = true
		clips.setup(rig)
	if _time > 10000.0:
		_time -= 10000.0
	# Fighter-local velocity -> model space (x = left = -right).
	var vel := Vector3(-loco_right, 0.0, loco_forward) / _height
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
	var kicking: bool = striking and StrikeData.STRIKES[anim.strike].kind == &"kick"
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

	# 7. Damage states and celebration.
	root_xf = Transform3D.IDENTITY
	if anim != null:
		_damage(p, anim)
		_celebrate(dt, p, anim)

	# Secondary motion: the torso and head follow their targets through springs (lag,
	# overshoot, settle), so hits recoil and stance changes carry weight.
	_secondary(dt, p)

	# 8. Down states replace the pose.
	if anim != null and anim.down_state != &"":
		_g_on = false
		_g_fix_t = GRAPPLE_FIX_TIME
		_was_down = true
		_standing.assign(p)
		if clip_layer_enabled and clips.ready and anim.ko and anim.fall_kind != &"front":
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
		else:
			root_xf = downs.evaluate(anim, _standing, p, _time)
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


## Starts a dead blend from the last rendered grapple pose to the new pose `p`.
func _start_fix(p: FighterPose) -> void:
	if not grapple_dead_blend:
		_g_fix_t = GRAPPLE_FIX_TIME
		return
	_g_fix.diff(_g_last, p)
	_g_fix_root = _g_last_root
	_g_fix_t = 0.0


func _apply_fix(dt: float, p: FighterPose) -> void:
	if _g_fix_t >= GRAPPLE_FIX_TIME:
		return
	var w := _smooth(_g_fix_t / GRAPPLE_FIX_TIME)
	p.add_scaled(_g_fix, 1.0 - w)
	root_xf = GrapplePoses.blend_xf(_g_fix_root, root_xf, w)
	_g_fix_t += dt


func _locomotion(dt: float, speed: float, p: FighterPose) -> void:
	# Stride: one cycle = two steps; each foot is planted for half a cycle, during which it
	# travels step_len backwards relative to the body -> cycle rate = speed / (2 * step_len).
	var target_len := 0.2 + 0.1 * speed
	_step_len += (target_len - _step_len) * (1.0 - exp(-4.0 * dt))
	# Lateral steps are shorter so the feet do not cross; the cadence rises to match and the
	# step keeps the exact travel direction, so a planted foot moves at exactly the body
	# velocity (no skating).
	var dl := maxf(Vector2(_dir.x * 0.65, _dir.z).length(), 0.3)
	var dir := _dir * dl
	_phase = fposmod(_phase + speed / (2.0 * _step_len * dl) * dt, 1.0)
	# Punches keep the gait (stepping jabs); kicks take the legs.
	var w := _gait_w * (1.0 - _kick_env)
	if w < 0.001:
		return
	var lift_h := 0.035 + 0.015 * minf(speed, 3.0)
	# Limp: the hurt leg is planted for a shorter part of the cycle (weight comes off it)
	# and so takes a shorter step; the healthy leg a longer one. Each planted foot still
	# moves at exactly the body speed (no skating): step = 2 * step_len * stance fraction.
	# The hurt leg's stance starts when the healthy leg lifts, so one foot is always down.
	var sf_h := 0.5 + 0.15 * _limp
	var sf_d := 1.0 - sf_h
	for s in 2:
		var hurt := s == _limp_leg and _limp > 0.0
		var sf := sf_d if hurt else sf_h
		var off: float
		if _limp_leg == 1:
			off = 0.0 if s == 0 else -sf_h
		else:
			off = 0.5 - sf_h if s == 0 else 0.5
		var frac := fposmod(_phase + off, 1.0)
		var o: float
		var lift := 0.0
		if frac < sf:
			o = 0.5 - frac / sf
			if hurt:
				# Hitch: the hips dip while the hurt leg carries weight.
				p.v[FighterPose.ADD_HIP_POS] += Vector3(0.0, -0.03 * _limp * w * sin(PI * frac / sf), 0.0)
		else:
			var u := (frac - sf) / (1.0 - sf)
			o = -0.5 + _smooth(u)
			lift = sin(PI * u) * lift_h * (1.0 - 0.6 * _limp if hurt else 1.0)
		var ch := FighterPose.FOOT_L + s
		p.v[ch] += (dir * (o * 2.0 * _step_len * sf) + Vector3(0.0, lift, 0.0)) * w
	# Pelvis bob (lowest at mid-stance) and counter-rotation.
	var c2 := cos(_phase * TAU * 2.0)
	p.v[FighterPose.ADD_HIP_POS] += Vector3(0.0, -0.012 * (0.5 + 0.5 * c2) * w, 0.0)
	var sw := sin(_phase * TAU)
	p.v[FighterPose.ADD_HIP_ROT] += Vector3(0.0, sw * 0.05 * w, 0.0)
	p.v[FighterPose.ADD_SPINE_ROT] += Vector3(0.0, -sw * 0.04 * w, 0.0)


## Idle: layered noise instead of fixed sines, so the motion never visibly repeats. The
## bounce keeps the style's rhythm but drifts in tempo and height; weight shifts side to
## side and fore-aft, the hips and shoulders turn a little, head and gloves drift. Only
## additive channels and small hand offsets: stance and guard are kept.
func _idle(p: FighterPose, sway: float) -> void:
	var t := _time
	var idle := (1.0 - _gait_w * 0.6) * sway
	var nz := _noise
	# Bounce: phase jitter (tempo drifts +-15 %) and amplitude 0.55..1.2 of the style's.
	var ph := t * PI * _bounce_hz + 1.6 * nz.get_noise_1d(t * 0.22)
	var sb := sin(ph)
	var amp := _bounce_amp * (0.85 + 0.45 * nz.get_noise_1d(t * 0.17 + 31.0))
	var bounce := (sb * sb - 0.5) * amp * idle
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


## Strike curve tuning (shape only; the simulation's phase times are untouched).
## Extension accelerates into contact; a small recoil runs through the active phase.
const RECOIL_PUNCH := 0.07
const RECOIL_KICK := 0.03
## Punches are back in guard after this fraction of the recovery, kicks re-chamber faster.
const PUNCH_RETURN := 0.55
const KICK_RETURN := 0.75
## Kinetic chain: torso lead into the strike (fraction of startup) and lag after it (s).
const TORSO_LEAD := 0.22
const TORSO_LAG := 0.045


## Strike weights at strike time `time`: x = wind-up / re-chamber key, y = extension key,
## z = arc bulge. Extension is exactly 1 at the start of the active phase.
static func _strike_weights(time: float, t_s: float, t_a: float, t_r: float, wind_frac: float,
		retract: bool, recoil: float) -> Vector3:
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
			var q := minf(1.0, v / KICK_RETURN)
			if q < 0.4:
				var r := _smooth(q / 0.4)
				wb = e * (1.0 - r)
				wa = r
				arc = 4.0 * r * (1.0 - r) * 0.6
			else:
				wa = 1.0 - _smooth((q - 0.4) / 0.6)
		else:
			# Snaps back (fastest right after contact) and settles into the guard.
			var q := minf(1.0, v / PUNCH_RETURN)
			wb = e * (1.0 - q) * (1.0 - q)
	return Vector3(wa, wb, arc)


## Model-space point on the strike's hit path where the glove / foot surface first touches
## the opponent's hurt volumes (or their raised gloves); INF vector if the path is clear.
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
	var legs: bool = def.id == &"leg_kick"
	var from := lib.to_model(def.from)
	if body and def.can_target_body:
		from.y += float(def.body_drop) * 0.5
	if _touch(from, r, legs) <= 0.0:
		return from
	# First touch along from -> target: coarse march (volumes are >= 0.17 m thick, so a
	# 1/12 step cannot jump over one), then bisection.
	var lo := 0.0
	var hi := -1.0
	for i in range(1, 13):
		var m := i / 12.0
		if _touch(from.lerp(tgt, m), r, legs) <= 0.0:
			hi = m
			break
		lo = m
	if hi < 0.0:
		return Vector3.INF
	for i in 14:
		var m := (lo + hi) * 0.5
		if _touch(from.lerp(tgt, m), r, legs) > 0.0:
			lo = m
		else:
			hi = m
	return from.lerp(tgt, lo)


## Surface distance from a sphere (centre p, radius r, model space) to the opponent volumes.
func _touch(p: Vector3, r: float, legs: bool) -> float:
	var h := _height
	var d := p.distance_to(_o_head) - HitDetection.HEAD_RADIUS / h
	d = minf(d, _seg_dist(p, _o_torso_a, _o_torso_b) - HitDetection.TORSO_RADIUS / h)
	if legs:
		for s in 2:
			d = minf(d, _seg_dist(p, _o_leg_a[s], _o_leg_b[s]) - HitDetection.LEG_RADIUS / h)
	if _o_guard > 0.3:
		d = minf(d, p.distance_to(_o_gloves) - 0.1 / h)
	return d - r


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
	var wl := _strike_weights(time, t_s, t_a, t_r, wind_frac, retract, recoil)
	var wt := _strike_weights(t_torso, t_s, t_a, t_r, wind_frac, retract, recoil)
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
	var ch := (FighterPose.FOOT_L if is_kick else FighterPose.HAND_L) + keys.side
	if wl.z > 0.0:
		out.v[ch] += keys.arc * wl.z
	if not is_kick:
		# The reach assist steps the feet: lift them while they travel (a step and a drag
		# on the ball of the foot) instead of gliding flat over the mat.
		var bump := 4.0 * wt.y * (1.0 - wt.y)
		for s in 2:
			var fd: Vector3 = b.v[FighterPose.FOOT_L + s] - st.v[FighterPose.FOOT_L + s]
			var hl := Vector2(fd.x, fd.z).length()
			out.v[FighterPose.FOOT_L + s].y += bump * hl * (0.45 if s == 0 else 0.2)
	# Visual contact: the glove / foot stops on the opponent's surface instead of going
	# through it (the hit itself is decided by the simulation, unchanged).
	contact_shift = Vector3.ZERO
	if anim.opp_valid and anim.grapple == &"" and wl.y > 0.0:
		var tgt := keys.target_body if body and keys.extend_body != null else keys.target
		var c := _contact_point(def, body, tgt, anim)
		if c.is_finite():
			contact_shift = (c - tgt) * wl.y
			out.v[ch] += contact_shift
		# Curved paths (hooks, uppercut, kicks) can still cut into the target on the way:
		# back the goal out along the strike direction until it is clear.
		var dir := (tgt - lib.to_model(def.from)).normalized()
		var goal: Vector3 = lib.stance.v[ch] + out.v[ch]
		var r_e := (0.075 if is_kick else 0.055) / _height
		var legs: bool = def.id == &"leg_kick"
		var back := 0.0
		while back < 0.4 and _touch(goal - dir * back, r_e, legs) < 0.0:
			back += 0.01
		if back > 0.0:
			out.v[ch] -= dir * back
			contact_shift -= dir * back
			# The body does not lunge as far either.
			out.v[FighterPose.HIP_POS] += Vector3(contact_shift.x, 0.0, contact_shift.z) * 0.4
	if xw < 1.0:
		for i in n:
			out.v[i] = from.v[i].lerp(out.v[i], xw)


## Hit reaction: additive snap with fast attack and smooth decay. When a new hit lands while
## the previous reaction still runs (combinations), that reaction is carried and faded out
## over HIT_CARRY s under the new one instead of dropping to zero in one frame.
const HIT_CARRY := 0.16


func _hit(dt: float, p: FighterPose, cs: CombatAnimState) -> void:
	var d := _hit_d
	d.set_zero()
	if cs != null and cs.hit_zone != &"" and cs.hit_age >= 0.0:
		if cs.hit_age + 1e-4 < _hit_last_age:
			_hit_carry.assign(_hit_prev)
			_hit_carry_t = 0.0
		_hit_last_age = cs.hit_age
		_hit_reaction(d, cs)
		if clip_layer_enabled and clips.ready and cs.hit_age < HIT_END:
			# Clip recoil detail (the clips start at the peak: ramp in with HIT_ATTACK).
			var cw := _smooth(cs.hit_age / HIT_ATTACK) * clampf(cs.hit_strength, 0.0, 1.0)
			cw *= 0.3 if cs.hit_blocked else 0.7
			clips.hit_delta(cs.hit_zone == &"head", cs.hit_age, cs.hit_side, cw, d)
	else:
		_hit_last_age = INF
	if _hit_carry_t < HIT_CARRY:
		d.add_scaled(_hit_carry, 1.0 - _smooth(_hit_carry_t / HIT_CARRY))
		_hit_carry_t += dt
	_hit_prev.assign(d)
	p.add_scaled(d, 1.0)


func _hit_reaction(p: FighterPose, cs: CombatAnimState) -> void:
	if cs.hit_zone == &"" or cs.hit_age >= HIT_END or cs.hit_age < 0.0:
		return
	var age := cs.hit_age
	var env := _smooth(age / HIT_ATTACK) * (1.0 - _smooth((age - HIT_ATTACK) / (HIT_END - HIT_ATTACK)))
	var s := env * clampf(cs.hit_strength, 0.0, 1.0)
	if s < 1e-4:
		return
	var side := clampf(cs.hit_side, -1.0, 1.0)
	if cs.hit_blocked:
		# Guard knocked back into the face, small head nod back.
		var j := s * 0.6
		p.v[FighterPose.HAND_L] += Vector3(0.0, 0.015, -0.07) * j
		p.v[FighterPose.HAND_R] += Vector3(0.0, 0.015, -0.07) * j
		p.v[FighterPose.NECK_ROT] += Vector3(-0.15 * j, -side * 0.1 * j, 0.0)
		p.v[FighterPose.ADD_SPINE_ROT] += Vector3(-0.08 * j, -side * 0.12 * j, 0.0)
		p.v[FighterPose.ADD_HIP_POS] += Vector3(0.0, 0.0, -0.03 * j)
		return
	var straight := 1.0 - absf(side)
	match cs.hit_zone:
		&"head":
			# Turn and tilt away from the blow; straight shots snap the head back.
			p.v[FighterPose.NECK_ROT] += Vector3(-(0.2 + 0.4 * straight) * s, -side * 0.65 * s, side * 0.35 * s)
			p.v[FighterPose.ADD_SPINE_ROT] += Vector3(-0.12 * s, -side * 0.12 * s, side * 0.06 * s)
			p.v[FighterPose.ADD_HIP_POS] += Vector3(-side * 0.02 * s, 0.0, -0.04 * s)
		&"body":
			# Crunch forward around the impact, hips back, chin drops, elbows in.
			p.v[FighterPose.ADD_SPINE_ROT] += Vector3(0.35 * s, 0.0, side * 0.12 * s)
			p.v[FighterPose.NECK_ROT] += Vector3(0.15 * s, 0.0, 0.0)
			p.v[FighterPose.ADD_HIP_POS] += Vector3(0.0, -0.035 * s, -0.05 * s)
			p.v[FighterPose.HAND_L] += Vector3(-0.02, -0.06, -0.02) * s
			p.v[FighterPose.HAND_R] += Vector3(0.02, -0.06, -0.02) * s
		&"legs":
			# Knee buckles: lead leg for kicks from the left / straight, rear leg otherwise.
			var lead := side >= 0.0
			var ch := FighterPose.KNEE_L if lead else FighterPose.KNEE_R
			p.v[ch] += Vector3(-0.4 if lead else 0.4, -0.2, 0.0) * s
			p.v[FighterPose.FOOT_L_ROT if lead else FighterPose.FOOT_R_ROT] += Vector3(0.3 * s, 0.0, 0.0)
			p.v[FighterPose.FOOT_L if lead else FighterPose.FOOT_R] += Vector3(0.0, 0.03 * s, 0.0)
			p.v[FighterPose.ADD_HIP_POS] += Vector3(0.03 * s if lead else -0.03 * s, -0.08 * s, -0.02 * s)
			p.v[FighterPose.ADD_HIP_ROT] += Vector3(0.05 * s, 0.0, (-0.14 if lead else 0.14) * s)
			p.v[FighterPose.ADD_SPINE_ROT] += Vector3(0.08 * s, 0.0, (0.1 if lead else -0.1) * s)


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
			var w := sin(PI * cyc / 0.45)
			var foot := int(t / 2.3) % 2
			var sgn := 1.0 if foot == 0 else -1.0
			p.v[FighterPose.FOOT_L + foot] += Vector3(0.0, 0.07 * w * r, 0.0)
			p.v[FighterPose.ADD_HIP_POS] += Vector3(sgn * 0.07, -0.04, 0.0) * w * r
			p.v[FighterPose.ADD_SPINE_ROT] += Vector3(0.0, 0.0, -sgn * 0.12) * w * r
	# Body hurt: doubled over around the liver (fighter's right), guard drops to the body.
	var b := clampf(_body_s.x, 0.0, 1.0)
	if b > 0.001:
		p.v[FighterPose.ADD_SPINE_ROT] += Vector3(0.62, -0.15, 0.24) * b
		p.v[FighterPose.ADD_HIP_ROT] += Vector3(0.15, 0.0, 0.05) * b
		p.v[FighterPose.ADD_HIP_POS] += Vector3(0.02, -0.07, -0.06) * b
		p.v[FighterPose.NECK_ROT] += Vector3(0.12, 0.0, 0.0) * b
		p.v[FighterPose.MISC] += Vector3(-0.2 * b, 0.0, 0.0)
		p.v[FighterPose.HAND_R] += Vector3(0.03, -0.22, -0.06) * b * guard_w
		p.v[FighterPose.HAND_L] += Vector3(-0.04, -0.12, -0.03) * b * guard_w
		p.v[FighterPose.ELBOW_R] += Vector3(0.2, -0.5, 0.0) * b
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
func _celebrate(dt: float, p: FighterPose, a: CombatAnimState) -> void:
	var c := clampf(a.celebrate, 0.0, 1.0)
	if c <= 0.001:
		_cel_yaw = 0.0
		return
	_cel_yaw = fposmod(_cel_yaw + dt * 0.7, TAU)
	var t := _time
	var bounce := absf(sin(t * PI * 2.0))
	p.v[FighterPose.HAND_L] = p.v[FighterPose.HAND_L].lerp(Vector3(0.36, 2.02 + bounce * 0.03, 0.12), c)
	p.v[FighterPose.HAND_R] = p.v[FighterPose.HAND_R].lerp(Vector3(-0.36, 2.02 + bounce * 0.03, 0.12), c)
	p.v[FighterPose.ELBOW_L] = p.v[FighterPose.ELBOW_L].lerp(Vector3(1.0, 0.0, -0.3), c)
	p.v[FighterPose.ELBOW_R] = p.v[FighterPose.ELBOW_R].lerp(Vector3(-1.0, 0.0, -0.3), c)
	p.v[FighterPose.WRIST_L] = p.v[FighterPose.WRIST_L].lerp(Vector3(-1.0, 0.0, 0.0), c)
	p.v[FighterPose.WRIST_R] = p.v[FighterPose.WRIST_R].lerp(Vector3(1.0, 0.0, 0.0), c)
	p.v[FighterPose.CLAV_L] += Vector3(0.0, 0.25, 0.0) * c
	p.v[FighterPose.CLAV_R] += Vector3(0.0, 0.25, 0.0) * c
	p.v[FighterPose.NECK_ROT] += Vector3(-0.35, 0.0, 0.0) * c
	p.v[FighterPose.SPINE_ROT] += Vector3(-0.12, 0.45, 0.0) * c
	p.v[FighterPose.HIP_ROT] += Vector3(0.0, 0.45, 0.0) * c
	p.v[FighterPose.ADD_HIP_POS] += Vector3(0.0, 0.02 + (bounce - 0.5) * 0.06, 0.0) * c
	root_xf = Transform3D(Basis(Vector3.UP, _cel_yaw * c), Vector3.ZERO)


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
