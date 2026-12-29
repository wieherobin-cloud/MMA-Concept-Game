class_name MainMenu
extends CanvasLayer
## Phase 6 menu flow: title, fighter select, settings, controls, pause and results.
## Built in code once in `_ready()` (same look as the Hud: Bahnschrift, dark panels, red /
## blue corner accents). Every screen works with mouse, keyboard and a PS4 pad alone:
##   move      arrows / D-pad / left stick (Godot's ui_* actions + explicit focus neighbours)
##   confirm   Enter / Space / ✕ (JOY_BUTTON_A)        back   Esc / ○ (JOY_BUTTON_B)
##   pause     Esc / Options (JOY_BUTTON_START) while `in_fight` and no screen is shown
## Mouse hover moves the focus, so there is only ever one highlighted control.
##
## Pausing: this layer runs with PROCESS_MODE_ALWAYS. The menu never touches the tree's
## pause state itself; Game does: `get_tree().paused = true` on `pause_requested`, and
## `false` on resume / rematch / fight / main menu (see ARCHITECTURE wiring notes in the
## Phase 6 report). Nodes of the fight keep PROCESS_MODE_INHERIT so they stop.
##
## Screens: &"title", &"select", &"settings", &"controls", &"pause", &"results".
## Sub-screens (select from pause, settings, controls) are pushed on a stack; back pops.

signal fight_requested(red_id: StringName, blue_id: StringName, blue_control: StringName, ai_level: int)
signal demo_requested
signal rematch_requested
signal resume_requested
signal quit_requested
## Esc / Options during a fight: the menu already shows the pause screen; Game pauses the tree.
signal pause_requested
## MAIN MENU in the pause or results screen: Game ends the fight (and unpauses).
signal main_menu_requested
## Graphics quality picked in settings (already applied through the GameSettings autoload).
signal quality_selected(q: int)

const FIGHTER_IDS: Array[StringName] = [&"striker", &"wrestler", &"bjj"]
const CONTROL_ITEMS: PackedStringArray = ["AI · Easy", "AI · Normal", "AI · Hard", "Player 2"]
const QUALITY_ITEMS: PackedStringArray = ["Low", "Medium", "High", "Ultra"]
## One line per GameSettings quality preset (shown under the QUALITY row).
const QUALITY_NOTES: PackedStringArray = [
	"FSR upscaling from 77 %, FXAA, no ambient occlusion. For older GPUs.",
	"Native resolution, MSAA 2x, SSAO, light volumetric haze.",
	"MSAA 2x + TAA, SSAO + SSIL, filtered volumetric fog. Default.",
	"MSAA 4x + TAA, SDFGI bounce light, reflections, full 11k crowd.",
]
const FADE_S := 0.2
const SLIDE_PX := 26.0

## Controls page. Each row: [action, key spec] (spec: `[Key]` keycap, `{x}` pad glyph).
## Built from the Hud help texts (HELP_RED / HELP_BLUE / HELP_PAD) and InputSetup / PadInput.
const CONTROLS_P1: Array = [
	["MOVE", "[W][A][S][D]"], ["MOVE FAST", "hold [Shift]"],
	["JAB / CROSS", "[J]  [K]"], ["LEAD / REAR HOOK", "[U]  [I]"], ["UPPERCUT", "[O]"],
	["LEG / BODY / HEAD KICK", "[N]  [M]  [L]"],
	["ELBOW / SUPERMAN", "[H]  [P]"], ["FRONT / SPINNING KICK", "[B]  [,]"],
	["BLOCK", "hold [Space]"], ["BODY SHOTS", "hold [Q]"], ["HEAD MOVEMENT", "[C] + direction"],
	["CLINCH", "[E]"], ["TAKEDOWN / SPRAWL", "[F]"],
	["GROUND: PASS / ESCAPE / HANDS", "[G]   side: + [A] [D]"], ["GROUND: BLOCK HIS MOVE", "hold [Space] + direction"],
]
const CONTROLS_P2: Array = [
	["MOVE", "[↑][←][↓][→]"], ["MOVE FAST", "hold [R Ctrl]"],
	["JAB / CROSS", "Num [1]  [2]"], ["LEAD / REAR HOOK", "Num [4]  [5]"], ["UPPERCUT", "Num [6]"],
	["LEG / BODY / HEAD KICK", "Num [7]  [8]  [9]"],
	["ELBOW / SUPERMAN", "[R Ctrl] + Num [1]  [2]"], ["FRONT / SPINNING KICK", "[R Ctrl] + Num [7]  [8]"],
	["BLOCK", "hold Num [0]"], ["BODY SHOTS", "hold Num [.]"], ["HEAD MOVEMENT", "Num [+] + direction"],
	["CLINCH", "Num [/]"], ["TAKEDOWN / SPRAWL", "Num [*]"],
	["GROUND: PASS / ESCAPE / HANDS", "Num [-]   side: + [←] [→]"], ["GROUND: BLOCK HIS MOVE", "hold Num [0] + direction"],
]
const CONTROLS_PAD: Array = [
	["MOVE", "[L-STICK]"], ["MOVE FAST", "hold [R1]"],
	["JAB / CROSS", "{sq}  {tri}"], ["LEAD / REAR HOOK", "[L1] + {sq}  {tri}"], ["UPPERCUT", "[L1] + {x}"],
	["LEG / BODY / HEAD KICK", "{x}  {o}  [L1] + {o}"],
	["ELBOW / SUPERMAN", "[R1] + {sq}  {tri}"], ["FRONT / SPINNING KICK", "[R1] + {x}  {o}"],
	["BLOCK", "hold [R2]"], ["BODY SHOTS", "hold [L2]"],
	["DUCK / LEAN BACK", "[R-STICK] flick ← →"], ["SLIP", "hold [R2] + [R-STICK] flick"],
	["CLINCH", "[R-STICK] flick ↑"], ["TAKEDOWN / SPRAWL", "[R-STICK] flick ↓"],
	["GROUND: PASS / ESCAPE / HANDS", "[R-STICK] flick ← →"], ["GROUND: BLOCK HIS MOVE", "hold [R2] + [R-STICK]"],
]
const CONTROLS_GENERAL: Array = [
	["PAUSE", "[Esc]   [OPTIONS]"], ["HELP OVERLAY", "[F1]   [TOUCHPAD]"],
	["AI VS AI", "[F2]   [SHARE]"], ["RESET FIGHT", "[R]"], ["PERFORMANCE", "[F3]"],
]

var style: MenuStyle
var settings: MenuSettings
## Apply the saved display / audio settings in _ready (off in previews and tests).
var apply_saved_settings := true
## True while a fight (or demo) runs: Esc / Options then open the pause menu.
var in_fight := false
var current: StringName = &""
## Optional fight HUD: hidden while title / select / settings / controls are open, shown
## under the pause and results overlays and when the menu closes (Game sets it).
var hud: CanvasLayer

var red_id: StringName = &"striker"
var blue_id: StringName = &"striker"
var blue_control: StringName = &"ai"
var ai_level := 1

var _root: Control
var _screens: Dictionary = {}       ## name -> Control
var _bodies: Dictionary = {}        ## name -> Control (slides in)
var _default_focus: Dictionary = {} ## name -> Control
var _last_focus: Dictionary = {}    ## name -> Control
var _stack: Array[StringName] = []
var _last_input_mouse := false
var _focused: Control = null
## Real mouse movement since the current screen opened: only then does hover take the focus
## (a resting cursor must not steal it from the pad when a screen appears under it).
var _mouse_moved := false
var _built := false
var _stick_held: Dictionary = {}
var _repeat_action: StringName = &""
var _repeat_t := 0.0

var _title_buttons: Dictionary = {}  ## id -> Button
var _pause_buttons: Dictionary = {}
var _result_buttons: Dictionary = {}
var _cards: Array = [[], []]         ## [red cards, blue cards] (Buttons)
var _card_styles: Array = [[], []]   ## per card: [normal, selected]
var _corner_name: Array[Label] = []
var _corner_sub: Array[Label] = []
var _corner_chart: Array[AttributeChart] = []
var _corner_ctrl_tag: Array[Label] = []
var _control_option: MenuOption
var _fight_button: Button
var _opt_rounds: MenuOption
var _select_back: Button
var _opt_quality: MenuOption
var _quality_note: Label
var _title_stripe: Array[ColorRect] = []
var _opt_window: MenuOption
var _opt_vsync: MenuOption
var _opt_volume: MenuOption
var _settings_back: Button
var _controls_back: Button
var _pause_info: Label

var _res_panel_style: StyleBoxFlat
var _res_method: Label
var _res_winner: Label
var _res_detail: Label
var _res_judges: JudgesRow
var _res_table: StatsTable
var _last_stats: Dictionary = {}


## Results stat rows: mirrored bars, red value left, blue value right.
class StatsTable extends Control:
	const ROWS: Array = [["thrown", "STRIKES THROWN"], ["landed", "STRIKES LANDED"],
		["accuracy", "ACCURACY"], ["blocked", "STRIKES BLOCKED"], ["knockdowns", "KNOCKDOWNS"],
		["takedowns", "TAKEDOWNS"], ["control", "CONTROL TIME"], ["submissions", "SUBMISSION TRIES"]]
	const ROW_H := 40.0
	var red := {}
	var blue := {}
	var font: Font
	var font_caps: Font
	var reveal := 1.0  ## 0..1, bars grow in

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		custom_minimum_size = Vector2(900, ROW_H * ROWS.size())

	static func value(d: Dictionary, key: String) -> float:
		if key == "accuracy":
			var t := float(d.get("thrown", 0))
			return 0.0 if t <= 0.0 else 100.0 * float(d.get("landed", 0)) / t
		return float(d.get(key, 0))

	static func text(d: Dictionary, key: String) -> String:
		if key == "accuracy":
			return "%d%%" % roundi(value(d, key)) if float(d.get("thrown", 0)) > 0.0 else "—"
		if key == "control":
			return "%d:%02d" % [int(value(d, key)) / 60, int(value(d, key)) % 60]
		return str(int(value(d, key)))

	func _draw() -> void:
		if font == null:
			return
		var cx := size.x * 0.5
		var half := size.x * 0.5 - 130.0
		for i in ROWS.size():
			var key: String = ROWS[i][0]
			var y := i * ROW_H
			var a := value(red, key)
			var b := value(blue, key)
			var m := maxf(a, b)
			var fa := 0.0 if m <= 0.0 else a / m
			var fb := 0.0 if m <= 0.0 else b / m
			if key == "accuracy":
				fa = a / 100.0
				fb = b / 100.0
			var bar_y := y + 26.0
			draw_rect(Rect2(cx - half, bar_y, half - 4.0, 6.0), Color(1, 1, 1, 0.06))
			draw_rect(Rect2(cx + 4.0, bar_y, half - 4.0, 6.0), Color(1, 1, 1, 0.06))
			var wa := (half - 4.0) * fa * reveal
			var wb := (half - 4.0) * fb * reveal
			var lead_a := a > b
			var lead_b := b > a
			draw_rect(Rect2(cx - 4.0 - wa, bar_y, wa, 6.0), MenuStyle.RED if lead_a or a == b else MenuStyle.RED.darkened(0.35))
			draw_rect(Rect2(cx + 4.0, bar_y, wb, 6.0), MenuStyle.BLUE if lead_b or a == b else MenuStyle.BLUE.darkened(0.35))
			draw_string(font_caps, Vector2(0, y + 20), String(ROWS[i][1]), HORIZONTAL_ALIGNMENT_CENTER, size.x, 13, Color(1, 1, 1, 0.55))
			draw_string(font, Vector2(0, y + 33), text(red, key), HORIZONTAL_ALIGNMENT_LEFT, 110, 28, Color.WHITE if lead_a else Color(1, 1, 1, 0.75))
			draw_string(font, Vector2(size.x - 110, y + 33), text(blue, key), HORIZONTAL_ALIGNMENT_RIGHT, 110, 28, Color.WHITE if lead_b else Color(1, 1, 1, 0.75))


func _init(settings_path: String = MenuSettings.PATH) -> void:
	settings = MenuSettings.new(settings_path)


func _ready() -> void:
	build()


## Builds every screen once (called by _ready; tests call it directly off-tree).
func build() -> void:
	if _built:
		return
	_built = true
	layer = 20
	process_mode = Node.PROCESS_MODE_ALWAYS
	style = MenuStyle.new()
	settings.read_current(get_window() if is_inside_tree() else null)
	settings.load_settings()
	if apply_saved_settings and is_inside_tree():
		settings.apply_saved(get_window())
	_root = Control.new()
	_root.name = "MenuRoot"
	_root.theme = style.theme
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_root)
	_build_title()
	_build_select()
	_build_settings()
	_build_controls()
	_build_pause()
	_build_results()
	_link_all()
	for s: Control in _screens.values():
		s.visible = false


# ------------------------------------------------------------------------------ public API

func show_title() -> void:
	in_fight = false
	_stack = [&"title"]
	_switch(&"title")


func show_select() -> void:
	_stack = [&"title", &"select"]
	_switch(&"select")


## Pause screen; `info` is an optional line under PAUSED (e.g. "ROUND 1 · 1:42").
func show_pause(info: String = "") -> void:
	in_fight = true
	set_pause_info(info)
	_stack = [&"pause"]
	_switch(&"pause", _pause_buttons[&"resume"])


## The line under PAUSED, "" hides it (Game answers pause_requested with it).
func set_pause_info(info: String) -> void:
	_pause_info.text = info
	_pause_info.visible = not info.is_empty()


## Results after a finish; keys documented in FightStats.
func show_results(stats: Dictionary) -> void:
	in_fight = false
	_last_stats = stats
	_fill_results(stats)
	_stack = [&"results"]
	_switch(&"results", _result_buttons[&"rematch"])


func hide_all() -> void:
	var f := _focus_owner()
	if f and f.is_inside_tree():
		f.release_focus()
	_focused = null
	_repeat_action = &""
	if hud and current != &"":
		hud.visible = true
	for s: Control in _screens.values():
		s.visible = false
	current = &""
	_stack.clear()


func is_open() -> bool:
	return current != &""


func screen(name: StringName) -> Control:
	return _screens.get(name)


func title_button(id: StringName) -> Button:
	return _title_buttons.get(id)


func pause_button(id: StringName) -> Button:
	return _pause_buttons.get(id)


func result_button(id: StringName) -> Button:
	return _result_buttons.get(id)


func fighter_card(corner: int, i: int) -> Button:
	return _cards[corner][i]


func select_corner(corner: int, id: StringName) -> void:
	if corner == 0:
		red_id = id
	else:
		blue_id = id
	_refresh_select()


## index into CONTROL_ITEMS: 0..2 = AI level, 3 = Player 2.
func set_blue_control(index: int) -> void:
	if index >= 3:
		blue_control = &"p2"
	else:
		blue_control = &"ai"
		ai_level = index
	if _control_option:
		_control_option.set_index(index)
	_refresh_select()


# ------------------------------------------------------------------------------ input
# The menu does its own focus navigation from the explicit focus neighbours: it gives
# keyboard, D-pad and left stick the same behaviour (stick with hysteresis and hold
# repeat), works while the tree is paused and is testable without a running viewport.
# `_focused` is the logical focus; in the tree it mirrors the Viewport focus (grab_focus,
# mouse hover).

const NAV_DIRS: Array[StringName] = [&"ui_up", &"ui_down", &"ui_left", &"ui_right"]
const STICK_ON := 0.55
const STICK_OFF := 0.3
const REPEAT_DELAY := 0.38
const REPEAT_RATE := 0.11


func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton or event is InputEventMouseMotion:
		_last_input_mouse = true
		if event is InputEventMouseButton or (event as InputEventMouseMotion).relative.length_squared() > 0.0:
			_mouse_moved = true
		return
	if not (event is InputEventKey or event is InputEventJoypadButton or event is InputEventJoypadMotion or event is InputEventAction):
		return
	if event.is_pressed() and not (event is InputEventJoypadMotion):
		_last_input_mouse = false
	if current == &"":
		if in_fight and event.is_pressed() and not event.is_echo() and _is_pause_event(event):
			show_pause()
			pause_requested.emit()
			_handled()
		return
	if handle_input(event):
		_handled()


## Menu reaction to one input event while a screen is open; true if it was used.
func handle_input(event: InputEvent) -> bool:
	if event is InputEventJoypadMotion:
		return _stick_nav(event as InputEventJoypadMotion)
	var jb := event as InputEventJoypadButton
	if jb:
		if not jb.pressed:
			if _repeat_action != &"" and event.is_action_released(_repeat_action):
				_repeat_action = &""
			return false
		match jb.button_index:
			JOY_BUTTON_A:
				_activate_focus()
				return true
			JOY_BUTTON_B:
				_back()
				return true
			JOY_BUTTON_START:
				if current == &"pause":
					_resume()
				else:
					_back()
				return true
		for d: StringName in NAV_DIRS:
			if event.is_action_pressed(d):
				_navigate(d)
				_repeat_action = d
				_repeat_t = REPEAT_DELAY
				return true
		return false
	if event.is_action_pressed(&"ui_cancel"):
		_back()
		return true
	if event.is_action_pressed(&"ui_accept"):
		_activate_focus()
		return true
	for d: StringName in NAV_DIRS:
		if event.is_action_pressed(d, true):  # keyboard: OS key repeat
			_navigate(d)
			return true
	return false


func _stick_nav(ev: InputEventJoypadMotion) -> bool:
	var used := false
	for d: StringName in NAV_DIRS:
		if not InputMap.event_is_action(ev, d):
			continue
		used = true
		var s := absf(ev.axis_value)
		var held: bool = _stick_held.get(d, false)
		if not held and s >= STICK_ON and signf(ev.axis_value) == _dir_sign(d):
			_stick_held[d] = true
			_navigate(d)
			_repeat_action = d
			_repeat_t = REPEAT_DELAY
		elif held and (s < STICK_OFF or signf(ev.axis_value) != _dir_sign(d)):
			_stick_held[d] = false
			if _repeat_action == d:
				_repeat_action = &""
	return used


static func _dir_sign(d: StringName) -> float:
	return -1.0 if d == &"ui_up" or d == &"ui_left" else 1.0


func _process(delta: float) -> void:
	if _repeat_action == &"" or current == &"":
		_repeat_action = &""
		return
	_repeat_t -= delta
	if _repeat_t <= 0.0:
		_repeat_t = REPEAT_RATE
		_navigate(_repeat_action)


func _handled() -> void:
	if is_inside_tree():
		get_viewport().set_input_as_handled()


static func _is_pause_event(event: InputEvent) -> bool:
	if event is InputEventJoypadButton:
		return (event as InputEventJoypadButton).button_index == JOY_BUTTON_START
	if event is InputEventKey:
		return (event as InputEventKey).keycode == KEY_ESCAPE or (event as InputEventKey).physical_keycode == KEY_ESCAPE
	return event.is_action(&"ui_cancel")


## The focused control of the open screen (null if none).
func focused() -> Control:
	return _focus_owner()


func _focus_owner() -> Control:
	if _focused != null and is_instance_valid(_focused) and _shown(_focused):
		return _focused
	return null


## True if `c` and all its ancestors up to the menu root are visible (works off-tree).
func _shown(c: Node) -> bool:
	var n := c
	while n != null and n != self:
		if n is CanvasItem and not (n as CanvasItem).visible:
			return false
		n = n.get_parent()
	return n == self


func _navigate(dir: StringName) -> void:
	var f := _focus_owner()
	if f == null:
		_focus(_last_focus.get(current, _default_focus.get(current)))
		return
	if f is MenuOption and (dir == &"ui_left" or dir == &"ui_right"):
		(f as MenuOption).step(-1 if dir == &"ui_left" else 1)
		return
	var path: NodePath
	match dir:
		&"ui_up":
			path = f.focus_neighbor_top
		&"ui_down":
			path = f.focus_neighbor_bottom
		&"ui_left":
			path = f.focus_neighbor_left
		_:
			path = f.focus_neighbor_right
	if path.is_empty():
		return
	var n := f.get_node_or_null(path) as Control
	if n != null and n != f and _shown(n):
		_focus(n)


func _activate_focus() -> void:
	var f := _focus_owner()
	if f == null:
		_focus(_last_focus.get(current, _default_focus.get(current)))
		return
	if f == _control_option:
		# Last choice before the fight (changed with ← / →): on to the FIGHT button, so that
		# somebody who only presses ✕ / Enter gets there.
		_press_flash(f)
		_focus(_fight_button)
	elif f is MenuOption:
		(f as MenuOption).step(1)
	elif f is BaseButton and not (f as BaseButton).disabled:
		_press_flash(f)
		(f as BaseButton).pressed.emit()


func _back() -> void:
	match current:
		&"pause":
			_resume()
		&"title", &"results", &"":
			pass
		&"select":
			# ○ on a blue card goes back to the red corner first.
			var f := _focus_owner()
			if f and _cards[1].has(f):
				_focus(_cards[0][FIGHTER_IDS.find(red_id)])
			else:
				_pop()
		_:
			_pop()


func _pop() -> void:
	if _stack.size() <= 1:
		return
	_stack.pop_back()
	_switch(_stack.back())


func _push(name: StringName) -> void:
	_stack.append(name)
	_switch(name, _default_focus.get(name))


func _resume() -> void:
	hide_all()
	in_fight = true
	resume_requested.emit()


func _start(sig: Signal, args: Array = []) -> void:
	hide_all()
	in_fight = true
	match args.size():
		0:
			sig.emit()
		4:
			sig.emit(args[0], args[1], args[2], args[3])


# ------------------------------------------------------------------------------ switching

## Shows `name`, hides the rest, restores (or sets) the focus and plays the entrance.
func _switch(name: StringName, focus: Control = null) -> void:
	var old := current
	if old != &"" and old != name:
		var f := _focus_owner()
		if f and _screens[old].is_ancestor_of(f):
			_last_focus[old] = f
	for k: StringName in _screens:
		_screens[k].visible = k == name
	current = name
	_mouse_moved = false
	if hud:
		hud.visible = name == &"pause" or name == &"results"
	if name == &"select":
		_refresh_select()
	elif name == &"settings":
		_refresh_settings()
	var target: Control = focus
	if target == null:
		target = _last_focus.get(name, _default_focus.get(name))
	_focus(target)
	_play_entrance(name)


func _focus(c: Control) -> void:
	if c == null or not _shown(c):
		return
	if is_inside_tree() and c.is_visible_in_tree():
		c.grab_focus()  # focus_entered (wired) sets _focused
		_focused = c
		return
	# Off-tree (headless tests): same signals as a real focus change.
	var old := _focus_owner()
	_focused = c
	if old != null and old != c:
		old.focus_exited.emit()
	if old != c:
		c.focus_entered.emit()


func _play_entrance(name: StringName) -> void:
	var s: Control = _screens[name]
	var body: Control = _bodies[name]
	if not is_inside_tree():
		s.modulate.a = 1.0
		body.position.y = 0.0
		return
	s.modulate.a = 0.0
	body.position.y = SLIDE_PX
	var tw := s.create_tween().set_parallel(true)
	tw.tween_property(s, ^"modulate:a", 1.0, FADE_S).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tw.tween_property(body, ^"position:y", 0.0, FADE_S * 1.6).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	if name == &"title":
		for k in _title_stripe.size():
			var r := _title_stripe[k]
			r.custom_minimum_size.x = 0.0
			tw.tween_property(r, ^"custom_minimum_size:x", 230.0, 0.45).set_delay(0.05 + 0.12 * k) \
				.set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
		var i := 0
		for b: Button in _title_buttons.values():
			b.modulate.a = 0.0
			tw.tween_property(b, ^"modulate:a", 1.0, 0.22).set_delay(0.08 + 0.05 * i)
			i += 1
	elif name == &"results" and _res_table:
		_res_table.reveal = 0.0
		tw.tween_method(_set_reveal, 0.0, 1.0, 0.7).set_delay(0.15).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


func _set_reveal(v: float) -> void:
	_res_table.reveal = v
	_res_table.queue_redraw()


func _press_flash(c: Control) -> void:
	if not c.is_inside_tree():
		return
	c.pivot_offset = c.size * 0.5
	c.scale = Vector2(0.97, 0.97)
	var tw := c.create_tween()
	tw.tween_property(c, ^"scale", Vector2.ONE, 0.14).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


# ------------------------------------------------------------------------------ building blocks

func _new_screen(name: StringName, dim: float, gradient: bool) -> Control:
	var s := Control.new()
	s.name = "Screen_" + String(name)
	s.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	s.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.add_child(s)
	if gradient:
		# Darker on the left where the text sits; the arena stays visible on the right.
		var g := Gradient.new()
		g.set_color(0, Color(0.02, 0.022, 0.03, 0.96))
		g.set_color(1, Color(0.02, 0.022, 0.03, dim))
		var gt := GradientTexture2D.new()
		gt.gradient = g
		gt.width = 256
		gt.height = 4
		gt.fill_from = Vector2(0.25, 0)
		gt.fill_to = Vector2(1, 0)
		var tr := TextureRect.new()
		tr.texture = gt
		tr.stretch_mode = TextureRect.STRETCH_SCALE
		tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tr.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		s.add_child(tr)
	else:
		var c := ColorRect.new()
		c.color = Color(0.01, 0.012, 0.018, dim)
		c.mouse_filter = Control.MOUSE_FILTER_IGNORE
		c.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		s.add_child(c)
	var body := Control.new()
	body.name = "Body"
	body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	s.add_child(body)
	_screens[name] = s
	_bodies[name] = body
	return body


## Screen header at the top left: caption + big condensed title.
func _header(body: Control, title: String, kicker: String) -> void:
	var v := MenuStyle.vbox(0)
	v.position = Vector2(150, 64)
	v.add_child(style.caption(kicker, MenuStyle.RED, 15))
	v.add_child(style.label(title, style.font_name, 76, MenuStyle.TEXT))
	body.add_child(v)


func _hints(body: Control, hints: Array, box: BoxContainer = null) -> void:
	var bar := style.hint_bar(hints)
	if box:
		# Overlay screens: inside the panel, so the HUD help under the dim never collides.
		bar.alignment = BoxContainer.ALIGNMENT_CENTER
		box.add_child(MenuStyle.spacer(0, 6))
		box.add_child(bar)
		return
	bar.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	bar.position = Vector2(150, -70)
	bar.grow_vertical = Control.GROW_DIRECTION_BEGIN
	body.add_child(bar)
	bar.anchor_top = 1.0
	bar.anchor_bottom = 1.0
	bar.offset_top = -72
	bar.offset_bottom = -44


func _button(text: String, width: float, height: float = 64.0, accent: Color = MenuStyle.RED) -> Button:
	var b := Button.new()
	b.text = text
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.custom_minimum_size = Vector2(width, height)
	b.focus_mode = Control.FOCUS_ALL
	_wire(b, accent)
	return b


## Focus accent bar (animated) and hover -> focus for any focusable control.
func _wire(c: Control, accent: Color) -> void:
	var bar := ColorRect.new()
	bar.name = "FocusAccent"
	bar.color = accent
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.anchor_bottom = 1.0
	bar.offset_right = 0.0
	bar.visible = false
	c.add_child(bar)
	c.mouse_entered.connect(func() -> void:
		if _mouse_moved and c.is_visible_in_tree() and not c.has_focus():
			c.grab_focus())
	c.focus_entered.connect(func() -> void:
		_focused = c
		bar.visible = true
		bar.offset_right = 0.0
		var tw := bar.create_tween()
		tw.tween_property(bar, ^"offset_right", 6.0, 0.12).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT))
	c.focus_exited.connect(func() -> void: bar.visible = false)


static func _link_v(list: Array, wrap: bool = true) -> void:
	var n := list.size()
	for i in n:
		var c: Control = list[i]
		var up: Control = list[(i - 1 + n) % n] if wrap or i > 0 else c
		var dn: Control = list[(i + 1) % n] if wrap or i < n - 1 else c
		c.focus_neighbor_top = c.get_path_to(up)
		c.focus_neighbor_bottom = c.get_path_to(dn)
		c.focus_neighbor_left = c.get_path_to(c)
		c.focus_neighbor_right = c.get_path_to(c)
		c.focus_previous = c.get_path_to(up)
		c.focus_next = c.get_path_to(dn)


static func _link_h(list: Array, wrap: bool = true) -> void:
	var n := list.size()
	for i in n:
		var c: Control = list[i]
		var l: Control = list[(i - 1 + n) % n] if wrap or i > 0 else c
		var r: Control = list[(i + 1) % n] if wrap or i < n - 1 else c
		c.focus_neighbor_left = c.get_path_to(l)
		c.focus_neighbor_right = c.get_path_to(r)
		c.focus_neighbor_top = c.get_path_to(c)
		c.focus_neighbor_bottom = c.get_path_to(c)
		c.focus_previous = c.get_path_to(l)
		c.focus_next = c.get_path_to(r)


static func _nb(c: Control, side: Side, to: Control) -> void:
	var p := c.get_path_to(to)
	match side:
		SIDE_TOP:
			c.focus_neighbor_top = p
		SIDE_BOTTOM:
			c.focus_neighbor_bottom = p
		SIDE_LEFT:
			c.focus_neighbor_left = p
		SIDE_RIGHT:
			c.focus_neighbor_right = p


func _link_all() -> void:
	_link_v(_title_buttons.values())
	var pb: Array = _pause_buttons.values()
	_link_v(pb)
	_link_h(_result_buttons.values())
	_link_v([_opt_quality, _opt_window, _opt_vsync, _opt_volume, _settings_back])
	# Settings rows: ←/→ change the value (MenuOption consumes them), keep the neighbours.
	_controls_back.focus_neighbor_top = _controls_back.get_path_to(_controls_back)
	_controls_back.focus_neighbor_bottom = _controls_back.get_path_to(_controls_back)
	_link_select()


func _link_select() -> void:
	var all: Array = _cards[0] + _cards[1]
	_link_h(all, false)
	var red_sel: Control = _cards[0][maxi(0, FIGHTER_IDS.find(red_id))]
	var blue_sel: Control = _cards[1][maxi(0, FIGHTER_IDS.find(blue_id))]
	for c: Control in _cards[0]:
		_nb(c, SIDE_BOTTOM, _select_back)
	for c: Control in _cards[1]:
		_nb(c, SIDE_BOTTOM, _control_option)
	_nb(_control_option, SIDE_TOP, blue_sel)
	_nb(_control_option, SIDE_BOTTOM, _fight_button)
	_control_option.focus_neighbor_left = _control_option.get_path_to(_control_option)
	_control_option.focus_neighbor_right = _control_option.get_path_to(_control_option)
	_nb(_fight_button, SIDE_TOP, _control_option)
	_nb(_fight_button, SIDE_BOTTOM, _fight_button)
	_nb(_fight_button, SIDE_LEFT, _select_back)
	_nb(_fight_button, SIDE_RIGHT, _fight_button)
	_nb(_select_back, SIDE_TOP, red_sel)
	_nb(_select_back, SIDE_BOTTOM, _select_back)
	_nb(_select_back, SIDE_LEFT, _opt_rounds)
	_nb(_select_back, SIDE_RIGHT, _fight_button)
	# The round length changes with ← / →, so up and down lead away from it.
	_nb(_opt_rounds, SIDE_TOP, red_sel)
	_nb(_opt_rounds, SIDE_BOTTOM, _select_back)
	_nb(_opt_rounds, SIDE_LEFT, _opt_rounds)
	_nb(_opt_rounds, SIDE_RIGHT, _opt_rounds)


# ------------------------------------------------------------------------------ title

func _build_title() -> void:
	var body := _new_screen(&"title", 0.25, true)
	var col := MenuStyle.vbox(0)
	col.position = Vector2(150, 150)
	body.add_child(col)
	col.add_child(style.caption("3D MIXED MARTIAL ARTS", MenuStyle.RED, 16))
	col.add_child(MenuStyle.spacer(0, 6))
	# The 250 px label carries a tall line box; clip it to the cap height so the stripe sits close.
	var t := style.label("MMA", style.font_name, 250, MenuStyle.TEXT)
	var tbox := Control.new()
	tbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tbox.custom_minimum_size = Vector2(470, 212)
	t.position = Vector2(-6, -4)
	tbox.add_child(t)
	col.add_child(tbox)
	var stripe := MenuStyle.hbox(0)
	for c: Color in [MenuStyle.RED, MenuStyle.BLUE]:
		var r := ColorRect.new()
		r.color = c
		r.custom_minimum_size = Vector2(230, 8)
		r.mouse_filter = Control.MOUSE_FILTER_IGNORE
		stripe.add_child(r)
		_title_stripe.append(r)
	col.add_child(stripe)
	col.add_child(MenuStyle.spacer(0, 10))
	var sub := style.label("CONCEPT", style.font_caps, 52, Color(1, 1, 1, 0.86))
	col.add_child(sub)
	col.add_child(MenuStyle.spacer(0, 56))
	var list := MenuStyle.vbox(10)
	col.add_child(list)
	for spec: Array in [[&"fight", "FIGHT"], [&"demo", "AI VS AI"], [&"settings", "SETTINGS"],
			[&"controls", "CONTROLS"], [&"quit", "QUIT"]]:
		var b := _button(spec[1], 460)
		b.name = "Title_" + String(spec[0])
		list.add_child(b)
		_title_buttons[spec[0]] = b
	_title_buttons[&"fight"].pressed.connect(func() -> void: _push(&"select"))
	_title_buttons[&"demo"].pressed.connect(func() -> void: _start(demo_requested))
	_title_buttons[&"settings"].pressed.connect(func() -> void: _push(&"settings"))
	_title_buttons[&"controls"].pressed.connect(func() -> void: _push(&"controls"))
	_title_buttons[&"quit"].pressed.connect(func() -> void: quit_requested.emit())
	_default_focus[&"title"] = _title_buttons[&"fight"]
	var ver := style.label("THREE FIGHTERS  ·  ONE CAGE", style.font_caps, 18, Color(1, 1, 1, 0.78))
	ver.add_theme_color_override(&"font_shadow_color", Color(0, 0, 0, 0.85))
	ver.add_theme_constant_override(&"shadow_offset_y", 2)
	ver.add_theme_constant_override(&"shadow_outline_size", 4)
	ver.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	ver.anchor_left = 1.0
	ver.anchor_top = 1.0
	ver.offset_left = -520
	ver.offset_right = -150
	ver.offset_top = -74
	ver.offset_bottom = -44
	ver.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	body.add_child(ver)
	_hints(body, [["{x}", "[Enter]", "SELECT"], ["[D-PAD]", "[↑][↓]", "MOVE"]])


# ------------------------------------------------------------------------------ fighter select

static func nickname(def: Dictionary) -> String:
	var n := String(def.get("name", ""))
	var q := n.find("\"")
	if q >= 0:
		var q2 := n.find("\"", q + 1)
		if q2 > q:
			return n.substr(q + 1, q2 - q - 1)
	var parts := n.split(" ")
	return parts[parts.size() - 1]


## 'Mateo "Viper" Reyes' -> 'Mateo Reyes'.
static func plain_name(def: Dictionary) -> String:
	var n := String(def.get("name", ""))
	var q := n.find("\"")
	if q >= 0:
		var q2 := n.find("\"", q + 1)
		if q2 > q:
			n = (n.substr(0, q) + n.substr(q2 + 1)).replace("  ", " ")
	return n.strip_edges()


func _build_select() -> void:
	var body := _new_screen(&"select", 0.55, true)
	_header(body, "FIGHTER SELECT", "PICK YOUR CORNERS")
	var row := MenuStyle.hbox(0)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.set_anchors_preset(Control.PRESET_TOP_WIDE)
	row.anchor_right = 1.0
	row.offset_top = 222
	row.offset_left = 110
	row.offset_right = -110
	body.add_child(row)
	for corner in 2:
		if corner == 1:
			var vs := style.label("VS", style.font_name, 84, Color(1, 1, 1, 0.9))
			vs.custom_minimum_size.x = 150
			vs.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			vs.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			row.add_child(vs)
		row.add_child(_build_corner(corner))
	var bottom := MenuStyle.hbox(16)
	bottom.alignment = BoxContainer.ALIGNMENT_END
	bottom.anchor_left = 1.0
	bottom.anchor_right = 1.0
	bottom.anchor_top = 1.0
	bottom.anchor_bottom = 1.0
	bottom.offset_left = -1220
	bottom.offset_right = -150
	bottom.offset_top = -100
	bottom.offset_bottom = -36
	bottom.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	body.add_child(bottom)
	var lengths := PackedStringArray()
	for m in MenuSettings.ROUND_MINUTES:
		lengths.append("%d min" % m)
	_opt_rounds = MenuOption.new().setup(style, "ROUND LENGTH", lengths, MenuSettings.ROUND_MINUTES.find(settings.round_minutes))
	_opt_rounds.custom_minimum_size = Vector2(440, 64)
	_wire(_opt_rounds, MenuStyle.TEXT_DIM)
	_opt_rounds.value_changed.connect(func(i: int) -> void:
		settings.set_round_minutes(MenuSettings.ROUND_MINUTES[i])
		settings.save_settings())
	bottom.add_child(_opt_rounds)
	_select_back = _button("BACK", 200, 64, MenuStyle.TEXT_DIM)
	_select_back.alignment = HORIZONTAL_ALIGNMENT_CENTER
	_select_back.pressed.connect(_pop)
	bottom.add_child(_select_back)
	_fight_button = _button("FIGHT", 340, 64, MenuStyle.GOLD)
	_fight_button.alignment = HORIZONTAL_ALIGNMENT_CENTER
	var fs := MenuStyle.flat(Color(0.62, 0.08, 0.12, 0.98), Color(1, 0.4, 0.4, 0.5), 1, 3)
	fs.content_margin_left = 26
	fs.content_margin_right = 26
	_fight_button.add_theme_stylebox_override(&"normal", fs)
	var fh := fs.duplicate() as StyleBoxFlat
	fh.bg_color = Color(0.75, 0.1, 0.15, 1.0)
	_fight_button.add_theme_stylebox_override(&"hover", fh)
	_fight_button.add_theme_font_size_override(&"font_size", 34)
	_fight_button.add_theme_color_override(&"font_color", Color.WHITE)
	_fight_button.pressed.connect(func() -> void:
		_start(fight_requested, [red_id, blue_id, blue_control, ai_level if blue_control == &"ai" else -1]))
	bottom.add_child(_fight_button)
	_default_focus[&"select"] = _cards[0][0]
	_hints(body, [["{x}", "[Enter]", "PICK"], ["{o}", "[Esc]", "BACK"], ["[D-PAD]", "[←][→]", "FIGHTER"]])


func _build_corner(corner: int) -> PanelContainer:
	var accent := MenuStyle.RED if corner == 0 else MenuStyle.BLUE
	var p := style.panel(accent, 26)
	p.custom_minimum_size.x = 760
	var v := MenuStyle.vbox(14)
	p.add_child(v)
	var top := MenuStyle.hbox(12)
	var cap := style.caption("RED CORNER" if corner == 0 else "BLUE CORNER", accent, 16)
	cap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(cap)
	var tag := style.label("PLAYER 1", style.font_caps, 14, MenuStyle.TEXT)
	top.add_child(tag)
	_corner_ctrl_tag.append(tag)
	v.add_child(top)

	var cards := MenuStyle.hbox(12)
	v.add_child(cards)
	for i in FIGHTER_IDS.size():
		var def: Dictionary = FighterAttributes.ARCHETYPES[FIGHTER_IDS[i]]
		var b := Button.new()
		b.name = "Card_%d_%s" % [corner, FIGHTER_IDS[i]]
		b.custom_minimum_size = Vector2(228, 112)
		b.focus_mode = Control.FOCUS_ALL
		var normal := MenuStyle.flat(Color(0.1, 0.105, 0.13, 0.95), Color(1, 1, 1, 0.1), 1, 4)
		var sel := MenuStyle.flat(accent.darkened(0.62), accent, 2, 4)
		sel.bg_color.a = 0.95
		b.add_theme_stylebox_override(&"normal", normal)
		b.add_theme_stylebox_override(&"hover", normal)
		b.add_theme_stylebox_override(&"pressed", sel)
		b.add_theme_stylebox_override(&"hover_pressed", sel)
		_card_styles[corner].append([normal, sel])
		var swatch := ColorRect.new()
		swatch.color = accent  # the shorts have the colour of the corner
		swatch.mouse_filter = Control.MOUSE_FILTER_IGNORE
		swatch.anchor_top = 1.0
		swatch.anchor_bottom = 1.0
		swatch.anchor_right = 1.0
		swatch.offset_top = -5
		swatch.offset_left = 2
		swatch.offset_right = -2
		swatch.offset_bottom = -2
		b.add_child(swatch)
		var inner := MenuStyle.vbox(0)
		inner.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		inner.offset_left = 20
		inner.offset_top = 14
		b.add_child(inner)
		inner.add_child(style.label(String(def.archetype).to_upper(), style.font_caps, 13, MenuStyle.TEXT_DIM))
		inner.add_child(style.label(nickname(def).to_upper(), style.font_name, 44, MenuStyle.TEXT))
		_wire(b, accent)
		var idx := i
		var c := corner
		b.pressed.connect(func() -> void: _on_card_pressed(c, idx))
		b.focus_entered.connect(func() -> void: _show_corner_fighter(c, FIGHTER_IDS[idx]))
		b.focus_exited.connect(func() -> void: _show_corner_fighter(c, red_id if c == 0 else blue_id))
		cards.add_child(b)
		_cards[corner].append(b)

	var name_l := style.label("", style.font_name, 50, MenuStyle.TEXT)
	v.add_child(MenuStyle.spacer(0, 2))
	v.add_child(name_l)
	_corner_name.append(name_l)
	var sub_l := style.label("", style.font_caps, 15, MenuStyle.TEXT_DIM)
	v.add_child(sub_l)
	_corner_sub.append(sub_l)
	var chart := AttributeChart.new()
	chart.color = accent
	chart.font = style.font_caps
	chart.font_value = style.font_name
	v.add_child(chart)
	_corner_chart.append(chart)
	if corner == 1:
		_control_option = MenuOption.new().setup(style, "CONTROLLED BY", CONTROL_ITEMS, 1)
		_control_option.custom_minimum_size = Vector2(0, 58)
		_wire(_control_option, accent)
		_control_option.value_changed.connect(func(i: int) -> void: set_blue_control(i))
		v.add_child(_control_option)
	else:
		# Same height as the blue control row, so both charts line up.
		var fixed := PanelContainer.new()
		var sb := MenuStyle.flat(Color(1, 1, 1, 0.025), Color(1, 1, 1, 0.06), 1, 3)
		sb.content_margin_left = 26
		sb.content_margin_right = 26
		fixed.add_theme_stylebox_override(&"panel", sb)
		fixed.custom_minimum_size = Vector2(0, 58)
		var h := MenuStyle.hbox(12)
		var l := style.label("CONTROLLED BY", style.font_caps, 17, MenuStyle.TEXT_DIM)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		h.add_child(l)
		var who := style.label("PLAYER 1", style.font_name, 26, MenuStyle.TEXT)
		who.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		h.add_child(who)
		fixed.add_child(h)
		v.add_child(fixed)
	return p


func _on_card_pressed(corner: int, i: int) -> void:
	select_corner(corner, FIGHTER_IDS[i])
	_press_flash(_cards[corner][i])
	if _last_input_mouse:
		return
	# Pad / keyboard: move on to the next decision.
	if corner == 0:
		_focus(_cards[1][FIGHTER_IDS.find(blue_id)])
	else:
		_focus(_control_option)


func _show_corner_fighter(corner: int, id: StringName) -> void:
	if corner >= _corner_name.size():
		return
	var def: Dictionary = FighterAttributes.ARCHETYPES[id]
	_corner_name[corner].text = String(def.name).to_upper()
	_corner_sub[corner].text = "%s  ·  PREFERS %.1f M  ·  TOTAL %d" % [String(def.archetype).to_upper(),
		float(def.preferred_range), roundi(FighterAttributes.attribute_total(def.attributes))]
	_corner_chart[corner].set_attributes(def.attributes, is_inside_tree() and _screens[&"select"].visible)


func _refresh_select() -> void:
	if _cards[0].is_empty():
		return
	for corner in 2:
		var sel_id := red_id if corner == 0 else blue_id
		for i in FIGHTER_IDS.size():
			var b: Button = _cards[corner][i]
			var st: Array = _card_styles[corner][i]
			var on := FIGHTER_IDS[i] == sel_id
			b.add_theme_stylebox_override(&"normal", st[1] if on else st[0])
			b.add_theme_stylebox_override(&"hover", st[1] if on else st[0])
		var f := _focus_owner()
		var shown := sel_id
		if f and _cards[corner].has(f):
			shown = FIGHTER_IDS[_cards[corner].find(f)]
		_show_corner_fighter(corner, shown)
	_corner_ctrl_tag[0].text = "PLAYER 1"
	_corner_ctrl_tag[1].text = "PLAYER 2" if blue_control == &"p2" else "AI · %s" % String(CONTROL_ITEMS[ai_level].split("· ")[1]).to_upper()
	if _control_option:
		_control_option.set_index(3 if blue_control == &"p2" else ai_level)
	_link_select()


# ------------------------------------------------------------------------------ settings

func _game_settings() -> Node:
	if not is_inside_tree():
		return null
	return get_tree().root.get_node_or_null(^"GameSettings")


func _build_settings() -> void:
	var body := _new_screen(&"settings", 0.55, true)
	_header(body, "SETTINGS", "OPTIONS")
	var p := style.panel(MenuStyle.RED, 30)
	p.position = Vector2(150, 240)
	p.custom_minimum_size.x = 800
	body.add_child(p)
	var v := MenuStyle.vbox(10)
	p.add_child(v)
	v.add_child(style.caption("GRAPHICS", MenuStyle.RED))
	_opt_quality = MenuOption.new().setup(style, "QUALITY", QUALITY_ITEMS, 2)
	_opt_quality.wrap = false
	v.add_child(_opt_quality)
	_quality_note = style.label("", style.font_reg, 15, MenuStyle.TEXT_DIM)
	_quality_note.custom_minimum_size.x = 0
	var qn := MarginContainer.new()
	qn.add_theme_constant_override(&"margin_left", 26)
	qn.mouse_filter = Control.MOUSE_FILTER_IGNORE
	qn.add_child(_quality_note)
	v.add_child(qn)
	v.add_child(MenuStyle.spacer(0, 8))
	v.add_child(style.caption("DISPLAY", MenuStyle.RED))
	_opt_window = MenuOption.new().setup(style, "WINDOW MODE", PackedStringArray(["Windowed", "Fullscreen"]), 0)
	v.add_child(_opt_window)
	_opt_vsync = MenuOption.new().setup(style, "VSYNC", PackedStringArray(["Off", "On"]), 1)
	v.add_child(_opt_vsync)
	v.add_child(MenuStyle.spacer(0, 8))
	v.add_child(style.caption("AUDIO", MenuStyle.RED))
	var vol_items := PackedStringArray()
	for i in 11:
		vol_items.append("%d%%" % (i * 10))
	_opt_volume = MenuOption.new().setup(style, "MASTER VOLUME", vol_items, 10, true)
	_opt_volume.wrap = false
	v.add_child(_opt_volume)
	for o: MenuOption in [_opt_quality, _opt_window, _opt_vsync, _opt_volume]:
		_wire(o, MenuStyle.RED)
	v.add_child(MenuStyle.spacer(0, 8))
	var note := style.label("Changes apply immediately and are saved.", style.font_reg, 15, MenuStyle.TEXT_FAINT)
	v.add_child(note)
	v.add_child(MenuStyle.spacer(0, 4))
	_settings_back = _button("BACK", 220, 58, MenuStyle.TEXT_DIM)
	_settings_back.alignment = HORIZONTAL_ALIGNMENT_CENTER
	_settings_back.pressed.connect(_pop)
	v.add_child(_settings_back)
	_opt_quality.value_changed.connect(func(i: int) -> void:
		var gs := _game_settings()
		if gs:
			gs.call(&"set_quality", i)
		_quality_note.text = QUALITY_NOTES[i]
		quality_selected.emit(i))
	_opt_window.value_changed.connect(func(i: int) -> void:
		settings.set_fullscreen(i == 1, get_window() if is_inside_tree() else null)
		settings.save_settings())
	_opt_vsync.value_changed.connect(func(i: int) -> void:
		settings.set_vsync(i == 1)
		settings.save_settings())
	_opt_volume.value_changed.connect(func(i: int) -> void:
		settings.set_master_volume(i * MenuSettings.VOLUME_STEP)
		_opt_volume.set_bar_level(settings.master_volume)
		settings.save_settings())
	_default_focus[&"settings"] = _opt_quality
	_hints(body, [["[D-PAD]", "[↑][↓]", "MOVE"], ["[←][→]", "CHANGE"], ["{o}", "[Esc]", "BACK"]])


func _refresh_settings() -> void:
	var gs := _game_settings()
	if gs:
		_opt_quality.set_index(int(gs.get(&"quality")))
	_quality_note.text = QUALITY_NOTES[_opt_quality.index]
	_opt_window.set_index(1 if settings.fullscreen else 0)
	_opt_vsync.set_index(1 if settings.vsync else 0)
	_opt_volume.set_index(roundi(settings.master_volume / MenuSettings.VOLUME_STEP))
	_opt_volume.set_bar_level(settings.master_volume)


# ------------------------------------------------------------------------------ controls

func _build_controls() -> void:
	var body := _new_screen(&"controls", 0.82, true)
	_header(body, "CONTROLS", "HOW TO FIGHT")
	var col := MenuStyle.vbox(22)
	col.position = Vector2(150, 226)
	body.add_child(col)
	var row := MenuStyle.hbox(22)
	col.add_child(row)
	row.add_child(_controls_panel("PLAYER 1  ·  KEYBOARD", MenuStyle.RED, CONTROLS_P1))
	row.add_child(_controls_panel("PLAYER 2  ·  NUMPAD", MenuStyle.BLUE, CONTROLS_P2))
	row.add_child(_controls_panel("PS4 CONTROLLER", Color(0.85, 0.85, 0.9), CONTROLS_PAD))
	var gen := style.panel(Color(0, 0, 0, 0), 22)
	col.add_child(gen)
	var gh := MenuStyle.hbox(44)
	gen.add_child(gh)
	for r: Array in CONTROLS_GENERAL:
		var item := MenuStyle.hbox(10)
		item.add_child(style.label(r[0], style.font_caps, 14, MenuStyle.TEXT_DIM))
		item.add_child(style.key_line(r[1], 16))
		gh.add_child(item)
	_controls_back = _button("BACK", 220, 58, MenuStyle.TEXT_DIM)
	_controls_back.alignment = HORIZONTAL_ALIGNMENT_CENTER
	_controls_back.anchor_left = 1.0
	_controls_back.anchor_right = 1.0
	_controls_back.anchor_top = 1.0
	_controls_back.anchor_bottom = 1.0
	_controls_back.offset_left = -370
	_controls_back.offset_right = -150
	_controls_back.offset_top = -100
	_controls_back.offset_bottom = -42
	_controls_back.pressed.connect(_pop)
	body.add_child(_controls_back)
	_default_focus[&"controls"] = _controls_back
	_hints(body, [["{o}", "[Esc]", "BACK"]])


func _controls_panel(title: String, accent: Color, rows: Array) -> PanelContainer:
	var p := style.panel(accent, 24)
	p.custom_minimum_size = Vector2(526, 0)
	var v := MenuStyle.vbox(9)
	p.add_child(v)
	v.add_child(style.caption(title, accent, 15))
	v.add_child(MenuStyle.spacer(0, 4))
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override(&"h_separation", 18)
	grid.add_theme_constant_override(&"v_separation", 14)
	grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(grid)
	for r: Array in rows:
		var l := style.label(r[0], style.font_caps, 14, MenuStyle.TEXT_DIM)
		l.custom_minimum_size.x = 214
		l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		grid.add_child(l)
		grid.add_child(style.key_line(r[1], 17))
	return p


# ------------------------------------------------------------------------------ pause

func _build_pause() -> void:
	var body := _new_screen(&"pause", 0.7, false)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body.add_child(center)
	var p := style.panel(MenuStyle.RED, 34)
	p.custom_minimum_size.x = 540
	center.add_child(p)
	var v := MenuStyle.vbox(10)
	p.add_child(v)
	v.add_child(style.caption("FIGHT ON HOLD", MenuStyle.RED, 15))
	v.add_child(style.label("PAUSED", style.font_name, 92, MenuStyle.TEXT))
	_pause_info = style.label("", style.font_caps, 15, MenuStyle.TEXT_DIM)
	_pause_info.visible = false
	v.add_child(_pause_info)
	v.add_child(MenuStyle.spacer(0, 10))
	for spec: Array in [[&"resume", "RESUME"], [&"rematch", "REMATCH"], [&"select", "FIGHTER SELECT"],
			[&"settings", "SETTINGS"], [&"controls", "CONTROLS"], [&"main_menu", "MAIN MENU"]]:
		var b := _button(spec[1], 472, 58)
		b.name = "Pause_" + String(spec[0])
		v.add_child(b)
		_pause_buttons[spec[0]] = b
	_pause_buttons[&"resume"].pressed.connect(_resume)
	_pause_buttons[&"rematch"].pressed.connect(func() -> void: _start(rematch_requested))
	_pause_buttons[&"select"].pressed.connect(func() -> void: _push(&"select"))
	_pause_buttons[&"settings"].pressed.connect(func() -> void: _push(&"settings"))
	_pause_buttons[&"controls"].pressed.connect(func() -> void: _push(&"controls"))
	_pause_buttons[&"main_menu"].pressed.connect(_to_main_menu)
	_default_focus[&"pause"] = _pause_buttons[&"resume"]
	_hints(body, [["{x}", "[Enter]", "SELECT"], ["{o}", "[OPTIONS]", "[Esc]", "RESUME"]], v)


func _to_main_menu() -> void:
	show_title()
	main_menu_requested.emit()


# ------------------------------------------------------------------------------ results

func _build_results() -> void:
	var body := _new_screen(&"results", 0.74, false)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body.add_child(center)
	var p := style.panel(MenuStyle.RED, 44)
	_res_panel_style = p.get_theme_stylebox(&"panel") as StyleBoxFlat
	p.custom_minimum_size.x = 1040
	center.add_child(p)
	var v := MenuStyle.vbox(4)
	p.add_child(v)
	_res_method = style.label("KO", style.font_name, 128, MenuStyle.GOLD)
	_res_method.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_res_method)
	_res_winner = style.label("", style.font_name, 52, MenuStyle.TEXT)
	_res_winner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_res_winner)
	_res_detail = style.label("", style.font_bold, 22, Color(1, 1, 1, 0.72))
	_res_detail.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_res_detail)
	_res_judges = JudgesRow.new()
	_res_judges.font = style.font_name
	_res_judges.font_caps = style.font_caps
	v.add_child(_res_judges)
	v.add_child(MenuStyle.spacer(0, 18))
	var names := MenuStyle.hbox(0)
	names.name = "Names"
	for corner in 2:
		var l := style.label("", style.font_name, 30, MenuStyle.RED if corner == 0 else MenuStyle.BLUE)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT if corner == 0 else HORIZONTAL_ALIGNMENT_RIGHT
		names.add_child(l)
		if corner == 0:
			var mid := style.label("FIGHT STATS", style.font_caps, 15, MenuStyle.TEXT_DIM)
			mid.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			names.add_child(mid)
	v.add_child(names)
	var line := ColorRect.new()
	line.color = Color(1, 1, 1, 0.1)
	line.custom_minimum_size = Vector2(0, 1)
	v.add_child(line)
	_res_table = StatsTable.new()
	_res_table.font = style.font_name
	_res_table.font_caps = style.font_caps
	v.add_child(_res_table)
	v.add_child(MenuStyle.spacer(0, 22))
	var btns := MenuStyle.hbox(14)
	btns.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_child(btns)
	for spec: Array in [[&"rematch", "REMATCH"], [&"select", "FIGHTER SELECT"], [&"main_menu", "MAIN MENU"]]:
		var b := _button(spec[1], 300, 62)
		b.alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.name = "Result_" + String(spec[0])
		btns.add_child(b)
		_result_buttons[spec[0]] = b
	_result_buttons[&"rematch"].pressed.connect(func() -> void: _start(rematch_requested))
	_result_buttons[&"select"].pressed.connect(func() -> void: _push(&"select"))
	_result_buttons[&"main_menu"].pressed.connect(_to_main_menu)
	_default_focus[&"results"] = _result_buttons[&"rematch"]
	_hints(body, [["{x}", "[Enter]", "SELECT"], ["[D-PAD]", "[←][→]", "MOVE"]], v)


func _fill_results(stats: Dictionary) -> void:
	var rid: StringName = stats.get("red_id", red_id)
	var bid: StringName = stats.get("blue_id", blue_id)
	var rdef: Dictionary = FighterAttributes.ARCHETYPES.get(rid, {})
	var bdef: Dictionary = FighterAttributes.for_corner(bid, &"blue", rid) if FighterAttributes.ARCHETYPES.has(bid) else {}
	# Full names with nickname, like the FightBanner result line.
	var rname: String = stats.get("red_name", String(rdef.get("name", "Red")))
	var bname: String = stats.get("blue_name", String(bdef.get("name", "Blue")))
	var winner := int(stats.get("winner", -1))
	var method: StringName = StringName(stats.get("method", &""))
	var judged := method == &"decision"
	_res_method.text = "DRAW" if method == &"" or (judged and winner < 0) else FightBanner.method_title(method)
	_res_method.add_theme_font_size_override(&"font_size", 128 if _res_method.text.length() <= 4 else 100)
	var accent := MenuStyle.RED if winner == 0 else (MenuStyle.BLUE if winner == 1 else MenuStyle.GOLD)
	_res_panel_style.border_color = accent
	_res_winner.text = ("%s WINS" % (rname if winner == 0 else bname).to_upper()) if winner >= 0 else "NO WINNER"
	_res_winner.add_theme_color_override(&"font_color", MenuStyle.TEXT)
	var t := float(stats.get("time", 0.0))
	var parts: PackedStringArray = []
	_res_judges.show_cards(stats.get("judges", []))
	if judged:  # the judges' cards below say the rest
		parts.append(String(stats.get("verdict", "Decision")))
		parts.append("%d rounds" % int(stats.get("round", 1)))
	else:
		if method != &"":
			parts.append(FightBanner.method_text(method))
		var finish := String(stats.get("finish", ""))
		if not finish.is_empty():
			parts.append(finish)
		parts.append("Round %d" % int(stats.get("round", 1)))
		parts.append("%d:%02d" % [int(t) / 60, int(t) % 60])
	_res_detail.text = "  ·  ".join(parts)
	var names := _res_table.get_parent().get_node(^"Names")
	var font_size := 30
	for n: String in [rname, bname]:
		font_size = mini(font_size, Hud.fit_font_size(style.font_name, n.to_upper(), 30, 390.0))
	for corner in 2:
		var l := names.get_child(corner * 2) as Label
		l.text = (rname if corner == 0 else bname).to_upper()
		l.add_theme_font_size_override(&"font_size", font_size)
	_res_table.red = stats.get("red", {})
	_res_table.blue = stats.get("blue", {})
	_res_table.queue_redraw()
