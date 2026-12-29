extends TestCase
## Striking the one who falls or lies on the mat (FollowUpSystem, docs/nachsetzen.md): every strike key
## against every way he can lie, the dive with a punch, cover and upkick, the ends of the fight.

const DT := 1.0 / 60.0
## name: fall kind, zone of the hit that dropped him
const FALLS := {
	"back": [&"back", &"head"], "side": [&"front", &"body"], "knee": [&"front", &"head"], "fours": [&"front", &"legs"],
}
const PUNCHES: Array[StringName] = [&"jab", &"cross", &"lead_hook", &"rear_hook", &"uppercut", &"elbow"]
const KICKS: Array[StringName] = [&"leg_kick", &"body_kick", &"head_kick", &"front_kick", &"spin_kick"]


class Duel:
	var a := TestCombatant.new()
	var b := TestCombatant.new()
	var sys := CombatSystem.new()
	var events: Array[CombatEvent] = []

	func step() -> void:
		sys.pre_step(DT, a, b)
		sys.post_step(DT, a, b)
		for c: TestCombatant in [a, b]:
			c.commands.strike = &""
			c.commands.grapple = &""
		for e in sys.events:
			events.append(CombatEvent.new().copy_from(e))

	func run(seconds: float) -> void:
		for i in int(round(seconds / DT)):
			step()

	func of(type: StringName) -> Array[CombatEvent]:
		return events.filter(func(e: CombatEvent) -> bool: return e.type == type)


## Red in front of blue, who goes down for `lasts` s.
func _down(fall: String, d := 1.05, lasts := 5.0) -> Duel:
	var f := Duel.new()
	f.sys.reset(f.a, f.b, 1)
	f.a.movement.reset(0.0, 0.0, 0.0)
	f.b.movement.reset(0.0, d, PI)
	var s := f.b.combat
	s.last_hit_zone = FALLS[fall][1]
	DamageSystem._knock_down(s, FALLS[fall][0], lasts, 1.0, false)
	return f


func _dist(f: Duel) -> float:
	return Vector2(f.a.movement.x - f.b.movement.x, f.a.movement.z - f.b.movement.z).length()


func test_every_strike_reaches_him_however_he_lies() -> void:
	for fall: String in FALLS:
		for key: StringName in PUNCHES + KICKS:
			var f := _down(fall)
			f.run(1.3)
			f.a.commands.strike = key
			f.run(0.9)
			var hits: Array[CombatEvent] = f.of(&"hit")
			assert_eq(hits.size(), 1, "%s %s" % [fall, key])
			if hits.is_empty():
				continue
			assert_true(FollowUpData.MOVES.has(hits[0].strike), "%s %s: %s" % [fall, key, hits[0].strike])
			assert_eq(hits[0].zone == &"head", key in PUNCHES, "%s %s zone %s" % [fall, key, hits[0].zone])
			assert_eq(f.b.combat.down_state, &"down", "stays down")


func test_every_punch_catches_him_on_the_way_down() -> void:
	for fall: String in FALLS:
		for key: StringName in PUNCHES:
			var f := _down(fall)
			f.run(0.05)
			f.a.commands.strike = key
			while f.b.combat.down_state == &"falling" and f.events.is_empty():
				f.step()
			assert_eq(f.of(&"hit").size(), 1, "%s %s catches him falling" % [fall, key])


func test_the_combination_goes_on_after_the_shot_that_dropped_him() -> void:
	var f := Duel.new()
	f.sys.reset(f.a, f.b, 1)
	f.a.movement.reset(0.0, 0.0, 0.0)
	f.b.movement.reset(0.0, 1.0, PI)
	f.b.combat.daze = 60.0
	f.a.commands.strike = &"cross"
	f.run(0.2)
	f.a.commands.strike = &"lead_hook"
	f.run(0.8)
	assert_eq(f.of(&"knockdown").size(), 1)
	var hits: Array[CombatEvent] = f.of(&"hit")
	assert_eq(hits.size(), 2)
	if hits.size() == 2:
		assert_eq(hits[1].strike, &"fu_hook")


func test_no_foot_goes_to_the_head_and_no_elbow_onto_the_neck() -> void:
	for lie: StringName in [&"back", &"side", &"knees"]:
		for key: StringName in KICKS:
			assert_eq(FollowUpData.map(key, lie, 0.2), &"fu_kick")
	assert_eq(FollowUpData.map(&"elbow", &"knees", 0.7), &"fu_hook")
	assert_eq(FollowUpData.map(&"elbow", &"back", 0.15), &"fu_elbow")


func test_stance_fits_the_way_he_lies() -> void:
	var f := _down("back")
	f.run(1.2)
	f.a.commands.strike = &"cross"
	f.run(0.1)
	assert_eq(f.a.combat.fu_stance, &"astride", "from his feet: over him")
	for fall: String in ["side", "knee", "fours"]:
		f = _down(fall)
		f.run(1.2)
		f.a.commands.strike = &"cross"
		f.run(0.1)
		assert_eq(f.a.combat.fu_stance, &"over", fall)


func test_he_gets_off_him_before_he_is_up() -> void:
	for fall: String in FALLS:
		var f := _down(fall, 1.05, 2.0)
		f.run(1.2)
		f.a.commands.strike = &"cross"
		f.run(3.5)
		assert_eq(f.b.combat.down_state, &"", "up again")
		assert_eq(f.a.combat.fu_stance, &"")
		assert_gt(_dist(f), 0.68, "%s: they do not stand inside each other" % fall)


func test_nobody_is_pushed_about_on_the_mat() -> void:
	for fall: String in FALLS:
		var f := _down(fall)
		f.run(1.0)
		var at := Vector2(f.b.movement.x, f.b.movement.z)
		for key: StringName in [&"cross", &"lead_hook", &"elbow", &"body_kick"]:
			f.a.commands.strike = key
			f.run(0.6)
		assert_lt(at.distance_to(Vector2(f.b.movement.x, f.b.movement.z)), 0.001, fall)


func test_too_far_away_nothing_happens() -> void:
	var f := _down("back", 3.4)
	f.run(1.2)
	f.a.commands.strike = &"cross"
	f.run(0.7)
	assert_eq(f.events.size(), 0)
	assert_eq(f.a.combat.fu_stance, &"")


func test_at_the_fence_he_stays_inside() -> void:
	for fall: String in FALLS:
		var f := _down(fall)
		f.a.movement.reset(3.2, 0.0, PI / 2.0)
		f.b.movement.reset(4.2, 0.0, -PI / 2.0)
		f.run(1.2)
		for key: StringName in [&"cross", &"rear_hook", &"body_kick"]:
			f.a.commands.strike = key
			f.run(0.7)
			assert_lt(f.a.movement.x, GrappleData.CAGE_INRADIUS - 0.25, "%s %s" % [fall, key])


func test_cover_takes_most_of_it_and_costs_time() -> void:
	var open := _down("back")
	var shut := _down("back")
	for f: Duel in [open, shut]:
		f.b.commands.block = f == shut
		f.run(1.2)
		f.a.commands.strike = &"cross"
		f.run(0.75)
	assert_eq(shut.of(&"hit").size(), 0)
	assert_eq(shut.of(&"blocked").size(), 1)
	assert_lt(100.0 - shut.b.health.head, (100.0 - open.b.health.head) * 0.5)
	assert_gt(shut.b.combat.down_duration, open.b.combat.down_duration)
	shut.run(3.0)
	assert_lt(shut.b.combat.down_duration, 5.0 + FollowUpData.COVER_MAX + 0.01, "not for ever")


func test_upkick_sends_back_the_one_who_steps_in() -> void:
	var f := _down("back")
	f.run(1.2)
	f.b.commands.strike = &"body_kick"
	f.run(0.06)
	f.a.commands.strike = &"cross"
	f.run(0.5)
	var hits: Array[CombatEvent] = f.of(&"hit")
	assert_eq(hits.size(), 1)
	if hits.size() == 1:
		assert_eq(hits[0].strike, &"fu_upkick")
		assert_eq(hits[0].attacker, 1)
	assert_eq(f.a.combat.fu_strike, &"", "his strike is gone")
	assert_gt(_dist(f), 0.9)


func test_no_upkick_at_the_one_astride_or_from_the_knees() -> void:
	var f := _down("back")
	f.run(1.2)
	f.a.commands.strike = &"cross"
	f.run(0.45)
	f.b.commands.strike = &"body_kick"
	f.run(0.1)
	assert_eq(f.b.combat.fu_strike, &"")
	f = _down("fours")
	f.run(1.2)
	f.b.commands.strike = &"body_kick"
	f.run(0.1)
	assert_eq(f.b.combat.fu_strike, &"")


func test_diving_punch_lands_and_leads_to_the_ground() -> void:
	var lands := {"back": &"guard", "side": &"side_control", "knee": &"guard", "fours": &"guard"}
	for fall: String in FALLS:
		for wait: float in [0.4, 1.2]:
			var f := _down(fall)
			f.run(wait)
			f.a.commands.strike = &"superman"
			f.run(1.2)
			var hits: Array[CombatEvent] = f.of(&"hit")
			assert_eq(hits.size(), 1, "%s after %.1f s" % [fall, wait])
			if hits.size() == 1:
				assert_eq(hits[0].strike, &"fu_dive")
				assert_eq(hits[0].zone, &"head")
			if wait > 1.0:
				assert_eq(f.sys.grapple.state, lands[fall], fall)
			assert_true(f.sys.grapple.on_ground())
			assert_eq(f.b.combat.down_state, &"")


func test_plain_dive_while_he_falls_and_onto_his_back() -> void:
	var f := _down("back")
	f.run(0.4)
	f.a.commands.grapple = &"advance"
	f.run(1.0)
	assert_eq(f.sys.grapple.state, &"side_control")
	assert_eq(f.of(&"hit").size(), 0)
	# From behind one on his hands and knees.
	f = _down("fours")
	f.run(1.2)
	f.a.movement.reset(0.0, 2.0, PI)
	f.a.commands.grapple = &"advance"
	f.run(1.0)
	assert_eq(f.sys.grapple.state, &"back")


func test_no_dive_out_of_the_middle_of_a_strike() -> void:
	var f := _down("back")
	f.run(1.2)
	f.a.commands.strike = &"cross"
	f.run(0.08)
	f.a.commands.grapple = &"advance"
	f.step()
	assert_eq(f.sys.grapple.state, &"")


func test_the_end_by_knockout_and_by_the_referee() -> void:
	for dive: bool in [false, true]:
		for fall: String in FALLS:
			var f := _down(fall)
			f.run(1.2)
			f.b.health.head = 1.0
			f.a.commands.strike = &"superman" if dive else &"rear_hook"
			f.run(1.2)
			assert_true(f.sys.fight_over, "%s dive %s" % [fall, dive])
			assert_eq(f.sys.winner, 0)
			assert_eq(f.sys.method, &"ko")
			assert_true(f.a.combat.won and f.b.combat.ko)
			var n := f.of(&"hit").size()
			f.a.commands.strike = &"cross"
			f.run(1.0)
			assert_eq(f.of(&"hit").size(), n, "nothing after the end")
	# Helpless and uncovered: the referee steps in.
	var g := _down("back")
	g.b.combat.daze = DamageSystem.KNOCKDOWN * DamageSystem.chin(g.b.combat, 100.0) + 1.0
	g.b.combat.daze_delay = 60.0
	g.run(1.0)
	for i in 5:
		g.a.commands.strike = &"cross"
		g.run(0.5)
	assert_eq(g.sys.method, &"tko")
	assert_eq(g.of(&"hit").size(), DamageSystem.GROUND_TKO_HITS)


func test_every_further_hit_is_worth_less() -> void:
	var f := _down("back", 1.05, 9.0)
	f.run(1.2)
	for i in 6:
		f.a.combat.stamina = 100.0
		f.a.commands.strike = &"cross"
		f.run(0.6)
	var hits: Array[CombatEvent] = f.of(&"hit")
	assert_gt(hits.size(), 4)
	for i in range(1, hits.size()):
		assert_lt(hits[i].damage, hits[i - 1].damage + 0.001)
	assert_gt(hits[-1].damage, hits[0].damage * FollowUpData.SERIES_MIN * 0.95)


func test_same_seed_same_fight() -> void:
	var logs: Array[String] = []
	for n in 2:
		var duel := AIDuel.new(&"striker", 2, &"bjj", 2, 3)
		duel.a.movement.reset(-0.55, 0.0, PI / 2.0)
		duel.b.movement.reset(0.55, 0.0, -PI / 2.0)
		DamageSystem._knock_down(duel.b.combat, &"back", 4.0, 1.0, true)
		var text := ""
		for i in 600:
			duel.step()
			for e: CombatEvent in duel.combat.events:
				text += "%d %s %s %.4f;" % [i, e.type, e.strike, e.damage]
		logs.append(text)
	assert_eq(logs[0], logs[1])
	assert_true(logs[0].contains("fu_"), "the AI goes after him")


func test_ai_covers_up_on_the_mat() -> void:
	var covered := 0
	for seed in 12:
		var duel := AIDuel.new(&"striker", 2, &"wrestler", 2, seed)
		duel.a.movement.reset(-0.55, 0.0, PI / 2.0)
		duel.b.movement.reset(0.55, 0.0, -PI / 2.0)
		DamageSystem._knock_down(duel.b.combat, &"back", 3.0, 1.0, false)
		for i in 240:
			duel.step()
			if duel.b.combat.down_state == &"down" and duel.b.combat.guard > 0.5:
				covered += 1
				break
	assert_gt(covered, 1)


# --- the picture ---------------------------------------------------------------------

## How far (m) the hand, elbow or foot is off the skin of the target when each strike counts.
func _contacts(root: Node, scene: String, red: StringName, blue: StringName) -> PackedFloat64Array:
	var gaps := PackedFloat64Array()
	var was := [false]
	PopScenes.measure(root, scene, red, blue, func(sc: PopProbe.Scene, _k: int) -> void:
		var s := sc.red.combat
		if s.fu_landed and not was[0]:
			var v := sc.red.visual
			var xf := sc.red.transform * v.transform * v.model.transform
			var o := sc.blue.visual
			var body := PackedVector3Array()
			o.rig.body_points(body)
			var oxf := sc.blue.transform * o.transform * o.model.transform
			for k in body.size():
				body[k] = oxf * body[k]
			var part: Vector3 = v.rig.fist_pos[s.fu_side]
			if s.fu_strike == &"fu_elbow":
				part = v.rig.elbow_pos[s.fu_side]
			elif s.fu_strike == &"fu_kick":
				part = v.rig.ankle_pos[s.fu_side]
			var r := FollowPoses.AT_HEAD if s.fu_zone == &"head" else (FollowPoses.AT_BODY if s.fu_zone == &"body" else FollowPoses.AT_LEG)
			gaps.append(maxf(0.0, (xf * part).distance_to(FollowUpSystem.target_point(body, s.fu_zone)) - r))
			if OS.has_environment("GAPS"):
				print("gap %s %s %.3f" % [scene, s.fu_strike, gaps[-1]])
		was[0] = s.fu_landed)
	return gaps


## In the drawn fight the fist (elbow, foot) is on him when it counts, and nothing jumps.
func test_drawn_hand_is_on_the_target_at_the_contact() -> void:
	var root := (Engine.get_main_loop() as SceneTree).root
	for fall: String in ["back", "body", "knee", "fours"]:
		for keys: String in ["cross_lead_hook", "rear_hook_uppercut", "elbow", "body_kick"]:
			for start: String in ["fu", "fall"]:
				var scene := "%s_%s_%s" % [start, fall, keys]
				var p := _contacts(root, scene, &"striker", &"wrestler")
				assert_gt(p.size(), 0, scene + " lands")
				for gap: float in p:
					assert_lt(gap, 0.09 if keys == "body_kick" else 0.04, "%s: %.1f cm beside the target" % [scene, gap * 100.0])


## Change of the way per frame (m): the head of the one who is struck, the knee of a kick.
const MAX_JOLT := 0.11
const MAX_JOLT_KNEE := 0.19


func test_nothing_jumps_from_frame_to_frame() -> void:
	var root := (Engine.get_main_loop() as SceneTree).root
	for scene: String in PopScenes.all():
		var dive := scene in ["dive_back", "dive_body", "dive_knee", "dive_fours", "dive_ko"] or scene.begins_with("divefall_")
		if not (scene.begins_with("fu_") or scene.begins_with("fall_") or dive):
			continue
		var p := PopScenes.measure(root, scene, &"striker", &"wrestler")
		var w := p.worst_jolt(["pelvis", "head"])
		assert_lt(w.m, MAX_JOLT, "%s: %s %.1f cm in frame %d" % [scene, w.point, w.m * 100.0, w.frame])
		var h := p.worst_jolt(["knee_l", "knee_r"])
		assert_lt(h.m, MAX_JOLT_KNEE, "%s: %s %.1f cm in frame %d" % [scene, h.point, h.m * 100.0, h.frame])
