extends TestCase
## HUD-side unit tests: input actions and the damage-trail maths.


func _key(k: Key, loc: KeyLocation = KEY_LOCATION_UNSPECIFIED) -> InputEventKey:
	var ev := InputEventKey.new()
	ev.physical_keycode = k
	ev.location = loc
	ev.pressed = true
	return ev


func test_register_actions_is_idempotent() -> void:
	InputSetup.register_actions()
	var n := InputMap.action_get_events(&"strike_jab").size()
	InputSetup.register_actions()
	assert_eq(InputMap.action_get_events(&"strike_jab").size(), n, "no duplicate events")
	for a: StringName in InputSetup.action_names():
		assert_true(InputMap.has_action(a), String(a))


func test_player_and_debug_bindings() -> void:
	InputSetup.register_actions()
	var cases := {
		KEY_J: &"strike_jab", KEY_K: &"strike_cross", KEY_U: &"strike_lead_hook",
		KEY_I: &"strike_rear_hook", KEY_O: &"strike_uppercut", KEY_N: &"strike_leg_kick",
		KEY_M: &"strike_body_kick", KEY_L: &"strike_head_kick", KEY_Q: &"body_level",
		KEY_SPACE: &"block", KEY_W: &"move_up", KEY_SHIFT: &"move_fast",
		KEY_KP_1: &"p2_strike_jab", KEY_KP_9: &"p2_strike_head_kick", KEY_KP_0: &"p2_block",
		KEY_KP_PERIOD: &"p2_body_level", KEY_UP: &"p2_move_up", KEY_R: &"reset_fight",
		KEY_F3: &"toggle_perf", KEY_QUOTELEFT: &"toggle_perf", KEY_F1: &"toggle_help",
	}
	for k: int in cases:
		assert_true(InputMap.event_is_action(_key(k as Key), cases[k]), "%s -> %s" % [k, cases[k]])
	# Jab still fires while Shift (fast) is held.
	var shifted := _key(KEY_J)
	shifted.shift_pressed = true
	assert_true(InputMap.event_is_action(shifted, &"strike_jab"), "shift+J")
	# Opponent fast = right Ctrl only.
	assert_true(InputMap.event_is_action(_key(KEY_CTRL, KEY_LOCATION_RIGHT), &"p2_move_fast"))
	assert_false(InputMap.event_is_action(_key(KEY_CTRL, KEY_LOCATION_LEFT), &"p2_move_fast"))


func test_trail_holds_then_catches_up() -> void:
	var z := Hud.ZoneBar.new()
	z.bar = HudBar.new()
	z.value_label = Label.new()
	var g := Gradient.new()
	z.update(100.0, 0.0, g)
	z.update(80.0, 16.0, g) # hit
	assert_eq(int(round(z.trail)), 1000, "trail holds at the old value")
	z.update(80.0, 16.0 + Hud.TRAIL_HOLD_MS - 1.0, g)
	assert_eq(int(round(z.trail)), 1000, "still holding")
	# Frame-rate independence: one big step == many small steps.
	var a := Hud.ZoneBar.new()
	a.bar = HudBar.new()
	a.value_label = Label.new()
	var b := Hud.ZoneBar.new()
	b.bar = HudBar.new()
	b.value_label = Label.new()
	for zb: Hud.ZoneBar in [a, b]:
		zb.update(100.0, 0.0, g)
		zb.update(50.0, 0.0, g)
		zb.update(50.0, 600.0, g)
	a.update(50.0, 690.0, g)
	for i in 9:
		b.update(50.0, 600.0 + 10.0 * float(i + 1), g)
	assert_true(absf(a.trail - b.trail) < 0.5, "trail %f vs %f" % [a.trail, b.trail])
	a.update(50.0, 2000.0, g)
	assert_eq(int(round(a.trail)), 500, "trail caught up")
	for n: Node in [z.bar, z.value_label, a.bar, a.value_label, b.bar, b.value_label]:
		n.free()
