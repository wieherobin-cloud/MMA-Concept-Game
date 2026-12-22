extends TestCase
## Animation quality measurements (docs/animation_specialist.md): pops in transitions,
## strike speed at contact, guard return, visual contact with the opponent and foot
## sliding. Every test prints its numbers, so the same file measures "before" and "after".

const TC := preload("res://tests/test_character.gd")
const DT := 1.0 / 60.0


func _make(archetype: StringName, idle := true) -> FighterVisual:
	var v := FighterVisual.new()
	(Engine.get_main_loop() as SceneTree).root.add_child(v)
	v.setup(FighterAttributes.ARCHETYPES[archetype])
	v.animator.idle_enabled = idle
	return v


## Opponent `dist` m straight ahead, facing this fighter (contract fields set by name so this
## file also runs against an animator without them).
static func set_opp(a: CombatAnimState, dist: float, guard := 0.0) -> void:
	a.set(&"opp_valid", dist > 0.0)
	a.set(&"opp_pos", Vector3(0.0, 0.0, dist))
	a.set(&"opp_yaw", PI)
	a.set(&"opp_height", 1.0)
	a.set(&"opp_guard", guard)


## Runs `frames` frames, calling `fn(a, frame)` before each; returns the largest per-frame
## jump of any main joint (m).
func _run(v: FighterVisual, a: CombatAnimState, frames: int, fn: Callable) -> float:
	var prev := TC.joints(v)
	var worst := 0.0
	for k in frames:
		fn.call(a, k)
		v.update_visual(DT, 0.0, 0.0, a)
		worst = maxf(worst, TC.max_step(v, prev))
	return worst


func _settle(v: FighterVisual, a: CombatAnimState, frames := 60) -> void:
	for k in frames:
		v.update_visual(DT, 0.0, 0.0, a)


## Hit at frame 0 (zone, strength 1, from the left), ageing with time.
static func _hit_at(a: CombatAnimState, k: int, zone: StringName, start: int) -> void:
	if k >= start:
		a.hit_zone = zone
		a.hit_age = (k - start) * DT
		a.hit_strength = 1.0
		a.hit_side = 0.5
		a.hit_blocked = false


func test_damage_state_transitions_do_not_pop() -> void:
	var lines := PackedStringArray()
	var results := {}
	# Reference: the same hit without a state change.
	for case: StringName in [&"hit_only_body", &"body_hurt_onset", &"hit_only_head", &"rocked_onset",
			&"fall_plain", &"fall_while_rocked", &"fall_while_body_hurt", &"combo_retrigger", &"getup_end", &"getup_end_rocked"]:
		var v := _make(&"striker")
		var a := CombatAnimState.new()
		_settle(v, a)
		var worst := 0.0
		match case:
			&"hit_only_body", &"body_hurt_onset":
				worst = _run(v, a, 30, func(s: CombatAnimState, k: int) -> void:
					_hit_at(s, k, &"body", 2)
					if case == &"body_hurt_onset" and k >= 2:
						s.body_hurt = 1.0)
			&"hit_only_head", &"rocked_onset":
				worst = _run(v, a, 30, func(s: CombatAnimState, k: int) -> void:
					_hit_at(s, k, &"head", 2)
					if case == &"rocked_onset" and k >= 2:
						s.rocked = 1.0)
			&"fall_plain", &"fall_while_rocked", &"fall_while_body_hurt":
				if case == &"fall_while_rocked":
					a.rocked = 1.0
				elif case == &"fall_plain":
					a.fall_kind = &"front"
				else:
					a.body_hurt = 1.0
					a.fall_kind = &"front"
				_settle(v, a)
				worst = _run(v, a, 4, func(s: CombatAnimState, k: int) -> void:
					s.rocked = 0.0
					s.body_hurt = 0.0
					s.down_state = &"falling"
					s.down_time = k * DT)
			&"combo_retrigger":
				# Jab at frame 2, cross 15 frames (0.25 s) later from the other side.
				worst = _run(v, a, 40, func(s: CombatAnimState, k: int) -> void:
					_hit_at(s, k, &"head", 2)
					if k >= 17:
						_hit_at(s, k, &"head", 17)
						s.hit_side = -0.6)
				# Only the second hit matters here; measure again from frame 15.
				var v2 := _make(&"striker")
				var a2 := CombatAnimState.new()
				_settle(v2, a2)
				_run(v2, a2, 16, func(s: CombatAnimState, k: int) -> void:
					_hit_at(s, k, &"head", 2))
				var base := _run(v2, a2, 1, func(s: CombatAnimState, _k: int) -> void:
					s.hit_age += DT)
				worst = _run(v2, a2, 8, func(s: CombatAnimState, k: int) -> void:
					_hit_at(s, k, &"head", 1)
					s.hit_side = -0.6)
				v2.free()
				lines.append("    (combo: step before the 2nd hit %.4f m)" % base)
			&"getup_end", &"getup_end_rocked":
				a.down_state = &"getting_up"
				a.down_time = DamageSystem.GETUP_TIME - 3 * DT
				_settle(v, a, 3)
				worst = _run(v, a, 6, func(s: CombatAnimState, k: int) -> void:
					if k >= 2:
						s.down_state = &""
						s.down_time = 0.0
						s.rocked = 0.2 if case == &"getup_end_rocked" else 0.0
					else:
						s.down_time += DT)
		results[case] = worst
		lines.append("  %-22s max joint step %.4f m/frame" % [case, worst])
		v.free()
	print("\n".join(lines))
	# The state change may add at most a little to the hit's own motion.
	assert_lt(results[&"body_hurt_onset"], results[&"hit_only_body"] + 0.02, "body-hurt onset pops")
	assert_lt(results[&"rocked_onset"], results[&"hit_only_head"] + 0.02, "rocked onset pops")
	assert_lt(results[&"fall_while_rocked"], results[&"fall_plain"] + 0.02, "fall start while rocked pops")
	assert_lt(results[&"fall_while_body_hurt"], results[&"fall_plain"] + 0.02, "fall start while doubled over pops")
	assert_lt(results[&"combo_retrigger"], 0.035, "second hit of a combo pops")
	assert_lt(results[&"getup_end_rocked"], results[&"getup_end"] + 0.01, "end of the get-up pops")


## Fist speed (m/s, sim scale) in the last 1/120 s before the start of the active phase, and
## the time after the active phase until the fist is back within 5 cm of its guard position.
func test_strike_snap_and_guard_return() -> void:
	var v := _make(&"striker", false)
	var a0 := CombatAnimState.new()
	_settle(v, a0, 30)
	var guard := TC.effector_local(v, &"hand_l")
	var guard_r := TC.effector_local(v, &"hand_r")
	for id: StringName in [&"jab", &"cross", &"lead_hook", &"rear_hook", &"uppercut"]:
		var def: Dictionary = StrikeData.STRIKES[id]
		var a := CombatAnimState.new()
		a.strike = id
		a.strike_time_scale = 1.0
		var t_s := float(def.startup)
		var t_a := t_s + float(def.active)
		var t_end := t_a + float(def.recovery)
		var t := 0.0
		var step := 1.0 / 120.0
		var prev := Vector3.ZERO
		var speed := 0.0
		var back := -1.0
		var g := guard if def.limb == &"hand_l" else guard_r
		while t < t_end + 0.3:
			t += step
			a.strike = id if t < t_end else &""
			a.strike_time = t
			v.update_visual(step, 0.0, 0.0, a)
			var p := TC.effector_local(v, def.limb)
			if t <= t_s + 1e-6:
				speed = p.distance_to(prev) / step
			if t > t_a and back < 0.0 and p.distance_to(g) < 0.05:
				back = t - t_a
			prev = p
		print("  %-9s fist speed at contact %.2f m/s, back in guard %.3f s after active (recovery %.2f s)" % [
				id, speed, back, float(def.recovery)])
		assert_gt(speed, 2.0, "%s arrives with speed (%.2f m/s)" % [id, speed])
		assert_true(back > 0.0 and back < float(def.recovery) * 0.8,
				"%s back in guard within 80 %% of recovery (%.3f s)" % [id, back])
	v.free()


## Gap between the glove (or foot) surface and the opponent's hurt volume over the active
## phase, with the opponent at several distances (negative = inside the opponent).
func test_strikes_stop_on_the_opponent() -> void:
	var v := _make(&"striker", false)
	var worst := INF
	for dist: float in [0.7, 0.85, 1.0, 1.15]:
		var line := "  opponent at %.2f m:" % dist
		for id: StringName in [&"jab", &"cross", &"lead_hook", &"rear_hook", &"uppercut", &"head_kick", &"body_kick"]:
			var def: Dictionary = StrikeData.STRIKES[id]
			var a := CombatAnimState.new()
			set_opp(a, dist)
			_settle(v, a, 20)
			a.strike = id
			a.strike_time_scale = 1.0
			var t := 0.0
			var t_a := float(def.startup) + float(def.active)
			var gap := INF
			while t < t_a:
				t += 1.0 / 120.0
				a.strike_time = t
				v.update_visual(1.0 / 120.0, 0.0, 0.0, a)
				if t >= float(def.startup) - 0.02:
					gap = minf(gap, _gap(v, def, dist))
			line += " %s %+.3f" % [id, gap]
			# Kicks wrap around the target (shin contact): only checked at kicking range.
			if dist <= 1.0 and (def.kind != &"kick" or dist >= 1.0):
				worst = minf(worst, gap)
			a.strike = &""
			_settle(v, a, 30)
		print(line)
	print("  deepest penetration (punches at 0.7-1.0 m, kicks at 1.0 m): %.3f m" % worst)
	assert_gt(worst, -0.03, "strikes stop on the opponent (deepest %.3f m)" % worst)
	v.free()


## Signed gap of the strike's end effector to the opponent's head and torso (sim metres):
## positive = clear, negative = depth past the entry surface along the strike direction
## (from -> to), so a fist that went through the head reads deeply negative.
static func _gap(v: FighterVisual, def: Dictionary, dist: float) -> float:
	var kick: bool = def.kind == &"kick"
	var p := TC.effector_local(v, def.limb)
	var r_eff := 0.07 if kick else 0.055
	var d := (Vector3(def.to) - Vector3(def.from)).normalized()
	var head := Vector3(0.0, HitDetection.HEAD_Y, dist - HitDetection.HEAD_Z)
	var g := _entry_gap(p, head, d, HitDetection.HEAD_RADIUS + r_eff)
	if p.y > HitDetection.TORSO_Y0 - r_eff and p.y < HitDetection.TORSO_Y1 + r_eff:
		var torso := Vector3(0.0, clampf(p.y, HitDetection.TORSO_Y0, HitDetection.TORSO_Y1), dist)
		g = minf(g, _entry_gap(p, torso, d, HitDetection.TORSO_RADIUS + r_eff))
	return g


static func _entry_gap(p: Vector3, c: Vector3, d: Vector3, r: float) -> float:
	var rel := c - p
	var along := rel.dot(d)
	var lat := (rel - d * along).length()
	if lat >= r:
		return p.distance_to(c) - r
	return along - sqrt(r * r - lat * lat)


## Planted-foot sliding: mean horizontal world speed of a foot while it is on the mat.
func test_planted_feet_do_not_slide() -> void:
	var cases := [
		["forward", 1.6, 0.0, &""], ["lateral", 0.0, 1.6, &""], ["diagonal", 1.1, 1.1, &""],
		["backward", -1.4, 0.0, &""], ["jab while walking", 1.4, 0.0, &"jab"],
	]
	var worst := 0.0
	for c: Array in cases:
		var v := _make(&"striker", false)
		var a := CombatAnimState.new()
		var fwd: float = c[1]
		var right: float = c[2]
		var root := Vector3.ZERO
		var vel := Vector3(-right, 0.0, fwd)
		var prev: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
		var sum := 0.0
		var n := 0
		v.update_visual(DT, 0.0, 0.0, a)
		var base_y: Array[float] = [0.0, 0.0]
		for s in 2:
			base_y[s] = (TC.pose_global(v.skeleton, v.rig.b_foot[s]).origin * v.height_scale).y
		for k in 240:
			var t := k * DT
			if c[3] != &"":
				var def: Dictionary = StrikeData.STRIKES[c[3]]
				var period := StrikeData.strike_duration(def) + 0.2
				var st := fmod(t, period)
				a.strike = c[3] if st < StrikeData.strike_duration(def) else &""
				a.strike_time = st
			root += vel * DT
			v.update_visual(DT, fwd, right, a)
			for s in 2:
				var ank := TC.pose_global(v.skeleton, v.rig.b_foot[s]).origin * v.height_scale
				var w := root + ank
				if k > 60 and ank.y < base_y[s] + 0.003:
					var sp := Vector2(w.x - prev[s].x, w.z - prev[s].z).length() / DT
					sum += sp
					n += 1
				prev[s] = w
		var mean := sum / maxf(n, 1.0)
		print("  %-18s planted-foot slide %.3f m/s (body %.2f m/s, %d samples)" % [c[0], mean, vel.length(), n])
		worst = maxf(worst, mean / vel.length())
		v.free()
	print("  worst slide: %.0f %% of body speed" % (worst * 100.0))
	assert_lt(worst, 0.12, "planted feet slide at %.0f %% of body speed" % (worst * 100.0))


## Hybrid clip layer (UAL1 in goal space): KO fall, hit recoil and idle stay continuous,
## finite and above the mat, and the fall ends exactly in DownPoses' lying pose.
func test_clip_layer_is_continuous() -> void:
	if not ResourceLoader.exists(UalClipSampler.SCENE_PATH):
		print("  UAL1 library not in the project: skipped")
		return
	var lines := PackedStringArray()
	for on: bool in [false, true]:
		var v := _make(&"striker")
		v.animator.clip_layer_enabled = on
		var a := CombatAnimState.new()
		_settle(v, a, 30)
		assert_eq(v.animator.clips.ready, on, "clip layer baked when enabled")
		var hit := _run(v, a, 40, func(s: CombatAnimState, k: int) -> void:
			_hit_at(s, k, &"head", 2))
		var body := _run(v, a, 40, func(s: CombatAnimState, k: int) -> void:
			_hit_at(s, k, &"body", 2))
		a.hit_zone = &""
		a.rocked = 1.0
		_settle(v, a, 30)
		a.ko = true
		a.fall_kind = &"back"
		var low := INF
		var fall_jerk := Vector2.ZERO
		var fall := _run_jerk(v, a, int(DamageSystem.FALL_TIME * 60.0) + 20, func(s: CombatAnimState, k: int) -> void:
			s.rocked = 0.0
			if k * DT < DamageSystem.FALL_TIME:
				s.down_state = &"falling"
				s.down_time = k * DT
			else:
				s.down_state = &"down"
				s.down_time = k * DT - DamageSystem.FALL_TIME)
		fall_jerk = fall
		for j in TC.joints(v):
			assert_true(j.is_finite(), "finite joints")
			low = minf(low, j.y)
		lines.append("  clip layer %-5s head hit %.4f, body hit %.4f, KO fall %.4f m/frame, largest change of a joint step between frames %.4f m (landing); lowest joint %.3f m" % [
				"on" if on else "off", hit, body, fall_jerk.x, fall_jerk.y, low])
		# A body falling flat reaches ~10 m/s at the mat (0.17 m/frame): speed is fine, a
		# one-frame spike above that is a pop.
		assert_lt(fall_jerk.x, 0.2, "KO fall has no pop (clip layer %s)" % on)
		if on:
			assert_lt(fall_jerk.y, 0.1, "the clip KO fall settles instead of stopping dead")
		assert_lt(hit, 0.06, "head hit has no pop (clip layer %s)" % on)
		assert_gt(low, -0.02, "lying KO stays above the mat")
		v.free()
	print("\n".join(lines))


## Like _run, but returns Vector2(largest joint step, largest change of the largest joint
## step from one frame to the next).
func _run_jerk(v: FighterVisual, a: CombatAnimState, frames: int, fn: Callable) -> Vector2:
	var prev := TC.joints(v)
	var worst := 0.0
	var jerk := 0.0
	var last := 0.0
	for k in frames:
		fn.call(a, k)
		v.update_visual(DT, 0.0, 0.0, a)
		var st := TC.max_step(v, prev)
		prev = TC.joints(v)
		worst = maxf(worst, st)
		if k > 0:
			jerk = maxf(jerk, absf(st - last))
		last = st
	return Vector2(worst, jerk)


## A knockout next to the fence: the lying body stays inside the cage (visual root slides
## inwards; the simulation keeps only the root inside). A KO always falls backwards: once
## with the back to the fence (falls into it), once facing it.
func test_knockdown_stays_inside_the_cage() -> void:
	var cage := GrappleData.CAGE_INRADIUS
	var lines := PackedStringArray()
	for on: bool in [false, true]:
		for kind: StringName in [&"back_to_fence", &"facing_fence"]:
			var v := _make(&"striker")
			v.animator.clip_layer_enabled = on
			var a := CombatAnimState.new()
			# At x = 3.1 facing -x: the back is towards the fence (normal +x).
			a.self_pos = Vector3(3.1, 0.0, 0.0)
			a.self_yaw = -PI / 2.0 if kind == &"back_to_fence" else PI / 2.0
			a.cage_inradius = cage
			_settle(v, a, 20)
			a.ko = true
			a.fall_kind = &"back"
			var worst := 0.0
			var step := _run(v, a, 90, func(s: CombatAnimState, k: int) -> void:
				if k * DT < DamageSystem.FALL_TIME:
					s.down_state = &"falling"
					s.down_time = k * DT
				else:
					s.down_state = &"down"
					s.down_time = k * DT - DamageSystem.FALL_TIME)
			worst = _cage_reach(v, a)
			lines.append("  KO %-13s clip %-5s: furthest joint %.3f m from the centre along a fence normal (fence %.2f), max step %.3f" % [
					kind, "on" if on else "off", worst, cage, step])
			assert_lt(worst, cage - 0.05, "KO %s (clip %s) lies inside the fence" % [kind, on])
			assert_lt(step, 0.2, "keeping inside the cage does not pop")
			v.free()
	print("\n".join(lines))


static func _cage_reach(v: FighterVisual, a: CombatAnimState) -> float:
	var c := cos(a.self_yaw)
	var s := sin(a.self_yaw)
	var worst := 0.0
	for j in TC.joints(v):
		var wx := a.self_pos.x + j.x * c + j.z * s
		var wz := a.self_pos.z - j.x * s + j.z * c
		for i in 8:
			var ang := float(i) * PI / 4.0
			worst = maxf(worst, wx * sin(ang) + wz * cos(ang))
	return worst
