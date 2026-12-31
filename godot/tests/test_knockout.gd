extends TestCase
## What ends a fight by knockout (DamageSystem.ko_power / ko_limit) or by the referee: one clear,
## hard hit does it, light ones never do, no knockdown loops, the same rules for both corners.
## tests/ko_report.gd measures the same rules over whole fights.

const DT := 1.0 / 60.0


class Duel:
	var a := TestCombatant.new()
	var b := TestCombatant.new()
	var sys := CombatSystem.new()
	var events: Array[CombatEvent] = []

	func step() -> void:
		sys.pre_step(DT, a, b)
		sys.post_step(DT, a, b)
		for e in sys.events:
			events.append(CombatEvent.new().copy_from(e))

	func run(seconds: float) -> void:
		for i in int(round(seconds / DT)):
			step()

	func count(type: StringName) -> int:
		return events.filter(func(e: CombatEvent) -> bool: return e.type == type).size()


## Two standing strikers `d` m apart. No movement is stepped: they stay where they are.
func _standing(d: float = 1.0) -> Duel:
	var f := Duel.new()
	f.sys.reset(f.a, f.b, 1)
	f.a.movement.reset(0, 0, 0)
	f.b.movement.reset(0, d, PI)
	return f


## Red on top in a ground position.
func _ground(state: StringName) -> Duel:
	var f := _standing(0.8)
	f.sys.grapple.debug_enter(state, 0, f.a, f.b)
	return f


## Red throws `n` ground strikes, one after the other.
func _pound(f: Duel, strike: StringName, n: int) -> void:
	for i in n:
		f.a.commands.strike = strike
		f.run(0.75)


## Keeps blue as dazed as a knockdown leaves him.
func _helpless(f: Duel) -> void:
	f.b.combat.daze = DamageSystem.KNOCKDOWN * DamageSystem.chin(f.b.combat, 100.0) + 1.0
	f.b.combat.daze_delay = 60.0


## Result of one clean head hit on a striker. `c`: damage, head (health after the hit), stamina,
## daze, counter, flush, downs (knockdowns so far), grounded; anything left out is a fresh fighter.
func _head_hit(c: Dictionary) -> StringName:
	var s := FighterCombatState.new(FighterAttributes.ARCHETYPES[&"striker"].attributes)
	var h := HealthZones.new()
	h.head = c.get("head", 100.0)
	s.stamina = c.get("stamina", 100.0)
	s.daze = c.get("daze", 0.0)
	s.knockdowns = c.get("downs", 0)
	s.getup_guard = c.get("getup_guard", 0.0)
	return DamageSystem.on_clean_hit(s, h, &"head", -1, c.damage, c.get("counter", false), h.body,
			c.get("grounded", false), &"cross", c.get("flush", 0.5))


# --- the knockout hit ----------------------------------------------------------------

func test_light_hits_never_knock_out() -> void:
	# The worst case: empty head, no stamina, dazed far beyond everything, squarely, on the counter.
	for damage: float in [2.5, 4.0, DamageSystem.KO_MIN_DAMAGE - 0.01]:
		for grounded: bool in [false, true]:
			var worst := {damage = damage, head = 0.0, stamina = 0.0, daze = 200.0, counter = true, flush = 1.0,
				grounded = grounded}
			assert_ne(_head_hit(worst), &"ko", "%.1f damage, grounded %s" % [damage, grounded])


func test_which_strikes_are_hard_enough() -> void:
	var strong := 0.0
	var weak := INF
	var open := 0.0
	var closed := INF
	for id: StringName in FighterAttributes.ARCHETYPES:
		var at: Dictionary = FighterAttributes.ARCHETYPES[id].attributes
		strong = maxf(strong, FighterAttributes.attribute_modifier(at.punch_power))
		weak = minf(weak, FighterAttributes.attribute_modifier(minf(at.punch_power, at.kick_power)))
		open = maxf(open, DefenseSystem.defence_factor(at, &"head"))
		closed = minf(closed, DefenseSystem.defence_factor(at, &"head"))
	# The hardest puncher stepping into a counter jab, short punches, an elbow into the cover.
	var jab: float = StrikeData.STRIKES[&"jab"].damage * strong * open * CombatSystem.COUNTER_MUL \
			* StrikeSystem.momentum_damage_factor(StrikeSystem.MOMENTUM_MAX)
	assert_lt(jab, DamageSystem.KO_MIN_DAMAGE, "jab")
	var spot: float = GrappleData.POSITION_STRIKE_MUL.values().max()
	for id: StringName in [&"g_punch", &"g_up_punch", &"short_punch", &"c_elbow"]:
		assert_lt(GrappleData.STRIKES[id].damage * strong * open * spot, DamageSystem.KO_MIN_DAMAGE, id)
	# In the clinch only the elbow of a hard puncher who presses his man against the fence is a hard one.
	var elbow: float = GrappleData.STRIKES[&"c_elbow"].damage * strong * open
	assert_ge(elbow * GrappleData.PRESS_STRIKE_MUL, DamageSystem.KO_MIN_DAMAGE, "clinch elbow, pressing")
	assert_lt(elbow * GrappleData.PINNED_STRIKE_MUL, DamageSystem.KO_MIN_DAMAGE, "clinch elbow, pinned")
	assert_lt(GrappleData.STRIKES[&"short_punch"].damage * strong * open * GrappleData.PRESS_STRIKE_MUL,
			DamageSystem.KO_MIN_DAMAGE, "short punch, pressing")
	assert_lt(GrappleData.STRIKES[&"g_elbow"].damage * strong * open * spot * GrappleData.COVER_HEAD_MUL,
			DamageSystem.GROUND_TKO_DAMAGE, "covered elbow")
	# The weakest puncher's fresh power strikes are hard ones.
	for id: StringName in [&"cross", &"lead_hook", &"rear_hook", &"uppercut", &"head_kick", &"elbow", &"superman"]:
		assert_ge(StrikeData.STRIKES[id].damage * weak * closed, DamageSystem.KO_MIN_DAMAGE, id)
	assert_ge(GrappleData.STRIKES[&"g_elbow"].damage * weak * closed * GrappleData.POSITION_STRIKE_MUL[&"mount"],
			DamageSystem.KO_MIN_DAMAGE, "elbow from the mount")


func test_force_spot_counter_and_condition_each_decide() -> void:
	# A hard hook on a worn fighter: he goes down but gets up again. Any one thing more is the end.
	var hook := {damage = 14.0, head = 26.0, stamina = 60.0}
	assert_eq(_head_hit(hook), &"knockdown")
	for more: Dictionary in [{damage = 16.0}, {flush = 1.0}, {counter = true}, {head = 20.0}, {stamina = 0.0},
			{daze = 20.0}, {downs = 1}]:
		assert_eq(_head_hit(more.merged(hook)), &"ko", str(more))
	# And it needs all that: the same hit only stings a fresh fighter.
	assert_eq(_head_hit({damage = 14.0, head = 93.0}), &"")


func test_fresh_fighter_only_falls_to_a_big_shot() -> void:
	assert_eq(_head_hit({damage = 20.2, head = 90.0}), &"rocked", "a clean head kick")
	assert_eq(_head_hit({damage = 25.2, head = 87.0, counter = true}), &"knockdown", "walks onto a head kick")
	assert_eq(_head_hit({damage = 32.3, head = 84.0, counter = true}), &"ko", "a head kick out of the slip")


## Red's head kick lands `lead` s after blue started his own rear hook (INF: blue does nothing).
func _head_kick(lead: float) -> Duel:
	var f := _standing(1.0)
	f.a.commands.strike = &"head_kick"
	for i in 60:
		if i == int(round((0.42 - lead) / DT)):
			f.b.commands.strike = &"rear_hook"
		f.step()
	return f


func test_real_head_kicks_on_a_fresh_fighter() -> void:
	var plain := _head_kick(INF)
	assert_eq(plain.events[0].type, &"hit")
	assert_false(plain.events[0].counter)
	assert_gt(plain.b.combat.last_hit_flush, 0.0, "the simulation measures where it lands")
	assert_eq(plain.count(&"rocked"), 1, "a clean one rocks him")
	assert_eq(plain.count(&"knockdown") + plain.count(&"ko"), 0)
	# 0.08 s in his head is still where the kick goes. A little later he has leaned into the hook and
	# the same kick only grazes him.
	var caught := _head_kick(0.08)
	assert_true(caught.events[0].counter, "caught in the startup of his hook")
	assert_gt(caught.b.combat.last_hit_flush, 0.3, "and squarely")
	assert_eq(caught.count(&"knockdown"), 1, "%.1f damage, flush %.2f" % [
			caught.events[0].damage, caught.b.combat.last_hit_flush])


func test_an_empty_head_is_not_the_end_but_the_next_hard_hit_is() -> void:
	var s := FighterCombatState.new(FighterAttributes.ARCHETYPES[&"striker"].attributes)
	var h := HealthZones.new()
	h.head = 0.0
	var results: Array[StringName] = []
	for i in 5:
		results.append(DamageSystem.on_clean_hit(s, h, &"head", -1, 4.5, false, 100.0, false, &"jab"))
		for k in 30:
			DamageSystem.step(s, DT, h)
	assert_eq(results, [&"rocked", &"", &"", &"", &""] as Array[StringName], "it shows, once")
	# Even badly placed.
	assert_eq(DamageSystem.on_clean_hit(s, h, &"head", -1, 7.5, false, 100.0, false, &"cross", 0.0), &"ko")


func test_the_guard_saves_an_empty_head() -> void:
	var f := _standing(1.1)
	f.b.health.head = 0.5
	f.b.combat.stamina = 0.0
	f.b.commands.block = true
	f.run(0.3)
	f.a.commands.strike = &"head_kick"
	f.run(1.0)
	assert_eq(f.count(&"blocked"), 1)
	assert_false(f.sys.fight_over, "a blocked kick knocks nobody out")
	assert_eq(f.b.combat.down_state, &"")


func test_flush_is_the_distance_from_the_middle_of_the_head() -> void:
	var vol := HurtVolumes.new()
	vol.update(0, 1, PI, 1)
	var hd := HitDetection.new()
	var mid := vol.head - HitDetection.aim_offset(vol, &"head")
	var along := Vector3(0, 0, 0.5)
	var before := INF
	for off: float in [0.0, 0.05, 0.1, 0.15]:
		var p := mid + Vector3(0, off, 0)
		var v := hd.head_flush(vol, p - along, p + along, 0.08)
		assert_lt(v, before, "%.2f m off" % off)
		before = v
		if off == 0.0:
			assert_close(v, 1.0, 3, "through the middle")
	var high := mid + Vector3(0, 0.4, 0)
	assert_eq(hd.head_flush(vol, high - along, high + along, 0.08), 0.0, "past the head")
	assert_lt(hd.head_flush(vol, mid - along, mid - along * 0.3, 0.08), 0.6, "falls short")


func test_both_corners_get_the_same() -> void:
	# The same exchange with the corners swapped, for hits with every kind of result.
	for c: Array in [[&"cross", 100.0, 100.0], [&"rear_hook", 45.0, 20.0], [&"head_kick", 100.0, 100.0],
			[&"head_kick", 30.0, 50.0], [&"cross", 1.0, 100.0], [&"jab", 1.0, 0.0]]:
		var seen: Array[Dictionary] = []
		for flip in 2:
			var f := _standing(1.0)
			var att := f.a if flip == 0 else f.b
			var dfd := f.b if flip == 0 else f.a
			dfd.health.head = c[1]
			dfd.combat.stamina = c[2]
			att.commands.strike = c[0]
			f.run(1.0)
			seen.append({head = dfd.health.head, daze = dfd.combat.daze, flush = dfd.combat.last_hit_flush,
				events = f.events.map(func(e: CombatEvent) -> StringName: return e.type)})
		assert_eq(seen[0].events, seen[1].events, str(c))
		for k: String in ["head", "daze", "flush"]:
			assert_near(seen[0][k], seen[1][k], 0.01, "%s %s" % [c, k])


# --- knockdowns ----------------------------------------------------------------------

func test_no_knockdown_loops() -> void:
	# He is hit in every single step he stands: on an empty head, body or leg, dazed to the brim.
	for zone: StringName in [&"head", &"body", &"legs"]:
		var s := FighterCombatState.new(FighterAttributes.ARCHETYPES[&"striker"].attributes)
		var h := HealthZones.new()
		h.head = 1.0
		h.body = 0.0
		h.leg_l = 0.0
		var up_at := -INF
		var t := 0.0
		var downs := 0
		var result: StringName = &""
		while t < 60.0 and result != &"tko":
			t += DT
			if DamageSystem.step(s, DT, h):
				up_at = t
			if DamageSystem.is_down(s):
				continue
			if zone == &"head":
				s.daze = 200.0
			result = DamageSystem.on_clean_hit(s, h, zone, 0 if zone == &"legs" else -1, 6.5, false, h.body)
			assert_ne(result, &"ko", zone)
			if result == &"knockdown" or result == &"tko":
				downs += 1
				assert_ge(t - up_at, DamageSystem.GETUP_GUARD - 2.0 * DT, "%s: time on his feet" % zone)
		assert_eq(downs, DamageSystem.MAX_KNOCKDOWNS, "%s: the third one is the end" % zone)


func test_after_getting_up_a_big_shot_rocks_but_a_knockout_still_counts() -> void:
	var big := {damage = 14.0, head = 26.0, stamina = 60.0}
	assert_eq(_head_hit(big), &"knockdown")
	assert_eq(_head_hit({getup_guard = 1.0}.merged(big)), &"rocked")
	assert_eq(_head_hit({getup_guard = 1.0, flush = 1.0}.merged(big)), &"ko")


func test_a_dazed_fighter_falls_to_a_solid_hit_not_to_a_jab() -> void:
	assert_eq(_head_hit({damage = 4.5, daze = 60.0}), &"", "no knockdown without a cause")
	assert_eq(_head_hit({damage = 6.5, daze = 60.0}), &"knockdown")


# --- the referee on the feet -----------------------------------------------------------

## Red beats blue, whose head is empty, with one light jab after the other for at most 10 s.
## Every 1.5 s blue gives `answer` (&"" nothing, &"block", &"duck" or a strike).
func _beating(answer: StringName) -> Duel:
	var f := _standing(1.0)
	f.b.health.head = 0.0
	f.a.combat.stamina = 0.0
	for i in 600:
		if f.sys.fight_over:
			break
		if f.a.combat.strike == &"" or StrikeSystem.can_start_queued(f.a.combat):
			f.a.commands.strike = &"jab"
		var now := i % 90 < 20
		f.b.commands.block = now and answer == &"block"
		if now and answer == &"duck":
			f.b.commands.evade = &"duck"
		elif now and StrikeData.STRIKES.has(answer):
			f.b.commands.strike = answer
		f.step()
	return f


func test_referee_stops_a_beating_without_any_answer() -> void:
	var f := _beating(&"")
	assert_eq(f.sys.method, &"tko")
	assert_eq(f.sys.winner, 0)
	assert_eq(f.count(&"hit"), DamageSystem.STAND_TKO_HITS)
	assert_lt(f.events[-1].damage, DamageSystem.KO_MIN_DAMAGE, "light hits, but nothing comes back")


func test_no_stoppage_on_the_feet_while_he_answers() -> void:
	for answer: StringName in [&"block", &"duck", &"jab"]:
		var f := _beating(answer)
		assert_gt(f.count(&"hit"), DamageSystem.STAND_TKO_HITS, answer)
		assert_false(f.sys.fight_over, answer)


func test_a_one_sided_beating_comes_to_an_end() -> void:
	# Blue only stands there: whatever red keeps throwing, he is not in there forever, although red
	# never rests and soon has nothing left behind his strikes.
	for combo: Array in [[&"jab", &"cross", &"lead_hook"], [&"rear_hook", &"uppercut"]]:
		var f := _standing(1.0)
		var n := 0
		while not f.sys.fight_over and f.sys.fight_time < 150.0:  # within one round of three minutes
			if f.a.combat.strike == &"" or StrikeSystem.can_start_queued(f.a.combat):
				f.a.commands.strike = combo[n % combo.size()]
				n += 1
			f.step()
		assert_true(f.sys.method == &"ko" or f.sys.method == &"tko", "%s: %s" % [combo, f.sys.method])
		assert_lt(f.count(&"knockdown"), DamageSystem.MAX_KNOCKDOWNS, str(combo))


# --- the referee on the ground ---------------------------------------------------------

func test_referee_stops_a_helpless_fighter_after_clean_hits() -> void:
	var f := _ground(&"mount")
	_helpless(f)
	_pound(f, &"jab", DamageSystem.GROUND_TKO_HITS - 1)
	assert_false(f.sys.fight_over)
	_pound(f, &"jab", 1)
	assert_true(f.sys.fight_over)
	assert_eq(f.sys.method, &"tko")
	assert_eq(f.sys.winner, 0)


func test_no_stoppage_while_he_covers_up() -> void:
	# Dazed and with an empty head, but he defends himself: elbows into the cover end nothing.
	var f := _ground(&"mount")
	f.b.commands.block = true
	f.run(0.3)
	_helpless(f)
	f.b.health.head = 0.0
	_pound(f, &"lead_hook", 5)
	assert_gt(f.count(&"blocked"), 2)
	assert_eq(f.b.combat.ground_hurt, 0)
	assert_false(f.sys.fight_over)


func test_weak_ground_punches_end_nothing() -> void:
	# The playtest's odd ending: a 2.5 damage punch out of the guard on an empty head.
	var f := _ground(&"guard")
	f.b.health.head = 1.0
	_pound(f, &"jab", 6)
	assert_gt(f.count(&"hit"), 3)
	assert_eq(f.b.health.head, 0.0)
	assert_lt(f.events[0].damage, DamageSystem.GROUND_TKO_DAMAGE)
	assert_false(f.sys.fight_over)


func test_no_stoppage_when_he_is_not_helpless() -> void:
	var f := _ground(&"mount")
	_pound(f, &"jab", 6)
	assert_gt(f.count(&"hit"), 3)
	assert_eq(f.b.combat.ground_hurt, 0)
	assert_false(f.sys.fight_over)


func test_the_referee_count_runs_out() -> void:
	var f := _ground(&"mount")
	_helpless(f)
	_pound(f, &"jab", 2)
	assert_eq(f.b.combat.ground_hurt, 2)
	f.run(DamageSystem.GROUND_TKO_WINDOW)
	assert_eq(f.b.combat.ground_hurt, 0)
	_pound(f, &"jab", 1)
	assert_eq(f.b.combat.ground_hurt, 1, "starts again")
	assert_false(f.sys.fight_over)


func test_a_hard_elbow_from_the_mount_knocks_out_a_worn_fighter() -> void:
	var f := _ground(&"mount")
	f.b.health.head = 5.0
	_pound(f, &"lead_hook", 1)
	assert_eq(f.sys.method, &"ko")
	assert_eq(f.b.combat.down_state, &"", "already on the ground: no fall")
