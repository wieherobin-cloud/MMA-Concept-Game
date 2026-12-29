extends TestCase
## Port of tests/Combat.test.ts.

const DT := 1.0 / 60.0
const STRIKER := FighterAttributes.ARCHETYPES[&"striker"]


class Fight:
	var a: TestCombatant
	var b: TestCombatant
	var sys := CombatSystem.new()
	var bounds := OctagonBounds.new()


## a at (0,0) facing +Z, b at (0,d) facing a (yaw PI) unless `b_yaw` is given.
func _setup(d: float, b_yaw: float = PI, a_id: StringName = &"striker", b_id: StringName = &"striker") -> Fight:
	var f := Fight.new()
	f.a = TestCombatant.new(a_id)
	f.b = TestCombatant.new(b_id)
	f.a.movement.reset(0, 0, 0)
	f.b.movement.reset(0, d, b_yaw)
	return f


## One fixed step without movement (positions stay put; knockback velocity is ignored).
func _step(f: Fight) -> Array[CombatEvent]:
	f.sys.pre_step(DT, f.a, f.b)
	f.sys.post_step(DT, f.a, f.b)
	return f.sys.events


## One fixed step with movement (lunges, knockback).
func _step_moving(f: Fight) -> void:
	f.sys.step(DT, f.a, f.b, f.bounds)


## Run steps, collecting copies of all events.
func _run(f: Fight, steps: int) -> Array[CombatEvent]:
	var all: Array[CombatEvent] = []
	for i in steps:
		for e in _step(f):
			all.append(CombatEvent.new().copy_from(e))
	return all


func _striker_def(zone: StringName) -> float:
	return DefenseSystem.defence_factor(STRIKER.attributes, zone)


# --- strike timing -----------------------------------------------------------------

func test_maps_attribute_speed() -> void:
	assert_close(StrikeSystem.strike_speed_factor(90), 0.95, 3)
	assert_close(StrikeSystem.strike_speed_factor(65), 1.07, 3)


func test_runs_phases_with_scaled_lengths() -> void:
	var f := _setup(3)
	var a := f.a
	var jab: Dictionary = StrikeData.STRIKES[&"jab"]
	var ts := StrikeSystem.strike_speed_factor(STRIKER.attributes.punch_speed)
	a.commands.strike = &"jab"
	_step(f)
	assert_eq(a.commands.strike, &"")
	assert_eq(a.combat.strike, &"jab")
	assert_close(a.combat.time_scale, ts, 6)
	assert_eq(a.combat.phase, &"startup")
	var phases: Array[StringName] = [a.combat.phase]
	var steps := 1
	while a.combat.strike != &"" and steps < 200:
		_step(f)
		phases.append(a.combat.phase if a.combat.strike != &"" else &"idle")
		steps += 1
	var total: float = (jab.startup + jab.active + jab.recovery) * ts
	assert_eq(steps, ceili(total / DT - 1e-6))
	assert_eq(phases.find(&"active"), ceili(jab.startup * ts / DT - 1e-6) - 1)
	assert_eq(phases.find(&"recovery"), ceili((jab.startup + jab.active) * ts / DT - 1e-6) - 1)


func test_wrestler_is_slower_than_striker() -> void:
	var f := _setup(3, PI, &"striker", &"wrestler")
	f.a.commands.strike = &"cross"
	f.b.commands.strike = &"cross"
	_step(f)
	assert_gt(f.b.combat.time_scale, f.a.combat.time_scale)


func test_an_empty_tank_slows_strikes() -> void:
	var f := _setup(3)
	f.a.combat.stamina = 0
	f.a.commands.strike = &"jab"
	_step(f)
	assert_close(f.a.combat.time_scale, 0.95 * StaminaSystem.STRIKE_TIME[3], 3)


func test_buffers_strike_in_recovery_and_cancels_early() -> void:
	var f := _setup(3)
	var a := f.a
	var jab: Dictionary = StrikeData.STRIKES[&"jab"]
	a.commands.strike = &"jab"
	_step(f)
	while a.combat.phase != &"recovery":
		_step(f)
	a.commands.strike = &"lead_hook"
	_step(f)
	assert_eq(a.combat.strike, &"jab")
	assert_eq(a.combat.queued, &"lead_hook")
	var prev_elapsed := a.combat.elapsed
	while a.combat.strike == &"jab":
		prev_elapsed = a.combat.elapsed
		_step(f)
	assert_eq(a.combat.strike, &"lead_hook")
	var ts := 0.95
	var total: float = (jab.startup + jab.active + jab.recovery) * ts
	# Cancelled early: the jab never reached its natural end.
	assert_lt(prev_elapsed + DT, total)
	assert_le(total - (prev_elapsed + DT), jab.cancel_window * ts + 1e-9)


## Rhythm: the other side of the body flows (earlier cancel), the same side is slower and weaker.
func test_weight_transfer_between_strikes() -> void:
	var starts := {}
	for next: StringName in [&"cross", &"lead_hook"]:
		var f := _setup(3)
		f.a.commands.strike = &"jab"
		_step(f)
		f.a.commands.strike = next
		var n := 0
		while f.a.combat.strike != next and n < 60:
			f.a.commands.strike = next
			_step(f)
			n += 1
		starts[next] = n
		assert_eq(f.a.combat.stuck, next == &"lead_hook")
	assert_lt(starts[&"cross"], starts[&"lead_hook"], "alternating sides chains faster")


## Mashing: strikes beyond BURST_FREE without a pause cost more and lose power; a pause resets.
func test_long_bursts_tire_and_weaken() -> void:
	var s: FighterCombatState = _setup(3).a.combat
	s.burst = StrikeSystem.BURST_FREE
	assert_eq(StrikeSystem.rhythm_damage_factor(s), 1.0)
	s.burst = StrikeSystem.BURST_FREE + 3
	assert_lt(StrikeSystem.rhythm_damage_factor(s), 0.8)
	var f := _setup(3)
	f.a.combat.burst = 9
	for i in 30:
		_step(f)
	assert_eq(f.a.combat.burst, 0, "a pause clears the burst")


## A head kick at an opponent nearer than its reach lands on the head, not on the body.
func test_close_head_kick_hits_the_head() -> void:
	for d: float in [0.72, 0.85, 1.0, 1.2]:
		var f := _setup(d)
		f.a.commands.strike = &"head_kick"
		for i in 60:
			_step(f)
		assert_eq(f.b.combat.last_hit_zone, &"head", "head kick at %.2f m" % d)


## The special strikes: the superman punch closes the distance, the front kick shoves away.
func test_special_strikes() -> void:
	var f := _setup(1.9)
	f.a.commands.strike = &"superman"
	for i in 40:
		_step_moving(f)
	assert_eq(f.b.combat.last_hit_zone, &"head", "superman punch reaches from 1.9 m")
	var push := {}
	for id: StringName in [&"front_kick", &"body_kick"]:
		var g := _setup(1.1)
		g.a.commands.strike = id
		for i in 60:
			_step_moving(g)
		assert_eq(g.b.combat.last_hit_zone, &"body")
		push[id] = g.b.movement.z - g.a.movement.z
	assert_gt(push[&"front_kick"], push[&"body_kick"], "the push kick makes room")


func test_buffer_expires_and_cannot_start_in_hitstun() -> void:
	var f := _setup(3)
	f.a.combat.hitstun = 0.5
	f.a.commands.strike = &"jab"
	for i in 25:
		_step(f)
	assert_eq(f.a.combat.strike, &"")
	assert_eq(f.a.combat.queued, &"")


func test_strike_queued_in_hitstun_starts_when_stun_ends() -> void:
	var f := _setup(3)
	f.a.combat.hitstun = 0.1
	f.a.commands.strike = &"jab"
	_step(f)
	assert_eq(f.a.combat.strike, &"")
	for i in 6:
		_step(f)
	assert_eq(f.a.combat.strike, &"jab")


# --- stamina -------------------------------------------------------------------------

func test_strike_cost_scales_with_stamina_attribute() -> void:
	assert_close(StaminaSystem.strike_stamina_cost(StrikeData.STRIKES[&"cross"], 85), 4.5 * 0.895, 6)
	var f := _setup(3)
	f.a.commands.strike = &"head_kick"
	_step(f)
	assert_close(f.a.combat.stamina, 100.0 - StaminaSystem.strike_stamina_cost(StrikeData.STRIKES[&"head_kick"], 85), 6)


func test_regen_waits_after_strike_then_runs_at_recovery_rate() -> void:
	var f := _setup(3)
	var a := f.a
	a.combat.stamina = 60
	a.commands.strike = &"jab"
	_step(f)
	var after_cost := a.combat.stamina
	while a.combat.strike != &"":
		_step(f)
	assert_close(a.combat.stamina, after_cost, 6, "no regen during the strike")
	for i in 33:
		_step(f)  # ~0.57 s after the strike: still in the delay
	assert_close(a.combat.stamina, after_cost, 6, "still in the regen delay")
	for i in 4:
		_step(f)
	assert_gt(a.combat.stamina, after_cost)
	var s0 := a.combat.stamina
	for i in 60:
		_step(f)
	var rate := 8.0 * FighterAttributes.attribute_modifier(STRIKER.attributes.recovery)
	assert_close(a.combat.stamina - s0, rate * 1.0, 6)


func test_guard_regen_fast_drain_and_clamp() -> void:
	var f := _setup(3)
	var a := f.a
	a.combat.stamina = 50
	a.commands.block = true
	for i in 10:
		_step(f)
	var s0 := a.combat.stamina
	for i in 60:
		_step(f)
	var rate := 8.0 * FighterAttributes.attribute_modifier(STRIKER.attributes.recovery)
	assert_close(a.combat.stamina - s0, rate * 0.4, 2)

	a.commands.block = false
	a.movement.vz = 3
	var s1 := a.combat.stamina
	for i in 60:
		_step(f)
	assert_close(a.combat.stamina, s1 - StaminaSystem.FAST_MOVE_DRAIN, 3)
	a.movement.vz = 0

	a.combat.stamina = 99.9
	for i in 120:
		_step(f)
	assert_eq(a.combat.stamina, 100.0)

	a.combat.stamina = 1
	a.commands.strike = &"head_kick"
	_step(f)
	assert_eq(a.combat.stamina, 0.0)
	assert_eq(a.combat.strike, &"head_kick", "allowed even when exhausted")


# --- hit detection geometry ----------------------------------------------------------

func test_local_to_world_left_and_forward() -> void:
	var m := FighterMovement.new()
	m.reset(1, 2, PI / 2.0)  # facing +X
	var right_x := -cos(m.yaw)
	var right_z := sin(m.yaw)
	var out := HitDetection.local_to_world(1, 2, m.yaw, 1, 1.5, 0, 1)
	# Local +X (left) is opposite of FighterMovement's right vector.
	assert_close(out.x - 1.0, -right_x, 6)
	assert_close(out.z - 2.0, -right_z, 6)
	assert_eq(out.y, 1.5)
	var fwd := HitDetection.local_to_world(1, 2, m.yaw, 0, 0, 1, 1)
	assert_close(fwd.x, 2, 6)
	assert_close(fwd.z, 2, 6)


func test_segment_segment_closest_distance() -> void:
	var pair := ClosestPair.new()
	var d2 := HitDetection.closest_segment_segment(pair, Vector3(-1, 0, 0), Vector3(1, 0, 0),
			Vector3(0, 1, -1), Vector3(0, 1, 1))
	assert_close(sqrt(d2), 1, 6)
	assert_close(pair.a.x, 0, 6)
	assert_close(pair.b.y, 1, 6)


func test_swept_test_does_not_tunnel() -> void:
	var vol := HurtVolumes.new()
	vol.update(0, 1, PI, 1)
	var hd := HitDetection.new()
	# Endpoints both outside the head, segment passes through it.
	var hit := hd.test_strike(vol, &"head", Vector3(0, 1.68, 0.5), Vector3(0, 1.68, 1.5), 0.05)
	assert_eq(hit, HitDetection.PART_HEAD)
	var miss := hd.test_strike(vol, &"head", Vector3(0, 2.2, 0.5), Vector3(0, 2.2, 1.5), 0.05)
	assert_eq(miss, HitDetection.PART_NONE)


func test_leg_test_picks_closer_leg() -> void:
	var vol := HurtVolumes.new()
	vol.update(0, 1, PI, 1)  # lead (left) leg at world x -0.11, z 0.88
	var hd := HitDetection.new()
	var part := hd.test_strike(vol, &"legs", Vector3(-0.11, 0.45, 0.6), Vector3(-0.11, 0.45, 0.8), 0.1)
	assert_eq(part, HitDetection.PART_LEG_L)


# --- hits and damage -----------------------------------------------------------------

func test_jab_hits_head_at_close_range_with_event() -> void:
	var f := _setup(1.0)
	# b's body-shaped head volume in its stance (HurtProxy; it stays in the stance until hit).
	var vol := HurtVolumes.new()
	vol.update_combatant(f.b, f.a)
	var head_a := vol.p[HurtProxy.P_HEAD_A]
	var head_b := vol.p[HurtProxy.P_HEAD_B]
	var neck_a := vol.p[HurtProxy.P_NECK_A]
	var neck_b := vol.p[HurtProxy.P_NECK_B]
	f.a.commands.strike = &"jab"
	var ev := _run(f, 30)
	if not assert_eq(ev.size(), 1):
		return
	var e := ev[0]
	assert_eq(e.type, &"hit")
	assert_eq(e.attacker, 0)
	assert_eq(e.strike, &"jab")
	assert_eq(e.zone, &"head")
	var expected := 4.0 * FighterAttributes.attribute_modifier(88) * _striker_def(&"head")
	assert_close(e.damage, expected, 6)
	assert_close(f.b.health.head, 100.0 - expected * CombatSystem.HEAD_WEAR, 5)
	# Impact on b's head zone (head capsule HEAD_R or neck capsule NECK_R): on its surface, or
	# at the glove centre line where that passes inside the volume (HitDetection._write_impact),
	# on the attacker's side.
	var surf := minf(_seg_dist(e.position, head_a, head_b) - HitDetection.HEAD_R * vol.scale,
			_seg_dist(e.position, neck_a, neck_b) - HitDetection.NECK_R * vol.scale)
	assert_lt(surf, 0.002, "impact %s inside / on the head zone" % e.position)
	assert_gt(surf, -HitDetection.HEAD_R * vol.scale)
	assert_lt(e.position.z, head_a.z, "on the side facing the attacker")
	assert_eq(f.b.combat.last_hit_zone, &"head")
	assert_eq(f.b.combat.last_hit_blocked, false)


func test_jab_misses_at_2m() -> void:
	var f := _setup(2.0)
	f.a.commands.strike = &"jab"
	assert_eq(_run(f, 30).size(), 0)
	assert_eq(f.b.health.head, 100.0)


func test_attacker_index_1_and_event_pool_reuse() -> void:
	var f := _setup(1.0)
	f.b.commands.strike = &"cross"
	var ev := _run(f, 40)
	if not assert_eq(ev.size(), 1):
		return
	assert_eq(ev[0].attacker, 1)
	assert_eq(ev[0].zone, &"head")
	assert_lt(f.a.health.head, 100)


func test_head_strike_fallback_lands_on_body_at_0_6() -> void:
	var f := _setup(1.0)
	f.b.height_scale = 1.25  # head out of reach, chest at punch height
	f.a.commands.strike = &"cross"
	var ev := _run(f, 40)
	if not assert_eq(ev.size(), 1):
		return
	assert_eq(ev[0].zone, &"body")
	var expected := 8.0 * 0.6 * FighterAttributes.attribute_modifier(88) * _striker_def(&"body")
	assert_close(ev[0].damage, expected, 6)


func test_each_strike_hits_at_most_once() -> void:
	var f := _setup(0.8)
	f.a.commands.strike = &"lead_hook"
	assert_eq(_run(f, 60).size(), 1)


func test_body_level_jab_hits_body_and_drains_stamina() -> void:
	var f := _setup(1.0)
	f.a.commands.strike = &"jab"
	f.a.commands.body_level = true
	var ev := _run(f, 30)
	if not assert_eq(ev.size(), 1):
		return
	assert_eq(ev[0].zone, &"body")
	var expected := 4.0 * 0.9 * FighterAttributes.attribute_modifier(88) * _striker_def(&"body")
	assert_close(ev[0].damage, expected, 6)
	assert_close(ev[0].stamina_damage, expected * 0.8, 6)
	assert_close(f.b.health.body, 100.0 - expected, 6)


func test_block_reduces_to_chip_and_drains_stamina() -> void:
	var f := _setup(1.0)
	f.b.commands.block = true
	for i in 10:
		_step(f)
	assert_eq(f.b.combat.block_weight(), 1.0)
	var st := f.b.combat.stamina
	f.a.commands.strike = &"cross"
	var ev := _run(f, 40)
	if not assert_eq(ev.size(), 1):
		return
	assert_eq(ev[0].type, &"blocked")
	var full := 8.0 * FighterAttributes.attribute_modifier(88) * _striker_def(&"head")
	assert_close(ev[0].damage, full * 0.15, 6)
	assert_close(ev[0].stamina_damage, full * 0.6, 6)
	assert_eq(ev[0].counter, false)
	assert_lt(f.b.combat.stamina, st - 4.7)
	assert_eq(f.b.combat.last_hit_blocked, true)
	assert_eq(f.b.combat.hitstun, 0.0)


func test_defender_facing_away_cannot_block() -> void:
	assert_eq(DefenseSystem.is_in_front(0, 1, 0, 0, 0), false)
	# b faces away (+Z); 0.9 m: turned away, its guarded head is ~0.2 m further than facing.
	var f := _setup(0.9, 0)
	f.b.commands.block = true
	for i in 10:
		_step(f)
	f.a.commands.strike = &"jab"
	var ev := _run(f, 30)
	if not assert_eq(ev.size(), 1):
		return
	assert_eq(ev[0].type, &"hit")


func test_leg_kicks_ignore_guard_and_hit_lead_leg() -> void:
	var f := _setup(1.0)
	f.b.commands.block = true
	for i in 10:
		_step(f)
	f.a.commands.strike = &"leg_kick"
	var ev := _run(f, 60)
	if not assert_eq(ev.size(), 1):
		return
	assert_eq(ev[0].type, &"hit")
	assert_eq(ev[0].zone, &"legs")
	assert_lt(f.b.health.leg_l, 100)
	assert_eq(f.b.health.leg_r, 100.0)
	var expected := 7.0 * FighterAttributes.attribute_modifier(80) * _striker_def(&"legs")
	assert_close(ev[0].damage, expected, 6)
	assert_gt(f.b.combat.last_hit_side, 0, "rear-leg kick lands from the defender's left")


func test_leg_kick_to_turned_fighter_can_hit() -> void:
	# b turned so its rear (right) leg faces the attacker's kick path.
	var f := _setup(1.0, PI + 1.4)
	f.a.commands.strike = &"leg_kick"
	var ev := _run(f, 60)
	assert_eq(ev.size(), 1)
	assert_lt(f.b.health.leg_r + f.b.health.leg_l, 200)


func test_counter_in_startup_does_1_25_and_interrupts() -> void:
	var f := _setup(1.0)
	# a jabs; b throws a head kick so it is still in startup when the jab lands.
	f.a.commands.strike = &"jab"
	f.b.commands.strike = &"head_kick"
	var ev := _run(f, 12)
	if not assert_eq(ev.size(), 1):
		return
	assert_eq(ev[0].counter, true)
	var base := 4.0 * FighterAttributes.attribute_modifier(88) * _striker_def(&"head")
	assert_close(ev[0].damage, base * 1.25, 6)
	assert_eq(f.b.combat.strike, &"")


func test_fatigue_lowers_damage() -> void:
	var fresh := _setup(1.0)
	fresh.a.commands.strike = &"jab"
	var ev1 := _run(fresh, 30)
	var tired := _setup(1.0)
	tired.a.combat.stamina = 0
	tired.a.commands.strike = &"jab"
	var ev2 := _run(tired, 30)
	if not (assert_eq(ev1.size(), 1) and assert_eq(ev2.size(), 1)):
		return
	assert_close(ev2[0].damage, ev1[0].damage * StaminaSystem.POWER[3], 6)


func test_health_clamps_at_0() -> void:
	var f := _setup(1.0)
	f.b.health.head = 1
	f.a.commands.strike = &"head_kick"
	_run(f, 80)
	assert_eq(f.b.health.head, 0.0)


# --- movement modifiers --------------------------------------------------------------

func test_strike_slows_movement_and_freezes_rotation() -> void:
	var f := _setup(3)
	var a := f.a
	_step(f)
	assert_eq(a.modifiers.speed_mul, 1.0)
	assert_eq(a.modifiers.accel_mul, 1.0)
	assert_eq(a.modifiers.can_rotate, true)
	a.commands.strike = &"cross"
	_step(f)
	assert_close(a.modifiers.speed_mul, StrikeData.STRIKES[&"cross"].move_speed_mul, 6)
	assert_eq(a.modifiers.can_rotate, true)
	while a.combat.phase == &"startup":
		_step(f)
	assert_eq(a.modifiers.can_rotate, false)
	while a.combat.strike != &"":
		_step(f)
	assert_eq(a.modifiers.can_rotate, true)
	assert_eq(a.modifiers.speed_mul, 1.0)


func test_guard_hitstun_and_fatigue_slow_movement() -> void:
	var f := _setup(3)
	var a := f.a
	a.commands.block = true
	for i in 10:
		_step(f)
	assert_close(a.modifiers.speed_mul, 0.75, 6)
	a.commands.block = false
	a.combat.hitstun = 0.3
	_step(f)
	assert_le(a.modifiers.speed_mul, 0.35)
	a.combat.hitstun = 0
	for i in 10:
		_step(f)
	a.combat.stamina = 0
	a.combat.regen_delay = 10
	_step(f)
	assert_close(a.modifiers.speed_mul, 0.8, 6)


func test_guard_cannot_rise_while_striking_or_in_hitstun() -> void:
	var f := _setup(3)
	f.a.commands.block = true
	f.a.commands.strike = &"jab"
	for i in 5:
		_step(f)
	assert_eq(f.a.combat.block_weight(), 0.0)


# --- animation state -----------------------------------------------------------------

func test_anim_state_interpolates_without_allocation() -> void:
	var f := _setup(3)
	var out := CombatAnimState.new()
	f.a.commands.strike = &"jab"
	_step(f)
	_step(f)
	f.a.combat.get_anim_state(out, 0.5)
	assert_eq(out.strike, &"jab")
	assert_close(out.strike_time, 1.5 * DT, 6)
	assert_close(out.strike_time_scale, 0.95, 3)
	assert_eq(out.hit_zone, &"")
	var ref := out
	f.a.combat.get_anim_state(out, 1)
	assert_true(is_same(out, ref))
	assert_true(f.a.combat.busy())


func test_anim_state_reports_last_hit_for_defender() -> void:
	var f := _setup(1.0)
	f.a.commands.strike = &"lead_hook"
	_run(f, 20)
	var out := CombatAnimState.new()
	f.b.combat.get_anim_state(out, 1)
	assert_eq(out.hit_zone, &"head")
	assert_gt(out.hit_strength, 0)
	assert_lt(out.hit_side, 0, "lead hook comes from the attacker's left = defender's right")
	assert_eq(out.hit_blocked, false)


func test_reset_restores_health_and_stamina() -> void:
	var f := _setup(1.0)
	f.a.commands.strike = &"cross"
	_run(f, 30)
	f.sys.reset(f.a, f.b)
	assert_eq(f.b.health.head, 100.0)
	assert_eq(f.a.combat.stamina, 100.0)
	assert_eq(f.a.combat.busy(), false)
	assert_eq(f.sys.events.size(), 0)


func _deterministic_run() -> PackedFloat64Array:
	var f := _setup(0.9)
	var seq: Array[StringName] = [&"jab", &"cross", &"lead_hook", &"leg_kick", &"body_kick", &"uppercut"]
	var n := 0
	for i in 300:
		if i % 20 == 0:
			f.a.commands.strike = seq[n % seq.size()]
			n += 1
		if i % 33 == 0:
			f.b.commands.strike = seq[(n + 2) % seq.size()]
		f.b.commands.block = i % 50 < 25
		_step(f)
	var r := PackedFloat64Array()
	for c: TestCombatant in [f.a, f.b]:
		r.append_array([c.health.head, c.health.body, c.health.leg_l, c.health.leg_r, c.combat.stamina])
	return r


func test_is_deterministic() -> void:
	var r1 := _deterministic_run()
	var r2 := _deterministic_run()
	assert_eq(r1, r2)
	# Something actually happened.
	var total := 0.0
	for v in r1:
		total += v
	assert_lt(total, 1000.0)


static func _seg_dist(p: Vector3, a: Vector3, b: Vector3) -> float:
	var ab := b - a
	var t := clampf((p - a).dot(ab) / maxf(ab.length_squared(), 1e-9), 0.0, 1.0)
	return p.distance_to(a + ab * t)


## AIDuel has the fight step written out itself: it must stay the same as CombatSystem.step.
func test_ai_duel_runs_the_same_step() -> void:
	for seed: int in [1, 2, 3]:
		var d := AIDuel.new(&"wrestler", 2, &"striker", 2, seed)
		var e := AIDuel.new(&"wrestler", 2, &"striker", 2, seed)
		for i in 60 * 60:
			if d.combat.fight_over:
				break
			d.step()
			e.ai_a.step(DT, e.a, e.b, e.bounds, e.a.intent, false)
			e.ai_b.step(DT, e.b, e.a, e.bounds, e.b.intent, false)
			e.combat.step(DT, e.a, e.b, e.bounds)
			if d.a.movement.x != e.a.movement.x or d.b.movement.z != e.b.movement.z \
					or d.a.health.head != e.a.health.head or d.b.health.head != e.b.health.head:
				fail("seed %d: apart after %d steps" % [seed, i + 1])
				break
		assert_eq(d.combat.fight_time, e.combat.fight_time, "seed %d" % seed)
