extends TestCase
## The submissions that leave the position they start from (armbar, triangle, ankle lock) and the
## standing guillotine: rules (GrappleSystem) and the picture of both fighters from the simulation.

const GL := preload("res://tests/test_anim_grapple_look.gd")
const Subs := preload("res://tests/test_submissions.gd")
const IDS: Array[StringName] = [&"armbar", &"triangle", &"ankle_lock"]
const PAIRS := [[&"bjj", &"bjj"], [&"wrestler", &"striker"], [&"bjj", &"wrestler"]]


class Manual extends HurtScenarios:
	func _script(_r: Fighter, _b: Fighter) -> void:
		pass


var _open: Array[Manual] = []


func after_each() -> void:
	for f in _open:
		f.finish()
	_open.clear()


## Red on top in the position of submission `id`, half a second after it began. Every roll succeeds.
func _fight(id: StringName, red := &"bjj", blue := &"bjj") -> Manual:
	var f := _standing(red, blue)
	f.combat.grapple.debug_enter(GrappleData.sub_state(id), 0, f.red, f.blue)
	for i in 30:
		f.step()
	return f


func _standing(red := &"bjj", blue := &"bjj", dist := 0.95) -> Manual:
	var f := Manual.new()
	_open.append(f)
	f.start((Engine.get_main_loop() as SceneTree).root, red, blue, &"manual", false)
	f.red.movement.reset(-dist / 2.0, 0.0, PI / 2.0)
	f.blue.movement.reset(dist / 2.0, 0.0, -PI / 2.0)
	f.combat.grapple.force_roll = 0.0
	for i in 20:
		f.step()
	return f


static func _who(f: Manual, i: int) -> Fighter:
	return f.red if i == 0 else f.blue


## Presses for `id`; returns who does.
static func _press(f: Manual, id: StringName) -> int:
	var d: Dictionary = GrappleData.MORE_SUBS[id]
	var by := 0 if d.role == &"top" else 1
	_who(f, by).commands.grapple = &"takedown" if by == 0 else &"advance"
	_who(f, by).commands.grapple_dir = d.side
	return by


static func _reach(f: Manual, id: StringName) -> int:
	var by := _press(f, id)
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


## Blue shoots, red answers with the arm round the neck: as he comes in, or after the own sprawl.
static func _neck(f: Manual, sprawl: bool, wait := 8) -> void:
	f.blue.commands.grapple = &"takedown"
	for i in wait:
		f.step()
	if sprawl:
		f.combat.grapple.force_roll = 0.99  # the shot fails
		f.red.commands.grapple = &"takedown"
		f.step()
		var n := 0
		while f.combat.grapple.action_of(1) != &"stuffed" and n < 60:
			f.step()
			n += 1
		for i in 8:
			f.step()
		f.combat.grapple.force_roll = 0.0
	f.red.commands.grapple = &"advance"


func test_locked_by_direction_and_ends_with_a_tap() -> void:
	for id in IDS:
		var f := _fight(id)
		var g := f.combat.grapple
		var by := _reach(f, id)
		assert_true(g.choke_active, "%s: locked" % id)
		assert_eq(g.sub, id)
		assert_eq(g.choker(), by)
		assert_eq(_who(f, by).combat.g_sub, id)
		assert_true(_who(f, by).combat.g_sub_mine)
		assert_false(_who(f, 1 - by).combat.g_sub_mine)
		var steps := 0
		while not f.combat.fight_over and steps < 1500:
			f.step()
			steps += 1
		assert_true(f.combat.fight_over, "%s: tap" % id)
		assert_eq(f.combat.method, &"submission")
		assert_eq(f.combat.winner, by)
		assert_eq(_event(f, &"submission").strike, id)


func test_other_directions_keep_the_first_submission() -> void:
	for id: StringName in [&"armbar", &"triangle"]:
		for dir: StringName in [&"", GrappleData.LEFT]:
			var f := _fight(id)
			var by := _press(f, id)
			_who(f, by).commands.grapple_dir = dir
			f.step()
			assert_eq(_who(f, by).combat.g_sub, GrappleData.SUBS[GrappleData.sub_state(id)].id)


func test_defence_breaks_it_and_costs_the_attacker() -> void:
	for id in IDS:
		var weak: bool = GrappleData.MORE_SUBS[id].role == &"top"
		var f := _fight(id, &"striker" if weak else &"bjj", &"bjj" if weak else &"striker")
		var g := f.combat.grapple
		var by := _reach(f, id)
		assert_true(g.choke_active)
		var other := _who(f, 1 - by)
		other.commands.block = true
		var steps := 0
		while g.choke_active and steps < 600:
			if steps % 6 == 0:
				other.commands.grapple = &"advance"
			f.step()
			steps += 1
		assert_false(g.choke_active, "%s: broken" % id)
		assert_false(f.combat.fight_over, "%s: no tap" % id)
		assert_eq(g.state, GrappleData.sub_state(id), "the position stays")
		assert_gt(g.recover_of(by), 0.3, "%s: the attacker is off balance" % id)


func test_missed_reach_leaves_him_off_balance() -> void:
	for id in IDS:
		var f := _fight(id)
		f.combat.grapple.force_roll = 0.99
		var by := _reach(f, id)
		assert_false(f.combat.grapple.choke_active)
		assert_gt(f.combat.grapple.recover_of(by), 0.3)
		assert_eq(_event(f, &"held").strike, &"submission")


## Both reach for the other in the guard: the first one that is on wins, the other reach is lost.
func test_two_reaches_at_once() -> void:
	var f := _fight(&"triangle")
	var g := f.combat.grapple
	_press(f, &"triangle")
	f.step()
	_press(f, &"ankle_lock")
	var n := 0
	while not g.choke_active and n < 300:
		f.step()
		n += 1
	assert_true(g.choke_active)
	assert_eq(g.sub_by, g.choker())
	assert_eq(g.action_of(1 - g.sub_by), &"")
	assert_eq(_who(f, 1 - g.sub_by).combat.g_sub, g.sub)


func test_standing_guillotine_against_the_shot() -> void:
	for sprawl: bool in [false, true]:
		var f := _standing()
		var g := f.combat.grapple
		_neck(f, sprawl)
		f.step()
		assert_eq(g.state, &"takedown", "goes down at once (sprawl %s)" % sprawl)
		assert_eq(g.top, 1, "the shooter lands on top")
		assert_true(_event(f, &"neck") != null)
		var n := 0
		while g.state == &"takedown" and n < 200:
			f.step()
			n += 1
		assert_eq(g.state, &"guard")
		assert_true(g.choke_active, "comes down with the lock on")
		assert_eq(g.sub, &"guillotine")
		assert_eq(g.choker(), 0)


func test_missed_neck_lets_the_shot_through() -> void:
	var f := _standing()
	var g := f.combat.grapple
	f.blue.commands.grapple = &"takedown"
	for i in 8:
		f.step()
	g.force_roll = 0.99
	f.red.commands.grapple = &"advance"
	f.step()
	assert_eq(g.action_of(0), &"whiff")
	g.force_roll = 0.0
	for i in 40:
		f.step()
	assert_true(g.state == &"takedown" or g.state == &"guard", "the shot goes on")
	assert_false(g.choke_active)


func test_no_neck_without_a_shot() -> void:
	var f := _standing()
	f.red.commands.grapple = &"advance"
	f.step()
	assert_eq(f.combat.grapple.state, &"")
	assert_eq(f.combat.grapple.action_of(0), &"")


func test_hints_name_the_new_chances() -> void:
	var f := _fight(&"armbar")
	assert_eq(GrappleHints.hint(f.red.combat, f.blue.combat, false), &"top_mount")
	f = _fight(&"triangle")
	assert_eq(GrappleHints.hint(f.blue.combat, f.red.combat, false), &"guard")
	assert_eq(GrappleHints.hint(f.red.combat, f.blue.combat, false), &"top_sub", "ankle lock")
	f = _standing()
	f.combat.grapple.force_roll = 0.99
	f.blue.commands.grapple = &"takedown"
	for i in 8:
		f.step()
	f.red.commands.grapple = &"takedown"
	var seen := false
	for i in 60:
		f.step()
		if f.combat.grapple.action_of(1) == &"stuffed":
			seen = seen or GrappleHints.hint(f.red.combat, f.blue.combat, false) == &"neck"
	assert_true(seen, "the neck is offered once the shooter is stuffed")
	for id: StringName in [&"neck", &"top_mount", &"guard", &"top_sub"]:
		assert_true(Hud.HINTS.has(id), String(id))


## Against a trip in the clinch the call to sprawl goes away once he does it.
func test_sprawl_hint_in_the_clinch() -> void:
	var f := _standing()
	f.combat.grapple.debug_enter(&"clinch", 1, f.red, f.blue)
	for i in 30:
		f.step()
	f.blue.commands.grapple = &"takedown"
	f.step()
	assert_eq(f.combat.grapple.action_of(1), &"trip")
	assert_eq(GrappleHints.hint(f.red.combat, f.blue.combat, false), &"sprawl")
	f.red.commands.grapple = &"takedown"
	f.step()
	assert_eq(f.combat.grapple.action_of(0), &"sprawl")
	assert_eq(f.combat.grapple.action_of(1), &"trip")
	assert_eq(GrappleHints.hint(f.red.combat, f.blue.combat, false), &"")


## The AI defends against each of them, whoever is on top, and uses them itself.
func test_ai_defends_and_attacks() -> void:
	for id in IDS:
		var by := 0 if GrappleData.MORE_SUBS[id].role == &"top" else 1
		var tried := false
		for seed in 6:
			var d := AIDuel.new(&"bjj", AIStyles.Level.HARD, &"bjj", AIStyles.Level.HARD, seed)
			var g := d.combat.grapple
			g.force_roll = 0.0
			g.debug_enter(GrappleData.sub_state(id), 0, d.a, d.b)
			d.step()
			g._lock(by, id)
			var defends := false
			for i in 40:
				d.step()
				defends = defends or (d.a if by == 1 else d.b).commands.block
			assert_true(defends, "%s: the other one defends" % id)
		for seed in 60:
			var d := AIDuel.new(&"bjj", AIStyles.Level.HARD, &"bjj", AIStyles.Level.HARD, seed)
			var g := d.combat.grapple
			g.force_roll = 0.99
			g.debug_enter(GrappleData.sub_state(id), 0, d.a, d.b)
			for i in 180:
				d.step()
				tried = tried or (g.action_of(by) == &"choke_sink" and (d.a if by == 0 else d.b).combat.g_sub == id)
			if tried:
				break
		assert_true(tried, "%s: the BJJ fighter goes for it" % id)


func test_picture_armbar() -> void:
	_pictures(&"armbar")


func test_picture_triangle() -> void:
	_pictures(&"triangle")


func test_picture_ankle_lock() -> void:
	_pictures(&"ankle_lock")


func _pictures(id: StringName) -> void:
	for pair: Array in PAIRS:
		for fights: bool in [false, true]:
			var f := _fight(id, pair[0], pair[1])
			var by := _press(f, id)
			var n := "%s %s-%s%s" % [id, pair[0], pair[1], " defended" if fights else ""]
			Subs.look(self, f, by, n, fights, func() -> float:
				return hold_gap(id, _who(f, by).visual, _who(f, 1 - by).visual), 200)


func test_picture_standing_guillotine() -> void:
	for pair: Array in PAIRS:
		for sprawl: bool in [false, true]:
			var f := _standing(pair[1], pair[0])
			_neck(f, sprawl)
			Subs.look(self, f, 0, "neck %s-%s%s" % [pair[1], pair[0], " sprawl" if sprawl else ""], false, func() -> float:
				return hold_gap(&"guillotine", f.red.visual, f.blue.visual))


## Distance of the holding limb from what it holds (0 = touching).
static func hold_gap(id: StringName, v: FighterVisual, o: FighterVisual) -> float:
	match id:
		&"armbar":
			return maxf(GL.grip_gap(v, 0, o, &"fore_l"), GL.grip_gap(v, 1, o, &"fore_l"))
		&"triangle":
			return GL.bc_gap(v, BodyCollision.SHIN_R, o, &"neck")
		&"ankle_lock":
			return GL.fore_gap(v, 1, o, &"shin_l")
	return GL.fore_gap(v, 1, o, &"neck")


## Broken out of the hold and gone at once, while the other one is still on his way out of it.
func test_escaping_right_after_the_break_has_no_jumps() -> void:
	for id: StringName in [&"armbar", &"triangle", &"ankle_lock", &"americana", &"arm_triangle", &"guillotine"]:
		for pair: Array in PAIRS:
			for wait: int in [0, 20]:
				for move: StringName in [&"advance", &"standup"]:
					var f := _fight(id, pair[0], pair[1])
					var by := _lock(f, id)
					var g := f.combat.grapple
					var o := _who(f, 1 - by)
					g.choke = 0.001
					o.commands.grapple = &"advance"
					var n := 0
					var worst := _Flow.new(f)
					while g.choke_active and n < 60:
						worst.step()
						n += 1
					assert_false(g.choke_active, "%s: broken" % id)
					for i in 130:
						if i >= wait and g.state == GrappleData.sub_state(id) and g.action_of(1 - by) == &"":
							o.commands.grapple = move
						worst.step()
					worst.check(self, "%s %s-%s %s after %d" % [id, pair[0], pair[1], move, wait])


## The bell while the hold is on: both let go and get up.
func test_bell_during_a_submission_has_no_jumps() -> void:
	for id: StringName in [&"armbar", &"triangle", &"ankle_lock", &"americana", &"arm_triangle", &"guillotine"]:
		for pair: Array in PAIRS:
			for choke: float in [0.3, 0.9]:
				var f := _fight(id, pair[0], pair[1])
				_lock(f, id)
				f.combat.grapple.choke = choke
				for i in 10:
					f.step()
				f.combat.stop_play(f.red.combat, f.blue.combat)
				var worst := _Flow.new(f)
				for i in 200:
					worst.step()
				worst.check(self, "%s %s-%s bell at %.1f" % [id, pair[0], pair[1], choke])


## The same without a submission: both get up from every position.
func test_bell_on_the_ground_has_no_jumps() -> void:
	for st: StringName in [&"guard", &"half_guard", &"side_control", &"mount", &"back"]:
		for pair: Array in PAIRS:
			var f := _standing(pair[0], pair[1])
			f.combat.grapple.debug_enter(st, 0, f.red, f.blue)
			for i in 90:
				f.step()
			f.combat.stop_play(f.red.combat, f.blue.combat)
			var worst := _Flow.new(f)
			for i in 200:
				worst.step()
			worst.check(self, "%s %s-%s bell" % [st, pair[0], pair[1]])


## Locked for half a second; returns who holds it.
static func _lock(f: Manual, id: StringName) -> int:
	var by := 0
	if GrappleData.MORE_SUBS.has(id):
		by = _reach(f, id)
	else:
		by = 0 if GrappleData.sub_role(GrappleData.sub_state(id)) == &"top" else 1
		_who(f, by).commands.grapple = &"takedown" if by == 0 else &"advance"
		f.step()
		while f.combat.grapple.action_of(by) == &"choke_sink" and not f.combat.grapple.choke_active:
			f.step()
	for i in 30:
		f.step()
	return by


## Largest way of a joint within one step (both fighters, in the world).
class _Flow:
	var f: Manual
	var most := 0.0
	var at := ""
	var _last: Array[PackedVector3Array] = [PackedVector3Array(), PackedVector3Array()]
	var _n := 0

	func _init(fight: Manual) -> void:
		f = fight
		_measure()

	func step() -> void:
		f.step()
		_n += 1
		_measure()

	func _measure() -> void:
		for i in 2:
			var who := f.red if i == 0 else f.blue
			var bones := GL.flow_bones(who.visual)
			var now := PackedVector3Array()
			for k in bones.size():
				now.append(who.transform * GL.bone_w(who.visual, bones[k]).origin)
				if not _last[i].is_empty() and now[k].distance_to(_last[i][k]) > most:
					most = now[k].distance_to(_last[i][k])
					at = "%s step %d %s" % ["red" if i == 0 else "blue", _n, who.visual.skeleton.get_bone_name(bones[k])]
			_last[i] = now

	func check(t: TestCase, n: String) -> void:
		print("    %-46s flow %.3f (%s)" % [n, most, at])
		t.assert_lt(most, Subs.FLOW_MAX, "%s: jump %s" % [n, at])
