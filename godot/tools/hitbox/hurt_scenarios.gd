class_name HurtScenarios
extends RefCounted
## Scripted fights for the hurt-volume measurements (tools/hitbox, tests/test_hurt_volumes.gd):
## two real Fighter nodes, the real CombatSystem / GrappleSystem in the same step order as
## Game, and Fighter.render_update(1.0, DT) after every step, so the rendered skeleton shows
## exactly the simulation state of that step. The scripts only write commands, intents and
## a few state presets (daze, health), like anim_loops; the simulation decides the rest.
##
## Sequences: stand (idle, guard, footwork), strikes (every strike at head and body level,
## open and into a guard), damage (rocked, body hurt, limp), knockdown (back fall, get-up,
## front fall), grapple (shoot -> takedown -> ladder to the back, clinch, sprawl),
## ground (every ground state with either fighter on top), ko, ai (AI vs AI).

const DT := 1.0 / 60.0
const SEQS: Array[StringName] = [&"stand", &"strikes", &"damage", &"knockdown", &"grapple", &"clinch", &"ground", &"ko", &"ai"]
const LENGTH := { &"stand": 7.0, &"strikes": 25.0, &"damage": 9.0, &"knockdown": 11.0, &"grapple": 16.0, &"clinch": 8.0,
		&"ground": 19.0, &"ko": 5.0, &"ai": 40.0 }

var red: Fighter
var blue: Fighter
var parent: Node3D
var combat := CombatSystem.new()
var bounds := OctagonBounds.new(Arena.CAGE_INRADIUS)
var seq: StringName = &"stand"
var t := 0.0
var length := 1.0
var _step := 0
var _flags := {}
var _ai: Array[AIController] = []


func start(root: Node, red_id: StringName, blue_id: StringName, sequence: StringName, idle := true,
		seed := 7) -> void:
	seq = sequence
	length = float(LENGTH.get(seq, 8.0))
	parent = Node3D.new()
	root.add_child(parent)
	red = Fighter.new()
	red.setup(FighterAttributes.ARCHETYPES[red_id], &"red")
	blue = Fighter.new()
	blue.setup(FighterAttributes.ARCHETYPES[blue_id], &"blue")
	parent.add_child(red)
	parent.add_child(blue)
	red.visual.animator.idle_enabled = idle
	blue.visual.animator.idle_enabled = idle
	red.reset_combat()
	blue.reset_combat()
	combat.reset(red, blue, seed)
	combat.grapple.cage_inradius = Arena.CAGE_INRADIUS
	var d := 1.1
	match seq:
		&"stand":
			d = 1.6
		&"grapple", &"clinch":
			d = 1.0 if seq == &"clinch" else 1.25
			combat.grapple.force_roll = 0.0
		&"ai":
			d = 3.0
			_ai = [AIController.new(red_id, AIStyles.Level.HARD, seed * 2 + 1),
				AIController.new(blue_id, AIStyles.Level.HARD, seed * 2 + 2)]
	red.movement.reset(-d / 2.0, 0.0, PI / 2.0)
	blue.movement.reset(d / 2.0, 0.0, -PI / 2.0)
	_step = 0
	t = 0.0
	# First frame: the visuals take the start pose.
	for i in 30:
		red.render_update(1.0, DT)
		blue.render_update(1.0, DT)


func finish() -> void:
	if parent != null:
		parent.free()
		parent = null


func done() -> bool:
	return t >= length


## One simulation step followed by one render frame (alpha 1 = this step's state).
func step() -> void:
	t = _step * DT
	_script(red, blue)
	if _ai.size() == 2:
		_ai[0].step(DT, red, blue, bounds, red.intent, combat.fight_over)
		_ai[1].step(DT, blue, red, bounds, blue.intent, combat.fight_over)
	combat.pre_step(DT, red, blue)
	red.fixed_update(DT, blue)
	blue.fixed_update(DT, red)
	for i in 2:
		FighterMovement.separate_fighters(red.movement, blue.movement)
		bounds.constrain(red.movement)
		bounds.constrain(blue.movement)
	combat.post_step(DT, red, blue)
	_step += 1
	red.render_update(1.0, DT)
	blue.render_update(1.0, DT)


## Category of fighter `f` in this step, from its simulation state only.
static func category(f: Fighter, g: GrappleSystem) -> String:
	var s := f.combat
	if s.g_state != &"":
		var acting := g.action_of(0) != &"" or g.action_of(1) != &""
		var settle := "" if s.g_time >= HurtProxy.HOLD_BLEND else "_entry"
		return "g_%s_%s%s%s" % [s.g_state, s.g_role, "_action" if acting else "", settle]
	if s.g_action != &"" and GrapplePoses.is_free_action(s.g_action):
		return "act_%s" % s.g_action
	if s.down_state != &"":
		return "down_%s%s" % [s.down_state, "_ko" if s.ko else ""]
	if s.won:
		return "celebrate"
	var walking := f.movement.speed() > 0.3
	if s.strike != &"" and s.rocked:
		# Rocked: the wobble / stumble under the strike runs on render time (see test_hurt_volumes).
		return "rocked_strike_%s%s_%s" % [s.strike, "_body" if s.level == &"body" else "", s.phase]
	if s.strike != &"":
		return "strike_%s%s_%s" % [s.strike, "_body" if s.level == &"body" else "", s.phase]
	if s.body_hurt > 0.0:
		return "body_hurt"
	if s.rocked:
		return "rocked"
	if s.last_hit_zone != &"" and s.last_hit_age < 0.5:
		return "hit_%s%s" % [s.last_hit_zone, "_blocked" if s.last_hit_blocked else ""]
	if s.guard > 0.5:
		return "walk_block" if walking else "block"
	if walking:
		return "walk"
	return "stance"


# -----------------------------------------------------------------------------

func _at(at: float) -> bool:
	return t >= at and t < at + 0.5 * DT + 1e-6


func _move(f: Fighter, fwd: float, right: float, fast := false) -> void:
	var y := f.movement.yaw
	f.intent.set_to(sin(y) * fwd - cos(y) * right, cos(y) * fwd + sin(y) * right, fast)


func _strike(f: Fighter, id: StringName, body := false) -> void:
	f.commands.strike = id
	f.commands.body_level = body


func _script(r: Fighter, b: Fighter) -> void:
	if _ai.size() == 2:
		return
	_move(r, 0.0, 0.0)
	_move(b, 0.0, 0.0)
	r.commands.block = false
	b.commands.block = false
	match seq:
		&"stand":
			b.commands.block = t > 1.0 and t < 2.0
			r.commands.block = t > 1.5 and t < 2.5
			if t > 2.6 and t < 3.4:
				_move(r, 1.0, 0.0)
			elif t >= 3.4 and t < 4.2:
				_move(r, -1.0, 0.0)
			elif t >= 4.2 and t < 5.2:
				_move(r, 0.0, 1.0)
			elif t >= 5.2 and t < 6.2:
				_move(r, 0.0, -1.0, true)
			if t > 3.0 and t < 5.0:
				_move(b, 0.0, -0.7)
		&"strikes":
			# Every strike, head then body level (punches), 1 s apart; red then blue; the
			# second half into a raised guard.
			var list: Array[StringName] = StrikeData.STRIKE_IDS
			var k := int(t / 1.0)
			var n := list.size()
			var guard := k >= n
			var idx := k % n
			var att := r if (idx % 2 == 0) else b
			var dfd := b if att == r else r
			dfd.commands.block = guard
			for half in 2:
				var at := k * 1.0 + 0.2 + half * 0.45
				if _at(at):
					var id := list[(k + half) % n]
					var body := half == 1 and bool(StrikeData.STRIKES[id].can_target_body)
					_strike(att, id, body)
			# Keep the distance.
			var d := Vector2(r.movement.x - b.movement.x, r.movement.z - b.movement.z).length()
			if d > 1.2:
				_move(r, 0.6, 0.0)
		&"damage":
			var s := b.combat
			var chin := DamageSystem.chin(s, b.health.head)
			if _at(0.3):
				s.daze = DamageSystem.ROCKED * chin * 1.25
				s.daze_delay = 30.0
			if _at(1.2): _strike(r, &"jab")
			if _at(1.6): _strike(r, &"cross")
			if t > 0.4 and t < 3.0:
				_move(b, -0.5, 0.3)
			if _at(3.2):
				s.daze = 0.0
				b.health.body = 45.0
			if _at(3.4): _strike(r, &"body_kick")
			if _at(5.4):
				b.health.leg_l = 45.0
				b.health.leg_r = 45.0
			if _at(5.6): _strike(r, &"leg_kick")
			if t > 6.6 and t < 8.6:
				_move(b, 0.6, 0.0)
		&"knockdown":
			var s := b.combat
			var chin := DamageSystem.chin(s, b.health.head)
			if _at(0.3):
				s.daze = DamageSystem.KNOCKDOWN * chin - 4.0
				s.daze_delay = 30.0
			if _at(0.4): _strike(r, &"rear_hook")
			if _at(6.0):
				b.health.leg_l = 1.0
				b.health.leg_r = 1.0
			if t > 5.0 and s.down_state == &"" and _at(6.2):
				_strike(r, &"leg_kick")
		&"ko":
			var s := b.combat
			var chin := DamageSystem.chin(s, b.health.head)
			if _at(0.3):
				s.daze = DamageSystem.KO * chin - 2.0
				s.daze_delay = 30.0
			if _at(0.4): _strike(r, &"rear_hook")
		&"grapple", &"clinch":
			_grapple_script(r, b)
		&"ground":
			var states: Array[StringName] = [&"clinch", &"guard", &"half_guard", &"side_control", &"mount", &"back"]
			var k := int(t / 1.5)
			if k < states.size() * 2 and _at(k * 1.5 + 0.05):
				combat.grapple.debug_enter(states[k / 2], k % 2, r, b)


func _grapple_script(r: Fighter, b: Fighter) -> void:
	var g := combat.grapple
	if seq == &"clinch":
		# Clinch entry, strikes in the clinch and a break; then a shoot that gets sprawled.
		if _at(0.3):
			r.commands.grapple = &"clinch"
		if g.state == &"clinch":
			if _at(1.5): _strike(r, &"uppercut")
			if _at(2.4): _strike(r, &"leg_kick")
			if _at(3.4): _strike(b, &"jab")
			if _at(4.4):
				b.commands.grapple = &"clinch"
		if _at(6.0):
			g.force_roll = 0.99
			r.commands.grapple = &"takedown"
		if _at(6.1):
			b.commands.grapple = &"takedown"
		var d := Vector2(r.movement.x - b.movement.x, r.movement.z - b.movement.z).length()
		if t > 4.8 and t < 5.9 and d > 1.2:
			_move(r, 0.6, 0.0)
		return
	# Shoot -> takedown -> ladder to the back (as in anim_loops).
	if _at(0.6):
		r.commands.grapple = &"takedown"
	if g.state == &"" or g.state == &"takedown" or g.state == &"standup":
		return
	if g.action_of(0) != &"" or g.action_of(1) != &"":
		return
	if g.state_time < 0.7:
		return
	var key := int(t / 0.9)
	if _flags.get(&"last", -1) == key:
		return
	_flags[&"last"] = key
	match g.state:
		&"guard", &"half_guard", &"side_control":
			r.commands.grapple = &"advance"
		&"mount":
			var n: int = _flags.get(&"gnp", 0)
			if n < 4:
				_flags[&"gnp"] = n + 1
				r.commands.strike = [&"jab", &"cross", &"lead_hook", &"cross"][n]
			else:
				r.commands.grapple = &"advance"
		&"back":
			r.commands.grapple = &"advance"
