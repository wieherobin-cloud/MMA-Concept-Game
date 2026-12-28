extends Node
## Visual QA of a whole AI-vs-AI fight (not part of the game): runs scenes/main.tscn in demo
## mode (both fighters AI, Normal) and saves, to godot/build/qa/fight[_<tag>]/:
##   - broadcast shots (the game camera) every BROADCAST_EVERY s (b_<s>.png);
##   - event bursts: on every clean hit, knockdown, takedown and clinch entry, BURST_LEN s at
##     BURST_FPS (game time) from the broadcast camera and a close-up camera (a SubViewport
##     sharing the world, side-on at fighter height), tiled into one sheet per event:
##     e_<n>_<kind>.png (top half broadcast, bottom half close-up, row-major, frame order);
##   - after the fight ends (bell / stoppage): a POST_LEN s sheet at POST_FPS (celebration);
##   - events.txt: every event with the game time and the sim state of both fighters.
##   Godot.exe --path godot res://tools/qa/qa_fight.tscn -- --demo [--qa-len=90]
##       [--qa-red=striker --qa-blue=wrestler] [--qa-seed=N] [--qa-tag=sw]
## Times are game time (the KO slow motion stretches them in real time); a burst that cannot
## keep up with the frame rate records the game time it actually got per tile.

const BROADCAST_EVERY := 3.0
const BURST_LEN := 0.6
const BURST_FPS := 30.0
const BURST_MAX := 1.5
const POST_LEN := 6.0
const POST_FPS := 3.0
const COLS := 6
const TW := 320
const TH := 180

var game: Game
var _vp: SubViewport
var _cam: Camera3D
var _out := "res://build/qa/fight"
var _log: PackedStringArray = []
var _len := 60.0
var _gt := 0.0  # game time (scaled process delta)
# Burst state.
var _b_kind := ""
var _b_n := 0
var _b_t0 := 0.0
var _b_len := 0.0
var _b_fps := 0.0
var _b_next := 0.0
var _b_imgs: Array[Image] = []
var _b_cimgs: Array[Image] = []
var _b_focus: Fighter
# Event detection.
var _prev_age := [INF, INF]
var _prev_down := [&"", &""]
var _prev_g: StringName = &""
var _prev_over := false
var _next_b := 0.0
var _counts := {}
var _post_log := 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var red := &""
	var blue := &""
	var seed := -1
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--qa-len="):
			_len = float(a.substr(9))
		elif a.begins_with("--qa-red="):
			red = StringName(a.substr(9))
		elif a.begins_with("--qa-blue="):
			blue = StringName(a.substr(10))
		elif a.begins_with("--qa-seed="):
			seed = int(a.substr(10))
		elif a.begins_with("--qa-tag="):
			_out = "res://build/qa/fight_" + a.substr(9)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_out))
	var w := get_window()
	w.mode = Window.MODE_WINDOWED
	w.size = Vector2i(1280, 720)
	game = (load("res://scenes/main.tscn") as PackedScene).instantiate() as Game
	add_child(game)
	if seed >= 0:
		game._fight_seed = seed - 1  # reset_fight() steps it to `seed`
	if red != &"" and blue != &"":
		game.set_fighters(red, blue)
	elif seed >= 0:
		game.reset_fight()
	_vp = SubViewport.new()
	_vp.size = Vector2i(TW * 2, TH * 2)
	_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(_vp)
	_cam = Camera3D.new()
	_cam.fov = 40.0
	_vp.add_child(_cam)
	_cam.current = true
	_log.append("fight %s vs %s, %.0f s game time" % [game.red_id, game.blue_id, _len])


func _process(delta: float) -> void:
	if game == null or game.red == null:
		return
	_gt += delta
	if _gt >= _len and _b_kind == "":
		_finish()
		return
	_detect()
	if _post_log > 0 and fmod(_gt, 1.0) < get_process_delta_time():
		_post_log -= 1
		_log.append("%7.2f after            | red %s | blue %s" % [_gt, _desc(game.red), _desc(game.blue)])
	if _b_kind != "":
		_burst_frame()
	elif _gt >= _next_b:
		_next_b = _gt + BROADCAST_EVERY
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(
				ProjectSettings.globalize_path(_out.path_join("b_%03d.png" % int(_gt))))


func _detect() -> void:
	var fs: Array[Fighter] = [game.red, game.blue]
	var g := game.combat.grapple.state
	for i in 2:
		var c := fs[i].combat
		var age := c.last_hit_age
		if c.last_hit_zone != &"" and age + 1e-4 < _prev_age[i] and not c.last_hit_blocked:
			_event("hit_%s_%s%s" % [c.last_hit_zone, c.last_hit_strike if c.last_hit_strike != &"" else &"g",
					"_ctr" if c.last_hit_counter else ""], fs[i])
		_prev_age[i] = age if c.last_hit_zone != &"" else INF
		if c.down_state == &"falling" and _prev_down[i] != &"falling":
			_event("down_%s%s" % [c.fall_kind, "_ko" if c.ko else ""], fs[i])
		_prev_down[i] = c.down_state
	if g != _prev_g and (g == &"takedown" or g == &"clinch"):
		_event(String(g), null)
	_prev_g = g
	var over := game.combat.fight_over
	if over and not _prev_over:
		_start(&"post", null, POST_LEN, POST_FPS, true)
		_log.append("%7.2f end              | red %s | blue %s" % [_gt, _desc(game.red), _desc(game.blue)])
		_post_log = 4
	_prev_over = over


func _event(kind: String, focus: Fighter) -> void:
	_log.append("%7.2f %-28s | red %s | blue %s | grapple %s" % [_gt, kind, _desc(game.red),
			_desc(game.blue), game.combat.grapple.state])
	_start(kind, focus, BURST_LEN, BURST_FPS, false)


func _start(kind: String, focus: Fighter, len: float, fps: float, force: bool) -> void:
	if _b_kind != "" and not force:
		# Merge into the running burst (combos): extended to cover this event too.
		var want := _gt - _b_t0 + len
		if want <= BURST_MAX:
			_b_len = maxf(_b_len, want)
			_b_kind += "+" + kind.get_slice("_", 1)
		else:
			_log.append("        (burst %s at its max: no sheet)" % _b_kind)
		return
	if _b_kind != "":
		_save_sheet()
	_b_kind = kind
	_b_t0 = _gt
	_b_len = len
	_b_fps = fps
	_b_next = _gt
	_b_focus = focus
	_b_imgs.clear()
	_b_cimgs.clear()


func _burst_frame() -> void:
	if _gt < _b_next:
		return
	_b_next += 1.0 / _b_fps
	if _b_next < _gt:
		_b_next = _gt  # behind the frame rate: take what we get
	_aim()
	await RenderingServer.frame_post_draw
	if _b_kind == "":
		return
	var a := _broadcast_crop()
	var b := _vp.get_texture().get_image()
	b.resize(TW, TH, Image.INTERPOLATE_BILINEAR)
	_b_imgs.append(a)
	_b_cimgs.append(b)
	if _b_imgs.size() >= int(round(_b_len * _b_fps)):
		_save_sheet()


func _save_sheet() -> void:
	var n := _b_imgs.size()
	if n == 0:
		_b_kind = ""
		return
	var rows := ceili(n / float(COLS))
	var sheet := Image.create(COLS * TW, rows * 2 * TH + 4, false, Image.FORMAT_RGB8)
	sheet.fill(Color(0.1, 0.1, 0.1))
	for i in n:
		var x := (i % COLS) * TW
		var y := (i / COLS) * TH
		var a := _b_imgs[i]
		a.convert(Image.FORMAT_RGB8)
		sheet.blit_rect(a, Rect2i(0, 0, TW, TH), Vector2i(x, y))
		var b := _b_cimgs[i]
		b.convert(Image.FORMAT_RGB8)
		sheet.blit_rect(b, Rect2i(0, 0, TW, TH), Vector2i(x, rows * TH + 4 + y))
	var k := int(_counts.get(_b_kind, 0)) + 1
	_counts[_b_kind] = k
	var file := "e_%03d_%s.png" % [_b_n, _b_kind]
	sheet.save_png(ProjectSettings.globalize_path(_out.path_join(file)))
	_log.append("        -> %s (%d tiles over %.2f s)" % [file, n, _gt - _b_t0])
	_b_n += 1
	_b_kind = ""


## Broadcast frame cropped 2x around the fighters (what a viewer sees on a TV, enlarged).
func _broadcast_crop() -> Image:
	var img := get_viewport().get_texture().get_image()
	var sz := img.get_size()
	var cam := get_viewport().get_camera_3d()
	var mid := (game.red.global_position + game.blue.global_position) * 0.5 + Vector3(0, 0.9, 0)
	var c := Vector2(sz) * 0.5
	if cam != null and not cam.is_position_behind(mid):
		c = cam.unproject_position(mid) * Vector2(sz) / get_viewport().get_visible_rect().size
	var cw := sz.x / 2
	var ch := sz.y / 2
	var x := clampi(int(c.x) - cw / 2, 0, sz.x - cw)
	var y := clampi(int(c.y) - ch / 2, 0, sz.y - ch)
	var r := img.get_region(Rect2i(x, y, cw, ch))
	r.resize(TW, TH, Image.INTERPOLATE_BILINEAR)
	return r


## Close-up: side-on to the line between the fighters, 2.6 m from their midpoint (towards the
## arena centre); nearer and lower on the ground.
func _aim() -> void:
	var a := game.red.global_position
	var b := game.blue.global_position
	var mid := (a + b) * 0.5
	var ab := b - a
	ab.y = 0.0
	if ab.length() < 0.05:
		ab = Vector3(1, 0, 0)
	var side := Vector3.UP.cross(ab.normalized())
	if (mid + side).length() > (mid - side).length():
		side = -side
	var ground := game.combat.grapple.state != &"" and game.combat.grapple.state != &"clinch"
	for f: Fighter in [game.red, game.blue]:
		if f.combat.down_state != &"":
			ground = true
	var h := 0.9 if ground else 1.35
	var look := 0.45 if ground else 1.05
	_cam.global_position = mid + side * (2.4 if ground else 2.6) + Vector3(0, h, 0)
	_cam.look_at(mid + Vector3(0, look, 0), Vector3.UP)


func _finish() -> void:
	set_process(false)
	_log.append("events: %s" % str(_counts))
	var f := FileAccess.open(_out.path_join("events.txt"), FileAccess.WRITE)
	f.store_string("\n".join(_log) + "\n")
	f.close()
	get_tree().quit()


static func _desc(f: Fighter) -> String:
	var c := f.combat
	var s := ""
	if c.strike != &"":
		s += "strike %s %.2f " % [c.strike, c.elapsed]
	if c.last_hit_zone != &"" and c.last_hit_age < 0.6:
		s += "hit %s%s %.2f age %.2f " % [c.last_hit_zone, "(blk)" if c.last_hit_blocked else "", c.last_hit_strength, c.last_hit_age]
	if c.down_state != &"":
		s += "down %s " % c.down_state
	if c.body_hurt > 0.0:
		s += "bodyhurt "
	if c.stun > 0.0:
		s += "stun "
	if c.rocked:
		s += "rocked "
	if c.ko:
		s += "KO "
	if c.won:
		s += "WON "
	if c.get(&"lost"):
		s += "LOST(t %.1f) " % float(f.visual.animator.get(&"_lost_t"))
	if c.g_state != &"":
		s += "g %s/%s " % [c.g_state, c.g_role]
	return s if s != "" else "-"
