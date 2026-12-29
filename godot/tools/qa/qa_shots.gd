extends Node
## Visual QA driver (not part of the game). Instantiates scenes/main.tscn and saves
## screenshots plus measured framing facts to godot/build/qa/.
##   Godot.exe --path godot res://tools/qa/qa_shots.tscn -- --nomenu --qa-grapple [--qa-at=x,z]
##   Godot.exe --path godot res://tools/qa/qa_shots.tscn -- --qa-menu
## Measurements per shot (qa_report_<tag>.txt): camera position, octagon radius, fighter bone
## bounding boxes in normalized screen space, share of bones outside the frame and share of
## bones whose line of sight passes through the fence (camera outside the cage, below the top).

const OUT := "res://build/qa"
const FENCE_R := 4.6
const FENCE_TOP := 1.75

var game: Game
var _tag := "c"
var _lines: PackedStringArray = []
var _at := Vector2.ZERO


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	var w := get_window()
	w.mode = Window.MODE_WINDOWED
	w.size = Vector2i(1600, 900)
	game = (load("res://scenes/main.tscn") as PackedScene).instantiate() as Game
	add_child(game)
	var args := OS.get_cmdline_user_args()
	for a in args:
		if a.begins_with("--qa-at="):
			var p := a.substr(8).split(",")
			_at = Vector2(float(p[0]), float(p[1]))
			_tag = "at_%s_%s" % [p[0], p[1]]
	if "--qa-menu" in args:
		_tag = "menu"
		await _menu_run()
	else:
		await _grapple_run()
	var f := FileAccess.open(OUT.path_join("qa_report_%s.txt" % _tag), FileAccess.WRITE)
	f.store_string("\n".join(_lines) + "\n")
	f.close()
	print("\n".join(_lines))
	get_tree().quit()


func _wait(sec: float) -> void:
	await get_tree().create_timer(sec, true, false, true).timeout


func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var file := "%s_%s.png" % [_tag, name]
	get_viewport().get_texture().get_image().save_png(ProjectSettings.globalize_path(OUT.path_join(file)))
	_lines.append("== %s  (grapple=%s top=%s finish=%s t=%.2f)" % [file, game.combat.grapple.state,
		game.combat.grapple.top, game.camera.finish_active(), game.camera.finish_time()])
	_measure()


static func _oct_r(x: float, z: float) -> float:
	var ax := absf(x)
	var az := absf(z)
	return maxf(maxf(ax, az), (ax + az) * 0.70710678)


func _measure() -> void:
	var cam := game.camera
	var cp := cam.global_position
	var vs := get_viewport().get_visible_rect().size
	_lines.append("   cam pos (%.2f, %.2f, %.2f)  oct_r %.2f  fov %.1f  look_dir (%.2f, %.2f, %.2f)" % [
		cp.x, cp.y, cp.z, _oct_r(cp.x, cp.z), cam.fov,
		-cam.global_basis.z.x, -cam.global_basis.z.y, -cam.global_basis.z.z])
	var union := Rect2()
	var first := true
	for f: Fighter in [game.red, game.blue]:
		var sk := f.visual.skeleton
		var mn := Vector2(INF, INF)
		var mx := Vector2(-INF, -INF)
		var out := 0
		var fenced := 0
		var max_r := 0.0
		var n := sk.get_bone_count()
		for i in n:
			var p := sk.global_transform * sk.get_bone_global_pose(i).origin
			max_r = maxf(max_r, _oct_r(p.x, p.z))
			if cam.is_position_behind(p):
				out += 1
				continue
			var s := cam.unproject_position(p) / vs
			mn = mn.min(s)
			mx = mx.max(s)
			if s.x < 0.0 or s.x > 1.0 or s.y < 0.0 or s.y > 1.0:
				out += 1
			if _through_fence(cp, p):
				fenced += 1
		var r := Rect2(mn, mx - mn)
		union = r if first else union.merge(r)
		first = false
		_lines.append("   %s bones: bbox x[%.2f..%.2f] y[%.2f..%.2f]  out_of_frame %d/%d  behind_fence %d/%d  max_bone_oct_r %.2f  root (%.2f, %.2f)" % [
			f.corner, mn.x, mx.x, mn.y, mx.y, out, n, fenced, n, max_r, f.position.x, f.position.z])
	_lines.append("   both: width %.2f height %.2f  centre (%.2f, %.2f)" % [union.size.x, union.size.y,
		union.get_center().x, union.get_center().y])


## Segment camera -> p crosses the octagon fence plane below its top.
func _through_fence(c: Vector3, p: Vector3) -> bool:
	if _oct_r(c.x, c.z) <= FENCE_R:
		return false
	for k in 64:
		var t := float(k) / 63.0
		var q := c.lerp(p, t)
		if _oct_r(q.x, q.z) <= FENCE_R:
			return q.y < FENCE_TOP
	return false


func _place(dist: float) -> void:
	game.reset_fight()
	game.p2_manual = true
	game.red.movement.reset(_at.x - dist / 2.0, _at.y, PI / 2.0)
	game.blue.movement.reset(_at.x + dist / 2.0, _at.y, -PI / 2.0)
	game.camera.reset()
	await _frames(20)


func _grapple_run() -> void:
	await _wait(1.0)
	var g := game.combat.grapple
	# Free standing reference.
	await _place(1.6)
	await _wait(1.5)
	await _shot("00_standing")
	# Clinch.
	await _place(0.9)
	g.force_roll = 0.0
	game.red.commands.grapple = &"clinch"
	await _frames(20)
	await _wait(1.5)
	await _shot("01_clinch")
	# Takedown from free range.
	await _place(1.0)
	g.force_roll = 0.0
	game.red.commands.grapple = &"takedown"
	for i in 120:
		await _frames(1)
		if g.state == &"takedown" and g.state_time > 0.25:
			break
	await _shot("02_takedown")
	for i in 240:
		await _frames(1)
		if g.on_ground() and g.state != &"takedown":
			break
	var seen := {}
	var idx := 3
	for step in 8:
		var st := g.state
		if not seen.has(st) and st in [&"guard", &"half_guard", &"side_control", &"mount", &"back"]:
			seen[st] = true
			await _wait(1.5)
			await _shot("%02d_%s" % [idx, st])
			idx += 1
		if st == &"back":
			break
		game.red.commands.grapple = &"advance"
		for i in 180:
			await _frames(1)
			if g.state != st:
				break
	_lines.append("   states reached: %s" % [seen.keys()])
	if g.state == &"back":
		game.red.commands.grapple = &"advance"
		for i in 120:
			await _frames(1)
			if g.choke_active:
				break
		await _wait(0.8)
		if not game.combat.fight_over:
			await _shot("08_choke")
		for i in 1200:
			if game.camera.finish_active() or game.combat.fight_over:
				break
			await _frames(1)
		await _finish_shots("09_sub_finish")
	# KO finish from standing.
	await _place(0.9)
	game.blue.health.head = 3.0
	game.red.commands.strike = &"cross"
	for i in 120:
		await _frames(1)
		if game.camera.finish_active():
			break
	await _finish_shots("10_ko_finish")
	await _wait(1.5)
	await _shot("11_ko_result_banner")


func _finish_shots(base: String) -> void:
	var t0 := Time.get_ticks_msec()
	for at: float in [0.4, 1.3, 2.3]:
		var left: float = at - (Time.get_ticks_msec() - t0) / 1000.0
		if left > 0.0:
			await _wait(left)
		await _shot("%s_%.1fs" % [base, at])


func _menu_run() -> void:
	var menu := game.menu
	await _wait(4.0)
	await _shot("01_title")
	menu.title_button(&"fight").pressed.emit()
	await _wait(1.5)
	await _shot("02_select")
	menu._fight_button.pressed.emit()
	await _wait(2.0)
	await _shot("03_fight_hud")
	var e := InputEventKey.new()
	e.keycode = KEY_ESCAPE
	e.physical_keycode = KEY_ESCAPE
	e.pressed = true
	Input.parse_input_event(e)
	await _wait(1.5)
	await _shot("04_pause")
	menu.pause_button(&"resume").pressed.emit()
	await _wait(0.5)
	# Force a quick KO to reach the results screen.
	game.p2_manual = true
	game.reset_fight()
	game.red.movement.reset(-0.45, 0.0, PI / 2.0)
	game.blue.movement.reset(0.45, 0.0, -PI / 2.0)
	await _frames(10)
	game.blue.health.head = 3.0
	game.red.commands.strike = &"cross"
	for i in 120:
		await _frames(1)
		if game.combat.fight_over:
			break
	await _wait(3.2)
	await _shot("05_result_banner")
	for i in 200:
		if menu.current == &"results":
			break
		await _wait(0.05)
	await _wait(1.5)
	await _shot("06_results")
	menu.result_button(&"select").pressed.emit()
	await _wait(1.5)
	await _shot("07_select_from_results")
