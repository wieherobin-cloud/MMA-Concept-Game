class_name PadInput extends RefCounted
## One gamepad (PS4 / DualShock 4 layout, UFC-style) read directly per device.
##
## Godot uses SDL (Xbox) button names; on a DualShock 4 they are:
##   JOY_BUTTON_X = □, JOY_BUTTON_Y = △, JOY_BUTTON_A = ✕, JOY_BUTTON_B = ○,
##   JOY_BUTTON_LEFT_SHOULDER = L1, JOY_BUTTON_RIGHT_SHOULDER = R1,
##   JOY_BUTTON_BACK = Share, JOY_BUTTON_START = Options, JOY_BUTTON_TOUCHPAD = touchpad click.
##
## Layout:
##   left stick move (R1 held: fast) · □ jab · △ cross · ✕ leg kick · ○ body kick
##   L1 held + □ / △ / ✕ / ○: lead hook / rear hook / uppercut / head kick
##   R2 held block · L2 held body level
##   right stick flick ↑ clinch · ↓ takedown · ← / → head movement standing (towards the
##   opponent: duck, away: lean back)
##   R2 held + right stick flick in any direction: head movement (up / down on the screen: slip)
##   on the ground: right stick ← / → transition to that side, rolled on to the other side
##   (half circle): two in a row · ↑ get up · ↓ sweep · R2 held + stick in the opponent's
##   direction: block his transition
##   Options pause menu (rematch with --nomenu) · Touchpad help · Share AI-vs-AI demo
##
## Call `poll()` once per physics step. `strike`, `grapple` and the `*_pressed` flags are
## edges valid for that one step only. All logic lives in `poll_raw()` so tests can drive it.

const STICK_DEADZONE := 0.2
const TRIGGER_THRESHOLD := 0.35
## Right-stick flick: fires when the stick reaches FLICK_ON, re-arms below FLICK_OFF.
const FLICK_ON := 0.7
const FLICK_OFF := 0.4
## Stick length that counts as holding a direction while blocking.
const DENY_ON := 0.5

## Buttons read by `poll()` (bit `1 << button` in the `poll_raw` bitmask).
const READ_BUTTONS: Array[int] = [JOY_BUTTON_A, JOY_BUTTON_B, JOY_BUTTON_X, JOY_BUTTON_Y,
	JOY_BUTTON_LEFT_SHOULDER, JOY_BUTTON_RIGHT_SHOULDER, JOY_BUTTON_START, JOY_BUTTON_BACK,
	JOY_BUTTON_TOUCHPAD]

const BIT_CROSS := 1 << JOY_BUTTON_A
const BIT_CIRCLE := 1 << JOY_BUTTON_B
const BIT_SQUARE := 1 << JOY_BUTTON_X
const BIT_TRIANGLE := 1 << JOY_BUTTON_Y
const BIT_L1 := 1 << JOY_BUTTON_LEFT_SHOULDER
const BIT_R1 := 1 << JOY_BUTTON_RIGHT_SHOULDER
const BIT_OPTIONS := 1 << JOY_BUTTON_START
const BIT_SHARE := 1 << JOY_BUTTON_BACK
const BIT_TOUCHPAD := 1 << JOY_BUTTON_TOUCHPAD

var device: int

var move := Vector2.ZERO          ## x = right, y = up; deadzone applied; length <= 1
var fast := false
var block := false
var body := false
var strike: StringName = &""      ## press edge this step
var grapple: StringName = &""     ## flick edge this step
var grapple_dir: StringName = &"" ## side of a left / right flick (CombatCommands.grapple_dir)
var deny: StringName = &""        ## held direction while R2 is held (CombatCommands.deny)
## Head movement flick this step: screen direction (x right, y up) or ZERO, and the grapple
## command of the same flick (CombatCommands.evade_grapple).
var evade := Vector2.ZERO
var evade_grapple: StringName = &""
var reset_pressed := false
var help_pressed := false
var demo_pressed := false

var _prev_buttons := 0
var _flick_armed := true
## Horizontal side of the last flick while the stick is still out, 0 = none.
var _flick_x := 0.0


## With the run button held (R1; player 2 on the keyboard: right Ctrl): the special strikes.
const SPECIALS := {
	&"jab": &"elbow", &"cross": &"superman", &"leg_kick": &"front_kick", &"body_kick": &"spin_kick",
}


func _init(dev: int = 0) -> void:
	device = dev


func connected() -> bool:
	return Input.get_connected_joypads().has(device)


## Whether the player at this pad or the keyboard is on the pad after `event` (`now`: before
## it): the device used last. The prompts on the screen name its buttons.
func in_use(event: InputEvent, now: bool) -> bool:
	if event is InputEventKey:
		return now and not event.is_pressed()
	if event.device != device:
		return now
	if event is InputEventJoypadButton:
		return now or event.is_pressed()
	if event is InputEventJoypadMotion:
		return now or absf((event as InputEventJoypadMotion).axis_value) > DENY_ON
	return now


func poll() -> void:
	# Same test as connected(), without the Array allocation of get_connected_joypads().
	if Input.get_joy_name(device).is_empty():
		clear()
		return
	var bits := 0
	for b: int in READ_BUTTONS:
		if Input.is_joy_button_pressed(device, b as JoyButton):
			bits |= 1 << b
	poll_raw(
		Input.get_joy_axis(device, JOY_AXIS_LEFT_X), Input.get_joy_axis(device, JOY_AXIS_LEFT_Y),
		Input.get_joy_axis(device, JOY_AXIS_RIGHT_X), Input.get_joy_axis(device, JOY_AXIS_RIGHT_Y),
		Input.get_joy_axis(device, JOY_AXIS_TRIGGER_LEFT), Input.get_joy_axis(device, JOY_AXIS_TRIGGER_RIGHT),
		bits)


## Core logic. Axes in Godot convention (stick down / right = +1, triggers 0..1);
## `buttons` has bit `1 << JoyButton` set for every held button.
func poll_raw(lx: float, ly: float, rx: float, ry: float, l2: float, r2: float, buttons: int) -> void:
	# Left stick: radial deadzone, 0.2..1 rescaled to 0..1, y flipped so up = +1.
	var v := Vector2(lx, -ly)
	var l := v.length()
	if l <= STICK_DEADZONE + 1e-6:  # Vector2 is float32: 0.2 must count as inside
		move = Vector2.ZERO
	else:
		move = v * (minf(1.0, (l - STICK_DEADZONE) / (1.0 - STICK_DEADZONE)) / l)

	fast = (buttons & BIT_R1) != 0
	block = r2 > TRIGGER_THRESHOLD
	body = l2 > TRIGGER_THRESHOLD

	var pressed := buttons & ~_prev_buttons
	_prev_buttons = buttons

	strike = &""
	var mod := (buttons & BIT_L1) != 0
	if (pressed & BIT_SQUARE) != 0:
		strike = &"lead_hook" if mod else &"jab"
	elif (pressed & BIT_TRIANGLE) != 0:
		strike = &"rear_hook" if mod else &"cross"
	elif (pressed & BIT_CROSS) != 0:
		strike = &"uppercut" if mod else &"leg_kick"
	elif (pressed & BIT_CIRCLE) != 0:
		strike = &"head_kick" if mod else &"body_kick"
	if fast and not mod:
		strike = SPECIALS.get(strike, strike)

	reset_pressed = (pressed & BIT_OPTIONS) != 0
	help_pressed = (pressed & BIT_TOUCHPAD) != 0
	demo_pressed = (pressed & BIT_SHARE) != 0

	# Right stick flicks (hysteresis on the stick length, direction = dominant axis).
	grapple = &""
	grapple_dir = &""
	evade = Vector2.ZERO
	evade_grapple = &""
	var r := sqrt(rx * rx + ry * ry)
	deny = &""
	if block:
		if r >= DENY_ON:
			deny = _direction(rx, ry)
		elif l >= DENY_ON:
			deny = _direction(lx, ly)
	if _flick_armed:
		if r >= FLICK_ON:
			_flick_armed = false
			if absf(ry) >= absf(rx):
				grapple = &"clinch" if ry < 0.0 else &"takedown"
				if grapple == &"takedown" and absf(lx) >= DENY_ON:
					grapple_dir = _direction(lx, 0.0)
			else:
				grapple = &"advance"
				grapple_dir = _direction(rx, 0.0)
				_flick_x = rx
			if block or grapple == &"advance":
				evade = Vector2(rx, -ry)
				evade_grapple = grapple
				if grapple != &"advance":
					grapple = &""
	elif r < FLICK_OFF:
		_flick_armed = true
		_flick_x = 0.0
	elif rx * _flick_x < 0.0 and absf(rx) >= FLICK_ON and absf(rx) > absf(ry):
		# Rolled (or snapped) to the other side without a rest in the middle: the second one.
		_flick_x = rx
		if block:
			evade = Vector2(rx, -ry)
			evade_grapple = &"advance"
		else:
			grapple = &"advance"
			grapple_dir = _direction(rx, 0.0)


## Dominant direction of a stick (y down) as CombatCommands.grapple_dir / deny.
static func _direction(x: float, y: float) -> StringName:
	if absf(y) >= absf(x):
		return GrappleData.UP if y < 0.0 else GrappleData.DOWN
	return GrappleData.LEFT if x < 0.0 else GrappleData.RIGHT


## Resets every output and the edge memory (used when the pad is not connected).
func clear() -> void:
	move = Vector2.ZERO
	fast = false
	block = false
	body = false
	strike = &""
	grapple = &""
	grapple_dir = &""
	deny = &""
	evade = Vector2.ZERO
	evade_grapple = &""
	reset_pressed = false
	help_pressed = false
	demo_pressed = false
	_prev_buttons = 0
	_flick_armed = true
	_flick_x = 0.0


func rumble(weak: float, strong: float, duration: float) -> void:
	if not connected():
		return
	Input.start_joy_vibration(device, clampf(weak, 0.0, 1.0), clampf(strong, 0.0, 1.0), duration)
