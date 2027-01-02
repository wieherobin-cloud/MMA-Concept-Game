extends Node
## Visual QA of rounds, bell, break and decision (not part of the game): runs scenes/main.tscn
## and saves to godot/build/qa/rounds/. What to do is given with --qa=:
##   flow      AI vs AI: start, clock, the way from the bell to the break (sheet), break, pause
##             screen, the cut to the next round (sheet), the second break
##   decision  AI vs AI over all rounds (five with --rounds=5): the last bell (sheet), result strip, results screen
##   draw      the same with two fighters who do nothing
##   finish    a KO in round 2: result strip and results screen
##   menu      fighter select with the rounds
##   bells     the bell in one situation after the other (strike, clinch, takedown, every ground
##             position, choke, knockdown, fence), one sheet each; --only=NAME for one of them
##   walk      the way from the bell to the corner from close by (one sheet for each fighter), the
##             stand in the break, the way back into the guard, the last bell up to the verdict
##             (red wins)
##   Godot --path godot --fixed-fps 60 res://tools/qa/qa_rounds.tscn -- --qa=flow [--qa-seed=N]
##       [--qa-red=striker --qa-blue=wrestler] [--qa-round=20] [--qa-quality=0..3]
## Needs --fixed-fps: only the frames that are saved are drawn (RenderingServer.render_loop_enabled),
## the rest runs as fast as it can. That must go if the game gets GPU particles.

const OUT := "res://build/qa/rounds"
const TILE := Vector2i(640, 360)
const COLS := 4

## Game times the end of a fight by the wall clock.
const TIMES: Array[StringName] = [&"_slowmo_start_us", &"_result_at_us", &"_results_menu_us", &"_demo_rematch_us"]

var game: Game
var _r: FightManager
var _len := 20.0
var _last_us := 0


func _ready() -> void:
	var args := {}
	for a in OS.get_cmdline_user_args():
		args[a.get_slice("=", 0)] = a.get_slice("=", 1)
	var what: String = args.get("--qa", "flow")
	GameSettings.set_quality(int(args.get("--qa-quality", "0")), false)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	get_window().mode = Window.MODE_WINDOWED
	_len = float(args.get("--qa-round", "20"))
	game = (load("res://scenes/main.tscn") as PackedScene).instantiate() as Game
	add_child(game)
	_r = game.rounds
	RenderingServer.render_loop_enabled = false
	game.menu.hide_all()
	game._round_seconds = _len
	game._fight_seed = int(args.get("--qa-seed", "7")) - 1
	game.ai_level = AIStyles.Level.EASY
	game.hud.visible = true
	game.set_demo(true)
	game.set_fighters(StringName(args.get("--qa-red", "striker")), StringName(args.get("--qa-blue", "wrestler")))
	match what:
		"flow":
			await _flow()
		"bells":
			await _bells(args.get("--only", ""))
		"menu":
			await _menu()
		"walk":
			await _walk()
		_:
			await _end(what)
	RenderingServer.render_loop_enabled = true
	get_tree().quit()


# ------------------------------------------------------------------------------ steps

## A frame takes anything from 2 ms (not drawn) to seconds here: those times are moved along so
## that every frame counts as 1/60 s of them.
func _process(_delta: float) -> void:
	var now := Time.get_ticks_usec()
	for t in TIMES:
		if game and int(game.get(t)) >= 0:
			game.set(t, int(game.get(t)) + now - _last_us - 16667)
	_last_us = now


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _until(cond: Callable, limit := 20000) -> void:
	for i in limit:
		if cond.call():
			return
		await get_tree().process_frame
	push_error("qa_rounds: waited in vain")


## One drawn frame.
func _grab() -> Image:
	RenderingServer.render_loop_enabled = true
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	RenderingServer.render_loop_enabled = false
	return img


func _save(img: Image, name: String) -> void:
	img.save_png(ProjectSettings.globalize_path(OUT.path_join(name + ".png")))
	print("QA ", name, "  round ", _r.round_no, " ", _r.phase, " ", FightManager.clock_text(_r.clock()))


func _shot(name: String) -> void:
	get_window().size = Vector2i(1920, 1080)
	for i in 3:  # the first pictures after a while without drawing only settle
		await _grab()
	_save(await _grab(), name)


## `count` pictures, `every` frames apart, tiled into one; `close`: only the part around the fighters.
func _sheet(name: String, count: int, every: int, close := false) -> void:
	get_window().size = TILE * 2 if close else TILE * 3 / 2
	var gap := Vector2i(4, 4)
	var sheet := Image.create(COLS * (TILE.x + 4), ceili(count / float(COLS)) * (TILE.y + 4), false, Image.FORMAT_RGB8)
	for i in count:
		var img := await _grab()
		img.convert(Image.FORMAT_RGB8)
		if close:
			var mid := (game.red.position + game.blue.position) * 0.5 + Vector3(0.0, 0.8, 0.0)
			var at := Vector2i(game.camera.unproject_position(mid) * (img.get_width() / 1920.0)) - TILE / 2
			img = img.get_region(Rect2i(at.clamp(Vector2i.ZERO, img.get_size() - TILE), TILE))
		else:
			img.resize(TILE.x, TILE.y, Image.INTERPOLATE_LANCZOS)
		sheet.blit_rect(img, Rect2i(Vector2i.ZERO, TILE), Vector2i(i % COLS, i / COLS) * (TILE + gap))
		await _frames(every - 1)
	_save(sheet, name)


# ------------------------------------------------------------------------------ a whole fight

func _flow() -> void:
	await _until(func() -> bool: return _r.round_time > 0.3)
	await _shot("01_start")
	await _until(func() -> bool: return _r.round_time > _len - 9.6)
	await _shot("02_last_seconds")
	await _until(func() -> bool: return _r.phase == FightManager.BELL)
	await _sheet("10_bell", 20, 8)
	await _until(func() -> bool: return _r.phase == FightManager.BREAK and _r.break_time > 2.0)
	game.ai_red = null  # as if a player sat there: the way on is shown
	await _frames(2)
	await _shot("11_break")
	game.menu.show_pause()
	game.menu.pause_requested.emit()
	await _frames(40)
	await _shot("12_pause")
	game.menu.hide_all()
	game.menu.resume_requested.emit()
	game.set_demo(true)
	await _until(func() -> bool: return _r.break_time > _r.break_seconds - 0.35)
	await _sheet("13_next_round", 8, 6)
	await _until(func() -> bool: return _r.phase == FightManager.BREAK and _r.break_time > 2.0)
	await _shot("21_break")


# ------------------------------------------------------------------------------ the end

func _end(what: String) -> void:
	if what == "draw":
		game.p2_manual = true  # nobody at the controls
		game.ai_red = null
	var last := _r.rounds if what != "finish" else 2
	while _r.round_no < last:
		await _until(func() -> bool: return _r.can_skip())
		_r.skip()
		await _until(func() -> bool: return _r.live())
	if what == "finish":
		await _until(func() -> bool: return _r.round_time > _len * 0.6 and game.combat.grapple.state == &"")
		game.red.movement.reset(-0.5, 0.0, PI / 2.0)
		game.blue.movement.reset(0.5, 0.0, -PI / 2.0)
		game.blue.health.head = 1.0
		game.set_demo(false)
		game.p2_manual = true
		game.red.commands.strike = &"cross"
	else:
		await _until(func() -> bool: return _r.phase == FightManager.BELL)
		game.ai_red = null  # no rematch
		await _sheet("30_last_bell_" + what, 24, 9, true)
	await _until(func() -> bool: return game.combat.fight_over)
	await _until(func() -> bool: return game.banner.is_result_visible())
	await _frames(60)
	await _shot("31_result_" + what)
	await _until(func() -> bool: return game.menu.current == &"results")
	await _frames(60)
	await _shot("32_screen_" + what)
	print("QA ", game.combat.method, " ", _r.card.verdict_text())


func _menu() -> void:
	game.menu.show_select()
	await _frames(40)
	await _shot("40_select")
	game.menu._focus(game.menu._opt_rounds)
	await _frames(20)
	await _shot("41_select_rounds")
	game.menu._opt_rounds.step(2)
	await _frames(20)
	await _shot("42_select_five")
	game.menu._opt_rounds.step(-2)  # it is saved for the next time


# ------------------------------------------------------------------------------ at ease

var _near: Camera3D


## `count` pictures of one fighter; the camera goes along with him, `from` = where it is.
func _follow(name: String, f: Fighter, count: int, every: int, from: Vector3) -> void:
	get_window().size = Vector2i(480, 640)
	var sheet := Image.create(8 * 324, ceili(count / 8.0) * 424, false, Image.FORMAT_RGB8)
	for i in count:
		_near.current = true
		_near.position = f.position + from + Vector3(0.0, 1.0, 0.0)
		_near.look_at(f.position + Vector3(0.0, 0.9, 0.0))
		var img := await _grab()
		img.convert(Image.FORMAT_RGB8)
		img.resize(320, 420, Image.INTERPOLATE_LANCZOS)
		sheet.blit_rect(img, Rect2i(0, 0, 320, 420), Vector2i((i % 8) * 324, (i / 8) * 424))
		await _frames(every - 1)
	_save(sheet, name)


func _walk() -> void:
	game.p2_manual = true  # nobody at the controls
	game.ai_red = null
	_near = Camera3D.new()
	_near.fov = 42.0
	add_child(_near)
	for f: Fighter in [game.red, game.blue]:
		var id := "red" if f == game.red else "blue"
		game.reset_fight()
		await _frames(30)
		game.red.movement.reset(-0.6, 0.0, PI / 2.0)
		game.blue.movement.reset(0.6, 0.0, -PI / 2.0)
		await _frames(30)
		_r.round_time = _r.round_seconds
		await _follow("50_walk_" + id, f, 32, 5, Vector3(0.0, 0.0, 2.6))
		await _until(func() -> bool: return _r.phase == FightManager.BREAK)
		await _follow("51_break_" + id, f, 8, 20, Vector3(0.0, 0.0, 2.6).rotated(Vector3.UP, f.rotation.y + 0.5))
		_r.round_no = _r.rounds - 1
		_r.break_time = _r.break_seconds - 0.3
		await _until(func() -> bool: return _r.live())
		await _follow("52_guard_" + id, f, 8, 5, Vector3(0.0, 0.0, 2.6))
		game.red.movement.reset(-0.6, 0.0, PI / 2.0)
		game.blue.movement.reset(0.6, 0.0, -PI / 2.0)
		await _frames(30)
		game.red.commands.strike = &"cross"  # red wins on points
		await _frames(60)
		_r.round_time = _r.round_seconds
		await _follow("53_last_bell_" + id, f, 40, 12, Vector3(1.6 if f == game.red else -1.6, 0.0, 2.1))


# ------------------------------------------------------------------------------ the bell

const BELLS: Array[String] = ["strike", "shot", "clinch", "takedown", "guard", "half_guard", "side_control",
	"mount", "back", "choke", "transition", "down", "fence"]


func _bells(only: String) -> void:
	game.p2_manual = true  # nobody at the controls
	game.ai_red = null
	for what in BELLS:
		if only != "" and not what in only.split(","):
			continue
		game.reset_fight()
		var g := game.combat.grapple
		g.force_roll = 0.0
		var red := game.red
		var blue := game.blue
		var x := 3.4 if what == "fence" else 0.0
		red.movement.reset(x - 0.45, 0.0, PI / 2.0)
		blue.movement.reset(x + 0.45, 0.0, -PI / 2.0)
		await _frames(60)
		match what:
			"strike":
				red.commands.strike = &"head_kick"
				blue.commands.strike = &"cross"
				await _frames(9)
			"shot":
				red.movement.reset(-0.7, 0.0, PI / 2.0)
				blue.movement.reset(0.7, 0.0, -PI / 2.0)
				await _frames(20)
				red.commands.grapple = &"takedown"
				await _frames(12)
			"takedown":
				red.commands.grapple = &"takedown"
				await _until(func() -> bool: return g.state == &"takedown", 200)
				await _frames(20)
			"down":
				blue.combat.daze = 48.0
				DamageSystem.on_clean_hit(blue.combat, blue.health, &"head", -1, 12.0, false, 100.0)
				await _frames(50)
			"choke":
				g.debug_enter(&"back", 0, red, blue)
				await _frames(80)
				g.choke_active = true
				g.choke = 0.5
				g._start(0, &"choking", 0.0, 0.0)
				await _frames(40)
			"transition":
				g.debug_enter(&"half_guard", 0, red, blue)
				await _frames(80)
				red.commands.grapple = &"advance"
				await _frames(24)
			"fence":
				pass
			_:
				g.debug_enter(StringName(what), 0, red, blue)
				await _frames(80)
		_r.round_time = _r.round_seconds
		await _sheet("bell_" + what, 20, 9, true)
