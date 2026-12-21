class_name Game
extends Node3D
## Composition root: arena, environment, camera, fighters, combat, HUD, fixed-step loop.
## Simulation runs in _physics_process (60 Hz); rendering interpolates in _process.

const START_SEPARATION := 3.0
## Crowd excitement at rest (0..1); hard hits raise it, then it settles back.
const CROWD_IDLE := 0.25
## KO slow motion: time scale, real seconds at that scale, then real seconds to ramp back.
const SLOWMO_SCALE := 0.3
const SLOWMO_HOLD := 1.4
const SLOWMO_RAMP := 0.6
## Real seconds after the KO before the result panel appears.
const RESULT_DELAY := 1.6
## Demo mode (AI vs AI): seconds after the result before the next fight starts.
const DEMO_REMATCH_DELAY := 4.0

const PLAYER_STRIKES := {
	&"strike_jab": &"jab", &"strike_cross": &"cross", &"strike_lead_hook": &"lead_hook",
	&"strike_rear_hook": &"rear_hook", &"strike_uppercut": &"uppercut",
	&"strike_leg_kick": &"leg_kick", &"strike_body_kick": &"body_kick", &"strike_head_kick": &"head_kick",
}
const P2_STRIKES := {
	&"p2_strike_jab": &"jab", &"p2_strike_cross": &"cross", &"p2_strike_lead_hook": &"lead_hook",
	&"p2_strike_rear_hook": &"rear_hook", &"p2_strike_uppercut": &"uppercut",
	&"p2_strike_leg_kick": &"leg_kick", &"p2_strike_body_kick": &"body_kick", &"p2_strike_head_kick": &"head_kick",
}

var arena: Arena
var environment_node: ArenaEnvironment
var camera: CameraController
var hud: Hud
var banner: FightBanner
var perf: PerfOverlay
var red: Fighter
var blue: Fighter
var combat := CombatSystem.new()
var combat_stats := { "hits": 0, "blocked": 0 }
var sim_time := 0.0
var step_count := 0
## Arrows / numpad drive the blue fighter instead of the AI (debug).
var p2_manual := false
## Phase 4: the AI drives the blue fighter (and the red one too in demo mode).
var ai_level: int = AIStyles.Level.NORMAL
var ai_blue := AIController.new(&"wrestler", AIStyles.Level.NORMAL, 1)
var ai_red: AIController = null
var red_id: StringName = &"striker"
var blue_id: StringName = &"wrestler"
var auto_block := false

var _render_time := 0.0
var _crowd_hype := CROWD_IDLE
var _benchmark: Benchmark
var _slowmo_start_us := -1
var _result_at_us := -1
var _finish := ""
var _fight_seed := 0
var _demo_rematch_us := -1


func _ready() -> void:
	InputSetup.register_actions()

	environment_node = ArenaEnvironment.new()
	add_child(environment_node)
	arena = Arena.new()
	add_child(arena)
	camera = CameraController.new()
	add_child(camera)
	camera.current = true

	hud = Hud.new()
	add_child(hud)
	perf = hud.perf_overlay  # owned and toggled (F3 / `) by the Hud
	hud.quality_selected.connect(func(q: int) -> void: GameSettings.set_quality(q))
	hud.auto_block_toggled.connect(func(on: bool) -> void: auto_block = on)
	hud.p2_control_toggled.connect(func(on: bool) -> void:
		p2_manual = on
		ai_blue.reset(_fight_seed * 2))  # forget what it saw before
	hud.reset_requested.connect(reset_fight)
	hud.fighter_selected.connect(func(corner: StringName, id: StringName) -> void:
		if corner == &"red":
			set_fighters(id, blue_id)
		else:
			set_fighters(red_id, id))
	hud.ai_level_selected.connect(set_ai_level)
	hud.set_p2_control(p2_manual)
	banner = FightBanner.new()
	hud.add_child(banner)

	GameSettings.quality_changed.connect(_on_quality_changed)
	_on_quality_changed(GameSettings.quality)

	if "--demo" in OS.get_cmdline_user_args() or "--benchmark" in OS.get_cmdline_user_args():
		set_demo(true)
	set_fighters(&"striker", &"wrestler")

	if "--benchmark" in OS.get_cmdline_user_args():
		_benchmark = Benchmark.new(self)
		add_child(_benchmark)
	elif "--smoke" in OS.get_cmdline_user_args():
		add_child(SmokeTest.new(self))


func set_fighters(p_red_id: StringName, p_blue_id: StringName) -> void:
	red_id = p_red_id
	blue_id = p_blue_id
	ai_blue.configure(blue_id, ai_level)
	if ai_red:
		ai_red.configure(red_id, ai_level)
	for f: Fighter in [red, blue]:
		if f:
			f.queue_free()
	red = Fighter.new()
	red.setup(FighterAttributes.ARCHETYPES[red_id], &"red")
	blue = Fighter.new()
	blue.setup(FighterAttributes.ARCHETYPES[blue_id], &"blue")
	add_child(red)
	add_child(blue)
	hud.set_fighters(red.def, blue.def)
	hud.set_fight_setup(red_id, blue_id, ai_level)
	reset_fight()


func set_ai_level(level: int) -> void:
	ai_level = level
	ai_blue.configure(blue_id, ai_level)
	if ai_red:
		ai_red.configure(red_id, ai_level)
	hud.set_fight_setup(red_id, blue_id, ai_level)


## Demo mode: the AI fights both corners, and a new fight starts after each finish.
func set_demo(on: bool) -> void:
	ai_red = AIController.new(red_id, ai_level, 1) if on else null
	_demo_rematch_us = -1


## Reset positions, health, stamina and any strike in progress.
func reset_fight() -> void:
	_fight_seed += 1
	ai_blue.reset(_fight_seed * 2)
	if ai_red:
		ai_red.reset(_fight_seed * 2 + 1)
	_demo_rematch_us = -1
	Engine.time_scale = 1.0
	_slowmo_start_us = -1
	_result_at_us = -1
	if banner:
		banner.clear()
	red.reset_combat()
	blue.reset_combat()
	combat.reset(red, blue)
	reset_positions()


func reset_positions() -> void:
	red.movement.reset(-START_SEPARATION / 2.0, 0.0, PI / 2.0)
	blue.movement.reset(START_SEPARATION / 2.0, 0.0, -PI / 2.0)
	camera.reset()


func _on_quality_changed(q: int) -> void:
	var preset := GameSettings.preset()
	arena.apply_quality(preset)
	environment_node.apply_quality(preset)
	hud.set_quality(q)
	if perf:
		perf.reset_window()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_echo():
		return
	if event.is_action_pressed(&"reset_fight"):
		reset_fight()
	elif event is InputEventKey and event.pressed and (event as InputEventKey).keycode == KEY_F2:
		set_demo(ai_red == null)
		reset_fight()
	else:
		# Strike keys are edges: queue the strike for the next fixed step.
		for action: StringName in PLAYER_STRIKES:
			if event.is_action_pressed(action):
				red.commands.strike = PLAYER_STRIKES[action]
				return
		if p2_manual:
			for action: StringName in P2_STRIKES:
				if event.is_action_pressed(action):
					blue.commands.strike = P2_STRIKES[action]
					return


func _physics_process(dt: float) -> void:
	sim_time += dt
	step_count += 1
	var basis := camera.ground_basis()  # [rx, rz, fx, fz]

	var px := Input.get_axis(&"move_left", &"move_right")
	var py := Input.get_axis(&"move_down", &"move_up")
	if ai_red:
		ai_red.step(dt, red, blue, arena.bounds, red.intent, combat.fight_over)
	else:
		_write_intent(red, basis, px, py, Input.is_action_pressed(&"move_fast"))
		red.commands.block = Input.is_action_pressed(&"block")
		red.commands.body_level = Input.is_action_pressed(&"body_level")
	if p2_manual:
		var qx := Input.get_axis(&"p2_move_left", &"p2_move_right")
		var qy := Input.get_axis(&"p2_move_down", &"p2_move_up")
		_write_intent(blue, basis, qx, qy, Input.is_action_pressed(&"p2_move_fast"))
		blue.commands.block = Input.is_action_pressed(&"p2_block")
		blue.commands.body_level = Input.is_action_pressed(&"p2_body_level")
	else:
		ai_blue.step(dt, blue, red, arena.bounds, blue.intent, combat.fight_over)
	if auto_block:
		blue.commands.block = true

	# Combat before movement: strike state machines, stamina, guard, movement modifiers.
	combat.pre_step(dt, red, blue)

	red.fixed_update(dt, blue)
	blue.fixed_update(dt, red)
	for i in 2:
		FighterMovement.separate_fighters(red.movement, blue.movement)
		arena.bounds.constrain(red.movement)
		arena.bounds.constrain(blue.movement)

	# Combat after movement: hit detection against this step's final positions.
	combat.post_step(dt, red, blue)
	for e: CombatEvent in combat.events:
		_on_combat_event(e)


func _on_combat_event(e: CombatEvent) -> void:
	var att := red if e.attacker == 0 else blue
	var dfd := blue if e.attacker == 0 else red
	var att_color := FightBanner.RED if e.attacker == 0 else FightBanner.BLUE
	match e.type:
		&"hit":
			combat_stats.hits += 1
			camera.shake(clampf(e.damage / 20.0, 0.1, 1.0))
			_crowd_hype = minf(1.0, _crowd_hype + e.damage / 25.0)
			hud.show_combat_event(e, att.corner)
		&"blocked":
			combat_stats.blocked += 1
			hud.show_combat_event(e, att.corner)
		&"rocked":
			banner.show_callout("ROCKED", "%s is hurt" % _short_name(dfd), att_color)
			_crowd_hype = 1.0
		&"body_hurt":
			banner.show_callout("BODY SHOT", "%s doubles over" % _short_name(dfd), att_color)
			_crowd_hype = maxf(_crowd_hype, 0.8)
		&"knockdown":
			var n := dfd.combat.knockdowns
			banner.show_callout("KNOCKDOWN", "%s is down%s" % [_short_name(dfd), "" if n < 2 else " for the %s time" % ["", "first", "second"][n]], att_color)
			camera.shake(1.0)
			_crowd_hype = 1.0
		&"ko", &"tko":
			camera.shake(1.0)
			_crowd_hype = 1.0
			_finish = String(StrikeData.STRIKES[e.strike].name) if e.type == &"ko" else "Referee stoppage"
			if _benchmark:
				return  # no slow motion while measuring frame times
			_slowmo_start_us = Time.get_ticks_usec()
			_result_at_us = _slowmo_start_us + int(RESULT_DELAY * 1e6)
			Engine.time_scale = SLOWMO_SCALE


## Nickname if the name has one ('Mateo "Viper" Reyes' -> Viper), else the last name.
static func _short_name(f: Fighter) -> String:
	var n := String(f.def.name)
	var q := n.find("\"")
	if q >= 0:
		var q2 := n.find("\"", q + 1)
		if q2 > q:
			return n.substr(q + 1, q2 - q - 1)
	var parts := n.split(" ")
	return parts[parts.size() - 1]


func _update_slowmo() -> void:
	if _demo_rematch_us >= 0 and Time.get_ticks_usec() >= _demo_rematch_us:
		reset_fight()
	if _slowmo_start_us < 0:
		return
	var now := Time.get_ticks_usec()
	var t := float(now - _slowmo_start_us) / 1e6
	if t < SLOWMO_HOLD:
		Engine.time_scale = SLOWMO_SCALE
	elif t < SLOWMO_HOLD + SLOWMO_RAMP:
		Engine.time_scale = lerpf(SLOWMO_SCALE, 1.0, (t - SLOWMO_HOLD) / SLOWMO_RAMP)
	else:
		Engine.time_scale = 1.0
	if _result_at_us >= 0 and now >= _result_at_us:
		_result_at_us = -1
		if ai_red:
			_demo_rematch_us = now + int(DEMO_REMATCH_DELAY * 1e6)
		var w := red if combat.winner == 0 else blue
		banner.show_result(combat.method, String(w.def.name), FightBanner.RED if combat.winner == 0 else FightBanner.BLUE, _finish, combat.fight_time)
	if t >= SLOWMO_HOLD + SLOWMO_RAMP and _result_at_us < 0:
		_slowmo_start_us = -1


func _write_intent(f: Fighter, b: PackedFloat32Array, sx: float, sy: float, fast: bool) -> void:
	var len := Vector2(sx, sy).length()
	if len > 1.0:
		sx /= len
		sy /= len
	f.intent.x = b[0] * sx + b[2] * sy
	f.intent.z = b[1] * sx + b[3] * sy
	f.intent.fast = fast


func _process(delta: float) -> void:
	_update_slowmo()
	var alpha := Engine.get_physics_interpolation_fraction()
	_render_time += delta
	red.render_update(alpha, delta)
	blue.render_update(alpha, delta)
	camera.update_camera(delta, red.position, blue.position)
	_crowd_hype = lerpf(CROWD_IDLE, _crowd_hype, exp(-0.6 * delta))
	arena.set_crowd_hype(_crowd_hype)
	arena.update_visual(_render_time)
	hud.update_combat(red, blue, Time.get_ticks_msec())
