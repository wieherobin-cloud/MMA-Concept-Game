extends TestCase
## Between the bell and the next round and after the last bell (EasePose, FighterAnimator._at_ease),
## measured on the drawn bodies in the real simulation: hands down, an upright stroll without
## sliding feet, hands on the hips once he stands, and no jump on the way in, out or to the verdict.

const TC := preload("res://tests/test_character.gd")
const DT := 1.0 / 60.0
const PAIRS := [[&"striker", &"wrestler"], [&"bjj", &"striker"]]
## Largest way of a joint in one frame (m). The feet of the normal walk make up to 0.08.
const JUMP := 0.09
const JOINTS: Array[String] = ["fist l", "fist r", "elbow l", "elbow r", "knee l", "knee r", "ankle l", "ankle r", "head", "pelvis"]


## Two drawn fighters from one second before a bell on.
class Bout:
	extends RefCounted
	var f: Array[Fighter] = []
	var sys := CombatSystem.new()
	var fm := FightManager.new()
	var bounds := OctagonBounds.new(4.6)

	func _init(pair: Array, last: bool, at := Vector2.ZERO) -> void:
		for i in 2:
			var x := Fighter.new()
			(Engine.get_main_loop() as SceneTree).root.add_child(x)
			x.setup(FighterAttributes.ARCHETYPES[pair[i]], &"red" if i == 0 else &"blue")
			f.append(x)
		sys.reset(f[0], f[1], 1)
		fm.round_seconds = 1.0
		fm.reset()
		if last:
			fm.round_no = fm.rounds
		f[0].movement.reset(at.x - 0.6, at.y, PI / 2.0)
		f[1].movement.reset(at.x + 0.6, at.y, -PI / 2.0)

	func step() -> void:
		for x in f:
			x.intent.set_to(0.0, 0.0)
		sys.step(DT, f[0], f[1], bounds, fm)
		fm.step(DT, sys, f[0], f[1])
		for x in f:
			x.render_update(1.0, DT)

	func run(seconds: float) -> void:
		for k in int(round(seconds / DT)):
			step()

	func joints(i: int) -> PackedVector3Array:
		var v := f[i].visual
		var xf := f[i].transform * v.transform * v.model.transform
		var out := PackedVector3Array()
		for a: Array[Vector3] in [v.rig.fist_pos, v.rig.elbow_pos, v.rig.knee_pos, v.rig.ankle_pos]:
			out.append(xf * a[0])
			out.append(xf * a[1])
		out.append(xf * v.rig.head_pos)
		out.append(xf * v.rig.pelvis_pos)
		return out

	func ball(i: int, s: int) -> Vector3:
		var v := f[i].visual
		return f[i].transform * v.transform * v.model.transform * TC.pose_global(v.skeleton, v.rig.b_ball[s]).origin

	func close() -> void:
		for x in f:
			x.free()


## Runs `seconds`; the largest way of any joint in one frame [m, joint, second, phase]. The two
## cuts of a break are left out.
func _worst(b: Bout, seconds: float, each := Callable()) -> Array:
	var worst := [0.0, "", 0.0, &""]
	var prev := [b.joints(0), b.joints(1)]
	for k in int(round(seconds / DT)):
		b.step()
		if each.is_valid():
			each.call()
		var cut := b.fm.event == FightManager.BREAK or b.fm.event == FightManager.ROUND
		for i in 2:
			var now := b.joints(i)
			if not cut:
				for j in now.size():
					var d := now[j].distance_to(prev[i][j])
					if d > worst[0]:
						worst = [d, "%s of %d" % [JOINTS[j], i], k * DT, b.fm.phase]
			prev[i] = now
	return worst


## Height of the fists above the hips (m), the higher one.
func _hands(b: Bout, i: int) -> float:
	var j := b.joints(i)
	return maxf(j[0].y, j[1].y) - j[9].y


func test_hands_come_down_on_the_way_to_the_corner() -> void:
	for pair: Array in PAIRS:
		var b := Bout.new(pair, false)
		b.run(0.9)
		var guard := [_hands(b, 0), _hands(b, 1)]
		var hips := [b.joints(0)[9].y, b.joints(1)[9].y]
		b.run(2.2)
		assert_eq(b.fm.phase, FightManager.BELL)
		for i in 2:
			assert_gt(guard[i], 0.3, "in the guard until the bell")
			assert_lt(_hands(b, i), 0.12, "hands hang (%s)" % pair[i])
			assert_gt(b.joints(i)[9].y, hips[i] + 0.02, "upright")
			assert_gt(b.f[i].movement.local_forward_speed(), 0.7, "walks where he looks")
		b.close()


func test_stroll_does_not_slide() -> void:
	# In the middle and at the fence, where they walk along it.
	for at: Vector2 in [Vector2.ZERO, Vector2(3.2, 0.0)]:
		for pair: Array in PAIRS:
			var b := Bout.new(pair, false, at)
			b.run(1.9)
			var ball := [[Vector3.ZERO, Vector3.ZERO], [Vector3.ZERO, Vector3.ZERO]]
			var stood := [[false, false], [false, false]]
			var steps := [0, 0]
			var slide := [0.0, 0.0]
			var n := [0, 0]
			var both := 0
			var frames := 0
			while true:
				b.step()
				if b.fm.phase != FightManager.BELL:
					break
				frames += 1
				for i in 2:
					var an := b.f[i].visual.animator
					if an._f_u[0] >= 0.0 and an._f_u[1] >= 0.0:
						both += 1
					for s in 2:
						var on: bool = an._f_u[s] < 0.0
						var now := b.ball(i, s)
						if on and stood[i][s]:
							slide[i] += Vector2(now.x - ball[i][s].x, now.z - ball[i][s].z).length() / DT
							n[i] += 1
						if on and not stood[i][s] and frames > 1:
							steps[i] += 1
						stood[i][s] = on
						ball[i][s] = now
			for i in 2:
				var rate: float = steps[i] / (frames * DT)
				var mean: float = slide[i] / n[i]
				print("    at %s %s: planted feet %.3f m/s, %.1f steps a second" % [at, pair[i], mean, rate])
				assert_lt(mean, 0.03, "planted feet stay")
				assert_lt(rate, 2.8, "a stroll, no trippling")
				assert_gt(rate, 1.2)
			assert_eq(both, 0, "one foot is always on the mat")
			b.close()


func test_no_jump_from_the_bell_to_the_next_round() -> void:
	for pair: Array in PAIRS:
		var b := Bout.new(pair, false)
		b.run(0.5)
		var w := _worst(b, 8.0, func() -> void:
			if b.fm.phase == FightManager.BREAK and b.fm.break_time > 2.5:
				b.fm.skip())
		print("    %s: %.3f m, %s, after %.2f s (%s)" % ([pair] + w))
		assert_gt(b.fm.round_no, 1, "the next round came")
		assert_lt(w[0], JUMP, str(w))
		b.close()


func test_no_jump_from_the_last_bell_to_the_verdict() -> void:
	for pair: Array in PAIRS:
		for winner: int in [-1, 0, 1]:
			var b := Bout.new(pair, true)
			b.run(0.5)
			if winner >= 0:
				b.fm.card.record(_knockdown(winner), 0)
			var w := _worst(b, 9.0)
			print("    %s, winner %d: %.3f m, %s, after %.2f s (%s)" % ([pair, winner] + w))
			assert_eq(b.sys.method, &"decision")
			assert_eq(b.sys.winner, winner)
			assert_lt(w[0], JUMP if winner < 0 else 0.12, str(w))
			b.close()


func test_no_jump_when_the_bell_ends_a_clinch() -> void:
	for pair: Array in PAIRS + [[&"bjj", &"bjj"], [&"wrestler", &"striker"]]:
		for last: bool in [false, true]:
			var b := Bout.new(pair, last)
			b.fm.round_seconds = 100.0
			b.f[0].movement.reset(-0.3, 0.0, PI / 2.0)
			b.f[1].movement.reset(0.3, 0.0, -PI / 2.0)
			b.sys.grapple.debug_enter(&"clinch", 0, b.f[0], b.f[1])
			b.run(2.2)
			assert_eq(b.sys.grapple.state, &"clinch")
			b.fm.round_time = b.fm.round_seconds
			var w := _worst(b, 3.0)
			print("    %s, last %s: %.3f m, %s, after %.2f s (%s)" % ([pair, last] + w))
			assert_lt(w[0], JUMP, str(w))
			b.close()


func test_hands_on_the_hips_once_he_stands() -> void:
	var b := Bout.new(PAIRS[0], true)
	b.run(3.7)
	for i in 2:
		var v := b.f[i].visual
		assert_gt(_hands(b, i), -0.1)
		assert_lt(_hands(b, i), 0.2, "not in the guard")
		assert_lt(absf(v.animator._fo[0].z) + absf(v.animator._fo[1].z), 0.12, "feet side by side")
	b.close()


func test_tired_pose_ends_softly() -> void:
	var v := FighterVisual.new()
	(Engine.get_main_loop() as SceneTree).root.add_child(v)
	v.setup(FighterAttributes.ARCHETYPES[&"striker"])
	v.animator.idle_enabled = false
	var a := CombatAnimState.new()
	a.lost = 1.0
	a.at_ease = 1.0
	for k in 240:
		v.update_visual(DT, 0.0, 0.0, a)
	a.lost = 0.0
	var worst := 0.0
	var head := v.rig.head_pos
	var fist := v.rig.fist_pos[0]
	for k in 60:
		if k == 30:
			a.at_ease = 0.0
		v.update_visual(DT, 0.0, 0.0, a)
		worst = maxf(worst, maxf(head.distance_to(v.rig.head_pos), fist.distance_to(v.rig.fist_pos[0])))
		head = v.rig.head_pos
		fist = v.rig.fist_pos[0]
	assert_lt(worst, JUMP)
	# And nothing is left of it: the fight is drawn as before.
	for k in 120:
		v.update_visual(DT, 0.0, 0.0, a)
	assert_eq(v.animator._ease_s, Vector2.ZERO)
	for c in FighterPose.COUNT:
		assert_eq(v.animator._base.v[c], v.library.stance.v[c])
	v.free()


static func _knockdown(by: int) -> CombatEvent:
	var e := CombatEvent.new()
	e.type = &"knockdown"
	e.attacker = by
	return e
