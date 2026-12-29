extends TestCase
## Quaternius UAL1 clip library (assets/animations/ual1/, CC0): the libraries load, the
## clips the MMA game can use exist, every bone track maps onto the fighter skeleton
## (same UE5-mannequin bone names, no retarget), the core bones are animated, and the
## hybrid proof of concept (UalHybridPoc) round-trips a clip pose through FighterPose +
## FighterRig and lands an IK hand override on its target.

const CHARACTER := "res://assets/characters/striker/striker.glb"

## Clips the MMA prototype can use (see docs/ual1_clips.md). Godot strips "_Loop".
const CORE_CLIPS: Array[StringName] = [&"Idle", &"Walk", &"Jog_Fwd", &"Sprint", &"Hit_Head",
		&"Hit_Chest", &"Death01", &"Punch_Jab", &"Punch_Cross", &"Dance", &"Roll",
		&"Jump_Land", &"Sitting_Exit"]

const CORE_BONES: Array[String] = ["root", "pelvis", "spine_01", "spine_02", "spine_03",
		"neck_01", "Head", "clavicle_l", "clavicle_r", "upperarm_l", "upperarm_r",
		"lowerarm_l", "lowerarm_r", "hand_l", "hand_r", "thigh_l", "thigh_r", "calf_l",
		"calf_r", "foot_l", "foot_r", "ball_l", "ball_r"]


func _character() -> Node3D:
	var inst := (load(CHARACTER) as PackedScene).instantiate() as Node3D
	(Engine.get_main_loop() as SceneTree).root.add_child(inst)
	return inst


static func _skeleton(n: Node) -> Skeleton3D:
	return n.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D


func test_libraries_load() -> void:
	var lib := UalClipSampler.library()
	if not assert_true(lib != null, "UAL1_Standard.glb animation library"):
		return
	assert_eq(lib.get_animation_list().size(), 43, "UAL1 has 43 clips")
	var rm := load(UalClipSampler.RM_LIBRARY_PATH) as AnimationLibrary
	if assert_true(rm != null, "UAL1_Standard_RM.glb imports as an AnimationLibrary"):
		assert_eq(rm.get_animation_list().size(), 43, "RM library has 43 clips")
	assert_true(FileAccess.file_exists("res://assets/animations/ual1/License.txt"), "CC0 licence copied")


func test_core_clips_exist() -> void:
	var lib := UalClipSampler.library()
	for c in CORE_CLIPS:
		if assert_true(lib.has_animation(c), "clip " + c):
			assert_gt(lib.get_animation(c).length, 0.1, "clip length " + c)
	assert_true(UalClipSampler.is_loop_clip(&"Idle"), "Idle loops")
	assert_true(UalClipSampler.is_loop_clip(&"Walk"), "Walk loops")
	assert_false(UalClipSampler.is_loop_clip(&"Hit_Head"), "Hit_Head is a one-shot")


func test_bone_tracks_map_to_character_skeleton() -> void:
	var ch := _character()
	var sk := _skeleton(ch)
	var lib := UalClipSampler.library()
	var missing := PackedStringArray()
	for c in lib.get_animation_list():
		var a := lib.get_animation(c)
		for ti in a.get_track_count():
			var bn := String(a.track_get_path(ti).get_concatenated_subnames())
			if bn != "" and sk.find_bone(bn) < 0 and not missing.has(bn):
				missing.append(bn)
	assert_eq(missing.size(), 0, "track bones missing on the character: " + ", ".join(missing))
	# Same skeleton layout: every library bone exists on the character and vice versa.
	var src := UalClipSampler.source_bone_names()
	assert_eq(src.size(), sk.get_bone_count(), "bone count")
	for n in src:
		assert_true(sk.find_bone(n) >= 0, "character bone " + n)
	ch.queue_free()


func test_core_bones_animated_in_core_clips() -> void:
	var lib := UalClipSampler.library()
	for c in CORE_CLIPS:
		var a := lib.get_animation(c)
		var rot := {}
		for ti in a.get_track_count():
			if a.track_get_type(ti) == Animation.TYPE_ROTATION_3D:
				rot[String(a.track_get_path(ti).get_concatenated_subnames())] = true
		for b in CORE_BONES:
			assert_true(rot.has(b), "%s rotates %s" % [c, b])


func test_sampled_idle_stands_on_the_floor() -> void:
	var ch := _character()
	var sk := _skeleton(ch)
	var s := UalClipSampler.new()
	s.setup(sk)
	assert_near(s.hip_scale, 1.035, 0.01, "hip height ratio character / mannequin")
	var rig := FighterRig.new()
	rig.setup(sk)
	var poc := UalHybridPoc.new()
	poc.setup(rig)
	for t: float in [0.0, 0.7, 1.4, 2.1]:
		s.sample(&"Idle", t)
		poc.refresh_globals()
		for side in 2:
			var ay: float = poc.g[rig.b_foot[side]].origin.y
			assert_true(ay > 0.03 and ay < 0.16, "Idle t=%.1f ankle %d height %.3f" % [t, side, ay])
		var py: float = poc.g[rig.b_pelvis].origin.y
		assert_true(py > 0.85 and py < 1.05, "Idle pelvis height %.3f" % py)
	ch.queue_free()


## Route B: clip -> FighterPose goals -> FighterRig.apply reproduces the clip's fists and
## ankles (the IK lands exactly where the clip had them).
func test_goal_extraction_round_trip() -> void:
	var ch := _character()
	var sk := _skeleton(ch)
	var s := UalClipSampler.new()
	s.setup(sk)
	var rig := FighterRig.new()
	rig.setup(sk)
	var poc := UalHybridPoc.new()
	poc.setup(rig)
	var p := FighterPose.new()
	for c: StringName in [&"Idle", &"Walk", &"Punch_Jab", &"Hit_Head"]:
		var len := s.clip_length(c)
		for k in 4:
			var t := len * (k + 0.5) / 4.0
			s.sample(c, t)
			poc.refresh_globals()
			var want_fist: Array[Vector3] = []
			var want_ankle: Array[Vector3] = []
			for side in 2:
				want_fist.append(poc.fist_of(side))
				want_ankle.append(poc.g[rig.b_foot[side]].origin)
			poc.extract_goals(p)
			rig.apply(p)
			poc.refresh_globals()
			for side in 2:
				var fist := poc.fist_of(side)
				assert_lt(fist.distance_to(want_fist[side]), 0.02, "%s t=%.2f fist %d" % [c, t, side])
				assert_lt(poc.g[rig.b_foot[side]].origin.distance_to(want_ankle[side]), 0.02,
						"%s t=%.2f ankle %d" % [c, t, side])
	ch.queue_free()


## Route A: a clip pose with the left fist re-solved by FighterRig's IK lands on target.
func test_ik_override_hits_target() -> void:
	var ch := _character()
	var sk := _skeleton(ch)
	var s := UalClipSampler.new()
	s.setup(sk)
	var rig := FighterRig.new()
	rig.setup(sk)
	var poc := UalHybridPoc.new()
	poc.setup(rig)
	var target := Vector3(0.12, 1.45, 0.45)
	for t: float in [0.3, 1.2]:
		s.sample(&"Idle", t)
		poc.ik_override_hand(0, target, Vector3(0.4, -1.0, -0.3), 1.0)
		poc.refresh_globals()
		var fist := poc.fist_of(0)
		assert_lt(fist.distance_to(target), 0.01, "IK fist error at t=%.1f" % t)
	ch.queue_free()
