class_name PopScenes
extends RefCounted
## The scripted fights of the jump measurements (PopProbe): name -> [seconds, distance (m), set-up,
## script]. The set-up gets the started scene, the script (scene, red, blue) runs before every step.

const COMBOS: Array = [
	[&"jab", &"cross", &"lead_hook"],
	[&"jab", &"cross", &"lead_hook", &"cross"],
	[&"cross", &"lead_hook", &"uppercut"],
	[&"jab", &"jab", &"rear_hook"],
	[&"jab", &"elbow", &"lead_hook"],
	[&"jab", &"cross", &"head_kick"],
]


static func start(root: Node, red: StringName, blue: StringName, d: float, idle := true) -> PopProbe.Scene:
	var s := PopProbe.Scene.new()
	s.start(root, red, blue, &"probe", idle)
	place(s, d)
	return s


## Both fighters `d` m apart, facing.
static func place(s: PopProbe.Scene, d: float) -> void:
	s.red.movement.reset(-d / 2.0, 0.0, PI / 2.0)
	s.blue.movement.reset(d / 2.0, 0.0, -PI / 2.0)


static func all() -> Dictionary:
	var o := {}
	o["idle"] = [6.0, 1.6, func(_s: PopProbe.Scene) -> void: pass,
			func(_s: PopProbe.Scene, _r: Fighter, _b: Fighter) -> void: pass]
	o["walk"] = [8.0, 2.6, func(_s: PopProbe.Scene) -> void: pass, _walk]
	o["guard"] = [7.0, 1.6, func(_s: PopProbe.Scene) -> void: pass, _guard]
	for id: StringName in StrikeData.STRIKE_IDS:
		var def: Dictionary = StrikeData.STRIKES[id]
		for lvl in 2:
			if lvl == 1 and not def.can_target_body:
				continue
			for g in 2:
				var name := "strike_%s%s%s" % [id, "_body" if lvl == 1 else "", "_guard" if g == 1 else ""]
				o[name] = [2.2, 1.05, func(_s: PopProbe.Scene) -> void: pass,
						_one_strike.bind(id, lvl == 1, g == 1)]
	for c: Array in COMBOS:
		o["combo_" + "_".join(PackedStringArray(c))] = [2.6, 1.05, func(_s: PopProbe.Scene) -> void: pass, _combo.bind(c)]
	for d: float in [0.8, 1.2, 1.8]:
		for side in [-1, 0, 1]:
			o["dive_%d_%s" % [int(d * 100.0), ["r", "m", "l"][side + 1]]] = [3.2, d, _knock_down.bind(float(side), &"back", &"head"), _dive]
	# Down after a body shot (curled up on either side), an uppercut or counter (on one knee)
	# and leg kicks (on all fours).
	o["dive_body_l"] = [3.2, 1.2, _knock_down.bind(1.0, &"front", &"body"), _dive]
	o["dive_body_r"] = [3.2, 1.2, _knock_down.bind(-1.0, &"front", &"body"), _dive]
	o["dive_flash"] = [3.2, 1.2, _knock_down.bind(0.0, &"front", &"head"), _dive]
	o["dive_leg"] = [3.2, 1.2, _knock_down.bind(0.0, &"front", &"legs"), _dive]
	for role in 2:
		for id: StringName in [&"jab", &"uppercut", &"leg_kick"]:
			o["clinch_%s_%s" % [["control", "held"][role], id]] = [2.6, 0.85, _in_clinch, _clinch_strike.bind(role, id)]
	return o


## Scene `name` with this pair, ready to run.
static func open(root: Node, name: String, red: StringName, blue: StringName) -> PopProbe.Scene:
	var def: Array = all()[name]
	var s := start(root, red, blue, def[1])
	s.length = def[0]
	s.script_fn = def[3]
	(def[2] as Callable).call(s)
	return s


## Runs scene `name` with this pair and returns the probe (frames recorded, scene finished).
static func measure(root: Node, name: String, red: StringName, blue: StringName, each := Callable()) -> PopProbe:
	var s := open(root, name, red, blue)
	var p := PopProbe.new()
	p.each = each
	p.run(s, s.length)
	s.finish()
	return p


static func _walk(s: PopProbe.Scene, r: Fighter, b: Fighter) -> void:
	var t := s.t
	if t > 0.4 and t < 1.6:
		s.move(r, 1.0, 0.0)
	elif t >= 1.6 and t < 2.8:
		s.move(r, -1.0, 0.0)
	elif t >= 2.8 and t < 4.0:
		s.move(r, 0.0, 1.0)
	elif t >= 4.0 and t < 5.2:
		s.move(r, 0.0, -1.0, true)
	elif t >= 5.2 and t < 6.2:
		s.move(r, 1.0, 0.0, true)
	elif t >= 6.2 and t < 7.4:
		s.move(r, -1.0, 0.0, true)
	if t > 1.0 and t < 7.0:
		s.move(b, 0.3 * sin(t * 2.0), 0.9 * cos(t * 1.3))


static func _guard(s: PopProbe.Scene, r: Fighter, b: Fighter) -> void:
	var t := s.t
	r.commands.block = fmod(t, 1.4) > 0.7
	b.commands.block = t > 1.0 and t < 5.0
	if t > 3.0 and t < 4.4:
		s.move(r, 0.8, 0.4)
	elif t >= 4.4 and t < 6.0:
		s.move(r, -0.8, -0.4)
	if t > 2.0 and t < 4.5:
		s.move(b, -0.5, 0.6)


static func _one_strike(s: PopProbe.Scene, r: Fighter, b: Fighter, id: StringName, body: bool, guard: bool) -> void:
	b.commands.block = guard
	if s.at(0.5):
		s.strike(r, id, body)


## The next strike is pressed as soon as the last one is under way (buffered, combo cancel).
static func _combo(s: PopProbe.Scene, r: Fighter, _b: Fighter, ids: Array) -> void:
	var n: int = s._flags.get(&"n", 0)
	if n >= ids.size() or s.t < 0.5:
		return
	var c := r.combat
	if n == 0 or (c.strike == ids[n - 1] and c.phase == &"recovery" and c.repeat_age >= 0.0):
		if n == 0:
			s.strike(r, ids[0])
			s._flags[&"n"] = 1
		elif c.queued == &"":
			s.strike(r, ids[n])
			s._flags[&"n"] = n + 1


static func _knock_down(s: PopProbe.Scene, side: float, kind: StringName, zone: StringName) -> void:
	s.combat.grapple.force_roll = 0.0
	var c := s.blue.combat
	c.down_state = &"falling"
	c.down_timer = 0.0
	c.prev_down_timer = 0.0
	c.down_duration = 6.0
	c.fall_kind = kind
	c.fall_side = side
	c.last_hit_zone = zone
	c.knockdowns = 1


static func _dive(s: PopProbe.Scene, r: Fighter, _b: Fighter) -> void:
	if s.at(1.5):
		r.commands.grapple = &"advance"


static func _in_clinch(s: PopProbe.Scene) -> void:
	s.combat.grapple.force_roll = 0.0


static func _clinch_strike(s: PopProbe.Scene, r: Fighter, b: Fighter, role: int, id: StringName) -> void:
	if s.at(0.3):
		r.commands.grapple = &"clinch"
	if s.at(1.4):
		s.strike(r if role == 0 else b, id)
