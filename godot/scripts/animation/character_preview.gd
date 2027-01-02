class_name CharacterPreview
extends Node3D
## Character preview: the three archetypes side by side in their guard (looping through
## the strikes when run normally). With `-- --screenshot` it poses all three in each state
## (guard, walk, every strike at full extension, block, head hit), saves a front 3/4 view
## screenshot of each to user://char_<name>.png and to godot/build/screens/, then quits.
## Optional `-- --screenshot --close` uses a close-up camera on the striker.

## Phase 5 grappling scenes (`-- --screenshot --phase5`): two fighters (A = wrestler, top /
## control / attacker; B = BJJ, bottom / held / defender) placed with the contract layout
## (docs/phase5_grappling.md section 4: B's hips at the anchor facing +Z, A relative to it).
## Saved as build/screens/phase5_<name>.png (+ phase5_sheet.png). `--close` = 3/4 view.
const STATES5: Array[StringName] = [
	&"reach", &"whiff", &"shoot", &"sprawl", &"stuffed", &"dive",
	&"clinch", &"clinch_knee", &"clinch_punch", &"clinch_break", &"clinch_trip",
	&"td_15", &"td_30", &"td_45", &"td_60", &"td_75", &"td_100", &"dive_td", &"sprawl_late", &"trip_td_40", &"tdh_75", &"tdh_100", &"tds_60", &"tds_70", &"tds_80", &"tds_90", &"sprawl_flat",
	&"guard", &"guard_punch", &"guard_up_punch", &"guard_sweep", &"guard_getup",
	&"half_guard", &"half_elbow", &"side_control", &"side_body", &"side_escape",
	&"mount", &"mount_punch", &"mount_cover", &"mount_hit", &"mount_advance",
	&"back", &"back_sink", &"back_choke", &"back_tap", &"standup_40", &"standup_80",
	&"ko_mount",
]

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
var _phase5 := false
## Strike reviews: `--view=front|top|rear|right` films one fighter alone (`--arch=<id>`,
## default striker) from that side; `--at=<f>` poses strikes at f x startup (1 = contact),
## f > 1 = into the recovery (t = startup + active + (f - 1) x recovery).
var _view := ""
var _at := -1.0
var _solo := 1


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if args.has("--loops") or args.has("--loops-compare"):
		# Animation comparison loops (real simulation in the arena), see AnimLoops.
		add_child(AnimLoops.new())
		return
	_screenshot = args.has("--screenshot")
	_close = args.has("--close")
	_side = args.has("--side")
	_phase5 = args.has("--phase5")
	for arg in args:
		if arg.begins_with("--view="):
			_view = arg.substr(7)
		elif arg.begins_with("--at="):
			_at = float(arg.substr(5))
		elif arg.begins_with("--arch="):
			_solo = maxi(0, ["wrestler", "striker", "bjj"].find(arg.substr(7)))
	_build_stage()
	var ids: Array[StringName] = [&"wrestler", &"striker", &"bjj"]
	if _phase5:
		ids = [&"wrestler", &"bjj"]
	for i in ids.size():
		var v := FighterVisual.new()
		add_child(v)
		v.setup(FighterAttributes.ARCHETYPES[ids[i]])
		v.position = Vector3((i - 1) * 1.25, 0.0, 0.0)
		fighters.append(v)
		if _view != "":
			v.position = Vector3.ZERO
			v.visible = i == _solo
		elif (_side or _close) and i != 1 and not _phase5:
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
	match _view:
		"front":  # From the opponent's side, a little to the fighter's right.
			camera.look_at_from_position(Vector3(-1.0, 1.4, 3.2), Vector3(0.0, 1.0, 0.45))
			return
		"top":
			camera.look_at_from_position(Vector3(0.0, 4.6, 0.45), Vector3(0.0, 0.8, 0.45), Vector3(0, 0, 1))
			return
		"rear":
			camera.look_at_from_position(Vector3(1.5, 1.5, -2.5), Vector3(0.0, 1.0, 0.4))
			return
		"right":
			camera.look_at_from_position(Vector3(-3.6, 1.05, 0.5), Vector3(0.0, 0.9, 0.5))
			return
		"left":
			camera.look_at_from_position(Vector3(3.6, 1.05, 0.5), Vector3(0.0, 0.9, 0.5))
			return
	if _phase5 and _close:
		camera.fov = 40.0
		camera.look_at_from_position(Vector3(2.3, 1.55, 2.6), Vector3(0.0, 0.45, 0.1))
	elif _phase5:
		# Broadcast-like: perpendicular to the fighter line (z), from above, a bit closer.
		camera.fov = 35.0
		camera.look_at_from_position(Vector3(4.6, 2.4, 0.25), Vector3(0.0, 0.55, 0.2))
	elif _side and p3:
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
			if _at >= 0.0:
				t_end = float(def.startup) * _at if _at <= 1.0 else \
						float(def.startup) + float(def.active) + (_at - 1.0) * float(def.recovery)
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
	if _phase5:
		list = STATES5
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--list="):
			var l2: Array[StringName] = []
			list = l2
			for nm in arg.substr(7).split(","):
				list.append(StringName(nm))
	var cols := 4 if list.size() <= 16 else 5
	var cw := 1920 / cols
	var chh := cw * 9 / 16
	var sheet := Image.create(1920, chh * ceili(list.size() / float(cols)), false, Image.FORMAT_RGB8)
	var idx := 0
	var suffix := "_side" if _side else ("_close" if _close else "")
	if _view != "":
		suffix = "_%s_%s" % [["wrestler", "striker", "bjj"][_solo], _view]
	if _at >= 0.0:
		suffix += "_at%d" % roundi(_at * 100.0)
	var only := PackedStringArray()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--only="):
			only = arg.substr(7).split(",")
	for state in list:
		if not only.is_empty() and not only.has(String(state)):
			continue
		if _phase5:
			_pose5(state)
		else:
			_pose_state(state)
		for f in 3:
			await RenderingServer.frame_post_draw
		var img := get_viewport().get_texture().get_image()
		var fname := ("phase5_%s%s.png" if _phase5 else "char_%s%s.png") % [state, suffix]
		img.save_png("user://" + fname)
		img.save_png(out_dir.path_join(fname))
		print("saved ", out_dir.path_join(fname))
		img.convert(Image.FORMAT_RGB8)
		img.resize(cw, chh)
		sheet.blit_rect(img, Rect2i(0, 0, cw, chh), Vector2i((idx % cols) * cw, (idx / cols) * chh))
		idx += 1
	if _phase5:
		sheet.save_png(out_dir.path_join("phase5_sheet%s.png" % suffix))
	else:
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


# --- Phase 5 -------------------------------------------------------------------------

## Scenario of one Phase 5 screenshot: grapple state, roles (A, B), previous state, capture
## time in the state, actions (id, start time in the state, length) and extra fields.
func _scenario(n: String) -> Dictionary:
	var d := { st = &"", ra = &"", rb = &"", prev = &"", T = 1.0, aa = &"", a0 = 0.0, al = 0.5,
			ba = &"", b0 = 0.0, bl = 0.5, sep = 1.0, block_b = 0.0, hit_b = false, choke = 0.0,
			tapped = false, ko_b = false, lay = &"", down_b = false }
	var clinch := { st = &"clinch", ra = &"control", rb = &"held", prev = &"" }
	# Technique frame: tq-<state>-<action>-<percent>-<duration>-<actor 0 top / 1 bottom>.
	if n.begins_with("tq-"):
		var q := n.split("-")
		d.merge({ st = StringName(q[1]), ra = &"top", rb = &"bottom", prev = &"takedown" }, true)
		var dur := float(q[4])
		var key := "aa" if q[5] == "0" else "ba"
		d[key] = StringName(q[2])
		d[key.substr(0, 1) + "0"] = 0.5
		d[key.substr(0, 1) + "l"] = dur
		d.T = 0.5 + float(q[3]) / 100.0 * dur + 0.001
		d.lay = d.st
		return d
	match n:
		"reach": d.merge({ aa = &"clinch_reach", al = 0.25, T = 0.2 }, true)
		"whiff": d.merge({ aa = &"whiff", al = 0.4, T = 0.15 }, true)
		"shoot": d.merge({ aa = &"shoot", al = 0.4, T = 0.35, sep = 0.75 }, true)
		"sprawl": d.merge({ aa = &"shoot", al = 0.4, T = 0.35, sep = 0.75, ba = &"sprawl", bl = 0.6, b0 = 0.1 }, true)
		"sprawl_flat": d.merge({ aa = &"shoot", al = 0.4, T = 0.62, sep = 0.75, ba = &"sprawl", bl = 0.6, b0 = 0.25 }, true)
		"stuffed": d.merge({ aa = &"stuffed", al = 0.7, T = 0.3, sep = 0.7 }, true)
		"dive": d.merge({ aa = &"dive", al = 0.5, T = 0.3, sep = 1.4, down_b = true }, true)
		"clinch": d.merge(clinch, true)
		"clinch_knee": d.merge(clinch, true); d.merge({ aa = &"knee", a0 = 0.6, al = 0.55, T = 0.85 }, true)
		"clinch_punch": d.merge(clinch, true); d.merge({ aa = &"short_punch", a0 = 0.6, al = 0.4, T = 0.75 }, true)
		"clinch_elbow": d.merge(clinch, true); d.merge({ aa = &"c_elbow", a0 = 0.6, al = 0.6, T = 0.86 }, true)
		"clinch_break": d.merge(clinch, true); d.merge({ ba = &"break", b0 = 0.6, bl = 0.3, T = 0.78 }, true)
		"clinch_trip": d.merge(clinch, true); d.merge({ aa = &"trip", a0 = 0.6, al = 0.35, T = 0.9 }, true)
		"sprawl_late": d.merge({ aa = &"stuffed", al = 0.7, T = 0.3, sep = 0.7, ba = &"sprawl", bl = 0.6, b0 = 0.0 }, true)
		"trip_td_40": d.merge({ st = &"takedown", ra = &"top", rb = &"bottom", prev = &"clinch", T = 0.36 }, true)
		"td_15", "td_30", "td_45", "td_60", "td_75", "td_100":
			d.merge({ st = &"takedown", ra = &"top", rb = &"bottom", T = float(n.substr(3)) / 100.0 * 0.9 }, true)
		"tds_60", "tds_70", "tds_80", "tds_90":
			d.merge({ st = &"takedown", ra = &"top", rb = &"bottom", land = &"side_control",
					T = float(n.substr(4)) / 100.0 * 0.9 }, true)
		"tdh_75", "tdh_100":
			d.merge({ st = &"takedown", ra = &"top", rb = &"bottom", land = &"half_guard",
					T = float(n.substr(4)) / 100.0 * 0.9 }, true)
		"dive_td": d.merge({ st = &"takedown", ra = &"top", rb = &"bottom", aa = &"dive", al = 0.5, T = 0.3, down_b = true }, true)
		"standup_40", "standup_80":
			d.merge({ st = &"standup", ra = &"top", rb = &"bottom", prev = &"guard", lay = &"guard",
					T = float(n.substr(8)) / 100.0 * 0.8 }, true)
		"ko_mount": d.merge({ st = &"mount", ra = &"top", rb = &"bottom", prev = &"takedown", ko_b = true, T = 1.5 }, true)
		_:
			var parts := n.split("_")
			var st := n
			for s: String in ["guard", "half_guard", "side_control", "mount", "back"]:
				if n.begins_with(s):
					st = s
			if n.begins_with("half"):
				st = "half_guard"
			elif n.begins_with("side"):
				st = "side_control"
			d.st = StringName(st)
			d.ra = &"top"
			d.rb = &"bottom"
			d.prev = &"takedown"
			var act := parts[parts.size() - 1] if parts.size() > 1 and not n.ends_with("guard") and not n.ends_with("control") else ""
			match act:
				"punch": d.merge({ aa = &"g_punch", a0 = 0.6, al = 0.43, T = 0.78 }, true)
				"elbow": d.merge({ aa = &"g_elbow", a0 = 0.6, al = 0.65, T = 0.9 }, true)
				"body": d.merge({ aa = &"g_body", a0 = 0.6, al = 0.45, T = 0.8 }, true)
				"up_punch": pass
				"sweep": d.merge({ ba = &"sweep", b0 = 0.6, bl = 0.7, T = 0.95 }, true)
				"getup": d.merge({ ba = &"getup", b0 = 0.6, bl = 1.0, T = 1.2 }, true)
				"escape": d.merge({ ba = &"escape", b0 = 0.6, bl = 0.8, T = 0.95 }, true)
				"advance": d.merge({ aa = &"advance", a0 = 0.6, al = 0.7, T = 0.95 }, true)
				"cover": d.merge({ block_b = 1.0 }, true)
				"hit": d.merge({ aa = &"g_punch", a0 = 0.6, al = 0.43, T = 0.86, hit_b = true }, true)
				"sink": d.merge({ aa = &"choke_sink", a0 = 0.6, al = 0.6, T = 1.0 }, true)
				"choke": d.merge({ aa = &"choking", a0 = 0.6, al = 5.0, T = 1.5, choke = 0.6, ba = &"hand_fight", b0 = 1.38, bl = 0.3 }, true)
				"tap": d.merge({ aa = &"choking", a0 = 0.6, al = 5.0, T = 1.6, choke = 1.0, tapped = true }, true)
			if n == "guard_up_punch":
				d.merge({ ba = &"g_up_punch", b0 = 0.6, bl = 0.5, T = 0.8 }, true)
	if d.lay == &"":
		d.lay = d.st
	return d


func _reset_anim(a: CombatAnimState) -> void:
	a.strike = &""
	a.block = 0.0
	a.hit_zone = &""
	a.rocked = 0.0
	a.body_hurt = 0.0
	a.limp = 0.0
	a.down_state = &""
	a.ko = false
	a.celebrate = 0.0
	a.grapple = &""
	a.grapple_role = &""
	a.grapple_prev = &""
	a.grapple_prev_role = &""
	a.grapple_time = 0.0
	a.grapple_action = &""
	a.grapple_action_time = 0.0
	a.grapple_action_len = 0.0
	a.grapple_action_ok = false
	a.choke = 0.0
	a.tapped = false


func _place5(d: Dictionary) -> void:
	var va := fighters[0]
	var vb := fighters[1]
	vb.position = Vector3.ZERO
	vb.rotation = Vector3.ZERO
	var lay: StringName = d.lay
	if GrapplePoses.LAYOUT.has(lay):
		var l: Vector3 = GrapplePoses.LAYOUT[lay]
		va.position = Vector3(l.y, 0.0, l.x)
		va.rotation = Vector3(0.0, l.z, 0.0)
	else:
		va.position = Vector3(0.0, 0.0, float(d.sep))
		va.rotation = Vector3(0.0, PI, 0.0)
	# Broadcast camera: perpendicular to the line between the two roots (as CameraController),
	# same elevation (~26 deg), closer. `--close`: 3/4 view from the other side.
	var mid := (va.position + vb.position) * 0.5
	var line := va.position - vb.position
	line.y = 0.0
	if line.length() < 0.2:
		line = Vector3(0, 0, 1)
	var n := Vector3(line.z, 0.0, -line.x).normalized()
	if n.x < 0.0:
		n = -n
	if _close:
		var q := (n + line.normalized() * 0.8).normalized()
		camera.look_at_from_position(mid + q * 2.6 + Vector3(0, 1.5, 0), mid + Vector3(0, 0.45, 0))
	else:
		var standing: bool = not GrapplePoses.is_ground(lay) and lay != &"takedown" and lay != &"guard"
		var ly := 0.95 if standing else 0.45
		camera.look_at_from_position(mid + n * (3.8 if standing else 3.3) + Vector3(0, ly + 1.3, 0), mid + Vector3(0, ly, 0))


func _pose5(n: StringName) -> void:
	var d := _scenario(String(n))
	_place5(d)
	var aa := anims[0]
	var ab := anims[1]
	for i in 2:
		_reset_anim(anims[i])
		fighters[i].animator.idle_enabled = false
		for k in 30:
			fighters[i].update_visual(1.0 / 60.0, 0.0, 0.0, anims[i])
	if d.down_b:
		ab.fall_kind = &"back"
		ab.fall_side = 0.0
		ab.down_state = &"down"
		ab.down_time = 1.0
		for k in 10:
			fighters[1].update_visual(1.0 / 60.0, 0.0, 0.0, ab)
		if d.st != &"":
			ab.down_state = &""
	var dt := 1.0 / 60.0
	var t := 0.0
	while t < float(d.T) - 1e-6:
		var step := minf(dt, float(d.T) - t)
		t += step
		for i in 2:
			var a := anims[i]
			a.grapple = d.st
			a.grapple_role = d.ra if i == 0 else d.rb
			a.grapple_prev = d.prev
			a.grapple_prev_role = (&"top" if i == 0 else &"bottom") if d.prev == &"takedown" or d.prev == &"guard" else &""
			a.grapple_time = t
			var act: StringName = d.aa if i == 0 else d.ba
			var t0: float = d.a0 if i == 0 else d.b0
			var al: float = d.al if i == 0 else d.bl
			if act != &"" and t >= t0 and t <= t0 + al:
				a.grapple_action = act
				a.grapple_action_time = t - t0
				a.grapple_action_len = al
			else:
				a.grapple_action = &""
			a.choke = float(d.choke) * clampf((t - 0.6) / 0.5, 0.0, 1.0)
			a.tapped = bool(d.tapped) and i == 1 and t > 1.0
			a.ko = bool(d.ko_b) and i == 1 and t > 0.5
			a.block = float(d.block_b) if i == 1 else 0.0
			if i == 1 and bool(d.hit_b) and t > 0.78:
				a.hit_zone = &"head"
				a.hit_strength = 1.0
				a.hit_side = -0.3
				a.hit_age = t - 0.78
			a.grapple_landing = StringName(d.get("land", &"")) if d.st == &"takedown" else &""
		# Partner fields as Fighter._fill_opponent fills them (after both fighters' own).
		for i in 2:
			var a := anims[i]
			var o := anims[1 - i]
			a.opp_valid = true
			a.opp_height = fighters[1 - i].height_scale
			a.opp_pos = fighters[i].transform.affine_inverse() * fighters[1 - i].position
			a.opp_yaw = wrapf(fighters[1 - i].rotation.y - fighters[i].rotation.y, -PI, PI)
			a.opp_grapple_action = o.grapple_action
			a.opp_grapple_action_time = o.grapple_action_time
			a.opp_grapple_action_len = o.grapple_action_len
			a.opp_grapple_action_ok = o.grapple_action_ok
		for i in 2:
			fighters[i].update_visual(step, 0.0, 0.0, anims[i])
