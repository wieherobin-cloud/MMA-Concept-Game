extends TestCase
## The clinch in motion: pushing, the fence, turning off it, the fight for the grip
## (docs/clinch_kaefig.md).

const DT := 1.0 / 60.0


class Duel:
	var a: TestCombatant
	var b: TestCombatant
	var sys := CombatSystem.new()
	var bounds := OctagonBounds.new(4.6)
	var events: Array[CombatEvent] = []
	## Longest way of a fighter in one step and the closest they came (m).
	var jump := 0.0
	var closest := INF
	var farthest_out := INF

	var g: GrappleSystem:
		get:
			return sys.grapple


## a in the clinch as control at (x, z) facing +Z, b in front of it.
func _clinch(x: float = 0.0, z: float = 0.0, a_id: StringName = &"striker", b_id: StringName = &"striker",
		control: int = 0) -> Duel:
	var f := Duel.new()
	f.a = TestCombatant.new(a_id)
	f.b = TestCombatant.new(b_id)
	f.sys.reset(f.a, f.b, 1)
	f.a.movement.reset(x, z, 0.0)
	f.b.movement.reset(x, z + 0.7, PI)
	f.g.debug_enter(&"clinch", control, f.a, f.b)
	_run(f, 0.6)
	f.jump = 0.0
	f.closest = INF
	return f


func _step(f: Duel) -> void:
	f.sys.step(DT, f.a, f.b, f.bounds)
	for c: TestCombatant in [f.a, f.b]:
		var m := c.movement
		f.jump = maxf(f.jump, Vector2(m.x - m.prev_x, m.z - m.prev_z).length())
		f.farthest_out = minf(f.farthest_out, f.bounds.distance_to_fence(m.x, m.z))
	f.closest = minf(f.closest, _dist(f))
	for e in f.sys.events:
		f.events.append(CombatEvent.new().copy_from(e))


func _run(f: Duel, seconds: float) -> void:
	for i in int(ceil(seconds / DT - 1e-6)):
		_step(f)


func _dist(f: Duel) -> float:
	return Vector2(f.a.movement.x - f.b.movement.x, f.a.movement.z - f.b.movement.z).length()


func _count(f: Duel, type: StringName, attacker: int) -> int:
	var n := 0
	for e in f.events:
		if e.type == type and e.attacker == attacker:
			n += 1
	return n


## a presses b against the +Z fence.
func _pinned(a_id: StringName = &"striker", b_id: StringName = &"striker", control: int = 0) -> Duel:
	var f := _clinch(0.0, 3.0, a_id, b_id, control)
	f.a.commands.push = Vector2(0.0, 1.0)
	_run(f, 2.0)
	assert_eq(f.g.cage, 1, "b is pinned")
	return f


func test_without_a_push_nobody_moves() -> void:
	var f := _clinch()
	var x := f.a.movement.z
	_run(f, 2.0)
	assert_near(f.a.movement.z, x, 2e-3)
	assert_near(f.a.movement.vz, 0.0, 1e-6)


func test_pushing_drives_the_opponent_to_the_fence_and_pins_him() -> void:
	var f := _clinch()
	f.a.commands.push = Vector2(0.0, 1.0)
	_run(f, 1.0)
	assert_gt(f.a.movement.z, 0.4, "they move")
	assert_gt(f.a.movement.vz, 0.5, "the feet know it")
	assert_eq(f.g.cage, -1)
	_run(f, 5.0)
	assert_eq(f.g.cage, 1)
	assert_eq(f.a.combat.g_cage, &"pressing")
	assert_eq(f.b.combat.g_cage, &"pinned")
	assert_eq(_count(f, &"cage", 0), 1, "announced once")
	assert_near(f.bounds.distance_to_fence(f.b.movement.x, f.b.movement.z), GrappleData.CAGE_GAP, 0.01)
	assert_near(absf(f.b.movement.yaw), PI, 0.02, "his back is on the fence")
	assert_near(_dist(f), GrappleData.CLINCH_DISTANCE, 0.01)
	assert_lt(f.jump, 0.03, "no jumps")


func test_a_push_to_the_side_turns_the_pair_and_works_for_both_roles() -> void:
	for control in 2:
		for push: Vector2 in [Vector2(1.0, 0.0), Vector2(-0.7, 0.7), Vector2(0.4, 0.9)]:
			var f := _clinch(0.0, 0.0, &"striker", &"striker", control)
			f.a.commands.push = push
			_run(f, 8.0)
			assert_eq(f.g.cage, 1, "%s %s" % [control, push])
			assert_lt(f.jump, 0.05)
			assert_gt(f.closest, GrappleData.CLINCH_DISTANCE - 0.02)
			assert_ge(f.farthest_out, GrappleData.CAGE_GAP - 1e-3)


func test_equal_pushes_cancel_and_the_stronger_wrestler_wins() -> void:
	var f := _clinch(0.0, 0.0, &"wrestler", &"striker", 1)
	f.a.commands.push = Vector2(0.0, 1.0)
	f.b.commands.push = Vector2(0.0, -1.0)
	_run(f, 2.0)
	assert_gt(f.a.movement.z, 0.15, "the wrestler moves the striker")
	var e := _clinch(0.0, 0.0, &"striker", &"striker", 0)
	e.a.commands.push = Vector2(0.0, 1.0)
	_run(e, 2.0)
	assert_gt(e.a.movement.z, f.a.movement.z, "against nobody it goes faster")


func test_letting_go_lets_him_walk_off_the_fence() -> void:
	var f := _pinned()
	f.b.commands.push = Vector2(0.0, -1.0)
	_run(f, 1.5)
	assert_eq(f.g.cage, 1, "held there while a leans in as hard")
	f.a.commands.push = Vector2.ZERO
	_run(f, 1.5)
	assert_eq(f.g.cage, -1)
	assert_eq(f.b.combat.g_cage, &"")


func test_turn_swaps_the_places_at_the_fence() -> void:
	for dir: StringName in [&"left", &"right"]:
		for control in 2:
			var f := _pinned(&"striker", &"striker", control)
			f.g.force_roll = 0.0
			f.jump = 0.0
			f.closest = INF
			f.b.commands.grapple = &"advance"
			f.b.commands.grapple_dir = dir
			f.b.commands.push = Vector2(0.0, 1.0)
			_step(f)
			assert_eq(f.b.combat.g_action, &"turn")
			assert_eq(f.b.combat.g_dir, dir, "it can be read")
			_run(f, 2.6)
			assert_eq(_count(f, &"turn", 1), 1)
			assert_eq(f.g.cage, 0, "now a is pinned (%s, control %d)" % [dir, control])
			assert_eq(f.g.role_of(1), &"control")
			assert_lt(f.jump, 0.06, "the pair swings round, nobody jumps")
			assert_gt(f.closest, GrappleData.CLINCH_DISTANCE - 0.03)
			assert_ge(f.farthest_out, GrappleData.CAGE_GAP - 1e-3)


func test_turn_can_be_blocked_and_leaves_him_open() -> void:
	var f := _pinned()
	f.g.force_roll = 0.0
	f.b.commands.grapple = &"advance"
	f.b.commands.grapple_dir = &"left"
	_run(f, 0.3)
	f.a.commands.block = true
	f.a.commands.deny = &"left"
	_run(f, 0.3)
	assert_eq(_count(f, &"denied", 0), 1)
	assert_gt(f.g.recover_of(1), 0.0)
	assert_gt(f.g.counter_of(0), 0.0, "timed")
	assert_eq(f.g.cage, 1)
	f.b.commands.grapple = &"takedown"
	_step(f)
	assert_eq(f.g.action_of(1), &"", "off balance")


func test_held_fighter_takes_the_better_grip() -> void:
	var f := _clinch()
	f.g.force_roll = 0.0
	f.a.commands.grapple = &"advance"
	_step(f)
	assert_eq(f.g.action_of(0), &"", "control has nothing to gain")
	_run(f, 0.5)
	var az := f.a.movement.z
	f.b.commands.grapple = &"advance"
	_run(f, 1.6)
	assert_eq(f.g.role_of(1), &"control")
	assert_eq(f.g.state, &"clinch")
	assert_near(f.a.movement.z, az, 0.05, "they stay where they are")
	assert_lt(f.jump, 0.03)


func test_fence_changes_strikes_trips_and_breaks() -> void:
	var dmg := {}
	for who in 2:
		for at_cage: bool in [false, true]:
			var f := _pinned() if at_cage else _clinch()
			var att := f.a if who == 0 else f.b
			f.a.combat.stamina = 100.0
			f.b.combat.stamina = 100.0
			f.events.clear()
			att.commands.strike = &"jab"
			_run(f, 0.5)
			for e in f.events:
				if e.type == &"hit":
					dmg[[who, at_cage]] = e.damage
	assert_near(dmg[[0, true]] / dmg[[0, false]], GrappleData.PRESS_STRIKE_MUL, 0.01)
	assert_near(dmg[[1, true]] / dmg[[1, false]], GrappleData.PINNED_STRIKE_MUL, 0.01)
	var chance := {}
	for id: StringName in [&"takedown", &"clinch"]:
		for who in 2:
			for at_cage: bool in [false, true]:
				var f := _pinned() if at_cage else _clinch()
				f.a.combat.stamina = 100.0
				f.b.combat.stamina = 100.0
				f.g.force_roll = 0.99
				f.a.commands.push = Vector2.ZERO  # (pressing, a would go for the legs)
				_step(f)
				(f.a if who == 0 else f.b).commands.grapple = id
				_run(f, 0.4)
				chance[[id, who, at_cage]] = f.g.last_chance
	assert_gt(chance[[&"takedown", 0, true]], chance[[&"takedown", 0, false]] + 0.08)
	assert_lt(chance[[&"takedown", 1, true]], chance[[&"takedown", 1, false]] - 0.1)
	assert_lt(chance[[&"clinch", 1, true]], chance[[&"clinch", 1, false]] - 0.15)


func test_leaning_wears_down_but_empties_nobody() -> void:
	var f := _pinned()
	f.a.combat.stamina = 60.0
	f.b.combat.stamina = 60.0
	_run(f, 4.0)
	assert_lt(f.a.combat.stamina, 57.0)
	assert_lt(f.b.combat.stamina, f.a.combat.stamina, "the pinned one pays more")
	f.a.combat.stamina = 26.0
	f.b.combat.stamina = 12.0
	_run(f, 3.0)
	assert_ge(f.a.combat.stamina, StaminaSystem.LIGHT_FLOOR - 1e-6)
	assert_ge(f.b.combat.stamina, 12.0 - 1e-6)


func test_break_and_trip_at_the_fence_have_room() -> void:
	var f := _pinned()
	f.g.force_roll = 0.0
	f.jump = 0.0
	f.b.commands.grapple = &"clinch"
	_run(f, 0.5)
	assert_eq(f.g.state, &"")
	assert_eq(f.g.cage, -1)
	assert_lt(f.jump, 0.3)
	assert_ge(f.farthest_out, FighterMovement.BODY_RADIUS - 1e-3)
	var t := _pinned()
	t.g.force_roll = 0.0
	t.jump = 0.0
	t.a.commands.push = Vector2.ZERO  # (pressing, a would go for the legs)
	_step(t)
	t.a.commands.grapple = &"takedown"
	_run(t, 0.6)
	assert_eq(t.g.state, &"takedown")
	_run(t, 0.7)
	assert_true(t.g.on_ground())
	assert_lt(t.jump, 0.04, "slides off the fence evenly")
	assert_ge(t.bounds.distance_to_fence(t.b.movement.x, t.b.movement.z), GrappleData.ANCHOR_FENCE_MARGIN - 0.03)


func test_referee_waits_for_nothing_to_happen() -> void:
	var f := _pinned()
	_run(f, GrappleData.CLINCH_IDLE_TIME - 2.0)
	assert_eq(f.g.state, &"clinch")
	f.a.commands.strike = &"body_kick"
	_run(f, 4.0)
	assert_eq(f.g.state, &"clinch", "a clean knee gives them more time")
	_run(f, GrappleData.CLINCH_IDLE_TIME)
	assert_eq(f.g.state, &"")
	assert_eq(_count(f, &"clinch_break", -1), 1)


func test_ai_presses_to_the_fence_and_the_pinned_one_turns_off_it() -> void:
	var pinned := 0
	var turned := 0
	for seed in 20:
		var d := AIDuel.new(&"wrestler", 1, &"bjj", 1, seed)
		d.a.movement.reset(0.0, 2.6, 0.0)
		d.b.movement.reset(0.0, 3.3, PI)
		d.combat.grapple.debug_enter(&"clinch", 0, d.a, d.b)
		for i in 1200:
			d.step()
			for e: CombatEvent in d.combat.events:
				if e.type == &"cage" and e.attacker == 0:
					pinned += 1
				elif e.type == &"turn" and e.strike == &"cage":
					turned += 1
			if d.combat.grapple.state != &"clinch":
				break
	assert_gt(pinned, 5, "the wrestler gets him to the fence")
	assert_gt(turned, 0, "and now and then he turns the wrestler round")


func test_the_same_strike_over_and_over_gets_weaker_in_the_clinch() -> void:
	var f := _clinch()
	var damage: Array[float] = []
	for id: StringName in [&"body_kick", &"body_kick", &"body_kick", &"body_kick", &"jab", &"body_kick"]:
		f.events.clear()
		f.a.combat.stamina = 100.0
		f.a.commands.strike = id
		_step(f)
		f.a.commands.strike = &""
		_run(f, 0.65)
		for e in f.events:
			if e.type == &"hit" and e.attacker == 0:
				damage.append(e.damage)
	assert_eq(damage.size(), 6)
	assert_near(damage[1], damage[0], 1e-3, "twice is free")
	assert_lt(damage[2], damage[1], "the third is weaker")
	assert_lt(damage[3], damage[2], "the fourth even more")
	assert_near(damage[5], damage[0], 1e-3, "another strike in between makes it fresh again")


# --- Leg attack at the fence --------------------------------------------------------------

## a goes for b's legs (`dir`) at the fence.
func _legs(f: Duel, dir: StringName = &"left") -> void:
	f.jump = 0.0
	f.farthest_out = INF
	f.a.commands.grapple = &"takedown"
	f.a.commands.grapple_dir = dir
	_step(f)
	assert_eq(f.a.combat.g_action, &"legs")


func test_pressing_him_the_takedown_button_goes_for_the_legs() -> void:
	for control in 2:
		for dir: StringName in [&"left", &"right"]:
			var f := _pinned(&"striker", &"striker", control)
			f.g.force_roll = 0.0
			_legs(f, dir)
			assert_eq(f.a.combat.g_dir, dir, "it can be read")
			assert_true(f.a.combat.g_open)
			_run(f, f.a.combat.g_action_len - 0.1)
			assert_eq(f.g.cage, 1, "he holds him at the fence")
			_run(f, 0.15)
			assert_eq(_count(f, &"takedown", 0), 1)
			assert_eq(f.a.combat.g_legs, 1 if dir == &"left" else -1)
			assert_eq(f.g.state, &"takedown")
			_run(f, GrappleData.LEGS_FALL_TIME)
			assert_eq(f.g.state, &"guard")
			assert_eq(f.g.role_of(0), &"top")
			assert_eq(f.a.combat.g_legs, 0)
			assert_lt(f.jump, 0.05, "pulled off the fence, nobody jumps")
			assert_ge(f.farthest_out, GrappleData.CAGE_GAP - 1e-3)
			# The feet are pulled to that side (a looks along +Z: his left is +X).
			var feet := sin(f.b.movement.yaw) * (1.0 if dir == &"left" else -1.0)
			assert_gt(feet, 0.5, "%s: %.2f" % [dir, f.b.movement.yaw])


func test_without_pressing_it_stays_the_trip() -> void:
	var f := _pinned()
	f.a.commands.push = Vector2.ZERO
	_run(f, 0.1)
	f.a.commands.grapple = &"takedown"
	_step(f)
	assert_eq(f.a.combat.g_action, &"trip")
	var e := _clinch()
	e.a.commands.push = Vector2(0.0, 1.0)
	_run(e, 0.2)
	e.a.commands.grapple = &"takedown"
	_step(e)
	assert_eq(e.a.combat.g_action, &"trip", "in the open")


func test_leg_attack_is_blocked_with_its_direction() -> void:
	for guess: StringName in [&"left", &"right"]:
		var f := _pinned()
		f.g.force_roll = 0.0
		_legs(f)
		_run(f, 0.3)
		f.b.commands.block = true
		f.b.commands.deny = guess
		_run(f, 0.3)
		if guess == &"right":
			assert_eq(_count(f, &"denied", 1), 0, "the wrong side")
			continue
		assert_eq(_count(f, &"denied", 1), 1)
		assert_eq(f.g.cage, 1)
		assert_gt(f.g.recover_of(0), 0.0)
		assert_gt(f.g.counter_of(1), 0.0, "now he can turn him")


func test_held_by_the_legs_he_can_only_block_and_hit() -> void:
	for key: StringName in [&"advance", &"clinch", &"takedown"]:
		var f := _pinned()
		f.g.force_roll = 0.0
		_legs(f)
		_run(f, 0.2)
		f.b.commands.grapple = key
		f.b.commands.push = Vector2(0.0, -1.0)
		_run(f, 0.2)
		assert_eq(f.b.combat.g_action, &"", String(key))
		assert_eq(f.g.cage, 1)
	for key: StringName in [&"jab", &"elbow", &"leg_kick"]:
		var f := _pinned()
		_legs(f)
		_run(f, 0.2)
		var before := f.a.health.head
		f.b.commands.strike = key
		_step(f)
		assert_eq(f.b.combat.g_action, &"c_elbow" if key == &"elbow" else &"short_punch", String(key))
		_run(f, 0.4)
		assert_lt(f.a.health.head, before, "it lands on his head")


func test_pressing_the_button_again_does_not_reach_for_a_submission() -> void:
	var f := _pinned()
	f.g.force_roll = 0.0
	_legs(f)
	_run(f, 0.3)
	f.a.commands.grapple = &"takedown"
	_run(f, 2.6)
	assert_eq(f.g.state, &"guard")
	assert_eq(f.a.combat.g_action, &"")


func test_a_better_wrestler_takes_the_legs_more_often() -> void:
	var c := {}
	for pair: Array in [[&"wrestler", &"striker"], [&"striker", &"striker"], [&"striker", &"wrestler"]]:
		var f := _pinned(pair[0], pair[1])
		_legs(f)
		_run(f, 1.2)
		c[pair] = f.g.last_chance
	var v: Array = c.values()
	assert_gt(v[0], v[1] + 0.1)
	assert_gt(v[1], v[2] + 0.1)
	assert_gt(v[1], 0.4)
	assert_lt(v[1], 0.75)


# --- Down out of the clinch -------------------------------------------------------------

## The next clean hit of `hitter` knocks the other one out, whatever the strike.
func _last_one(f: Duel, hitter: TestCombatant, victim: TestCombatant, id: StringName) -> void:
	hitter.attributes = hitter.attributes.duplicate()
	hitter.attributes.punch_power = 400.0
	victim.combat.daze = DamageSystem.KO
	victim.combat.daze_delay = 2.0
	hitter.commands.strike = id
	for i in 60:
		if victim.combat.ko:
			break
		_step(f)
	assert_true(victim.combat.ko, "%s knocks him out" % id)


## Whoever knocks him out of the clinch lets go: half a step back, not one jump, and he does not stand in him.
func test_the_winner_lets_go_and_steps_back() -> void:
	for pressed: bool in [false, true]:
		var f := _pinned() if pressed else _clinch()
		f.a.commands.push = Vector2.ZERO
		_last_one(f, f.a, f.b, &"elbow")
		var from := f.b.movement
		var at := Vector2(from.x, from.z)
		f.jump = 0.0
		_run(f, 0.6)
		assert_eq(f.g.state, &"", "the clinch is over")
		assert_eq(f.b.combat.fall_kind, &"back")
		assert_gt(_dist(f), 1.0, "clear of him (at the fence: %s)" % pressed)
		assert_lt(f.jump, 0.09, "step by step (at the fence: %s)" % pressed)
		assert_lt(at.distance_to(Vector2(from.x, from.z)), 0.1, "he falls where he stood")


## Whoever still holds the direction he pushed in does not walk into the man he knocked out; as soon as he
## lets go of it he can walk again.
func test_the_held_direction_does_not_walk_him_into_the_body() -> void:
	var f := _pinned()
	f.a.intent.x = 0.0
	f.a.intent.z = 1.0
	_last_one(f, f.a, f.b, &"elbow")
	_run(f, 2.0)
	assert_gt(_dist(f), 1.0, "still clear of him")
	f.a.intent.z = 0.0
	_step(f)
	f.a.intent.z = 1.0
	_run(f, 1.0)
	assert_lt(_dist(f), 0.8, "walks again")


## On his knee at the legs he goes down forward, to the side his head is on, and the one with his back to
## the fence gets out to the other side.
func test_knocked_out_at_the_legs_he_goes_down_forward() -> void:
	for dir: StringName in [&"left", &"right"]:
		var f := _pinned()
		_legs(f, dir)
		_run(f, 0.4)
		assert_eq(f.a.combat.g_action, &"legs", "at his legs")
		var m := f.b.movement
		var from := Vector2(m.x, m.z)
		var right := Vector2(-cos(f.a.movement.yaw), sin(f.a.movement.yaw))
		_last_one(f, f.b, f.a, &"elbow")
		_run(f, 0.6)
		assert_eq(f.a.combat.fall_kind, &"front")
		var side := 1.0 if dir == &"left" else -1.0
		assert_gt(f.a.combat.fall_side * side, 0.3, "%s: head to that side" % dir)
		assert_gt((Vector2(m.x, m.z) - from).dot(right) * side, 0.3, "%s: the other one goes to the other side" % dir)
		assert_gt(f.farthest_out, FighterMovement.BODY_RADIUS - 0.05, "inside the fence")
