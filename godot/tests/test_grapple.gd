extends TestCase
## Phase 5: GrappleSystem (clinch, takedowns, ground positions, ground strikes, RNC).

const DT := 1.0 / 60.0


class Duel:
	var a: TestCombatant
	var b: TestCombatant
	var sys := CombatSystem.new()
	var bounds := OctagonBounds.new(4.6)
	var ia := MoveIntent.new()
	var ib := MoveIntent.new()
	var events: Array[CombatEvent] = []

	var g: GrappleSystem:
		get:
			return sys.grapple


## a at (x, z) facing +Z, b `d` m in front of it facing a.
func _duel(d: float, a_id: StringName = &"striker", b_id: StringName = &"striker", seed: int = 1,
		x: float = 0.0, z: float = 0.0) -> Duel:
	var f := Duel.new()
	f.a = TestCombatant.new(a_id)
	f.b = TestCombatant.new(b_id)
	f.sys.reset(f.a, f.b, seed)
	f.a.movement.reset(x, z, 0.0)
	f.b.movement.reset(x, z + d, PI)
	return f


## Same step order as Game._physics_process.
func _step(f: Duel) -> void:
	f.sys.pre_step(DT, f.a, f.b)
	f.a.movement.step(DT, f.ia, f.b.movement.x, f.b.movement.z, f.a.modifiers)
	f.b.movement.step(DT, f.ib, f.a.movement.x, f.a.movement.z, f.b.modifiers)
	for i in 2:
		FighterMovement.separate_fighters(f.a.movement, f.b.movement)
		f.bounds.constrain(f.a.movement)
		f.bounds.constrain(f.b.movement)
	f.sys.post_step(DT, f.a, f.b)
	for e in f.sys.events:
		f.events.append(CombatEvent.new().copy_from(e))


func _run(f: Duel, seconds: float) -> void:
	for i in int(ceil(seconds / DT - 1e-6)):
		_step(f)


func _has(f: Duel, type: StringName, attacker: int = -2) -> bool:
	for e in f.events:
		if e.type == type and (attacker == -2 or e.attacker == attacker):
			return true
	return false


func _first(f: Duel, type: StringName) -> CombatEvent:
	for e in f.events:
		if e.type == type:
			return e
	return null


func _dist(f: Duel) -> float:
	return Vector2(f.a.movement.x - f.b.movement.x, f.a.movement.z - f.b.movement.z).length()


func _ground(state: StringName, top: int = 0, a_id: StringName = &"striker", b_id: StringName = &"striker") -> Duel:
	var f := _duel(0.8, a_id, b_id)
	f.g.force_roll = 0.0
	f.g.debug_enter(state, top, f.a, f.b)
	return f


func test_map_strike() -> void:
	assert_eq(GrappleData.map_strike(&"clinch", &"control", &"jab"), &"short_punch")
	assert_eq(GrappleData.map_strike(&"clinch", &"held", &"rear_hook"), &"short_punch")
	assert_eq(GrappleData.map_strike(&"clinch", &"held", &"body_kick"), &"knee")
	assert_eq(GrappleData.map_strike(&"clinch", &"control", &"leg_kick"), &"knee")
	assert_eq(GrappleData.map_strike(&"mount", &"top", &"jab"), &"g_punch")
	assert_eq(GrappleData.map_strike(&"mount", &"top", &"uppercut"), &"g_punch")
	assert_eq(GrappleData.map_strike(&"mount", &"top", &"lead_hook"), &"g_elbow")
	assert_eq(GrappleData.map_strike(&"side_control", &"top", &"head_kick"), &"g_body")
	assert_eq(GrappleData.map_strike(&"guard", &"top", &"rear_hook"), &"g_punch", "no elbows from guard")
	assert_eq(GrappleData.map_strike(&"guard", &"bottom", &"cross"), &"g_up_punch")
	assert_eq(GrappleData.map_strike(&"guard", &"bottom", &"leg_kick"), &"")
	assert_eq(GrappleData.map_strike(&"half_guard", &"bottom", &"jab"), &"")
	assert_eq(GrappleData.map_strike(&"mount", &"bottom", &"jab"), &"")
	assert_eq(GrappleData.map_strike(&"takedown", &"top", &"jab"), &"")
	assert_eq(GrappleData.map_strike(&"standup", &"top", &"jab"), &"")
	assert_eq(GrappleData.map_strike(&"", &"", &"jab"), &"")


func test_clinch_success() -> void:
	var f := _duel(0.9)
	f.g.force_roll = 0.0
	f.a.commands.grapple = &"clinch"
	_step(f)
	assert_eq(f.a.commands.grapple, &"", "command consumed")
	assert_eq(f.g.action_of(0), &"clinch_reach")
	_run(f, GrappleData.CLINCH_REACH_TIME)
	assert_eq(f.g.state, &"clinch")
	assert_eq(f.g.top, 0)
	assert_eq(f.g.role_of(0), &"control")
	assert_eq(f.g.role_of(1), &"held")
	assert_true(_has(f, &"clinch", 0))
	assert_close(f.a.combat.stamina, 100.0 - GrappleData.CLINCH_COST, 1)
	_run(f, 1.5)
	assert_near(_dist(f), GrappleData.CLINCH_DISTANCE, 0.01, "chests 0.6 m apart")
	assert_eq(f.a.modifiers.speed_mul, 0.0)
	assert_false(f.b.modifiers.can_rotate)
	var anim := CombatAnimState.new()
	f.b.combat.get_anim_state(anim, 0.5)
	assert_eq(anim.grapple, &"clinch")
	assert_eq(anim.grapple_role, &"held")
	assert_gt(anim.grapple_time, 1.4)


func test_clinch_failure_whiffs_and_out_of_range_does_nothing() -> void:
	var f := _duel(0.9)
	f.g.force_roll = 0.99
	f.a.commands.grapple = &"clinch"
	_run(f, GrappleData.CLINCH_REACH_TIME)
	assert_eq(f.g.state, &"")
	assert_eq(f.g.action_of(0), &"whiff")
	f.a.commands.strike = &"jab"
	_step(f)
	assert_eq(f.a.combat.strike, &"", "no strikes during the whiff")
	_run(f, GrappleData.WHIFF_TIME)
	assert_eq(f.g.action_of(0), &"")
	var far := _duel(1.2)
	far.g.force_roll = 0.0
	far.a.commands.grapple = &"clinch"
	_step(far)
	assert_eq(far.g.action_of(0), &"", "out of clinch range")


func test_clinch_break_and_referee_break() -> void:
	var f := _duel(0.9)
	f.g.force_roll = 0.0
	f.g.debug_enter(&"clinch", 0, f.a, f.b)
	_run(f, 0.5)
	f.b.commands.grapple = &"clinch"
	_run(f, GrappleData.BREAK_TIME + DT)
	assert_eq(f.g.state, &"")
	assert_true(_has(f, &"clinch_break", 1))
	assert_near(_dist(f), GrappleData.BREAK_DISTANCE, 1e-6)
	var r := _duel(0.9)
	r.g.debug_enter(&"clinch", 1, r.a, r.b)
	_run(r, GrappleData.CLINCH_IDLE_TIME + 0.1)
	assert_eq(r.g.state, &"")
	assert_true(_has(r, &"clinch_break", -1), "referee separates them")


func test_sprawl_reduces_the_takedown_chance() -> void:
	var plain := _duel(1.2, &"wrestler", &"striker")
	plain.g.force_roll = 0.5
	plain.a.commands.grapple = &"takedown"
	_run(plain, GrappleData.SHOOT_TIME + DT)
	var c1 := plain.g.last_chance
	assert_gt(c1, 0.5)
	assert_eq(plain.g.state, &"takedown", "0.5 < chance: takedown")

	var spr := _duel(1.2, &"wrestler", &"striker")
	spr.g.force_roll = 0.5
	spr.a.commands.grapple = &"takedown"
	_run(spr, 0.1)
	spr.b.commands.grapple = &"takedown"
	_step(spr)
	assert_eq(spr.g.action_of(1), &"sprawl")
	assert_true(_has(spr, &"sprawl", 0), "attacker = the shooter")
	_run(spr, GrappleData.SHOOT_TIME)
	assert_close(spr.g.last_chance, c1 * GrappleData.SPRAWL_MUL, 3)
	assert_eq(spr.g.state, &"")
	assert_eq(spr.g.action_of(0), &"stuffed")
	assert_true(_has(spr, &"stuffed", 0))


func test_shoot_out_of_range_is_stuffed() -> void:
	var f := _duel(1.5, &"wrestler", &"striker")
	f.g.force_roll = 0.0
	f.a.commands.grapple = &"takedown"
	_step(f)
	assert_eq(f.g.action_of(0), &"shoot")
	for i in 30:
		f.b.movement.z += 0.05  # the defender backs off quickly
		_step(f)
	assert_eq(f.g.state, &"")
	assert_eq(f.g.action_of(0), &"stuffed")
	assert_true(_has(f, &"stuffed", 0))
	assert_lt(f.a.combat.stamina, 100.0 - GrappleData.SHOOT_COST - GrappleData.STUFFED_STAMINA + 0.5)
	assert_eq(f.a.modifiers.speed_mul, 0.0, "stuffed: cannot move")
	var too_far := _duel(1.6)
	too_far.a.commands.grapple = &"takedown"
	_step(too_far)
	assert_eq(too_far.g.action_of(0), &"", "beyond SHOOT_RANGE")


func test_clean_hit_stuffs_the_shoot() -> void:
	var f := _duel(1.0, &"wrestler", &"striker")
	f.g.force_roll = 0.0
	f.a.commands.grapple = &"takedown"
	f.b.commands.strike = &"jab"
	_run(f, 0.3)
	var hit := _first(f, &"hit")
	assert_true(hit != null and hit.attacker == 1, "the jab lands")
	if hit:
		assert_true(hit.counter, "counts as a counter")
	assert_true(_has(f, &"stuffed", 0))
	_run(f, 0.5)
	assert_eq(f.g.state, &"", "no takedown")


func test_takedown_lands_by_wrestling() -> void:
	var w := _duel(1.0, &"wrestler", &"striker")
	w.g.force_roll = 0.0
	w.a.commands.grapple = &"takedown"
	_run(w, GrappleData.SHOOT_TIME + DT)
	assert_eq(w.g.state, &"takedown")
	assert_eq(w.g.top, 0)
	var e := _first(w, &"takedown")
	assert_true(e != null and e.strike == &"half_guard", "wrestling 94 vs ground_control 40: half guard")
	_run(w, GrappleData.TAKEDOWN_TIME)
	assert_eq(w.g.state, &"half_guard")
	assert_close(w.b.health.body, 100.0 - GrappleData.SLAM_DAMAGE, 3)
	assert_eq(w.g.role_of(1), &"bottom")

	var s := _duel(1.0, &"striker", &"striker")
	s.g.force_roll = 0.0
	s.a.commands.grapple = &"takedown"
	_run(s, GrappleData.SHOOT_TIME + GrappleData.TAKEDOWN_TIME + 2.0 * DT)
	assert_eq(s.g.state, &"guard", "wrestling 48 vs ground_control 40 (< 10 ahead): guard")
	var bj := _duel(1.0, &"wrestler", &"bjj")
	bj.g.force_roll = 0.0
	bj.a.commands.grapple = &"takedown"
	_run(bj, GrappleData.SHOOT_TIME + GrappleData.TAKEDOWN_TIME + 2.0 * DT)
	assert_eq(bj.g.state, &"guard", "wrestling 94 vs ground_control 90: lands in BJJ's guard")


func test_trip_from_the_clinch() -> void:
	var f := _duel(0.9, &"bjj", &"striker")
	f.g.force_roll = 0.0
	f.g.debug_enter(&"clinch", 0, f.a, f.b)
	f.a.commands.grapple = &"takedown"
	_step(f)
	assert_eq(f.g.action_of(0), &"trip")
	_run(f, GrappleData.TRIP_TIME)
	assert_eq(f.g.state, &"takedown")
	_run(f, GrappleData.TAKEDOWN_TIME)
	assert_eq(f.g.state, &"half_guard", "wrestling 70 vs ground_control 40: half guard")


func test_advance_up_the_ladder_to_the_back() -> void:
	var f := _ground(&"guard")
	var ladder: Array[StringName] = [&"half_guard", &"side_control", &"mount", &"back"]
	for expected in ladder:
		f.a.commands.grapple = &"advance"
		_step(f)
		assert_eq(f.g.action_of(0), &"advance")
		_run(f, f.g.action_len_of(0))
		assert_eq(f.g.state, expected)
		_step(f)
	var n := 0
	for e in f.events:
		if e.type == &"position" and e.attacker == 0:
			n += 1
	assert_eq(n, 4)
	var anim := CombatAnimState.new()
	f.a.combat.get_anim_state(anim, 1.0)
	assert_eq(anim.grapple, &"back")
	assert_eq(anim.grapple_role, &"top")
	assert_eq(anim.grapple_prev, &"mount")
	assert_eq(anim.down_state, &"")


func test_failed_advance_has_no_effect() -> void:
	var f := _ground(&"side_control")
	f.g.force_roll = 0.99
	f.a.commands.grapple = &"advance"
	_step(f)
	_run(f, f.g.action_len_of(0) * GrappleData.DENY_UNTIL)
	assert_true(_has(f, &"held", 1), "too weak: held at the point where it would go through")
	assert_true(f.g.action_ok_of(0) == false)
	_step(f)
	assert_eq(f.g.state, &"side_control")
	assert_eq(f.g.action_of(0), &"")


func test_escape_one_rung_down() -> void:
	var f := _ground(&"mount")
	f.b.commands.grapple = &"advance"
	_step(f)
	assert_eq(f.g.action_of(1), &"escape")
	_run(f, f.g.action_len_of(1) - DT)
	assert_eq(f.g.action_of(1), &"escape", "finished action visible for one step")
	assert_eq(f.g.state, &"half_guard")
	assert_true(f.g.action_ok_of(1), "outcome visible at the end")
	assert_true(_has(f, &"position", 1))
	var gd := _ground(&"guard")
	gd.b.commands.grapple = &"advance"
	_step(gd)
	assert_eq(gd.g.action_of(1), &"choke_sink", "no escape from guard: the guillotine")


func test_sweep_swaps_roles() -> void:
	var f := _ground(&"guard")
	f.b.commands.grapple = &"takedown"
	_step(f)
	_run(f, f.g.action_len_of(1))
	assert_eq(f.g.state, &"half_guard")
	assert_eq(f.g.top, 1)
	assert_true(_has(f, &"sweep", 1))
	var anim := CombatAnimState.new()
	f.b.combat.get_anim_state(anim, 1.0)
	assert_eq(anim.grapple_role, &"top")
	assert_eq(anim.grapple_prev, &"guard")
	assert_eq(anim.grapple_prev_role, &"bottom")


func test_getup_and_disengage_return_to_free_at_one_metre() -> void:
	var f := _ground(&"guard")
	_run(f, 0.5)
	f.b.commands.grapple = &"clinch"
	_step(f)
	_run(f, f.g.action_len_of(1))
	assert_eq(f.g.state, &"standup")
	assert_true(_has(f, &"standup", 1))
	_run(f, GrappleData.STANDUP_TIME)
	assert_eq(f.g.state, &"")
	assert_near(_dist(f), GrappleData.STANDUP_DISTANCE, 1e-6)
	var to_b := atan2(f.b.movement.x - f.a.movement.x, f.b.movement.z - f.a.movement.z)
	assert_near(absf(FighterMovement.wrap_angle(f.a.movement.yaw - to_b)), 0.0, 1e-6, "facing each other")
	assert_near(absf(FighterMovement.wrap_angle(f.b.movement.yaw - to_b - PI)), 0.0, 1e-6)

	var t := _ground(&"mount")
	_run(t, 0.5)
	t.a.commands.grapple = &"clinch"
	_run(t, GrappleData.DISENGAGE_TIME + GrappleData.STANDUP_TIME + 2.0 * DT)
	assert_eq(t.g.state, &"")
	assert_near(_dist(t), GrappleData.STANDUP_DISTANCE, 1e-6)
	t.a.commands.strike = &"jab"
	_step(t)
	assert_eq(t.a.combat.strike, &"jab", "back to stand-up fighting")


func test_ground_strikes_do_damage_and_cover_up_reduces_it() -> void:
	var f := _ground(&"mount")
	f.a.commands.strike = &"jab"
	_run(f, 0.5)
	var e := _first(f, &"hit")
	assert_true(e != null, "g_punch lands")
	var expected := 5.5 * FighterAttributes.attribute_modifier(88.0) \
			* DefenseSystem.defence_factor(f.b.attributes, &"head") * float(GrappleData.POSITION_STRIKE_MUL[&"mount"])
	if e:
		assert_eq(e.strike, &"g_punch")
		assert_eq(e.zone, &"head")
		assert_close(e.damage, expected, 4)
		assert_close(f.b.health.head, 100.0 - expected * GrappleData.HEAD_WEAR, 4)
	assert_eq(f.b.combat.last_hit_zone, &"head", "hit reaction")

	var c := _ground(&"mount")
	c.b.commands.block = true
	_run(c, 0.2)
	c.a.commands.strike = &"jab"
	_run(c, 0.5)
	var bl := _first(c, &"blocked")
	assert_true(bl != null, "covered up")
	if bl:
		assert_close(bl.damage, expected * GrappleData.COVER_HEAD_MUL, 4)
	var anim := CombatAnimState.new()
	c.b.combat.get_anim_state(anim, 1.0)
	assert_gt(anim.block, 0.9, "block = cover-up weight")

	var body := _ground(&"side_control")
	body.a.commands.body_level = true
	body.a.commands.strike = &"cross"
	_run(body, 0.5)
	var eb := _first(body, &"hit")
	assert_true(eb != null and eb.strike == &"g_body" and eb.zone == &"body", "body-level punch: g_body")

	var up := _ground(&"guard")
	up.b.commands.strike = &"jab"
	_run(up, 0.5)
	var eu := _first(up, &"hit")
	assert_true(eu != null and eu.strike == &"g_up_punch" and eu.attacker == 1)


func test_knockdown_on_the_ground_is_rocked_and_ground_and_pound_tko() -> void:
	var f := _ground(&"mount")
	var c := DamageSystem.chin(f.b.combat, 100.0)
	f.b.combat.daze = DamageSystem.KNOCKDOWN * c + 1.0
	f.a.commands.strike = &"jab"
	_run(f, 0.5)
	assert_true(_has(f, &"rocked", 0))
	assert_false(_has(f, &"knockdown"), "nobody falls over on the ground")
	assert_eq(f.b.combat.down_state, &"")
	assert_eq(f.b.combat.ground_hurt, 1)

	var t := _ground(&"mount")
	t.b.combat.daze = DamageSystem.KNOCKDOWN * c + 2.0
	t.b.combat.daze_delay = 10.0
	for i in 3:
		t.a.commands.body_level = true
		t.a.commands.strike = &"cross"
		_run(t, 0.5)
	assert_true(t.sys.fight_over)
	assert_eq(t.sys.method, &"tko")
	assert_eq(t.sys.winner, 0)
	assert_true(t.b.combat.ko)
	assert_eq(t.b.combat.down_state, &"")
	assert_eq(t.g.state, &"mount", "the grapple state stays")
	# The winner gets up; the stopped bottom fighter leaves the grapple and lies down for good,
	# keeping the position he was finished in (render: covering, then coming round).
	_run(t, GrappleData.POST_FIGHT_STANDUP_DELAY + 0.1)
	assert_eq(t.b.combat.down_state, &"down")
	assert_eq(t.b.combat.down_duration, INF)
	assert_eq(t.b.combat.g_state, &"")
	assert_eq(t.b.combat.g_prev_state, &"mount")
	assert_eq(t.b.combat.g_prev_role, &"bottom")
	assert_eq(t.sys.method, &"tko", "the result does not change")
	_run(t, 5.0)
	assert_eq(t.b.combat.down_state, &"down", "stays down")
	assert_eq(t.b.combat.g_prev_state, &"mount")
	var an := CombatAnimState.new()
	t.b.combat.get_anim_state(an, 1.0)
	assert_eq(an.grapple, &"")
	assert_eq(an.grapple_prev, &"mount")
	assert_true(an.ko and an.down_state == &"down")


func test_top_fighter_knocked_out_from_underneath_slumps_off() -> void:
	var f := _ground(&"guard")
	f.a.health.head = 0.5
	f.b.commands.strike = &"jab"
	_run(f, 0.5)
	assert_eq(_first(f, &"hit").strike, &"g_up_punch")
	assert_false(f.sys.fight_over, "an up-punch is too light for a knockout, even on an empty head")
	# So the knockout is set here, the way GrappleSystem and CombatSystem do it.
	assert_eq(DamageSystem.on_clean_hit(f.a.combat, f.a.health, &"head", -1, 12.0, false, 100.0, true), &"ko")
	f.g._finish_fight(1, &"ko")
	f.sys.fight_over = true
	f.sys.winner = f.g.winner
	f.sys.method = f.g.method
	assert_eq(f.sys.method, &"ko")
	assert_eq(f.sys.winner, 1)
	assert_true(f.a.combat.ko)
	assert_eq(f.a.combat.down_state, &"", "still in the grapple until the winner gets up")
	_run(f, GrappleData.POST_FIGHT_STANDUP_DELAY + 0.1)
	var s := f.a.combat
	assert_eq(s.down_state, &"down", "released like the bottom")
	assert_eq(s.down_duration, INF)
	assert_eq(s.g_state, &"")
	assert_eq(s.g_prev_state, &"guard")
	assert_eq(s.g_prev_role, &"top")
	assert_eq(absf(s.fall_side), 0.6)
	_run(f, GrappleData.STANDUP_TIME + 0.2)
	# He slumps away from the winner (fall_side + = his left).
	var m := f.a.movement
	var to_w := Vector2(f.b.movement.x - m.x, f.b.movement.z - m.z)
	assert_gt(to_w.length(), 0.3, "the winner stood up beside him")
	assert_lt(to_w.dot(Vector2(cos(m.yaw), -sin(m.yaw))) * s.fall_side, 0.0, "slumps away from the winner")
	assert_eq(f.sys.method, &"ko", "the result does not change")
	assert_eq(s.down_state, &"down", "stays down")


func test_rnc_finishes_the_fight() -> void:
	var f := _ground(&"back", 0, &"bjj", &"striker")
	f.a.commands.grapple = &"advance"
	_step(f)
	assert_eq(f.g.action_of(0), &"choke_sink")
	_run(f, GrappleSystem.sink_time(f.a.attributes))
	assert_true(f.g.choke_active)
	assert_true(_has(f, &"choke", 0))
	assert_eq(f.g.action_of(0), &"choking")
	var anim := CombatAnimState.new()
	f.b.combat.get_anim_state(anim, 1.0)
	assert_gt(anim.choke, 0.1)
	var steps := 0
	while not f.sys.fight_over and steps < 1200:
		_step(f)
		steps += 1
	assert_true(f.sys.fight_over)
	assert_eq(f.sys.method, &"submission")
	assert_eq(f.sys.winner, 0)
	var sub := _first(f, &"submission")
	assert_true(sub != null and sub.strike == &"rnc" and sub.attacker == 0)
	assert_false(f.b.combat.ko, "no ko flag for a submission")
	f.b.combat.get_anim_state(anim, 1.0)
	assert_true(anim.tapped)
	assert_eq(anim.grapple, &"back")
	# The winner stands up into the celebration, the loser stays where they are.
	var bx := f.b.movement.x
	_run(f, GrappleData.POST_FIGHT_STANDUP_DELAY + GrappleData.STANDUP_TIME + 1.5)
	f.a.combat.get_anim_state(anim, 1.0)
	assert_eq(anim.grapple, &"")
	assert_gt(anim.celebrate, 0.3)
	f.b.combat.get_anim_state(anim, 1.0)
	assert_eq(anim.grapple, &"back")
	assert_eq(anim.grapple_role, &"bottom")
	assert_near(f.b.movement.x, bx, 1e-3)
	f.sys.reset(f.a, f.b, 3)
	assert_eq(f.g.state, &"")
	assert_false(f.sys.fight_over)


func test_hand_fighting_escapes_the_choke() -> void:
	var f := _ground(&"back", 0, &"striker", &"bjj")
	f.a.commands.grapple = &"advance"
	_run(f, GrappleSystem.sink_time(f.a.attributes) + DT)
	assert_true(f.g.choke_active)
	f.b.commands.block = true
	var steps := 0
	while f.g.choke_active and steps < 600:
		if steps % 6 == 0:
			f.b.commands.grapple = &"advance"
		_step(f)
		steps += 1
	assert_false(f.g.choke_active)
	assert_false(f.sys.fight_over)
	assert_true(_has(f, &"choke_escape", 1))
	assert_eq(f.g.state, &"back", "stays on the back")
	assert_gt(f.g.choke_cooldown, 3.5)
	f.a.commands.grapple = &"advance"
	_step(f)
	assert_ne(f.g.action_of(0), &"choke_sink", "choke cooldown")


func test_tired_hands_loosen_a_choke_less() -> void:
	var relief: Array[float] = []
	for stamina: float in [100.0, 0.0]:
		var f := _ground(&"back", 0, &"striker", &"striker")
		f.a.commands.grapple = &"advance"
		f.g.force_roll = 0.0
		_run(f, GrappleSystem.sink_time(f.a.attributes) + DT)
		assert_true(f.g.choke_active)
		f.b.combat.stamina = stamina
		f.g.choke = 0.5
		f.b.commands.grapple = &"advance"
		f.g.pre_step(DT, f.a, f.b)
		relief.append(0.5 - f.g.choke)
	assert_gt(relief[0], 0.0)
	assert_near(relief[1], relief[0] * StaminaSystem.GRIP[3], 1e-4)


func test_referee_stands_them_up_after_stalling() -> void:
	var f := _ground(&"guard")
	_run(f, GrappleData.STALL_TIME - 0.5)
	assert_eq(f.g.state, &"guard")
	_run(f, 0.6)
	assert_eq(f.g.state, &"standup")
	assert_true(_has(f, &"standup", -1))
	_run(f, GrappleData.STANDUP_TIME + DT)
	assert_eq(f.g.state, &"")


func test_layout_matches_the_contract() -> void:
	for st: StringName in [&"clinch", &"guard", &"half_guard", &"side_control", &"mount", &"back"]:
		var f := _duel(0.8)
		f.a.movement.reset(0.3, -0.2, 0.4)
		f.b.movement.reset(0.6, 0.6, 0.4 + PI)
		f.g.debug_enter(st, 0, f.a, f.b)
		_run(f, 2.0)
		var g := f.g
		var l: Dictionary = GrappleData.LAYOUT[st]
		var y := g.anchor_yaw
		assert_near(g.anchor_x, 0.45, 1e-6, "anchor at the midpoint")
		assert_near(g.anchor_z, 0.2, 1e-6)
		assert_near(y, FighterMovement.wrap_angle(0.4 + PI), 1e-6, "anchor yaw: the bottom's facing")
		var bm := f.b.movement
		assert_near(bm.x, g.anchor_x, 1e-4, "%s bottom x" % st)
		assert_near(bm.z, g.anchor_z, 1e-4, "%s bottom z" % st)
		assert_near(FighterMovement.wrap_angle(bm.yaw - y), 0.0, 1e-4)
		var fwd: float = l.fwd
		var lat: float = l.lat
		var am := f.a.movement
		assert_near(am.x, g.anchor_x + sin(y) * fwd + cos(y) * lat, 1e-4, "%s top x" % st)
		assert_near(am.z, g.anchor_z + cos(y) * fwd - sin(y) * lat, 1e-4, "%s top z" % st)
		assert_near(FighterMovement.wrap_angle(am.yaw - y - float(l.yaw_off)), 0.0, 1e-4, "%s top yaw" % st)
		assert_eq(am.vx, 0.0)


func test_anchor_stays_inside_the_cage() -> void:
	var f := _duel(0.8, &"striker", &"striker", 1, 0.0, 3.4)
	f.g.force_roll = 0.0
	f.a.commands.grapple = &"clinch"
	_run(f, 0.5)
	assert_eq(f.g.state, &"clinch")
	# Standing they may be right at the fence; lying down needs more room.
	assert_ge(f.bounds.distance_to_fence(f.g.anchor_x, f.g.anchor_z), GrappleData.CAGE_GAP - 1e-6)
	var d := _duel(0.8, &"striker", &"striker", 1, 2.9, 2.9)
	d.g.debug_enter(&"mount", 0, d.a, d.b)
	_run(d, 1.0)
	assert_ge(d.bounds.distance_to_fence(d.g.anchor_x, d.g.anchor_z), GrappleData.ANCHOR_FENCE_MARGIN - 1e-6)
	assert_near(d.b.movement.x, d.g.anchor_x, 1e-3)


func _scripted(seed: int) -> String:
	var f := _duel(1.2, &"wrestler", &"bjj", seed)
	var out := ""
	for i in 1800:
		if i % 40 == 0:
			f.a.commands.grapple = &"takedown" if f.g.state == &"" else &"advance"
		if i % 25 == 7:
			f.a.commands.strike = &"jab"
		if i % 33 == 3:
			f.b.commands.grapple = [&"advance", &"takedown", &"clinch"][(i / 33) % 3]
		if f.g.state == &"":
			f.ia.set_to(f.b.movement.x - f.a.movement.x, f.b.movement.z - f.a.movement.z)
		_step(f)
		if f.sys.fight_over:
			break
	for e in f.events:
		out += "%s%d%s " % [e.type, e.attacker, e.strike]
	return out + " | %s %.5f %.5f %.5f" % [f.g.state, f.b.health.head, f.a.combat.stamina, f.a.movement.x]


func test_same_seed_same_grapple_fight() -> void:
	var r1 := _scripted(7)
	var r2 := _scripted(7)
	assert_eq(r1, r2)
	assert_true(r1.contains("takedown"), "the script actually grapples")


func test_follow_up_dive_on_a_downed_opponent() -> void:
	var f := _duel(1.0)
	f.b.combat.daze = 60.0
	f.a.commands.strike = &"cross"
	var steps := 0
	while f.b.combat.down_state != &"down" and steps < 120:
		_step(f)
		steps += 1
	assert_eq(f.b.combat.down_state, &"down")
	f.a.commands.grapple = &"advance"
	_step(f)
	assert_eq(f.g.state, &"takedown")
	assert_eq(f.g.action_of(0), &"dive")
	assert_eq(f.b.combat.down_state, &"", "no longer counts as down")
	var e := _first(f, &"takedown")
	assert_true(e != null and e.strike == &"side_control")
	_run(f, GrappleData.DIVE_TIME)
	assert_eq(f.g.state, &"side_control")
	assert_eq(f.g.top, 0)


func test_no_grapple_commands_no_grapple() -> void:
	var f := _duel(1.0)
	f.a.commands.strike = &"cross"
	f.b.commands.strike = &"jab"
	_run(f, 2.0)
	assert_eq(f.g.state, &"")
	assert_eq(f.g.action_of(0), &"")
	assert_true(_has(f, &"hit"))


func test_reset_clears_the_force_roll_hook() -> void:
	var f := _duel(1.0)
	f.g.force_roll = 0.0
	f.sys.reset(f.a, f.b, 2)
	assert_eq(f.g.force_roll, -1.0)


func test_escape_during_the_sink_does_not_erase_a_locked_choke() -> void:
	var f := _ground(&"back", 0, &"bjj", &"striker")
	f.a.commands.grapple = &"advance"
	_step(f)
	f.b.commands.grapple = &"advance"
	_step(f)
	assert_eq(f.g.action_of(1), &"escape", "escape started during the sink")
	_run(f, GrappleSystem.sink_time(f.a.attributes))
	assert_true(f.g.choke_active)
	assert_eq(f.g.action_of(1), &"", "the escape is lost when the choke locks")
	_run(f, GrappleData.ESCAPE_TIME * 1.5)
	assert_eq(f.g.state, &"back")
	assert_true(f.g.choke_active, "the choke is still on")


func _simultaneous(a_id: StringName, b_id: StringName, button: StringName, parity: int) -> Duel:
	var f := _duel(0.9, a_id, b_id, 5)
	f.g.force_roll = 0.5
	for i in parity:
		_step(f)
	f.a.commands.grapple = button
	f.b.commands.grapple = button
	_step(f)
	return f


func test_simultaneous_presses_do_not_depend_on_resolve_order() -> void:
	for button: StringName in [&"takedown", &"clinch"]:
		var action := &"shoot" if button == &"takedown" else &"clinch_reach"
		for swap in 2:
			var a_id := &"wrestler" if swap == 0 else &"striker"
			var b_id := &"striker" if swap == 0 else &"wrestler"
			var wrestler := 0 if swap == 0 else 1
			for parity in 2:
				var f := _simultaneous(a_id, b_id, button, parity)
				var ctx := "%s swap %d parity %d" % [button, swap, parity]
				assert_eq(f.g.action_of(wrestler), action, "the better wrestler wins the scramble: " + ctx)
				assert_eq(f.g.action_of(1 - wrestler), &"", "the other press is dropped: " + ctx)
				assert_false(_has(f, &"sprawl"), "no free sprawl: " + ctx)
	# A sprawl needs a shoot that was already running at the start of the step.
	var s := _duel(1.2, &"wrestler", &"striker")
	s.g.force_roll = 0.0
	s.a.commands.grapple = &"takedown"
	_step(s)
	s.b.commands.grapple = &"takedown"
	_step(s)
	assert_eq(s.g.action_of(1), &"sprawl")


func test_body_hurt_fighter_can_hand_fight_and_block_a_choke() -> void:
	var f := _ground(&"back", 0, &"bjj", &"striker")
	f.a.commands.grapple = &"advance"
	_run(f, GrappleSystem.sink_time(f.a.attributes) + DT)
	assert_true(f.g.choke_active)
	f.b.combat.body_hurt = 5.0
	f.b.commands.block = true
	var c := f.g.choke
	f.b.commands.grapple = &"advance"
	_step(f)
	assert_eq(f.g.action_of(1), &"hand_fight")
	assert_lt(f.g.choke, c)
	_run(f, 0.2)
	assert_gt(f.b.combat.guard, 0.9, "block held while doubled over")


func test_covered_hits_neither_knock_out_nor_stop_the_stall_clock() -> void:
	var f := _ground(&"mount")
	f.b.commands.block = true
	_run(f, 0.2)
	f.b.health.head = 0.5
	f.a.commands.strike = &"rear_hook"
	_run(f, 0.8)
	assert_true(_has(f, &"blocked"))
	assert_eq(f.b.health.head, 0.0)
	assert_false(f.sys.fight_over, "empty head, but the elbow landed on the cover")

	var s := _ground(&"guard")
	s.b.commands.block = true
	var t := 0.0
	while t < GrappleData.STALL_TIME + 0.5:
		if int(t / DT) % 30 == 0:
			s.a.commands.strike = &"jab"
		_step(s)
		t += DT
	assert_true(_has(s, &"blocked"))
	assert_false(_has(s, &"hit"))
	assert_true(_has(s, &"standup", -1), "a turtled bottom gets stood up")


func test_ground_rocked_callout_does_not_repeat() -> void:
	var f := _ground(&"mount")
	var c := DamageSystem.chin(f.b.combat, 100.0)
	f.b.combat.daze = DamageSystem.KNOCKDOWN * c + 1.0
	for i in 2:
		f.a.commands.strike = &"jab"
		_run(f, 0.5)
	var n := 0
	for e in f.events:
		if e.type == &"rocked":
			n += 1
	assert_eq(f.b.combat.ground_hurt, 2)
	assert_eq(n, 1, "one rocked callout per streak")
	assert_false(f.sys.fight_over)


func test_shooter_cannot_block_and_lunge_keeps_bodies_apart() -> void:
	var f := _duel(1.0, &"wrestler", &"striker")
	f.g.force_roll = 0.99
	f.a.commands.block = true
	_run(f, 0.3)
	assert_gt(f.a.combat.guard, 0.9)
	f.a.commands.grapple = &"takedown"
	_step(f)
	assert_eq(f.g.action_of(0), &"shoot")
	assert_eq(f.a.combat.guard, 0.0, "guard drops on the first frame")
	var min_d := 10.0
	for i in 24:
		_step(f)
		min_d = minf(min_d, _dist(f))
	assert_ge(min_d, 2.0 * FighterMovement.BODY_RADIUS - 1e-6, "no overlap")
	assert_lt(min_d, GrappleData.SHOOT_FINISH_RANGE, "close enough for the roll")


func test_slam_goes_through_the_damage_system() -> void:
	var f := _duel(1.0, &"wrestler", &"striker")
	f.g.force_roll = 0.0
	f.b.health.body = 52.0
	f.a.commands.grapple = &"takedown"
	_run(f, GrappleData.SHOOT_TIME + GrappleData.TAKEDOWN_TIME + 2.0 * DT)
	assert_eq(f.g.state, &"half_guard")
	assert_close(f.b.health.body, 48.0, 3)
	assert_true(_has(f, &"body_hurt", 0), "the slam crosses 50 body health")
	assert_gt(f.b.combat.body_hurt, 0.0)


func test_sweep_from_half_guard_lands_in_guard_and_sweeps_cool_down() -> void:
	var f := _ground(&"half_guard")
	f.b.commands.grapple = &"takedown"
	_step(f)
	_run(f, f.g.action_len_of(1))
	assert_eq(f.g.state, &"guard", "sweep from half guard: new top in guard")
	assert_eq(f.g.top, 1)
	# The swept fighter (now bottom in guard) cannot sweep straight back.
	f.a.commands.grapple = &"takedown"
	_step(f)
	assert_eq(f.g.action_of(0), &"", "sweep cooldown")
	_run(f, GrappleData.SWEEP_COOLDOWN)
	f.a.commands.grapple = &"takedown"
	_step(f)
	assert_eq(f.g.action_of(0), &"sweep", "after the cooldown")


func test_fight_over_without_winner_does_not_crash() -> void:
	var f := _ground(&"mount")
	f.sys.fight_over = true
	f.sys.winner = -1
	_run(f, GrappleData.POST_FIGHT_STANDUP_DELAY + 0.5)
	assert_eq(f.g.state, &"mount")


func test_submission_skill_sinks_faster_and_holds_the_back() -> void:
	var bjj: Dictionary = FighterAttributes.ARCHETYPES[&"bjj"].attributes
	var wre: Dictionary = FighterAttributes.ARCHETYPES[&"wrestler"].attributes
	assert_lt(GrappleSystem.sink_time(bjj), GrappleSystem.sink_time(wre) - 0.05, "BJJ sinks faster")
	assert_gt(GrappleSystem.sink_chance(bjj, bjj, false), GrappleSystem.sink_chance(wre, bjj, false) + 0.2)
	# Escaping the back of a choke specialist is harder than the plain hold.
	var plain := GrappleData.ESCAPE_BASE - float(GrappleData.POSITION_HOLD[&"back"]) \
			+ (GrappleSystem.bottom_skill(bjj) - GrappleSystem.top_skill(bjj)) * GrappleData.ESCAPE_MUL
	assert_close(GrappleSystem.escape_chance(bjj, bjj, &"back"),
			maxf(plain - GrappleData.BACK_HOLD_SUB_MUL * 0.96, GrappleData.ESCAPE_MIN), 4)
	var str: Dictionary = FighterAttributes.ARCHETYPES[&"striker"].attributes
	assert_close(GrappleSystem.escape_chance(str, wre, &"back"), GrappleData.ESCAPE_MIN, 4,
			"never hopeless under a strong top")


func test_clinch_reach_keeps_half_a_guard() -> void:
	var f := _duel(0.9)
	f.g.force_roll = 0.99
	f.a.commands.block = true
	_run(f, 0.3)
	f.a.commands.grapple = &"clinch"
	_run(f, 0.1)
	assert_eq(f.g.action_of(0), &"clinch_reach")
	assert_near(f.a.combat.guard, GrappleData.CLINCH_REACH_GUARD, 1e-6)


func test_back_take_and_getup_scale_with_submission_skill() -> void:
	var bjj: Dictionary = FighterAttributes.ARCHETYPES[&"bjj"].attributes
	var wre: Dictionary = FighterAttributes.ARCHETYPES[&"wrestler"].attributes
	assert_gt(GrappleSystem.advance_chance(bjj, wre, false, false, true),
			GrappleSystem.advance_chance(bjj, wre, false, false) + 0.4, "BJJ takes the back from mount")
	assert_lt(GrappleSystem.getup_chance(wre, bjj), GrappleSystem.getup_chance(wre, wre) - 0.05,
			"harder to get up under a submission specialist")
