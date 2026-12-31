extends TestCase
## Phase 5: AI grappling (docs/phase5_grappling.md section 8).

const DT := 1.0 / 60.0


## AI (a) against a passive dummy (b) that only does what the test tells it.
func _vs_dummy(id: StringName, lvl: int, dist: float, seed: int = 3, dummy: StringName = &"striker") -> AIDuel:
	var duel := AIDuel.new(id, lvl, dummy, lvl, seed)
	duel.a.movement.reset(0.0, 0.0, 0.0)
	duel.b.movement.reset(0.0, dist, PI)
	return duel


## One step; the dummy sends `grapple` / `strike` this step. Returns the AI's grapple
## command of this step (before the GrappleSystem consumes it).
func _step(duel: AIDuel, grapple: StringName = &"", block: bool = false) -> StringName:
	duel.time += DT
	duel.ai_a.step(DT, duel.a, duel.b, duel.bounds, duel.a.intent, duel.combat.fight_over)
	var sent := duel.a.commands.grapple
	duel.b.intent.set_to(0.0, 0.0)
	duel.b.commands.block = block
	duel.b.commands.strike = &""
	duel.b.commands.grapple = grapple
	duel.combat.step(DT, duel.a, duel.b, duel.bounds)
	return sent


func _has_event(duel: AIDuel, type: StringName) -> bool:
	for e in duel.combat.events:
		if e.type == type:
			return true
	return false


func test_wrestler_shoots_on_a_dummy_at_1_3_m() -> void:
	var shots := 0
	for t in 5:
		var duel := _vs_dummy(&"wrestler", AIStyles.Level.NORMAL, 1.3, 20 + t)
		duel.ai_a._fight_time = float(AIStyles.LEVELS[AIStyles.Level.NORMAL].grapple_delay)
		var shot := false
		for i in 600:
			if _step(duel) == &"takedown":
				shot = true
			if duel.a.combat.g_action == &"shoot":
				shot = true
		if shot:
			shots += 1
	assert_ge(shots, 4, "wrestler shot within 10 s in %d of 5 fights" % shots)


## Easy: no takedown early in the fight, every shoot is announced, and it lets go again.
func test_easy_wrestler_is_beginner_friendly() -> void:
	var p: Dictionary = AIStyles.LEVELS[AIStyles.Level.EASY]
	var shots := 0
	for t in 12:
		var duel := _vs_dummy(&"wrestler", AIStyles.Level.EASY, 1.3, 40 + t)
		var told := 0.0
		var was := false
		for i in 60 * 40:
			var telling := duel.ai_a.tell_left > 0.0
			_step(duel)
			told = told + 1.0 / 60.0 if telling or duel.ai_a.tell_left > 0.0 else told
			var shooting := duel.a.combat.g_action == &"shoot"
			if shooting and not was:
				shots += 1
				assert_gt(i / 60.0, float(p.grapple_delay), "no early takedown")
				assert_gt(told, float(p.tell) - 0.1, "announced")
				told = 0.0
			was = shooting
			if duel.combat.grapple.active():
				break
	assert_gt(shots, 2, "it still shoots now and then")
	# On top it stands up again after let_up.
	var d2 := _vs_dummy(&"wrestler", AIStyles.Level.EASY, 1.0, 5)
	d2.combat.grapple.debug_enter(&"half_guard", 0, d2.a, d2.b)
	var free_at := -1.0
	for i in 60 * 14:
		_step(d2)
		if not d2.combat.grapple.active():
			free_at = i / 60.0
			break
	assert_true(free_at > 0.0 and free_at < float(p.let_up) + 4.0, "lets go again (%.1f s)" % free_at)


## A sprawl pressed during the announcement counts when the shoot starts.
func test_early_sprawl_waits_for_the_shoot() -> void:
	var h := GrappleHints.new()
	var c := CombatCommands.new()
	var opp := FighterCombatState.new(FighterAttributes.ARCHETYPES[&"wrestler"].attributes)
	c.grapple = &"takedown"
	h.step(c, opp, true)
	assert_eq(c.grapple, &"", "no shoot of his own during the announcement")
	h.step(c, opp, false)
	assert_eq(c.grapple, &"")
	opp.g_action = &"shoot"
	h.step(c, opp, false)
	assert_eq(c.grapple, &"takedown", "sprawls on the shoot")
	c.grapple = &""
	h.step(c, opp, false)
	assert_eq(c.grapple, &"", "once")


func test_striker_never_shoots() -> void:
	var duel := _vs_dummy(&"striker", AIStyles.Level.HARD, 1.3)
	for i in 600:
		_step(duel)
		assert_ne(duel.a.combat.g_action, &"shoot")
		assert_ne(duel.a.combat.g_action, &"clinch_reach")


## Share of the dummy's shoots that the AI sprawls on. The shoot starts from 1.45 m with the
## AI idle (no strike of its own that could stuff it instead).
func _sprawl_rate(lvl: int) -> float:
	var sprawls := 0
	for t in 40:
		var duel := _vs_dummy(&"striker", lvl, 1.45, 200 + t)
		for i in 20:
			_step(duel)
		duel.a.movement.reset(0.0, 0.0, 0.0)
		duel.b.movement.reset(0.0, 1.45, PI)
		StrikeSystem.interrupt_strike(duel.a.combat)
		duel.a.combat.queued = &""
		_step(duel, &"takedown")
		for i in 40:
			_step(duel)
			if _has_event(duel, &"sprawl"):
				sprawls += 1
	return sprawls / 40.0


func test_striker_sprawls_more_at_hard_than_at_easy() -> void:
	var easy := _sprawl_rate(AIStyles.Level.EASY)
	var hard := _sprawl_rate(AIStyles.Level.HARD)
	assert_gt(hard, easy + 0.25, "hard %.2f vs easy %.2f" % [hard, easy])
	assert_gt(hard, 0.6, "hard sprawls most shoots (%.2f)" % hard)


func test_ai_on_the_back_chokes() -> void:
	for id: StringName in [&"bjj", &"wrestler"]:
		var duel := _vs_dummy(id, AIStyles.Level.NORMAL, 0.8)
		duel.combat.grapple.force_roll = 0.0
		duel.combat.grapple.debug_enter(&"back", 0, duel.a, duel.b)
		var locked := false
		for i in 240:
			_step(duel)
			if _has_event(duel, &"choke"):
				locked = true
		assert_true(locked, "%s sinks the choke from the back within 4 s" % id)


## Presses per second of an AI choked by the dummy (choke and stamina held constant).
func _press_rate(lvl: int) -> float:
	var duel := _vs_dummy(&"striker", lvl, 0.8, 7, &"bjj")
	var g := duel.combat.grapple
	g.force_roll = 0.0
	g.debug_enter(&"back", 1, duel.a, duel.b)
	_step(duel, &"advance")  # the dummy sinks the choke
	for i in 60:
		_step(duel)
	assert_true(g.choke_active, "choke locked")
	var presses := 0
	var blocked := 0
	var steps := 300
	for i in steps:
		g.choke = 0.5
		duel.a.combat.stamina = duel.a.combat.max_stamina
		duel.b.combat.stamina = duel.b.combat.max_stamina
		if _step(duel) == &"advance":
			presses += 1
		if duel.a.commands.block:
			blocked += 1
	assert_eq(blocked, steps, "holds block while choked")
	return presses / (steps * DT)


func test_choked_ai_presses_at_its_level_rate() -> void:
	var expected := [3.0, 5.0, 7.0]
	for lvl in 3:
		var rate := _press_rate(lvl)
		assert_near(rate, expected[lvl], 0.8, "level %d presses %.2f/s" % [lvl, rate])


func test_bottom_ai_escapes_or_gets_up() -> void:
	for id: StringName in [&"striker", &"wrestler", &"bjj"]:
		for st: StringName in [&"mount", &"side_control", &"guard"]:
			var duel := _vs_dummy(id, AIStyles.Level.NORMAL, 0.8, 11, &"wrestler")
			duel.combat.grapple.force_roll = 0.99  # every attempt fails: it keeps trying
			duel.combat.grapple.debug_enter(st, 1, duel.a, duel.b)
			var tried := false
			for i in 240:
				_step(duel)
				var act := duel.a.combat.g_action
				if act == &"escape" or act == &"getup" or act == &"sweep":
					tried = true
			assert_true(tried, "%s tries to get out of %s within 4 s" % [id, st])


## Several fights, because one fight of 5 s hangs on its seed: the BJJ fighter often goes for a submission first.
func test_top_ai_advances_or_strikes() -> void:
	for id: StringName in [&"wrestler", &"bjj"]:
		var both := 0
		for t in 20:
			var duel := _vs_dummy(id, AIStyles.Level.NORMAL, 0.8, 3 + t)
			duel.combat.grapple.debug_enter(&"guard", 0, duel.a, duel.b)
			var advanced := false
			var struck := false
			for i in 300:
				_step(duel)
				var act := duel.a.combat.g_action
				advanced = advanced or act == &"advance"
				struck = struck or GrappleData.STRIKES.has(act)
			both += int(advanced and struck)
		assert_ge(both, 8, "%s advances and strikes on top in %d of 20 fights" % [id, both])


func test_wrestler_dives_on_a_downed_opponent_the_striker_now_and_then() -> void:
	var dives := 0
	for t in 3:
		var duel := _vs_dummy(&"wrestler", AIStyles.Level.NORMAL, 1.6, 40 + t)
		duel.b.combat.down_state = &"down"
		duel.b.combat.down_duration = 100.0
		for i in 180:
			if _step(duel) == &"advance":
				dives += 1
				break
	assert_ge(dives, 2, "wrestler dived in %d of 3" % dives)
	# The striker follows up about every second time, on Easy he mostly lets the opponent up again.
	var striker := PackedInt32Array([0, 0])
	for lvl in 2:
		for t in 24:
			var duel2 := _vs_dummy(&"striker", lvl, 1.6, 60 + t)
			duel2.b.combat.down_state = &"down"
			duel2.b.combat.down_duration = 100.0
			for i in 180:
				if _step(duel2) == &"advance":
					striker[lvl] += 1
					break
	assert_gt(striker[AIStyles.Level.NORMAL], 5, "Normal striker dived in %d of 24" % striker[1])
	assert_lt(striker[AIStyles.Level.NORMAL], 19, "Normal striker dived in %d of 24" % striker[1])
	assert_lt(striker[AIStyles.Level.EASY], 6, "Easy striker dived in %d of 24" % striker[0])


func test_no_grapple_commands_after_the_fight_or_while_incapacitated() -> void:
	# Fight over, standing in shoot range.
	var duel := _vs_dummy(&"wrestler", AIStyles.Level.HARD, 1.3)
	duel.combat.fight_over = true
	for i in 300:
		assert_eq(_step(duel), &"")
	# Fight over on the back.
	var duel2 := _vs_dummy(&"bjj", AIStyles.Level.HARD, 0.8)
	duel2.combat.grapple.debug_enter(&"back", 0, duel2.a, duel2.b)
	_step(duel2)
	duel2.combat.fight_over = true
	duel2.combat.winner = 0
	for i in 120:
		assert_eq(_step(duel2), &"")
		assert_eq(duel2.a.commands.strike, &"")
	# Doubled over (incapacitated), standing and on the ground, top and bottom.
	for top: int in [0, 1]:
		var duel3 := _vs_dummy(&"wrestler", AIStyles.Level.HARD, 0.8)
		duel3.combat.grapple.debug_enter(&"half_guard", top, duel3.a, duel3.b)
		for i in 120:
			duel3.a.combat.body_hurt = 1.0
			assert_eq(_step(duel3), &"")
			assert_eq(duel3.a.commands.strike, &"")
	var duel4 := _vs_dummy(&"wrestler", AIStyles.Level.HARD, 1.3)
	for i in 180:
		duel4.a.combat.body_hurt = 1.0
		assert_eq(_step(duel4), &"")


func test_never_sends_a_grapple_command_while_its_own_action_runs() -> void:
	# On top in guard (rolls forced to fail, so it keeps acting): nothing new while an
	# advance or a strike of its own still runs.
	var d2 := _vs_dummy(&"wrestler", AIStyles.Level.HARD, 0.8)
	d2.combat.grapple.force_roll = 0.99
	d2.combat.grapple.debug_enter(&"guard", 0, d2.a, d2.b)
	var during := 0
	for i in 600:
		var s2 := d2.a.combat
		var running := s2.g_action != &"" and s2.g_action_time < s2.g_action_len - 1e-6
		var follow := s2.g_dir != &""  # a follow-up of its own transition is allowed
		var sent := _step(d2)
		if running and ((sent != &"" and not follow) or d2.a.commands.strike != &""):
			during += 1
	assert_eq(during, 0, "no new command while its own grapple action runs")


func test_same_seed_same_grapple_fight() -> void:
	var r: Array[String] = []
	for i in 2:
		var duel := AIDuel.new(&"wrestler", 1, &"bjj", 1, 77)
		duel.run(90.0)
		r.append("%.4f %d %s %.3f %.3f %s %s %s %.3f" % [duel.time, duel.combat.winner, duel.combat.method,
			duel.a.health.head, duel.b.health.body, duel.takedowns, duel.sweeps, duel.chokes, duel.ground_time])
	assert_eq(r[0], r[1])
	assert_gt(AIDuel.new(&"wrestler", 1, &"bjj", 1, 77).ai_a.style.shoot_rate, 0.0)


## Strikes picked in the clinch, 400 times: share of each key.
func _clinch_picks(lvl: int, guarding: bool, hurt: bool) -> Dictionary:
	var ai := AIController.new(&"wrestler", lvl, 7)
	ai._count = 1
	ai._head = 0
	var p := ai._perceived()
	ai._pguard[p] = int(guarding)
	ai._phurt[p] = int(hurt)
	var n := {&"elbow": 0.0, &"body_kick": 0.0, &"jab": 0.0}
	for i in 400:
		n[ai._clinch_strike(p)] += 1.0 / 400.0
	return n


func test_uses_knee_elbow_and_punch_in_the_clinch() -> void:
	for lvl: int in 3:
		var n := _clinch_picks(lvl, false, false)
		for key: StringName in n:
			assert_gt(n[key], 0.1, "level %d, %s" % [lvl, key])
	var plain := _clinch_picks(AIStyles.Level.HARD, false, false)
	assert_gt(_clinch_picks(AIStyles.Level.HARD, false, true)[&"elbow"], plain[&"elbow"], "elbow for the finish")
	assert_gt(_clinch_picks(AIStyles.Level.HARD, true, false)[&"body_kick"], plain[&"body_kick"], "knee under the guard")


## (It does so in about every third fight.)
func test_the_elbow_lands_in_real_clinches() -> void:
	var landed := 0
	for seed: int in 24:
		if landed > 1:
			break
		var d := AIDuel.new(&"wrestler", AIStyles.Level.NORMAL, &"bjj", AIStyles.Level.NORMAL, 40 + seed)
		while not d.combat.fight_over and d.time < 150.0:
			d.step()
			for e: CombatEvent in d.combat.events:
				if e.type == &"hit" and e.strike == &"c_elbow":
					landed += 1
	assert_gt(landed, 1)


## Only on Hard the BJJ fighter counters less than the level says: he looks for the clinch instead.
func test_the_bjj_fighter_rarely_counters_on_hard() -> void:
	for lvl: int in 3:
		var chance: float = AIStyles.LEVELS[lvl].counter
		assert_near(AIController.new(&"striker", lvl, 1)._counter_chance(), chance, 1e-6)
		var bjj := AIController.new(&"bjj", lvl, 1)._counter_chance()
		if lvl == AIStyles.Level.HARD:
			assert_lt(bjj, chance * 0.5)
		else:
			assert_near(bjj, chance, 1e-6)


## Share of the opponent's transitions the top fighter holds in the right direction.
func _held(id: StringName, lvl: int) -> float:
	var ai := AIController.new(id, lvl, 7)
	var duel := _vs_dummy(id, lvl, 0.8)
	var cmd := CombatCommands.new()
	var top: Dictionary = ai.style.top
	ai._pgdir[0] = GrappleData.LEFT
	var held := 0
	for i in 2000:
		ai._judged_time = -1.0
		cmd.deny = &""
		if ai._block_transition(cmd, duel.a.combat, 0, top.deny_hard if lvl == AIStyles.Level.HARD else top.deny):
			held += int(cmd.deny == GrappleData.LEFT)
	return held / 2000.0


func test_the_wrestler_holds_the_top_position_best_of_all() -> void:
	for lvl: int in 3:
		assert_gt(_held(&"wrestler", lvl), _held(&"striker", lvl) + 0.01, "level %d" % lvl)
	var normal := _held(&"wrestler", AIStyles.Level.NORMAL)
	assert_gt(normal, _held(&"bjj", AIStyles.Level.NORMAL) * 1.3)
	assert_lt(normal, 0.65, "but he can still be swept")


## An AI (a) that leans on b at the fence, with what it sees of b.
func _leaning(id: StringName, lvl: int, seed: int) -> AIController:
	var ai := AIController.new(id, lvl, seed)
	ai._count = 1
	ai._head = 0
	return ai


func test_goes_for_the_legs_when_the_man_on_the_fence_strikes() -> void:
	var s := AIDuel.new(&"wrestler", 2, &"bjj", 2, 1).a.combat
	s.g_cage = &"pressing"
	var share: Array[float] = []
	for lvl: int in 3:
		var ai := _leaning(&"wrestler", lvl, 5)
		var n := 0
		for i in 400:
			ai._pgact[0] = &""
			assert_false(ai._legs_opening(s, 0), "nothing to use")
			ai._pgact[0] = &"short_punch"
			n += int(ai._legs_opening(s, 0))
			assert_false(ai._legs_opening(s, 0), "judged once per strike")
		share.append(n / 400.0)
	assert_eq(share[0], 0.0, "Easy does not see it")
	assert_gt(share[1], 0.1)
	assert_gt(share[2], share[1])
	var striker := _leaning(&"striker", 2, 5)
	striker._pgact[0] = &"short_punch"
	assert_eq(striker._legs_wish(0), 0.0, "the striker never does")
	s.g_cage = &""
	var away := _leaning(&"wrestler", 2, 5)
	away._pgact[0] = &"short_punch"
	assert_false(away._legs_opening(s, 0), "only at the fence")


func test_pulls_the_legs_to_the_free_side_and_not_again_and_again() -> void:
	var ai := _leaning(&"wrestler", AIStyles.Level.HARD, 5)
	var cmd := CombatCommands.new()
	var wish := ai._legs_wish(0)
	ai._pgdeny[0] = GrappleData.LEFT
	for i in 40:
		ai._go_for_the_legs(cmd, 0)
		assert_eq(cmd.grapple, &"takedown")
		assert_eq(cmd.grapple_dir, GrappleData.RIGHT)
	assert_lt(ai._legs_wish(0), wish * 0.5)
	ai._enter_grapple_mode()
	assert_near(ai._legs_wish(0), wish, 1e-6, "a new clinch")


func test_held_by_the_legs_it_strikes_from_above() -> void:
	var ai := _leaning(&"striker", AIStyles.Level.HARD, 5)
	var s := AIDuel.new(&"striker", 2, &"wrestler", 2, 1).a.combat
	var hits := 0
	for i in 100:
		var cmd := CombatCommands.new()
		ai._g_think = 0.0
		ai._hit_back_from_above(cmd, s, 0)
		assert_eq(cmd.grapple, &"")
		assert_true(cmd.strike in [&"", &"jab", &"elbow"], "no knee: %s" % cmd.strike)
		hits += int(cmd.strike != &"")
	assert_gt(hits, 70)


func test_the_striker_holds_back_on_easy_only() -> void:
	for id: StringName in [&"striker", &"wrestler", &"bjj"]:
		var easy := AIController.new(id, AIStyles.Level.EASY, 1)._style_aggression()
		var normal := AIController.new(id, AIStyles.Level.NORMAL, 1)._style_aggression()
		if id == &"striker":
			assert_lt(easy, normal * 0.9)
		else:
			assert_near(easy, normal, 1e-6)
