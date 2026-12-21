class_name CharacterPreview
extends Node3D
## Character preview: the three archetypes side by side in their guard (looping through
## the strikes when run normally). With `-- --screenshot` it poses all three in each state
## (guard, walk, every strike at full extension, block, head hit), saves a front 3/4 view
## screenshot of each to user://char_<name>.png and to godot/build/screens/, then quits.
## Optional `-- --screenshot --close` uses a close-up camera on the striker.

## Phase 3 damage / knockdown states (`-- --screenshot --phase3`).
const STATES3: Array[StringName] = [
	&"rocked", &"body_hurt", &"limp", &"celebrate", &"fall_back_0", &"fall_back_30",
	&"fall_back_60", &"fall_back_100", &"down_back", &"ko_50", &"ko_down", &"fall_front_30",
	&"fall_front_60", &"fall_front_100", &"down_front", &"getup_back_30", &"getup_back_60",
	&"getup_back_90", &"getup_front_30", &"getup_front_60", &"getup_front_100",
]

const STATES: Array[StringName] = [
	&"guard", &"walk", &"jab", &"cross", &"lead_hook", &"rear_hook", &"uppercut", &"leg_kick",
	&"body_kick", &"head_kick", &"jab_body", &"block", &"head_hit", &"body_hit", &"leg_hit",
]

var fighters: Array[FighterVisual] = []
var anims: Array[CombatAnimState] = []
var camera: Camera3D
var _screenshot := false
var _close := false
var _side := false
var _demo_time := 0.0


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	_screenshot = args.has("--screenshot")
	_close = args.has("--close")
	_side = args.has("--side")
	_build_stage()
	var ids: Array[StringName] = [&"wrestler", &"striker", &"bjj"]
	for i in 3:
		var v := FighterVisual.new()
		add_child(v)
		v.setup(FighterAttributes.ARCHETYPES[ids[i]])
		v.position = Vector3((i - 1) * 1.25, 0.0, 0.0)
		fighters.append(v)
		if (_side or _close) and i != 1:
			v.visible = false
		anims.append(CombatAnimState.new())
	if _screenshot:
		_run_screenshots.call_deferred()


func _build_stage() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.08, 0.085, 0.1)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.55, 0.58, 0.65)
	env.ambient_light_energy = 0.55
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.ssao_enabled = true
	env.glow_enabled = true
	env.glow_intensity = 0.3
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-42, 35, 0)
	key.light_energy = 2.2
	key.light_color = Color(1.0, 0.96, 0.9)
	key.shadow_enabled = true
	add_child(key)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-15, -130, 0)
	fill.light_energy = 0.7
	fill.light_color = Color(0.75, 0.82, 1.0)
	add_child(fill)
	var rim := SpotLight3D.new()
	rim.position = Vector3(0, 3.5, -3.0)
	rim.look_at_from_position(rim.position, Vector3(0, 1.2, 0))
	rim.light_energy = 8.0
	rim.spot_range = 8.0
	rim.spot_angle = 45.0
	add_child(rim)
	var floor_mi := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(12, 12)
	floor_mi.mesh = plane
	var fm := StandardMaterial3D.new()
	fm.albedo_color = Color(0.32, 0.33, 0.36)
	fm.roughness = 0.85
	floor_mi.material_override = fm
	add_child(floor_mi)
	camera = Camera3D.new()
	camera.fov = 40.0
	add_child(camera)
	_set_camera()


func _set_camera() -> void:
	var p3 := OS.get_cmdline_user_args().has("--phase3")
	if _side and p3:
		camera.look_at_from_position(Vector3(3.4, 1.35, -0.45), Vector3(0.0, 0.55, -0.5))
	elif p3 and _close:
		camera.look_at_from_position(Vector3(2.4, 1.6, 2.0), Vector3(0.0, 0.3, -0.5))
	elif p3:
		camera.look_at_from_position(Vector3(2.6, 2.2, 3.6), Vector3(0.0, 0.6, -0.5))
	elif _side:
		camera.look_at_from_position(Vector3(2.6, 1.1, 0.55), Vector3(0.0, 1.0, 0.55))
	elif _close:
		camera.look_at_from_position(Vector3(1.25, 1.35, 2.25), Vector3(0.0, 1.0, 0.45))
	else:
		camera.look_at_from_position(Vector3(2.3, 1.6, 4.3), Vector3(0.0, 1.0, 0.3))


func _process(delta: float) -> void:
	if _screenshot:
		return
	# Demo loop: every fighter cycles through the strikes, then blocks.
	_demo_time += delta
	var ids := StrikeData.STRIKE_IDS
	for i in fighters.size():
		var a := anims[i]
		var t := fmod(_demo_time + i * 0.4, ids.size() * 1.2 + 1.5)
		var idx := int(t / 1.2)
		a.block = 0.0
		if idx < ids.size():
			a.strike = ids[idx]
			a.strike_time = t - idx * 1.2
			var def: Dictionary = StrikeData.STRIKES[a.strike]
			if a.strike_time > StrikeData.strike_duration(def):
				a.strike = &""
		else:
			a.strike = &""
			a.block = 1.0
		fighters[i].update_visual(delta, 0.0, 0.0, a)


## Puts every fighter into `state` by simulating its timeline up to the key moment.
func _pose_state(state: StringName) -> void:
	for i in fighters.size():
		var v := fighters[i]
		var a := anims[i]
		# Reset to guard.
		a.strike = &""
		a.block = 0.0
		a.hit_zone = &""
		a.rocked = 0.0
		a.body_hurt = 0.0
		a.limp = 0.0
		a.down_state = &""
		a.ko = false
		a.celebrate = 0.0
		for k in 40:
			v.update_visual(1.0 / 60.0, 0.0, 0.0, a)
		var strike := state
		var body := false
		if state == &"jab_body":
			strike = &"jab"
			body = true
		if StrikeData.STRIKES.has(strike):
			var def: Dictionary = StrikeData.STRIKES[strike]
			a.strike = strike
			a.level = &"body" if body else &"head"
			a.strike_time_scale = 1.0
			var t := 0.0
			var t_end := float(def.startup) + float(def.active) * 0.5
			while t < t_end - 1e-6:
				var dt := minf(1.0 / 120.0, t_end - t)
				t += dt
				a.strike_time = t
				v.update_visual(dt, 0.0, 0.0, a)
		elif state == &"walk":
			for k in 37:
				v.update_visual(1.0 / 60.0, 1.6, 0.0, a)
		elif state == &"block":
			for k in 30:
				a.block = minf(1.0, a.block + 0.1)
				v.update_visual(1.0 / 60.0, 0.0, 0.0, a)
		elif state.ends_with("_hit"):
			a.hit_zone = &"head" if state == &"head_hit" else (&"body" if state == &"body_hit" else &"legs")
			a.hit_strength = 1.0
			a.hit_side = 0.6
			a.hit_blocked = false
			a.hit_age = 0.0
			while a.hit_age < 0.1:
				a.hit_age += 1.0 / 120.0
				v.update_visual(1.0 / 120.0, 0.0, 0.0, a)
		else:
			_pose_phase3(v, a, String(state))


func _run_screenshots() -> void:
	var out_dir := ProjectSettings.globalize_path("res://build/screens")
	DirAccess.make_dir_recursive_absolute(out_dir)
	var list := STATES3 if OS.get_cmdline_user_args().has("--phase3") else STATES
	var cols := 4 if list.size() <= 16 else 5
	var cw := 1920 / cols
	var chh := cw * 9 / 16
	var sheet := Image.create(1920, chh * ceili(list.size() / float(cols)), false, Image.FORMAT_RGB8)
	var idx := 0
	var suffix := "_side" if _side else ("_close" if _close else "")
	var only := PackedStringArray()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--only="):
			only = arg.substr(7).split(",")
	for state in list:
		if not only.is_empty() and not only.has(String(state)):
			continue
		_pose_state(state)
		for f in 3:
			await RenderingServer.frame_post_draw
		var img := get_viewport().get_texture().get_image()
		var fname := "char_%s%s.png" % [state, suffix]
		img.save_png("user://" + fname)
		img.save_png(out_dir.path_join(fname))
		print("saved ", out_dir.path_join(fname))
		img.convert(Image.FORMAT_RGB8)
		img.resize(cw, chh)
		sheet.blit_rect(img, Rect2i(0, 0, cw, chh), Vector2i((idx % cols) * cw, (idx / cols) * chh))
		idx += 1
	sheet.save_png(out_dir.path_join("char_sheet%s%s.png" % ["_p3" if list == STATES3 else "", suffix]))
	get_tree().quit()


## Phase 3 states: rocked / body_hurt / limp / celebrate, fall_<back|front>_<pct>,
## down_<back|front>, ko_<pct>, ko_down, getup_<back|front>_<pct>.
func _pose_phase3(v: FighterVisual, a: CombatAnimState, s: String) -> void:
	var parts := s.split("_")
	match s:
		"rocked":
			a.rocked = 1.0
			for k in 50:
				v.update_visual(1.0 / 60.0, 0.0, 0.0, a)
			return
		"body_hurt":
			a.body_hurt = 1.0
			for k in 30:
				v.update_visual(1.0 / 60.0, 0.0, 0.0, a)
			return
		"limp":
			a.limp = 1.0
			a.limp_leg = 0
			for k in 50:
				v.update_visual(1.0 / 60.0, 1.2, 0.0, a)
			return
		"celebrate":
			a.celebrate = 1.0
			for k in 60:
				v.update_visual(1.0 / 60.0, 0.0, 0.0, a)
			return
	a.fall_side = 0.4
	a.fall_kind = &"front" if s.contains("front") else &"back"
	a.ko = s.begins_with("ko")
	var pct := float(parts[parts.size() - 1]) / 100.0 if parts[parts.size() - 1].is_valid_int() else 1.0
	if s.begins_with("fall") or (a.ko and s != "ko_down"):
		a.down_state = &"falling"
		a.down_time = pct * DamageSystem.FALL_TIME
	elif s.begins_with("down") or s == "ko_down":
		a.down_state = &"down"
		a.down_time = 1.0
	else:
		a.down_state = &"getting_up"
		a.down_time = pct * DamageSystem.GETUP_TIME
	v.update_visual(1.0 / 60.0, 0.0, 0.0, a)
