class_name Game
extends Node3D
## Composition root: arena, environment, camera, fighters, combat, HUD, fixed-step loop.
## Simulation runs in _physics_process (60 Hz); rendering interpolates in _process.

const START_SEPARATION := 3.0
## Crowd excitement at rest (0..1); hard hits raise it, then it settles back.
const CROWD_IDLE := 0.25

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
var perf: PerfOverlay
var red: Fighter
var blue: Fighter
var combat := CombatSystem.new()
var combat_stats := { "hits": 0, "blocked": 0 }
var sim_time := 0.0
var step_count := 0
var p2_manual := true
var auto_block := false

var _render_time := 0.0
var _crowd_hype := CROWD_IDLE
var _benchmark: Benchmark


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
	hud.p2_control_toggled.connect(func(on: bool) -> void: p2_manual = on)
	hud.reset_requested.connect(reset_fight)

	GameSettings.quality_changed.connect(_on_quality_changed)
	_on_quality_changed(GameSettings.quality)

	set_fighters(&"striker", &"wrestler")

	if "--benchmark" in OS.get_cmdline_user_args():
		_benchmark = Benchmark.new(self)
		add_child(_benchmark)
	elif "--smoke" in OS.get_cmdline_user_args():
		add_child(SmokeTest.new(self))


func set_fighters(red_id: StringName, blue_id: StringName) -> void:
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
	reset_fight()


## Reset positions, health, stamina and any strike in progress.
func reset_fight() -> void:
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
	_write_intent(red, basis, px, py, Input.is_action_pressed(&"move_fast"))
	if p2_manual:
		var qx := Input.get_axis(&"p2_move_left", &"p2_move_right")
		var qy := Input.get_axis(&"p2_move_down", &"p2_move_up")
		_write_intent(blue, basis, qx, qy, Input.is_action_pressed(&"p2_move_fast"))
	else:
		_write_intent(blue, basis, 0.0, 0.0, false)

	red.commands.block = Input.is_action_pressed(&"block")
	red.commands.body_level = Input.is_action_pressed(&"body_level")
	blue.commands.block = auto_block or (p2_manual and Input.is_action_pressed(&"p2_block"))
	blue.commands.body_level = p2_manual and Input.is_action_pressed(&"p2_body_level")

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
		if e.type == &"hit":
			combat_stats.hits += 1
			camera.shake(clampf(e.damage / 20.0, 0.1, 1.0))
			_crowd_hype = minf(1.0, _crowd_hype + e.damage / 25.0)
		else:
			combat_stats.blocked += 1
		hud.show_combat_event(e, &"red" if e.attacker == 0 else &"blue")


func _write_intent(f: Fighter, b: PackedFloat32Array, sx: float, sy: float, fast: bool) -> void:
	var len := Vector2(sx, sy).length()
	if len > 1.0:
		sx /= len
		sy /= len
	f.intent.x = b[0] * sx + b[2] * sy
	f.intent.z = b[1] * sx + b[3] * sy
	f.intent.fast = fast


func _process(delta: float) -> void:
	var alpha := Engine.get_physics_interpolation_fraction()
	_render_time += delta
	red.render_update(alpha, delta)
	blue.render_update(alpha, delta)
	camera.update_camera(delta, red.position, blue.position)
	_crowd_hype = lerpf(CROWD_IDLE, _crowd_hype, exp(-0.6 * delta))
	arena.set_crowd_hype(_crowd_hype)
	arena.update_visual(_render_time)
	hud.update_combat(red, blue, Time.get_ticks_msec())
