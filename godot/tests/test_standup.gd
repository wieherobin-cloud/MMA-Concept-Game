extends TestCase
## Stand-up rules that keep one-button play from winning (tests/ai_tactics.gd measures more
## tactics): stale strikes, shrinking stun, the slipped striker, the head reaction on impact.

const TC := preload("res://tests/test_character.gd")
const DT := 1.0 / 60.0


func _pair(d: float) -> Array:
	var a := TestCombatant.new(&"striker")
	var b := TestCombatant.new(&"striker")
	a.movement.reset(0, 0, 0)
	b.movement.reset(0, d, PI)
	return [a, b, CombatSystem.new()]


func test_repeating_a_strike_makes_it_stale() -> void:
	var p := _pair(3.0)
	var s: FighterCombatState = p[0].combat
	var stale := []
	var cost := []
	for id: StringName in [&"jab", &"jab", &"jab", &"jab", &"cross", &"jab"]:
		s.stamina = 100.0
		StrikeSystem.start_strike(s, id, false)
		stale.append(s.stale)
		cost.append(100.0 - s.stamina)
	assert_eq(stale, [0, 0, 1, 2, 0, 0])
	assert_gt(cost[3], cost[0] * 1.5, "costs more")
	assert_lt(StrikeSystem.stale_damage_factor(2), 0.7)
	assert_true(StrikeSystem.stale_damage_factor(9) >= StrikeSystem.STALE_DAMAGE_MIN)


func test_pause_resets_staleness() -> void:
	var p := _pair(3.0)
	var s: FighterCombatState = p[0].combat
	for i in 4:
		StrikeSystem.start_strike(s, &"jab", false)
	for i in 130:
		p[2].pre_step(DT, p[0], p[1])
	assert_eq(s.repeat_count, 0)


func test_quick_hits_do_not_lock_the_defender() -> void:
	var p := _pair(0.95)
	var free := 0
	for i in 150:
		if p[0].combat.strike == &"" or StrikeSystem.can_start_queued(p[0].combat):
			p[0].commands.strike = &"jab"
		p[1].movement.reset(0, 0.95, PI)
		p[2].pre_step(DT, p[0], p[1])
		p[2].post_step(DT, p[0], p[1])
		if i > 60 and p[1].combat.hitstun <= 0.0:
			free += 1
	assert_gt(free, 45, "free to act for %d of 89 steps" % free)


func test_slipped_striker_is_off_balance() -> void:
	var p := _pair(0.95)
	p[0].commands.strike = &"cross"
	for i in 3:
		p[2].pre_step(DT, p[0], p[1])
		p[2].post_step(DT, p[0], p[1])
	p[1].commands.evade = &"slip_r"
	var seen := false
	for i in 40:
		p[2].pre_step(DT, p[0], p[1])
		p[2].post_step(DT, p[0], p[1])
		if p[0].combat.strike == &"" and p[0].combat.off_balance > 0.0:
			seen = true
			assert_false(StrikeSystem.can_start_queued(p[0].combat))
	assert_true(seen, "still off balance after the strike")
	assert_eq(p[0].combat.off_balance, 0.0, "and recovered later")


func test_jab_spam_does_not_beat_the_ai() -> void:
	var wins := 0
	for seed in 8:
		var d := AIDuel.new(&"striker", 1, &"striker", 1, 300 + seed)
		while not d.combat.fight_over and d.time < 60.0:
			d.time += DT
			var dx := d.b.movement.x - d.a.movement.x
			var dz := d.b.movement.z - d.a.movement.z
			var l := maxf(sqrt(dx * dx + dz * dz), 0.01)
			var go := 1.0 if l > 1.05 else 0.0
			d.a.intent.set_to(dx / l * go, dz / l * go)
			d.a.commands.strike = &"jab" if l < 1.35 else &""
			d.ai_b.step(DT, d.b, d.a, d.bounds, d.b.intent, false)
			d.combat.pre_step(DT, d.a, d.b)
			d.a.movement.step(DT, d.a.intent, d.b.movement.x, d.b.movement.z, d.a.modifiers)
			d.b.movement.step(DT, d.b.intent, d.a.movement.x, d.a.movement.z, d.b.modifiers)
			FighterMovement.separate_fighters(d.a.movement, d.b.movement)
			d.bounds.constrain(d.a.movement)
			d.bounds.constrain(d.b.movement)
			d.combat.post_step(DT, d.a, d.b)
		if d.combat.fight_over and d.combat.winner == 0:
			wins += 1
	assert_lt(wins, 5, "only jabs won %d of 8 fights" % wins)


func test_head_snaps_on_impact() -> void:
	var v := FighterVisual.new()
	(Engine.get_main_loop() as SceneTree).root.add_child(v)
	v.setup(FighterAttributes.ARCHETYPES[&"striker"])
	v.animator.idle_enabled = false
	var a := CombatAnimState.new()
	for i in 60:
		v.update_visual(DT, 0.0, 0.0, a)
	var rest: Vector3 = TC.joints(v)[1]
	a.hit_zone = &"head"
	a.hit_strike = &"head_kick"
	a.hit_strength = 1.0
	a.hit_side = 0.5
	a.hitstun = 0.4
	for i in 7:
		a.hit_age = i * DT
		v.update_visual(DT, 0.0, 0.0, a)
	var moved: float = (TC.joints(v)[1] - rest).length()
	assert_gt(moved, 0.12, "head kick: %.3f m after 0.1 s" % moved)
	v.free()
