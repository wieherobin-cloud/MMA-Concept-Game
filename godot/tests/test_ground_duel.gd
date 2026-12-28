extends TestCase
## The position duel on the ground: transitions with a direction, blocking them, counters,
## follow-ups and what holding a block costs (docs/phase5_grappling.md, section 3).

const DT := 1.0 / 60.0

var events: Array[CombatEvent] = []


class Pair:
	var a: TestCombatant
	var b: TestCombatant
	var sys := CombatSystem.new()

	var g: GrappleSystem:
		get:
			return sys.grapple


## a on top of b in `state`; every unblocked transition goes through (force_roll 0).
func _pair(state: StringName, a_id: StringName = &"bjj", b_id: StringName = &"bjj") -> Pair:
	var p := Pair.new()
	p.a = TestCombatant.new(a_id)
	p.b = TestCombatant.new(b_id)
	p.sys.reset(p.a, p.b, 1)
	p.a.movement.reset(0.0, 0.0, 0.0)
	p.b.movement.reset(0.0, 0.8, PI)
	p.g.force_roll = 0.0
	p.g.debug_enter(state, 0, p.a, p.b)
	events.clear()
	return p


func _step(p: Pair, n: int = 1) -> void:
	for i in n:
		p.sys.pre_step(DT, p.a, p.b)
		p.sys.post_step(DT, p.a, p.b)
		for e in p.sys.events:
			events.append(CombatEvent.new().copy_from(e))


func _run(p: Pair, seconds: float) -> void:
	_step(p, int(ceil(seconds / DT - 1e-6)))


func _event(type: StringName) -> CombatEvent:
	for e in events:
		if e.type == type:
			return e
	return null


func _go(c: TestCombatant, dir: StringName) -> void:
	c.commands.grapple = &"advance"
	c.commands.grapple_dir = dir


func _hold(c: TestCombatant, dir: StringName) -> void:
	c.commands.block = dir != &""
	c.commands.deny = dir


func test_transition_shows_its_direction_and_can_be_blocked_in_time() -> void:
	var p := _pair(&"half_guard")
	_go(p.a, GrappleData.LEFT)
	_step(p)
	assert_eq(p.g.action_of(0), &"advance")
	assert_eq(p.a.combat.g_dir, GrappleData.LEFT, "the opponent can see where it goes")
	assert_true(p.a.combat.g_open)
	assert_eq(p.a.commands.grapple_dir, &"", "consumed")
	_run(p, 0.3)
	_hold(p.b, GrappleData.LEFT)
	var before := p.a.combat.stamina
	_run(p, GrappleData.DENY_HOLD + DT)
	var e := _event(&"denied")
	assert_true(e != null, "same direction in time: blocked")
	if e == null:
		return
	assert_eq(e.attacker, 1, "credited to the blocker")
	assert_eq(e.strike, &"advance")
	assert_true(e.counter, "taken up after it started: timed")
	assert_lt(p.a.combat.stamina, before - GrappleData.DENIED_COST + 0.01, "costs the blocked fighter")
	_run(p, 1.0)
	assert_eq(p.g.state, &"half_guard", "stays where it was")
	assert_eq(p.a.combat.g_dir, &"")


func test_wrong_direction_and_late_block_do_not_stop_it() -> void:
	var p := _pair(&"half_guard")
	_go(p.a, GrappleData.LEFT)
	_hold(p.b, GrappleData.RIGHT)
	_run(p, 1.3)
	assert_eq(p.g.state, &"side_control", "wrong side")
	assert_true(_event(&"denied") == null)

	var q := _pair(&"half_guard")
	_go(q.a, GrappleData.LEFT)
	_step(q)
	_run(q, q.g.action_len_of(0) * GrappleData.DENY_UNTIL)
	assert_false(q.a.combat.g_open, "cannot be stopped any more")
	_hold(q.b, GrappleData.LEFT)
	_run(q, 0.5)
	assert_eq(q.g.state, &"side_control", "too late")


func test_wrong_side_helps_and_striking_opens_the_way() -> void:
	# The number drawn lies between the plain chance and the chance with the bonus.
	var plain := GrappleSystem.advance_chance(FighterAttributes.ARCHETYPES[&"bjj"].attributes,
			FighterAttributes.ARCHETYPES[&"bjj"].attributes, false, false)
	for c: Array in [[&"", false, false], [GrappleData.RIGHT, false, true], [&"", true, true]]:
		var p := _pair(&"half_guard")
		if c[1]:
			p.g.debug_enter(&"guard", 0, p.a, p.b)
			p.g.force_roll = plain - GrappleData.ADVANCE_GUARD_PENALTY + 0.05
		else:
			p.g.force_roll = plain + 0.05
		var from := p.g.state
		_go(p.a, GrappleData.LEFT)
		_step(p)
		_hold(p.b, c[0])
		if c[1]:
			p.b.commands.strike = &"jab"  # punches from the guard while he passes
		_run(p, 1.4)
		assert_eq(p.g.state != from, c[2], "block %s, striking %s" % [c[0], c[1]])


func test_block_held_before_the_start_works_without_a_counter() -> void:
	var p := _pair(&"mount")
	_hold(p.a, GrappleData.RIGHT)  # the top holds him down as well
	_run(p, 0.3)
	_go(p.b, GrappleData.RIGHT)
	_step(p)
	assert_eq(p.g.action_of(1), &"escape")
	_run(p, GrappleData.DENY_FROM - DT)
	assert_true(_event(&"denied") != null, "guessed right")
	assert_false(_event(&"denied").counter, "but not timed")
	assert_eq(p.g.counter_of(0), 0.0)
	assert_gt(p.g.recover_of(1), GrappleData.DENIED_TIME - 2.0 * DT)
	assert_lt(p.g.recover_of(1), GrappleData.DENIED_TIME + DT)


func test_counter_window_makes_the_own_transition_faster_and_free() -> void:
	var p := _pair(&"mount")
	_go(p.a, GrappleData.LEFT)
	_run(p, 0.3)
	_hold(p.b, GrappleData.LEFT)
	_run(p, 0.12)
	assert_true(_event(&"denied") != null and _event(&"denied").counter)
	assert_gt(p.b.combat.g_counter, 0.8)
	var stamina := p.b.combat.stamina
	_hold(p.b, &"")
	_go(p.b, GrappleData.RIGHT)
	_step(p)
	assert_eq(p.g.action_of(1), &"escape")
	assert_near(p.b.combat.stamina, stamina, 0.01, "a counter is free")
	assert_near(p.g.action_len_of(1), GrappleSystem.transition_time(&"escape", p.b.attributes, stamina)
			* GrappleData.COUNTER_TIME_MUL, 0.001)
	assert_eq(p.b.combat.g_counter, 0.0, "used up")
	# The blocked fighter is off balance: he cannot block the counter at once.
	_hold(p.a, GrappleData.RIGHT)
	_step(p)
	assert_eq(p.g.deny_of(0), &"")
	_run(p, 1.0)
	assert_eq(p.g.state, &"half_guard", "out of the mount")


func test_get_up_and_sweep_are_blocked_up_and_down() -> void:
	for c: Array in [[&"clinch", &"getup", GrappleData.UP], [&"takedown", &"sweep", GrappleData.DOWN]]:
		var p := _pair(&"guard")
		p.b.commands.grapple = c[0]
		_step(p)
		assert_eq(p.g.action_of(1), c[1])
		assert_eq(p.b.combat.g_dir, c[2])
		_run(p, 0.2)
		_hold(p.a, c[2])
		_run(p, 0.2)
		assert_true(_event(&"denied") != null, "%s blocked" % c[1])
		_run(p, 1.0)
		assert_eq(p.g.state, &"guard")
		assert_eq(p.g.top, 0)


func test_holding_a_block_costs_stamina_and_opens_the_head() -> void:
	var p := _pair(&"mount")
	p.b.commands.block = true
	_run(p, 0.4)
	assert_gt(p.b.combat.guard, 0.9, "block alone covers the head")
	_hold(p.b, GrappleData.LEFT)
	_run(p, 0.5)
	assert_lt(p.b.combat.guard, 0.1, "the hands are busy")
	var s := p.b.combat.stamina
	_run(p, 1.0)
	assert_near(s - p.b.combat.stamina, GrappleData.DENY_DRAIN, 0.2)
	p.b.combat.stamina = GrappleData.DENY_MIN_STAMINA - 0.5
	_step(p)
	assert_eq(p.g.deny_of(1), &"", "too tired to hold him")


func test_follow_up_press_chains_the_next_transition() -> void:
	var p := _pair(&"guard")
	_go(p.a, GrappleData.LEFT)
	_step(p)
	var first := p.g.action_len_of(0)
	_run(p, 0.3)
	_go(p.a, GrappleData.RIGHT)
	_run(p, first - 0.3 + DT)
	assert_eq(p.g.state, &"half_guard")
	_step(p)
	assert_eq(p.g.action_of(0), &"advance", "follows up at once")
	assert_eq(p.a.combat.g_dir, GrappleData.RIGHT)
	assert_lt(p.g.action_len_of(0), first)
	_run(p, first)
	assert_eq(p.g.state, &"side_control", "two positions in one go")
	# Blocked: the follow-up is lost as well.
	var q := _pair(&"guard")
	_go(q.a, GrappleData.LEFT)
	_run(q, 0.3)
	_go(q.a, GrappleData.RIGHT)
	_hold(q.b, GrappleData.LEFT)
	_run(q, 1.5)
	assert_eq(q.g.state, &"guard")
	assert_eq(q.g.action_of(0), &"")


func test_press_during_the_own_strike_is_not_lost() -> void:
	var p := _pair(&"half_guard")
	p.a.commands.strike = &"jab"
	_step(p)
	var left := p.g.action_len_of(0)
	_run(p, left - 0.15)
	_go(p.a, GrappleData.RIGHT)
	_run(p, 0.25)
	assert_eq(p.g.action_of(0), &"advance")
	assert_eq(p.a.combat.g_dir, GrappleData.RIGHT)


func test_skill_stamina_and_pace_set_the_speed() -> void:
	var wre: Dictionary = FighterAttributes.ARCHETYPES[&"wrestler"].attributes
	var str: Dictionary = FighterAttributes.ARCHETYPES[&"striker"].attributes
	var bjj: Dictionary = FighterAttributes.ARCHETYPES[&"bjj"].attributes
	assert_lt(GrappleSystem.transition_time(&"advance", wre, 100.0),
			GrappleSystem.transition_time(&"advance", str, 100.0) - 0.2)
	assert_lt(GrappleSystem.transition_time(&"sweep", bjj, 100.0),
			GrappleSystem.transition_time(&"sweep", wre, 100.0) - 0.05, "the BJJ fighter is quicker from below")
	assert_gt(GrappleSystem.transition_time(&"advance", wre, 0.0),
			GrappleSystem.transition_time(&"advance", wre, 100.0) * 1.2)
	var p := _pair(&"half_guard")
	p.a.commands.grapple_pace = 0.5
	_go(p.a, GrappleData.LEFT)
	_step(p)
	assert_near(p.g.action_len_of(0), 2.0 * GrappleSystem.transition_time(&"advance", bjj, 100.0), 0.01)


func test_no_side_given_picks_one_and_same_seed_same_result() -> void:
	var seen := {}
	for seed in 12:
		var dirs: Array[StringName] = []
		for k in 2:
			var p := _pair(&"half_guard")
			p.g.reset(seed)
			p.g.debug_enter(&"half_guard", 0, p.a, p.b)
			_go(p.a, &"")
			_step(p)
			dirs.append(p.g.dir_of(0))
		assert_eq(dirs[0], dirs[1])
		seen[dirs[0]] = true
	assert_true(seen.has(GrappleData.LEFT) and seen.has(GrappleData.RIGHT), "both sides come up")


## Block + stick on the pad blocks a direction; it must not start an escape of his own.
func test_block_plus_stick_starts_nothing_on_the_ground_but_fights_the_hands() -> void:
	var p := _pair(&"mount")
	p.b.commands.block = true
	p.b.commands.deny = GrappleData.LEFT
	p.b.commands.evade = &"duck"
	p.b.commands.evade_grapple = &"advance"
	_step(p)
	assert_eq(p.g.action_of(1), &"")
	assert_eq(p.g.deny_of(1), GrappleData.LEFT)
	var q := _pair(&"back")
	q.a.commands.grapple = &"advance"
	_run(q, 1.0)
	assert_true(q.g.choke_active)
	q.b.commands.block = true
	q.b.commands.deny = GrappleData.LEFT
	q.b.commands.evade = &"duck"
	q.b.commands.evade_grapple = &"advance"
	_step(q)
	assert_eq(q.g.action_of(1), &"hand_fight")
