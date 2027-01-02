extends TestCase
## Game integration: menu signals, results scheduling, FightStats, FightAudio, finish names
## and first-press-wins grapple keys, all through the real Game node.
##
## Game's menu callbacks use get_tree().paused, and the test runner works before the root
## enters the tree, so the checks (run_checks below) run once in a child Godot process
## (tests/game_wiring_driver.gd) whose root is in the tree. Each check prints
## `WIRING <section> PASS|FAIL <label> <detail>`; the test_ methods assert their section.

const DT := 1.0 / 60.0

static var _lines: PackedStringArray = []
static var _errors: PackedStringArray = []
static var _ran := false


static func _run_driver() -> void:
	if _ran:
		return
	_ran = true
	var out: Array = []
	var args := PackedStringArray(["--headless", "--path", ProjectSettings.globalize_path("res://"),
			"--script", "res://tests/game_wiring_driver.gd"])
	OS.execute(OS.get_executable_path(), args, out, true)
	var text := "\n".join(PackedStringArray(out))
	for line in text.split("\n"):
		var l := line.strip_edges()
		if l.begins_with("WIRING"):
			_lines.append(l)
		elif l.begins_with("SCRIPT ERROR") or l.begins_with("ERROR:"):
			_errors.append(l)


func _section(name: String, min_checks: int) -> void:
	_run_driver()
	var n := 0
	for l in _lines:
		var parts := l.split(" ", false, 3)
		if parts.size() < 3 or parts[0] != "WIRING" or parts[1] != name:
			continue
		n += 1
		if parts[2] != "PASS":
			fail("%s: %s" % [name, parts[3] if parts.size() > 3 else "?"])
	assert_ge(n, min_checks, "%s: checks ran (driver output %d lines)" % [name, _lines.size()])


func test_driver_runs_without_script_errors() -> void:
	_run_driver()
	assert_true(_lines.has("WIRING_DONE"), "driver finished")
	for e in _errors:
		fail("driver: " + e)
	_section("setup", 2)


func test_menu_fight_requested() -> void:
	_section("fight", 9)


func test_menu_pause_resume() -> void:
	_section("pause", 3)


func test_menu_rematch_resets() -> void:
	_section("rematch", 6)


func test_menu_main_menu_returns_to_demo() -> void:
	_section("main_menu", 5)


func test_results_menu_and_stats_after_ko() -> void:
	_section("results", 12)


func test_stats_record_and_sample() -> void:
	_section("stats", 2)


func test_audio_gets_combat_events() -> void:
	_section("audio", 2)


func test_grapple_strike_ko_finish() -> void:
	_section("grapple_ko", 7)


func test_first_grapple_press_wins() -> void:
	_section("keys", 2)


func test_rounds_bell_break_and_decision() -> void:
	_section("rounds", 31)


# ------------------------------------------------------------------ checks (child process)

static func _check(section: String, label: String, ok: bool, detail: String = "") -> void:
	print("WIRING %s %s %s %s" % [section, "PASS" if ok else "FAIL", label, detail])


static func _steps(g: Game, n: int) -> void:
	for i in n:
		g._physics_process(DT)


static func run_checks(tree: SceneTree) -> void:
	var g := Game.new()
	tree.root.add_child(g)  # root is in the tree here: _ready runs (menu, audio, fighters)
	_check("setup", "menu_built_by_ready", g.menu != null)
	if g.menu == null:
		return
	_check("setup", "menu_starts_over_the_demo_with_hud_hidden",
			g.ai_red != null and not g.hud.visible and g.menu.current == &"title",
			"ai_red %s hud %s screen %s" % [g.ai_red != null, g.hud.visible, g.menu.current])
	# Finish the async sound synthesis now, so on_combat_event really plays.
	g.audio.wait_until_ready()
	_check("audio", "audio_ready_after_synthesis", g.audio.is_ready())

	_menu_signals(tree, g)
	_fight_and_results(g)
	_grapple_finishes(g)
	_grapple_keys(g)
	_rounds(g)
	_pause_and_rematch(tree, g)
	_main_menu(tree, g)

	Engine.time_scale = 1.0
	tree.paused = false
	tree.root.remove_child(g)
	g.free()


static func _menu_signals(tree: SceneTree, g: Game) -> void:
	tree.paused = true
	g.menu.fight_requested.emit(&"wrestler", &"striker", &"p2", AIStyles.Level.HARD)
	_check("fight", "fighters_set", g.red_id == &"wrestler" and g.blue_id == &"striker",
			"%s / %s" % [g.red_id, g.blue_id])
	_check("fight", "fighter_defs_match", g.red.def == FighterAttributes.ARCHETYPES[&"wrestler"] \
			and g.blue.def == FighterAttributes.ARCHETYPES[&"striker"])
	_check("fight", "p2_manual", g.p2_manual)
	_check("fight", "ai_level", g.ai_level == AIStyles.Level.HARD, str(g.ai_level))
	_check("fight", "demo_left", g.ai_red == null)
	_check("fight", "unpaused", not tree.paused)
	_check("fight", "hud_shown", g.hud.visible)

	g.menu.fight_requested.emit(&"striker", &"wrestler", &"ai", -1)
	_check("fight", "ai_control_clears_p2_manual", not g.p2_manual)
	_check("fight", "level_-1_keeps_the_level", g.ai_level == AIStyles.Level.HARD, str(g.ai_level))


## A real KO through _physics_process: red has no input but queued strikes, blue is manual
## and idle (no keys pressed in the child process).
static func _fight_and_results(g: Game) -> void:
	g.menu.fight_requested.emit(&"striker", &"wrestler", &"p2", AIStyles.Level.NORMAL)
	var red := g.red
	var blue := g.blue
	red.movement.reset(-0.45, 0.0, PI / 2.0)
	blue.movement.reset(0.45, 0.0, -PI / 2.0)
	_steps(g, 5)
	var audio0 := g.audio.play_count
	var landed0: int = g.stats.red.landed
	red.commands.strike = &"jab"
	_steps(g, 40)
	_check("stats", "landed_jab_counted", g.stats.red.landed > landed0,
			"landed %d -> %d, hits %d" % [landed0, g.stats.red.landed, g.combat_stats.hits])
	_check("stats", "thrown_counted_via_sample", g.stats.red.thrown >= 1, "thrown %d" % g.stats.red.thrown)
	_check("audio", "hit_started_sounds", g.audio.play_count > audio0,
			"play_count %d -> %d (last %s)" % [audio0, g.audio.play_count, g.audio.last_sound])

	blue.health.head = 2.0
	red.commands.strike = &"cross"
	_steps(g, 40)
	_check("results", "ko_ends_the_fight", g.combat.fight_over and g.combat.winner == 0 and g.combat.method == &"ko",
			"over %s winner %d method %s" % [g.combat.fight_over, g.combat.winner, g.combat.method])
	_check("results", "finish_name_from_the_strike", g._finish == String(StrikeData.STRIKES[&"cross"].name), g._finish)
	_check("results", "slow_motion_started", g._slowmo_start_us >= 0 and Engine.time_scale < 1.0,
			"time scale %.2f" % Engine.time_scale)
	_check("results", "no_results_menu_before_the_banner", g._results_menu_us < 0)
	g._result_at_us = Time.get_ticks_usec() - 1
	g._update_slowmo()
	_check("results", "results_menu_scheduled", g._results_menu_us >= 0 and g._demo_rematch_us < 0,
			"results_us %d demo_us %d" % [g._results_menu_us, g._demo_rematch_us])
	g._results_menu_us = Time.get_ticks_usec() - 1
	g._update_slowmo()
	var st: Dictionary = g.menu._last_stats
	_check("results", "results_screen_open", g.menu.current == &"results", str(g.menu.current))
	_check("results", "stats_winner", st.get("winner", -9) == 0, str(st.get("winner")))
	_check("results", "stats_method", st.get("method", &"") == &"ko", str(st.get("method")))
	_check("results", "stats_finish", st.get("finish", "") == g._finish, str(st.get("finish")))
	_check("results", "stats_ids", st.get("red_id") == &"striker" and st.get("blue_id") == &"wrestler")
	_check("results", "stats_landed", int(st.get("red", {}).get("landed", 0)) >= 2, str(st.get("red")))
	_check("results", "results_menu_fires_once", g._results_menu_us < 0)


static func _ev(type: StringName, attacker: int, strike: StringName) -> CombatEvent:
	var e := CombatEvent.new()
	e.type = type
	e.attacker = attacker
	e.strike = strike
	e.zone = &"head"
	e.damage = 9.0
	return e


static func _grapple_finishes(g: Game) -> void:
	g.reset_fight()
	var a0 := g.audio.play_count
	g._on_combat_event(_ev(&"hit", 0, &"g_punch"))
	var worn := Array(g.blue.marks.wear).max() as float
	_check("grapple_ko", "a_hit_marks_the_defender_only", worn > 0.0 and Array(g.red.marks.wear).max() == 0.0, "%.2f" % worn)
	g._on_combat_event(_ev(&"ko", 0, &"g_punch"))
	_check("grapple_ko", "the_ko_event_of_a_hit_marks_nothing_more", Array(g.blue.marks.wear).max() == worn)
	_check("grapple_ko", "ground_and_pound_ko_finish", g._finish == "Ground and pound", g._finish)
	_check("grapple_ko", "slow_motion_and_camera_finish", g._slowmo_start_us >= 0 and g.camera._finish_kind == &"ko",
			"cam %s" % g.camera._finish_kind)
	_check("grapple_ko", "audio_played_for_grapple_events", g.audio.play_count > a0)
	g.reset_fight()
	_check("grapple_ko", "a_new_fight_starts_without_marks", Array(g.blue.marks.wear).max() == 0.0)
	g._on_combat_event(_ev(&"ko", 1, &"knee"))
	_check("grapple_ko", "clinch_knee_ko_finish", g._finish == "Knee in the clinch", g._finish)
	g.reset_fight()
	g._on_combat_event(_ev(&"tko", 0, &"g_elbow"))
	_check("grapple_ko", "tko_finish", g._finish == "Referee stoppage", g._finish)
	g.reset_fight()
	g._on_combat_event(_ev(&"submission", 0, &"rnc"))
	_check("grapple_ko", "submission_finish", g._finish == "Rear-naked choke", g._finish)
	g.reset_fight()
	g._on_combat_event(_ev(&"standup", -1, &""))  # no attacker: must not crash
	_check("grapple_ko", "attacker_-1_event_ok", true)
	g.reset_fight()
	_check("grapple_ko", "reset_clears_the_finish_slowmo", g._slowmo_start_us < 0 and Engine.time_scale == 1.0)


static func _action(name: StringName) -> InputEventAction:
	var ev := InputEventAction.new()
	ev.action = name
	ev.pressed = true
	return ev


static func _grapple_keys(g: Game) -> void:
	g.red.commands.grapple = &""
	g._unhandled_input(_action(&"grapple_clinch"))
	g._unhandled_input(_action(&"grapple_takedown"))
	_check("keys", "first_grapple_press_wins_red", g.red.commands.grapple == &"clinch", str(g.red.commands.grapple))
	g.p2_manual = true
	g.blue.commands.grapple = &""
	g._unhandled_input(_action(&"p2_grapple_takedown"))
	g._unhandled_input(_action(&"p2_grapple_advance"))
	_check("keys", "first_grapple_press_wins_blue", g.blue.commands.grapple == &"takedown", str(g.blue.commands.grapple))
	g.red.commands.grapple = &""
	g.blue.commands.grapple = &""


static func _press(g: Game, k: Key) -> void:
	var ev := InputEventKey.new()
	ev.keycode = k
	ev.physical_keycode = k
	ev.pressed = true
	g._unhandled_input(ev)


## Steps up to the round event `what` (FightManager.event); false if it does not come.
static func _until(g: Game, what: StringName, limit: float) -> bool:
	for i in int(limit / DT):
		g._physics_process(DT)
		if g.rounds.event == what:
			return true
	return false


static func _plays_to_the_end(g: Game) -> bool:
	while not g.rounds.last_round():
		if not _until(g, FightManager.BREAK, 8.0):
			return false
		_steps(g, 90)
		_press(g, KEY_ENTER)
		if not _until(g, FightManager.ROUND, 1.0):
			return false
	return _until(g, &"decision", 8.0)


## The time of the result strip has come, then the time of the results screen.
static func _result(g: Game) -> void:
	g._result_at_us = Time.get_ticks_usec() - 1
	g._update_slowmo()


static func _results_screen(g: Game) -> Dictionary:
	g._results_menu_us = Time.get_ticks_usec() - 1
	g._update_slowmo()
	return g.menu._last_stats


## Two fighters nobody controls, rounds of 2 s.
static func _rounds(g: Game) -> void:
	var r := g.rounds
	var chosen := g.menu.settings.fight()
	g.menu.settings.set_fight(Vector2i(5, 5))
	g.hud.visible = false  # as on the title
	g.menu.fight_requested.emit(&"striker", &"wrestler", &"p2", -1)
	_check("rounds", "length_from_the_menu", r.round_seconds == 300.0, str(r.round_seconds))
	_check("rounds", "number_from_the_menu", r.rounds == 5, str(r.rounds))
	g.menu.settings.set_fight(chosen)
	g._round_seconds = 2.0
	g.reset_fight()
	_check("rounds", "length_from_the_command_line", r.round_seconds == 2.0, str(r.round_seconds))
	_check("rounds", "round_1_announced", g.banner._callout_title.text == "ROUND 1", g.banner._callout_title.text)
	_steps(g, 70)
	g._process(DT)
	_check("rounds", "round_and_clock_in_the_hud",
			g.hud._round_label.text == "ROUND 1" and g.hud._clock_label.text == "0:01",
			"%s %s" % [g.hud._round_label.text, g.hud._clock_label.text])
	_check("rounds", "line_on_the_pause_screen", g._round_line() == "ROUND 1  ·  0:01", g._round_line())

	var sounds := g.audio.play_count
	_check("rounds", "the_bell_rings", _until(g, FightManager.BELL, 1.0) and absf(r.round_time - 2.0) < 1e-6, str(r.round_time))
	_check("rounds", "the_bell_sounds", g.audio.play_count > sounds, str(g.audio.last_sound))
	_check("rounds", "end_of_round_announced", g.banner._callout_title.text == "END OF ROUND 1", g.banner._callout_title.text)
	g.red.commands.strike = &"jab"
	g.red.commands.grapple = &"takedown"
	_steps(g, 2)
	_check("rounds", "no_action_after_the_bell", g.red.combat.strike == &"" and g.combat.grapple.action_of(0) == &"")

	_check("rounds", "break_follows", _until(g, FightManager.BREAK, 5.0))
	g._process(DT)
	_check("rounds", "break_panel", g.hud.is_break_visible() and g.hud._round_label.text == "BREAK", g.hud._round_label.text)
	_check("rounds", "both_in_their_corners", g.red.movement.x < -2.0 and g.blue.movement.x > 2.0,
			"%.1f %.1f" % [g.red.movement.x, g.blue.movement.x])
	_press(g, KEY_ENTER)
	_steps(g, 30)
	_check("rounds", "cannot_be_skipped_at_once", r.phase == FightManager.BREAK)
	_steps(g, 60)
	_press(g, KEY_SPACE)
	_steps(g, 30)
	_check("rounds", "the_guard_key_does_not_skip", r.phase == FightManager.BREAK)
	_press(g, KEY_ENTER)
	_check("rounds", "enter_starts_the_round", _until(g, FightManager.ROUND, 0.5) and r.round_no == 2, "round %d" % r.round_no)
	g._process(DT)
	_check("rounds", "panel_gone", not g.hud.is_break_visible())
	_check("rounds", "round_2_announced", g.banner._callout_title.text == "ROUND 2", g.banner._callout_title.text)
	_check("rounds", "clock_starts_again", g.hud._round_label.text == "ROUND 2" and g.hud._clock_label.text == "0:02",
			"%s %s" % [g.hud._round_label.text, g.hud._clock_label.text])
	_check("rounds", "fighters_free_again", g.combat.in_play and not g.red.combat.resting and not g.blue.combat.resting)

	# Red wins the second round, the others are even.
	r.card.current().add(Scorecard.STRIKING, 0, 40.0)
	_check("rounds", "to_the_decision", _plays_to_the_end(g), "%s round %d" % [r.phase, r.round_no])
	_check("rounds", "last_round_announced", r.round_no == 3 and r.last_round())
	_check("rounds", "red_wins_on_points", g.combat.fight_over and g.combat.winner == 0 and g.combat.method == &"decision",
			"winner %d %s" % [g.combat.winner, g.combat.method])
	_check("rounds", "nothing_shown_at_once", g._result_at_us > Time.get_ticks_usec() and not g.banner.is_result_visible())
	_result(g)
	_check("rounds", "result_strip", g.banner._result_method.text == "DECISION" and g.banner._result_detail.text \
			== "Unanimous decision  ·  30–29  ·  30–29  ·  30–29", g.banner._result_detail.text)
	var st := _results_screen(g)
	_check("rounds", "results_screen", g.menu.current == &"results" and g.menu._res_judges.visible, str(g.menu.current))
	_check("rounds", "results_verdict", st.get("verdict", "") == "Unanimous decision" and st.get("round", 0) == 3, str(st))
	_check("rounds", "results_judges", st.get("judges", []).size() == 3
			and st.judges[0] == [Vector2i(10, 10), Vector2i(10, 9), Vector2i(10, 10)], str(st.get("judges")))

	g.menu.rematch_requested.emit()
	g.menu.hide_all()
	_check("rounds", "rematch_starts_with_round_1", r.live() and r.round_no == 1 and r.card.scored_rounds() == 0)
	_check("rounds", "a_draw_has_no_winner", _plays_to_the_end(g) and g.combat.winner == -1, str(g.combat.winner))
	_result(g)
	_check("rounds", "draw_strip", g.banner._result_method.text == "DRAW" and g.banner._result_winner.text == "NO WINNER",
			g.banner._result_method.text)
	_check("rounds", "draw_verdict", _results_screen(g).get("verdict", "") == "Unanimous draw")
	g.menu.hide_all()

	# AI against AI: nobody is there to end the break.
	g.set_demo(true)
	g.reset_fight()
	_check("rounds", "demo_break", _until(g, FightManager.BREAK, 12.0) and not g.combat.fight_over)
	_check("rounds", "demo_goes_on_by_itself", _until(g, FightManager.ROUND, Game.DEMO_BREAK + 1.0) and r.round_no == 2)
	g.set_demo(false)
	g._round_seconds = 0.0
	g.reset_fight()
	_check("rounds", "default_rounds", r.rounds == chosen.x and r.round_seconds == chosen.y * 60.0, "%d x %s" % [r.rounds, r.round_seconds])


static func _pause_and_rematch(tree: SceneTree, g: Game) -> void:
	Engine.time_scale = 0.3
	g.menu.pause_requested.emit()
	_check("pause", "pauses_the_tree", tree.paused)
	_check("pause", "resets_the_time_scale", Engine.time_scale == 1.0, str(Engine.time_scale))
	g.menu.resume_requested.emit()
	_check("pause", "resume_unpauses", not tree.paused)

	g.stats.red.landed = 7
	g.blue.health.head = 10.0
	g._results_menu_us = 123
	var seed0 := g._fight_seed
	tree.paused = true
	g.hud.visible = false
	g.menu.rematch_requested.emit()
	_check("rematch", "new_fight_seed", g._fight_seed == seed0 + 1)
	_check("rematch", "stats_reset", g.stats.red.landed == 0)
	_check("rematch", "health_reset", g.blue.health.head == 100.0, str(g.blue.health.head))
	_check("rematch", "results_timer_cleared", g._results_menu_us < 0)
	_check("rematch", "unpaused_hud_shown", not tree.paused and g.hud.visible)
	_check("rematch", "combat_reset", not g.combat.fight_over and g.combat.winner == -1)


static func _main_menu(tree: SceneTree, g: Game) -> void:
	tree.paused = true
	g.hud.visible = true
	g.menu.main_menu_requested.emit()
	_check("main_menu", "back_to_the_demo", g.ai_red != null)
	_check("main_menu", "hud_hidden", not g.hud.visible)
	_check("main_menu", "no_bell_behind_the_title", g.rounds.round_seconds == Game.TITLE_ROUND, str(g.rounds.round_seconds))
	_check("main_menu", "unpaused", not tree.paused)
	# The demo's finish schedules a demo rematch, not the results menu.
	g._on_combat_event(_ev(&"ko", 0, &"cross"))
	g._result_at_us = Time.get_ticks_usec() - 1
	g._update_slowmo()
	_check("main_menu", "demo_finish_schedules_rematch_not_results",
			g._demo_rematch_us >= 0 and g._results_menu_us < 0)
