extends TestCase
## What an emptying tank takes away (StaminaSystem), that it never takes everything, and that nobody
## is emptied by light strikes. Measured over whole fights: tests/stamina_report.gd.

const DT := 1.0 / 60.0


class Fight:
	var a: TestCombatant
	var b: TestCombatant
	var sys := CombatSystem.new()
	var events: Array[CombatEvent] = []

	func _init(dist: float) -> void:
		a = TestCombatant.new(&"striker")
		b = TestCombatant.new(&"striker")
		a.movement.reset(0, 0, 0)
		b.movement.reset(0, dist, PI)
		sys.reset(a, b, 1)

	## One step on the spot.
	func step() -> void:
		sys.pre_step(DT, a, b)
		sys.post_step(DT, a, b)
		for e in sys.events:
			events.append(CombatEvent.new().copy_from(e))

	func run(seconds: float) -> void:
		for i in roundi(seconds / DT):
			step()


# --- the three steps --------------------------------------------------------------------

func test_nothing_is_lost_above_50() -> void:
	for c: Array[float] in _curves():
		assert_eq(StaminaSystem.curve(c, 100.0), StaminaSystem.curve(c, 50.0))


func test_the_steps_get_worse_without_jumps() -> void:
	for c: Array[float] in _curves():
		var falls := c[3] < c[0]
		var last := StaminaSystem.curve(c, 60.0)
		for k in 600:
			var v := StaminaSystem.curve(c, 60.0 - 0.1 * (k + 1))
			assert_true(v <= last + 1e-9 if falls else v >= last - 1e-9, "%s at %.1f" % [c, 60.0 - 0.1 * (k + 1)])
			assert_lt(absf(v - last), 0.02, "no jump")
			last = v


func test_the_limits_of_the_specification() -> void:
	# Under 50 a small loss of power, nothing else.
	assert_near(StaminaSystem.curve(StaminaSystem.POWER, 30.0), 0.88, 0.07)
	assert_near(StaminaSystem.curve(StaminaSystem.BURST, 30.0), 0.92, 0.06)
	assert_eq(StaminaSystem.curve(StaminaSystem.STRIKE_TIME, 30.0), 1.0)
	assert_eq(StaminaSystem.curve(StaminaSystem.ACCEL, 30.0), 1.0)
	# Under 25 slower strikes and feet.
	assert_gt(StaminaSystem.curve(StaminaSystem.STRIKE_TIME, 15.0), 1.1)
	assert_lt(StaminaSystem.curve(StaminaSystem.ACCEL, 15.0), 0.9)
	# Under 10 explosive actions are clearly weaker.
	assert_lt(StaminaSystem.curve(StaminaSystem.POWER, 5.0), 0.6)
	assert_lt(StaminaSystem.curve(StaminaSystem.BURST, 5.0), 0.6)
	assert_lt(StaminaSystem.curve(StaminaSystem.SPRINT, 5.0), 0.4)


# --- strikes ----------------------------------------------------------------------------

func test_power_is_decided_when_the_strike_starts() -> void:
	# The last fresh kick keeps its power although it empties the tank.
	var f := Fight.new(1.2)
	f.a.combat.stamina = 52.0
	f.a.commands.strike = &"head_kick"
	f.step()
	assert_lt(f.a.combat.stamina, 50.0)
	assert_eq(f.a.combat.power, 1.0)
	f.a.combat.stamina = 0.0
	f.run(0.2)
	assert_eq(f.a.combat.power, 1.0)


func test_an_empty_strike_stuns_for_a_shorter_time() -> void:
	var stun: Array[float] = []
	for stamina: float in [100.0, 0.0]:
		var f := Fight.new(1.0)
		f.a.combat.stamina = stamina
		f.a.commands.strike = &"cross"
		while f.events.is_empty() and f.sys.fight_time < 2.0:
			f.step()
		if assert_eq(f.events.size(), 1):
			stun.append(f.b.combat.hitstun)
	assert_close(stun[1], stun[0] * StaminaSystem.POWER[3], 3)


func test_combinations_stop_flowing() -> void:
	# Time from the first to the second strike of a one-two.
	var gaps: Array[float] = []
	for stamina: float in [100.0, 5.0]:
		var f := Fight.new(3.0)
		f.a.combat.stamina = stamina
		f.a.commands.strike = &"jab"
		f.step()
		var t := 0.0
		f.a.commands.strike = &"cross"
		while f.a.combat.strike != &"cross" and t < 2.0:
			f.step()
			t += DT
		assert_lt(t, 2.0, "the second press is not lost")
		gaps.append(t)
	assert_gt(gaps[1], gaps[0] * 1.8)


func test_no_strike_locks_a_fighter_for_too_long() -> void:
	# The worst case: empty, rocked, the same kick again and again without a pause.
	var f := Fight.new(3.0)
	for n in 8:
		f.a.combat.stamina = 0.0
		f.a.commands.strike = &"spin_kick"
		f.step()
		assert_le(f.a.combat.time_scale, StrikeSystem.MAX_TIME_SCALE)
		while f.a.combat.strike != &"":
			f.step()


# --- everything still works at 0 ----------------------------------------------------------

func test_nothing_is_switched_off_at_zero() -> void:
	for id: StringName in StrikeData.STRIKE_IDS:
		var f := Fight.new(3.0)
		f.a.combat.stamina = 0.0
		f.a.commands.strike = id
		f.step()
		assert_eq(f.a.combat.strike, id)
	var g := Fight.new(1.0)
	g.a.combat.stamina = 0.0
	g.a.commands.block = true
	g.run(0.2)
	assert_ge(g.a.combat.guard, DefenseSystem.BLOCK_THRESHOLD, "the guard still stops strikes")
	g.b.commands.strike = &"cross"
	g.run(0.5)
	assert_eq(g.events[0].type if not g.events.is_empty() else &"", &"blocked")
	var h := Fight.new(1.0)
	h.a.combat.stamina = 0.0
	h.a.commands.evade = &"duck"
	h.step()
	assert_eq(h.a.combat.evade, &"duck")
	var k := Fight.new(1.2)
	k.a.combat.stamina = 0.0
	k.a.commands.grapple = &"takedown"
	k.step()
	assert_true(k.sys.grapple.is_shooting(0), "still shoots")
	var w := Fight.new(3.0)
	w.a.combat.stamina = 0.0
	w.a.combat.regen_delay = 10.0
	w.step()
	assert_gt(w.a.modifiers.speed_mul, 0.75)
	assert_gt(w.a.modifiers.accel_mul, 0.5)


func test_the_sprint_fades_to_walking_speed() -> void:
	var speeds: Array[float] = []
	for sprint: float in [1.0, 0.0]:
		var m := FighterMovement.new()
		m.reset(0, 0, 0)
		var mods := MoveModifiers.new()
		mods.sprint = sprint
		for i in 60:
			m.step(DT, MoveIntent.new().set_to(0, 1, true), 0, 100, mods)
		speeds.append(m.speed())
	assert_close(speeds[0], FighterMovement.FAST_SPEED, 4)
	assert_close(speeds[1], FighterMovement.FORWARD_SPEED, 4)


func test_tired_feet_start_slowly_but_stop_as_quickly() -> void:
	var mods := MoveModifiers.new()
	mods.accel_mul = StaminaSystem.ACCEL[3]
	var m := FighterMovement.new()
	m.reset(0, 0, 0)
	m.step(DT, MoveIntent.new().set_to(0, 1), 0, 100, mods)
	assert_close(m.speed(), FighterMovement.ACCELERATION * StaminaSystem.ACCEL[3] * DT, 5)
	m.vz = 2.0
	m.step(DT, MoveIntent.new().set_to(0, 0), 0, 100, mods)
	assert_close(m.speed(), 2.0 - FighterMovement.DECELERATION * DT, 5)


# --- breath -----------------------------------------------------------------------------

func test_an_emptied_fighter_gets_his_breath_back_later_and_slower() -> void:
	var times: Array[float] = []
	for stamina: float in [40.0, 6.0]:
		var f := Fight.new(3.0)
		f.a.combat.stamina = stamina
		f.a.commands.strike = &"jab"
		f.step()
		while f.a.combat.strike != &"":
			f.step()
		var s0 := f.a.combat.stamina
		var t := 0.0
		while f.a.combat.stamina < s0 + 15.0 and t < 20.0:
			f.step()
			t += DT
		times.append(t)
	assert_gt(times[1], times[0] * 1.5)
	assert_lt(times[1], 6.0, "but it does come back")


func test_resting_early_pays() -> void:
	# The same 20 s: hammering until empty against threes with a rest. Damage into a standing target.
	var dealt: Array[float] = []
	for rests: bool in [false, true]:
		var f := Fight.new(1.0)
		var n := 0
		var resting := false
		while f.sys.fight_time < 20.0:
			f.b.health.reset()
			f.b.combat.daze = 0.0
			var s := f.a.combat
			if rests and n > 0 and n % 3 == 0 and s.strike == &"" and not resting:
				resting = true
			if resting and s.stamina >= 60.0:
				resting = false
				n = 0
			if not resting and (s.strike == &"" or StrikeSystem.can_start_queued(s)) and not (rests and n >= 3):
				f.a.commands.strike = &"cross" if n % 2 == 0 else &"lead_hook"
				n += 1
			f.step()
		var late := 0.0
		for e in f.events:
			late += e.damage
		dealt.append(late / maxf(1.0, f.events.size()))
	assert_gt(dealt[1], dealt[0] * 1.8, "damage per strike %.1f rested, %.1f hammering" % [dealt[1], dealt[0]])


# --- guard ------------------------------------------------------------------------------

func test_a_tired_guard_sinks_and_lets_more_through() -> void:
	var chip: Array[float] = []
	for stamina: float in [100.0, 0.0]:
		var f := Fight.new(1.0)
		f.b.combat.stamina = stamina
		f.b.combat.regen_delay = 10.0
		f.b.commands.block = true
		f.run(0.3)
		assert_close(f.b.combat.guard, 1.0 if stamina > 0.0 else DefenseSystem.GUARD_CAP[3], 6)
		f.a.commands.strike = &"cross"
		f.run(0.5)
		if assert_eq(f.events.size(), 1):
			chip.append(f.events[0].damage)
	assert_close(chip[1] / chip[0], DefenseSystem.CHIP[3] / DefenseSystem.CHIP[0], 3)


# --- nobody is emptied by light strikes ----------------------------------------------------

func test_light_strikes_cannot_empty_the_guard() -> void:
	# A minute of jabs into the guard, thrown by someone who never tires.
	var f := Fight.new(1.0)
	f.b.commands.block = true
	var low := 100.0
	while f.sys.fight_time < 60.0:
		f.a.combat.stamina = 100.0
		f.a.commands.strike = &"jab"
		f.step()
		f.b.movement.reset(0, 1.0, PI)
		low = minf(low, f.b.combat.stamina)
	assert_gt(f.events.size(), 60)
	assert_ge(low, StaminaSystem.LIGHT_FLOOR)


func test_light_body_shots_leave_something() -> void:
	var f := Fight.new(1.0)
	var low := 100.0
	while f.sys.fight_time < 60.0:
		f.a.combat.stamina = 100.0
		f.b.health.reset()
		f.a.commands.strike = &"jab"
		f.a.commands.body_level = true
		f.step()
		f.b.movement.reset(0, 1.0, PI)
		low = minf(low, f.b.combat.stamina)
	assert_gt(f.events.size(), 60)
	assert_ge(low, StaminaSystem.LIGHT_FLOOR)


func test_only_hard_strikes_hold_up_the_breath() -> void:
	for id: StringName in [&"jab", &"rear_hook"]:
		var f := Fight.new(1.0)
		f.b.combat.stamina = 60.0
		f.b.commands.block = true
		f.run(0.2)
		f.a.commands.strike = id
		while f.events.is_empty() and f.sys.fight_time < 2.0:
			f.step()
		assert_eq(f.events[0].type, &"blocked")
		if id == &"jab":
			assert_eq(f.b.combat.regen_delay, 0.0)
		else:
			assert_gt(f.b.combat.regen_delay, 0.5)


func test_an_exhausted_attacker_hardly_drains_the_guard() -> void:
	var drained: Array[float] = []
	for stamina: float in [100.0, 0.0]:
		var f := Fight.new(1.0)
		f.b.commands.block = true
		f.run(0.2)
		f.a.combat.stamina = stamina
		f.a.commands.strike = &"cross"
		f.run(1.0)
		if assert_eq(f.events.size(), 1):
			drained.append(f.events[0].stamina_damage)
	assert_close(drained[1], drained[0] * StaminaSystem.POWER[3], 5)


# --- the same for both corners ------------------------------------------------------------

func test_the_rules_are_the_same_in_both_corners() -> void:
	for stamina: float in [100.0, 40.0, 18.0, 4.0]:
		var f := Fight.new(3.0)
		for c: TestCombatant in [f.a, f.b]:
			c.combat.stamina = stamina
			c.commands.strike = &"rear_hook"
		f.step()
		assert_eq(f.a.combat.time_scale, f.b.combat.time_scale)
		assert_eq(f.a.combat.power, f.b.combat.power)
		assert_eq(f.a.combat.stamina, f.b.combat.stamina)
		assert_eq(f.a.modifiers.speed_mul, f.b.modifiers.speed_mul)
		assert_eq(f.a.modifiers.accel_mul, f.b.modifiers.accel_mul)


# --- takedowns ----------------------------------------------------------------------------

func test_a_tired_shot_rarely_succeeds() -> void:
	var chance: Array[float] = []
	for stamina: float in [100.0, 2.0]:
		var f := Fight.new(0.8)
		f.sys.grapple.debug_enter(&"clinch", 0, f.a, f.b)
		f.a.combat.stamina = stamina
		chance.append(f.sys.grapple._takedown_chance(0))
	assert_lt(chance[1], chance[0] * 0.5)


static func _curves() -> Array:
	return [StaminaSystem.POWER, StaminaSystem.STRIKE_TIME, StaminaSystem.BURST, StaminaSystem.SPRINT,
		StaminaSystem.ACCEL, StaminaSystem.MOVE, StaminaSystem.BREATH, StaminaSystem.BREATH_PAUSE,
		StaminaSystem.GRIP, DefenseSystem.CHIP, DefenseSystem.GUARD_CAP]
