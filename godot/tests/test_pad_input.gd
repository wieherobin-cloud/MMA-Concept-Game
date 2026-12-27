extends TestCase
## PadInput (PS4 / DualShock 4 layout): deadzone, strike edges with / without L1, triggers,
## right-stick flicks with hysteresis, disconnected pad, and the HUD controller help.

const SQ := PadInput.BIT_SQUARE
const TRI := PadInput.BIT_TRIANGLE
const X := PadInput.BIT_CROSS
const O := PadInput.BIT_CIRCLE
const L1 := PadInput.BIT_L1
const R1 := PadInput.BIT_R1


func _pad() -> PadInput:
	return PadInput.new(97)  # never a connected device in the test run


## One step with only buttons held, sticks and triggers at rest.
func _b(p: PadInput, buttons: int) -> void:
	p.poll_raw(0, 0, 0, 0, 0, 0, buttons)


## One step with the right stick at (rx, ry).
func _r(p: PadInput, rx: float, ry: float) -> void:
	p.poll_raw(0, 0, rx, ry, 0, 0, 0)


func test_deadzone_and_rescale() -> void:
	var p := _pad()
	p.poll_raw(0.15, 0.1, 0, 0, 0, 0, 0)
	assert_eq(p.move, Vector2.ZERO, "inside radial deadzone")
	p.poll_raw(0.2, 0, 0, 0, 0, 0, 0)
	assert_eq(p.move, Vector2.ZERO, "deadzone edge")
	p.poll_raw(0.6, 0, 0, 0, 0, 0, 0)
	assert_near(p.move.x, 0.5, 1e-5, "0.6 -> 0.5")
	p.poll_raw(0, -1.0, 0, 0, 0, 0, 0)
	assert_near(p.move.y, 1.0, 1e-5, "stick up = +y")
	assert_near(p.move.x, 0.0, 1e-5)
	p.poll_raw(0, 1.0, 0, 0, 0, 0, 0)
	assert_near(p.move.y, -1.0, 1e-5, "stick down = -y")
	# Radial: diagonal keeps its direction, corner values are clamped to length 1.
	p.poll_raw(1.0, -1.0, 0, 0, 0, 0, 0)
	assert_near(p.move.length(), 1.0, 1e-5, "clamped to 1")
	assert_near(p.move.x, p.move.y, 1e-5, "diagonal direction kept")
	p.poll_raw(0.3, -0.3, 0, 0, 0, 0, 0)  # length 0.424 -> 0.28
	assert_near(p.move.length(), (sqrt(0.18) - 0.2) / 0.8, 1e-5, "radial rescale")


func test_strike_edges_without_l1() -> void:
	var expect := {SQ: &"jab", TRI: &"cross", X: &"leg_kick", O: &"body_kick"}
	for bit: int in expect:
		var p := _pad()
		_b(p, bit)
		assert_eq(p.strike, expect[bit], "press edge")
		_b(p, bit)
		assert_eq(p.strike, &"", "held: no repeat")
		_b(p, 0)
		assert_eq(p.strike, &"", "release")
		_b(p, bit)
		assert_eq(p.strike, expect[bit], "second press")


func test_strike_edges_with_l1() -> void:
	var expect := {SQ: &"lead_hook", TRI: &"rear_hook", X: &"uppercut", O: &"head_kick"}
	for bit: int in expect:
		var p := _pad()
		_b(p, L1)
		assert_eq(p.strike, &"", "L1 alone strikes nothing")
		_b(p, L1 | bit)
		assert_eq(p.strike, expect[bit], "L1 + face button")
		_b(p, L1 | bit)
		assert_eq(p.strike, &"", "held")
		# Pressing L1 and the face button in the same step also counts as modified.
		var q := _pad()
		_b(q, L1 | bit)
		assert_eq(q.strike, expect[bit], "same-step L1")
	# Releasing L1 while the button is held does not fire again.
	var p := _pad()
	_b(p, L1 | SQ)
	_b(p, SQ)
	assert_eq(p.strike, &"")


func test_run_button_gives_the_special_strikes() -> void:
	var expect := {SQ: &"elbow", TRI: &"superman", X: &"front_kick", O: &"spin_kick"}
	for b: int in expect:
		var p := _pad()
		_b(p, R1 | b)
		assert_eq(p.strike, expect[b])
		var q := _pad()
		_b(q, R1 | L1 | b)
		assert_false(PadInput.SPECIALS.values().has(q.strike), "L1 keeps its own strikes")


func test_triggers_and_fast() -> void:
	var p := _pad()
	p.poll_raw(0, 0, 0, 0, 0.3, 0.3, 0)
	assert_false(p.block, "R2 below threshold")
	assert_false(p.body, "L2 below threshold")
	p.poll_raw(0, 0, 0, 0, 0.0, 0.5, 0)
	assert_true(p.block, "R2 held blocks")
	assert_false(p.body)
	p.poll_raw(0, 0, 0, 0, 0.9, 0.0, 0)
	assert_true(p.body, "L2 held body level")
	assert_false(p.block)
	assert_false(p.fast)
	_b(p, R1)
	assert_true(p.fast, "R1 held fast")
	assert_eq(p.strike, &"", "R1 is not a strike")


func test_flick_directions() -> void:
	var expect := [[Vector2(0, -0.9), &"clinch"], [Vector2(0, 0.9), &"takedown"],
		[Vector2(-0.9, 0), &"advance"], [Vector2(0.9, 0), &"advance"],
		[Vector2(0.5, -0.6), &"clinch"], [Vector2(0.6, 0.5), &"advance"]]
	for e: Array in expect:
		var p := _pad()
		var v: Vector2 = e[0]
		_r(p, v.x, v.y)
		assert_eq(p.grapple, e[1], "flick %s" % v)
		_r(p, v.x, v.y)
		assert_eq(p.grapple, &"", "held: fires once")


func test_flick_hysteresis() -> void:
	var p := _pad()
	_r(p, 0, -0.65)
	assert_eq(p.grapple, &"", "below 0.7 does not fire")
	_r(p, 0, -0.75)
	assert_eq(p.grapple, &"clinch")
	# Dropping to 0.5 (between the thresholds) and back up does not re-fire.
	_r(p, 0, -0.5)
	_r(p, 0, -0.95)
	assert_eq(p.grapple, &"", "not re-armed above 0.4")
	_r(p, 0, 0.45)
	_r(p, 0, 0.9)
	assert_eq(p.grapple, &"", "swinging through without passing 0.4 is no flick")
	_r(p, 0, 0.3)
	assert_eq(p.grapple, &"", "re-arm step fires nothing")
	_r(p, 0, 0.9)
	assert_eq(p.grapple, &"takedown", "re-armed below 0.4")


func test_ground_directions_and_half_circle() -> void:
	var p := _pad()
	_r(p, -0.9, 0.0)
	assert_eq(p.grapple_dir, GrappleData.LEFT, "side of the transition")
	# Rolled over the top to the right: a second transition to the other side, only once.
	var fired: Array[StringName] = []
	for deg: int in range(180, -1, -20):
		_r(p, cos(deg_to_rad(deg)) * 0.95, -sin(deg_to_rad(deg)) * 0.95)
		if p.grapple != &"":
			fired.append(p.grapple_dir)
			assert_eq(p.grapple, &"advance")
			assert_eq(p.evade, Vector2.ZERO, "no second duck standing")
	assert_eq(fired.size(), 1)
	assert_eq(fired[0], GrappleData.RIGHT)
	# A flick up that rolls on to a side stays a flick up.
	_r(p, 0, 0)
	_r(p, 0, -0.9)
	assert_eq(p.grapple, &"clinch")
	_r(p, 0.9, -0.1)
	assert_eq(p.grapple, &"")
	# Snapped through the middle between two steps: also the second one.
	_r(p, 0, 0)
	_r(p, 0.9, 0)
	_r(p, -0.9, 0)
	assert_eq(p.grapple_dir, GrappleData.LEFT)


func test_block_plus_stick_holds_a_direction() -> void:
	var expect := [[Vector2(-0.8, 0.1), GrappleData.LEFT], [Vector2(0.8, 0.3), GrappleData.RIGHT],
		[Vector2(0.1, -0.8), GrappleData.UP], [Vector2(0.2, 0.7), GrappleData.DOWN], [Vector2(0.3, 0.3), &""]]
	for e: Array in expect:
		var v: Vector2 = e[0]
		var p := _pad()
		p.poll_raw(0, 0, v.x, v.y, 0, 0.9, 0)
		assert_eq(p.deny, e[1], "right stick %s" % v)
		p.poll_raw(0, 0, v.x, v.y, 0, 0.9, 0)
		assert_eq(p.deny, e[1], "held, not an edge")
		assert_eq(p.grapple, &"", "starts nothing itself")
		p.poll_raw(v.x, v.y, 0, 0, 0, 0.9, 0)
		assert_eq(p.deny, e[1], "left stick %s" % v)
		p.poll_raw(0, 0, v.x, v.y, 0, 0.0, 0)
		assert_eq(p.deny, &"", "only with R2")


func test_repeated_hand_fighting_flicks() -> void:
	var p := _pad()
	var fired := 0
	for i in 6:
		var x := -1.0 if i % 2 == 0 else 1.0
		_r(p, x, 0.05)
		if p.grapple == &"advance":
			fired += 1
		_r(p, x * 0.5, 0)
		_r(p, 0.1, 0)
		assert_eq(p.grapple, &"")
	assert_eq(fired, 6, "every left / right flick fires")


func test_menu_button_edges() -> void:
	var p := _pad()
	_b(p, PadInput.BIT_OPTIONS)
	assert_true(p.reset_pressed)
	_b(p, PadInput.BIT_OPTIONS)
	assert_false(p.reset_pressed, "Options held: one edge")
	_b(p, PadInput.BIT_TOUCHPAD)
	assert_true(p.help_pressed)
	assert_false(p.reset_pressed)
	_b(p, PadInput.BIT_SHARE)
	assert_true(p.demo_pressed)
	assert_false(p.help_pressed)


func test_button_constants() -> void:
	assert_eq(PadInput.BIT_SQUARE, 1 << JOY_BUTTON_X)
	assert_eq(PadInput.BIT_TRIANGLE, 1 << JOY_BUTTON_Y)
	assert_eq(PadInput.BIT_CROSS, 1 << JOY_BUTTON_A)
	assert_eq(PadInput.BIT_CIRCLE, 1 << JOY_BUTTON_B)
	assert_eq(PadInput.BIT_OPTIONS, 1 << JOY_BUTTON_START)
	assert_eq(PadInput.BIT_SHARE, 1 << JOY_BUTTON_BACK)
	assert_eq(PadInput.BIT_TOUCHPAD, 1 << JOY_BUTTON_TOUCHPAD)


func test_not_connected_clears_everything() -> void:
	var p := _pad()
	assert_false(p.connected())
	p.poll_raw(0.8, -0.8, 0, -0.9, 0.9, 0.9, SQ | R1 | PadInput.BIT_OPTIONS)
	assert_ne(p.move, Vector2.ZERO)
	assert_eq(p.strike, &"elbow")
	p.poll()
	assert_eq(p.move, Vector2.ZERO)
	assert_false(p.fast)
	assert_false(p.block)
	assert_false(p.body)
	assert_eq(p.strike, &"")
	assert_eq(p.grapple, &"")
	assert_false(p.reset_pressed)
	assert_false(p.help_pressed)
	assert_false(p.demo_pressed)
	for i in 3:
		p.poll()
		assert_eq(p.strike, &"")
		assert_eq(p.grapple, &"")
	p.rumble(0.5, 0.5, 0.1)  # no-op, must not error


## The prompts follow the device used last, not just the one that is plugged in.
func test_prompts_follow_the_device_in_use() -> void:
	var p := PadInput.new(0)
	var key := InputEventKey.new()
	key.keycode = KEY_J
	key.pressed = true
	assert_false(p.in_use(key, true), "a key press: keyboard")
	key.pressed = false
	assert_true(p.in_use(key, true), "a released key changes nothing")
	assert_false(p.in_use(key, false))
	var button := InputEventJoypadButton.new()
	button.device = 0
	button.pressed = true
	assert_true(p.in_use(button, false), "a pad button: pad")
	button.device = 1
	assert_false(p.in_use(button, false), "the other player's pad does not count")
	var stick := InputEventJoypadMotion.new()
	stick.device = 0
	stick.axis = JOY_AXIS_RIGHT_X
	stick.axis_value = 0.06
	assert_false(p.in_use(stick, false), "a stick that only drifts does not count")
	stick.axis_value = -0.9
	assert_true(p.in_use(stick, false))


func test_hud_pad_help_toggle() -> void:
	var h := Hud.new()
	h._ready()
	assert_true(h._help_keys[0].visible)
	assert_false(h._help_pad[0].visible)
	h.set_pad_connected(true, false)
	assert_false(h._help_keys[0].visible, "P1 keyboard help hidden")
	assert_true(h._help_pad[0].visible, "P1 pad help shown")
	assert_true(h._help_keys[1].visible, "P2 keeps keyboard help")
	assert_false(h._help_pad[1].visible)
	h.set_pad_connected(false, true)
	assert_true(h._help_keys[0].visible)
	assert_true(h._help_pad[1].visible)
	h.free()
