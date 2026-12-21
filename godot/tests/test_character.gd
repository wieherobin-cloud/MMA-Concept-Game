extends TestCase
## Character / animation checks: the striking fist (glove centre) or kicking ankle at the
## start of the active phase lands on the strike's hit path end point (StrikeData `to`,
## y += body_drop for body-level punches), measured on the skeleton's actual bone poses.

const TOLERANCE := 0.10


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
