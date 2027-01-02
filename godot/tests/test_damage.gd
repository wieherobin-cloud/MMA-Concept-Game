extends TestCase
## Phase 3: DamageSystem rules and their integration in CombatSystem.

const DT := 1.0 / 60.0


class Fight:
	var a: TestCombatant
	var b: TestCombatant
	var sys := CombatSystem.new()


func _setup(d: float, a_id: StringName = &"striker", b_id: StringName = &"striker") -> Fight:
	var f := Fight.new()
	f.a = TestCombatant.new(a_id)
	f.b = TestCombatant.new(b_id)
	f.a.movement.reset(0, 0, 0)
	f.b.movement.reset(0, d, PI)
	return f


func _run(f: Fight, steps: int) -> Array[CombatEvent]:
	var all: Array[CombatEvent] = []
	for i in steps:
		f.sys.pre_step(DT, f.a, f.b)
		f.sys.post_step(DT, f.a, f.b)
		for e in f.sys.events:
			all.append(CombatEvent.new().copy_from(e))
	return all


func _types(ev: Array[CombatEvent]) -> Array[StringName]:
	var t: Array[StringName] = []
	for e in ev:
		t.append(e.type)
	return t


func _state(id: StringName = &"striker") -> FighterCombatState:
	return FighterCombatState.new(FighterAttributes.ARCHETYPES[id].attributes)


func _step_for(s: FighterCombatState, h: HealthZones, seconds: float) -> void:
	for i in int(round(seconds / DT)):
		DamageSystem.step(s, DT, h)


func test_heavy_shots_daze_much_more_than_jabs() -> void:
	var jab := DamageSystem.daze_gain(4.0, false)
	var cross := DamageSystem.daze_gain(8.0, false)
	var kick := DamageSystem.daze_gain(20.0, false)
	assert_close(jab, 2.0)
	assert_close(cross, 6.4)
	assert_close(kick, 29.0)
	assert_close(DamageSystem.daze_gain(8.0, true), 6.4 * 1.2)


func test_chin_scales_with_defence_head_health_and_knockdowns() -> void:
	var s := _state()
	var full := DamageSystem.chin(s, 100.0)
	assert_close(full, FighterAttributes.attribute_modifier(78.0))
	assert_close(DamageSystem.chin(s, 0.0), full * 0.6)
	s.knockdowns = 2
	assert_close(DamageSystem.chin(s, 100.0), full * 0.8)


func test_combo_rocks_then_knocks_down() -> void:
	var s := _state()
	var h := HealthZones.new()
	var results: Array[StringName] = []
	for dmg: float in [4.0, 8.0, 10.0, 12.0, 12.0]:
		h.head -= dmg
		results.append(DamageSystem.on_clean_hit(s, h, &"head", -1, dmg, false, h.body))
	assert_eq(results[3], &"rocked", "rocked after jab, cross and both hooks")
	assert_eq(results[4], &"knockdown", "another hook drops them")
	assert_eq(s.down_state, &"falling")
	assert_eq(s.fall_kind, &"back")
	assert_eq(s.knockdowns, 1)


func test_jab_spam_does_not_build_up() -> void:
	var s := _state()
	var h := HealthZones.new()
	for i in 60:  # 3 jabs a second for 20 s
		h.head = 100.0
		assert_eq(DamageSystem.on_clean_hit(s, h, &"head", -1, 4.5, false, 100.0), &"")
		_step_for(s, h, 0.333)
	assert_lt(s.daze, DamageSystem.ROCKED, "daze stays below rocked")


func test_daze_recovers_after_delay() -> void:
	var s := _state()
	var h := HealthZones.new()
	DamageSystem.on_clean_hit(s, h, &"head", -1, 12.0, false, 100.0)
	var d := s.daze
	_step_for(s, h, 1.4)
	assert_close(s.daze, d, 4, "no recovery during the delay")
	_step_for(s, h, 1.0)
	assert_lt(s.daze, d - 5.0)


func test_knockdown_sequence_and_rocked_on_getting_up() -> void:
	var s := _state()
	var h := HealthZones.new()
	s.daze = 48.0
	assert_eq(DamageSystem.on_clean_hit(s, h, &"head", -1, 12.0, false, 100.0), &"knockdown")
	assert_true(DamageSystem.incapacitated(s))
	_step_for(s, h, DamageSystem.FALL_TIME)
	assert_eq(s.down_state, &"down")
	_step_for(s, h, s.down_duration + DT)
	assert_eq(s.down_state, &"getting_up")
	_step_for(s, h, DamageSystem.GETUP_TIME + DT)
	assert_eq(s.down_state, &"")
	assert_false(s.rocked, "no longer rocked when back up")
	assert_gt(s.rocked_anim, 0.0, "but still unsteady")
	assert_ge(s.down_duration, DamageSystem.DOWN_BASE)
	assert_le(s.down_duration, DamageSystem.DOWN_MAX)


## What makes a hit a knockout: test_knockout.gd.
func test_ko_stays_down() -> void:
	var s := _state()
	var h := HealthZones.new()
	s.daze = 58.0
	assert_eq(DamageSystem.on_clean_hit(s, h, &"head", -1, 20.0, true, 100.0), &"ko")
	assert_true(s.ko)
	_step_for(s, h, 10.0)
	assert_eq(s.down_state, &"down", "a KO'd fighter stays down")


func test_third_knockdown_is_tko() -> void:
	var s := _state()
	var h := HealthZones.new()
	s.knockdowns = 2
	s.daze = 46.0  # above the knockdown threshold (45.6), below KO (71.2)
	assert_eq(DamageSystem.on_clean_hit(s, h, &"head", -1, 6.0, false, 100.0), &"tko")
	assert_true(s.ko)


func test_flash_knockdown_falls_forward_with_the_same_times() -> void:
	var s := _state()
	var h := HealthZones.new()
	s.daze = 48.0
	assert_eq(DamageSystem.on_clean_hit(s, h, &"head", -1, 12.0, false, 100.0, false, &"uppercut"), &"knockdown")
	assert_eq(s.fall_kind, &"front", "an uppercut drops him forward")
	var s2 := _state()
	s2.daze = 48.0
	assert_eq(DamageSystem.on_clean_hit(s2, h, &"head", -1, 12.0, false, 100.0, false, &"lead_hook"), &"knockdown")
	assert_eq(s2.fall_kind, &"back")
	assert_eq(s.down_duration, s2.down_duration, "same down time")
	assert_eq(s.daze, s2.daze, "gets up just as hurt")
	var s3 := _state()
	s3.daze = 46.0
	assert_eq(DamageSystem.flash_kind(&"cross", true), &"front", "a counter too")
	assert_eq(DamageSystem.flash_kind(&"", true), &"back", "no grapple strikes")
	assert_eq(DamageSystem.flash_kind(&"lead_hook", true), &"back", "a counter hook falls back")
	s3.knockdowns = 2
	assert_eq(DamageSystem.on_clean_hit(s3, h, &"head", -1, 12.0, false, 100.0, false, &"uppercut"), &"tko")
	assert_eq(s3.fall_kind, &"back", "the stoppage falls backwards")
	_step_for(s, h, DamageSystem.FALL_TIME + s.down_duration + DamageSystem.GETUP_TIME + 2.0 * DT)
	assert_eq(s.down_state, &"", "back up after the same time")


func test_body_hurt_and_body_knockdown() -> void:
	var s := _state()
	var h := HealthZones.new()
	h.body = 55.0
	h.body -= 8.0
	assert_eq(DamageSystem.on_clean_hit(s, h, &"body", -1, 8.0, false, 55.0), &"body_hurt")
	assert_true(DamageSystem.incapacitated(s))
	_step_for(s, h, DamageSystem.BODY_HURT_TIME)
	assert_false(DamageSystem.incapacitated(s))
	h.body = 30.0
	assert_eq(DamageSystem.on_clean_hit(s, h, &"body", -1, 13.0, false, 43.0), &"", "no stun-lock: cooldown")
	_step_for(s, h, DamageSystem.BODY_HURT_COOLDOWN + DT)
	assert_eq(DamageSystem.on_clean_hit(s, h, &"body", -1, 13.0, false, 43.0), &"body_hurt", "after the cooldown")
	_step_for(s, h, DamageSystem.BODY_HURT_TIME)
	h.body = 47.0
	assert_eq(DamageSystem.on_clean_hit(s, h, &"body", -1, 4.0, false, 47.0), &"", "light shot, no new hurt")
	h.body = 0.0
	assert_eq(DamageSystem.on_clean_hit(s, h, &"body", -1, 9.0, false, 5.0), &"knockdown")
	assert_eq(s.fall_kind, &"front")


func test_body_damage_lowers_max_stamina() -> void:
	var s := _state()
	var h := HealthZones.new()
	h.body = 50.0
	DamageSystem.step(s, DT, h)
	assert_close(s.max_stamina, 80.0)
	assert_close(s.stamina, 80.0)


func test_leg_damage_limps_slows_and_gives_way() -> void:
	var s := _state()
	var h := HealthZones.new()
	h.leg_r = 30.0
	assert_close(DamageSystem.limp_level(h), 0.5)
	assert_close(DamageSystem.move_factor(s, h), 0.7 + 0.3 * 0.3)
	DamageSystem.step(s, DT, h)
	assert_eq(s.limp_leg, 1)
	h.leg_r = 0.0
	assert_eq(DamageSystem.on_clean_hit(s, h, &"legs", 1, 7.0, false, 100.0), &"knockdown")
	assert_true(s.leg_out_r)


func test_fighter_on_the_ground_cannot_punch_and_is_only_hit_by_follow_ups() -> void:
	var f := _setup(1.0)
	f.b.combat.daze = 60.0  # next clean head shot drops b
	f.a.commands.strike = &"cross"
	var ev := _run(f, 40)
	assert_eq(_types(ev), [&"hit", &"knockdown"] as Array[StringName])
	assert_eq(f.b.combat.fall_kind, &"back")
	var head := f.b.health.head
	f.b.commands.strike = &"jab"
	ev = _run(f, 30)
	assert_eq(ev.size(), 0, "no hits either way while b is down")
	assert_eq(f.b.health.head, head)
	f.a.commands.strike = &"jab"
	ev = _run(f, 40)
	assert_gt(ev.size(), 0)
	assert_eq(ev[0].strike, &"fu_straight", "a strike key is a follow-up now (test_follow_up.gd)")
	assert_eq(f.a.combat.strike, &"")
	assert_eq(f.b.combat.strike, &"")
	assert_eq(f.b.modifiers.speed_mul, 0.0)
	assert_false(f.b.modifiers.can_rotate)
	assert_false(f.sys.fight_over)


func test_ko_ends_the_fight_and_winner_celebrates() -> void:
	var f := _setup(1.0)
	f.b.health.head = 2.0
	f.a.commands.strike = &"cross"
	var ev := _run(f, 40)
	assert_eq(_types(ev), [&"hit", &"ko"] as Array[StringName])
	assert_true(f.sys.fight_over)
	assert_eq(f.sys.winner, 0)
	assert_eq(f.sys.method, &"ko")
	var t := f.sys.fight_time
	f.a.commands.strike = &"jab"
	_run(f, 120)
	assert_eq(f.a.combat.strike, &"", "no strikes after the fight")
	assert_eq(f.sys.fight_time, t, "clock stopped")
	var anim := CombatAnimState.new()
	f.a.combat.get_anim_state(anim, 1.0)
	assert_gt(anim.celebrate, 0.5)
	f.b.combat.get_anim_state(anim, 1.0)
	assert_true(anim.ko)
	assert_eq(anim.down_state, &"down")
	f.sys.reset(f.a, f.b)
	assert_false(f.sys.fight_over)
	assert_eq(f.b.combat.down_state, &"")
	assert_false(f.a.combat.won)


func test_rocked_strikes_are_slower() -> void:
	var f := _setup(3.0)
	f.a.combat.daze = 30.0
	_run(f, 1)
	assert_true(f.a.combat.rocked)
	f.a.commands.strike = &"jab"
	_run(f, 1)
	var normal := StrikeSystem.strike_speed_factor(float(f.a.attributes.punch_speed))
	assert_close(f.a.combat.time_scale, normal * 1.25)
	assert_lt(f.a.modifiers.speed_mul, 0.7 * 0.66)


func test_anim_state_reports_damage_states() -> void:
	var s := _state()
	var h := HealthZones.new()
	h.leg_l = 20.0
	s.daze = 40.0
	DamageSystem.step(s, DT, h)
	var a := CombatAnimState.new()
	s.get_anim_state(a, 0.5)
	assert_gt(a.rocked, 0.9)
	assert_gt(a.limp, 0.6)
	assert_eq(a.limp_leg, 0)
	assert_eq(a.down_state, &"")


func test_simultaneous_strikes_trade_instead_of_favouring_red() -> void:
	# Both throw the same strike in the same step: both must land, whoever is resolved first.
	for flip in 2:
		var f := _setup(1.0)
		if flip == 1:
			_run(f, 1)  # shifts the alternating resolve order
		f.a.commands.strike = &"cross"
		f.b.commands.strike = &"cross"
		var ev := _run(f, 40)
		var hits := 0
		for e in ev:
			if e.type == &"hit":
				hits += 1
		assert_eq(hits, 2, "both crosses land (order %d)" % flip)
		assert_close(f.a.health.head, f.b.health.head, 3, "equal damage")
