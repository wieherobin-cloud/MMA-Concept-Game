extends TestCase
## The judges (Scorecard): what counts, 10-9 / 10-8 / 10-10, and the decision.

const DT := 1.0 / 60.0


func _event(type: StringName, attacker: int, strike: StringName = &"", zone: StringName = &"", damage := 0.0) -> CombatEvent:
	var e := CombatEvent.new()
	e.type = type
	e.attacker = attacker
	e.strike = strike
	e.zone = zone
	e.damage = damage
	return e


func _hits(c: Scorecard, attacker: int, n: int, damage: float, zone: StringName = &"head", type: StringName = &"hit") -> void:
	for i in n:
		c.record(_event(type, attacker, &"cross", zone, damage), -1)


## Judge `j`'s score of a round with these points (red, blue per category).
func _score(points: Array, j := 0) -> Vector2i:
	var t := Scorecard.Tally.new()
	for i in points.size():
		t.points[i] = points[i]
	return Scorecard.score_round(t, j)


func test_harder_strikes_beat_more_strikes() -> void:
	var c := Scorecard.new()
	_hits(c, 0, 12, 2.0)
	_hits(c, 1, 4, 9.0)
	c.end_round()
	for j in Scorecard.JUDGES:
		assert_eq(c.round_score(0, j), Vector2i(9, 10), "12 light punches against 4 hard ones")


func test_blocked_and_missed_strikes_count_nothing() -> void:
	var c := Scorecard.new()
	_hits(c, 0, 40, 3.0, &"head", &"blocked")
	_hits(c, 0, 40, 9.0, &"head", &"evaded")
	assert_eq(c.current().value(Scorecard.STRIKING, 0), 0.0)
	_hits(c, 1, 1, 4.0, &"legs")
	c.end_round()
	assert_eq(c.round_score(0, 0), Vector2i(9, 10), "one leg kick beats 80 strikes that did not land")


func test_head_body_legs() -> void:
	var c := Scorecard.new()
	_hits(c, 0, 1, 10.0, &"head")
	assert_near(c.current().value(Scorecard.STRIKING, 0), 10.0, 0.001)
	_hits(c, 0, 1, 10.0, &"body")
	assert_near(c.current().value(Scorecard.STRIKING, 0), 18.0, 0.001)
	_hits(c, 0, 1, 10.0, &"legs")
	assert_near(c.current().value(Scorecard.STRIKING, 0), 24.0, 0.001)
	c.record(_event(&"rocked", 0), -1)
	assert_near(c.current().value(Scorecard.STRIKING, 0), 24.0 + Scorecard.HURT, 0.001, "hurting him counts extra")


func test_grappling_counts_for_the_attacker_only() -> void:
	var c := Scorecard.new()
	c.record(_event(&"takedown", 0, &"guard"), 0)
	assert_near(c.current().value(Scorecard.GRAPPLING, 0), Scorecard.TAKEDOWN, 0.001)
	c.record(_event(&"position", 0, &"mount"), 0)
	assert_near(c.current().value(Scorecard.GRAPPLING, 0), Scorecard.TAKEDOWN + 5.0, 0.001, "a better position")
	# The bottom gets back to half guard, then on his feet; a stuffed shot; a sprawl: defence.
	c.record(_event(&"position", 1, &"half_guard"), 0)
	c.record(_event(&"standup", 1), 0)
	c.record(_event(&"stuffed", 1), -1)
	c.record(_event(&"sprawl", 1), -1)
	c.record(_event(&"denied", 1), 0)
	c.record(_event(&"choke_escape", 1), 0)
	assert_eq(c.current().value(Scorecard.GRAPPLING, 1), 0.0, "defence scores nothing")
	c.record(_event(&"sweep", 1, &"guard"), 1)
	assert_near(c.current().value(Scorecard.GRAPPLING, 1), Scorecard.REVERSAL, 0.001, "a reversal does")
	# Following a downed fighter to the mat is no takedown, wherever it lands.
	for land: StringName in [&"side_control", &"guard", &"back"]:
		var dive := _event(&"takedown", 1, land)
		dive.on_downed = true
		c.record(dive, 1)
	assert_near(c.current().value(Scorecard.GRAPPLING, 1), Scorecard.REVERSAL, 0.001)


func test_control_counts_only_while_he_works() -> void:
	var c := Scorecard.new()
	var g := GrappleSystem.new()
	g.top = 1
	g.state = &"mount"
	for i in 120:
		g.stall_time = 0.5
		c.sample(DT, g)
	var working := c.current().value(Scorecard.GRAPPLING, 1)
	assert_near(working, 2.0 * float(Scorecard.CONTROL[&"mount"]), 0.01)
	for i in 600:
		g.stall_time = Scorecard.WORKING + 1.0
		c.sample(DT, g)
	assert_eq(c.current().value(Scorecard.GRAPPLING, 1), working, "lying on him is worth nothing")
	g.state = &"clinch"
	g.stall_time = 0.0
	c.sample(1.0, g)
	assert_eq(c.current().value(Scorecard.GRAPPLING, 1), working)


func test_submission_attempt_grows_with_its_depth() -> void:
	var c := Scorecard.new()
	var g := GrappleSystem.new()
	g.top = 0
	g.state = &"back"
	c.record(_event(&"choke", 0, &"rnc"), 0)
	assert_near(c.current().value(Scorecard.SUBMISSIONS, 0), Scorecard.CHOKE, 0.001)
	assert_eq(c.current().chokes[0], 1)
	g.choke_active = true
	for depth: float in [GrappleData.CHOKE_START, 0.6, 0.4, 0.55, 0.8]:
		g.choke = depth
		c.sample(DT, g)
	assert_near(c.current().value(Scorecard.SUBMISSIONS, 0),
			Scorecard.CHOKE + Scorecard.CHOKE_DEPTH * (0.8 - GrappleData.CHOKE_START), 0.001, "the deepest point counts once")


func test_a_guillotine_counts_for_the_one_who_chokes() -> void:
	# From the bottom of the guard: blue chokes red, who is on top.
	var c := Scorecard.new()
	var g := GrappleSystem.new()
	g.top = 0
	g.state = &"guard"
	c.record(_event(&"choke", 1, &"guillotine"), 0)
	g.choke_active = true
	g.choke = 0.8
	c.sample(DT, g)
	assert_eq(c.current().value(Scorecard.SUBMISSIONS, 0), 0.0, "nothing for being choked")
	assert_near(c.current().value(Scorecard.SUBMISSIONS, 1),
			Scorecard.CHOKE + Scorecard.CHOKE_DEPTH * (0.8 - GrappleData.CHOKE_START), 0.001)


func test_a_knockdown_turns_a_close_round() -> void:
	var c := Scorecard.new()
	_hits(c, 0, 6, 7.0)
	_hits(c, 1, 5, 7.0)
	c.record(_event(&"knockdown", 1, &"cross", &"head", 9.0), -1)
	c.end_round()
	assert_eq(c.current().knockdowns[1], 1)
	for j in Scorecard.JUDGES:
		assert_eq(c.round_score(0, j), Vector2i(9, 10))


func test_ten_nine_ten_eight_ten_ten() -> void:
	assert_eq(_score([60.0, 40.0]), Vector2i(10, 9))
	assert_eq(_score([40.0, 60.0]), Vector2i(9, 10))
	assert_eq(_score([0.0, 0.0]), Vector2i(10, 10), "nothing happened")
	assert_eq(_score([50.0, 50.0]), Vector2i(10, 10))
	assert_eq(_score([50.3, 50.0]), Vector2i(10, 9), "a better fighter gets the round")
	assert_eq(_score([120.0, 10.0]), Vector2i(10, 8), "one-sided and a lot of damage")
	assert_eq(_score([10.0, 60.0, 0.0, 0.0, 0.0, 40.0]), Vector2i(8, 10), "two knockdowns")
	assert_eq(_score([120.0, 60.0]), Vector2i(10, 9), "he fought back")
	assert_eq(_score([50.0, 2.0]), Vector2i(10, 9), "one-sided, but little damage")
	assert_eq(_score([5.0, 0.0, 110.0, 0.0]), Vector2i(10, 9), "control without damage is no 10-8")


func test_judges_differ_only_in_close_rounds() -> void:
	# Striking against grappling, nearly the same.
	var close := [40.0, 30.0, 0.0, 9.5]
	var scores: Array[Vector2i] = []
	for j in Scorecard.JUDGES:
		scores.append(_score(close, j))
	assert_true(scores.has(Vector2i(10, 9)) and scores.has(Vector2i(9, 10)), "%s" % [scores])
	for j in Scorecard.JUDGES:
		assert_eq(_score([70.0, 30.0, 0.0, 9.5], j), Vector2i(10, 9), "a clear round")


## Rounds as (red, blue) per judge -> the decision.
func _decide(rounds: Array) -> Scorecard:
	var c := Scorecard.new()
	for r in rounds.size():
		if r > 0:
			c.begin_round()
		var s := PackedInt32Array()
		for j in Scorecard.JUDGES:
			s.append(rounds[r][j][0])
			s.append(rounds[r][j][1])
		c.current().scores = s
	c.decide()
	return c


func test_decisions() -> void:
	var red := [10, 9]
	var blue := [9, 10]
	var c := _decide([[red, red, red], [blue, blue, red], [red, red, red]])
	assert_eq(c.winner, 0)
	assert_eq(c.verdict_text(), "Unanimous decision")
	assert_eq(c.total(0), Vector2i(29, 28))
	assert_eq(c.total(2), Vector2i(30, 27))
	c = _decide([[red, red, blue], [blue, blue, blue], [blue, red, blue]])
	assert_eq(c.winner, 1)
	assert_eq(c.verdict_text(), "Split decision")
	c = _decide([[red, [10, 8], blue], [blue, blue, blue], [blue, blue, blue]])
	assert_eq(c.winner, 1)
	assert_eq(c.total(1), Vector2i(28, 28))
	assert_eq(c.verdict_text(), "Majority decision")
	c = _decide([[[10, 8], [10, 8], [10, 8]], [blue, blue, blue], [blue, blue, blue]])
	assert_eq(c.winner, -1)
	assert_eq(c.verdict_text(), "Unanimous draw")
	c = _decide([[[10, 8], [10, 8], blue], [blue, blue, blue], [blue, blue, blue]])
	assert_eq(c.winner, -1)
	assert_eq(c.verdict_text(), "Majority draw")
	c = _decide([[red, blue, [10, 8]], [red, blue, blue], [red, blue, blue]])
	assert_eq(c.winner, -1)
	assert_eq(c.verdict_text(), "Split draw")


func test_decision_after_five_rounds() -> void:
	var red := [10, 9]
	var blue := [9, 10]
	var c := _decide([[red, red, blue], [blue, blue, blue], [blue, red, red], [red, blue, blue], [red, red, blue]])
	assert_eq(c.total(0), Vector2i(48, 47))
	assert_eq(c.total(1), Vector2i(48, 47))
	assert_eq(c.total(2), Vector2i(46, 49))
	assert_eq(c.winner, 0)
	assert_eq(c.verdict_text(), "Split decision")


func test_middle_score() -> void:
	var c := _decide([[[10, 9], [9, 10], [10, 9]], [[10, 8], [10, 9], [9, 10]], [[9, 10], [8, 10], [9, 10]]])
	assert_eq(c.middle_score(0), Vector2i(10, 9))
	assert_eq(c.middle_score(1), Vector2i(10, 9))
	assert_eq(c.middle_score(2), Vector2i(9, 10))


func test_rounds_are_scored_one_by_one() -> void:
	var c := Scorecard.new()
	assert_eq(c.scored_rounds(), 0)
	_hits(c, 0, 3, 8.0)
	c.end_round()
	assert_eq(c.scored_rounds(), 1)
	assert_eq(c.total(0), Vector2i(10, 9))
	c.begin_round()
	assert_eq(c.current().value(Scorecard.STRIKING, 0), 0.0, "each round starts from nothing")
	assert_eq(c.scored_rounds(), 1, "the running round has no score yet")
	c.reset()
	assert_eq(c.tallies.size(), 1)
	assert_eq(c.scored_rounds(), 0)
