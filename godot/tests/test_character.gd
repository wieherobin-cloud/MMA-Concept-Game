extends TestCase
## Character / animation checks: the striking fist (glove centre) or kicking ankle at the
## start of the active phase lands on the strike's hit path end point (StrikeData `to`,
## y += body_drop for body-level punches), measured on the skeleton's actual bone poses.

const TOLERANCE := 0.01


func _make(archetype: StringName) -> FighterVisual:
	var v := FighterVisual.new()
	# Skeleton3D only updates global bone poses inside the scene tree.
	(Engine.get_main_loop() as SceneTree).root.add_child(v)
	v.setup(FighterAttributes.ARCHETYPES[archetype])
	v.animator.idle_enabled = false
	return v


## Fighter-local position (sim frame) of the strike limb's end effector after the pose.
static func effector_local(v: FighterVisual, limb: StringName) -> Vector3:
	var sk := v.skeleton
	var rig := v.rig
	var p: Vector3
	if limb == &"elbow_r":
		p = pose_global(sk, rig.b_lower[1]).origin
	elif limb == &"hand_l" or limb == &"hand_r":
		var s := 0 if limb == &"hand_l" else 1
		var g := pose_global(sk, rig.b_hand[s])
		p = g * Vector3(0.0, FighterRig.FIST_OFFSET, 0.0)
	else:
		var s := 0 if limb == &"foot_l" else 1
		p = pose_global(sk, rig.b_foot[s]).origin
	return p * v.height_scale


## Measures the end-effector error of one strike at the moment it is fully out (a strike that
## hits nothing: StrikeContact.contact_time, inside the active phase).
static func strike_error(v: FighterVisual, id: StringName, body: bool) -> float:
	var def: Dictionary = StrikeData.STRIKES[id]
	var a := CombatAnimState.new()
	a.strike = id
	a.level = &"body" if body else &"head"
	a.strike_time_scale = 1.0
	# Run the strike from its start so the cross-fade has finished.
	var t := 0.0
	var t_contact := StrikeContact.contact_time(def, 1.0)
	while t < t_contact - 1e-6:
		var dt := minf(1.0 / 120.0, t_contact - t)
		t += dt
		a.strike_time = t
		v.update_visual(dt, 0.0, 0.0, a)
	var to: Vector3 = def.to
	if body:
		to.y += float(def.body_drop)
	var target := Vector3(to.x, to.y * v.height_scale, to.z)
	var got := effector_local(v, def.limb)
	var err := got.distance_to(target)
	# Back to guard for the next strike.
	a.strike = &""
	for i in 30:
		v.update_visual(1.0 / 60.0, 0.0, 0.0, a)
	return err


func test_strike_extension_reaches_hit_path_end() -> void:
	for arch: StringName in [&"striker", &"wrestler", &"bjj"]:
		var v := _make(arch)
		for id: StringName in StrikeData.STRIKE_IDS:
			var err := strike_error(v, id, false)
			var line := "  %s %-9s head %.3f m" % [arch, id, err]
			assert_lt(err, TOLERANCE, "%s %s head-level error %.3f m" % [arch, id, err])
			if StrikeData.STRIKES[id].can_target_body:
				var eb := strike_error(v, id, true)
				line += "  body %.3f m" % eb
				assert_lt(eb, TOLERANCE, "%s %s body-level error %.3f m" % [arch, id, eb])
			print(line)
		v.free()


func test_model_faces_forward_and_stands_on_ground() -> void:
	var v := _make(&"striker")
	var a := CombatAnimState.new()
	v.update_visual(1.0 / 60.0, 0.0, 0.0, a)
	var sk := v.skeleton
	var head := pose_global(sk, sk.find_bone("Head")).origin
	var nose_dir := pose_global(sk, sk.find_bone("Head")).basis * Vector3(0, 0, 1)
	assert_gt(head.y, 1.4, "head height")
	# Both feet near the ground in the guard stance.
	for s in 2:
		var f := pose_global(sk, v.rig.b_foot[s]).origin
		assert_lt(absf(f.y - PoseLibrary.ANKLE_Y), 0.06, "foot %d on the ground" % s)
	# Lead (left = +X) foot is in front of the rear foot.
	var fl := pose_global(sk, v.rig.b_foot[0]).origin
	var fr := pose_global(sk, v.rig.b_foot[1]).origin
	assert_gt(fl.z, fr.z, "orthodox: left foot leads")
	assert_gt(fl.x, fr.x, "left foot on the fighter's left")
	assert_true(nose_dir.length() > 0.5)
	v.free()


func test_block_raises_both_gloves_to_the_head() -> void:
	var v := _make(&"striker")
	var a := CombatAnimState.new()
	a.block = 1.0
	for i in 20:
		v.update_visual(1.0 / 60.0, 0.0, 0.0, a)
	var head := v.rig.head_pos
	for s in 2:
		var d := v.rig.fist_pos[s].distance_to(head + Vector3(0, 0.08, 0.1))
		assert_lt(d, 0.2, "glove %d near the face (%.3f)" % [s, d])
	v.free()


## Model-space bone transform composed from the skeleton's current LOCAL bone poses.
## (Skeleton3D's cached global poses only refresh once per frame in Godot 4.8, and these
## tests run several poses within one frame.)
static func pose_global(sk: Skeleton3D, b: int) -> Transform3D:
	var t := sk.get_bone_pose(b)
	var p := sk.get_bone_parent(b)
	while p >= 0:
		t = sk.get_bone_pose(p) * t
		p = sk.get_bone_parent(p)
	return t


# --- Phase 3: knockdowns ----------------------------------------------------------

## Lowest bone height (world metres) of the visual, from its actual local bone poses and the
## model (root) transform.
static func lowest_bone(v: FighterVisual) -> float:
	var sk := v.skeleton
	var xf := v.model.transform
	var low := INF
	for b in sk.get_bone_count():
		var y := (xf * pose_global(sk, b).origin).y
		low = minf(low, y)
	return low


## Runs fall -> down -> (get-up) and returns the lowest bone height seen while not standing.
static func run_knockdown(v: FighterVisual, kind: StringName, side: float, ko: bool) -> float:
	var a := CombatAnimState.new()
	for i in 10:
		v.update_visual(1.0 / 60.0, 0.0, 0.0, a)
	a.fall_kind = kind
	a.fall_side = side
	a.ko = ko
	var low := INF
	var dt := 1.0 / 60.0
	a.down_state = &"falling"
	a.down_time = 0.0
	while a.down_time < DamageSystem.FALL_TIME:
		v.update_visual(dt, 0.0, 0.0, a)
		low = minf(low, lowest_bone(v))
		a.down_time += dt
	a.down_state = &"down"
	a.down_time = 0.0
	while a.down_time < 3.0:
		v.update_visual(dt, 0.0, 0.0, a)
		low = minf(low, lowest_bone(v))
		a.down_time += dt
	if not ko:
		a.down_state = &"getting_up"
		a.down_time = 0.0
		while a.down_time < DamageSystem.GETUP_TIME:
			v.update_visual(dt, 0.0, 0.0, a)
			low = minf(low, lowest_bone(v))
			a.down_time += dt
	return low


func test_knockdowns_stay_above_the_mat() -> void:
	for arch: StringName in [&"striker", &"wrestler", &"bjj"]:
		var v := _make(arch)
		var worst := INF
		for kind: StringName in [&"back", &"front"]:
			for side: float in [-0.7, 0.0, 0.7]:
				var low := run_knockdown(v, kind, side, false)
				worst = minf(worst, low)
				assert_gt(low, -0.02, "%s %s fall (side %.1f): lowest bone %.3f m" % [arch, kind, side, low])
		var low_ko := run_knockdown(v, &"back", 0.3, true)
		assert_gt(low_ko, -0.02, "%s KO: lowest bone %.3f m" % [arch, low_ko])
		print("  %s knockdowns: lowest bone %.3f m (falls + get-ups), %.3f m (KO)" % [arch, worst, low_ko])
		v.free()


## Model-space fists and ankles of a visual (sim frame, metres).
static func end_points(v: FighterVisual) -> PackedVector3Array:
	var out := PackedVector3Array()
	var sk := v.skeleton
	var xf := v.model.transform
	for s in 2:
		out.append(xf * (pose_global(sk, v.rig.b_hand[s]) * Vector3(0.0, FighterRig.FIST_OFFSET, 0.0)))
		out.append(xf * pose_global(sk, v.rig.b_foot[s]).origin)
	return out


static func max_dist(a: PackedVector3Array, b: PackedVector3Array) -> float:
	var m := 0.0
	for i in a.size():
		m = maxf(m, a[i].distance_to(b[i]))
	return m


func test_getup_ends_exactly_in_stance() -> void:
	for kind: StringName in [&"back", &"front"]:
		var ref := _make(&"striker")
		var a0 := CombatAnimState.new()
		ref.update_visual(1.0 / 60.0, 0.0, 0.0, a0)
		var stance := end_points(ref)
		var v := _make(&"striker")
		run_knockdown(v, kind, 0.4, false)
		var a := CombatAnimState.new()
		a.fall_kind = kind
		a.fall_side = 0.4
		a.down_state = &"getting_up"
		a.down_time = DamageSystem.GETUP_TIME
		v.update_visual(1.0 / 60.0, 0.0, 0.0, a)
		var d_end := max_dist(end_points(v), stance)
		assert_lt(d_end, 0.02, "%s get-up end vs stance %.4f m" % [kind, d_end])
		a.down_state = &""
		a.down_time = 0.0
		v.update_visual(1.0 / 60.0, 0.0, 0.0, a)
		var d_after := max_dist(end_points(v), stance)
		assert_lt(d_after, 0.02, "%s first standing frame vs stance %.4f m" % [kind, d_after])
		assert_true(v.animator.root_xf.is_equal_approx(Transform3D.IDENTITY), "root back to identity")
		print("  get-up (%s): end %.4f m, first standing frame %.4f m from the stance" % [kind, d_end, d_after])
		ref.free()
		v.free()


func test_reset_snaps_from_ko_to_stance() -> void:
	var ref := _make(&"wrestler")
	ref.update_visual(1.0 / 60.0, 0.0, 0.0, CombatAnimState.new())
	var stance := end_points(ref)
	var v := _make(&"wrestler")
	run_knockdown(v, &"back", -0.5, true)
	# Fight reset: every state back to "" in one frame.
	v.update_visual(1.0 / 60.0, 0.0, 0.0, CombatAnimState.new())
	var d := max_dist(end_points(v), stance)
	assert_lt(d, 0.02, "after reset %.4f m from the stance" % d)
	assert_true(v.animator.root_xf.is_equal_approx(Transform3D.IDENTITY), "root identity after reset")
	ref.free()
	v.free()


# --- Phase 5: grappling -------------------------------------------------------------

const GROUND := [&"guard", &"half_guard", &"side_control", &"mount", &"back"]


## One grapple scenario: state, role, previous state / role, action (id, length) and extras.
static func grapple_cases() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var free_actions := { &"clinch_reach": 0.25, &"whiff": 0.4, &"shoot": 0.4, &"sprawl": 0.6,
			&"stuffed": 0.7, &"dive": 0.5 }
	for id: StringName in free_actions:
		out.append({ st = &"", role = &"", act = id, len = free_actions[id] })
	for role: StringName in [&"control", &"held"]:
		out.append({ st = &"clinch", role = role, prev = &"" })
		for id: StringName in [&"knee", &"short_punch", &"c_elbow", &"break", &"trip", &"sprawl"]:
			out.append({ st = &"clinch", role = role, act = id, len = 0.5, block = 0.5 })
	for role: StringName in [&"top", &"bottom"]:
		out.append({ st = &"takedown", role = role, prev = &"" })
		out.append({ st = &"takedown", role = role, prev = &"clinch", prev_role = &"control" if role == &"top" else &"held" })
		for st: StringName in GROUND:
			out.append({ st = st, role = role, prev = &"takedown" })
			out.append({ st = &"standup", role = role, prev = st, dur = 1.0 })
	out.append({ st = &"takedown", role = &"top", act = &"dive", len = 0.5 })
	out.append({ st = &"takedown", role = &"bottom", from_down = true })
	for st: StringName in GROUND:
		for id: StringName in [&"g_punch", &"g_elbow", &"g_body", &"advance", &"standup"]:
			out.append({ st = st, role = &"top", act = id, len = 0.6 })
		for id: StringName in [&"escape", &"sweep", &"getup", &"g_up_punch"]:
			out.append({ st = st, role = &"bottom", act = id, len = 0.8, block = 1.0, hit = true, rocked = 0.7 })
	out.append({ st = &"back", role = &"top", act = &"choke_sink", len = 0.6 })
	out.append({ st = &"back", role = &"top", act = &"choking", len = 3.0, choke = 0.8 })
	out.append({ st = &"back", role = &"bottom", act = &"hand_fight", len = 0.3, choke = 0.5, block = 1.0 })
	out.append({ st = &"back", role = &"bottom", tapped = true, choke = 1.0 })
	out.append({ st = &"mount", role = &"bottom", ko = true, hit = true })
	out.append({ st = &"standup", role = &"bottom", prev = &"mount", ko = true })
	return out


## Sets the anim state for scenario `c` at time `t` in the grapple state.
static func set_grapple(a: CombatAnimState, c: Dictionary, t: float) -> void:
	a.grapple = c.st
	a.grapple_role = c.role
	a.grapple_prev = c.get("prev", c.st)
	a.grapple_prev_role = c.get("prev_role", c.role)
	a.grapple_time = t
	a.block = float(c.get("block", 0.0)) if t > 0.4 else 0.0
	a.rocked = float(c.get("rocked", 0.0))
	a.choke = float(c.get("choke", 0.0))
	a.tapped = bool(c.get("tapped", false))
	a.ko = bool(c.get("ko", false))
	var act: StringName = c.get("act", &"")
	var t0 := 0.4
	var al := float(c.get("len", 0.5))
	if act != &"" and (t >= t0 and t < t0 + al or (c.st == &"takedown" and act == &"dive")):
		a.grapple_action = act
		a.grapple_action_time = t - t0 if c.st != &"takedown" else t
		a.grapple_action_len = al
	else:
		a.grapple_action = &""
		a.grapple_action_time = 0.0
	if bool(c.get("hit", false)) and t > 0.5:
		a.hit_zone = &"head" if int(t * 3.0) % 2 == 0 else &"body"
		a.hit_age = fmod(t - 0.5, 0.33)
		a.hit_strength = 1.0
		a.hit_side = 0.5
	else:
		a.hit_zone = &""


static func has_nan(v: FighterVisual) -> bool:
	for x: Vector3 in v.animator.pose.v:
		if not x.is_finite():
			return true
	var r := v.animator.root_xf
	if not (r.origin.is_finite() and r.basis.x.is_finite() and r.basis.y.is_finite() and r.basis.z.is_finite()):
		return true
	var sk := v.skeleton
	for b in sk.get_bone_count():
		if not sk.get_bone_pose_position(b).is_finite() or not sk.get_bone_pose_rotation(b).is_finite():
			return true
	return false


## World positions of the main joints (pelvis, head, fists, elbows, knees, ankles).
static func joints(v: FighterVisual) -> PackedVector3Array:
	var out := PackedVector3Array()
	var sk := v.skeleton
	var xf := v.model.transform
	var r := v.rig
	for b: int in [r.b_pelvis, r.b_head, r.b_hand[0], r.b_hand[1], r.b_lower[0], r.b_lower[1],
			r.b_calf[0], r.b_calf[1], r.b_foot[0], r.b_foot[1]]:
		out.append(xf * pose_global(sk, b).origin)
	return out


func test_grapple_states_no_nan_and_above_the_mat() -> void:
	var archs: Array[StringName] = [&"striker", &"wrestler", &"bjj"]
	var vis: Array[FighterVisual] = []
	for arch in archs:
		vis.append(_make(arch))
	var cases := grapple_cases()
	var dt := 1.0 / 60.0
	var worst := INF
	var worst_name := ""
	for i in cases.size():
		var c := cases[i]
		var v := vis[i % vis.size()]
		var a := CombatAnimState.new()
		for k in 10:
			v.update_visual(dt, 0.0, 0.0, a)
		if bool(c.get("from_down", false)):
			a.down_state = &"down"
			a.down_time = 1.0
			for k in 5:
				v.update_visual(dt, 0.0, 0.0, a)
			a.down_state = &""
		var dur := float(c.get("dur", 0.4 + float(c.get("len", 0.5)) + 0.5))
		var name := "%s/%s/%s" % [c.st, c.role, c.get("act", c.get("prev", ""))]
		var t := 0.0
		var nan := false
		var low := INF
		while t < dur:
			t += dt
			set_grapple(a, c, t)
			v.update_visual(dt, 0.0, 0.0, a)
			if has_nan(v):
				nan = true
			low = minf(low, lowest_bone(v))
		assert_false(nan, "%s: NaN in the pose" % name)
		assert_gt(low, -0.02, "%s: lowest bone %.3f m" % [name, low])
		if low < worst:
			worst = low
			worst_name = name
		# Back to free fighting for the next case (fight reset).
		v.update_visual(dt, 0.0, 0.0, CombatAnimState.new())
	print("  %d grapple scenarios, lowest bone %.3f m (%s)" % [cases.size(), worst, worst_name])
	for v in vis:
		v.free()


## Largest per-frame jump of any main joint while running `frames` frames of `fn`.
static func max_step(v: FighterVisual, prev: PackedVector3Array) -> float:
	var cur := joints(v)
	var m := max_dist(prev, cur)
	prev.clear()
	prev.append_array(cur)
	return m


func test_standing_to_clinch_blend_is_continuous() -> void:
	for dead_blend: bool in [false, true]:
		for role: StringName in [&"control", &"held"]:
			var v := _make(&"striker")
			v.animator.grapple_dead_blend = dead_blend
			var a := CombatAnimState.new()
			var dt := 1.0 / 60.0
			for k in 20:
				v.update_visual(dt, 0.0, 0.0, a)
			var prev := joints(v)
			var stand := joints(v)
			var c := { st = &"clinch", role = role, prev = &"", prev_role = &"" }
			var worst := 0.0
			var t := 0.0
			var first := -1.0
			while t < 0.6:
				set_grapple(a, c, t)
				v.update_visual(dt, 0.0, 0.0, a)
				if first < 0.0:
					first = max_dist(stand, joints(v))
				worst = maxf(worst, max_step(v, prev))
				t += dt
			# Clinch end pose is reached.
			var held := joints(v)
			assert_lt(first, 0.02, "clinch %s: first frame %.3f m from the stance" % [role, first])
			assert_lt(worst, 0.06, "clinch %s: largest per-frame jump %.3f m" % [role, worst])
			assert_gt(max_dist(stand, held), 0.15, "clinch %s pose differs from the stance" % role)
			# And back out (clinch break -> free): no pop.
			var out_worst := 0.0
			for k in 20:
				v.update_visual(dt, 0.0, 0.0, CombatAnimState.new())
				out_worst = maxf(out_worst, max_step(v, prev))
			if dead_blend:
				assert_lt(out_worst, 0.1, "clinch %s release: per-frame jump %.3f m" % [role, out_worst])
			print("  clinch %s (dead blend %s): first frame %.4f m, max step %.4f m, release step %.4f m" % [
					role, dead_blend, first, worst, out_worst])
			v.free()


func test_role_swap_and_state_changes_blend() -> void:
	var dt := 1.0 / 60.0
	# [from case, to case]: a sweep (guard bottom -> half guard top), the reverse (top swept
	# to bottom), an advance, an escape, takedown -> guard, standup -> free.
	var seqs := [
		[{ st = &"guard", role = &"bottom" }, { st = &"half_guard", role = &"top", prev = &"guard", prev_role = &"bottom" }],
		[{ st = &"guard", role = &"top" }, { st = &"half_guard", role = &"bottom", prev = &"guard", prev_role = &"top" }],
		[{ st = &"half_guard", role = &"top" }, { st = &"side_control", role = &"top", prev = &"half_guard", prev_role = &"top" }],
		[{ st = &"mount", role = &"bottom" }, { st = &"half_guard", role = &"bottom", prev = &"mount", prev_role = &"bottom" }],
		[{ st = &"side_control", role = &"top" }, { st = &"mount", role = &"top", prev = &"side_control", prev_role = &"top" }],
		[{ st = &"mount", role = &"top" }, { st = &"back", role = &"top", prev = &"mount", prev_role = &"top" }],
		[{ st = &"takedown", role = &"bottom", prev = &"" }, { st = &"guard", role = &"bottom", prev = &"takedown", prev_role = &"bottom" }],
		[{ st = &"takedown", role = &"top", prev = &"" }, { st = &"guard", role = &"top", prev = &"takedown", prev_role = &"top" }],
	]
	for dead_blend: bool in [false, true]:
		for seq: Array in seqs:
			var v := _make(&"bjj")
			v.animator.grapple_dead_blend = dead_blend
			var a := CombatAnimState.new()
			var c0: Dictionary = seq[0]
			var c1: Dictionary = seq[1]
			var t := 0.0
			while t < 1.0:
				t += dt
				set_grapple(a, c0, t)
				v.update_visual(dt, 0.0, 0.0, a)
			var prev := joints(v)
			var before := joints(v)
			var worst := 0.0
			var first := -1.0
			t = 0.0
			while t < 0.6:
				set_grapple(a, c1, t)
				v.update_visual(dt, 0.0, 0.0, a)
				if first < 0.0:
					first = max_dist(before, joints(v))
				worst = maxf(worst, max_step(v, prev))
				t += dt
			var name := "%s/%s -> %s/%s" % [c0.st, c0.role, c1.st, c1.role]
			assert_lt(first, 0.12, "%s: first frame jumps %.3f m" % [name, first])
			assert_lt(worst, 0.16, "%s: largest per-frame jump %.3f m" % [name, worst])
			print("  %s (dead blend %s): first frame %.3f m, max step %.3f m" % [name, dead_blend, first, worst])
			v.free()
	# Standup ends exactly in the live stance, so the first free frame does not pop.
	var ref := _make(&"wrestler")
	ref.update_visual(dt, 0.0, 0.0, CombatAnimState.new())
	var stance := end_points(ref)
	for role: StringName in [&"top", &"bottom"]:
		var v := _make(&"wrestler")
		var a := CombatAnimState.new()
		var c := { st = &"standup", role = role, prev = &"guard", prev_role = role }
		var t := 0.0
		while t < GrapplePoses.STANDUP_TIME:
			t = minf(t + dt, GrapplePoses.STANDUP_TIME)
			set_grapple(a, c, t)
			v.update_visual(dt, 0.0, 0.0, a)
		var d_end := max_dist(end_points(v), stance)
		v.update_visual(dt, 0.0, 0.0, CombatAnimState.new())
		var d_free := max_dist(end_points(v), stance)
		assert_lt(d_end, 0.02, "standup %s end vs stance %.4f m" % [role, d_end])
		assert_lt(d_free, 0.02, "standup %s first free frame vs stance %.4f m" % [role, d_free])
		v.free()
	ref.free()


## The ground poses put the hips over the root (contract section 4: in ground states the
## simulation places the root at the HIPS).
func test_ground_poses_have_the_hips_over_the_root() -> void:
	var dt := 1.0 / 60.0
	for st: StringName in GROUND:
		for role: StringName in [&"top", &"bottom"]:
			var v := _make(&"striker")
			var a := CombatAnimState.new()
			var c := { st = st, role = role }
			var t := 0.0
			while t < 0.8:
				t += dt
				set_grapple(a, c, t)
				v.update_visual(dt, 0.0, 0.0, a)
			var pel := v.model.transform * pose_global(v.skeleton, v.rig.b_pelvis).origin
			var head := v.model.transform * pose_global(v.skeleton, v.rig.b_head).origin
			var off := Vector2(pel.x, pel.z).length()
			assert_lt(off, 0.08, "%s %s: pelvis %.3f m from the root" % [st, role, off])
			assert_lt(pel.y, 0.6, "%s %s: pelvis height %.2f m" % [st, role, pel.y])
			if role == &"bottom" and st != &"back":
				# Lying on the back: head behind the hips (-Z), low.
				assert_lt(head.z, -0.45, "%s bottom: head behind the hips (z %.2f)" % [st, head.z])
				assert_lt(head.y, 0.45, "%s bottom: head low (y %.2f)" % [st, head.y])
			v.free()


## Shorts and glove straps have the colour of the corner, whoever stands in it.
func test_shorts_follow_the_corner() -> void:
	for id: StringName in FighterAttributes.ARCHETYPES:
		var shown := {}
		for corner: StringName in [&"red", &"blue"]:
			var f := Fighter.new()
			(Engine.get_main_loop() as SceneTree).root.add_child(f)
			f.setup(FighterAttributes.for_corner(id, corner, &"nobody"), corner)
			var gear := _gear(f.visual)
			assert_eq(gear.get_shader_parameter("recolor"), 1.0, "%s in the %s corner is recoloured" % [id, corner])
			assert_eq(gear.get_shader_parameter("second"), 0.0, "%s keeps the own outfit" % id)
			assert_eq(gear.get_shader_parameter("paint_color"), FighterVisual.PAINT[id], "%s main colour" % id)
			shown[corner] = gear.get_shader_parameter("corner_color")
			f.free()
		assert_gt(shown[&"red"].x, 4.0 * shown[&"red"].z, "%s: red in the red corner" % id)
		assert_gt(shown[&"blue"].z, 4.0 * shown[&"blue"].x, "%s: blue in the blue corner" % id)


## The same fighter in both corners: the blue one has another name, hair and outfit, the same
## attributes, and the shared table is not changed.
func test_mirror_match_is_told_apart() -> void:
	for id: StringName in FighterAttributes.ARCHETYPES:
		var before := FighterAttributes.ARCHETYPES[id].duplicate(true) as Dictionary
		var red := FighterAttributes.for_corner(id, &"red", id)
		var blue := FighterAttributes.for_corner(id, &"blue", id)
		assert_eq(red, before, "%s in the red corner is the original" % id)
		assert_true(red.name != blue.name, "%s: two names" % id)
		assert_le(String(blue.name).length(), String(red.name).length(), "%s: the name fits the plate" % id)
		assert_true(red.appearance.hair != blue.appearance.hair, "%s: two hair colours" % id)
		assert_eq(blue.attributes, red.attributes, "%s: same strength" % id)
		assert_eq(blue.appearance.height, red.appearance.height, "%s: same height" % id)
		var f := Fighter.new()
		(Engine.get_main_loop() as SceneTree).root.add_child(f)
		f.setup(blue, &"blue")
		assert_eq(_gear(f.visual).get_shader_parameter("second"), 1.0, "%s: second outfit" % id)
		f.free()
		assert_eq(FighterAttributes.ARCHETYPES[id], before, "%s: the table is unchanged" % id)


static func _gear(v: FighterVisual) -> ShaderMaterial:
	for mi: MeshInstance3D in v.skeleton.find_children("*", "MeshInstance3D", true, false):
		for s in mi.mesh.get_surface_count():
			if mi.mesh.surface_get_material(s).resource_name == "Gear":
				return mi.get_surface_override_material(s) as ShaderMaterial
	return null
