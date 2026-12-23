extends SceneTree
## Before / after screenshots of the body collision pass (BodyCollision) on the worst cases:
## clinch, rear-naked choke, mount, guard, the block (guard pose) and hooks. Each case is posed
## twice from the same animation state, correction off and on, and filmed from two angles.
##   Godot_v4.8-stable_win64.exe --path godot --script res://tools/body/clip_shots.gd
## Output: build/qa/clip_<case>_<view>_<before|after>.png and the measured penetrations in
## build/qa/clip_report.txt.

const GL := preload("res://tests/test_anim_grapple_look.gd")
const OUT := "res://build/qa"
const DT := 1.0 / 60.0
const CASES: Array[String] = ["clinch", "back_choke", "mount", "guard", "side_control", "block", "rear_hook",
		"lead_hook", "uppercut"]

var _va: FighterVisual
var _vb: FighterVisual
var _cam: Camera3D
var _bc := BodyCollision.new()
var _case := 0
var _phase := 0
var _wait := 0
var _lines := PackedStringArray()


func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	root.size = Vector2i(1280, 720)
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.16, 0.17, 0.19)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.55, 0.55, 0.6)
	e.ambient_light_energy = 0.7
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.environment = e
	root.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(-0.9, 0.6, 0.0)
	sun.light_energy = 1.4
	sun.shadow_enabled = true
	root.add_child(sun)
	var floor_mi := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(8, 8)
	floor_mi.mesh = pm
	var fm := StandardMaterial3D.new()
	fm.albedo_color = Color(0.75, 0.75, 0.72)
	floor_mi.material_override = fm
	root.add_child(floor_mi)
	_cam = Camera3D.new()
	_cam.fov = 40.0
	root.add_child(_cam)
	_cam.current = true
	var gl := GL.new()
	_va = gl._make(&"wrestler")
	_vb = gl._make(&"bjj")
	_bc.measure_after = true


## Poses the current case (both fighters) from scratch: correction off, then `fix` decides.
func _pose(name: String, fix: bool) -> void:
	var anims: Array[CombatAnimState] = [CombatAnimState.new(), CombatAnimState.new()]
	var vs: Array[FighterVisual] = [_va, _vb]
	_bc = BodyCollision.new()
	_bc.enabled = fix
	_vb.position = Vector3.ZERO
	_vb.rotation = Vector3.ZERO
	var d: Dictionary = {}
	for s: Dictionary in GL.scenarios():
		if s.n == name:
			d = s
	if not d.is_empty():
		var st: StringName = d.get("st", &"")
		var l: Vector3 = GrapplePoses.LAYOUT[st]
		_va.position = Vector3(l.y, 0.0, l.x)
		_va.rotation = Vector3(0.0, l.z, 0.0)
		var T := float(d.get("T", 1.0))
		var t := 0.0
		while t < T - 1e-6:
			t += DT
			for i in 2:
				var a := anims[i]
				a.grapple = st
				a.grapple_role = d.get("ra", &"") if i == 0 else d.get("rb", &"")
				a.grapple_prev = d.get("prev", &"")
				a.grapple_prev_role = (&"top" if i == 0 else &"bottom") if a.grapple_prev == &"takedown" else &""
				a.grapple_time = t
				var act: StringName = d.get("aa", &"") if i == 0 else d.get("ba", &"")
				var t0: float = float(d.get("a0", 0.0)) if i == 0 else float(d.get("b0", 0.0))
				var al: float = float(d.get("al", 0.5)) if i == 0 else float(d.get("bl", 0.5))
				if act != &"" and t >= t0 and t <= t0 + al:
					a.grapple_action = act
					a.grapple_action_time = t - t0
					a.grapple_action_len = al
				else:
					a.grapple_action = &""
				a.choke = float(d.get("choke", 0.0)) * clampf((t - 0.6) / 0.5, 0.0, 1.0)
				vs[i].update_visual(DT, 0.0, 0.0, a)
			_bc.resolve(_va, _vb, DT)
		return
	# Standing: A strikes / B blocks, 1.05 m apart, facing each other.
	_va.position = Vector3(0.0, 0.0, 1.05)
	_va.rotation = Vector3(0.0, PI, 0.0)
	for i in 2:
		var a := anims[i]
		a.set(&"opp_valid", true)
		a.set(&"opp_pos", Vector3(0.0, 0.0, 1.05))
		a.set(&"opp_yaw", PI)
		a.set(&"opp_height", 1.0)
	for k in 40:
		for i in 2:
			vs[i].update_visual(DT, 0.0, 0.0, anims[i])
		_bc.resolve(_va, _vb, DT)
	if name == "block":
		anims[1].block = 1.0
		anims[0].block = 1.0
		for k in 30:
			for i in 2:
				vs[i].update_visual(DT, 0.0, 0.0, anims[i])
			_bc.resolve(_va, _vb, DT)
		return
	var id := StringName(name)
	var def: Dictionary = StrikeData.STRIKES[id]
	var a0 := anims[0]
	a0.strike = id
	a0.level = &"head"
	a0.strike_time_scale = 1.0
	var t := 0.0
	var t_end := float(def.startup) + 0.02
	while t < t_end - 1e-6:
		t += DT
		a0.strike_time = t
		for i in 2:
			vs[i].update_visual(DT, 0.0, 0.0, anims[i])
		_bc.resolve(_va, _vb, DT)


func _place_camera(view: int) -> void:
	var a := _va.global_position
	var b := _vb.global_position
	var mid := (a + b) * 0.5
	var line := b - a
	line.y = 0.0
	if line.length() < 0.05:
		line = Vector3(1, 0, 0)
	line = line.normalized()
	var side := Vector3(-line.z, 0.0, line.x)
	if view == 1:
		side = -side
	var ground := _va.animator.root_xf != Transform3D.IDENTITY or _vb.animator.root_xf != Transform3D.IDENTITY
	var look := mid + Vector3(0, 0.45 if ground else 1.25, 0)
	var pos := mid + side * (2.1 if ground else 2.4) + line * 0.5 + Vector3(0, 1.4 if ground else 1.45, 0)
	_cam.look_at_from_position(pos, look)


func _process(_delta: float) -> bool:
	if _case >= CASES.size():
		var f := FileAccess.open(OUT.path_join("clip_report.txt"), FileAccess.WRITE)
		f.store_string("\n".join(_lines) + "\n")
		f.close()
		print("\n".join(_lines))
		return true
	var name := CASES[_case]
	# phase: 0 pose before, 1..2 wait, 3 shot; 4 pose after ...
	var fix := _phase >= 8
	var view := (_phase / 4) % 2
	var step := _phase % 4
	if step == 0:
		_pose(name, fix)
		_place_camera(view)
		if view == 0:
			var ip := _bc.worst_inter_pair
			var sp := _bc.worst_self_pair
			_lines.append("%-13s %-6s self A %.1f cm (%s)  B %.1f cm (%s)  inter %.1f cm (%s)" % [name,
				"after" if fix else "before", _bc.worst_self[0] * 100.0, BodyCollision.pair_name(sp[0], sp[1]),
				_bc.worst_self[1] * 100.0, BodyCollision.pair_name(sp[2], sp[3]), _bc.worst_inter * 100.0,
				BodyCollision.pair_name(ip[0], ip[1])])
	elif step == 3:
		var img := root.get_texture().get_image()
		img.save_png(ProjectSettings.globalize_path(OUT.path_join("clip_%s_v%d_%s.png" % [name, view, "after" if fix else "before"])))
	_phase += 1
	if _phase >= 16:
		_phase = 0
		_case += 1
	return false
