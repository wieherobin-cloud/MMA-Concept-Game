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
				results[&"combo_base"] = base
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
	assert_lt(results[&"combo_retrigger"], minf(results[&"combo_base"] + 0.025, 0.06), "second hit of a combo pops")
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
	var short := -INF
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
			if dist <= 1.0:
				worst = minf(worst, gap)
			if dist <= 0.85:
				short = maxf(short, gap)
			a.strike = &""
			_settle(v, a, 30)
		print(line)
	print("  deepest penetration (opponent at 0.7-1.0 m): %.3f m" % worst)
	print("  largest gap left at 0.7-0.85 m (should land, not stop short): %.3f m" % short)
	assert_gt(worst, -0.03, "strikes stop on the opponent (deepest %.3f m)" % worst)
	assert_lt(short, 0.03, "strikes in range land on the target (largest gap %.3f m)" % short)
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
		["backward", -1.4, 0.0, &""], ["backward fast", -1.7, 0.0, &""],
		["jab while walking", 1.4, 0.0, &"jab"],
	]
	var worst_stretch := 0.0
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
		var a0 := TC.pose_global(v.skeleton, v.rig.b_foot[0]).origin
		var a1 := TC.pose_global(v.skeleton, v.rig.b_foot[1]).origin
		var stance_len := Vector2(a0.x - a1.x, a0.z - a1.z).length() * v.height_scale
		var stretch := 0.0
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
			if k > 60:
				var f0 := TC.pose_global(v.skeleton, v.rig.b_foot[0]).origin
				var f1 := TC.pose_global(v.skeleton, v.rig.b_foot[1]).origin
				stretch = maxf(stretch, Vector2(f0.x - f1.x, f0.z - f1.z).length() * v.height_scale - stance_len)
		var mean := sum / maxf(n, 1.0)
		if c[3] == &"":
			worst_stretch = maxf(worst_stretch, stretch)
		print("  %-18s planted-foot slide %.3f m/s (body %.2f m/s, %d samples), stance stretched by up to %.3f m" % [c[0], mean, vel.length(), n, stretch])
		worst = maxf(worst, mean / vel.length())
		v.free()
	print("  worst slide: %.0f %% of body speed" % (worst * 100.0))
	assert_lt(worst, 0.09, "planted feet slide at %.0f %% of body speed" % (worst * 100.0))
	print("  worst stance stretch while moving: %.3f m" % worst_stretch)
	assert_lt(worst_stretch, 0.2, "no lunge: the stance stretches by %.3f m mid-step" % worst_stretch)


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
		v.animator.clip_ko_enabled = on
		v.animator.clip_getup_enabled = on
		v.animator.clip_stagger_enabled = false  # own test: test_ual2_getup_and_stagger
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
			v.animator.clip_ko_enabled = on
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


## Repeated hits (HitReactions through FighterAnimator._hit): deterministic for the same hit
## sequence and no pop, also when a hit lands into the previous reaction. (The per-strike
## reaction shapes are tested in test_hit_reactions.gd.)
func test_hit_reaction_variants() -> void:
	var lines := PackedStringArray()
	for zone: StringName in [&"head", &"body", &"legs"]:
		var runs: Array = []
		for rep in 2:
			var v := _make(&"striker", false)
			var a := CombatAnimState.new()
			_settle(v, a, 20)
			var peaks := PackedVector3Array()
			var worst := 0.0
			for hit in 3:
				var step := _run(v, a, 40, func(s: CombatAnimState, k: int) -> void:
					_hit_at(s, k, zone, 1)
					s.hit_strength = 0.8)
				worst = maxf(worst, step)
				# Peak of the next hit (same age for every variant).
				a.hit_zone = &""
				_settle(v, a, 2)
				_run(v, a, 6, func(s: CombatAnimState, k: int) -> void:
					_hit_at(s, k, zone, 1)
					s.hit_strength = 0.8)
				peaks.append_array(TC.joints(v))
				a.hit_zone = &""
				_settle(v, a, 40)
			runs.append(peaks)
			assert_lt(worst, 0.07, "%s variants do not pop (%.3f)" % [zone, worst])
			if rep == 0:
				lines.append("  %-4s max joint step over 3 hits %.4f m" % [zone, worst])
			v.free()
		var p: PackedVector3Array = runs[0]
		var q: PackedVector3Array = runs[1]
		var same := true
		for i in p.size():
			if p[i].distance_to(q[i]) > 1e-4:
				same = false
		assert_true(same, "%s: same hit sequence, same reactions (deterministic)" % zone)
		var n := p.size() / 3
		var diff01 := 0.0
		var diff12 := 0.0
		for i in n:
			diff01 = maxf(diff01, p[i].distance_to(p[i + n]))
			diff12 = maxf(diff12, p[i + n].distance_to(p[i + 2 * n]))
		lines.append("  %-4s peak pose differs between successive hits by %.3f / %.3f m" % [zone, diff01, diff12])
	print("\n".join(lines))


## UAL2 clip get-up (LayToIdle) and heavy-hit stagger (Idle_Shield_Break), off vs on:
## pops, floor penetration, pelvis slide; the get-up must end on the stance (see also
## test_character.gd::test_getup_ends_exactly_in_stance with the defaults).
func test_ual2_getup_and_stagger() -> void:
	if not ResourceLoader.exists(UalClipSampler.UAL2_SCENE_PATH):
		print("  UAL2 library not in the project: skipped")
		return
	var lines := PackedStringArray()
	for on: bool in [false, true]:
		var v := _make(&"striker")
		v.animator.clip_getup_enabled = on
		v.animator.clip_stagger_enabled = on
		var a := CombatAnimState.new()
		_settle(v, a, 20)
		if on:
			assert_true(v.animator.clips.ready2, "UAL2 clips baked")
		var ref := TC.joints(v)
		# Back knockdown (not KO): fall, 1 s down, get-up, 0.5 s standing.
		a.fall_kind = &"back"
		a.fall_side = 0.3
		var fall_n := int(DamageSystem.FALL_TIME * 60.0)
		var up_n := int(round(DamageSystem.GETUP_TIME * 60.0))
		_run(v, a, fall_n + 60, func(s: CombatAnimState, k: int) -> void:
			if k < fall_n:
				s.down_state = &"falling"
				s.down_time = k * DT
			else:
				s.down_state = &"down"
				s.down_time = (k - fall_n) * DT)
		var low := INF
		var slide := 0.0
		var pel_prev := TC.joints(v)[0]
		var prev := TC.joints(v)
		var worst := 0.0
		var worst_k := -1
		for k in up_n + 30:
			if k < up_n:
				a.down_state = &"getting_up"
				a.down_time = k * DT
			else:
				a.down_state = &""
				a.down_time = 0.0
			v.update_visual(DT, 0.0, 0.0, a)
			var st := TC.max_step(v, prev)
			if st > worst:
				worst = st
				worst_k = k
			prev = TC.joints(v)
			low = minf(low, TC.lowest_bone(v))
			var pel := prev[0]
			slide = maxf(slide, Vector2(pel.x - pel_prev.x, pel.z - pel_prev.z).length())
			pel_prev = pel
		var end_d := 0.0
		var now := TC.joints(v)
		for i in now.size():
			end_d = maxf(end_d, now[i].distance_to(ref[i]))
		lines.append("  get-up  clips %-3s max joint step %.4f m/frame (frame %d of %d), pelvis planar step max %.4f m/frame, lowest bone %.3f m, 0.5 s after: %.3f m from the stance" % [
				"on" if on else "off", worst, worst_k, up_n, slide, low, end_d])
		# The procedural get-up peaks at 0.157 m/frame (fast hip-to-knee swing): the clip
		# get-up must not be worse.
		assert_lt(worst, 0.16, "get-up has no pop (clips %s)" % on)
		if on:
			# (clips off = the procedural get-up in down_poses.gd, owned by another author:
			# reported, not gated here.)
			assert_gt(low, -0.02, "clip get-up stays above the mat")
		assert_lt(end_d, 0.05, "back in the stance after the get-up (clips %s)" % on)
		# Heavy head hit, then the rocked onset a few frames later.
		a.down_state = &""
		_settle(v, a, 30)
		var base := TC.joints(v)
		var peak := 0.0
		prev = TC.joints(v)
		var hw := 0.0
		for k in 50:
			_hit_at(a, k, &"head", 1)
			a.hit_strength = 1.0
			a.hit_side = 0.6
			a.rocked = 1.0 if k >= 3 else 0.0
			v.update_visual(DT, 0.0, 0.0, a)
			hw = maxf(hw, TC.max_step(v, prev))
			prev = TC.joints(v)
			peak = maxf(peak, prev[1].distance_to(base[1]))
		lines.append("  stagger clips %-3s heavy head hit + rocked: max joint step %.4f m/frame, head moves up to %.3f m" % [
				"on" if on else "off", hw, peak])
		assert_lt(hw, 0.07, "heavy hit has no pop (clips %s)" % on)
		v.free()
	print("\n".join(lines))


## A strike on the high guard: the forearms are pushed back towards the face (more on the
## struck side), the body sinks a little, and it all recovers without a pop.
func test_block_absorbs_the_impact() -> void:
	var v := _make(&"striker", false)
	var a := CombatAnimState.new()
	a.block = 1.0
	_settle(v, a, 40)
	var base := TC.joints(v)
	var prev := TC.joints(v)
	var worst := 0.0
	var hand_back := [0.0, 0.0]
	var sink := 0.0
	for k in 40:
		a.hit_zone = &"head"
		a.hit_age = k * DT
		a.hit_strength = 1.0
		a.hit_side = 0.8
		a.hit_blocked = true
		v.update_visual(DT, 0.0, 0.0, a)
		var j := TC.joints(v)
		worst = maxf(worst, TC.max_step(v, prev))
		prev = j
		for s in 2:
			hand_back[s] = maxf(hand_back[s], base[2 + s].z - j[2 + s].z)
		sink = maxf(sink, base[0].y - j[0].y)
	print("  blocked hook from the left: hands pushed back L %.3f / R %.3f m, pelvis sinks %.3f m, max joint step %.4f m/frame" % [hand_back[0], hand_back[1], sink, worst])
	assert_gt(hand_back[0], hand_back[1], "the struck side is driven back more")
	assert_gt(hand_back[0], 0.04, "forearms absorb the blow")
	assert_gt(sink, 0.015, "the body sinks into the knees")
	assert_lt(worst, 0.05, "no pop")
	v.free()


## Ground TKO: the beaten bottom fighter goes from the grapple pose straight to &"down" + ko
## (no &"falling"). He must stay on the ground (no Death01 collapse from standing height),
## crossfade from the grapple pose without a pop, and come round later (DownPoses).
func test_ground_ko_stays_on_the_ground() -> void:
	for clips_on in [true, false]:
		var v := _make(&"bjj", true)
		v.animator.clip_ko_enabled = clips_on
		var a := CombatAnimState.new()
		a.grapple = &"mount"
		a.grapple_role = &"bottom"
		for k in 90:
			a.grapple_time = k * DT
			v.update_visual(DT, 0.0, 0.0, a)
		var prev := TC.joints(v)
		var worst := 0.0
		var pel_max := 0.0
		a.grapple = &""
		a.grapple_role = &""
		a.grapple_prev = &"mount"
		a.down_state = &"down"
		a.ko = true
		a.fall_kind = &"back"
		for k in 120:
			a.down_time = k * DT
			v.update_visual(DT, 0.0, 0.0, a)
			var stp := TC.max_step(v, prev)
			worst = maxf(worst, stp)
			var pel := (v.model.transform * TC.pose_global(v.skeleton, v.rig.b_pelvis).origin).y
			pel_max = maxf(pel_max, pel)
		print("  ground KO (clips %s): max joint step %.4f m/frame, pelvis up to %.3f m" % [clips_on, worst, pel_max])
		assert_lt(pel_max, 0.45, "ground KO stays on the ground (clips %s)" % clips_on)
		assert_lt(worst, 0.07, "ground KO: no pop from the grapple pose (clips %s)" % clips_on)
		v.free()


## Winner's celebration, both variants: no pops over 9 s (ramp, roar, turns / kneeling
## cycle); the kneeling variant has both knees on the mat and the feet stay on it.
func test_celebration_variants() -> void:
	for variant in 2:
		var v := _make(&"striker", true)
		v.animator.celebrate_variant = variant
		var a := CombatAnimState.new()
		var prev := TC.joints(v)
		var worst := 0.0
		var foot_max := 0.0
		var knee_y := 9.0
		for k in 540:
			a.celebrate = clampf(k * DT / 0.8, 0.0, 1.0)
			v.update_visual(DT, 0.0, 0.0, a)
			worst = maxf(worst, TC.max_step(v, prev))
			var j := TC.joints(v)
			foot_max = maxf(foot_max, minf(j[8].y, j[9].y))
			if k == 300:
				knee_y = maxf(j[6].y, j[7].y)
		print("  celebrate %d: max joint step %.4f m/frame, lower foot up to %.3f m, knees at 5 s %.3f m" % [variant, worst, foot_max, knee_y])
		assert_lt(worst, 0.07, "celebrate %d: no pop" % variant)
		assert_lt(foot_max, 0.2, "celebrate %d: a foot stays on the mat" % variant)
		if variant == 1:
			assert_lt(knee_y, 0.15, "celebrate 1: both knees on the mat")
		v.free()


## Loser after the fight (CombatAnimState.lost, read by name): standing, hands go onto the
## hips and the head drops, without pops; sitting bottom of a stand-up likewise smooth.
func test_loser_pose() -> void:
	for grappled in [false, true]:
		var v := _make(&"striker", true)
		var a := CombatAnimState.new()
		if grappled:
			a.grapple = &"standup"
			a.grapple_role = &"bottom"
			a.choke = 1.0
		for k in 60:
			v.update_visual(DT, 0.0, 0.0, a)
		var prev := TC.joints(v)
		var worst := 0.0
		a.set(&"lost", 1.0)
		for k in 360:
			v.update_visual(DT, 0.0, 0.0, a)
			worst = maxf(worst, TC.max_step(v, prev))
		var j := TC.joints(v)
		print("  loser (grappled %s): max joint step %.4f m/frame, hands at %.2f / %.2f m, pelvis %.2f m" % [
				grappled, worst, j[2].y, j[3].y, j[0].y])
		assert_lt(worst, 0.07, "loser pose: no pop (grappled %s)" % grappled)
		if not grappled:
			assert_lt(absf(j[2].y - j[0].y), 0.25, "hands on the hips (left)")
			assert_lt(absf(j[3].y - j[0].y), 0.25, "hands on the hips (right)")
		v.free()
