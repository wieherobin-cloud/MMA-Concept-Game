extends Node
## Pictures of the marks of a fight (FightMarks) from whole AI-vs-AI fights in the real game (not
## part of the game). Needs a window or xvfb-run; the fight itself runs undrawn:
##   godot --fixed-fps 60 --path godot res://tools/qa/qa_marks.tscn -- --demo
##       [--pair=striker:wrestler] [--seed=1] [--at=20,60,120] [--size=1280x720] [--quality=1]
##       [--level=1] [--tag=x]
## Writes build/qa/marks_<pair>_<seed>[_<tag>].png: one row per time (seconds of the fight, the last
## one also when it ends early) with the picture of the game and the face and body of both, and
## prints the lasting damage of every region.

const OUT := "res://build/qa"

var game: Game
var _arg := {}
var _cam := Camera3D.new()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=")
		_arg[kv[0]] = kv[1] if kv.size() > 1 else "1"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	var size := String(_arg.get("size", "1280x720")).split("x")
	var w := get_window()
	w.mode = Window.MODE_WINDOWED
	w.size = Vector2i(int(size[0]), int(size[1]))
	game = (load("res://scenes/main.tscn") as PackedScene).instantiate() as Game
	add_child(game)
	add_child(_cam)
	game.camera.use_wall_clock = false
	GameSettings.set_quality(int(_arg.get("quality", "1")), false)
	game.hud.set_debug_ui(false)
	_run()


func _run() -> void:
	var pair := String(_arg.get("pair", "striker:wrestler")).split(":")
	game.set_ai_level(int(_arg.get("level", "1")))
	game._fight_seed = int(_arg.get("seed", "1")) - 1  # reset_fight() steps it to the seed
	game.set_fighters(StringName(pair[0]), StringName(pair[1]))
	var rows: Array[Image] = []
	get_viewport().disable_3d = true
	var step := 0
	for at in String(_arg.get("at", "20,60,120")).split(","):
		var end := int(float(at) * 60.0)
		while step < end and not game.camera.finish_active():
			await get_tree().process_frame
			step += 1
		rows.append(await _picture(step / 60.0))
		if game.camera.finish_active():
			break
	var sheet := Image.create_empty(rows[0].get_width(), rows[0].get_height() * rows.size(), false, Image.FORMAT_RGB8)
	for i in rows.size():
		sheet.blit_rect(rows[i], Rect2i(Vector2i.ZERO, rows[i].get_size()), Vector2i(0, i * rows[i].get_height()))
	var file := "marks_%s_%s%s.png" % ["_".join(pair), _arg.get("seed", "1"), ("_" + String(_arg.tag)) if _arg.has("tag") else ""]
	sheet.save_png(ProjectSettings.globalize_path(OUT.path_join(file)))
	print(file)
	get_tree().quit()


## The game's picture, then red and blue: face (top) and body (bottom).
func _picture(t: float) -> Image:
	for f: Fighter in [game.red, game.blue]:
		var worn := PackedStringArray()
		for r in FightMarks.REGIONS:
			if f.marks.wear[r] > 0.0:
				worn.append("%s %.2f" % [FightMarks.Region.keys()[r], f.marks.wear[r]])
		print("%.0f s  %s  sweat %.2f  %s" % [t, f.corner, f.marks.sweat, ", ".join(worn)])
	game.process_mode = Node.PROCESS_MODE_DISABLED
	get_viewport().disable_3d = false
	var wide := await _shot()
	var h := wide.get_height()
	var tile := h / 2
	var row := Image.create_empty(wide.get_width() + 2 * tile, h, false, Image.FORMAT_RGB8)
	row.blit_rect(wide, Rect2i(Vector2i.ZERO, wide.get_size()), Vector2i.ZERO)
	game.hud.visible = false
	_cam.current = true
	for i in 2:
		var f := game.red if i == 0 else game.blue
		for k in 2:
			_aim(f, k == 0)
			var im := await _shot()
			var cut := im.get_region(Rect2i((im.get_width() - h) / 2, 0, h, h))
			cut.resize(tile, tile, Image.INTERPOLATE_LANCZOS)
			row.blit_rect(cut, Rect2i(0, 0, tile, tile), Vector2i(wide.get_width() + i * tile, k * tile))
	game.camera.current = true
	game.hud.visible = true
	get_viewport().disable_3d = true
	game.process_mode = Node.PROCESS_MODE_INHERIT
	return row


## Face from the front, or the body from the front and the side the camera of the game is on.
func _aim(f: Fighter, face: bool) -> void:
	var sk := f.visual.skeleton
	var x := sk.global_transform * sk.get_bone_global_pose(f.visual.rig.b_head)
	var fwd := (x.basis.orthonormalized() * f.visual.rig.rest_g[f.visual.rig.b_head].basis.inverse()) * Vector3(0.0, 0.0, 1.0)
	var up := x.basis.y.normalized()
	var side := up.cross(fwd)
	if side.dot(game.camera.global_position - x.origin) < 0.0:
		side = -side
	if face:
		var c := x.origin + up * 0.07
		_cam.fov = 26.0
		_cam.global_position = c + (fwd + side * 0.75 + up * 0.1).normalized() * 0.75
		_cam.look_at(c, up if up.y > 0.3 else Vector3.UP)
		return
	var hips := f.visual.global_transform * f.visual.model.transform * Vector3(0.0, 0.95, 0.0)
	var mid := (hips + x.origin) * 0.5
	mid.y = maxf(mid.y, 0.3)
	_cam.fov = 38.0
	_cam.global_position = mid + (game.camera.global_position - mid).normalized() * 2.0
	_cam.look_at(mid)


func _shot() -> Image:
	for i in 3:
		await RenderingServer.frame_post_draw
	var im := get_viewport().get_texture().get_image()
	im.convert(Image.FORMAT_RGB8)
	return im
