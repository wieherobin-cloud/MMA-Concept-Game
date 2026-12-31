extends TestCase
## Submissions from side control, mount and the guard: rules (GrappleSystem) and the picture of both
## fighters from the simulation (SubmissionPoses).

const GL := preload("res://tests/test_anim_grapple_look.gd")
const DT := 1.0 / 60.0
const STATES: Array[StringName] = [&"side_control", &"mount", &"guard"]
const PAIRS := [[&"bjj", &"bjj"], [&"wrestler", &"striker"], [&"bjj", &"wrestler"]]
## Most a joint may move in one frame (m), as in the technique tests.
const FLOW_MAX := 0.12
## Deepest the bodies may press into each other while the hold is on (m). The capsules are fuller than
## the arms: the older holds measure up to 0.11 (closed guard) and 0.09 (rear-naked choke) the same way.
const PRESS_MAX := 0.075


class Manual extends HurtScenarios:
	func _script(_r: Fighter, _b: Fighter) -> void:
		pass


var _open: Array[Manual] = []


func after_each() -> void:
	for f in _open:
		f.finish()
	_open.clear()


## Red on top in `st`, half a second after the position began. Every roll succeeds.
func _fight(st: StringName, red := &"bjj", blue := &"bjj") -> Manual:
	var f := Manual.new()
	_open.append(f)
	f.start((Engine.get_main_loop() as SceneTree).root, red, blue, &"manual", false)
	f.combat.grapple.force_roll = 0.0
	f.combat.grapple.debug_enter(st, 0, f.red, f.blue)
	for i in 30:
		f.step()
	return f


static func _who(f: HurtScenarios, i: int) -> Fighter:
	return f.red if i == 0 else f.blue


## The fighter whose submission it is presses for it; runs until the reach is over.
static func _reach(f: Manual) -> int:
	var by := f.combat.grapple.choker()
	_who(f, by).commands.grapple = &"takedown" if by == 0 else &"advance"
	f.step()
	while f.combat.grapple.action_of(by) == &"choke_sink" and not f.combat.grapple.choke_active \
			and f.combat.grapple.recover_of(by) <= 0.0:
		f.step()
	return by


static func _event(f: Manual, type: StringName) -> CombatEvent:
	for e in f.combat.events:
		if e.type == type:
			return e
	return null


func test_every_position_has_its_submission() -> void:
	for st in STATES + ([&"back"] as Array[StringName]):
		var f := _fight(st)
		var g := f.combat.grapple
		var by := 1 if st == &"guard" else 0
		assert_eq(g.choker(), by, "%s: who applies it" % st)
		_reach(f)
		assert_true(g.choke_active, "%s: locked" % st)
		assert_eq(g.sub, GrappleData.SUBS[st].id)
		var steps := 0
		while not f.combat.fight_over and steps < 1200:
			f.step()
			steps += 1
		assert_true(f.combat.fight_over, "%s: tap" % st)
		assert_eq(f.combat.method, &"submission")
		assert_eq(f.combat.winner, by)
		assert_eq(_event(f, &"submission").strike, GrappleData.SUBS[st].id)
		assert_false(_who(f, 1 - by).combat.ko)


func test_no_submission_where_there_is_none() -> void:
	var f := _fight(&"half_guard")
	f.red.commands.grapple = &"takedown"
	f.step()
	assert_eq(f.combat.grapple.action_of(0), &"")
	assert_eq(f.combat.grapple.choker(), -1)
	f = _fight(&"mount")
	f.blue.commands.grapple = &"advance"
	f.step()
	assert_eq(f.combat.grapple.action_of(1), &"escape", "the bottom of the mount only gets out")


func test_hammering_the_escape_does_not_start_a_guillotine() -> void:
	var f := _fight(&"side_control")
	for i in 90:
		if i % 6 == 0 and f.combat.grapple.state == &"side_control":
			f.blue.commands.grapple = &"advance"
		f.step()
	assert_eq(f.combat.grapple.state, &"guard")
	assert_eq(f.combat.grapple.action_of(1), &"")


func test_hand_fighting_breaks_it_and_costs_the_attacker() -> void:
	for st in STATES:
		var f := _fight(st, &"striker" if st != &"guard" else &"bjj", &"bjj" if st != &"guard" else &"striker")
		var g := f.combat.grapple
		var by := _reach(f)
		var other := _who(f, 1 - by)
		assert_true(g.choke_active)
		other.commands.block = true
		var steps := 0
		while g.choke_active and steps < 600:
			if steps % 6 == 0:
				other.commands.grapple = &"advance"
			f.step()
			steps += 1
		assert_false(g.choke_active, "%s: broken" % st)
		assert_false(f.combat.fight_over)
		assert_eq(g.state, st, "the position stays")
		assert_gt(g.recover_of(by), 0.3, "%s: the attacker is off balance" % st)


func test_missed_reach_leaves_him_off_balance() -> void:
	for st in STATES:
		var f := _fight(st)
		f.combat.grapple.force_roll = 0.99
		var by := _reach(f)
		assert_false(f.combat.grapple.choke_active)
		assert_gt(f.combat.grapple.recover_of(by), 0.3)
		assert_eq(_event(f, &"held").strike, &"submission")


func test_guard_against_the_reach_lowers_the_chance() -> void:
	var f := _fight(&"mount")
	_reach(f)
	var open_chance := f.combat.grapple.last_chance
	f = _fight(&"mount")
	f.blue.commands.block = true
	_reach(f)
	assert_near(open_chance - f.combat.grapple.last_chance, GrappleData.SINK_BLOCK_PENALTY, 1e-6)


func test_winner_from_the_guard_gets_up_and_the_loser_stays_on_his_knees() -> void:
	var f := _fight(&"guard")
	_reach(f)
	while not f.combat.fight_over:
		f.step()
	var at := Vector2(f.red.movement.x, f.red.movement.z)
	for i in 240:
		f.step()
	assert_near(Vector2(f.red.movement.x, f.red.movement.z).distance_to(at), 0.0, 1e-3)
	assert_gt(Vector2(f.blue.movement.x, f.blue.movement.z).distance_to(at), 0.8)
	assert_eq(f.blue.combat.g_state, &"")
	var hw := GL.bone_w(f.blue.visual, f.blue.visual.rig.b_head).origin.y
	var hl := GL.bone_w(f.red.visual, f.red.visual.rig.b_head).origin.y
	assert_gt(hw, 1.4, "the winner stands")
	assert_gt(hl, 0.5, "the loser is not lying down")
	assert_lt(hl, 1.1, "the loser kneels")


## From the reach over the squeeze and the tap until both have let go, also with the other one
## fighting it: no joint jumps, no body inside the other, the holding arm on the neck / wrist.
func test_picture_side_control() -> void:
	_pictures(&"side_control")


func test_picture_mount() -> void:
	_pictures(&"mount")


func test_picture_guard() -> void:
	_pictures(&"guard")


func _pictures(st: StringName) -> void:
	for pair: Array in PAIRS:
		for fights: bool in [false, true]:
			_picture(st, pair, fights)


func _picture(st: StringName, pair: Array, fights: bool) -> void:
	var f := _fight(st, pair[0], pair[1])
	var by := f.combat.grapple.choker()
	var n := "%s %s-%s%s" % [st, pair[0], pair[1], " defended" if fights else ""]
	_who(f, by).commands.grapple = &"takedown" if by == 0 else &"advance"
	look(self, f, by, n, fights, func() -> float: return _hold_gap(st, _who(f, by).visual, _who(f, 1 - by).visual))


## Runs a submission that has just been asked for, up to a while after it has let go, and checks the
## picture of every frame. `hold_gap`: how far the holding limb is from what it holds.
static func look(t: TestCase, f: HurtScenarios, by: int, n: String, fights: bool, hold_gap: Callable, let_go := 80) -> void:
	var g := f.combat.grapple
	var vs: Array[FighterVisual] = [f.red.visual, f.blue.visual]
	var last: Array = [PackedVector3Array(), PackedVector3Array()]
	var flow := 0.0
	var flow_at := ""
	var deep := 0.0
	var deep_at := ""
	var gap := 0.0
	var gap_at := ""
	var way := 0.0
	var way_at := ""
	var bc := BodyCollision.new()
	var locked := false
	var after := 0
	var steps := 0
	while after < let_go and steps < 1500:
		steps += 1
		if fights and g.choke_active and steps % 14 == 0 and g.choke > 0.3:
			_who(f, 1 - by).commands.grapple = &"advance"
		f.step()
		locked = locked or g.choke_active
		if f.combat.fight_over or (locked and not g.choke_active):
			after += 1
		for i in 2:
			var bones := GL.flow_bones(vs[i])
			var now := PackedVector3Array()
			# (bone_w is in the fighter's own frame; the nodes move apart when they get up.)
			var node := _who(f, i).transform
			for k in bones.size():
				now.append(node * GL.bone_w(vs[i], bones[k]).origin)
				if not last[i].is_empty() and now[k].distance_to(last[i][k]) > flow:
					flow = now[k].distance_to(last[i][k])
					flow_at = "%s step %d %s" % ["red" if i == 0 else "blue", steps, vs[i].skeleton.get_bone_name(bones[k])]
			last[i] = now
		bc.measure(vs[0], vs[1])
		if g.choke_active and g.action_time_of(by) > 0.4:
			if bc.worst_inter > deep:
				deep = bc.worst_inter
				deep_at = "%d %s" % [steps, BodyCollision.pair_name(bc.worst_inter_pair[0], bc.worst_inter_pair[1])]
			var h: float = hold_gap.call()
			if h > gap:
				gap = h
				gap_at = "%d choke %.2f" % [steps, g.choke]
		elif bc.worst_inter > way:
			way = bc.worst_inter
			way_at = "%d %s" % [steps, BodyCollision.pair_name(bc.worst_inter_pair[0], bc.worst_inter_pair[1])]
	t.assert_true(locked, "%s: locked" % n)
	t.assert_true(fights or f.combat.fight_over, "%s: ends with a tap" % n)
	print("    %-34s flow %.3f (%s)  press %.3f (step %s)  hold gap %.3f (%s)  way %.3f (%s)" % [n, flow, flow_at, deep, deep_at,
			gap, gap_at, way, way_at])
	t.assert_lt(flow, FLOW_MAX, "%s: jump %s" % [n, flow_at])
	t.assert_lt(deep, PRESS_MAX, "%s: inside each other" % n)
	t.assert_lt(gap, 0.03, "%s: the hold is off the body" % n)


## The duel gets quicker with the time, for both sides alike; nobody taps before he could react.
func test_decided_in_four_to_eight_seconds() -> void:
	assert_eq(GrappleSystem.sub_pace(0.0), 1.0)
	assert_eq(GrappleSystem.sub_pace(GrappleData.SUB_PACE_HOLD), 1.0)
	assert_gt(GrappleSystem.sub_pace(4.0), GrappleSystem.sub_pace(2.0))
	assert_eq(GrappleSystem.sub_pace(60.0), GrappleData.SUB_PACE_MAX)
	for st in STATES:
		for fights: bool in [false, true]:
			var f := _fight(st)
			var g := f.combat.grapple
			var by := _reach(f)
			assert_true(g.choke_active, "%s: locked" % st)
			var n := 0
			while g.choke_active and not f.combat.fight_over and n < 1200:
				if fights:
					# Holds block and presses about once a second.
					_who(f, 1 - by).commands.block = true
					if n % 60 == 30:
						_who(f, 1 - by).commands.grapple = &"advance"
				f.step()
				n += 1
			var t := n * DT
			print("    %-14s %s: tap after %.1f s" % [st, "defended" if fights else "undefended", t])
			assert_eq(f.combat.grapple.tapped, 1 - by, "%s: taps" % st)
			assert_gt(t, 2.5, "%s: time to react" % st)
			assert_lt(t, 8.0, "%s: does not drag on" % st)


## Distance of the holding arm from what it holds (0 = touching).
static func _hold_gap(st: StringName, v: FighterVisual, o: FighterVisual) -> float:
	match st:
		&"side_control":
			return GL.grip_gap(v, 1, o, &"fore_r")
		&"mount":
			return GL.fore_gap(v, 0, o, &"neck")
	return GL.fore_gap(v, 1, o, &"neck")
