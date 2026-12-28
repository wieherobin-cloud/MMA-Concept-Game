extends TestCase
## Stand-up footwork (FighterAnimator, "MMA footwork: step-drag"), measured on the skeleton with
## the real movement: planted feet stay on their spot, few long steps instead of trippling, the
## feet never cross, the hips ride over the steps, and the special cases (punches, takedown
## shot, broken clinch). Every test prints its numbers.

const TC := preload("res://tests/test_character.gd")
const DT := 1.0 / 60.0
## Case -> [stick forward, stick right, fast]
const WALKS := {
	"forward": [1.0, 0.0, false], "back": [-1.0, 0.0, false], "left": [0.0, -1.0, false], "right": [0.0, 1.0, false],
	"diagonal": [0.7, 0.7, false], "back diagonal": [-0.7, -0.7, false], "slow": [0.45, 0.0, false],
	"very slow": [0.2, 0.0, false], "fast": [1.0, 0.0, true], "fast back": [-1.0, 0.0, true],
	"fast right": [0.0, 1.0, true], "circle": [0.0, 1.0, false],
}


func _make(archetype: StringName) -> FighterVisual:
	var v := FighterVisual.new()
	(Engine.get_main_loop() as SceneTree).root.add_child(v)
	v.setup(FighterAttributes.ARCHETYPES[archetype])
	v.animator.idle_enabled = false
	return v


## World position of a bone of a fighter standing at `m`.
static func _at(v: FighterVisual, m: FighterMovement, bone: int) -> Vector3:
	return Vector3(m.x, 0.0, m.z) + Basis(Vector3.UP, m.yaw) * TC.pose_global(v.skeleton, bone).origin * v.height_scale


static func _flat(d: Vector3) -> float:
	return Vector2(d.x, d.z).length()


## Walks 2.5 s with the stick held and stands for 1.5 s; returns the numbers of the walk.
func _walk(v: FighterVisual, c: Array, circle: bool, in_cage: bool, strike := &"", sore := -1) -> Dictionary:
	var m := FighterMovement.new()
	m.reset(0.0, 0.0, 0.0)
	var a := CombatAnimState.new()
	a.cage_inradius = 4.5 if in_cage else 0.0
	a.limp = 1.0 if sore >= 0 else 0.0
	a.limp_leg = maxi(sore, 0)
	for k in 60:
		v.update_visual(DT, 0.0, 0.0, a)
	var it := MoveIntent.new()
	var r := {stood = [0, 0], slide = 0.0, slide_max = 0.0, steps = 0, swing = INF, width = INF, length = 0.0, air = 0, late = 0, hips = 0.0, speed = 0.0}
	var n := 0
	var planted := 0
	var bob := Vector2(INF, -INF)
	var ball := [Vector3.ZERO, Vector3.ZERO]
	var up := [false, false]
	var t_up := [0.0, 0.0]
	var hip := _at(v, m, v.rig.b_pelvis)
	var hip_v := Vector3.ZERO
	for k in 240:
		var t := k * DT
		var go := t < 2.5
		it.fast = c[2]
		it.z = float(c[0]) if go else 0.0
		it.x = -float(c[1]) if go else 0.0
		var ox := m.x
		var oz := m.z + 100.0
		if circle:
			# Round an opponent 1.2 m ahead of the start.
			ox = 0.0
			oz = 1.2
			var to := Vector2(ox - m.x, oz - m.z).normalized()
			it.x = -float(c[1]) * to.y if go else 0.0
			it.z = float(c[1]) * to.x if go else 0.0
		m.step(DT, it, ox, oz)
		a.self_yaw = m.yaw
		a.self_pos = Vector3(m.x, 0.0, m.z)
		if strike != &"":
			var len := StrikeData.strike_duration(StrikeData.STRIKES[strike])
			var st := fmod(t, len + 0.2)
			a.strike = strike if st < len else &""
			a.strike_time = st
		v.update_visual(DT, m.local_forward_speed(), m.local_right_speed(), a)
		var an := v.animator
		var steady := t > 0.6 and go
		for s in 2:
			var b := _at(v, m, v.rig.b_ball[s])
			var air: bool = an._f_u[s] >= 0.0
			if not air and not up[s] and k > 0:
				var sp := _flat(b - (ball[s] as Vector3)) / DT
				r.slide += sp
				planted += 1
				r.slide_max = maxf(r.slide_max, sp)
			if air and not up[s]:
				t_up[s] = t
				if t > 2.5 + 0.5:
					r.late += 1
			if up[s] and not air and steady:
				r.steps += 1
				r.swing = minf(r.swing, t - float(t_up[s]))
			ball[s] = b
			up[s] = air
			if steady and not air:
				r.stood[s] += 1
		var h := _at(v, m, v.rig.b_pelvis)
		if k > 1:
			r.hips = maxf(r.hips, absf((h - hip).y - hip_v.y))
		hip_v = h - hip
		hip = h
		if steady:
			n += 1
			r.speed += m.speed()
			var d: Vector3 = Basis(Vector3.UP, -m.yaw) * (_at(v, m, v.rig.b_foot[0]) - _at(v, m, v.rig.b_foot[1]))
			r.width = minf(r.width, d.x)
			r.length = maxf(r.length, _flat(d))
			bob = Vector2(minf(bob.x, h.y), maxf(bob.y, h.y))
			if up[0] and up[1]:
				r.air += 1
	r.slide /= maxf(planted, 1.0)
	r.speed /= n
	r.air /= float(n)
	r.rate = r.steps / (n * DT)
	r.bob = bob.y - bob.x
	r.off = maxf(v.animator._fo[0].length(), v.animator._fo[1].length())
	return r


func test_walking() -> void:
	for arch: StringName in [&"striker", &"wrestler", &"bjj"]:
		var v := _make(arch)
		for name: String in WALKS:
			# In the cage the steps follow the way the body really goes.
			var r := _walk(v, WALKS[name], name == "circle", arch != &"striker")
			var what := "%s %s" % [arch, name]
			print("  %-22s %.2f m/s: %.1f steps/s, swing from %.2f s, both feet up %2.0f %%, feet %.2f m wide at least and %.2f m apart at most, hips %.1f cm up and down, planted feet slide %.3f m/s (max %.2f)" % [
				what, r.speed, r.rate, r.swing, r.air * 100.0, r.width, r.length, r.bob * 100.0, r.slide, r.slide_max])
			assert_lt(r.slide, 0.03, what + ": planted feet slide (mean m/s)")
			assert_lt(r.slide_max, 0.3, what + ": planted foot slips (m/s)")
			assert_gt(r.rate, 2.0, what + ": he steps (steps per second)")
			assert_lt(r.rate, 9.0, what + ": no trippling (steps per second)")
			assert_gt(r.swing, 0.11, what + ": no hasty steps (s)")
			assert_lt(r.air, 0.4, what + ": share with both feet off the mat")
			assert_gt(r.width, 0.08, what + ": the feet do not cross (m)")
			assert_lt(r.length, 1.05, what + ": no splits (m)")
			assert_gt(r.bob, 0.006, what + ": the hips ride over the steps (m)")
			assert_lt(r.bob, 0.055, what + ": no hopping (m)")
			assert_lt(r.hips, 0.02, what + ": the hips do not jerk (m per frame2)")
			assert_lt(r.off, 0.05, what + ": back in the stance after the stop (m)")
			assert_lt(r.late, 4, what + ": no fidgeting after the stop (steps)")
		v.free()


func test_jab_while_walking() -> void:
	var v := _make(&"striker")
	for name: String in ["forward", "back"]:
		var r := _walk(v, WALKS[name], false, true, &"jab")
		print("  jabs walking %-8s planted feet slide %.3f m/s (max %.2f), feet %.2f m apart at most" % [name, r.slide, r.slide_max, r.length])
		assert_lt(r.slide, 0.05, name + ": planted feet slide (mean m/s)")
		assert_lt(r.length, 1.1, name + ": no splits (m)")
	v.free()


## A sore leg (leg kicks): the other foot hurries, so he stands on the sore one only briefly.
func test_limping() -> void:
	var v := _make(&"striker")
	for leg in 2:
		for name: String in ["forward", "right"]:
			var r := _walk(v, WALKS[name], false, true, &"", leg)
			print("  sore %s leg, %-8s stands %d frames on the left and %d on the right foot, %.1f steps/s, planted feet slide %.3f m/s (max %.2f)" % [
				["left", "right"][leg], name, r.stood[0], r.stood[1], r.rate, r.slide, r.slide_max])
			assert_lt(r.stood[leg], r.stood[1 - leg], "%s: less time on the sore leg" % name)
			assert_lt(r.slide, 0.03, "%s: planted feet slide (mean m/s)" % name)
			assert_lt(r.slide_max, 0.3, "%s: planted foot slips (m/s)" % name)
			assert_lt(r.off, 0.05, "%s: back in the stance after the stop (m)" % name)
	v.free()


## Punches and elbows on the spot: the feet turn on their balls, nothing else.
func test_punches_turn_on_the_ball_of_the_foot() -> void:
	for arch: StringName in [&"striker", &"wrestler", &"bjj"]:
		var v := _make(arch)
		var m := FighterMovement.new()
		m.reset(0.0, 0.0, 0.0)
		var line := PackedStringArray()
		for id: StringName in StrikeData.STRIKES:
			var def: Dictionary = StrikeData.STRIKES[id]
			if def.kind == &"kick" or bool(def.get("airborne", false)):
				continue
			var a := CombatAnimState.new()
			for k in 60:
				v.update_visual(DT, 0.0, 0.0, a)
			var ball := [_at(v, m, v.rig.b_ball[0]), _at(v, m, v.rig.b_ball[1])]
			var up := [false, false]
			var way := [0.0, 0.0]
			for k in int(StrikeData.strike_duration(def) / DT) + 30:
				a.strike = id if (k + 1) * DT < StrikeData.strike_duration(def) else &""
				a.strike_time = (k + 1) * DT
				v.update_visual(DT, 0.0, 0.0, a)
				for s in 2:
					# Way of the ball while the foot is on the mat (a punch may step in between).
					var b := _at(v, m, v.rig.b_ball[s])
					var air: bool = v.animator._f_u[s] >= 0.0
					if not air and not up[s]:
						way[s] += _flat(b - (ball[s] as Vector3))
					ball[s] = b
					up[s] = air
			var worst := maxf(way[0], way[1])
			line.append("%s %.1f" % [id, worst * 100.0])
			assert_lt(worst, 0.02, "%s %s: the planted balls stay (m)" % [arch, id])
		print("  %s: way of the planted balls (cm) %s" % [arch, ", ".join(line)])
		v.free()


## A shot from outside: one deep step of the lead foot, the rear foot is pulled in on its toes
## without a step of its own.
func test_takedown_shot_is_one_step() -> void:
	for arch: StringName in [&"striker", &"wrestler", &"bjj"]:
		var red := Fighter.new()
		var blue := Fighter.new()
		var root := (Engine.get_main_loop() as SceneTree).root
		red.setup(FighterAttributes.ARCHETYPES[arch], &"red")
		blue.setup(FighterAttributes.ARCHETYPES[&"striker"], &"blue")
		root.add_child(red)
		root.add_child(blue)
		red.reset_combat()
		blue.reset_combat()
		var cs := CombatSystem.new()
		cs.reset(red, blue, 4)
		cs.grapple.cage_inradius = 4.5
		red.movement.reset(-0.72, 0.0, PI / 2.0)
		blue.movement.reset(0.72, 0.0, -PI / 2.0)
		var an := red.visual.animator
		var steps := [0, 0]
		var up := [false, false]
		var knee := [Vector3.ZERO, Vector3.ZERO]
		var knee_v := [Vector3.ZERO, Vector3.ZERO]
		var jerk := 0.0
		var shot := 0
		for k in 90:
			red.commands.grapple = &"takedown" if k == 45 else &""
			cs.pre_step(DT, red, blue)
			red.fixed_update(DT, blue)
			blue.fixed_update(DT, red)
			FighterMovement.separate_fighters(red.movement, blue.movement)
			cs.post_step(DT, red, blue)
			red.render_update(1.0, DT)
			blue.render_update(1.0, DT)
			for s in 2:
				var kn := red.position + Basis(Vector3.UP, red.rotation.y) * red.visual.rig.knee_pos[s] * red.visual.height_scale
				var kv: Vector3 = kn - (knee[s] as Vector3)
				if red.combat.g_action == &"shoot":
					jerk = maxf(jerk, (kv - (knee_v[s] as Vector3)).length())
				knee[s] = kn
				knee_v[s] = kv
				var air: bool = an._f_u[s] >= 0.0
				if red.combat.g_action in [&"shoot", &"stuffed"]:
					shot += 1
					if air and not up[s]:
						steps[s] += 1
				up[s] = air
		print("  %s: shot steps left %d, right %d; largest change of a knee's way per frame %.1f cm" % [arch, steps[0], steps[1], jerk * 100.0])
		assert_gt(shot, 20, "%s shoots" % arch)
		assert_eq(steps[0], 1, "%s: one deep step of the lead foot" % arch)
		assert_eq(steps[1], 0, "%s: the rear foot trails" % arch)
		assert_lt(jerk, 0.1, "%s: the knees move smoothly (m)" % arch)
		red.free()
		blue.free()


## A broken clinch sets the fighters apart in one step of the simulation: the feet stay on the
## mat and step after, without a giant stride.
func test_set_apart_by_a_broken_clinch() -> void:
	var v := _make(&"striker")
	var a := CombatAnimState.new()
	a.cage_inradius = 4.5
	for k in 60:
		v.update_visual(DT, 0.0, 0.0, a)
	a.self_pos = Vector3(0.0, 0.0, -0.2)
	var far := 0.0
	var frames := 0
	for k in 60:
		v.update_visual(DT, 0.0, 0.0, a)
		far = maxf(far, maxf(v.animator._fo[0].length(), v.animator._fo[1].length()))
		if maxf(v.animator._fo[0].length(), v.animator._fo[1].length()) > 0.05:
			frames = k + 1
	print("  set back 0.20 m: feet at most %.2f m off the stance, back in it after %.2f s" % [far, frames * DT])
	assert_lt(far, 0.25, "no giant stride (m)")
	assert_lt(frames * DT, 0.8, "back in the stance soon (s)")
	v.free()
