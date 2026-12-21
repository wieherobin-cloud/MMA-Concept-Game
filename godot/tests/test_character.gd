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
	if limb == &"hand_l" or limb == &"hand_r":
		var s := 0 if limb == &"hand_l" else 1
		var g := pose_global(sk, rig.b_hand[s])
		p = g * Vector3(0.0, FighterRig.FIST_OFFSET, 0.0)
	else:
		var s := 0 if limb == &"foot_l" else 1
		p = pose_global(sk, rig.b_foot[s]).origin
	return p * v.height_scale


## Measures the end-effector error of one strike at the start of its active phase.
static func strike_error(v: FighterVisual, id: StringName, body: bool) -> float:
	var def: Dictionary = StrikeData.STRIKES[id]
	var a := CombatAnimState.new()
	a.strike = id
	a.level = &"body" if body else &"head"
	a.strike_time_scale = 1.0
	# Run the strike from its start so the cross-fade has finished.
	var t := 0.0
	var t_active := float(def.startup)
	while t < t_active - 1e-6:
		var dt := minf(1.0 / 120.0, t_active - t)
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
