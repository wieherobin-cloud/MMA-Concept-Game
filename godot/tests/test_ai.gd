extends TestCase
## Phase 4: AI opponent.

const DT := 1.0 / 60.0


## AI (a) against a passive dummy (b) that only does what the test tells it.
func _vs_dummy(id: StringName, lvl: int, dist: float, seed: int = 3) -> AIDuel:
	var duel := AIDuel.new(id, lvl, &"wrestler", lvl, seed)
	duel.a.movement.reset(0.0, 0.0, 0.0)
	duel.b.movement.reset(0.0, dist, PI)
	return duel


func _step_dummy(duel: AIDuel, block: bool = false, strike: StringName = &"") -> void:
	duel.time += DT
	duel.ai_a.step(DT, duel.a, duel.b, duel.bounds, duel.a.intent, duel.combat.fight_over)
	duel.b.intent.set_to(0.0, 0.0)
	duel.b.commands.block = block
	duel.b.commands.strike = strike
	duel.combat.step(DT, duel.a, duel.b, duel.bounds)
	for e in duel.combat.events:
		if e.type == &"hit" and e.attacker == 0:
			duel.landed[0] += 1


func test_same_seed_same_fight() -> void:
	var r: Array[String] = []
	for i in 2:
		var duel := AIDuel.new(&"striker", 1, &"bjj", 1, 42)
		duel.run(60.0)
		r.append("%.4f %d %s %s %s" % [duel.time, duel.combat.winner, duel.a.health.head, duel.b.health.body, duel.landed])
	assert_eq(r[0], r[1])


func test_closes_distance_and_lands_on_a_passive_opponent() -> void:
	# Several fights: a wrestler may well spend one of them in the clinch or on the ground.
	for id: StringName in [&"striker", &"wrestler", &"bjj"]:
		var landed := 0
		for seed in range(3, 9):
			var duel := _vs_dummy(id, AIStyles.Level.NORMAL, 3.0, seed)
			for i in 600:
				_step_dummy(duel)
			assert_gt(duel.landed[0], 0, "%s, seed %d" % [id, seed])
			landed += duel.landed[0]
		assert_gt(landed, 6 * 3, "%s lands strikes within 10 s" % id)


func test_keeps_its_outside_distance_when_not_attacking() -> void:
	var duel := _vs_dummy(&"striker", AIStyles.Level.NORMAL, 3.0)
	var outside_frames := 0
	var near := 0
	for i in 1200:
		_step_dummy(duel)
		# Only while the fight is on (it may knock the passive dummy out).
		if duel.ai_a.state == &"outside" and not duel.combat.fight_over and not DamageSystem.is_down(duel.b.combat):
			outside_frames += 1
			var d := Vector2(duel.a.movement.x - duel.b.movement.x, duel.a.movement.z - duel.b.movement.z).length()
			if absf(d - 1.8) < 0.45:
				near += 1
	assert_gt(outside_frames, 60)
	assert_gt(float(near) / outside_frames, 0.6, "mostly near 1.8 m while outside")


## Share of head kicks (seen coming) that do not land cleanly: blocked or stepped out of.
func _defended_rate(lvl: int) -> float:
	var clean := 0
	for t in 40:
		# The wrestler keeps this distance (a striker would simply walk out of range).
		var duel := _vs_dummy(&"wrestler", lvl, 1.2, 100 + t)
		# Hold the AI still (dummy keeps it busy only defending): it starts outside.
		for i in 20:
			_step_dummy(duel)
		duel.a.movement.reset(0.0, 0.0, 0.0)
		duel.b.movement.reset(0.0, 1.2, PI)
		_step_dummy(duel, false, &"head_kick")
		for i in 60:
			_step_dummy(duel)
			for e in duel.combat.events:
				if e.attacker == 1 and e.type == &"hit":
					clean += 1
	return 1.0 - clean / 40.0


func test_hard_defends_more_than_easy() -> void:
	var easy := _defended_rate(AIStyles.Level.EASY)
	var hard := _defended_rate(AIStyles.Level.HARD)
	assert_gt(hard, easy + 0.2, "hard %.2f vs easy %.2f" % [hard, easy])


func test_no_strikes_at_a_downed_opponent_or_after_the_fight() -> void:
	# When it has decided neither to dive nor to follow up (tested in test_ai_grapple.gd and
	# test_follow_up.gd).
	var duel := _vs_dummy(&"striker", AIStyles.Level.NORMAL, 1.0)
	duel.b.combat.down_state = &"down"
	duel.b.combat.down_duration = 100.0
	duel.ai_a._dive_rolled = true
	duel.ai_a.mat._rolled = true  # and lets him up again
	for i in 120:
		_step_dummy(duel)
		assert_eq(duel.a.commands.strike, &"")
	var d := Vector2(duel.a.movement.x - duel.b.movement.x, duel.a.movement.z - duel.b.movement.z).length()
	assert_gt(d, 1.6, "steps away from the downed fighter")
	duel.b.combat.down_state = &""
	duel.combat.fight_over = true
	for i in 120:
		_step_dummy(duel)
		assert_eq(duel.a.commands.strike, &"")


func test_does_nothing_while_itself_down() -> void:
	var duel := _vs_dummy(&"wrestler", AIStyles.Level.HARD, 1.0)
	duel.a.combat.down_state = &"down"
	duel.a.combat.down_duration = 100.0
	for i in 60:
		_step_dummy(duel)
		assert_eq(duel.a.commands.strike, &"")
		assert_false(duel.a.commands.block)
		assert_eq(duel.a.intent.x, 0.0)


func test_stays_off_the_fence() -> void:
	# Pinned near the fence by an opponent standing in front: it circles out.
	var duel := _vs_dummy(&"striker", AIStyles.Level.NORMAL, 1.6)
	duel.a.movement.reset(0.0, -3.9, 0.0)
	duel.b.movement.reset(0.0, -2.4, PI)
	for i in 240:
		_step_dummy(duel)
	assert_gt(duel.bounds.distance_to_fence(duel.a.movement.x, duel.a.movement.z), 1.0)


func test_hard_beats_easy() -> void:
	var wins := 0
	for i in 10:
		var duel := AIDuel.new(&"striker", AIStyles.Level.HARD, &"striker", AIStyles.Level.EASY, 900 + i)
		var w := duel.run(180.0)
		if w < 0:
			w = duel.points_winner()
		if w == 0:
			wins += 1
	assert_ge(wins, 7, "hard won %d of 10" % wins)


func test_gets_its_breath_back_instead_of_standing_there_empty() -> void:
	# Hard used to drain itself behind its guard against an opponent who stays in range.
	var duel := _vs_dummy(&"wrestler", AIStyles.Level.HARD, 1.4)
	duel.a.combat.stamina = 5.0
	var best := 0.0
	for i in 480:
		_step_dummy(duel)
		best = maxf(best, duel.a.combat.stamina)
	assert_gt(best, 35.0, "back to %.0f stamina within 8 s" % best)


func test_hard_saves_its_breath_and_normal_does_not() -> void:
	# Longest combination picked with this much stamina, over many picks.
	for case: Array in [[AIStyles.Level.HARD, 90.0, 4], [AIStyles.Level.HARD, 60.0, 2], [AIStyles.Level.HARD, 40.0, 1],
			[AIStyles.Level.NORMAL, 40.0, 3]]:
		var ai := AIController.new(&"striker", case[0], 5)
		var longest := 0
		for i in 80:
			ai._pick_combo(false, case[1])
			longest = maxi(longest, ai._combo_len)
		assert_eq(longest, case[2], "level %d at %.0f stamina" % [case[0], case[1]])


func test_hard_takes_a_breather_sooner() -> void:
	for lvl: int in [AIStyles.Level.NORMAL, AIStyles.Level.HARD]:
		var duel := _vs_dummy(&"striker", lvl, 2.5)
		duel.a.combat.stamina = 30.0
		_step_dummy(duel)
		assert_eq(duel.ai_a._breathing, lvl == AIStyles.Level.HARD, "level %d" % lvl)
