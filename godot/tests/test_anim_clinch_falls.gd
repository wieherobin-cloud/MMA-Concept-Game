extends TestCase
## Knocked down or out of the clinch (PopScenes drop_*: every grip, in the open, at the fence and out of the
## leg attack; knockdown, KO onto the back, KO onto the face), measured on both drawn fighters in the real
## simulation with the body collision pass:
##  - the fall starts in the pose he was drawn in last: nothing jumps, in the first frame or later,
##  - out of the leg attack he goes down from his knee and does not get up first,
##  - the winner gets clear: they do not stand or lie inside each other,
##  - neither goes through the fence.

const PAIRS: Array = [[&"striker", &"wrestler"], [&"wrestler", &"bjj"], [&"bjj", &"striker"]]
## Way of the head, the chest and the hips in the first frame of the fall (m; 0.05 measured).
const MAX_FIRST := 0.06
## Largest turn of an arm bone (degrees; 43 measured), step and change of the step (m; 0.21 and 0.18) in one
## frame, both fighters. (Before: up to 134 degrees and 1.15 m.)
const MAX_TURN := 50.0
const MAX_STEP := 0.22
const MAX_JOLT := 0.19
## Frames after the hit from which on they are apart, and how deep a limb may still press into the other one
## (m; 0.13 measured, leg against leg).
const APART := 40
const MAX_DEEP := 0.14
## The hips of the one on his knee come up by at most this much on the way down (m).
const MAX_RISE := 0.06
## Deepest any part may be drawn inside the fence (m). (0.09 measured: the elbow or the glove of the winner who
## stands there with his back to it; the one who falls stays within 0.07.)
const MAX_THROUGH := 0.1

var _bc := BodyCollision.new()


func _check(pair: Array) -> void:
	for how: String in PopScenes.DROPS:
		for play: String in PopScenes.DROP_PLAYS:
			var name := "drop_%s_%s" % [how, play]
			if not PopScenes.all().has(name):
				continue
			var m := {start = -1, who = -1, first = 0.0, deep = 0.0, what = "", thru = INF, part = "", rise = 0.0, low = INF, last = []}
			var p := PopScenes.measure((Engine.get_main_loop() as SceneTree).root, name, pair[0], pair[1],
					func(sc: PopProbe.Scene, k: int) -> void:
						_frame(sc, k, m))
			assert_gt(m.start, 0, "%s %s: nobody goes down" % [name, pair])
			assert_lt(m.first, MAX_FIRST, "%s %s: he jumps %.3f m when the fall starts" % [name, pair, m.first])
			assert_lt(m.deep, MAX_DEEP, "%s %s: %s are %.3f m inside each other" % [name, pair, m.what, m.deep])
			assert_gt(m.thru, -MAX_THROUGH, "%s %s: %s is %.3f m inside the fence" % [name, pair, m.part, -m.thru])
			if play.begins_with("legs"):
				assert_lt(m.rise, MAX_RISE, "%s %s: he comes up %.3f m before he goes down" % [name, pair, m.rise])
			var t := p.worst_turn()
			assert_lt(t.deg, MAX_TURN, "%s %s: %s turns %.0f degrees in frame %d" % [name, pair, t.bone, t.deg, t.frame])
			var s := p.worst_step(PopProbe.POINTS)
			assert_lt(s.m, MAX_STEP, "%s %s: %s goes %.1f cm in frame %d" % [name, pair, s.point, s.m * 100.0, s.frame])
			var j := p.worst_jolt(PopProbe.POINTS)
			assert_lt(j.m, MAX_JOLT, "%s %s: %s jolts by %.1f cm in frame %d" % [name, pair, j.point, j.m * 100.0, j.frame])


func _frame(sc: PopProbe.Scene, k: int, m: Dictionary) -> void:
	_bc.measure(sc.red.visual, sc.blue.visual)
	var both := [sc.red, sc.blue]
	var now: Array = [[], []]
	for i in 2:
		for part: int in [BodyCollision.HEAD, BodyCollision.CHEST, BodyCollision.PELVIS]:
			now[i].append((_bc._bodies[i].a[part] + _bc._bodies[i].b[part]) * 0.5)
	if m.start < 0:
		for i in 2:
			if (both[i] as Fighter).combat.down_state == &"falling":
				m.start = k
				m.who = i
				for n in 3:
					m.first = maxf(m.first, (now[i][n] as Vector3).distance_to(m.last[i][n]))
				m.low = (m.last[i][2] as Vector3).y
	m.last = now
	if m.start < 0:
		return
	if (both[m.who] as Fighter).combat.down_state == &"falling":
		m.rise = maxf(m.rise, (now[m.who][2] as Vector3).y - m.low)
	if k - m.start >= APART and _bc.worst_inter > m.deep:
		m.deep = _bc.worst_inter
		m.what = "%s in frame %d" % [BodyCollision.pair_name(_bc.worst_inter_pair[0], _bc.worst_inter_pair[1]), k]
	for i in 2:
		var b := _bc._bodies[i]
		for part in BodyCollision.N:
			var g := GrappleData.CAGE_INRADIUS - maxf(b.a[part].x, b.b[part].x) - b.r[part]
			if g < m.thru:
				m.thru = g
				m.part = "%s of %s in frame %d" % [BodyCollision.NAMES[part], ["red", "blue"][i], k]


func test_striker_and_wrestler() -> void:
	_check(PAIRS[0])


func test_wrestler_and_bjj() -> void:
	_check(PAIRS[1])


func test_bjj_and_striker() -> void:
	_check(PAIRS[2])
