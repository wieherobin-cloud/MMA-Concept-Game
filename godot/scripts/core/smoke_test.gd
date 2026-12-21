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


func _check(label: String, ok: bool, detail := "") -> void:
	_count += 1
	if not ok:
		_failed += 1
	print("%s  %s  %s" % ["PASS" if ok else "FAIL", label, detail])


func _run() -> void:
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
	_check("head kick lands at 1.2 m", blue.health.head < 90.0, "head %.1f" % blue.health.head)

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

	print("%d/%d smoke checks passed" % [_count - _failed, _count])
	get_tree().quit(1 if _failed > 0 else 0)
