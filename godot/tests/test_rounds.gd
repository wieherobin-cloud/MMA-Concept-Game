extends TestCase
## Rounds, the clock, the bell and the breaks (FightManager), and whole fights up to the
## judges' decision. The scoring itself: test_scorecard.gd.

const DT := 1.0 / 60.0
const GROUND: Array[StringName] = [&"guard", &"half_guard", &"side_control", &"mount", &"back"]


## Two fighters without AI. They stand still unless a test writes into `ia` / `ib` or the
## commands.
class Bout:
	extends RefCounted
	var a: AIDuel.Combatant
	var b: AIDuel.Combatant
	var sys := CombatSystem.new()
	var rounds := FightManager.new()
	var bounds := OctagonBounds.new(4.6)
	var ia := Vector2.ZERO
	var ib := Vector2.ZERO
	## Everything that happened: types of the combat events and the round events.
	var log: Array[StringName] = []

	func _init(seconds: float, d := 1.0, x := 0.0, z := 0.0) -> void:
		a = AIDuel.Combatant.new(&"striker")
		b = AIDuel.Combatant.new(&"wrestler")
		sys.reset(a, b, 1)
		rounds.round_seconds = seconds
		rounds.reset()
		a.movement.reset(x, z, 0.0)
		b.movement.reset(x, z + d, PI)

	func step() -> void:
		a.intent.set_to(ia.x, ia.y)
		b.intent.set_to(ib.x, ib.y)
		sys.step(DT, a, b, bounds, rounds)
		rounds.step(DT, sys, a, b)
		for e in sys.events:
			log.append(e.type)
		if rounds.event != &"":
			log.append(rounds.event)

	func run(steps: int) -> void:
		for i in steps:
			step()

	## Until the round event `what`; false if it does not come within `limit` s.
	func until(what: StringName, limit := 12.0) -> bool:
		for i in int(limit / DT):
			step()
			if rounds.event == what:
				return true
		return false

	func gap() -> float:
		return Vector2(a.movement.x - b.movement.x, a.movement.z - b.movement.z).length()


# ------------------------------------------------------------------------------ the clock

func test_three_rounds_of_three_minutes() -> void:
	var f := FightManager.new()
	assert_eq(f.rounds, 3)
	assert_eq(f.round_seconds, 180.0)
	assert_eq(f.break_seconds, 60.0)
	assert_eq(FightManager.clock_text(f.clock()), "3:00")


func test_clock_text() -> void:
	assert_eq(FightManager.clock_text(180.0), "3:00")
	assert_eq(FightManager.clock_text(179.99), "3:00", "starts with the full length")
	assert_eq(FightManager.clock_text(179.0), "2:59")
	assert_eq(FightManager.clock_text(60.4), "1:01")
	assert_eq(FightManager.clock_text(9.2), "0:10")
	assert_eq(FightManager.clock_text(0.2), "0:01", "0:00 is the bell")
	assert_eq(FightManager.clock_text(0.0), "0:00")
	assert_eq(FightManager.clock_text(-3.0), "0:00")
	assert_eq(FightManager.clock_text(300.0), "5:00")


func test_a_round_lasts_its_full_length() -> void:
	for seconds: float in [180.0, 300.0]:
		var f := Bout.new(seconds, 2.5)
		var n := int(seconds / DT + 0.5)
		f.run(n - 1)
		assert_true(f.rounds.live(), "still fighting one step before the end")
		assert_eq(FightManager.clock_text(f.rounds.clock()), "0:01")
		f.step()
		assert_eq(f.rounds.event, FightManager.BELL, "bell after exactly %d s" % seconds)
		assert_false(f.rounds.live())
		assert_eq(FightManager.clock_text(f.rounds.clock()), "0:00")


func test_a_fight_has_three_rounds_and_two_breaks() -> void:
	var f := Bout.new(4.0, 2.5)
	while not f.sys.fight_over and f.log.size() < 50:
		f.step()
	var expected: Array[StringName] = [&"bell", &"break", &"round", &"bell", &"break", &"round", &"bell", &"decision"]
	assert_eq(f.log, expected)
	assert_eq(f.rounds.round_no, 3)
	assert_near(f.sys.fight_time, 12.0, 0.03, "only the rounds count as fight time")


func test_a_fight_over_five_rounds() -> void:
	var f := Bout.new(2.0, 2.5)
	f.rounds.rounds = 5
	while not f.sys.fight_over and f.log.size() < 50:
		assert_eq(f.rounds.last_round(), f.rounds.round_no == 5)
		f.step()
	assert_eq(f.log.count(&"bell"), 5)
	assert_eq(f.log.count(&"break"), 4)
	assert_eq(f.log[-1], &"decision", "the judges decide after the fifth round")
	assert_eq(f.rounds.round_no, 5)
	assert_eq(f.rounds.card.scored_rounds(), 5)
	assert_near(f.sys.fight_time, 10.0, 0.05)


func test_the_break_lasts_a_minute() -> void:
	var f := Bout.new(1.0, 2.5)
	assert_true(f.until(FightManager.BREAK))
	assert_eq(FightManager.clock_text(f.rounds.clock()), "1:00")
	assert_eq(f.rounds.round_no, 1)
	f.run(int(60.0 / DT + 0.5) - 1)
	assert_eq(f.rounds.phase, FightManager.BREAK)
	assert_eq(FightManager.clock_text(f.rounds.clock()), "0:01")
	f.step()
	assert_eq(f.rounds.event, FightManager.ROUND, "next round after exactly 60 s")
	assert_eq(f.rounds.round_no, 2)
	assert_eq(f.rounds.round_time, 0.0)
	assert_eq(FightManager.clock_text(f.rounds.clock()), "0:01", "full round length again")


func test_clock_stops_with_a_finish() -> void:
	var f := Bout.new(30.0, 0.8)
	f.run(60)
	f.b.health.head = 1.0
	f.b.combat.daze = 200.0
	f.a.commands.strike = &"cross"
	f.run(60)
	assert_true(f.sys.fight_over, "knocked out")
	assert_eq(f.rounds.phase, FightManager.OVER)
	var t := f.rounds.round_time
	assert_lt(t, 2.0)
	f.run(1900)
	assert_eq(f.rounds.round_time, t, "the clock stands still")
	assert_false(f.log.has(&"bell"), "no bell for a round that is over")
	assert_eq(f.rounds.round_no, 1)


# ------------------------------------------------------------------------------ the break

func test_break_brings_back_a_part_of_the_stamina() -> void:
	var f := Bout.new(2.0, 2.5)
	f.run(118)
	f.a.combat.stamina = 20.0
	f.a.combat.regen_delay = 1.0
	f.b.combat.stamina = 100.0
	f.run(2)
	assert_eq(f.rounds.phase, FightManager.BELL)
	assert_true(f.until(FightManager.BREAK))
	assert_near(f.a.combat.stamina, 20.0, 0.01, "nothing comes back before the break")
	var share := FightManager.RECOVERY * FighterAttributes.attribute_modifier(float(f.a.attributes.recovery))
	var full := 20.0 + 80.0 * share
	f.run(1800)
	assert_near(f.a.combat.stamina, (20.0 + full) * 0.5, 0.2, "half of it after half the break")
	assert_true(f.until(FightManager.ROUND, 61.0))
	assert_near(f.a.combat.stamina, full, 0.2)
	assert_lt(f.a.combat.stamina, 80.0, "only a part")
	assert_eq(f.b.combat.stamina, 100.0)


func test_skipping_the_break() -> void:
	var f := Bout.new(1.0, 2.5)
	assert_false(f.rounds.skip(), "nothing to skip in a round")
	f.run(50)
	f.a.combat.stamina = 0.0
	f.a.combat.regen_delay = 5.0
	assert_true(f.until(FightManager.BREAK))
	f.step()
	assert_false(f.rounds.skip(), "not right away: buttons are still pressed from the fight")
	f.run(int(FightManager.SKIP_FROM / DT) + 1)
	assert_true(f.rounds.skip())
	assert_false(f.rounds.skip(), "once is enough")
	assert_true(f.until(FightManager.ROUND, 1.0))
	var share := FightManager.RECOVERY * FighterAttributes.attribute_modifier(float(f.a.attributes.recovery))
	assert_near(f.a.combat.stamina, 100.0 * share, 0.2, "the recovery is the same")


func test_damage_stays_and_being_hurt_wears_off() -> void:
	var f := Bout.new(1.0, 2.5)
	f.run(30)
	f.a.health.head = 31.0
	f.a.health.body = 50.0
	f.a.health.leg_l = 0.0
	f.a.combat.leg_out_l = true
	f.a.combat.knockdowns = 2
	f.a.combat.daze = 40.0
	f.a.combat.daze_delay = 10.0
	f.a.combat.last_hit_seq = 7
	f.a.combat.stun_rolls = 3
	assert_true(f.until(FightManager.BREAK))
	assert_true(f.a.combat.resting and f.b.combat.resting, "resting pose")
	f.run(80)
	assert_true(f.rounds.skip())
	assert_true(f.until(FightManager.ROUND))
	assert_eq(f.a.health.head, 31.0)
	assert_eq(f.a.health.body, 50.0)
	assert_eq(f.a.health.leg_l, 0.0)
	assert_true(f.a.combat.leg_out_l)
	assert_eq(f.a.combat.knockdowns, 2)
	assert_eq(f.a.combat.last_hit_seq, 7)
	assert_eq(f.a.combat.stun_rolls, 3)
	assert_eq(f.a.combat.max_stamina, DamageSystem.max_stamina(50.0))
	assert_eq(f.a.combat.daze, 0.0)
	assert_false(f.a.combat.rocked)
	assert_false(f.a.combat.resting or f.b.combat.resting)


func test_nobody_acts_between_the_rounds() -> void:
	var f := Bout.new(1.0, 0.8)
	f.run(60)
	assert_eq(f.rounds.phase, FightManager.BELL)
	f.log.clear()
	while f.rounds.phase != FightManager.ROUND and f.log.size() < 20:
		for c: AIDuel.Combatant in [f.a, f.b]:
			c.commands.strike = &"jab"
			c.commands.grapple = &"takedown"
			c.commands.evade = &"slip_l"
			c.commands.block = true
		f.step()
		f.rounds.skip()
		if f.rounds.phase != FightManager.ROUND:
			for c: AIDuel.Combatant in [f.a, f.b]:
				assert_eq(c.combat.strike, &"")
				assert_eq(c.combat.evade, &"")
				assert_eq(c.combat.guard, 0.0)
	assert_eq(f.log, [&"break", &"round"] as Array[StringName], "no combat events")
	assert_false(f.sys.grapple.active())


func test_every_round_starts_from_the_marks() -> void:
	var f := Bout.new(1.0, 0.8, 1.5, -2.0)
	f.ia = Vector2(1.0, 0.2)
	assert_true(f.until(FightManager.BREAK))
	assert_near(f.a.movement.x, -FightManager.REST_X, 1e-6, "red rests on the left")
	assert_near(f.b.movement.x, FightManager.REST_X, 1e-6)
	f.run(80)
	assert_near(f.a.movement.speed(), 0.0, 1e-6, "they stand still")
	f.rounds.skip()
	assert_true(f.until(FightManager.ROUND))
	assert_near(f.a.movement.x, -1.5, 1e-6)
	assert_near(f.b.movement.x, 1.5, 1e-6)
	assert_near(f.a.movement.yaw, PI / 2.0, 1e-6)
	assert_near(f.b.movement.yaw, -PI / 2.0, 1e-6)
	f.ia = Vector2.ZERO
	f.a.commands.strike = &"jab"
	f.step()
	assert_eq(f.a.combat.strike, &"jab", "and they can fight again")


func test_they_walk_apart_after_the_bell() -> void:
	# In the middle, and pressed against the fence.
	for at: Vector2 in [Vector2(0.0, 0.0), Vector2(0.0, 3.2), Vector2(2.3, 2.3)]:
		var f := Bout.new(1.0, 1.0, at.x, at.y)
		f.run(60)
		assert_eq(f.rounds.phase, FightManager.BELL)
		var before := f.gap()
		var least := before
		while f.rounds.phase == FightManager.BELL:
			var x := f.a.movement.x
			var z := f.a.movement.z
			f.step()
			if f.rounds.phase == FightManager.BELL:
				least = minf(least, f.gap())
				assert_lt(Vector2(f.a.movement.x - x, f.a.movement.z - z).length(), 0.05, "no jumps before the cut")
		assert_gt(least, before - 0.1, "not into each other")
		assert_eq(f.rounds.event, FightManager.BREAK)
		assert_eq(f.rounds.fade(), 1.0, "the cut happens in the dark")


func test_the_cuts_are_dark() -> void:
	var f := Bout.new(1.0, 2.5)
	var last := 0.0
	var dark := 0
	for i in 900:
		var red := Vector2(f.a.movement.x, f.a.movement.z)
		f.step()
		f.rounds.skip()
		var jump := red.distance_to(Vector2(f.a.movement.x, f.a.movement.z)) > 0.1
		if jump:
			dark += 1
			assert_eq(f.rounds.fade(), 1.0)
			assert_gt(last, 0.9, "already dark in the step before")
		last = f.rounds.fade()
		if f.rounds.round_no == 2 and f.rounds.round_time > 0.5:
			break
	assert_eq(dark, 2, "to the corners and back")
	assert_eq(last, 0.0)


# ------------------------------------------------------------------------------ the bell

func test_bell_breaks_off_a_strike_that_has_not_come_out() -> void:
	var f := Bout.new(1.0, 0.8)
	f.run(58)
	f.a.commands.strike = &"head_kick"
	f.run(2)
	assert_eq(f.rounds.event, FightManager.BELL)
	f.run(60)
	assert_false(f.log.has(&"hit") or f.log.has(&"blocked"), "the kick never lands")
	assert_eq(f.b.health.head, 100.0)


func test_a_strike_landing_at_the_bell_counts() -> void:
	# Find the step in which the cross lands, then ring the bell one step before.
	var probe := Bout.new(5.0, 0.8)
	probe.a.commands.strike = &"cross"
	var lands := 0
	while not probe.log.has(&"hit") and lands < 120:
		probe.step()
		lands += 1
	assert_eq(probe.a.combat.phase, &"active")
	for early: int in [0, 1]:
		var f := Bout.new((lands - early) * DT, 0.8)
		f.a.commands.strike = &"cross"
		f.run(lands)
		if early == 0:
			assert_eq(f.rounds.event, FightManager.BELL, "bell in the step of the hit")
		if f.a.combat.phase == &"active" or early == 0:
			assert_true(f.log.has(&"hit"))
			assert_gt(f.rounds.card.current().value(Scorecard.STRIKING, 0), 0.0, "and the judges count it")


func test_knockout_in_the_last_step_beats_the_bell() -> void:
	var probe := Bout.new(5.0, 0.8)
	probe.a.commands.strike = &"cross"
	var lands := 0
	while not probe.log.has(&"hit") and lands < 120:
		probe.step()
		lands += 1
	var f := Bout.new(lands * DT, 0.8)
	f.b.health.head = 1.0
	f.b.combat.daze = 200.0
	f.b.combat.daze_delay = 10.0
	f.a.commands.strike = &"cross"
	f.run(lands)
	assert_true(f.sys.fight_over)
	assert_eq(f.sys.method, &"ko")
	assert_eq(f.rounds.phase, FightManager.OVER)
	assert_false(f.log.has(&"bell"))


func test_bell_in_the_clinch() -> void:
	var f := Bout.new(1.0, 0.8)
	f.sys.grapple.debug_enter(&"clinch", 0, f.a, f.b)
	f.run(60)
	assert_eq(f.rounds.phase, FightManager.BELL)
	f.run(2)
	assert_true(f.log.has(&"clinch_break"), "the referee breaks them at once")
	assert_false(f.sys.grapple.active())
	assert_true(f.until(FightManager.BREAK, 3.0))


func test_bell_on_the_ground() -> void:
	for state in GROUND:
		for top in 2:
			for busy: Array in [[&"advance", &"advance"], [&"clinch", &"takedown"], [&"", &""]]:
				var f := Bout.new(1.0, 0.8)
				f.sys.grapple.debug_enter(state, top, f.a, f.b)
				f.run(52)
				# Both are busy as the bell rings: with a transition, a choke, or strikes.
				var t := f.a if top == 0 else f.b
				var bt := f.b if top == 0 else f.a
				t.commands.grapple = busy[0]
				bt.commands.grapple = busy[1]
				if busy[0] == &"":
					t.commands.strike = &"cross"
					bt.commands.strike = &"cross"
				f.run(8)
				var what := "%s %s" % [state, busy[0]]
				assert_eq(f.rounds.phase, FightManager.BELL)
				f.log.clear()
				f.run(1)
				assert_eq(f.sys.grapple.action_of(0), &"", "%s: actions are over" % what)
				assert_eq(f.sys.grapple.action_of(1), &"", what)
				assert_true(f.until(FightManager.BREAK, 5.0), "%s: on their feet and off to the corners" % what)
				assert_eq(f.log, [&"standup", &"break"] as Array[StringName], "%s: nothing else after the bell" % what)
				assert_false(f.sys.grapple.active())
				assert_eq(f.a.combat.g_state, &"")
				assert_eq(f.b.combat.g_state, &"")


func test_bell_ends_a_choke() -> void:
	var f := Bout.new(1.0, 0.8)
	f.sys.grapple.debug_enter(&"back", 0, f.a, f.b)
	f.run(30)
	f.sys.grapple.choke_active = true
	f.sys.grapple.choke = 0.9
	f.b.combat.stamina = 100.0
	f.run(30)
	assert_eq(f.rounds.phase, FightManager.BELL)
	assert_eq(f.rounds.saved, 1, "saved by the bell")
	assert_false(f.sys.grapple.choke_active)
	assert_eq(f.sys.grapple.choke, 0.0)
	assert_true(f.until(FightManager.BREAK, 5.0))
	assert_false(f.sys.fight_over, "no tap after the bell")
	assert_gt(f.rounds.card.current().value(Scorecard.SUBMISSIONS, 0), 0.0, "but the judges have seen it")


func test_bell_saves_the_one_in_the_choke() -> void:
	# state, top -> who is choked: the bottom, but in the guillotine from the guard the top.
	for state: StringName in GrappleData.SUBS:
		for top in 2:
			var f := Bout.new(1.0, 0.8)
			f.sys.grapple.debug_enter(state, top, f.a, f.b)
			f.run(50)
			f.sys.grapple.choke_active = true
			f.sys.grapple.choke = 0.6
			f.run(10)
			assert_eq(f.rounds.event, FightManager.BELL)
			assert_eq(f.rounds.saved, top if state == &"guard" else 1 - top, "%s, top %d" % [state, top])


func test_tap_in_the_last_step_counts() -> void:
	var f := Bout.new(1.0, 0.8)
	f.sys.grapple.debug_enter(&"back", 0, f.a, f.b)
	f.run(59)
	f.sys.grapple.choke_active = true
	f.sys.grapple.choke = 0.9999
	f.step()
	assert_true(f.sys.fight_over)
	assert_eq(f.sys.method, &"submission")
	assert_eq(f.rounds.phase, FightManager.OVER)
	assert_false(f.log.has(&"bell"))


func test_bell_during_a_takedown() -> void:
	var f := Bout.new(5.0, 0.8)
	f.run(40)
	f.sys.grapple.force_roll = 0.0
	f.a.commands.grapple = &"takedown"
	while f.sys.grapple.state != &"takedown" and f.rounds.live():
		f.step()
	assert_eq(f.sys.grapple.state, &"takedown", "in the air")
	f.rounds.round_time = f.rounds.round_seconds - DT
	f.step()
	assert_eq(f.rounds.event, FightManager.BELL)
	var body := f.b.health.body
	assert_eq(f.sys.grapple.state, &"takedown", "they come down first")
	assert_true(f.until(FightManager.BREAK, 6.0))
	assert_eq(f.b.health.body, body, "no slam after the bell")
	assert_false(f.sys.grapple.active())


func test_a_shot_after_the_bell_goes_nowhere() -> void:
	var f := Bout.new(1.0, 1.4)
	f.sys.grapple.force_roll = 0.0
	f.run(56)
	f.a.commands.grapple = &"takedown"
	f.run(4)
	assert_true(f.rounds.event == FightManager.BELL)
	f.log.clear()
	assert_true(f.until(FightManager.BREAK, 4.0))
	assert_false(f.log.has(&"takedown"))


## Red over blue, who has just been dropped and lies on his back. `head`: what is left of his head bar.
func _downed(seconds: float, d: float, head := 100.0) -> Bout:
	var f := Bout.new(seconds, d)
	f.b.health.head = head
	f.b.combat.last_hit_zone = &"head"
	DamageSystem._knock_down(f.b.combat, &"back", 5.0, 1.0, true)
	return f


func test_bell_breaks_off_strikes_at_a_downed_fighter() -> void:
	# The bell comes `late` steps after the key; a second strike is waiting behind the first.
	var landed_before := 0
	for late: int in [1, 4, 12, 24, 36, 48, 60]:
		var f := _downed(5.0, 1.05, 1.0)
		f.run(60)
		f.a.commands.strike = &"cross"
		f.step()
		f.a.commands.strike = &"rear_hook"
		f.run(late - 1)
		assert_true(f.a.combat.fu_stance != &"", "red is at it")
		var before := f.log.has(&"hit")
		landed_before += int(before)
		if f.sys.fight_over:
			continue  # knocked out in time
		f.rounds.round_time = f.rounds.round_seconds - DT
		f.step()
		if f.sys.fight_over:
			continue
		var what := "bell %d steps after the key" % late
		assert_eq(f.rounds.event, FightManager.BELL, what)
		f.log.clear()
		var head := f.b.health.head
		assert_true(f.until(FightManager.BREAK, 8.0), "%s: off to the corners" % what)
		assert_eq(f.log, [&"break"] as Array[StringName], "%s: nothing lands any more" % what)
		assert_eq(f.b.health.head, head, what)
		assert_false(f.sys.fight_over, what)
		assert_eq(f.a.combat.fu_stance, &"", what)
		assert_true(f.rounds.skip() or f.until(FightManager.ROUND, 61.0))
	assert_gt(landed_before, 0, "also right after a hit")


func test_a_strike_at_a_downed_fighter_landing_at_the_bell_counts() -> void:
	var probe := _downed(9.0, 1.05)
	probe.run(60)
	probe.a.commands.strike = &"cross"
	var lands := 60
	while not probe.log.has(&"hit") and lands < 240:
		probe.step()
		lands += 1
	for early: int in [0, 1]:
		var f := _downed((lands - early) * DT, 1.05)
		f.run(60)
		f.a.commands.strike = &"cross"
		f.run(lands - 60 + 30)
		assert_eq(f.rounds.phase, FightManager.BELL)
		assert_eq(f.log.has(&"hit"), early == 0, "the last step still counts, the one after does not")


func test_walking_off_waits_until_he_has_straightened_up() -> void:
	var f := _downed(2.0, 1.05)
	f.run(118)
	f.a.commands.strike = &"cross"
	f.run(2)
	assert_eq(f.rounds.event, FightManager.BELL)
	var bent := 0
	while f.rounds.phase == FightManager.BELL:
		var at := Vector2(f.a.movement.x, f.a.movement.z)
		f.step()
		if f.a.combat.fu_stance != &"":
			bent += 1
			assert_false(f.rounds._walks[0], "still getting off him")
		if f.rounds.phase == FightManager.BELL:
			assert_lt(at.distance_to(Vector2(f.a.movement.x, f.a.movement.z)), 0.08, "no jumps")
	assert_gt(bent, 5)


func test_bell_during_a_kick_from_the_back() -> void:
	for bell: bool in [false, true]:
		var f := _downed(5.0, 0.6)
		f.run(90)
		f.b.commands.strike = &"body_kick"
		f.run(4)
		assert_eq(f.b.combat.fu_strike, &"fu_upkick")
		if not bell:
			f.run(60)
			assert_true(f.log.has(&"hit"), "lands when nothing stops it")
			continue
		f.rounds.round_time = f.rounds.round_seconds - DT
		f.step()
		assert_eq(f.rounds.event, FightManager.BELL)
		f.log.clear()
		assert_true(f.until(FightManager.BREAK, 8.0))
		assert_eq(f.log, [&"break"] as Array[StringName], "the kick never lands")
		assert_eq(f.a.health.body, 100.0)


func test_bell_during_a_diving_punch() -> void:
	var f := _downed(5.0, 1.6, 1.0)
	f.run(60)
	f.a.commands.strike = &"superman"
	f.run(3)
	assert_eq(f.sys.grapple.state, &"takedown", "in the air")
	f.rounds.round_time = f.rounds.round_seconds - DT
	f.step()
	assert_eq(f.rounds.event, FightManager.BELL)
	f.log.clear()
	assert_true(f.until(FightManager.BREAK, 8.0))
	assert_eq(f.log, [&"standup", &"break"] as Array[StringName], "he comes down without the punch")
	assert_eq(f.b.health.head, 1.0)


## A dive is no takedown for the judges, from wherever it comes; a real one is.
func test_a_dive_scores_no_takedown() -> void:
	var lands := {}
	for key: StringName in [&"advance", &"superman"]:
		for fall: Array in [[&"back", PI], [&"front", PI], [&"front", 0.0]]:
			var f := Bout.new(30.0, 1.5)
			f.b.movement.reset(0.0, 1.5, fall[1])
			f.b.combat.last_hit_zone = &"head"
			DamageSystem._knock_down(f.b.combat, fall[0], 5.0, 1.0, true)
			f.run(60)
			if key == &"advance":
				f.a.commands.grapple = key
			else:
				f.a.commands.strike = key
			f.run(60)
			var state := f.sys.grapple.state
			lands[state] = true
			assert_true(GrappleData.is_ground_state(state), "%s, %s" % [key, fall])
			assert_eq(f.log.count(&"takedown"), 1)
			assert_lt(f.rounds.card.current().value(Scorecard.GRAPPLING, 0), 1.0, "%s into %s: only the time on top" % [key, state])
	assert_true(lands.has(&"guard") and lands.has(&"back") and lands.has(&"side_control"), "all three landings: %s" % [lands.keys()])
	var t := Bout.new(30.0, 0.8)
	t.run(40)
	t.sys.grapple.force_roll = 0.0
	t.a.commands.grapple = &"takedown"
	t.run(90)
	assert_eq(t.log.count(&"takedown"), 1)
	assert_ge(t.rounds.card.current().value(Scorecard.GRAPPLING, 0), Scorecard.TAKEDOWN, "a real takedown counts")


func test_a_downed_fighter_gets_up_in_peace() -> void:
	var f := Bout.new(1.0, 1.0)
	f.run(50)
	f.b.combat.daze = 48.0
	DamageSystem.on_clean_hit(f.b.combat, f.b.health, &"head", -1, 12.0, false, 100.0)
	assert_true(DamageSystem.is_down(f.b.combat) and not f.b.combat.ko, "knocked down")
	f.run(10)
	assert_eq(f.rounds.phase, FightManager.BELL)
	assert_eq(f.rounds.saved, 1, "saved by the bell")
	assert_true(f.until(FightManager.BREAK, 8.0))
	assert_eq(f.b.combat.down_state, &"")
	assert_eq(f.b.combat.daze, 0.0)
	assert_eq(f.b.combat.knockdowns, 1)


## What is going on in a fight right now, as far as the bell is concerned.
static func _situation(d: AIDuel) -> String:
	if DamageSystem.is_down(d.a.combat) or DamageSystem.is_down(d.b.combat):
		return "down"
	var g := d.combat.grapple
	if g.choke_active:
		return "choke"
	var what := String(g.state)
	for i in 2:
		if g.action_of(i) != &"":
			what += " " + String(g.action_of(i))
	for c: AIDuel.Combatant in [d.a, d.b]:
		if c.combat.strike != &"":
			what += " " + String(c.combat.phase)
		if c.combat.evade != &"":
			what += " evade"
	return what


## The bell rings in AI fights whenever something new is going on: a strike on its way, a shot,
## a clinch, every position on the ground with whatever they are trying there, a choke, a
## knockdown. Everybody is up, free and unhurt by it when the break starts.
func test_bell_in_the_middle_of_anything() -> void:
	var seen := {}
	var ids: Array[StringName] = [&"wrestler", &"bjj", &"striker"]
	for n in 6:
		var d := AIDuel.new(ids[n % 3], 1, ids[(n + 1) % 3], 1, 520 + n)
		d.rounds = FightManager.new()
		d.rounds.rounds = 1000
		d.rounds.round_seconds = 1000.0
		var bell_at := 0.0
		var what := ""
		var health := 0.0
		while not d.combat.fight_over and d.time < 150.0:
			var rests := d.rounds.phase == FightManager.BREAK
			d.step()
			d.rounds.skip()
			var now := d.a.health.head + d.a.health.body + d.b.health.head + d.b.health.body
			if d.rounds.event == FightManager.BELL:
				bell_at = d.time
			elif d.rounds.event == FightManager.BREAK:
				assert_lt(d.time - bell_at, 9.0, "%s: the way to the break" % what)
				assert_eq(d.combat.grapple.state, &"", what)
				assert_eq(d.combat.grapple.action_of(0), &"", what)
				assert_eq(d.combat.grapple.action_of(1), &"", what)
				for c: AIDuel.Combatant in [d.a, d.b]:
					assert_eq(c.combat.strike, &"", what)
					assert_eq(c.combat.down_state, &"", what)
					assert_eq(c.combat.g_state, &"", what)
			elif rests:
				assert_eq(now, health, "nobody is hurt in the break")
			elif d.rounds.live() and d.rounds.round_time > 1.0 and not seen.has(_situation(d)):
				what = _situation(d)
				seen[what] = true
				d.rounds.round_time = d.rounds.round_seconds
			health = now
	assert_gt(seen.size(), 30, "different situations")


# ------------------------------------------------------------------------------ the end

func test_rematch_starts_with_round_one() -> void:
	var d := AIDuel.new(&"striker", 1, &"bjj", 1, 3)
	d.rounds = FightManager.new()
	d.rounds.round_seconds = 3.0
	while d.rounds.round_no < 2:
		d.step()
		d.rounds.skip()
	d.a.health.body = 10.0
	d.step()
	d.combat.reset(d.a, d.b, 4)
	d.rounds.reset()
	assert_eq(d.rounds.round_no, 1)
	assert_eq(d.rounds.phase, FightManager.ROUND)
	assert_eq(d.rounds.card.tallies.size(), 1)
	assert_true(d.combat.in_play and d.combat.grapple.in_play)
	assert_eq(d.a.combat.stamina, 100.0, "full stamina, also after body shots in the last fight")


func test_decision_ends_the_fight() -> void:
	var f := Bout.new(2.0, 2.5)
	f.rounds.rounds = 1
	f.run(20)
	f.rounds.card.current().add(Scorecard.STRIKING, 1, 25.0)
	assert_true(f.until(&"decision"))
	assert_true(f.sys.fight_over)
	assert_eq(f.sys.method, &"decision")
	assert_eq(f.sys.winner, 1)
	assert_true(f.b.combat.won and f.a.combat.lost)
	assert_eq(f.rounds.card.verdict_text(), "Unanimous decision")
	assert_near(f.gap(), FightManager.DECISION_GAP, 0.3, "both wait in the middle")
	assert_eq(f.rounds.fade(), 0.0)


func test_draw_has_no_winner() -> void:
	var f := Bout.new(1.0, 2.5)
	f.rounds.rounds = 1
	assert_true(f.until(&"decision"))
	assert_true(f.sys.fight_over)
	assert_eq(f.sys.winner, -1)
	assert_false(f.a.combat.won or f.b.combat.won or f.a.combat.lost or f.b.combat.lost)
	assert_eq(f.rounds.card.verdict_text(), "Unanimous draw")


## A whole fight over three full rounds, AI against AI, up to the judges' decision.
func test_a_fight_goes_to_the_judges() -> void:
	# How a fight ends is up to the damage rules: take the first of these that nobody finishes.
	for seed in range(7000, 7012):
		var d := AIDuel.new(&"bjj", 0, &"bjj", 0, seed)
		var w := d.run_rounds()
		if d.combat.method != &"decision":
			continue
		assert_eq(d.rounds.round_no, 3)
		assert_near(d.combat.fight_time, 540.0, 0.1, "nine minutes of fighting")
		var c := d.rounds.card
		assert_eq(c.scored_rounds(), 3)
		assert_eq(w, c.winner)
		for j in Scorecard.JUDGES:
			var s := c.total(j)
			assert_ge(maxi(s.x, s.y), 28)
			assert_le(maxi(s.x, s.y), 30)
		return
	fail("no fight went the distance")


func test_the_same_seed_gives_the_same_fight() -> void:
	var cards: Array[String] = []
	for run in 2:
		var d := AIDuel.new(&"wrestler", 1, &"bjj", 1, 12)
		d.run_rounds(3, 15.0)
		var t := d.rounds.card.current()
		cards.append("%s %d %.4f %s %s" % [d.combat.method, d.rounds.round_no, d.combat.fight_time, t.points, t.scores])
	assert_eq(cards[0], cards[1])
