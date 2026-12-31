extends Node
## Hit-stop check on whole AI-vs-AI fights in the real game (not part of the game): how far the
## fighter who was hit trembles on the screen while both are frozen, and how much of that is only
## towards the camera.
##
## Numbers (no window, a 60 s fight takes a few seconds):
##   godot --headless --fixed-fps 60 --path godot res://tools/qa/qa_hitstop.tscn -- --demo
##       [--pairs=striker:striker,wrestler:bjj] [--seeds=1,2] [--len=60] [--csv=<file>]
##       [--weaken=<step>]  the blue fighter has almost no head health from then on: a knockout
## A fight counts up to its knockout; "finish" is the freeze of that last hit, in slow motion.
##
## Pictures (needs a window or xvfb-run): every drawn frame of one freeze, twice: as the game shows
## it and with the tremble taken out, so the difference of the two is the tremble alone.
##   ... -- --demo --seeds=1 --shot=<n-th freezes of the fight, 1,2> [--size=1920x1080] [--quality=1]
##       [--tag=before]
## writes build/qa/hitstop[_<tag>]_<seed>_<n>_<frame>{,_still}.png

const OUT := "res://build/qa"
const SCREEN_H := 1080.0

## This frame is posed: game, fighters and camera have run (_process with the last priority).
signal posed

var game: Game
var _arg := {}
var _rows: Array[Dictionary] = []
var _csv: FileAccess
var _was_frozen := false
var _now := {}
var _last_hit: CombatEvent


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_priority = 1000  # after the game has drawn the frozen pose and moved the camera
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=")
		_arg[kv[0]] = kv[1] if kv.size() > 1 else "1"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	if _arg.has("shot"):
		var size := String(_arg.get("size", "1920x1080")).split("x")
		var w := get_window()
		w.mode = Window.MODE_WINDOWED
		w.size = Vector2i(int(size[0]), int(size[1]))
	if _arg.has("csv"):
		_csv = FileAccess.open(String(_arg.csv), FileAccess.WRITE)
		_csv.store_line("pair,seed,step,situation,strike,damage,steps,frames,peak_px,travel_px,depth_mm,camera_px,oblique")
	game = (load("res://scenes/main.tscn") as PackedScene).instantiate() as Game
	add_child(game)
	game.camera.use_wall_clock = false
	if _arg.has("quality"):
		GameSettings.set_quality(int(_arg.quality), false)
	game.hud.set_debug_ui(false)
	_run()


func _process(_delta: float) -> void:
	if not game.is_processing():
		return
	for e: CombatEvent in game.combat.events:
		if e.type == &"hit" or e.type == &"blocked":
			_last_hit = e
	posed.emit()


func _run() -> void:
	for pair in String(_arg.get("pairs", "striker:striker")).split(","):
		for s in String(_arg.get("seeds", "1")).split(","):
			await _fight(pair.split(":"), int(s))
	if not _arg.has("shot"):
		_report()
	if _csv:
		_csv.close()
	get_tree().quit()


func _fight(pair: PackedStringArray, fight_seed: int) -> void:
	game._fight_seed = fight_seed - 1  # reset_fight() steps it to the seed
	game.set_fighters(StringName(pair[0]), StringName(pair[1]))
	_was_frozen = false
	_now = {}
	var shots := Array(String(_arg.get("shot", "")).split(",", false)).map(func(t: String) -> int: return int(t))
	var n := 0
	var weaken := int(_arg.get("weaken", "-1"))
	for step in int(float(_arg.get("len", "60")) * 60.0):
		if step == weaken:
			game.blue.health.head = 1.0
		get_viewport().disable_3d = not shots.is_empty() and not _was_frozen
		await posed
		var frozen: bool = game._frozen and is_instance_valid(game._hit_victim)
		if game.camera.finish_active() and not frozen and game._hitstop_next == 0:
			break
		if frozen and not _was_frozen:
			n += 1
			_begin(pair, fight_seed, step)
		if frozen:
			_frame()
			if shots.has(n):
				await _pictures("%d_%d_%d" % [fight_seed, n, _now.frames])
		elif _was_frozen:
			_end()
			if not shots.is_empty() and n >= shots.max():
				return
		_was_frozen = frozen
	if _was_frozen:
		_end()


func _begin(pair: PackedStringArray, fight_seed: int, step: int) -> void:
	var g := game.combat.grapple.state
	var sit := "standing"
	if game.camera.finish_active():
		sit = "finish"
	elif g == &"clinch" or g == &"takedown" or g == &"standup":
		sit = String(g)
	elif g != &"":
		sit = "ground"
	else:
		for f: Fighter in [game.red, game.blue]:
			if f.combat.down_state != &"":
				sit = "down"
	var c := game.camera.global_transform.basis.z
	var line := game.blue.position - game.red.position
	_now = { "pair": ":".join(pair), "seed": fight_seed, "step": step, "situation": sit, "frames": 0,
			"steps": game._hitstop, "peak": 0.0, "travel": 0.0, "depth": 0.0, "cam": 0.0, "last": Vector2.ZERO,
			"cam_last": Vector2.INF, "strike": String(_last_hit.strike) if _last_hit else "", "damage": _last_hit.damage if _last_hit else 0.0,
			"oblique": rad_to_deg(asin(clampf(absf(Vector3(c.x, 0.0, c.z).normalized().dot(line.normalized())), 0.0, 1.0))) }


## Pixels at 1080p of world point p.
func _px(p: Vector3) -> Vector2:
	var cam := game.camera
	var c := cam.global_transform.affine_inverse() * p
	var k := SCREEN_H * 0.5 / tan(deg_to_rad(cam.fov) * 0.5) / maxf(-c.z, 0.05)
	return Vector2(c.x * k, -c.y * k)


func _frame() -> void:
	var v := game._hit_victim
	var r := v.visual.rig
	var head := v.visual.model.transform * r.head_pos
	var still := _px(v.global_transform * head)
	var shown := _px(v.visual.global_transform * head)
	var off := shown - still
	var moved := v.visual.global_transform * head - v.global_transform * head
	_now.frames += 1
	_now.peak = maxf(_now.peak, off.length())
	_now.travel += (off - (_now.last as Vector2)).length()
	_now.last = off
	_now.depth = maxf(_now.depth, absf(moved.dot(game.camera.global_transform.basis.z)) * 1000.0)
	if _now.cam_last != Vector2.INF:
		_now.cam = maxf(_now.cam, (still - (_now.cam_last as Vector2)).length())
	_now.cam_last = still


func _end() -> void:
	_rows.append(_now)
	if _csv:
		_csv.store_line("%s,%d,%d,%s,%s,%.1f,%d,%d,%.2f,%.2f,%.1f,%.2f,%.0f" % [_now.pair, _now.seed, _now.step, _now.situation,
				_now.strike, _now.damage, _now.steps, _now.frames, _now.peak, _now.travel, _now.depth, _now.cam, _now.oblique])


func _pictures(what: String) -> void:
	_run_game(false)
	var tag := "hitstop_%s" % _arg.tag if _arg.has("tag") else "hitstop"
	var path := OUT.path_join("%s_%s" % [tag, what])
	var v := game._hit_victim.visual
	var shown := v.transform
	get_viewport().disable_3d = false
	await _save(path + ".png", 3 if _now.frames == 1 else 1)  # shadows settle
	v.transform = Transform3D.IDENTITY
	await _save(path + "_still.png")
	v.transform = shown
	_run_game(true)


## The game handles the pause itself, so its steps are held here.
func _run_game(on: bool) -> void:
	game.set_physics_process(on)
	game.set_process(on)


func _save(path: String, warm := 1) -> void:
	for k in warm:
		await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(ProjectSettings.globalize_path(path))
	print("saved ", path, "  (%s, step %d, %d steps left, %.1f s)" % [_now.strike, _now.step, game._hitstop, Time.get_ticks_msec() / 1000.0])


func _report() -> void:
	print("situation   freezes  mean frames | tremble at the head, px at 1080p: median  p90  max | towards the camera mm | camera moves px per frame: median")
	for sit: String in ["standing", "clinch", "takedown", "standup", "ground", "down", "finish"]:
		var rows := _rows.filter(func(r: Dictionary) -> bool: return r.situation == sit)
		if rows.is_empty():
			continue
		var col := func(key: String) -> Array:
			var a := rows.map(func(r: Dictionary) -> float: return float(r[key]))
			a.sort()
			return a
		var p: Array = col.call("peak")
		var fr: Array = col.call("frames")
		var d: Array = col.call("depth")
		var c: Array = col.call("cam")
		print("%-9s %9d %12.1f | %42.2f %5.2f %4.2f | %21.1f | %10.2f" % [sit, rows.size(),
				fr.reduce(func(a: float, b: float) -> float: return a + b, 0.0) / rows.size(),
				p[p.size() / 2], p[int(0.9 * (p.size() - 1))], p[-1], d[d.size() / 2], c[c.size() / 2]])
