extends TestCase
## The clinch in motion (ClinchPoses), measured on both drawn fighters in the real simulation with the
## body collision pass (PopScenes cage_*, grip_*, clinch_*):
##  - the one who is pressed leans on the fence, and no part of either body goes through it,
##  - the hands stay on the partner's body while both move,
##  - off the fence one turns and the other one is dragged along, the pair does not turn as one block,
##  - in the fight for the grip the hands reach the other grip, and a blocked one goes back,
##  - the elbow meets the head,
##  - in the leg attack at the fence he goes down on one knee with both thighs in his arms, the other one hits
##    his head from above, and in the fall that follows neither goes through the fence,
##  - nothing jumps from one frame to the next.

const PAIRS: Array = [[&"striker", &"wrestler"], [&"wrestler", &"bjj"], [&"bjj", &"striker"]]
const ROLES: Array[String] = ["control", "held"]
## Frames: the pair stands at the fence from SETTLED on, what happens there starts at EVENT.
const SETTLED := 90
const EVENT := 132
## Free space (m) between his back and the fence while he leans on it (0.008 to 0.018 measured; it was
## up to 0.15 off it or 0.08 through it without ClinchPoses.fence).
const MAX_BACK := 0.03
## Deepest any part may be drawn inside the fence (m; 0.006 measured, 0.14 without).
const MAX_THROUGH := 0.015
## Free space between a holding glove and the partner (m; 0.066 measured).
const MAX_GRIP := 0.08
## Largest turn of an arm bone (degrees; 43 measured), step and change of the step (m; 0.17 and 0.13) in one frame.
const MAX_TURN := 55.0
const MAX_STEP := 0.19
const MAX_JOLT := 0.15

var _bc := BodyCollision.new()


## Runs a scene; `each` (scene, frame, body of red, body of blue) sees the drawn capsules (world).
func _play(name: String, pair: Array, each: Callable) -> PopProbe:
	return PopScenes.measure((Engine.get_main_loop() as SceneTree).root, name, pair[0], pair[1],
			func(sc: PopProbe.Scene, k: int) -> void:
				_bc.measure(sc.red.visual, sc.blue.visual)
				each.call(sc, k, _bc._bodies[0], _bc._bodies[1]))


## Free space (m) between a part and the fence at +X; negative: through it.
static func _gap(b: BodyCollision.Body, part: int) -> float:
	return GrappleData.CAGE_INRADIUS - maxf(b.a[part].x, b.b[part].x) - b.r[part]


## Free space (m) between glove `s` of `b` and the body of `o`.
func _reach(b: BodyCollision.Body, s: int, o: BodyCollision.Body) -> float:
	var g := BodyCollision.GLOVE_L + s
	var best := INF
	for part in BodyCollision.N:
		best = minf(best, _bc._seg_seg(b.a[g], b.b[g], o.a[part], o.b[part]) - b.r[g] - o.r[part])
	return best


func _assert_smooth(p: PopProbe, name: String, pair: Array) -> void:
	var t := p.worst_turn()
	assert_lt(t.deg, MAX_TURN, "%s %s: %s turns %.0f degrees in frame %d" % [name, pair, t.bone, t.deg, t.frame])
	var s := p.worst_step(PopProbe.POINTS)
	assert_lt(s.m, MAX_STEP, "%s %s: %s goes %.1f cm in frame %d" % [name, pair, s.point, s.m * 100.0, s.frame])
	var j := p.worst_jolt(PopProbe.POINTS)
	assert_lt(j.m, MAX_JOLT, "%s %s: %s jolts by %.1f cm in frame %d" % [name, pair, j.point, j.m * 100.0, j.frame])


## Red is posed first, Blue second: both grip the partner's body as it was drawn last, not an older one.
func test_both_grip_the_body_drawn_last() -> void:
	var last := [PackedVector3Array(), PackedVector3Array()]
	var old := [0, 0]
	var seen := {n = 0}
	_play("cage_control_left_press", PAIRS[0], func(sc: PopProbe.Scene, k: int, _r: BodyCollision.Body, _b: BodyCollision.Body) -> void:
		var both := [sc.red, sc.blue]
		for i in 2:
			var f: Fighter = both[i]
			if k > SETTLED and f.combat.g_state == &"clinch":
				seen.n += 1
				var sees := f._anim_state.opp_body
				for j in HurtProxy.COUNT:
					if not sees[j].is_equal_approx(last[1 - i][j]):
						old[i] += 1
						break
		for i in 2:
			var now := PackedVector3Array()
			(both[i] as Fighter).visual.rig.body_points(now)
			last[i] = now)
	assert_gt(seen.n, 200)
	assert_eq(old, [0, 0], "frames in which red, blue grips an older body")


## Every scene at the fence: back on it, nothing through it, hands on the partner, no jumps.
func _check_fence(pair: Array) -> void:
	for role in ROLES:
		for play in PopScenes.CAGE_PLAYS:
			var name := "cage_%s_%s" % [role, play]
			var m := {back = 0.0, thru = INF, what = "", hands = 0.0, hand = ""}
			var p := _play(name, pair, func(sc: PopProbe.Scene, k: int, r: BodyCollision.Body, b: BodyCollision.Body) -> void:
				# (And the fall after the leg attack, which slides down along it.)
				if sc.red.combat.g_state != &"clinch" and sc.red.combat.g_legs == 0:
					return
				for i in 2:
					var w := r if i == 0 else b
					for part in BodyCollision.N:
						var g := _gap(w, part)
						if g < m.thru:
							m.thru = g
							m.what = "%s of %s in frame %d" % [BodyCollision.NAMES[part], ["red", "blue"][i], k]
				if k < SETTLED or k >= EVENT:
					return
				m.back = maxf(m.back, minf(_gap(b, BodyCollision.CHEST), _gap(b, BodyCollision.PELVIS)))
				for i in 4:
					var d := _reach(r if i < 2 else b, i & 1, b if i < 2 else r)
					if d > m.hands:
						m.hands = d
						m.hand = "%s hand of %s in frame %d" % [["left", "right"][i & 1], "red" if i < 2 else "blue", k])
			assert_lt(m.back, MAX_BACK, "%s %s: his back is %.3f m off the fence" % [name, pair, m.back])
			assert_gt(m.thru, -MAX_THROUGH, "%s %s: %s is %.3f m inside the fence" % [name, pair, m.what, -m.thru])
			assert_lt(m.hands, MAX_GRIP, "%s %s: %s is %.3f m off the partner" % [name, pair, m.hand, m.hands])
			_assert_smooth(p, name, pair)


func test_fence_striker_presses_wrestler() -> void:
	_check_fence(PAIRS[0])


func test_fence_wrestler_presses_bjj() -> void:
	_check_fence(PAIRS[1])


func test_fence_bjj_presses_striker() -> void:
	_check_fence(PAIRS[2])


## Yaw of the chest against the root (rad, + to the left).
static func _twist(f: Fighter) -> float:
	var z := f.visual.rig.chest_xf.basis.z
	return atan2(z.x, z.z)


func test_the_turner_leads_and_the_other_one_is_dragged() -> void:
	for pair: Array in PAIRS:
		for dir in 2:
			var name: String = ["cage_control_left_press", "cage_control_right_press"][dir]
			var sg := 1.0 if dir == 0 else -1.0
			var m := {lead = 0.0, drag = 0.0, n = 0, still = 0.0, still_o = 0.0, back = INF, swing = 0}
			var _p := _play(name, pair, func(sc: PopProbe.Scene, k: int, r: BodyCollision.Body, _b: BodyCollision.Body) -> void:
				if k == EVENT - 2:
					m.still = _twist(sc.blue)
					m.still_o = _twist(sc.red)
				var way := absf(sc.blue.combat.g_swing)
				if way > 0.0:
					m.swing += 1
				if way > 0.3 and way < 0.7:
					m.lead += (_twist(sc.blue) - m.still) * sg
					m.drag += (_twist(sc.red) - m.still_o) * sg
					m.n += 1
				if k > EVENT + 100:
					m.back = minf(m.back, minf(_gap(r, BodyCollision.CHEST), _gap(r, BodyCollision.PELVIS))))
			assert_gt(m.n, 5, name)
			assert_gt(m.lead / m.n, 0.2, "%s %s: the turner's chest leads the turn" % [name, pair])
			assert_gt(m.lead / m.n - m.drag / m.n, 0.1, "%s %s: the other one follows him" % [name, pair])
			assert_lt(m.back, MAX_BACK, "%s %s: now the other one has his back on the fence" % [name, pair])
			# Eased, but as long as before: half a turn at the rate of the rules.
			assert_near(m.swing / 60.0, PI / GrappleData.SWING_RATE, 0.05, name)


## Part of the partner (ClinchPoses) nearest to glove `s` of red, of the three a hand holds in the open.
static func _holds_neck(o: BodyCollision.Body, g: Vector3) -> bool:
	var neck := (o.a[BodyCollision.NECK] + o.b[BodyCollision.NECK]) * 0.5
	var trunk := (o.a[BodyCollision.ABDOMEN] + o.b[BodyCollision.CHEST]) * 0.5
	return g.distance_to(neck) < g.distance_to(trunk)


func test_the_fight_for_the_grip_swaps_the_hands() -> void:
	for pair: Array in PAIRS:
		for name: String in ["grip_left", "grip_right", "grip_left_blocked", "grip_right_blocked"]:
			var m := {before = 0, after = 0, at = -1, hand = [0, 0]}
			var p := _play(name, pair, func(sc: PopProbe.Scene, k: int, r: BodyCollision.Body, b: BodyCollision.Body) -> void:
				if k == 80 or k == 200:
					var n := 0
					for s in 2:
						n += int(_holds_neck(r, b.b[BodyCollision.GLOVE_L + s]))
					m["before" if k == 80 else "after"] = n
				if m.at < 0 and sc.blue.combat.g_role == &"control":
					# He gets the better grip in the frame in which his hands are there.
					m.at = k
					for s in 2:
						m.hand[s] = int(_holds_neck(r, b.b[BodyCollision.GLOVE_L + s])))
			assert_eq(m.before, 0, "%s %s: held, his hands are on the body" % [name, pair])
			if name.ends_with("blocked"):
				assert_eq(m.at, -1, name)
				assert_eq(m.after, 0, "%s %s: stopped, they go back" % [name, pair])
			else:
				assert_gt(m.at, 0, name)
				assert_eq(m.hand, [1, 1], "%s %s: both hands are on the neck when he has the grip" % [name, pair])
				assert_eq(m.after, 2, "%s %s: and stay there" % [name, pair])
			_assert_smooth(p, name, pair)


func test_the_elbow_meets_the_head() -> void:
	for pair: Array in PAIRS:
		for name: String in ["clinch_control_elbow", "clinch_held_elbow", "cage_control_p_elbow", "cage_control_f_elbow",
				"cage_held_p_elbow", "cage_held_f_elbow"]:
			var m := {best = INF, tip = INF, hit = -1}
			var p := _play(name, pair, func(sc: PopProbe.Scene, k: int, r: BodyCollision.Body, b: BodyCollision.Body) -> void:
				var red: bool = sc.red.combat.g_action == &"c_elbow"
				if not red and sc.blue.combat.g_action != &"c_elbow":
					return
				var me := r if red else b
				var he := b if red else r
				var f := sc.red if red else sc.blue
				if absf(f.combat.g_action_time - GrappleData.STRIKES[&"c_elbow"].windup) < 1.6 / 60.0:
					m.hit = k
					for part: int in [BodyCollision.UPPER_R, BodyCollision.FORE_R]:
						m.best = minf(m.best, _bc._seg_seg(me.a[part], me.b[part], he.a[BodyCollision.HEAD], he.b[BodyCollision.HEAD])
								- me.r[part] - he.r[BodyCollision.HEAD])
					var e: Vector3 = me.b[BodyCollision.UPPER_R]
					m.tip = minf(m.tip, _bc._seg_seg(e, e + Vector3(0.0, 0.001, 0.0), he.a[BodyCollision.HEAD], he.b[BodyCollision.HEAD])
							- me.r[BodyCollision.UPPER_R] - he.r[BodyCollision.HEAD]))
			assert_gt(m.hit, 0, name)
			assert_lt(m.best, 0.02, "%s %s: the arm is %.3f m off the head at the contact" % [name, pair, m.best])
			assert_gt(m.best, -0.04, "%s %s: the arm is %.3f m inside the head" % [name, pair, -m.best])
			assert_lt(m.tip, 0.07, "%s %s: the point of the elbow is %.3f m off the head" % [name, pair, m.tip])
			if name.begins_with("clinch"):
				_assert_smooth(p, name, pair)


## Free space (m) between two parts of two bodies.
func _between(a: BodyCollision.Body, i: int, b: BodyCollision.Body, j: int) -> float:
	return _bc._seg_seg(a.a[i], a.b[i], b.a[j], b.b[j]) - a.r[i] - b.r[j]


func test_the_leg_attack_takes_both_thighs_on_one_knee() -> void:
	for pair: Array in PAIRS:
		for name: String in ["cage_control_legs_left", "cage_control_legs_right"]:
			var left := name.ends_with("left")
			var m := {n = 0, grip = 0.0, knee = 0.0, other = INF, lower = INF, side = INF, state = &"", trunk = -INF}
			_play(name, pair, func(sc: PopProbe.Scene, k: int, r: BodyCollision.Body, b: BodyCollision.Body) -> void:
				var s := sc.red.combat
				if s.g_state != &"clinch":
					m.state = s.g_state if m.state == &"" else m.state
					return
				if s.g_action != &"legs" or s.g_action_time < 0.55 * s.g_action_len:
					return
				# They face each other: his left hand holds the right leg.
				for i in 2:
					m.grip = maxf(m.grip, _between(r, BodyCollision.GLOVE_L + i, b, BodyCollision.THIGH_L + 1 - i))
				if s.g_action_time > 0.75 * s.g_action_len:
					# (From here on he comes up with the legs.)
					return
				m.n += 1
				var low := [r.b[BodyCollision.THIGH_L].y, r.b[BodyCollision.THIGH_L + 1].y]
				m.knee = maxf(m.knee, minf(low[0], low[1]) - r.r[BodyCollision.THIGH_L])
				m.other = minf(m.other, maxf(low[0], low[1]))
				m.lower = minf(m.lower, b.a[BodyCollision.HEAD].y - r.a[BodyCollision.HEAD].y)
				# His head is beside the hip, on the side away from where the legs go, not in the body.
				var to_left := (b.a[BodyCollision.THIGH_L] - b.a[BodyCollision.THIGH_R]).normalized()
				var head := (r.a[BodyCollision.HEAD] - b.a[BodyCollision.PELVIS]).dot(to_left)
				m.side = minf(m.side, -head if left else head)
				m.trunk = maxf(m.trunk, -_between(r, BodyCollision.HEAD, b, BodyCollision.PELVIS)))
			assert_gt(m.n, 10, name)
			assert_lt(m.grip, MAX_GRIP, "%s %s: a hand is %.3f m off the thigh" % [name, pair, m.grip])
			assert_lt(m.knee, 0.03, "%s %s: the knee is %.3f m above the mat" % [name, pair, m.knee])
			assert_gt(m.other, 0.3, "%s %s: the other knee is up" % [name, pair])
			assert_gt(m.lower, 0.3, "%s %s: his head is well below the other one's" % [name, pair])
			assert_gt(m.side, 0.1, "%s %s: the head is beside the hip" % [name, pair])
			assert_lt(m.trunk, 0.03, "%s %s: the head is %.3f m inside the hip" % [name, pair, m.trunk])
			assert_eq(m.state, &"takedown", name)


func test_strikes_from_above_meet_the_head_at_the_hip() -> void:
	for pair: Array in PAIRS:
		for side: String in ["left", "right"]:
			for what: String in ["jab", "elbow"]:
				var name := "cage_control_legs_%s_%s" % [side, what]
				# The head is at his right hip when the legs go left, so that arm hits it.
				var arm := 1 if side == "left" else 0
				var m := {hit = -1, d = INF}
				_play(name, pair, func(sc: PopProbe.Scene, k: int, r: BodyCollision.Body, b: BodyCollision.Body) -> void:
					var s := sc.blue.combat
					var id := &"c_elbow" if what == "elbow" else &"short_punch"
					if s.g_action != id or absf(s.g_action_time - GrappleData.STRIKES[id].windup) > 1.6 / 60.0:
						return
					m.hit = k
					for part: int in [BodyCollision.UPPER_L + arm, BodyCollision.FORE_L + arm, BodyCollision.GLOVE_L + arm]:
						m.d = minf(m.d, _between(b, part, r, BodyCollision.HEAD)))
				assert_gt(m.hit, 0, name)
				assert_lt(m.d, 0.02, "%s %s: the arm is %.3f m off the head at the contact" % [name, pair, m.d])
				assert_gt(m.d, -0.05, "%s %s: the arm is %.3f m inside the head" % [name, pair, -m.d])
