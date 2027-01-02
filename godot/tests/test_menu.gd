extends TestCase
## Phase 6 menus: signals, focus navigation (keyboard and PS4 pad), settings persistence.

const CFG := "user://test_menu_settings.cfg"


func _menu() -> MainMenu:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(CFG))
	# The test runner works before the root enters the tree, so the menu is tested off-tree:
	# MainMenu keeps its own logical focus and navigation for exactly this reason.
	var m := MainMenu.new(CFG)
	m.apply_saved_settings = false
	m.build()
	return m


func _done(m: MainMenu) -> void:
	m.hide_all()
	m.free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(CFG))


func _key(m: MainMenu, k: Key) -> void:
	var ev := InputEventKey.new()
	ev.keycode = k
	ev.physical_keycode = k
	ev.pressed = true
	m._input(ev)
	var up := ev.duplicate() as InputEventKey
	up.pressed = false
	m._input(up)


func _joy(m: MainMenu, button: JoyButton) -> void:
	var ev := InputEventJoypadButton.new()
	ev.button_index = button
	ev.pressed = true
	m._input(ev)
	var up := ev.duplicate() as InputEventJoypadButton
	up.pressed = false
	m._input(up)


func _focus(m: MainMenu) -> Control:
	return m.focused()


## Records emissions: name -> Array of argument arrays.
class Spy extends RefCounted:
	var calls := {}

	func watch(o: Object, sig: String, argc: int) -> void:
		match argc:
			0:
				o.connect(sig, func() -> void: _add(sig, []))
			1:
				o.connect(sig, func(a: Variant) -> void: _add(sig, [a]))
			4:
				o.connect(sig, func(a: Variant, b: Variant, c: Variant, d: Variant) -> void: _add(sig, [a, b, c, d]))

	func _add(sig: String, args: Array) -> void:
		if not calls.has(sig):
			calls[sig] = []
		calls[sig].append(args)

	func count(sig: String) -> int:
		return calls.get(sig, []).size()

	func last(sig: String) -> Array:
		return calls[sig].back() if count(sig) > 0 else []


func _spy(m: MainMenu) -> Spy:
	var s := Spy.new()
	for n: String in ["demo_requested", "rematch_requested", "resume_requested", "quit_requested",
			"pause_requested", "main_menu_requested"]:
		s.watch(m, n, 0)
	s.watch(m, "fight_requested", 4)
	s.watch(m, "quality_selected", 1)
	return s


func test_title_focus_and_keyboard_navigation() -> void:
	var m := _menu()
	m.show_title()
	assert_eq(m.current, &"title")
	assert_true(m.screen(&"title").visible, "title visible")
	assert_eq(_focus(m), m.title_button(&"fight"), "FIGHT focused first")
	_key(m, KEY_DOWN)
	assert_eq(_focus(m), m.title_button(&"demo"), "down -> AI VS AI")
	_key(m, KEY_DOWN)
	_key(m, KEY_DOWN)
	_key(m, KEY_DOWN)
	assert_eq(_focus(m), m.title_button(&"quit"), "down x4 -> QUIT")
	_key(m, KEY_DOWN)
	assert_eq(_focus(m), m.title_button(&"fight"), "wraps to FIGHT")
	_key(m, KEY_UP)
	assert_eq(_focus(m), m.title_button(&"quit"), "up wraps to QUIT")
	_done(m)


func test_pad_navigation_without_mouse() -> void:
	var m := _menu()
	var spy := _spy(m)
	m.show_title()
	_joy(m, JOY_BUTTON_DPAD_DOWN)
	assert_eq(_focus(m), m.title_button(&"demo"), "D-pad down")
	_joy(m, JOY_BUTTON_DPAD_UP)
	assert_eq(_focus(m), m.title_button(&"fight"), "D-pad up")
	# Left stick down (Godot's ui_down includes axis 1 +).
	var stick := InputEventJoypadMotion.new()
	stick.axis = JOY_AXIS_LEFT_Y
	stick.axis_value = 1.0
	m._input(stick)
	assert_eq(_focus(m), m.title_button(&"demo"), "left stick down")
	var rel := InputEventJoypadMotion.new()
	rel.axis = JOY_AXIS_LEFT_Y
	rel.axis_value = 0.0
	m._input(rel)
	_joy(m, JOY_BUTTON_DPAD_UP)
	# ✕ opens fighter select, ○ goes back.
	_joy(m, JOY_BUTTON_A)
	assert_eq(m.current, &"select", "cross -> fighter select")
	assert_eq(_focus(m), m.fighter_card(0, 0), "first red card focused")
	_joy(m, JOY_BUTTON_DPAD_RIGHT)
	assert_eq(_focus(m), m.fighter_card(0, 1), "right -> next red card")
	_joy(m, JOY_BUTTON_A)
	assert_eq(m.red_id, &"wrestler", "cross picks the red fighter")
	assert_eq(_focus(m), m.fighter_card(1, 0), "focus moves to blue's current pick (striker)")
	_joy(m, JOY_BUTTON_DPAD_RIGHT)
	_joy(m, JOY_BUTTON_DPAD_RIGHT)
	_joy(m, JOY_BUTTON_A)
	assert_eq(m.blue_id, &"bjj", "cross picks the blue fighter")
	assert_true(_focus(m) is MenuOption, "then the control row")
	_joy(m, JOY_BUTTON_DPAD_RIGHT)  # AI Normal -> AI Hard
	assert_eq(m.ai_level, 2, "right changes the AI level")
	_joy(m, JOY_BUTTON_DPAD_DOWN)
	assert_eq((_focus(m) as Button).text, "FIGHT", "down -> FIGHT")
	_joy(m, JOY_BUTTON_A)
	assert_eq(spy.count("fight_requested"), 1, "fight_requested")
	assert_eq(spy.last("fight_requested"), [&"wrestler", &"bjj", &"ai", 2])
	assert_false(m.is_open(), "menu hidden during the fight")
	assert_true(m.in_fight)
	# Options during the fight pauses; ○ resumes.
	_joy(m, JOY_BUTTON_START)
	assert_eq(m.current, &"pause", "options -> pause")
	assert_eq(spy.count("pause_requested"), 1)
	assert_eq(_focus(m), m.pause_button(&"resume"))
	_joy(m, JOY_BUTTON_B)
	assert_false(m.is_open(), "circle resumes")
	assert_eq(spy.count("resume_requested"), 1)
	_done(m)


## Somebody who only presses Enter gets into a fight against the default opponent.
func test_enter_alone_leads_into_the_fight() -> void:
	var m := _menu()
	var spy := _spy(m)
	m.show_title()
	for i in 4:
		_key(m, KEY_ENTER)
		assert_eq(spy.count("fight_requested"), 0, "press %d is still a choice" % (i + 1))
	assert_eq((_focus(m) as Button).text, "FIGHT", "red, blue, control, then FIGHT")
	_key(m, KEY_ENTER)
	assert_eq(spy.count("fight_requested"), 1)
	assert_eq(spy.last("fight_requested"), [&"striker", &"striker", &"ai", AIStyles.Level.NORMAL], "the level is untouched")
	_done(m)


func test_title_signals() -> void:
	var m := _menu()
	var spy := _spy(m)
	m.show_title()
	m.title_button(&"demo").pressed.emit()
	assert_eq(spy.count("demo_requested"), 1, "demo")
	assert_false(m.is_open())
	assert_true(m.in_fight, "demo can be paused")
	m.show_title()
	assert_false(m.in_fight)
	m.title_button(&"quit").pressed.emit()
	assert_eq(spy.count("quit_requested"), 1, "quit")
	_key(m, KEY_DOWN)
	_key(m, KEY_DOWN)
	_key(m, KEY_ENTER)
	assert_eq(m.current, &"settings")
	_key(m, KEY_ESCAPE)
	assert_eq(m.current, &"title", "Esc returns from settings")
	assert_eq(_focus(m), m.title_button(&"settings"), "focus restored on return")
	m.title_button(&"controls").pressed.emit()
	assert_eq(m.current, &"controls")
	_joy(m, JOY_BUTTON_B)
	assert_eq(m.current, &"title", "circle returns from controls")
	_key(m, KEY_ESCAPE)
	assert_eq(m.current, &"title", "Esc on the title does nothing")
	_done(m)


func test_select_p2_and_keyboard_fight() -> void:
	var m := _menu()
	var spy := _spy(m)
	m.show_select()
	m.select_corner(0, &"bjj")
	m.select_corner(1, &"striker")
	m.set_blue_control(3)
	assert_eq(m.blue_control, &"p2")
	var fight: Button = null
	for b: Node in m.screen(&"select").find_children("*", "Button", true, false):
		if (b as Button).text == "FIGHT":
			fight = b
	assert_true(fight != null, "FIGHT button")
	m._focus(fight)
	_key(m, KEY_ENTER)
	assert_eq(spy.last("fight_requested"), [&"bjj", &"striker", &"p2", -1], "P2 fight, level -1")
	# Esc on the select screen goes back to the title.
	m.show_select()
	_key(m, KEY_ESCAPE)
	assert_eq(m.current, &"title")
	_done(m)


func test_pause_menu_signals() -> void:
	var m := _menu()
	var spy := _spy(m)
	m.in_fight = true
	_key(m, KEY_ESCAPE)
	assert_eq(m.current, &"pause", "Esc in a fight opens the pause menu")
	assert_eq(spy.count("pause_requested"), 1)
	_key(m, KEY_DOWN)
	assert_eq(_focus(m), m.pause_button(&"rematch"))
	_key(m, KEY_ENTER)
	assert_eq(spy.count("rematch_requested"), 1, "rematch")
	assert_false(m.is_open())
	m.show_pause()
	m.pause_button(&"select").pressed.emit()
	assert_eq(m.current, &"select", "fighter select from pause")
	_key(m, KEY_ESCAPE)
	assert_eq(m.current, &"pause", "back returns to pause")
	m.pause_button(&"settings").pressed.emit()
	_key(m, KEY_ESCAPE)
	assert_eq(m.current, &"pause", "settings back -> pause")
	m.pause_button(&"main_menu").pressed.emit()
	assert_eq(spy.count("main_menu_requested"), 1)
	assert_eq(m.current, &"title")
	assert_false(m.in_fight)
	_key(m, KEY_ESCAPE)
	assert_eq(spy.count("pause_requested"), 1, "no pause from the title")
	m.show_pause()
	_key(m, KEY_ESCAPE)
	assert_eq(spy.count("resume_requested"), 1, "Esc resumes")
	_done(m)


func test_results_screen() -> void:
	var m := _menu()
	var spy := _spy(m)
	var stats := {
		"winner": 1, "method": &"submission", "finish": "Rear-naked choke", "round": 2, "time": 75.0,
		"red_id": &"striker", "blue_id": &"bjj",
		"red": {"thrown": 20, "landed": 10, "blocked": 4, "takedowns": 0, "knockdowns": 0},
		"blue": {"thrown": 10, "landed": 4, "blocked": 6, "takedowns": 2, "knockdowns": 1},
	}
	m.show_results(stats)
	assert_eq(m.current, &"results")
	assert_eq(_focus(m), m.result_button(&"rematch"))
	var texts := PackedStringArray()
	for l: Node in m.screen(&"results").find_children("*", "Label", true, false):
		texts.append((l as Label).text)
	assert_true(texts.has("SUBMISSION"), "method title")
	assert_true(texts.has("RAFAEL \"OCTOPUS\" LIMA WINS"), "full winner name like the banner: %s" % [texts])
	assert_true(texts.has("Submission  ·  Rear-naked choke  ·  Round 2  ·  1:15"), "detail line")
	assert_eq(MainMenu.StatsTable.text(stats.red, "accuracy"), "50%")
	assert_eq(MainMenu.StatsTable.text({}, "accuracy"), "—")
	_key(m, KEY_ESCAPE)
	assert_eq(m.current, &"results", "Esc does not leave the results")
	_key(m, KEY_RIGHT)
	assert_eq(_focus(m), m.result_button(&"select"))
	_key(m, KEY_RIGHT)
	_key(m, KEY_ENTER)
	assert_eq(spy.count("main_menu_requested"), 1, "MAIN MENU")
	m.show_results(stats)
	m.result_button(&"rematch").pressed.emit()
	assert_eq(spy.count("rematch_requested"), 1)
	_done(m)


func test_results_after_a_decision() -> void:
	var m := _menu()
	var stats := {
		"winner": 0, "method": &"decision", "finish": "Split decision  ·  29–28  ·  28–29  ·  29–28", "round": 3,
		"time": 180.0, "red_id": &"striker", "blue_id": &"wrestler", "verdict": "Split decision",
		"judges": [[Vector2i(10, 9), Vector2i(9, 10), Vector2i(10, 9)], [Vector2i(10, 9), Vector2i(9, 10), Vector2i(9, 10)],
			[Vector2i(10, 9), Vector2i(9, 10), Vector2i(10, 9)]],
		"red": {"control": 65.0, "submissions": 1}, "blue": {},
	}
	m.show_results(stats)
	assert_eq(m._res_method.text, "DECISION")
	assert_eq(m._res_winner.text, "MATEO \"VIPER\" REYES WINS")
	assert_eq(m._res_detail.text, "Split decision  ·  3 rounds", "the totals are on the judges' cards")
	assert_true(m._res_judges.visible, "scorecards")
	assert_eq(MainMenu.StatsTable.text(stats.red, "control"), "1:05")
	stats.winner = -1
	stats.verdict = "Majority draw"
	m.show_results(stats)
	assert_eq(m._res_method.text, "DRAW")
	assert_eq(m._res_winner.text, "NO WINNER")
	assert_eq(m._res_detail.text, "Majority draw  ·  3 rounds")
	m.show_results({"winner": 0, "method": &"ko", "finish": "Cross", "round": 2, "time": 41.0,
			"red_id": &"striker", "blue_id": &"wrestler"})
	assert_false(m._res_judges.visible, "no scorecards after a knockout")
	_done(m)


## ROUNDS in the select screen: left of BACK, changed with ← and →, kept for next time.
func test_rounds_option() -> void:
	var m := _menu()
	m.show_select()
	_key(m, KEY_DOWN)
	assert_eq((_focus(m) as Button).text, "BACK")
	_key(m, KEY_LEFT)
	assert_eq(_focus(m), m._opt_rounds)
	assert_eq(m.settings.fight(), Vector2i(FightManager.ROUNDS, 3), "three rounds of three minutes")
	var shown := [m._opt_rounds.value()]
	for k in 3:
		_key(m, KEY_RIGHT)
		shown.append(m._opt_rounds.value())
	assert_eq(shown, ["3 × 3 min", "3 × 5 min", "5 × 3 min", "5 × 5 min"])
	_key(m, KEY_LEFT)
	assert_eq(m.settings.fight(), Vector2i(5, 3))
	assert_eq(_focus(m), m._opt_rounds, "stays on the option")
	var t := MenuSettings.new(CFG)
	assert_true(t.load_settings(), "saved")
	assert_eq(t.fight(), Vector2i(5, 3))
	t.set_fight(Vector2i(4, 3))
	t.set_fight(Vector2i(5, 4))
	assert_eq(t.fight(), Vector2i(5, 3), "only 3 or 5 of either")
	# A file from before the choice of the number of rounds.
	var old := ConfigFile.new()
	old.set_value("fight", "round_minutes", 5)
	old.save(CFG)
	t = MenuSettings.new(CFG)
	t.load_settings()
	assert_eq(t.fight(), Vector2i(3, 5))
	_key(m, KEY_DOWN)
	assert_eq((_focus(m) as Button).text, "BACK", "up and down lead away from it")
	_key(m, KEY_LEFT)
	_key(m, KEY_UP)
	assert_eq(_focus(m), m.fighter_card(0, 0))
	_done(m)


func test_fight_stats_counts() -> void:
	var s := FightStats.new()
	var a := FighterCombatState.new(FighterAttributes.ARCHETYPES[&"striker"].attributes)
	var b := FighterCombatState.new(FighterAttributes.ARCHETYPES[&"wrestler"].attributes)
	s.sample(a, b)
	a.strike = &"jab"
	a.elapsed = 0.01
	s.sample(a, b)
	a.elapsed = 0.1
	s.sample(a, b)                 # same jab continues
	a.elapsed = 0.0
	s.sample(a, b)                 # restarted: a second jab
	a.strike = &"cross"
	a.elapsed = 0.02
	s.sample(a, b)
	assert_eq(s.red.thrown, 3, "three strikes thrown")
	assert_eq(s.blue.thrown, 0)
	var e := CombatEvent.new()
	e.attacker = 0
	e.type = &"hit"
	s.record(e)
	e.type = &"blocked"
	s.record(e)
	e.type = &"knockdown"
	s.record(e)
	e.attacker = 1
	e.type = &"takedown"
	s.record(e)
	e.type = &"choke"
	s.record(e)
	var g := GrappleSystem.new()
	g.state = &"mount"
	g.top = 0
	s.sample_control(0.5, g)
	g.in_play = false  # after the bell
	s.sample_control(0.5, g)
	assert_eq(s.blue.submissions, 1)
	assert_near(s.red.control, 0.5, 1e-6, "time on top, only in the round")
	assert_eq(s.red.landed, 1)
	assert_eq(s.blue.blocked, 1, "blue blocked red's strike")
	assert_eq(s.red.knockdowns, 1)
	assert_eq(s.blue.takedowns, 1)
	var d := s.to_dict(0, &"ko", "Cross", 61.0, &"striker", &"wrestler")
	for k: String in ["winner", "method", "finish", "round", "time", "red_id", "blue_id", "red", "blue"]:
		assert_true(d.has(k), k)
	for k: String in FightStats.KEYS:
		assert_true((d.red as Dictionary).has(k), "red." + k)


func test_settings_persist() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(CFG))
	var bus := AudioServer.get_bus_index(&"Master")
	var old_db := AudioServer.get_bus_volume_db(bus)
	var s := MenuSettings.new(CFG)
	assert_false(s.load_settings(), "no file yet")
	s.set_fullscreen(true)
	s.set_vsync(false)
	s.set_master_volume(0.4)
	assert_near(AudioServer.get_bus_volume_db(bus), linear_to_db(0.4), 0.01, "Master bus in dB")
	assert_eq(s.save_settings(), OK)
	var t := MenuSettings.new(CFG)
	assert_true(t.load_settings(), "file read")
	assert_true(t.fullscreen)
	assert_false(t.vsync)
	assert_near(t.master_volume, 0.4, 1e-5)
	assert_eq(MenuSettings.volume_db(0.0), MenuSettings.SILENT_DB, "0 % = silent")
	AudioServer.set_bus_volume_db(bus, old_db)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(CFG))


func test_settings_screen_saves_changes() -> void:
	var m := _menu()
	var bus := AudioServer.get_bus_index(&"Master")
	var old_db := AudioServer.get_bus_volume_db(bus)
	m.show_title()
	var v0 := m.settings.vsync
	m.title_button(&"settings").pressed.emit()
	assert_true(_focus(m) is MenuOption, "quality row focused")
	_key(m, KEY_DOWN)
	_key(m, KEY_DOWN)
	_key(m, KEY_RIGHT)   # VSync toggles (two items, wraps)
	_key(m, KEY_DOWN)
	_key(m, KEY_LEFT)    # volume 100 % -> 90 %
	_key(m, KEY_LEFT)    # -> 80 %
	_joy(m, JOY_BUTTON_DPAD_LEFT)  # -> 70 %
	assert_near(m.settings.master_volume, 0.7, 1e-4, "volume stepped down")
	var t := MenuSettings.new(CFG)
	assert_true(t.load_settings(), "saved to the menu config")
	assert_eq(t.vsync, not v0, "vsync saved")
	assert_near(t.master_volume, 0.7, 1e-4, "volume saved")
	_key(m, KEY_DOWN)
	assert_eq((_focus(m) as Button).text, "BACK")
	AudioServer.set_bus_volume_db(bus, old_db)
	_done(m)


func test_menu_hides_the_hud_under_full_screens() -> void:
	var m := _menu()
	var hud := CanvasLayer.new()
	m.hud = hud
	m.show_pause()
	assert_true(hud.visible, "HUD under the pause overlay")
	m.pause_button(&"select").pressed.emit()
	assert_false(hud.visible, "select hides the HUD")
	_key(m, KEY_ESCAPE)
	assert_true(hud.visible, "back on the pause screen")
	m.pause_button(&"settings").pressed.emit()
	assert_false(hud.visible, "settings hides the HUD")
	_key(m, KEY_ESCAPE)
	m.show_results({"winner": 0, "method": &"ko"})
	assert_true(hud.visible, "HUD under the results")
	m.result_button(&"select").pressed.emit()
	assert_false(hud.visible, "select from the results hides the HUD plates")
	m.title_button(&"fight")  # unchanged API
	(m.screen(&"select").find_children("*", "Button", true, false).filter(
		func(b: Node) -> bool: return (b as Button).text == "FIGHT")[0] as Button).pressed.emit()
	assert_true(hud.visible, "fight starts: HUD back")
	m.show_title()
	assert_false(hud.visible, "title hides the HUD")
	_done(m)
	hud.free()


func test_hud_debug_ui_and_clear_events() -> void:
	var h := Hud.new()
	h._ready()
	assert_true(h.is_help_visible() and h.is_settings_bar_visible() and h.perf_overlay.visible,
		"debug UI on by default (--nomenu / --smoke / --benchmark / --demo)")
	h.set_debug_ui(false)
	assert_false(h.is_help_visible(), "help hidden")
	assert_false(h.is_settings_bar_visible(), "dropdown bar hidden")
	assert_false(h.perf_overlay.visible, "perf overlay off")
	h.toggle_perf()
	assert_true(h.perf_overlay.visible, "F3 still toggles the perf overlay")
	var e := CombatEvent.new()
	e.type = &"hit"
	e.attacker = 0
	e.strike = &"jab"
	e.damage = 4.0
	h.show_combat_event(e, &"red")
	e.type = &"sprawl"
	e.strike = &""
	h.show_combat_event(e, &"blue")
	assert_gt(h.active_popup_count(), 0, "popups showing")
	h.clear_events()
	assert_eq(h.active_popup_count(), 0, "all popups cleared")
	h.free()


func test_banner_layout_and_hint() -> void:
	var b := FightBanner.new()
	b._ready()
	b.show_result(&"ko", "Mateo \"Viper\" Reyes", FightBanner.RED, "Head kick", 61.0)
	assert_eq(b._result_winner.text, "MATEO \"VIPER\" REYES WINS", "same full name as the results screen")
	assert_eq(b._result_hint.text, "Press R for a rematch")
	b.result_hint = ""
	assert_false(b._result_hint.visible, "hint hidden when the menu follows")
	b.free()
