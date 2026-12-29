extends TestCase
## No body part jumps from one drawn frame to the next, measured in the real simulation with the
## body collision pass (PopProbe, PopScenes; the full table: tools/qa/qa_pops.gd):
##  - an arm bone never flips about its own axis (the glove turned by 180 degrees),
##  - the knee of the spinning back kick stays on its side while the leg folds and comes back,
##  - a fighter who lies on his back stays where he lies while the other follows him down,
##  - the point of the elbow travels evenly into the elbow strike and on, it does not leap,
##  - a strike at a downed fighter that the bell breaks off goes back into the guard without a leap,
##  - the fist of a short punch in the clinch leaves and reaches the grip without a jump.

const PAIRS: Array = [[&"striker", &"wrestler"], [&"wrestler", &"bjj"], [&"bjj", &"striker"]]
## Degrees per frame. Single strikes: the hook to the body is the fastest (60 measured); a flip is
## 120 to 180.
const MAX_TURN := 60.0
const MAX_TURN_STRIKE := 65.0
## Metres per frame. The knee is fastest in the extension into the contact (0.176 measured).
const MAX_KNEE := 0.19
## The elbow strike has eight frames for its way (0.233 measured, 0.363 when it leapt), and how
## much this may change from one frame to the next (0.161 measured, 0.343 before).
const MAX_ELBOW := 0.24
const MAX_ELBOW_JOLT := 0.18
const MAX_LYING := 0.03
## Change of the way from one frame to the next (0.163 measured, up to 0.97 when the strike was just gone).
const MAX_BELL_JOLT := 0.2
const MAX_CLINCH_FIST := 0.12


func _measure(scene: String, pair: Array) -> PopProbe:
	return PopScenes.measure((Engine.get_main_loop() as SceneTree).root, scene, pair[0], pair[1])


func _assert_turn(p: PopProbe, lim: float, scene: String, pair: Array) -> void:
	var w := p.worst_turn()
	assert_lt(w.deg, lim, "%s %s: %s turns %.0f degrees in frame %d (%s)" % [scene, pair, w.bone, w.deg, w.frame, w.tag])


func test_arms_never_flip_in_stance_walk_and_guard() -> void:
	for pair: Array in PAIRS:
		for scene: String in ["idle", "walk", "guard"]:
			_assert_turn(_measure(scene, pair), MAX_TURN, scene, pair)


func test_arms_never_flip_in_strikes_and_combinations() -> void:
	for pair: Array in PAIRS:
		for scene: String in PopScenes.all():
			if scene.begins_with("strike_") or scene.begins_with("combo_"):
				_assert_turn(_measure(scene, pair), MAX_TURN_STRIKE, scene, pair)


func test_spin_kick_knee_does_not_jump() -> void:
	for pair: Array in PAIRS:
		for scene: String in ["strike_spin_kick", "strike_spin_kick_guard"]:
			var w := _measure(scene, pair).worst_step(["knee_l", "knee_r"], 0)
			assert_lt(w.m, MAX_KNEE, "%s %s: %s %.1f cm in frame %d" % [scene, pair, w.point, w.m * 100.0, w.frame])


func test_elbow_strike_does_not_jump() -> void:
	for pair: Array in PAIRS:
		for scene: String in ["strike_elbow", "strike_elbow_guard"]:
			var p := _measure(scene, pair)
			var w := p.worst_step(["elbow_r", "fist_r"], 0)
			assert_lt(w.m, MAX_ELBOW, "%s %s: %s %.1f cm in frame %d" % [scene, pair, w.point, w.m * 100.0, w.frame])
			w = p.worst_jolt(["elbow_r", "fist_r"], 0)
			assert_lt(w.m, MAX_ELBOW_JOLT, "%s %s: %s changes by %.1f cm in frame %d" % [scene, pair, w.point, w.m * 100.0, w.frame])


func test_lying_fighter_stays_put_when_followed_down() -> void:
	for pair: Array in PAIRS:
		for scene: String in ["dive_80_m", "dive_120_l", "dive_120_m", "dive_120_r", "dive_180_m"]:
			# The dive is pressed at 1.5 s; before that he is still falling.
			var w := _measure(scene, pair).worst_step(["pelvis", "head"], 1, 85)
			assert_lt(w.m, MAX_LYING, "%s %s: %s %.1f cm in frame %d" % [scene, pair, w.point, w.m * 100.0, w.frame])


func test_strike_broken_off_by_the_bell_does_not_leap_back() -> void:
	for pair: Array in PAIRS:
		for scene: String in PopScenes.all():
			if not scene.begins_with("bell_"):
				continue
			var p := _measure(scene, pair)
			var w := p.worst_jolt(PopProbe.POINTS, 0, 60)
			assert_lt(w.m, MAX_BELL_JOLT, "%s %s: %s changes by %.1f cm in frame %d" % [scene, pair, w.point, w.m * 100.0, w.frame])


func test_clinch_punch_fist_does_not_jump() -> void:
	for pair: Array in PAIRS:
		for scene: String in ["clinch_control_jab", "clinch_held_jab"]:
			# From the press (1.4 s) until the hand is back.
			var w := _measure(scene, pair).worst_step(["fist_l", "fist_r"], 0 if scene.begins_with("clinch_control") else 1, 84, 125)
			assert_lt(w.m, MAX_CLINCH_FIST, "%s %s: %s %.1f cm in frame %d" % [scene, pair, w.point, w.m * 100.0, w.frame])
