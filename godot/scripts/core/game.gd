class_name Game
extends Node3D
## Composition root: arena, environment, camera, fighters, combat, HUD, fixed-step loop.
## Simulation runs in _physics_process (60 Hz); rendering interpolates in _process.

const START_SEPARATION := FightManager.START_SEPARATION
## Crowd excitement at rest (0..1); hard hits raise it, then it settles back.
const CROWD_IDLE := 0.25
## KO slow motion: time scale, real seconds at that scale, then real seconds to ramp back.
const SLOWMO_SCALE := 0.3
const SLOWMO_HOLD := 1.4
const SLOWMO_RAMP := 0.6
## Real seconds after the KO before the result strip appears: after the slow motion (1.4 s
## + 0.6 s ramp), near the end of the 2.5 s finish push-in. The strip sits in the lower third
## (FightBanner.RESULT_BOTTOM), so it never covers the faces in the finish shot.
const RESULT_DELAY := 2.2
## A decision has no finish to look at: the result comes as the winner raises his arms.
const DECISION_DELAY := 1.4
## Demo mode (AI vs AI): seconds after the result before the next fight starts.
const DEMO_REMATCH_DELAY := 4.0
## Demo mode: nobody is there to end the break, it goes on by itself after this long (s).
const DEMO_BREAK := 7.0
## The fight behind the title (no HUD) is one long round (s): no bell, no breaks.
const TITLE_ROUND := 3600.0

## Hit-stop: a clean hit freezes both fighters for a few steps, by damage, so it lands with
## weight. Presentation only (the simulation pauses, its results do not change); presses made
## meanwhile are kept.
## The freeze starts this many steps after the contact, with the head already snapping away.
const HITSTOP_DELAY := 2
## Hits from this damage on zoom the camera in for a moment.
const PUNCH_IN_DAMAGE := 8.0
const HITSTOP_DAMAGE := 16.0
const HITSTOP_MIN := 1.0
const HITSTOP_MAX := 7.0
const HITSTOP_HURT := 7
const HITSTOP_KNOCKDOWN := 9
## Tremble of the fighter who was hit during the freeze: metres per step of the freeze still to
## come, so a hard hit (long freeze) shakes more and the tremble dies away; radians per second.
const HITSTOP_TREMBLE := 0.0016
const HITSTOP_TREMBLE_RATE := 110.0

const PLAYER_STRIKES := {
	&"strike_jab": &"jab", &"strike_cross": &"cross", &"strike_lead_hook": &"lead_hook",
	&"strike_rear_hook": &"rear_hook", &"strike_uppercut": &"uppercut",
	&"strike_leg_kick": &"leg_kick", &"strike_body_kick": &"body_kick", &"strike_head_kick": &"head_kick",
	&"strike_superman": &"superman", &"strike_elbow": &"elbow",
	&"strike_front_kick": &"front_kick", &"strike_spin_kick": &"spin_kick",
}
## Phase 5: grapple keys (edges) -> CombatCommands.grapple.
const PLAYER_GRAPPLE := {
	&"grapple_clinch": &"clinch", &"grapple_takedown": &"takedown", &"grapple_advance": &"advance",
}
const P2_GRAPPLE := {
	&"p2_grapple_clinch": &"clinch", &"p2_grapple_takedown": &"takedown", &"p2_grapple_advance": &"advance",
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
## Rounds, clock, breaks and judges.
var rounds := FightManager.new()
var combat_stats := { "hits": 0, "blocked": 0 }
var sim_time := 0.0
var step_count := 0
## Arrows / numpad drive the blue fighter instead of the AI (debug).
var p2_manual := false
## Phase 4: the AI drives the blue fighter (and the red one too in demo mode).
var ai_level: int = AIStyles.Level.NORMAL
var ai_blue := AIController.new(&"striker", AIStyles.Level.NORMAL, 1)
var ai_red: AIController = null
var red_id: StringName = &"striker"
var blue_id: StringName = &"striker"
## Buttons that help the player in a grapple, and the early sprawl.
var hints := GrappleHints.new()
var auto_block := false
## PS4 / DualShock 4 pads: device 0 drives red, device 1 drives blue (when blue is manual).
var pad1 := PadInput.new(0)
## Player 1 used the pad last (the grapple prompts name its buttons, see PadInput.in_use).
var _on_pad := true
## Phase 7: synthesized fight sounds and crowd.
var audio: FightAudio
var _audio_pos := PackedVector3Array([Vector3.ZERO, Vector3.ZERO])
var whiffs := WhiffTracker.new()  ## strike swoosh at the active phase, near-miss "ooh"
## Render-side body collision of both fighters (scripts/animation/body_collision.gd);
## `-- --no-body-collision` turns it off (before / after comparisons).
var body_collision := BodyCollision.new()
## Debug: simulation hurt volumes as capsules (F4, or start with --hitboxes).
var hitbox_view := HurtVolumeView.new()
var pad2 := PadInput.new(1)

var _hitstop := 0
## Freeze waiting for HITSTOP_DELAY: its length and the steps left until it starts.
var _hitstop_next := 0
var _hitstop_wait := 0
## Drawn at the exact impact state until the next simulation step runs.
var _frozen := false
var _hit_victim: Fighter = null
var _tremble_time := 0.0
var _render_time := 0.0
var _crowd_hype := CROWD_IDLE
var _benchmark: Benchmark
var _slowmo_start_us := -1
var _result_at_us := -1
var _finish := ""
var _fight_seed := 0
## `-- --round-seconds=N`: short rounds for testing, instead of the length set in the menu.
var _round_seconds := 0.0
var _demo_rematch_us := -1
## Phase 6: title, fighter select, pause and results menus (absent in smoke / benchmark runs).
var menu: MainMenu
var stats := FightStats.new()
var _results_menu_us := -1
const RESULTS_MENU_DELAY := 3.5


func _ready() -> void:
	InputSetup.register_actions()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--round-seconds="):
			_round_seconds = maxf(0.0, arg.get_slice("=", 1).to_float())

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
		_update_pads()
		ai_blue.reset(_fight_seed * 2))  # forget what it saw before
	hud.reset_requested.connect(reset_fight)
	hud.fighter_selected.connect(func(corner: StringName, id: StringName) -> void:
		if corner == &"red":
			set_fighters(id, blue_id)
		else:
			set_fighters(red_id, id))
	hud.ai_level_selected.connect(set_ai_level)
	hud.set_p2_control(p2_manual)
	Input.joy_connection_changed.connect(func(_d: int, _c: bool) -> void: _update_pads())
	_update_pads()
	banner = FightBanner.new()
	hud.add_child(banner)
	audio = FightAudio.new()
	add_child(audio)
	audio.setup(0, true)  # sounds are synthesized on a background thread

	GameSettings.quality_changed.connect(_on_quality_changed)
	_on_quality_changed(GameSettings.quality)

	add_child(hitbox_view)
	body_collision.enabled = not "--no-body-collision" in OS.get_cmdline_user_args()
	body_collision.measure_after = false
	if "--demo" in OS.get_cmdline_user_args() or "--benchmark" in OS.get_cmdline_user_args():
		set_demo(true)
	set_fighters(red_id, blue_id)

	if "--benchmark" in OS.get_cmdline_user_args():
		_benchmark = Benchmark.new(self)
		add_child(_benchmark)
	elif "--smoke" in OS.get_cmdline_user_args():
		add_child(SmokeTest.new(self))
	elif not "--demo" in OS.get_cmdline_user_args() and not "--nomenu" in OS.get_cmdline_user_args():
		_setup_menu()


## The menu starts over an AI-vs-AI demo; a fight from the select screen replaces it.
func _setup_menu() -> void:
	menu = MainMenu.new()
	menu.hud = hud  # hidden under select / settings / controls, shown under pause / results
	add_child(menu)
	hud.set_debug_ui(false)  # help (F1), dropdown bar and perf overlay (F3) off by default
	banner.result_hint = ""  # the results screen follows the banner
	menu.fight_requested.connect(func(r: StringName, b: StringName, ctl: StringName, lvl: int) -> void:
		get_tree().paused = false
		set_demo(false)
		p2_manual = ctl == &"p2"
		hud.set_p2_control(p2_manual)
		_update_pads()
		if lvl >= 0:
			set_ai_level(lvl)
		hud.visible = true
		set_fighters(r, b))
	menu.demo_requested.connect(func() -> void:
		get_tree().paused = false
		hud.visible = true
		set_demo(true)
		reset_fight())
	menu.pause_requested.connect(func() -> void:
		Engine.time_scale = 1.0
		menu.set_pause_info(_round_line())
		hud.cover_break()
		get_tree().paused = true)
	menu.resume_requested.connect(func() -> void: get_tree().paused = false)
	menu.rematch_requested.connect(func() -> void:
		get_tree().paused = false
		hud.visible = true
		reset_fight())
	menu.main_menu_requested.connect(func() -> void:
		get_tree().paused = false
		hud.visible = false
		set_demo(true)
		reset_fight())
	menu.quit_requested.connect(func() -> void: get_tree().quit())
	hud.visible = false
	set_demo(true)
	reset_fight()
	menu.show_title()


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
	red.setup(FighterAttributes.for_corner(red_id, &"red", blue_id), &"red")
	blue = Fighter.new()
	blue.setup(FighterAttributes.for_corner(blue_id, &"blue", red_id), &"blue")
	add_child(red)
	add_child(blue)
	hitbox_view.fighters = [red, blue]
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
	hints.reset()
	if ai_red:
		ai_red.reset(_fight_seed * 2 + 1)
	_demo_rematch_us = -1
	_results_menu_us = -1
	stats.reset()
	Engine.time_scale = 1.0
	_slowmo_start_us = -1
	_result_at_us = -1
	if banner:
		banner.clear()
	if hud:
		hud.clear_events()  # no popups from the previous fight / demo
	if audio:
		audio.reset()
		audio.bell(1)
	whiffs.reset()
	_end_hitstop()
	_hitstop = 0
	_hitstop_next = 0
	red.reset_combat()
	blue.reset_combat()
	combat.reset(red, blue, _fight_seed)
	combat.grapple.cage_inradius = Arena.CAGE_INRADIUS
	reset_positions()
	rounds.round_seconds = FightManager.ROUND_SECONDS
	if not hud.visible:
		rounds.round_seconds = TITLE_ROUND
	elif _round_seconds > 0.0:
		rounds.round_seconds = _round_seconds
	elif menu:
		rounds.round_seconds = menu.settings.round_minutes * 60.0
	rounds.reset()
	hud.hide_break()
	banner.show_callout("ROUND 1", "%s against %s" % [_short_name(red), _short_name(blue)], FightBanner.TEXT)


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


func _input(event: InputEvent) -> void:
	# With player 2 on the keyboard, player 1 is on the pad if there is one.
	if not (p2_manual and event is InputEventKey):
		_on_pad = pad1.in_use(event, _on_pad)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_echo():
		return
	if event.is_action_pressed(&"reset_fight"):
		reset_fight()
	elif not rounds.live() and _starts_round(event):
		rounds.skip()
	elif event is InputEventKey and event.pressed and (event as InputEventKey).keycode == KEY_F2:
		set_demo(ai_red == null)
		reset_fight()
	else:
		for action: StringName in PLAYER_GRAPPLE:
			if event.is_action_pressed(action):
				# First press before the next physics step wins (no silent overwrite).
				if red.commands.grapple == &"":
					red.commands.grapple = PLAYER_GRAPPLE[action]
					red.commands.grapple_dir = _key_direction(Input.get_axis(&"move_left", &"move_right"), 0.0)
				return
		if event.is_action_pressed(&"evade"):
			_evade_towards(red, Input.get_axis(&"move_left", &"move_right"), Input.get_axis(&"move_down", &"move_up"), &"")
			return
		if p2_manual:
			if event.is_action_pressed(&"p2_evade"):
				_evade_towards(blue, Input.get_axis(&"p2_move_left", &"p2_move_right"),
						Input.get_axis(&"p2_move_down", &"p2_move_up"), &"")
				return
			for action: StringName in P2_GRAPPLE:
				if event.is_action_pressed(action):
					if blue.commands.grapple == &"":
						blue.commands.grapple = P2_GRAPPLE[action]
						blue.commands.grapple_dir = _key_direction(Input.get_axis(&"p2_move_left", &"p2_move_right"), 0.0)
					return
		# Strike keys are edges: queue the strike for the next fixed step.
		for action: StringName in PLAYER_STRIKES:
			if event.is_action_pressed(action):
				red.commands.strike = PLAYER_STRIKES[action]
				return
		if p2_manual:
			for action: StringName in P2_STRIKES:
				if event.is_action_pressed(action):
					var id: StringName = P2_STRIKES[action]
					if Input.is_action_pressed(&"p2_move_fast"):
						id = PadInput.SPECIALS.get(id, id)
					blue.commands.strike = id
					return


## Enter, ✕ or a click ends the break. Not Space: that is the guard, often still held.
static func _starts_round(event: InputEvent) -> bool:
	if not event.is_pressed():
		return false
	if event is InputEventKey:
		return (event as InputEventKey).keycode in [KEY_ENTER, KEY_KP_ENTER]
	if event is InputEventJoypadButton:
		return (event as InputEventJoypadButton).button_index == JOY_BUTTON_A
	return event is InputEventMouseButton and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT


## Direction keys as CombatCommands.grapple_dir / deny (y up), &"" when none is held.
static func _key_direction(x: float, y: float) -> StringName:
	if x != 0.0:
		return GrappleData.LEFT if x < 0.0 else GrappleData.RIGHT
	if y != 0.0:
		return GrappleData.UP if y > 0.0 else GrappleData.DOWN
	return &""


## Head movement in a screen direction (ZERO: slip to the outside of the jab).
func _evade_towards(f: Fighter, sx: float, sy: float, grapple: StringName) -> void:
	var kind := &"slip_r"
	if sx != 0.0 or sy != 0.0:
		var b := camera.ground_basis()
		var wx := b[0] * sx + b[2] * sy
		var wz := b[1] * sx + b[3] * sy
		var yaw := f.movement.yaw
		kind = EvadeSystem.kind_for(wx * sin(yaw) + wz * cos(yaw), wx * cos(yaw) - wz * sin(yaw))
	f.commands.evade = kind
	f.commands.evade_grapple = grapple


func _start_hitstop(steps: int, victim: Fighter) -> void:
	if _benchmark or steps <= _hitstop_next:
		return
	if _hitstop_next == 0:
		_hitstop_wait = HITSTOP_DELAY
	_hitstop_next = steps
	_hit_victim = victim


func _end_hitstop() -> void:
	_frozen = false
	if is_instance_valid(_hit_victim):
		_hit_victim.visual.position = Vector3.ZERO
	_hit_victim = null


## One frozen step: only the button edges are read, so nothing pressed is lost.
func _hitstop_step() -> void:
	_hitstop -= 1
	pad1.poll()
	pad2.poll()
	_pad_menu(pad1)
	if not ai_red:
		_pad_edges(pad1, red)
	if p2_manual:
		_pad_edges(pad2, blue)


func _physics_process(dt: float) -> void:
	if _hitstop > 0:
		_hitstop_step()
		return
	if _frozen:
		_end_hitstop()
	sim_time += dt
	step_count += 1
	var basis := camera.ground_basis()  # [rx, rz, fx, fz]

	var px := Input.get_axis(&"move_left", &"move_right")
	var py := Input.get_axis(&"move_down", &"move_up")
	pad1.poll()
	pad2.poll()
	_pad_menu(pad1)
	var stopped := combat.fight_over or not combat.in_play
	if ai_red:
		ai_red.step(dt, red, blue, arena.bounds, red.intent, stopped)
	else:
		_write_intent(red, basis, px, py, Input.is_action_pressed(&"move_fast"))
		red.commands.block = Input.is_action_pressed(&"block")
		red.commands.deny = _key_direction(px, py) if red.commands.block else &""
		red.commands.body_level = Input.is_action_pressed(&"body_level")
		_apply_pad(pad1, red, basis)
	if p2_manual:
		var qx := Input.get_axis(&"p2_move_left", &"p2_move_right")
		var qy := Input.get_axis(&"p2_move_down", &"p2_move_up")
		_write_intent(blue, basis, qx, qy, Input.is_action_pressed(&"p2_move_fast"))
		blue.commands.block = Input.is_action_pressed(&"p2_block")
		blue.commands.deny = _key_direction(qx, qy) if blue.commands.block else &""
		blue.commands.body_level = Input.is_action_pressed(&"p2_body_level")
		_apply_pad(pad2, blue, basis)
	else:
		ai_blue.step(dt, blue, red, arena.bounds, blue.intent, stopped)
	if not ai_red:
		hints.step(red.commands, blue.combat, _shoot_announced())
	if auto_block:
		blue.commands.block = true
	red.commands.push = _clinch_push(0, red, basis, ai_red == null)
	blue.commands.push = _clinch_push(1, blue, basis, p2_manual)

	# Between the rounds nobody takes commands.
	rounds.pre_step(red, blue)
	# Combat before movement: strike state machines, stamina, guard, movement modifiers.
	combat.pre_step(dt, red, blue)

	rounds.move(dt, red, blue)
	for i in 2:
		FighterMovement.separate_fighters(red.movement, blue.movement)
		arena.bounds.constrain(red.movement)
		arena.bounds.constrain(blue.movement)

	# Combat after movement: hit detection against this step's final positions.
	combat.post_step(dt, red, blue)
	_audio_pos[0] = red.position
	_audio_pos[1] = blue.position
	stats.sample(red.combat, blue.combat)
	stats.sample_control(dt, combat.grapple)
	for e: CombatEvent in combat.events:
		stats.record(e)
		# Grapple strikes run inside GrappleSystem (no combat.strike to sample): count them here.
		if (e.type == &"hit" or e.type == &"blocked") and e.attacker >= 0 and (GrappleData.STRIKES.has(e.strike) \
				or FollowUpData.MOVES.has(e.strike)):
			stats.corner(e.attacker).thrown += 1
		_on_combat_event(e)
	# After the events: a strike that connected this step gets no swoosh.
	whiffs.step(0, red, blue, audio)
	whiffs.step(1, blue, red, audio)
	rounds.step(dt, combat, red, blue)
	if rounds.event != &"":
		_on_round_event()
	elif ai_red and rounds.break_time >= DEMO_BREAK:
		rounds.skip()
	if _hitstop_next > 0:
		if _hitstop_wait == 0:
			_hitstop = _hitstop_next
			_hitstop_next = 0
			_frozen = true
		_hitstop_wait -= 1


## The bell, the cuts to the corners and back, and the decision (FightManager.event).
func _on_round_event() -> void:
	match rounds.event:
		FightManager.BELL:
			audio.bell(3 if rounds.last_round() else 1)
			_crowd_hype = maxf(_crowd_hype, 0.8)
			if rounds.saved >= 0:
				var f := red if rounds.saved == 0 else blue
				banner.show_callout("SAVED BY THE BELL", "%s makes it to the end of round %d" % [_short_name(f), rounds.round_no],
						FightBanner.GOLD)
			else:
				banner.show_callout("END OF ROUND %d" % rounds.round_no, "", FightBanner.TEXT)
		FightManager.BREAK:
			hud.clear_events()
			hud.show_break(rounds, red, blue, [_short_name(red), _short_name(blue)] as Array[String])
			camera.reset()
		FightManager.ROUND:
			ai_blue.reset(AIDuel.round_seed(_fight_seed * 2, rounds.round_no))
			if ai_red:
				ai_red.reset(AIDuel.round_seed(_fight_seed * 2 + 1, rounds.round_no))
			hints.reset()
			whiffs.reset()
			hud.hide_break()
			camera.reset()
			audio.bell(1)
			banner.show_callout("FINAL ROUND" if rounds.last_round() else "ROUND %d" % rounds.round_no, "", FightBanner.TEXT)
		&"decision":
			_crowd_hype = 1.0
			_finish = "%s  ·  %s" % [rounds.card.verdict_text(), "  ·  ".join(_judge_totals())]
			_result_at_us = Time.get_ticks_usec() + int(DECISION_DELAY * 1e6)


## "29–28" for each judge.
func _judge_totals() -> PackedStringArray:
	var out := PackedStringArray()
	for j in Scorecard.JUDGES:
		var s := rounds.card.total(j)
		out.append("%d–%d" % [s.x, s.y])
	return out


## Round and time for the pause screen.
func _round_line() -> String:
	return "%s %d  ·  %s" % ["BREAK AFTER ROUND" if rounds.phase == FightManager.BREAK else "ROUND", rounds.round_no,
			FightManager.clock_text(rounds.clock())]


## Everything the results screen shows.
func _results() -> Dictionary:
	var d := stats.to_dict(combat.winner, combat.method, _finish, rounds.round_time, red_id, blue_id, rounds.round_no)
	if combat.method == &"decision":
		d.verdict = rounds.card.verdict_text()
		d.judges = []
		for j in Scorecard.JUDGES:
			var scores: Array[Vector2i] = []
			for r in rounds.card.scored_rounds():
				scores.append(rounds.card.round_score(r, j))
			d.judges.append(scores)
	return d


## The AI opponent is about to shoot (Easy announces it).
func _shoot_announced() -> bool:
	return not p2_manual and ai_blue.tell_left > 0.0


## The pad adds to the keyboard: stick movement wins when it is pushed, buttons are OR-ed.
func _apply_pad(pad: PadInput, f: Fighter, basis: PackedFloat32Array) -> void:
	if not pad.connected():
		return
	if pad.move != Vector2.ZERO:
		_write_intent(f, basis, pad.move.x, pad.move.y, pad.fast)
	f.commands.block = f.commands.block or pad.block
	if pad.deny != &"":
		f.commands.deny = pad.deny
	f.commands.body_level = f.commands.body_level or pad.body
	_pad_edges(pad, f)


func _pad_edges(pad: PadInput, f: Fighter) -> void:
	if not pad.connected():
		return
	if pad.strike != &"":
		f.commands.strike = pad.strike
	if pad.grapple != &"":
		f.commands.grapple = pad.grapple
		f.commands.grapple_dir = pad.grapple_dir
	if pad.evade != Vector2.ZERO:
		_evade_towards(f, pad.evade.x, pad.evade.y, pad.evade_grapple)


## Options = rematch (pause menu when the menu is present), Share = AI vs AI demo,
## Touchpad = help (first pad only).
func _pad_menu(pad: PadInput) -> void:
	if pad.reset_pressed and menu == null:
		reset_fight()
	if pad.demo_pressed:
		set_demo(ai_red == null)
		reset_fight()
	if pad.help_pressed:
		hud.set_help_visible(not hud.is_help_visible())


func _update_pads() -> void:
	hud.set_pad_connected(pad1.connected(), pad2.connected() and p2_manual)


## Short rumble on the pad of the fighter who got hit (and a light one for the hitter).
func _rumble_hit(e: CombatEvent) -> void:
	var victim_pad := pad2 if e.attacker == 0 else pad1
	var hitter_pad := pad1 if e.attacker == 0 else pad2
	var s := clampf(e.damage / 15.0, 0.15, 1.0)
	victim_pad.rumble(s * 0.6, s, 0.12 + 0.18 * s)
	hitter_pad.rumble(0.25 * s, 0.0, 0.08)


## A takedown slams the bottom fighter onto the mat.
func _rumble_slam(e: CombatEvent) -> void:
	var victim_pad := pad2 if e.attacker == 0 else pad1
	victim_pad.rumble(0.8, 0.9, 0.3)


func _on_combat_event(e: CombatEvent) -> void:
	audio.on_combat_event(e, _audio_pos)
	var att := red if e.attacker == 0 else blue
	var dfd := blue if e.attacker == 0 else red
	var att_color := FightBanner.RED if e.attacker == 0 else FightBanner.BLUE
	if e.type == &"hit" or e.type == &"blocked":
		dfd.marks.on_hit(e, dfd.combat)
	match e.type:
		&"hit":
			combat_stats.hits += 1
			camera.shake(clampf(e.damage / 16.0, 0.1, 1.0))
			if e.damage >= PUNCH_IN_DAMAGE:
				camera.punch(e.damage / 18.0)
			_crowd_hype = minf(1.0, _crowd_hype + e.damage / 25.0)
			hud.show_combat_event(e, att.corner)
			_rumble_hit(e)
			_start_hitstop(hitstop_steps(e), dfd)
		&"blocked":
			combat_stats.blocked += 1
			hud.show_combat_event(e, att.corner)
			_start_hitstop(1, dfd)
		&"evaded":
			hud.show_combat_event(e, att.corner)
			_crowd_hype = maxf(_crowd_hype, 0.5)
		&"rocked":
			banner.show_callout("ROCKED", "%s is hurt" % _short_name(dfd), att_color)
			_start_hitstop(HITSTOP_HURT, dfd)
			_crowd_hype = 1.0
		&"body_hurt":
			banner.show_callout("BODY SHOT", "%s doubles over" % _short_name(dfd), att_color)
			_start_hitstop(HITSTOP_HURT, dfd)
			_crowd_hype = maxf(_crowd_hype, 0.8)
		&"knockdown":
			var n := dfd.combat.knockdowns
			_start_hitstop(HITSTOP_KNOCKDOWN, dfd)
			banner.show_callout("KNOCKDOWN", "%s is down%s" % [_short_name(dfd), "" if n < 2 else " for the %s time" % ["", "first", "second"][n]], att_color)
			camera.shake(1.0)
			_crowd_hype = 1.0
		&"clinch", &"clinch_break", &"sprawl", &"neck", &"stuffed", &"position", &"sweep", &"standup", &"choke_escape", &"held", &"turn":
			hud.show_combat_event(e, att.corner if e.attacker >= 0 else &"")
		&"cage":
			hud.show_combat_event(e, att.corner)
			camera.shake(0.2)
			_crowd_hype = maxf(_crowd_hype, 0.4)
			(pad2 if e.attacker == 0 else pad1).rumble(0.4, 0.3, 0.15)
		&"denied":
			hud.show_combat_event(e, att.corner)
			if e.counter:
				_crowd_hype = maxf(_crowd_hype, 0.5)
			# Both feel the block, the one who ran into it more.
			(pad2 if e.attacker == 0 else pad1).rumble(0.3, 0.5, 0.15)
			(pad1 if e.attacker == 0 else pad2).rumble(0.35, 0.0, 0.1)
		&"takedown":
			hud.show_combat_event(e, att.corner)
			camera.shake(0.35)
			_crowd_hype = maxf(_crowd_hype, 0.7)
			_rumble_slam(e)
		&"choke":
			hud.show_combat_event(e, att.corner)
			banner.show_callout("SUBMISSION", "%s locks in the %s" % [_short_name(att), GrappleData.sub_name(e.strike).to_lower()], att_color)
			_crowd_hype = 1.0
		&"submission":
			_crowd_hype = 1.0
			_finish = GrappleData.sub_name(e.strike)
			audio.bell(3)
			_start_finish_slowmo()
			camera.play_finish(&"submission", att.position, dfd.position)
		&"ko", &"tko":
			camera.shake(1.0)
			_crowd_hype = 1.0
			_finish = _finish_name(e) if e.type == &"ko" else "Referee stoppage"
			camera.play_finish(e.type, att.position, dfd.position)
			audio.bell(3)
			_start_finish_slowmo()


## Freeze length (steps) of a clean hit.
static func hitstop_steps(e: CombatEvent) -> int:
	var n := lerpf(HITSTOP_MIN, HITSTOP_MAX, clampf(e.damage / HITSTOP_DAMAGE, 0.0, 1.0))
	return roundi(n) + (1 if e.counter else 0)


## Slow motion at the finish, then the result panel.
func _start_finish_slowmo() -> void:
	if _benchmark:
		return  # no slow motion while measuring frame times
	_slowmo_start_us = Time.get_ticks_usec()
	_result_at_us = _slowmo_start_us + int(RESULT_DELAY * 1e6)
	Engine.time_scale = SLOWMO_SCALE


## Finish text for a KO: the standing strike's name, or a grapple strike's description.
const GRAPPLE_FINISH := {
	&"g_punch": "Ground and pound", &"g_elbow": "Elbow on the ground", &"g_body": "Ground and pound",
	&"g_up_punch": "Punch from the guard", &"": "Slam", &"knee": "Knee in the clinch", &"short_punch": "Short punch in the clinch",
	&"c_elbow": "Elbow in the clinch",
}


static func _finish_name(e: CombatEvent) -> String:
	if StrikeData.STRIKES.has(e.strike):
		return String(StrikeData.STRIKES[e.strike].name)
	if FollowUpData.MOVES.has(e.strike):
		return String(FollowUpData.MOVES[e.strike].name)
	return String(GRAPPLE_FINISH.get(e.strike, "Knockout"))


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
	if _results_menu_us >= 0 and Time.get_ticks_usec() >= _results_menu_us:
		_results_menu_us = -1
		banner.clear()
		menu.show_results(_results())
	var now := Time.get_ticks_usec()
	if _slowmo_start_us >= 0:
		var t := float(now - _slowmo_start_us) / 1e6
		if t < SLOWMO_HOLD:
			Engine.time_scale = SLOWMO_SCALE
		elif t < SLOWMO_HOLD + SLOWMO_RAMP:
			Engine.time_scale = lerpf(SLOWMO_SCALE, 1.0, (t - SLOWMO_HOLD) / SLOWMO_RAMP)
		else:
			Engine.time_scale = 1.0
			_slowmo_start_us = -1
	if _result_at_us >= 0 and now >= _result_at_us:
		_result_at_us = -1
		if ai_red:
			_demo_rematch_us = now + int(DEMO_REMATCH_DELAY * 1e6)
		elif menu:
			_results_menu_us = now + int(RESULTS_MENU_DELAY * 1e6)
		if combat.winner < 0:
			banner.show_result(&"draw", "", FightBanner.GOLD, _finish, 0.0)
			return
		var w := red if combat.winner == 0 else blue
		banner.show_result(combat.method, String(w.def.name), FightBanner.RED if combat.winner == 0 else FightBanner.BLUE,
				_finish, rounds.round_time, rounds.round_no)


func _write_intent(f: Fighter, b: PackedFloat32Array, sx: float, sy: float, fast: bool) -> void:
	var len := Vector2(sx, sy).length()
	if len > 1.0:
		sx /= len
		sy /= len
	f.intent.x = b[0] * sx + b[2] * sy
	f.intent.z = b[1] * sx + b[3] * sy
	f.intent.fast = fast


var _drawn_impact := false


## Hit-stop: the impact state is drawn once and held; only the fighter who was hit trembles.
func _render_frozen(delta: float) -> void:
	if not _drawn_impact:
		_drawn_impact = true
		_tremble_time = 0.0
		red.render_update(1.0, delta)
		blue.render_update(1.0, delta)
		body_collision.resolve(red.visual, blue.visual, delta)
	if is_instance_valid(_hit_victim):
		var striker := blue if _hit_victim == red else red
		var away := _hit_victim.position - striker.position
		_hit_victim.visual.global_position = _hit_victim.global_position \
				+ tremble(_hitstop, _tremble_time, camera.global_transform.basis.x, away)
		# Real time: in the slow motion of a knockout it stays a tremble instead of a sway.
		_tremble_time += delta / Engine.time_scale


## Offset of the fighter who was hit: along the mat and sideways in the picture (towards the
## camera nobody sees it), first away from the striker.
static func tremble(steps_left: int, t: float, screen_right: Vector3, away: Vector3) -> Vector3:
	var side := Vector3(screen_right.x, 0.0, screen_right.z).normalized()
	if side.dot(away) < 0.0:
		side = -side
	return side * cos(t * HITSTOP_TREMBLE_RATE) * HITSTOP_TREMBLE * (steps_left + 1)


func _process(delta: float) -> void:
	_update_slowmo()
	var alpha := Engine.get_physics_interpolation_fraction()
	_render_time += delta
	if _frozen:
		_render_frozen(delta)
	else:
		_drawn_impact = false
		red.render_update(alpha, delta)
		blue.render_update(alpha, delta)
		body_collision.resolve(red.visual, blue.visual, delta)
	var g := combat.grapple
	if g.state != &"" and g.top >= 0:
		var gtop := red if g.top == 0 else blue
		var gbot := blue if g.top == 0 else red
		camera.set_grapple(g.state, gtop.position, gbot.position, g.anchor_yaw)
	else:
		camera.set_grapple(&"", red.position, blue.position)
	camera.update_camera(delta, red.position, blue.position)
	_crowd_hype = lerpf(CROWD_IDLE, _crowd_hype, exp(-0.6 * delta))
	arena.set_crowd_hype(_crowd_hype)
	audio.set_crowd_hype(_crowd_hype)
	arena.update_visual(_render_time)
	hud.update_combat(red, blue, Time.get_ticks_msec())
	hud.update_round(rounds)
	hud.update_break(rounds, red, blue, ai_red == null, delta)
	var top_corner: StringName = &""
	if g.state != &"" and g.top >= 0:
		top_corner = &"red" if g.top == 0 else &"blue"
	if g.cage >= 0:
		top_corner = &"blue" if g.cage == 0 else &"red"  # the one who presses
	# Keep the meter full at the tap (the choke is released when the fight ends).
	hud.update_grapple(&"cage" if g.cage >= 0 else g.state, top_corner, g.choke if g.choke_active or g.tapped >= 0 else 0.0,
			GrappleData.sub_name(g.sub), g.sub_by == g.top)
	var hint: StringName = &""
	if not ai_red and not combat.fight_over and rounds.live():
		hint = GrappleHints.hint(red.combat, blue.combat, _shoot_announced())
	hud.set_hint(hint, _on_pad and pad1.connected())
	hud.update_ground_duel(GrappleData.is_ground_state(g.state) and not combat.fight_over and rounds.live(),
			camera.unproject_position((red.position + blue.position) * 0.5 + Vector3(0.0, 0.3, 0.0)),
			red.combat, blue.combat, (0 if ai_red else 1) | (2 if p2_manual else 0), delta)


## Held push of each fighter in the clinch: on the screen and on the mat (_clinch_push), and how far
## the stick has to turn (rad) to count as a new direction.
const PUSH_NEW := 0.5
var _push_stick: Array[Vector2] = [Vector2.ZERO, Vector2.ZERO]
var _push_world: Array[Vector2] = [Vector2.ZERO, Vector2.ZERO]


## Where fighter i pushes in the clinch (CombatCommands.push). The camera swings round to the side
## of the pair as it turns: a player's direction stays the one it was on the mat when he pushed
## the stick that way, otherwise holding it would lead the pair in a circle.
func _clinch_push(i: int, f: Fighter, basis: PackedFloat32Array, player: bool) -> Vector2:
	var world := Vector2(f.intent.x, f.intent.z)
	if not player:
		return world
	if world == Vector2.ZERO or combat.grapple.state != &"clinch":
		_push_stick[i] = Vector2.ZERO
		return world
	var stick := Vector2(world.x * basis[0] + world.y * basis[1], world.x * basis[2] + world.y * basis[3])
	if _push_stick[i] == Vector2.ZERO or absf(stick.angle_to(_push_stick[i])) > PUSH_NEW:
		_push_stick[i] = stick
		_push_world[i] = world.normalized()
	return _push_world[i] * world.length()
