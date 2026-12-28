class_name InputSetup
## Registers every InputMap action of the game in code (layout independent).
##
## Keyboard bindings use `physical_keycode`, so they stay on the same physical keys on
## QWERTY, QWERTZ, AZERTY, ... Gamepads are handled by PadInput, not by the InputMap.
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
	&"strike_superman": [KEY_P],
	&"strike_elbow": [KEY_H],
	&"strike_front_kick": [KEY_B],
	&"strike_spin_kick": [KEY_COMMA],
	&"body_level": [KEY_Q],
	&"block": [KEY_SPACE],
	&"evade": [KEY_C],
	# Phase 5 grappling (edge-triggered commands).
	&"grapple_clinch": [KEY_E],
	&"grapple_takedown": [KEY_F],
	&"grapple_advance": [KEY_G],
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
	&"p2_evade": [KEY_KP_ADD],
	&"p2_body_level": [KEY_KP_PERIOD],
	&"p2_grapple_clinch": [KEY_KP_DIVIDE],
	&"p2_grapple_takedown": [KEY_KP_MULTIPLY],
	&"p2_grapple_advance": [KEY_KP_SUBTRACT],
}

## Global / debug bindings.
const GLOBAL_KEYS := {
	&"reset_fight": [KEY_R],
	&"toggle_perf": [KEY_F3, KEY_QUOTELEFT],
	&"toggle_help": [KEY_F1],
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

	# Gamepads are not in the InputMap: PadInput reads each device directly (per-player
	# DualShock 4 layout, no double bindings with the keyboard actions).


static func _add_key(action: StringName, k: int) -> void:
	if k == KEY_NONE or not InputMap.has_action(action):
		return
	var ev := InputEventKey.new()
	ev.physical_keycode = k as Key
	InputMap.action_add_event(action, ev)
