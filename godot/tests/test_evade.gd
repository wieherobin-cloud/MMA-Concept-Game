extends TestCase
## Head movement (EvadeSystem), counters after an evaded strike, strikes thrown while moving,
## the flick mapping and the hit-stop length.

const TC := preload("res://tests/test_character.gd")
const DT := 1.0 / 60.0


class Fight:
	var a: TestCombatant
	var b: TestCombatant
	var sys := CombatSystem.new()
	var log: Array[CombatEvent] = []

	func step(n: int = 1) -> void:
		for i in n:
			sys.pre_step(DT, a, b)
			sys.post_step(DT, a, b)
			for e in sys.events:
				log.append(CombatEvent.new().copy_from(e))

	func count(type: StringName) -> int:
		var n := 0
		for e in log:
			if e.type == type:
				n += 1
		return n


func _fight(d: float) -> Fight:
	var f := Fight.new()
	f.a = TestCombatant.new(&"striker")
	f.b = TestCombatant.new(&"striker")
	f.a.movement.reset(0, 0, 0)
	f.b.movement.reset(0, d, PI)
	return f


## a throws `strike`; b evades so that the evade is at full weight in the active phase.
func _duel(strike: StringName, evade: StringName, d: float = 0.95) -> Fight:
	var f := _fight(d)
	var lead := int(float(StrikeData.STRIKES[strike].startup) / DT) - 5
	f.a.commands.strike = strike
	if lead <= 0:
		f.b.commands.evade = evade
		f.step(-lead)
		f.a.commands.strike = strike
	else:
		f.step(lead)
		f.b.commands.evade = evade
	f.step(50)
	return f


func test_strikes_land_without_head_movement() -> void:
	for id: StringName in [&"jab", &"cross", &"lead_hook", &"rear_hook", &"uppercut", &"head_kick"]:
		assert_eq(_duel(id, &"").count(&"hit"), 1, String(id))


func test_slip_beats_straight_punches() -> void:
	for id: StringName in [&"jab", &"cross"]:
		for k: StringName in [&"slip_l", &"slip_r"]:
			var f := _duel(id, k)
			assert_eq(f.count(&"hit"), 0, "%s against %s: no hit" % [k, id])
			assert_eq(f.count(&"evaded"), 1, "%s against %s: evaded" % [k, id])
			assert_eq(f.b.health.head, 100.0)
			assert_eq(f.b.health.body, 100.0, "a brushed shoulder is not a body hit")


func test_duck_beats_hooks_and_head_kicks_but_not_the_uppercut() -> void:
	for id: StringName in [&"lead_hook", &"rear_hook", &"head_kick"]:
		assert_eq(_duel(id, &"duck").count(&"hit"), 0, "duck under %s" % id)
	var f := _duel(&"uppercut", &"duck")
	assert_eq(f.count(&"hit"), 1, "ducking into an uppercut")
	assert_true(f.log[0].counter, "hit while evading = counter")


func test_lean_back_beats_a_strike_at_its_end() -> void:
	assert_eq(_duel(&"jab", &"", 1.15).count(&"hit"), 1, "in range standing still")
	assert_eq(_duel(&"jab", &"lean", 1.15).count(&"hit"), 0, "leaning back")


func test_body_and_leg_strikes_still_land() -> void:
	for k: StringName in EvadeSystem.KINDS:
		assert_eq(_duel(&"leg_kick", k).count(&"hit"), 1, "leg kick against %s" % k)
	for k: StringName in [&"slip_l", &"slip_r"]:
		assert_eq(_duel(&"body_kick", k).count(&"hit"), 1, "body kick against %s" % k)


func test_evaded_strike_opens_a_fast_counter() -> void:
	var f := _fight(0.95)
	f.b.commands.evade = &"slip_r"
	f.a.commands.strike = &"jab"
	for i in 30:
		if f.count(&"evaded") == 0:
			f.step()
	assert_gt(f.b.combat.counter_window, 0.7)
	var normal := StrikeSystem.strike_time_scale(StrikeData.STRIKES[&"cross"], f.b.combat)
	f.log.clear()
	f.b.commands.strike = &"cross"
	f.step(8)
	assert_true(f.b.combat.evade_counter)
	assert_near(f.b.combat.time_scale, normal * EvadeSystem.COUNTER_TIME_MUL, 1e-5)
	assert_eq(f.b.combat.counter_window, 0.0, "one counter per evade")
	f.step(25)
	assert_eq(f.count(&"hit"), 1)
	assert_true(f.log[0].counter)


func test_guard_is_down_while_evading_and_evades_cost_stamina() -> void:
	var f := _fight(3.0)
	f.b.commands.block = true
	f.step(20)
	assert_eq(f.b.combat.guard, 1.0)
	f.b.commands.evade = &"duck"
	f.step(12)
	assert_eq(f.b.combat.guard, 0.0)
	assert_lt(f.b.combat.stamina, 100.0)
	f.step(40)
	assert_eq(f.b.combat.evade, &"", "over")
	assert_eq(f.b.combat.guard, 1.0, "guard back up")


func test_no_evade_during_a_strike_or_hitstun() -> void:
	var f := _fight(3.0)
	f.b.commands.strike = &"head_kick"
	f.step(2)
	f.b.commands.evade = &"duck"
	f.step(3)
	assert_eq(f.b.combat.evade, &"")
	f = _fight(3.0)
	f.b.combat.hitstun = 0.4
	f.b.commands.evade = &"duck"
	f.step(20)
	assert_eq(f.b.combat.evade, &"", "the buffered press expires")


func test_block_and_stick_down_still_sprawls() -> void:
	var f := _fight(1.2)
	f.a.commands.grapple = &"takedown"
	f.step(3)
	assert_true(f.sys.grapple.is_shooting(0))
	f.b.commands.evade = &"slip_l"
	f.b.commands.evade_grapple = &"takedown"
	f.step(2)
	assert_eq(f.b.combat.evade, &"")
	assert_eq(f.b.combat.g_action, &"sprawl")


func test_momentum() -> void:
	assert_eq(StrikeSystem.momentum_for(0.4), 0.0)
	assert_near(StrikeSystem.momentum_for(2.0), 1.0, 1e-6)
	assert_eq(StrikeSystem.momentum_for(9.0), StrikeSystem.MOMENTUM_MAX)
	var dmg := {}
	for v: float in [-1.7, 0.0, 2.0]:
		var f := _fight(0.95)
		f.a.movement.vz = v
		f.a.commands.strike = &"cross"
		f.step(20)
		dmg[v] = 100.0 - f.b.health.head
	assert_gt(dmg[2.0], dmg[0.0] * 1.05, "stepping in hits harder")
	assert_lt(dmg[-1.7], dmg[0.0] * 0.9, "backing up takes power off")


func test_direction_mapping() -> void:
	assert_eq(EvadeSystem.kind_for(1.0, 0.2), &"duck")
	assert_eq(EvadeSystem.kind_for(-1.0, 0.2), &"lean")
	assert_eq(EvadeSystem.kind_for(0.1, 0.9), &"slip_l")
	assert_eq(EvadeSystem.kind_for(0.1, -0.9), &"slip_r")


func test_pad_flicks() -> void:
	var p := PadInput.new(97)
	p.poll_raw(0, 0, 0.9, 0, 0, 0, 0)
	assert_eq(p.evade, Vector2(0.9, 0.0))
	assert_eq(p.grapple, &"advance", "same flick on the ground")
	p.poll_raw(0, 0, 0, 0, 0, 0, 0)
	p.poll_raw(0, 0, 0, 0.9, 0, 0, 0)
	assert_eq(p.evade, Vector2.ZERO, "down without block = takedown only")
	assert_eq(p.grapple, &"takedown")
	p.poll_raw(0, 0, 0, 0, 0, 1, 0)
	p.poll_raw(0, 0, 0, 0.9, 0, 1, 0)
	assert_eq(p.grapple, &"", "with block held it is head movement")
	assert_eq(p.evade_grapple, &"takedown")
	assert_lt(p.evade.y, -0.8)


func test_hitstop_grows_with_damage() -> void:
	var e := CombatEvent.new()
	e.damage = 4.0
	var light := Game.hitstop_steps(e)
	e.damage = 18.0
	var heavy := Game.hitstop_steps(e)
	assert_gt(heavy, light + 2)
	assert_lt(heavy, 8)


## The tremble of a hit is only worth something where the player sees it: sideways in the picture,
## along the mat, first away from the striker, more after a hard hit and dying away.
func test_hit_tremble_runs_across_the_picture() -> void:
	var tilted_camera := Basis.from_euler(Vector3(-0.3, 0.7, 0.05))
	var right := tilted_camera.x
	var view := Vector3(tilted_camera.z.x, 0.0, tilted_camera.z.z).normalized()
	for away: Vector3 in [right, -right]:
		var first := Game.tremble(7, 0.0, right, away)
		assert_gt(first.dot(away), 0.01, "a hard hit knocks him away by more than a centimetre")
		assert_lt(first.length(), 0.02, "and not like in a cartoon")
		assert_near(first.y, 0.0, 1e-6, "feet stay on the mat")
		assert_near(first.dot(view), 0.0, 1e-3, "nothing of it is lost towards the camera")
		assert_lt(Game.tremble(1, 0.0, right, away).length(), first.length() * 0.3, "a tap or the end of the freeze")
	var back := Game.tremble(7, PI / Game.HITSTOP_TREMBLE_RATE, right, right)
	assert_lt(back.dot(right), 0.0, "it swings back")


## The drawn head must be where the hurt volume says it is.
func test_drawn_head_follows_the_volume() -> void:
	var v := FighterVisual.new()
	(Engine.get_main_loop() as SceneTree).root.add_child(v)
	v.setup(FighterAttributes.ARCHETYPES[&"striker"])
	v.animator.idle_enabled = false
	var a := CombatAnimState.new()
	for i in 60:
		v.update_visual(DT, 0.0, 0.0, a)
	var rest := _head(v)
	for k: StringName in EvadeSystem.KINDS:
		a.evade = k
		a.evade_time = 0.2
		for i in 30:
			v.update_visual(DT, 0.0, 0.0, a)
		var got := _head(v) - rest
		var want: Vector3 = EvadeSystem.HEAD_SHIFT[k]
		print("  %-7s head moved (%.3f, %.3f, %.3f), volume (%.3f, %.3f, %.3f)" % [k, got.x, got.y, got.z, want.x, want.y, want.z])
		assert_lt(got.distance_to(want), 0.06, "%s: drawn head vs hurt volume" % k)
		a.evade = &""
		for i in 60:
			v.update_visual(DT, 0.0, 0.0, a)
	v.free()


func _head(v: FighterVisual) -> Vector3:
	return TC.joints(v)[1]
