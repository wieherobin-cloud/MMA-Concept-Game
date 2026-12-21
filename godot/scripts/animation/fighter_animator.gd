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
## No allocations in update().

const STRIKE_XFADE := 0.08
const HIT_ATTACK := 0.05
const HIT_END := 0.5

var rig: FighterRig
var lib: PoseLibrary
var pose := FighterPose.new()
## When false, idle motion (bounce, sway, breathing) is disabled (deterministic tests).
var idle_enabled := true
## Model root transform in body space (height scale 1): falls, lying, celebration turn.
var root_xf := Transform3D.IDENTITY
var downs := DownPoses.new()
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


func setup(r: FighterRig, library: PoseLibrary, height_scale: float, time_seed: float) -> void:
	rig = r
	lib = library
	_height = height_scale
	_time = time_seed
	_bounce_amp = float(lib.style.bounce)
	_bounce_hz = float(lib.style.bounce_hz)
	downs.build(lib)
	pose.assign(lib.stance)


static func _smooth(x: float) -> float:
	if x <= 0.0:
		return 0.0
	if x >= 1.0:
		return 1.0
	return x * x * (3.0 - 2.0 * x)


func update(dt: float, loco_forward: float, loco_right: float, anim: CombatAnimState) -> void:
	_time += dt
	if _time > 10000.0:
		_time -= 10000.0
	# Fighter-local velocity -> model space (x = left = -right).
	var vel := Vector3(-loco_right, 0.0, loco_forward) / _height
	var speed := vel.length()
	var k_move := 1.0 - exp(-10.0 * dt)
	_gait_w += (clampf(speed / 0.25, 0.0, 1.0) - _gait_w) * k_move
	if speed > 0.05:
		_dir = _dir.lerp(vel / speed, k_move)
		if _dir.length_squared() > 1e-6:
			_dir = _dir.normalized()
	_lean += (Vector2(clampf(loco_forward / 3.0, -1, 1), clampf(loco_right / 3.0, -1, 1)) - _lean) * k_move

	var striking := anim != null and anim.strike != &""
	var kicking: bool = striking and StrikeData.STRIKES[anim.strike].kind == &"kick"
	var ke := 1.0 - exp(-20.0 * dt)
	_strike_env += ((1.0 if striking else 0.0) - _strike_env) * ke
	_kick_env += ((1.0 if kicking else 0.0) - _kick_env) * ke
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

	# 4. Locomotion (limp: asymmetric gait).
	if anim != null:
		_limp = clampf(anim.limp, 0.0, 1.0)
		_limp_leg = anim.limp_leg
	_locomotion(dt, speed, p)

	# 5. Idle.
	if idle_enabled:
		_idle(p, 1.0 - maxf(_strike_env, block) * 0.9)

	# 6. Hit reaction.
	if anim != null:
		_hit(p, anim)

	# 7. Damage states and celebration.
	root_xf = Transform3D.IDENTITY
	if anim != null:
		_damage(p, anim)
		_celebrate(dt, p, anim)

	# 8. Down states replace the pose.
	if anim != null and anim.down_state != &"":
		_standing.assign(p)
		root_xf = downs.evaluate(anim, _standing, p, _time)
		_keep_goals_above_floor(p)
		rig.floor_on = true
		rig.floor_plane = Plane(root_xf.basis.transposed() * Vector3.UP, -root_xf.origin.y)
		rig.apply(p)
		rig.floor_on = false
		_lift_root()
	else:
		rig.apply(p)
		floor_clearance = 1.0


func _locomotion(dt: float, speed: float, p: FighterPose) -> void:
	# Stride: one cycle = two steps; each foot is planted for half a cycle, during which it
	# travels step_len backwards relative to the body -> cycle rate = speed / (2 * step_len).
	var target_len := 0.2 + 0.1 * speed
	_step_len += (target_len - _step_len) * (1.0 - exp(-4.0 * dt))
	_phase = fposmod(_phase + speed / (2.0 * _step_len) * dt, 1.0)
	var w := _gait_w * (1.0 - 0.75 * _strike_env) * (1.0 - _kick_env)
	if w < 0.001:
		return
	# Lateral steps are shorter so the feet do not cross.
	var dir := Vector3(_dir.x * 0.65, 0.0, _dir.z)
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


func _idle(p: FighterPose, sway: float) -> void:
	var t := _time
	var idle := (1.0 - _gait_w * 0.6) * sway
	var bounce := absf(sin(t * PI * _bounce_hz))
	p.v[FighterPose.ADD_HIP_POS] += Vector3(sin(t * 0.9) * 0.012 * sway, (bounce - 0.5) * _bounce_amp * idle, 0.0)
	var breath := sin(t * TAU * 0.45)
	p.v[FighterPose.ADD_SPINE_ROT] += Vector3(breath * 0.012, 0.0, 0.0)
	p.v[FighterPose.ADD_HIP_ROT] += Vector3(0.0, sin(t * 0.7) * 0.04 * sway, 0.0)
	p.v[FighterPose.HAND_L] += Vector3(sin(t * 1.7 + 1.0) * 0.012, sin(t * 2.3) * 0.015, sin(t * 2.6 + 0.5) * 0.02) * sway
	p.v[FighterPose.HAND_R] += Vector3(sin(t * 1.9 + 2.0) * 0.01, sin(t * 2.1 + 2.0) * 0.012, sin(t * 2.4) * 0.012) * sway
	p.v[FighterPose.NECK_ROT] += Vector3(0.0, sin(t * 0.8 + 3.0) * 0.04 * sway, 0.0)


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

	var a: FighterPose = keys.windup
	var b: FighterPose = ext
	var wa := 0.0
	var wb := 0.0
	var arc := 0.0
	if time < t_s:
		var u := maxf(0.0, time) / t_s
		if u < wind_frac:
			wa = _smooth(u / wind_frac)
		else:
			var v := _smooth((u - wind_frac) / (1.0 - wind_frac))
			wa = 1.0 - v
			wb = v
			arc = 4.0 * v * (1.0 - v)
	elif time < t_s + t_a:
		wb = 1.0
	else:
		var v := minf(1.0, (time - t_s - t_a) / t_r)
		if keys.retract != null:
			a = keys.retract
			if v < 0.4:
				var q := _smooth(v / 0.4)
				wb = 1.0 - q
				wa = q
				arc = 4.0 * q * (1.0 - q) * 0.6
			else:
				wa = 1.0 - _smooth((v - 0.4) / 0.6)
		else:
			wb = 1.0 - _smooth(v)
	var st := lib.stance
	var n := FighterPose.COUNT
	for i in n:
		var d: Vector3 = (a.v[i] - st.v[i]) * wa + (b.v[i] - st.v[i]) * wb
		out.v[i] = d
	if arc > 0.0:
		var ch := (FighterPose.FOOT_L if is_kick else FighterPose.HAND_L) + keys.side
		out.v[ch] += keys.arc * arc
	if xw < 1.0:
		for i in n:
			out.v[i] = from.v[i].lerp(out.v[i], xw)


## Hit reaction: additive snap with fast attack and smooth decay.
func _hit(p: FighterPose, cs: CombatAnimState) -> void:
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
	var r := clampf(a.rocked, 0.0, 1.0)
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
	var b := clampf(a.body_hurt, 0.0, 1.0)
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
