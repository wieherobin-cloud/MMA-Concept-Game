extends TestCase
## Quaternius UAL2 clip library (assets/animations/ual2/, CC0): loads next to UAL1 through
## the same UalClipSampler, maps 1:1 onto the fighter skeleton (same UE5-mannequin bones and
## rests as UAL1), and the MMA-relevant clips (docs/ual2_clips.md) exist, sample sanely and
## round-trip through FighterPose goals + FighterRig.

const CHARACTER := "res://assets/characters/Superhero_Male_FullBody.gltf"
const LIB := UalClipSampler.UAL2_SCENE_PATH

## Clips proposed for the clip layer or kept as references (docs/ual2_clips.md).
const MMA_CLIPS: Array[StringName] = [&"Hit_Knockback", &"LayToIdle", &"Idle_Shield_Break",
		&"Melee_Hook", &"Melee_Hook_Rec", &"OverhandThrow", &"Sword_Block", &"Yes"]


func _character() -> Node3D:
	var inst := (load(CHARACTER) as PackedScene).instantiate() as Node3D
	(Engine.get_main_loop() as SceneTree).root.add_child(inst)
	return inst


static func _skeleton(n: Node) -> Skeleton3D:
	return n.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D


func test_ual2_libraries_load() -> void:
	var lib := UalClipSampler.library(LIB)
	if not assert_true(lib != null, "UAL2_Standard.glb animation library"):
		return
	assert_eq(lib.get_animation_list().size(), 43, "UAL2 has 43 clips")
	var rm := load(UalClipSampler.UAL2_RM_LIBRARY_PATH) as AnimationLibrary
	if assert_true(rm != null, "UAL2_Standard_RM.glb imports as an AnimationLibrary"):
		assert_eq(rm.get_animation_list().size(), 43, "RM library has 43 clips")
	assert_true(FileAccess.file_exists("res://assets/animations/ual2/License.txt"), "CC0 licence copied")
	# UAL1 stays the default library and is unaffected.
	assert_true(UalClipSampler.library().has_animation(&"Death01"), "UAL1 still default")
	assert_false(lib.has_animation(&"Death01"), "UAL2 is a different library")


func test_ual2_mma_clips_exist() -> void:
	var lib := UalClipSampler.library(LIB)
	for c in MMA_CLIPS:
		if assert_true(lib.has_animation(c), "clip " + c):
			assert_gt(lib.get_animation(c).length, 0.3, "clip length " + c)
	assert_false(UalClipSampler.is_loop_clip(&"LayToIdle", LIB), "LayToIdle is a one-shot")
	assert_true(UalClipSampler.is_loop_clip(&"Idle_FoldArms", LIB), "Idle_FoldArms loops")


func test_ual2_bones_match_character_and_ual1_rests() -> void:
	var ch := _character()
	var sk := _skeleton(ch)
	var lib := UalClipSampler.library(LIB)
	var missing := PackedStringArray()
	for c in lib.get_animation_list():
		var a := lib.get_animation(c)
		for ti in a.get_track_count():
			var bn := String(a.track_get_path(ti).get_concatenated_subnames())
			if bn != "" and sk.find_bone(bn) < 0 and not missing.has(bn):
				missing.append(bn)
	assert_eq(missing.size(), 0, "track bones missing on the character: " + ", ".join(missing))
	var names := UalClipSampler.source_bone_names(LIB)
	assert_eq(names.size(), sk.get_bone_count(), "bone count")
	# Same mannequin as UAL1: identical rests, so the UAL1 retarget numbers hold.
	var worst := 0.0
	for n in names:
		assert_true(sk.find_bone(n) >= 0, "character bone " + n)
		var r1 := UalClipSampler.source_rest_global(n)
		var r2 := UalClipSampler.source_rest_global(n, LIB)
		worst = maxf(worst, r1.origin.distance_to(r2.origin))
	assert_lt(worst, 0.001, "UAL1 / UAL2 rest joint positions")
	ch.queue_free()


## Measured key moments the clip-layer proposals rely on (docs/ual2_clips.md).
func test_ual2_key_moments() -> void:
	var ch := _character()
	var sk := _skeleton(ch)
	var s := UalClipSampler.new(LIB)
	s.setup(sk)
	var rig := FighterRig.new()
	rig.setup(sk)
	var poc := UalHybridPoc.new()
	poc.setup(rig)
	# LayToIdle: lying on the back at 0..0.4 s, standing at the end.
	s.sample(&"LayToIdle", 0.2)
	poc.refresh_globals()
	assert_lt(poc.g[rig.b_pelvis].origin.y, 0.12, "LayToIdle starts lying")
	assert_lt(poc.g[rig.b_head].origin.z, -0.6, "LayToIdle starts on the back (head behind)")
	s.sample(&"LayToIdle", s.clip_length(&"LayToIdle"))
	poc.refresh_globals()
	assert_gt(poc.g[rig.b_pelvis].origin.y, 0.88, "LayToIdle ends standing")
	for side in 2:
		assert_lt(poc.g[rig.b_foot[side]].origin.y, 0.16, "LayToIdle ends with feet on the mat")
	# Hit_Knockback ends lying on the back where LayToIdle starts (they chain).
	s.sample(&"Hit_Knockback", s.clip_length(&"Hit_Knockback"))
	poc.refresh_globals()
	var kb_head := poc.g[rig.b_head].origin
	s.sample(&"LayToIdle", 0.0)
	poc.refresh_globals()
	assert_lt(kb_head.distance_to(poc.g[rig.b_head].origin), 0.1, "Knockback end == LayToIdle start")
	# Idle_Shield_Break: the head is thrown back >= 0.3 m at 0.1-0.2 s with both feet planted.
	s.sample(&"Idle_Shield_Break", 0.15)
	poc.refresh_globals()
	assert_lt(poc.g[rig.b_head].origin.z, -0.3, "Shield_Break head recoil")
	for side in 2:
		assert_lt(poc.g[rig.b_foot[side]].origin.y, 0.14, "Shield_Break feet planted")
	ch.queue_free()


func test_ual2_goal_round_trip() -> void:
	var ch := _character()
	var sk := _skeleton(ch)
	var s := UalClipSampler.new(LIB)
	s.setup(sk)
	var rig := FighterRig.new()
	rig.setup(sk)
	var poc := UalHybridPoc.new()
	poc.setup(rig)
	var p := FighterPose.new()
	for c: StringName in [&"LayToIdle", &"Idle_Shield_Break", &"Melee_Hook"]:
		var length := s.clip_length(c)
		for k in 4:
			var t := length * (k + 0.5) / 4.0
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
				# Arms: 4 cm. In extreme torso poses (sit-up, LayToIdle ~1 s: spine flexed and
				# twisted, arm straight to the mat) the spine euler split of FighterRig differs
				# from the clip, the shoulder moves and a straight arm cannot reach: measured 3.4 cm.
				assert_lt(poc.fist_of(side).distance_to(want_fist[side]), 0.04, "%s t=%.2f fist %d" % [c, t, side])
				assert_lt(poc.g[rig.b_foot[side]].origin.distance_to(want_ankle[side]), 0.02,
						"%s t=%.2f ankle %d" % [c, t, side])
	ch.queue_free()
