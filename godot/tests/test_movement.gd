extends TestCase
## Port of tests/FighterMovement.test.ts.

const DT := 1.0 / 60.0


func _intent(x: float, z: float, fast: bool = false) -> MoveIntent:
	return MoveIntent.new().set_to(x, z, fast)


func _fwd(m: FighterMovement) -> MoveIntent:
	return _intent(sin(m.yaw), cos(m.yaw))


func _run(m: FighterMovement, steps: int, intent: MoveIntent, tx: float = 0.0, tz: float = 100.0) -> void:
	for i in steps:
		m.step(DT, intent, tx, tz)


func test_accelerates_not_instantly() -> void:
	var m := FighterMovement.new()
	m.reset(0, 0, 0)
	_run(m, 1, _fwd(m))
	assert_close(m.speed(), FighterMovement.ACCELERATION * DT, 5)
	_run(m, 30, _fwd(m))
	assert_close(m.speed(), FighterMovement.FORWARD_SPEED, 5)


func test_direction_dependent_top_speeds() -> void:
	var back := FighterMovement.new()
	back.reset(0, 0, 0)
	_run(back, 60, _intent(0, -1))
	assert_close(back.speed(), FighterMovement.BACKWARD_SPEED, 5)
	assert_close(back.local_forward_speed(), -FighterMovement.BACKWARD_SPEED, 5)

	var lat := FighterMovement.new()
	lat.reset(0, 0, 0)
	_run(lat, 60, _intent(1, 0))
	assert_close(lat.speed(), FighterMovement.LATERAL_SPEED, 3)

	var fast := FighterMovement.new()
	fast.reset(0, 0, 0)
	_run(fast, 60, _intent(0, 1, true))
	assert_close(fast.speed(), 3.2, 5)


func test_decelerates_when_released() -> void:
	var m := FighterMovement.new()
	m.reset(0, 0, 0)
	_run(m, 60, _fwd(m))
	_run(m, 1, _intent(0, 0))
	assert_close(m.speed(), FighterMovement.FORWARD_SPEED - FighterMovement.DECELERATION * DT, 5)
	_run(m, 20, _intent(0, 0))
	assert_eq(m.speed(), 0.0)


func test_turns_towards_opponent_at_most_360_per_s() -> void:
	var m := FighterMovement.new()
	m.reset(0, 0, 0)  # facing +Z, target behind at -Z
	m.step(DT, _intent(0, 0), 0, -5)
	assert_close(absf(m.yaw), FighterMovement.MAX_TURN_RATE * DT, 6)
	for i in 40:
		m.step(DT, _intent(0, 0), 0, -5)
	assert_lt(absf(absf(m.yaw) - PI), 1e-6)


func test_applies_speed_modifiers() -> void:
	var m := FighterMovement.new()
	m.reset(0, 0, 0)
	var mods := MoveModifiers.new()
	mods.speed_mul = 0.8
	for i in 60:
		m.step(DT, _fwd(m), 0, 100, mods)
	assert_close(m.speed(), 0.8 * FighterMovement.FORWARD_SPEED, 5)


func test_keeps_fighters_inside_octagon_and_apart() -> void:
	var bounds := OctagonBounds.new(4.6)
	var a := FighterMovement.new()
	var b := FighterMovement.new()
	a.reset(0, 0, 0)
	b.reset(0.1, 0, 0)
	FighterMovement.separate_fighters(a, b)
	assert_close(sqrt((b.x - a.x) ** 2 + (b.z - a.z) ** 2), FighterMovement.BODY_RADIUS * 2.0, 6)
	var intent := _intent(1, 0.3, true)
	for i in 600:
		a.step(DT, intent, b.x, b.z)
		bounds.constrain(a)
	assert_ge(bounds.distance_to_fence(a.x, a.z), FighterMovement.BODY_RADIUS - 1e-9)


func test_wrap_angle() -> void:
	assert_near(FighterMovement.wrap_angle(3.0 * PI / 2.0), -PI / 2.0, 1e-12)
	assert_near(FighterMovement.wrap_angle(-3.0 * PI / 2.0), PI / 2.0, 1e-12)
	assert_near(FighterMovement.wrap_angle(0.5), 0.5, 1e-12)


func test_octagon_circumradius() -> void:
	assert_near(OctagonBounds.new(4.6).circumradius(), 4.6 / cos(PI / 8.0), 1e-12)


## The fence pushes the outer fighter back into the other one: one pass is not enough.
func test_keep_apart_at_the_fence() -> void:
	var bounds := OctagonBounds.new(4.6)
	var gaps: Array[float] = []
	for once: bool in [true, false]:
		var a := FighterMovement.new()
		var b := FighterMovement.new()
		a.reset(0.0, 3.9, 0.0)
		b.reset(0.0, 4.4, PI)
		if once:
			FighterMovement.separate_fighters(a, b)
			bounds.constrain(a)
			bounds.constrain(b)
		else:
			FighterMovement.keep_apart(a, b, bounds)
		gaps.append(b.z - a.z)
		assert_ge(bounds.distance_to_fence(b.x, b.z), FighterMovement.BODY_RADIUS - 1e-9, "inside the cage")
	var full := FighterMovement.BODY_RADIUS * 2.0
	assert_lt(gaps[0], full - 0.01, "one pass leaves them overlapping")
	assert_lt(full - gaps[1], (full - gaps[0]) * 0.51, "the second pass halves the rest")


# --- Fighter attributes ---------------------------------------------------------

func test_three_archetypes_with_distinct_preferred_ranges() -> void:
	var A := FighterAttributes.ARCHETYPES
	assert_eq(A[&"striker"].preferred_range, 1.8)
	assert_eq(A[&"wrestler"].preferred_range, 1.2)
	assert_eq(A[&"bjj"].preferred_range, 1.5)


func test_attribute_budgets_within_12_percent() -> void:
	var lo := INF
	var hi := -INF
	for id: StringName in FighterAttributes.ARCHETYPES:
		var t := FighterAttributes.attribute_total(FighterAttributes.ARCHETYPES[id].attributes)
		lo = minf(lo, t)
		hi = maxf(hi, t)
	assert_lt(hi / lo, 1.12)
