class_name ClipViewer
extends Node3D
## UAL1 / UAL2 clip viewer (scenes/clip_viewer.tscn, `-- --lib=ual2` for UAL2): the striker character (our tints, gloves,
## hair) plays a Quaternius UAL1 clip on the LEFT, and a second striker runs the CURRENT
## procedural FighterAnimator for the matching situation on the RIGHT ("twin"), in the
## arena lighting. Loops the clip, writes a contact sheet and quits (Movie Maker writes the
## .avi on quit):
##
##   Godot_v4.8-stable_win64.exe --path . --resolution 1280x720 --fixed-fps 60 \
##       --write-movie build/loops/ual_Idle_Loop.avi res://scenes/clip_viewer.tscn \
##       -- --clip=Idle_Loop [--mode=raw|ik|goals] [--twin=auto|none|idle|walk|...]
##
## Modes (left fighter):
##   raw   - clip bones sampled onto the rig (UalClipSampler), nothing else.
##   ik    - raw + FighterRig two-bone IK override of the LEFT hand (guard <-> jab target).
##   goals - clip -> FighterPose goals (UalHybridPoc) + procedural guard hands -> rig.apply().
## `-- --clip-info` (headless is fine) prints the clip table used in docs/ual1_clips.md.
## Output: build/loops/ual_<mode-prefix><clip>_sheet.png (12 frames over one cycle).

const OUT_DIR := "res://build/loops"
const SHEET_FRAMES := 12
const SPACING := 0.8
const YAW := 0.55

var clip: StringName = &"Idle_Loop"
var mode := "raw"
var twin_kind := "auto"
var out_name := ""
## Library: "ual" (UAL1, default) or "ual2" (`-- --lib=ual2`).
var lib_tag := "ual"
var lib_path := UalClipSampler.SCENE_PATH

var ual: FighterVisual
var twin: FighterVisual
var sampler := UalClipSampler.new()
var poc := UalHybridPoc.new()
var pose := FighterPose.new()
var anim := CombatAnimState.new()
var camera: Camera3D
var arena: Arena

var _t := 0.0
var _period := 2.0
var _clip_len := 0.0
var _chain: Array[StringName] = []
var _chain_len := PackedFloat32Array()
var _total := 6.0
var _twin_speed := 0.0
var _frames: Array[Image] = []
var _pending := 0
var _next_shot := 0.0
var _done := false


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	for arg in args:
		if arg.begins_with("--clip="):
			clip = StringName(arg.substr(7))
		elif arg.begins_with("--mode="):
			mode = arg.substr(7)
		elif arg.begins_with("--twin="):
			twin_kind = arg.substr(7)
		elif arg.begins_with("--lib="):
			lib_tag = arg.substr(6)
		elif arg.begins_with("--out="):
			out_name = arg.substr(6)
	lib_path = UalClipSampler.UAL2_SCENE_PATH if lib_tag == "ual2" else UalClipSampler.SCENE_PATH
	sampler = UalClipSampler.new(lib_path)
	if args.has("--clip-info"):
		_clip_info.call_deferred()
		return
	_build_scene()
	# `--clip=A+B` plays clips back to back (e.g. a fall followed by its getup).
	for part in String(clip).split("+"):
		_chain.append(StringName(part))
		_chain_len.append(sampler.clip_length(StringName(part)))
		_clip_len += _chain_len[_chain_len.size() - 1]
	_clip_len = maxf(_clip_len, 0.1)
	if _chain.size() == 1 and sampler.is_loop(clip):
		_period = _clip_len * maxi(1, ceili(1.2 / _clip_len))
		_total = maxf(4.0, _period * 3.0)
	else:
		_period = _clip_len + 0.8
		_total = _period * 3.0
	if twin_kind == "auto":
		twin_kind = _auto_twin(clip)
	if twin_kind == "walk" or twin_kind == "jog" or twin_kind == "sprint":
		var rm := load(UalClipSampler.rm_path_for(lib_path)) as AnimationLibrary
		var d := UalClipSampler.root_motion(rm, clip)
		# Clip speed, capped at the game's fast speed (FighterMovement.FAST_SPEED).
		_twin_speed = minf(Vector2(d.x, d.z).length() / _clip_len * sampler.hip_scale, FighterMovement.FAST_SPEED)
		if _twin_speed < 0.1:
			var fallback := {"walk": 1.4, "jog": 2.8, "sprint": 4.5}
			_twin_speed = float(fallback[twin_kind])
	if out_name == "":
		out_name = lib_tag + "_" + ("" if mode == "raw" else mode + "_") + String(clip).replace("+", "_then_")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	print("clip_viewer: %s mode=%s len=%.3f period=%.3f twin=%s speed=%.2f" % [clip, mode,
			_clip_len, _period, twin_kind, _twin_speed])


func _build_scene() -> void:
	var env := ArenaEnvironment.new()
	add_child(env)
	arena = Arena.new()
	add_child(arena)
	var preset := GameSettings.preset()
	arena.apply_quality(preset)
	env.apply_quality(preset)
	camera = Camera3D.new()
	camera.fov = 34.0
	camera.near = 0.05
	add_child(camera)
	camera.current = true
	camera.look_at_from_position(Vector3(0.0, 1.3, 3.8), Vector3(0.0, 0.88, 0.0))
	var def: Dictionary = FighterAttributes.ARCHETYPES[&"striker"]
	ual = FighterVisual.new()
	add_child(ual)
	ual.setup(def)
	ual.position = Vector3(-SPACING, 0.0, 0.0)
	ual.rotation.y = YAW
	sampler.setup(ual.skeleton)
	poc.setup(ual.rig)
	twin = FighterVisual.new()
	add_child(twin)
	twin.setup(def)
	twin.position = Vector3(SPACING, 0.0, 0.0)
	twin.rotation.y = YAW
	_label(Vector3(-SPACING, 2.15, 0.0), "%s %s  [%s]" % [lib_tag.to_upper(), clip, mode])
	_label(Vector3(SPACING, 2.15, 0.0), "current animator")


func _label(at: Vector3, text: String) -> void:
	var l := Label3D.new()
	l.text = text
	l.font_size = 40
	l.pixel_size = 0.004
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.position = at
	l.outline_size = 8
	add_child(l)


static func _auto_twin(c: StringName) -> String:
	var n := String(c)
	if n.contains("+") and not (n.begins_with("Hit_Knockback") or n.begins_with("Death")):
		n = n.get_slice("+", 0)
	if n.contains("+") and (n.begins_with("Hit_Knockback") or n.begins_with("Death")):
		return "knock_getup"
	if n.begins_with("Idle") or n == "Crouch_Idle":
		return "idle"
	if n.begins_with("Walk") or n == "Crouch_Fwd":
		return "walk"
	if n.begins_with("Jog"):
		return "jog"
	if n.begins_with("Sprint"):
		return "sprint"
	if n == "Hit_Head":
		return "hit_head"
	if n == "Hit_Chest":
		return "hit_body"
	if n.begins_with("Death"):
		return "fall"
	if n == "Sitting_Exit" or n == "Jump_Land" or n == "Roll":
		return "getup"
	if n == "Punch_Jab":
		return "jab"
	if n == "Punch_Cross":
		return "cross"
	if n.begins_with("Dance") or n == "Yes":
		return "celebrate"
	# UAL2.
	if n == "Hit_Knockback":
		return "knockdown"
	if n == "LayToIdle":
		return "getup"
	if n.begins_with("Melee_Hook"):
		return "rear_hook"
	if n == "Idle_Shield_Break" or n.begins_with("Zombie"):
		return "rocked"
	if n == "Sword_Block" or n == "Idle_Shield_Loop":
		return "block"
	if n == "OverhandThrow":
		return "rear_hook"
	return "idle"


func _process(delta: float) -> void:
	if _done or ual == null:
		return
	_t += delta
	var tc := fmod(_t, _period)
	_drive_clip(tc)
	_drive_twin(delta, tc)
	arena.update_visual(_t)
	if _t >= _next_shot and _frames.size() + _pending < SHEET_FRAMES and _t > _period:
		# Shots over the SECOND cycle (the procedural twin has settled by then).
		_next_shot = _t + _period / SHEET_FRAMES
		_pending += 1
		_grab.call_deferred()
	if _t >= _total:
		_done = true
		_finish.call_deferred()


## Left fighter: the clip (time tc within the cycle; one-shots hold their last frame).
func _drive_clip(tc: float) -> void:
	if _chain.size() == 1:
		sampler.sample(clip, tc if sampler.is_loop(clip) else minf(tc, _clip_len))
	else:
		var t := minf(tc, _clip_len)
		var i := 0
		while i < _chain.size() - 1 and t > _chain_len[i]:
			t -= _chain_len[i]
			i += 1
		sampler.sample(_chain[i], minf(t, _chain_len[i]))
	match mode:
		"ik":
			# Left fist: guard <-> jab extension, 1 Hz, eased; elbow pole from the guard.
			var guard: Vector3 = ual.library.stance.v[FighterPose.HAND_L]
			var reach := guard + Vector3(-0.05, 0.08, 0.42)
			var s := 0.5 - 0.5 * cos(TAU * _t)
			s = s * s * (3.0 - 2.0 * s)
			poc.ik_override_hand(0, guard.lerp(reach, s), ual.library.stance.v[FighterPose.ELBOW_L], 1.0)
		"goals":
			# Clip body, procedural guard: hands / elbows / wrists / clavicles from the
			# stance at 85 %, the rest from the clip; FighterRig solves it.
			poc.extract_goals(pose)
			var st := ual.library.stance
			for ch: int in [FighterPose.HAND_L, FighterPose.HAND_R, FighterPose.ELBOW_L,
					FighterPose.ELBOW_R, FighterPose.WRIST_L, FighterPose.WRIST_R,
					FighterPose.CLAV_L, FighterPose.CLAV_R]:
				var gv: Vector3 = st.v[ch]
				if ch == FighterPose.HAND_L or ch == FighterPose.HAND_R:
					# Guard follows the clip's chest: shift by the clip pelvis offset.
					gv += pose.v[FighterPose.HIP_POS] - st.v[FighterPose.HIP_POS]
				pose.v[ch] = pose.v[ch].lerp(gv, 0.85)
			ual.rig.apply(pose)


## Right fighter: the procedural animator in the matching situation.
func _drive_twin(delta: float, tc: float) -> void:
	var a := anim
	a.strike = &""
	a.hit_zone = &""
	a.down_state = &""
	a.ko = false
	a.celebrate = 0.0
	a.block = 0.0
	a.rocked = 0.0
	var fwd := 0.0
	var kind := twin_kind
	if StrikeData.STRIKES.has(StringName(kind)):
		kind = "strike"
	match kind:
		"walk", "jog", "sprint":
			fwd = _twin_speed
		"hit_head", "hit_body", "hit_heavy":
			a.hit_zone = &"body" if twin_kind == "hit_body" else &"head"
			a.hit_age = tc
			a.hit_strength = 1.0 if twin_kind == "hit_heavy" else 0.7
			a.hit_side = 0.0
			a.hit_blocked = false
		"rocked":
			a.rocked = 1.0
		"block":
			a.block = 1.0
		"strike":
			var id := StringName(twin_kind)
			var def: Dictionary = StrikeData.STRIKES[id]
			var tot := float(def.startup) + float(def.active) + float(def.recovery)
			if tc < tot:
				a.strike = id
				a.level = &"head"
				a.strike_time = tc
				a.strike_time_scale = 1.0
		"fall":
			a.fall_kind = &"back"
			a.fall_side = 0.0
			a.ko = true
			a.down_state = &"falling" if tc < DamageSystem.FALL_TIME else &"down"
			a.down_time = tc if tc < DamageSystem.FALL_TIME else tc - DamageSystem.FALL_TIME
		"knockdown", "knock_getup":
			# Non-KO knockdown on the back; knock_getup gets up when the clip chain's
			# second clip (the getup) starts.
			a.fall_kind = &"back"
			a.fall_side = 0.0
			var up_at := _chain_len[0] if twin_kind == "knock_getup" else INF
			if tc < DamageSystem.FALL_TIME:
				a.down_state = &"falling"
				a.down_time = tc
			elif tc < up_at:
				a.down_state = &"down"
				a.down_time = tc - DamageSystem.FALL_TIME
			elif tc < up_at + DamageSystem.GETUP_TIME:
				a.down_state = &"getting_up"
				a.down_time = tc - up_at
		"getup":
			a.fall_kind = &"back"
			if tc < 0.4:
				a.down_state = &"down"
				a.down_time = 2.0 + tc
			elif tc < 0.4 + DamageSystem.GETUP_TIME:
				a.down_state = &"getting_up"
				a.down_time = tc - 0.4
		"celebrate":
			a.celebrate = 1.0
	twin.update_visual(delta, fwd, 0.0, a)


func _grab() -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.convert(Image.FORMAT_RGB8)
	img.resize(640, 360, Image.INTERPOLATE_BILINEAR)
	_frames.append(img)
	_pending -= 1


func _finish() -> void:
	while _pending > 0:
		await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var cols := 4
	var rows := maxi(1, ceili(_frames.size() / float(cols)))
	var sheet := Image.create(cols * 640, rows * 360, false, Image.FORMAT_RGB8)
	for i in _frames.size():
		sheet.blit_rect(_frames[i], Rect2i(0, 0, 640, 360), Vector2i((i % cols) * 640, (i / cols) * 360))
	var path := ProjectSettings.globalize_path(OUT_DIR).path_join(out_name + "_sheet.png")
	sheet.save_png(path)
	print("clip_viewer: wrote ", path, " (", _frames.size(), " frames)")
	get_tree().quit()


## Prints the clip table (markdown) for docs/ual1_clips.md / docs/ual2_clips.md.
func _clip_info() -> void:
	var lib := UalClipSampler.library(lib_path)
	var rm := load(UalClipSampler.rm_path_for(lib_path)) as AnimationLibrary
	print("| Clip | Length (s) | Loop | Pelvis (in-place): min height m @ s; end dx, dz m | Root motion (RM, m: x, y, z) | Speed (m/s) |")
	print("| --- | --- | --- | --- | --- | --- |")
	for n in lib.get_animation_list():
		var a := lib.get_animation(n)
		var d := UalClipSampler.root_motion(rm, n)
		print("| %s | %.3f | %s | %s | %.2f, %.2f, %.2f | %.2f |" % [n, a.length,
				"yes" if UalClipSampler.is_loop_clip(n, lib_path) else "no", _pelvis_info(a),
				d.x, d.y, d.z, Vector2(d.x, d.z).length() / maxf(a.length, 0.001)])
	print("hip_scale(target/source) = ", _hip_scale_info())
	get_tree().quit()


func _hip_scale_info() -> float:
	var ps := load(FighterVisual.scene_path(&"striker")) as PackedScene
	var inst := ps.instantiate()
	var sk := inst.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	var s := UalClipSampler.new(lib_path)
	s.setup(sk)
	var h := s.hip_scale
	inst.free()
	return h


## Pelvis of the in-place clip in model space: lowest height (and when) and the horizontal
## offset at the end (falls / knockbacks move the hips although the root stays put).
func _pelvis_info(a: Animation) -> String:
	var root_b := UalClipSampler.source_rest_global("root", lib_path).basis
	for ti in a.get_track_count():
		if a.track_get_type(ti) != Animation.TYPE_POSITION_3D:
			continue
		if String(a.track_get_path(ti).get_concatenated_subnames()) != "pelvis":
			continue
		var min_y := INF
		var min_t := 0.0
		var t := 0.0
		while t <= a.length + 1e-4:
			var p := root_b * a.position_track_interpolate(ti, t)
			if p.y < min_y:
				min_y = p.y
				min_t = t
			t += 1.0 / 30.0
		var p0 := root_b * a.position_track_interpolate(ti, 0.0)
		var p1 := root_b * a.position_track_interpolate(ti, a.length)
		return "%.2f @ %.2f, %.2f, %.2f" % [min_y, min_t, p1.x - p0.x, p1.z - p0.z]
	return "-"
