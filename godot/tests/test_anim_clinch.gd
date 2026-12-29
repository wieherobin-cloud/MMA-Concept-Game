extends TestCase
## The clinch in motion (ClinchPoses), measured on both drawn fighters in the real simulation with the
## body collision pass (PopScenes cage_*, grip_*, clinch_*):
##  - the one who is pressed leans on the fence, and no part of either body goes through it,
##  - the hands stay on the partner's body while both move,
##  - out of the fence one turns and the other one is dragged along, the pair does not turn as one block,
##  - in the fight for the grip the hands reach the other grip before the roles change,
##  - the elbow meets the head,
##  - nothing jumps from one frame to the next.

const PAIRS: Array = [[&"striker", &"wrestler"], [&"wrestler", &"bjj"], [&"bjj", &"striker"]]
const ROLES: Array[String] = ["control", "held"]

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


func test_report() -> void:
	var only := OS.get_environment("ONLY_PAIR")
	for pi in PAIRS.size():
		if only != "" and int(only) != pi:
			continue
		var pair: Array = PAIRS[pi]
		for role in ROLES:
			for play in PopScenes.CAGE_PLAYS:
				if OS.get_environment("PLAYS") != "" and not play in OS.get_environment("PLAYS").split(","):
					continue
				var name := "cage_%s_%s" % [role, play]
				var m := {back = [INF, -INF], shift = [0.0, 0.0], thru = [INF, 0, 0, 0], hands = [0.0, 0, 0]}
				_play(name, pair, func(sc: PopProbe.Scene, k: int, r: BodyCollision.Body, b: BodyCollision.Body) -> void:
					if sc.red.combat.g_state != &"clinch":
						return
					for w: BodyCollision.Body in [r, b]:
						for part in BodyCollision.N:
							var g := _gap(w, part)
							if g < m.thru[0]:
								m.thru = [g, k, part, 0 if w == r else 1]
					if k > 80 and k < 132:
						var g := minf(_gap(b, BodyCollision.CHEST), _gap(b, BodyCollision.PELVIS))
						m.back = [minf(m.back[0], g), maxf(m.back[1], g)]
						for i in 2:
							for s in 2:
								var d := _reach([r, b][i], s, [b, r][i])
								if d > m.hands[0]:
									m.hands = [d, k, i * 2 + s])
				print("%-26s %-9s back %.3f..%.3f  through %.3f #%d %s %d  hands %.3f #%d %d" % [name, pair[0], m.back[0], m.back[1], m.thru[0], m.thru[1], BodyCollision.NAMES[m.thru[2]], m.thru[3], m.hands[0], m.hands[1], m.hands[2]])
