class_name InputSetup
## Registers every InputMap action of the game in code (layout independent).
##
## Keyboard bindings use `physical_keycode`, so they stay on the same physical keys on
## QWERTY, QWERTZ, AZERTY, ... The player (red corner) also gets gamepad bindings.
## `register_actions()` is idempotent: existing actions are erased and rebuilt.

const DEADZONE := 0.2

## Player (red corner) keyboard bindings: action -> physical keys.
const PLAYER_KEYS := {
	&"move_up": [KEY_W],
	&"move_down": [KEY_S],
	&"move_left": [KEY_A],
	&"move_right": [KEY_D],
	&"move_fast": [KEY_SHIFT],
	&"strike_jab": [KEY_J],
	&"strike_cross": [KEY_K],
	&"strike_lead_hook": [KEY_U],
	&"strike_rear_hook": [KEY_I],
	&"strike_uppercut": [KEY_O],
	&"strike_leg_kick": [KEY_N],
	&"strike_body_kick": [KEY_M],
	&"strike_head_kick": [KEY_L],
	&"body_level": [KEY_Q],
	&"block": [KEY_SPACE],
}

## Debug opponent (blue corner) keyboard bindings.
const P2_KEYS := {
	&"p2_move_up": [KEY_UP],
	&"p2_move_down": [KEY_DOWN],
	&"p2_move_left": [KEY_LEFT],
	&"p2_move_right": [KEY_RIGHT],
	&"p2_strike_jab": [KEY_KP_1],
	&"p2_strike_cross": [KEY_KP_2],
	&"p2_strike_lead_hook": [KEY_KP_4],
	&"p2_strike_rear_hook": [KEY_KP_5],
	&"p2_strike_uppercut": [KEY_KP_6],
	&"p2_strike_leg_kick": [KEY_KP_7],
	&"p2_strike_body_kick": [KEY_KP_8],
	&"p2_strike_head_kick": [KEY_KP_9],
	&"p2_block": [KEY_KP_0],
	&"p2_body_level": [KEY_KP_PERIOD],
}

## Global / debug bindings.
const GLOBAL_KEYS := {
	&"reset_fight": [KEY_R],
	&"toggle_perf": [KEY_F3, KEY_QUOTELEFT],
	&"toggle_help": [KEY_F1],
}

## Player gamepad buttons (Xbox layout names).
const PAD_BUTTONS := {
	&"strike_jab": JOY_BUTTON_X,
	&"strike_cross": JOY_BUTTON_Y,
	&"strike_lead_hook": JOY_BUTTON_A,
	&"strike_rear_hook": JOY_BUTTON_B,
	&"strike_uppercut": JOY_BUTTON_DPAD_UP,
	&"strike_leg_kick": JOY_BUTTON_DPAD_DOWN,
	&"strike_body_kick": JOY_BUTTON_DPAD_LEFT,
	&"strike_head_kick": JOY_BUTTON_DPAD_RIGHT,
	&"block": JOY_BUTTON_RIGHT_SHOULDER,
	&"body_level": JOY_BUTTON_LEFT_SHOULDER,
	&"reset_fight": JOY_BUTTON_BACK,
}


## All action names this class registers (handy for tests).
static func action_names() -> Array[StringName]:
	var out: Array[StringName] = []
	for d: Dictionary in [PLAYER_KEYS, P2_KEYS, GLOBAL_KEYS]:
		for a: StringName in d:
			out.append(a)
	out.append(&"p2_move_fast")
	return out


static func register_actions() -> void:
	for a: StringName in action_names():
		if InputMap.has_action(a):
			InputMap.erase_action(a)
		InputMap.add_action(a, DEADZONE)

	for d: Dictionary in [PLAYER_KEYS, P2_KEYS, GLOBAL_KEYS]:
		for a: StringName in d:
			for k: int in d[a]:
				_add_key(a, k)

	# Right Ctrl only for the opponent's fast movement (left Ctrl stays free).
	var rctrl := InputEventKey.new()
	rctrl.physical_keycode = KEY_CTRL
	rctrl.location = KEY_LOCATION_RIGHT
	InputMap.action_add_event(&"p2_move_fast", rctrl)

	# Gamepad (player): left stick, face buttons / d-pad strikes, shoulders, right trigger.
	_add_axis(&"move_left", JOY_AXIS_LEFT_X, -1.0)
	_add_axis(&"move_right", JOY_AXIS_LEFT_X, 1.0)
	_add_axis(&"move_up", JOY_AXIS_LEFT_Y, -1.0)
	_add_axis(&"move_down", JOY_AXIS_LEFT_Y, 1.0)
	_add_axis(&"move_fast", JOY_AXIS_TRIGGER_RIGHT, 1.0)
	for a: StringName in PAD_BUTTONS:
		var jb := InputEventJoypadButton.new()
		jb.button_index = PAD_BUTTONS[a] as JoyButton
		jb.device = -1
		InputMap.action_add_event(a, jb)


static func _add_key(action: StringName, k: int) -> void:
	if k == KEY_NONE or not InputMap.has_action(action):
		return
	var ev := InputEventKey.new()
	ev.physical_keycode = k as Key
	InputMap.action_add_event(action, ev)


static func _add_axis(action: StringName, axis: JoyAxis, dir: float) -> void:
	var ev := InputEventJoypadMotion.new()
	ev.axis = axis
	ev.axis_value = dir
	ev.device = -1
	InputMap.action_add_event(action, ev)
