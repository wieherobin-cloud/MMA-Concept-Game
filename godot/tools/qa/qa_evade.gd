extends Node
## Visual QA of head movement (not part of the game): in the real game, red throws a strike and
## blue evades it. One row per case, one column per COL_STEP simulation steps, side-on, saved to
## godot/build/qa/evade.png; the hit-stop of a clean hit is measured and printed.
##   Godot.exe --path godot res://tools/qa/qa_evade.tscn -- --nomenu
## With --qa-strikes: the special strikes and a close head kick instead (build/qa/strikes.png).

const TW := 300
const TH := 260
const COLS := 10
const COL_STEP := 5
const CASES := [[&"cross", &"slip_l"], [&"cross", &"slip_r"], [&"lead_hook", &"duck"],
		[&"jab", &"lean"], [&"cross", &""], [&"head_kick", &""]]

## [strike, evade, distance]
const STRIKE_CASES := [[&"superman", &"", 1.9], [&"elbow", &"", 0.8], [&"front_kick", &"", 1.25],
		[&"spin_kick", &"", 1.3], [&"head_kick", &"", 0.75], [&"cross", &"", 1.0]]

var cases: Array = CASES
var out_name := "evade"
var game: Game
var _vp: SubViewport
var _cam: Camera3D


func _ready() -> void:
	get_window().mode = Window.MODE_WINDOWED
	get_window().size = Vector2i(960, 540)
	game = (load("res://scenes/main.tscn") as PackedScene).instantiate() as Game
	add_child(game)
	game.p2_manual = true
	_vp = SubViewport.new()
	_vp.size = Vector2i(TW, TH)
	_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(_vp)
	_cam = Camera3D.new()
	_cam.fov = 38.0
	_vp.add_child(_cam)
	_cam.current = true
	_run()


func _run() -> void:
	if OS.get_cmdline_user_args().has("--qa-strikes"):
		cases = STRIKE_CASES
		out_name = "strikes"
	var sheet := Image.create(TW * COLS, TH * cases.size(), false, Image.FORMAT_RGB8)
	for row in cases.size():
		var strike: StringName = cases[row][0]
		var evade: StringName = cases[row][1]
		var d := 1.25 if evade == &"lean" or strike == &"head_kick" else 0.95
		if (cases[row] as Array).size() > 2:
			d = cases[row][2]
		game.reset_fight()
		game.red.movement.reset(-d / 2.0, 0.0, PI / 2.0)
		game.blue.movement.reset(d / 2.0, 0.0, -PI / 2.0)
		_cam.position = Vector3(0.9, 1.75, 2.6)
		_cam.look_at(Vector3(0.0, 1.2, 0.0))
		for i in 40:
			await get_tree().physics_frame
		game.red.commands.strike = strike
		var frozen := 0
		var hit := false
		for i in COLS * COL_STEP:
			if i == maxi(int(float(StrikeData.STRIKES[strike].startup) * 60.0) - 6, 0):
				game.blue.commands.evade = evade
			await get_tree().physics_frame
			if game._hitstop > 0:
				frozen += 1
			hit = hit or game.blue.health.head < 100.0
			if i % COL_STEP == 0:
				await RenderingServer.frame_post_draw
				var img := _vp.get_texture().get_image()
				img.convert(Image.FORMAT_RGB8)
				sheet.blit_rect(img, Rect2i(0, 0, TW, TH), Vector2i(TW * (i / COL_STEP), TH * row))
		print("%s against %s: hit %s, frozen steps %d, counter window %.2f, zone %s" % [evade, strike, hit, frozen,
				game.blue.combat.counter_window, game.blue.combat.last_hit_zone])
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://build/qa"))
	sheet.save_png(ProjectSettings.globalize_path("res://build/qa/%s.png" % out_name))
	get_tree().quit()
