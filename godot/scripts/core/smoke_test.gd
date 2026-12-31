class_name SmokeTest
extends Node
## End-to-end test of the whole game, driven by synthetic key events:
## `Godot_..._console.exe --headless --path godot -- --smoke`. Exit code 0 = all passed.

var _game: Game
var _failed := 0
var _count := 0


func _init(game: Game) -> void:
	_game = game


func _ready() -> void:
	_run()


func _key(code: Key, down: bool) -> void:
	var e := InputEventKey.new()
	e.physical_keycode = code
	e.keycode = code
	e.pressed = down
	Input.parse_input_event(e)


func _steps(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


func _tap(code: Key) -> void:
	_key(code, true)
	await _steps(3)
	_key(code, false)


func _place(dist: float, blocking := false) -> void:
	_game.reset_fight()
	_game.auto_block = blocking
	_game.red.movement.reset(-dist / 2.0, 0.0, PI / 2.0)
	_game.blue.movement.reset(dist / 2.0, 0.0, -PI / 2.0)
	await _steps(15)


## In a window (not --headless): save a screenshot to godot/build/screens/.
func _shot(file_name: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	var dir := ProjectSettings.globalize_path("res://build/screens")
	DirAccess.make_dir_recursive_absolute(dir)
	get_viewport().get_texture().get_image().save_png(dir.path_join(file_name))


func _check(label: String, ok: bool, detail := "") -> void:
	_count += 1
	if not ok:
		_failed += 1
	print("%s  %s  %s" % ["PASS" if ok else "FAIL", label, detail])


func _run() -> void:
	# Phase 1-3 checks drive the opponent by hand (numpad); the AI is checked at the end.
	_game.p2_manual = true
	await _steps(30)
	var red := _game.red
	var blue := _game.blue

	await _place(3.0)
	_key(KEY_D, true)
	await _steps(30)
	_check("D walks red towards blue", red.movement.x > -1.2, "x %.2f" % red.movement.x)
	await _steps(120)
	_key(KEY_D, false)
	var gap := Vector2(red.movement.x - blue.movement.x, red.movement.z - blue.movement.z).length()
	_check("fighters never overlap", gap >= 0.67, "gap %.2f" % gap)

	await _place(0.9)
	await _tap(KEY_J)
	await _steps(40)
	_check("jab hits the head", blue.health.head < 99.0, "head %.1f" % blue.health.head)
	_check("strike costs stamina", red.stamina < 100.0, "stamina %.1f" % red.stamina)
	await _steps(120)
	_check("stamina regenerates", red.stamina > 99.0, "stamina %.1f" % red.stamina)

	await _place(2.4)
	await _tap(KEY_J)
	await _steps(40)
	_check("jab misses out of range", blue.health.head == 100.0)

	await _place(0.9)
	var hits: int = _game.combat_stats.hits
	await _tap(KEY_J)
	await _steps(9)
	await _tap(KEY_K)
	await _steps(60)
	_check("jab-cross combo lands twice", _game.combat_stats.hits - hits == 2, "hits %d" % (_game.combat_stats.hits - hits))

	await _place(0.9)
	_key(KEY_Q, true)
	await _tap(KEY_K)
	await _steps(45)
	_key(KEY_Q, false)
	_check("Q + cross goes to the body", blue.health.body < 99.0 and blue.health.head == 100.0, "body %.1f" % blue.health.body)

	await _place(0.9, true)
	await _tap(KEY_K)
	await _steps(45)
	_check("block leaves only chip damage", blue.health.head < 100.0 and blue.health.head > 97.0, "head %.1f" % blue.health.head)

	await _place(1.0, true)
	await _tap(KEY_N)
	await _steps(60)
	_check("leg kick goes through the guard", minf(blue.health.leg_l, blue.health.leg_r) < 99.0)

	await _place(1.2)
	await _tap(KEY_L)
	await _steps(70)
	_check("head kick lands at 1.2 m", blue.health.head < 95.0, "head %.1f" % blue.health.head)

	await _place(0.9)
	await _tap(KEY_KP_2)
	await _steps(45)
	_check("opponent strikes with the numpad", red.health.head < 99.0, "red head %.1f" % red.health.head)

	await _place(0.9)
	_key(KEY_SPACE, true)
	await _steps(12)
	_check("Space raises the guard", red.block_weight() > 0.9)
	_key(KEY_SPACE, false)

	await _tap(KEY_J)
	await _tap(KEY_R)
	await _steps(3)
	_check("R resets the fight", blue.health.head == 100.0 and absf(red.movement.x + 1.5) < 0.05)

	# Phase 3: knockdown, getting up, KO, result, rematch.
	await _place(0.9)
	blue.combat.daze = 60.0
	await _tap(KEY_K)
	await _steps(40)
	await _steps(12)
	await _shot("game_knockdown.png")
	await _steps(38)
	_check("hurt fighter is knocked down", blue.combat.down_state != &"", "state %s" % blue.combat.down_state)
	var head := blue.health.head
	await _tap(KEY_KP_2)
	await _steps(30)
	_check("no punches from the mat", blue.health.head == head and red.health.head == 100.0 and red.combat.fu_stance == &"")
	await _tap(KEY_J)
	await _steps(40)
	_check("a strike key follows up on the mat", blue.health.head < head and red.health.head == 100.0 and red.combat.fu_seq > 0)
	var waited := 0
	while blue.combat.down_state != &"" and waited < 400:
		await _steps(10)
		waited += 10
	_check("fighter gets back up", blue.combat.down_state == &"" and blue.combat.knockdowns == 1, "after %d steps" % waited)
	_check("unsteady but not rocked after getting up", not blue.combat.rocked and blue.combat.rocked_anim > 0.0)

	await _place(0.9)
	blue.health.head = 1.0
	await _tap(KEY_K)
	await _steps(40)
	_check("KO ends the fight", _game.combat.fight_over and _game.combat.winner == 0 and blue.combat.ko)
	await _shot("game_ko_impact.png")
	_check("KO slow motion", Engine.time_scale < 1.0, "time scale %.2f" % Engine.time_scale)
	await get_tree().create_timer(FightBanner.RESULT_FADE + Game.RESULT_DELAY + 0.3, true, false, true).timeout
	_check("result panel shows", _game.banner.is_result_visible())
	await get_tree().create_timer(1.5, true, false, true).timeout
	await _shot("game_ko_result.png")
	await _tap(KEY_J)
	await _steps(20)
	_check("no strikes after the fight", red.combat.strike == &"")
	await _tap(KEY_R)
	await _steps(3)
	_check("R starts a rematch", not _game.combat.fight_over and not _game.banner.is_result_visible() and Engine.time_scale == 1.0 and blue.combat.down_state == &"")

	# Phase 4: the AI opponent.
	_game.p2_manual = false
	_game.hud.fighter_selected.emit(&"blue", &"bjj")
	_game.hud.ai_level_selected.emit(AIStyles.Level.HARD)
	await _steps(3)
	_check("opponent and difficulty can be picked", _game.blue.def.id == &"bjj" and _game.ai_blue.archetype == &"bjj" and _game.ai_blue.level == AIStyles.Level.HARD)
	await _place(2.5)
	var hits0: int = _game.combat_stats.hits
	await _steps(600)
	_check("AI opponent attacks", _game.red.health.head < 100.0 or _game.red.health.body < 100.0 or minf(_game.red.health.leg_l, _game.red.health.leg_r) < 100.0, "hits %d" % (_game.combat_stats.hits - hits0))
	await _tap(KEY_F2)
	await _steps(3)
	_check("F2 starts AI vs AI", _game.ai_red != null)
	hits0 = _game.combat_stats.hits
	# Hard picks its shots: about 5.5 hits in 25 s, so more than half of all fights have fewer than 6
	# by then. Up to 60 s.
	for i in 24:
		await _steps(150)
		if _game.combat_stats.hits - hits0 >= 6:
			break
	await _shot("game_ai_duel.png")
	_check("both AIs fight", _game.combat_stats.hits - hits0 >= 6, "hits %d" % (_game.combat_stats.hits - hits0))
	await _tap(KEY_F2)
	await _steps(3)
	_check("F2 again gives control back", _game.ai_red == null)

	# Phase 5: grappling, driven by the E / F / G keys (blue held still by hand).
	_game.p2_manual = true
	var g := _game.combat.grapple
	await _place(1.0)
	g.force_roll = 0.0  # every roll succeeds
	await _tap(KEY_F)
	await _steps(30)
	_check("F shoots a takedown", g.state == &"takedown" and g.top == 0, "state %s" % g.state)
	await _steps(60)
	_check("takedown lands in a ground position", g.on_ground() and g.state != &"takedown", "state %s" % g.state)
	await _shot("game_takedown.png")
	for i in 6:
		if g.state == &"back":
			break
		await _tap(KEY_G)
		await _steps(60)
	_check("G advances up to back control", g.state == &"back", "state %s" % g.state)
	_check("HUD shows the position", _game.hud.grapple_label(g.state, &"red") != "")
	await _tap(KEY_G)
	await _steps(60)
	_check("G on the back locks the choke", g.choke_active, "choke %.2f" % g.choke)
	await _steps(40)
	await _shot("game_choke.png")
	for i in 900:
		if _game.combat.fight_over:
			break
		await _steps(1)
	_check("the choke ends the fight by submission", _game.combat.fight_over and _game.combat.method == &"submission" and _game.combat.winner == 0)
	await _steps(150)
	_check("SUBMISSION result shown", _game.banner.is_result_visible())
	await _shot("game_submission_result.png")
	g.force_roll = -1.0
	await _tap(KEY_R)
	await _steps(3)
	_check("rematch clears the grapple", g.state == &"" and not _game.combat.fight_over)
	await _place(0.9)
	g.force_roll = 0.0
	await _tap(KEY_E)
	await _steps(30)
	_check("E ties up in the clinch", g.state == &"clinch", "state %s" % g.state)
	await _shot("game_clinch.png")
	await _steps(70)  # break cooldown
	await _tap(KEY_E)
	await _steps(40)
	_check("E again breaks the clinch", g.state == &"", "state %s" % g.state)
	# Held against the fence, straight away from the camera: it swings round, the push stays.
	for key: Key in [KEY_D, KEY_W]:
		await _place(0.9)
		g.force_roll = 0.0
		await _tap(KEY_E)
		await _steps(30)
		_key(key, true)
		await _steps(420)
		_check("holding %s presses him against the fence" % OS.get_keycode_string(key), g.cage == 1, "cage %d, state %s" % [g.cage, g.state])
		await _shot("game_cage_%s.png" % OS.get_keycode_string(key))
		_key(key, false)
	g.force_roll = -1.0

	print("%d/%d smoke checks passed" % [_count - _failed, _count])
	get_tree().quit(1 if _failed > 0 else 0)
