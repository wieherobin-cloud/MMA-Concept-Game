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
## No allocations in update().

const STRIKE_XFADE := 0.08
const HIT_ATTACK := 0.05
const HIT_END := 0.5

var rig: FighterRig
var lib: PoseLibrary
var pose := FighterPose.new()
## When false, idle motion (bounce, sway, breathing) is disabled (deterministic tests).
var idle_enabled := true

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


func setup(r: FighterRig, library: PoseLibrary, height_scale: float, time_seed: float) -> void:
	rig = r
	lib = library
	_height = height_scale
	_time = time_seed
	_bounce_amp = float(lib.style.bounce)
	_bounce_hz = float(lib.style.bounce_hz)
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

	# 4. Locomotion.
	_locomotion(dt, speed, p)

	# 5. Idle.
	if idle_enabled:
		_idle(p, 1.0 - maxf(_strike_env, block) * 0.9)

	# 6. Hit reaction.
	if anim != null:
		_hit(p, anim)

	rig.apply(p)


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
	for s in 2:
		var frac := fposmod(_phase + 0.5 * s, 1.0)
		var o: float
		var lift := 0.0
		if frac < 0.5:
			o = 0.5 - frac / 0.5
		else:
			var u := (frac - 0.5) / 0.5
			o = -0.5 + _smooth(u)
			lift = sin(PI * u) * lift_h
		var ch := FighterPose.FOOT_L + s
		p.v[ch] += (dir * (o * _step_len) + Vector3(0.0, lift, 0.0)) * w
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
