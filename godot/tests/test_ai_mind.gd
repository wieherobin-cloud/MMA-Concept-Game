extends TestCase
## AIMind: choice by situation and the fading memory of the fight.

const STYLE: Dictionary = AIStyles.STYLES[&"striker"]


func _mind() -> AIMind:
	var m := AIMind.new()
	m.configure(STYLE)
	return m


func _find(first: StringName, n: int) -> int:
	for i: int in STYLE.combos.size():
		var c: Dictionary = STYLE.combos[i]
		if c.s[0] == first and c.s.size() == n and not c.b[0]:
			return i
	return -1


func _weight(m: AIMind, i: int) -> float:
	return m.weight(STYLE.combos[i], i, false, 1.0)


## A strike of its own from start to end, landed or not.
func _throws(m: AIMind, id: StringName, landed: bool) -> void:
	var s := FighterCombatState.new(FighterAttributes.ARCHETYPES[&"striker"].attributes)
	s.strike = id
	s.elapsed = 0.1
	m.step(s)
	s.has_hit = landed
	s.elapsed = 0.2
	m.step(s)
	s.strike = &""
	m.step(s)


func test_a_new_mind_keeps_the_weights_of_the_style() -> void:
	var m := _mind()
	for i: int in STYLE.combos.size():
		assert_near(_weight(m, i), STYLE.combos[i].w, 1e-5)


func test_goes_for_a_hurt_leg_and_around_a_guard() -> void:
	var m := _mind()
	var d := AIDuel.new(&"striker", 1, &"bjj", 1, 1)
	var low := _find(&"leg_kick", 1)
	var jab := _find(&"jab", 1)
	m.look(d.a, d.b, 4.0, 4.0, false)
	var before := _weight(m, low)
	d.b.health.leg_l = 30.0
	m.look(d.a, d.b, 4.0, 4.0, false)
	assert_true(_weight(m, low) > 2.0 * before, "a hurt leg draws low kicks")
	assert_near(_weight(m, jab), STYLE.combos[jab].w, 1e-5)
	d.b.health.leg_l = 100.0
	m.look(d.a, d.b, 4.0, 4.0, true)
	assert_true(_weight(m, low) > before and _weight(m, jab) < STYLE.combos[jab].w, "low instead of into the guard")


func test_long_combinations_on_the_fence_short_ones_when_tired() -> void:
	var m := _mind()
	var d := AIDuel.new(&"striker", 1, &"bjj", 1, 1)
	var long := _find(&"jab", 3)
	var w: float = STYLE.combos[long].w
	m.look(d.a, d.b, 4.0, 0.5, false)
	assert_true(_weight(m, long) > 1.5 * w, "stays on him at the fence")
	d.a.combat.stamina = 15.0
	m.look(d.a, d.b, 4.0, 4.0, false)
	assert_true(_weight(m, long) < 0.6 * w, "tired: no long ones")


func test_remembers_what_lands_and_forgets_it() -> void:
	var m := _mind()
	var low := _find(&"leg_kick", 1)
	var kick := _find(&"head_kick", 1)
	for i in 4:
		_throws(m, &"leg_kick", true)
		_throws(m, &"head_kick", false)
	assert_true(_weight(m, low) > 1.4 * STYLE.combos[low].w, "landed: again")
	assert_true(_weight(m, kick) < 0.8 * STYLE.combos[kick].w, "missed: less")
	m.fade(400.0)
	assert_near(_weight(m, low), STYLE.combos[low].w, 0.02)


func test_does_not_repeat_itself_at_once() -> void:
	var m := _mind()
	var low := _find(&"leg_kick", 1)
	m.used(low, false)
	assert_true(_weight(m, low) < 0.6 * STYLE.combos[low].w)
	m.fade(120.0)
	assert_near(_weight(m, low), STYLE.combos[low].w, 0.02)


func test_a_habit_is_seen_through_changes_but_variety_is_not() -> void:
	var m := _mind()
	for i in 6:
		m.saw(&"jab")
		m.saw(&"cross")
	assert_true(m.habit(&"cross") > 0.3, "jab and cross in turn are a habit: %.2f" % m.habit(&"cross"))
	m.fade(120.0)
	assert_near(m.habit(&"cross"), 0.0, 1e-5)
	m.reset()
	for i in 4:
		for id: StringName in [&"jab", &"cross", &"lead_hook", &"leg_kick", &"body_kick"]:
			m.saw(id)
	assert_near(m.head_habit(), 0.0, 1e-5)


func test_the_memory_lasts_over_a_break_but_not_into_the_next_fight() -> void:
	var ai := AIController.new(&"striker", 1, 1)
	var low := _find(&"leg_kick", 1)
	for i in 4:
		_throws(ai.mind, &"leg_kick", true)
	ai.next_round(2)
	assert_true(_weight(ai.mind, low) > 1.05 * STYLE.combos[low].w, "remembers after the break")
	ai.reset(3)
	assert_near(_weight(ai.mind, low), STYLE.combos[low].w, 1e-5)
