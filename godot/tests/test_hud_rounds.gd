extends TestCase
## Round and clock in the HUD, the dark around the cuts, the break panel, callouts and the
## result strip after a decision. How the game drives them: test_game_wiring.gd ("rounds").


## What the HUD reads of a fighter.
class Corner extends RefCounted:
	var health := HealthZones.new()
	var stamina := 100.0


func _hud() -> Hud:
	var h := Hud.new()  # off-tree, see test_hud_grapple.gd
	h._ready()
	return h


func _badge(h: Hud) -> String:
	return "%s %s" % [h._round_label.text, h._clock_label.text]


func test_round_and_clock() -> void:
	var h := _hud()
	var f := FightManager.new()
	h.update_round(f)
	assert_eq(_badge(h), "ROUND 1 3:00")
	f.round_time = 19.2
	h.update_round(f)
	assert_eq(_badge(h), "ROUND 1 2:41")
	assert_eq(h._clock_label.get_theme_color(&"font_color"), Hud.TEXT)
	f.round_no = 2
	f.round_time = f.round_seconds - 8.5
	h.update_round(f)
	assert_eq(_badge(h), "ROUND 2 0:09")
	assert_eq(h._clock_label.get_theme_color(&"font_color"), Hud.CLOCK_HOT_COLOR, "the last seconds stand out")
	f.phase = FightManager.BREAK
	h.update_round(f)
	assert_eq(_badge(h), "BREAK 1:00")
	assert_eq(h._clock_label.get_theme_color(&"font_color"), Hud.TEXT)
	assert_eq(h._clock_label.modulate.a, 1.0)
	f.round_seconds = 300.0
	f.reset()
	h.update_round(f)
	assert_eq(_badge(h), "ROUND 1 5:00", "five-minute rounds")
	h.free()


func test_only_the_cuts_are_dark() -> void:
	var h := _hud()
	var f := FightManager.new()
	f.round_time = 0.0
	h.update_round(f)
	assert_false(h._fade.visible, "the fight starts in the light")
	f.phase = FightManager.BREAK
	f.break_time = 0.0
	h.update_round(f)
	assert_true(h._fade.visible and h._fade.modulate.a > 0.95, "cut to the corners")
	f.break_time = 5.0
	h.update_round(f)
	assert_false(h._fade.visible)
	f.break_time = f.break_seconds
	h.update_round(f)
	assert_true(h._fade.visible and h._fade.modulate.a > 0.95, "cut back to the marks")
	f.phase = FightManager.ROUND
	f.round_no = 2
	f.round_time = 1.0
	h.update_round(f)
	assert_false(h._fade.visible)
	h.free()


func test_break_panel() -> void:
	var h := _hud()
	var f := FightManager.new()
	var red := Corner.new()
	var blue := Corner.new()
	blue.health.head = 40.0
	blue.stamina = 20.0
	f.card.current().add(Scorecard.STRIKING, 0, 30.0)
	f.card.end_round()
	f.phase = FightManager.BREAK
	assert_false(h.is_break_visible())
	h.show_break(f, red, blue, ["Viper", "Anvil"] as Array[String])
	assert_true(h.is_break_visible())
	var p := h._round_panel
	assert_eq(p._card.middle_score(0), Vector2i(10, 9))
	assert_eq(p._health[1][0], 40.0, "condition of the fighters")
	h.update_break(f, red, blue, true, 0.1)
	assert_false(p._prompt.visible, "not at once: buttons of the fight may still be down")
	assert_eq(p._stamina_pm[1], 200)
	assert_true(p._stamina_low[1])
	f.break_time = FightManager.SKIP_FROM + 0.1
	h.update_break(f, red, blue, true, 1.0)
	assert_true(p._prompt.visible, "how to go on")
	assert_eq(p.modulate.a, 1.0)
	h.update_break(f, red, blue, false, 0.1)
	assert_false(p._prompt.visible, "nobody there to press it (AI against AI)")
	h.cover_break()
	assert_eq(p.modulate.a, 0.0, "the pause screen takes its place")
	h.update_break(f, red, blue, true, 0.1)
	assert_eq(p.modulate.a, 1.0, "and gives it back")
	h.hide_break()
	assert_false(h.is_break_visible())
	h.free()


func test_long_names_keep_the_plates_in_place() -> void:
	var h := _hud()
	h.set_fighters({"name": "Al", "archetype": "striker"}, {"name": "Bo", "archetype": "bjj"})
	for p: Hud.Plate in h._plates:
		assert_eq(p.name_label.get_theme_font_size(&"font_size"), Hud.NAME_SIZE)
	h.set_fighters({"name": "Al", "archetype": "striker"},
			{"name": "Maximilian \"The Mountain\" Wolkenstein", "archetype": "wrestler"})
	for p: Hud.Plate in h._plates:
		var width := (p.root.get_child(0) as Control).get_combined_minimum_size().x
		assert_le(width, Hud.PLATE_W + 0.5, "plate width")
		assert_lt(p.name_label.get_theme_font_size(&"font_size"), Hud.NAME_SIZE, "both names the same size")
	h.free()


func test_callouts_fit_between_the_plates() -> void:
	var b := FightBanner.new()
	b._ready()
	for text: String in ["ROUND 1", "END OF ROUND 2", "FINAL ROUND", "SAVED BY THE BELL"]:
		b.show_callout(text, "", FightBanner.TEXT)
		assert_le(b._callout_title.get_minimum_size().x, FightBanner.CALLOUT_WIDTH + 1.0, text)
	b.free()


func test_result_strip() -> void:
	var b := FightBanner.new()
	b._ready()
	b.show_result(&"decision", "Rafael \"Octopus\" Lima", FightBanner.BLUE, "Split decision  ·  29–28  ·  28–29  ·  29–28", 0.0, 3)
	assert_eq(b._result_method.text, "DECISION")
	assert_eq(b._result_winner.text, "RAFAEL \"OCTOPUS\" LIMA WINS")
	assert_eq(b._result_detail.text, "Split decision  ·  29–28  ·  28–29  ·  29–28")
	b.show_result(&"draw", "", FightBanner.GOLD, "Majority draw  ·  28–28  ·  29–28  ·  28–28", 0.0)
	assert_eq(b._result_method.text, "DRAW")
	assert_eq(b._result_winner.text, "NO WINNER")
	b.show_result(&"ko", "Mateo \"Viper\" Reyes", FightBanner.RED, "Cross", 41.7, 2)
	assert_eq(b._result_detail.text, "Knockout  ·  Cross  ·  Round 2  ·  0:41")
	b.free()
