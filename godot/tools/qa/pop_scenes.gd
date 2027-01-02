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


## name, fall side, kind, zone
const FALLS: Array = [
	["back", 0.0, &"back", &"head"], ["body", 1.0, &"front", &"body"], ["knee", 0.0, &"front", &"head"], ["fours", 0.0, &"front", &"legs"],
]
const FOLLOW: Array = [[&"cross", &"lead_hook"], [&"rear_hook", &"uppercut"], [&"elbow"], [&"body_kick"], [&"leg_kick"]]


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
		for side: int in [-1, 0, 1]:
			o["dive_%d_%s" % [int(d * 100.0), ["r", "m", "l"][side + 1]]] = [3.2, d, _knock_down.bind(float(side), &"back", &"head"), _dive]
	# Down after a body shot (curled up on either side), an uppercut or counter (on one knee)
	# and leg kicks (on all fours).
	o["dive_body_l"] = [3.2, 1.2, _knock_down.bind(1.0, &"front", &"body"), _dive]
	o["dive_body_r"] = [3.2, 1.2, _knock_down.bind(-1.0, &"front", &"body"), _dive]
	o["dive_flash"] = [3.2, 1.2, _knock_down.bind(0.0, &"front", &"head"), _dive]
	o["dive_leg"] = [3.2, 1.2, _knock_down.bind(0.0, &"front", &"legs"), _dive]
	# Striking him on the way down and on the mat: how he fell x strike keys, pressed one after the other.
	for how: Array in FALLS:
		for keys: Array in FOLLOW:
			o["fu_%s_%s" % [how[0], "_".join(PackedStringArray(keys))]] = [3.0, 0.95,
					_knock_down.bind(how[1], how[2], how[3]), _follow.bind(keys, 0.95)]
			o["fall_%s_%s" % [how[0], "_".join(PackedStringArray(keys))]] = [2.2, 0.95,
					_knock_down.bind(how[1], how[2], how[3]), _follow.bind(keys, 0.05)]
	o["fu_cover"] = [3.0, 0.95, _knock_down.bind(0.0, &"back", &"head"), _follow_cover]
	o["fu_upkick"] = [3.0, 0.95, _knock_down.bind(0.0, &"back", &"head"), _follow_upkick]
	o["fu_ko"] = [3.0, 0.95, _knock_down.bind(0.0, &"back", &"head"), _follow_ko]
	for how: Array in FALLS:
		o["dive_%s" % how[0]] = [2.6, 0.95, _knock_down.bind(how[1], how[2], how[3]), _follow_dive.bind(1.1)]
		o["divefall_%s" % how[0]] = [2.6, 0.95, _knock_down.bind(how[1], how[2], how[3]), _follow_dive.bind(0.45)]
	o["dive_ko"] = [2.6, 0.95, _knock_down.bind(0.0, &"back", &"head"), _follow_dive.bind(1.1, true)]
	# The bell while he is on his way to strike the one on the mat, that many steps after the key.
	for how: Array in [FALLS[0], FALLS[2]]:
		for key: StringName in [&"lead_hook", &"body_kick"]:
			for late: int in [10, 18]:
				o["bell_%s_%s_%d" % [how[0], key, late]] = [2.4, 0.95, _knock_down.bind(how[1], how[2], how[3]), _follow_bell.bind(key, late)]
	o["fu_ko_knees"] = [3.0, 0.95, _knock_down.bind(0.0, &"front", &"legs"), _follow_ko]
	for role in 2:
		for id: StringName in [&"jab", &"uppercut", &"leg_kick"]:
			o["clinch_%s_%s" % [["control", "held"][role], id]] = [2.6, 0.85, _in_clinch, _clinch_strike.bind(role, id)]
	# The clinch at the fence: red presses blue against it; who has the better grip x what happens then
	# (_cage_play), and the fight for the grip in the open.
	for role in 2:
		var who: String = ["control", "held"][role]
		for play: String in CAGE_PLAYS:
			o["cage_%s_%s" % [who, play]] = [4.6, 0.85, _at_fence, _cage_play.bind(role, play)]
		o["clinch_%s_elbow" % who] = [2.6, 0.85, _in_clinch, _clinch_strike.bind(role, &"elbow")]
	for how: String in DROPS:
		for play: String in DROP_PLAYS:
			# (Doubled over nobody goes for the legs.)
			if how == "face" and play.begins_with("legs"):
				continue
			var cage := play.begins_with("p_") or play.begins_with("f_") or play.begins_with("legs") or play == "turn"
			o["drop_%s_%s" % [how, play]] = [5.0 if cage else 4.2, 0.85, _at_fence if cage else _in_clinch, _drop_play.bind(how, play)]
	# Walking at the one on the mat, from every side (degrees in his frame, 0 = from where he was facing).
	for how: Array in MAT_LIES:
		for from in range(0, 360, 45):
			o["mat_%s_%d" % [how[0], from]] = [4.2, 1.0, _mat_set.bind(how, from), _mat_walk.bind(from)]
	for dir: StringName in [&"left", &"right"]:
		o["grip_%s" % dir] = [3.4, 0.85, _in_clinch, _grip_play.bind(dir, false)]
		o["grip_%s_blocked" % dir] = [3.4, 0.85, _in_clinch, _grip_play.bind(dir, true)]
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


## How he lies: name, fall side, kind, zone, knocked out.
const MAT_LIES: Array = [
	["back", 0.0, &"back", &"head", false], ["body", 1.0, &"front", &"body", false], ["knee", 0.0, &"front", &"head", false],
	["fours", 0.0, &"front", &"legs", false], ["ko", 0.0, &"back", &"head", true], ["face", 0.6, &"front", &"head", true],
]
## Where the walk starts, from the middle of the one on the mat (m), and when (s).
const MAT_WAY := 1.9
const MAT_AT := 1.0


static func _mat_set(s: PopProbe.Scene, how: Array, from: int) -> void:
	_knock_down(s, how[1], how[2], how[3])
	var c := s.blue.combat
	if how[4]:
		c.ko = true
		c.lost = true
		c.down_duration = INF
		s.combat.fight_over = true
		s.combat.winner = 0
		s.combat.method = &"ko"
		s.red.combat.won = true
	var m := s.blue.movement
	var mid := _mat_mid(s.blue)
	var at := mid + Vector2(sin(m.yaw + deg_to_rad(from)), cos(m.yaw + deg_to_rad(from))) * MAT_WAY
	s.red.movement.reset(at.x, at.y, atan2(m.x - at.x, m.z - at.y))


## The middle of the one on the mat once he lies there.
static func _mat_mid(f: Fighter) -> Vector2:
	var px := HurtProxy.new()
	var s := f.combat
	var was := s.down_state
	s.down_state = &"down"
	if s.ko:
		px.evaluate(f)
	else:
		px.on_the_mat(f, HurtProxy.MAT_LEN)
	s.down_state = was
	var w := PackedVector3Array()
	w.resize(HurtProxy.COUNT)
	px.to_world(f.movement.x, f.movement.z, f.movement.yaw, f.height_scale, w)
	var mid := (w[HurtProxy.P_HIP_L] + w[HurtProxy.P_HIP_R] + w[HurtProxy.P_CHEST_L] + w[HurtProxy.P_CHEST_R]) * 0.25
	return Vector2(mid.x, mid.z)


static func _mat_walk(s: PopProbe.Scene, r: Fighter, b: Fighter, from: int) -> void:
	if s.t >= MAT_AT:
		var a := b.movement.yaw + deg_to_rad(from)
		r.intent.set_to(-sin(a), -cos(a))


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
	c.last_down_zone = zone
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


## What happens at the fence from CAGE_AT s on: nothing, the one on the fence turns out (`_blocked`: the
## other one holds against it, `_press`: he presses on afterwards), a strike of the one who presses
## (`p_`) or of the one on the fence (`f_`), a takedown, a break, or the one who presses lets go.
const CAGE_PLAYS: Array[String] = ["hold", "left", "right", "left_press", "right_press", "left_blocked", "right_blocked",
		"p_jab", "p_elbow", "p_leg_kick", "f_jab", "f_elbow", "f_leg_kick", "trip", "break", "off", "grip",
		"legs_left", "legs_right", "legs_left_blocked", "legs_right_blocked", "legs_left_held", "legs_right_held",
		"legs_left_jab", "legs_right_jab", "legs_left_elbow", "legs_right_elbow"]
const CAGE_AT := 2.2


static func _at_fence(s: PopProbe.Scene) -> void:
	s.combat.grapple.force_roll = 0.0
	s.red.movement.reset(3.0, 0.0, PI / 2.0)
	s.blue.movement.reset(3.85, 0.0, -PI / 2.0)


## Red presses; `role` 0: he also has the better grip, 1: blue has it.
static func _cage_play(s: PopProbe.Scene, r: Fighter, b: Fighter, role: int, play: String) -> void:
	if s.at(0.3):
		(r if role == 0 else b).commands.grapple = &"clinch"
	r.commands.push = Vector2.ZERO
	b.commands.push = Vector2.ZERO
	b.commands.deny = &""
	r.commands.deny = &""
	if s.t < CAGE_AT or play != "off":
		r.commands.push = Vector2(1.0, 0.0)
	var dir := StringName(play.get_slice("_", 0))
	if dir == &"left" or dir == &"right":
		if s.at(CAGE_AT):
			b.commands.grapple = &"advance"
			b.commands.grapple_dir = dir
		if s.t > CAGE_AT + 0.1:
			r.commands.push = Vector2.ZERO
		if play.ends_with("blocked") and s.t > CAGE_AT + 0.3 and s.t < CAGE_AT + 0.7:
			r.commands.deny = dir
		if play.ends_with("press") and s.t > CAGE_AT + 1.5:
			b.commands.push = Vector2(1.0, 0.0)
		return
	if play.begins_with("legs"):
		var side := StringName(play.get_slice("_", 1))
		var how := play.get_slice("_", 2) if play.count("_") > 1 else ""
		if how == "held" and s.t > CAGE_AT - 0.1:
			s.combat.grapple.force_roll = 0.99
		if s.at(CAGE_AT):
			r.commands.grapple = &"takedown"
			r.commands.grapple_dir = side
		if how == "blocked" and s.t > CAGE_AT + 0.4 and s.t < CAGE_AT + 0.8:
			b.commands.deny = side
		if (how == "jab" or how == "elbow") and (s.at(CAGE_AT + 0.35) or s.at(CAGE_AT + 0.8)):
			s.strike(b, StringName(how))
		return
	if play == "off":
		if s.t >= CAGE_AT + 0.4:
			b.commands.push = Vector2(-1.0, 0.0)
	elif s.at(CAGE_AT):
		match play:
			"trip":
				r.commands.grapple = &"takedown"
			"break":
				r.commands.grapple = &"clinch"
			"grip":
				r.commands.grapple = &"advance"
				r.commands.grapple_dir = &"left"
			_:
				if play != "hold":
					s.strike(r if play.begins_with("p_") else b, StringName(play.substr(2)))


## Blue, held in the open clinch, fights for the better grip.
static func _grip_play(s: PopProbe.Scene, r: Fighter, b: Fighter, dir: StringName, blocked: bool) -> void:
	if s.at(0.3):
		r.commands.grapple = &"clinch"
	if s.at(1.4):
		b.commands.grapple = &"advance"
		b.commands.grapple_dir = dir
	r.commands.deny = dir if blocked and s.t > 1.7 and s.t < 2.1 else &""


## The next key as soon as the last strike has landed.
static func _follow(s: PopProbe.Scene, r: Fighter, _b: Fighter, keys: Array, from: float) -> void:
	var n: int = s._flags.get(&"n", 0)
	if n < keys.size() and s.t >= from and (n == 0 or (r.combat.fu_landed and r.combat.fu_strike != &"")):
		s.strike(r, keys[n])
		s._flags[&"n"] = n + 1


static func _follow_cover(s: PopProbe.Scene, r: Fighter, b: Fighter) -> void:
	b.commands.block = true
	_follow(s, r, b, [&"cross", &"lead_hook", &"cross"], 1.1)


static func _follow_upkick(s: PopProbe.Scene, r: Fighter, b: Fighter) -> void:
	_follow(s, r, b, [&"cross", &"cross"], 1.55)
	if s.at(1.5):
		s.strike(b, &"body_kick")


static func _follow_ko(s: PopProbe.Scene, r: Fighter, b: Fighter) -> void:
	if s.t > 1.0:
		b.health.head = minf(b.health.head, 1.0)
	_follow(s, r, b, [&"rear_hook"], 1.1)


static func _follow_bell(s: PopProbe.Scene, r: Fighter, b: Fighter, key: StringName, late: int) -> void:
	_follow(s, r, b, [key], 1.1)
	var n: int = s._flags.get(&"since", 0) + int(s._flags.get(&"n", 0))
	s._flags[&"since"] = n
	if n == late:
		s.combat.stop_play(r.combat, b.combat)


static func _follow_dive(s: PopProbe.Scene, r: Fighter, b: Fighter, at: float, ko := false) -> void:
	if ko and s.t > at:
		b.health.head = minf(b.health.head, 1.0)
	if s.at(at):
		s.strike(r, &"superman")


## Falling straight out of the clinch: how (a knockdown, knocked out onto the back or face down) x what hits him: a strike of the one with the better grip or of the held one in the open
## (o_, h_), of the one who presses or who is pressed at the fence (p_, f_), on the head of the one who is
## at the legs, who trips, or who turns off the fence.
const DROPS: Array[String] = ["down", "ko", "face"]
const DROP_PLAYS: Array[String] = ["o_elbow", "o_jab", "o_leg_kick", "h_elbow", "h_jab", "p_elbow", "p_jab", "p_leg_kick",
		"f_elbow", "f_jab", "legs_left_elbow", "legs_right_elbow", "legs_left_jab", "legs_right_jab", "trip", "turn"]


static func _drop_play(s: PopProbe.Scene, r: Fighter, b: Fighter, how: String, play: String) -> void:
	var cage := s.length > 4.5
	var at := CAGE_AT if cage else 1.4
	if s.at(0.3):
		r.commands.grapple = &"clinch"
	r.commands.push = Vector2(1.0, 0.0) if cage else Vector2.ZERO
	b.commands.push = Vector2.ZERO
	var blue := play.begins_with("h_") or play.begins_with("f_") or play.begins_with("legs") or play == "trip"
	var key := play.get_slice("_", play.count("_")) if play != "trip" and play != "turn" else "elbow"
	if how == "face" and s.at(at - 0.29) and s.combat.grapple.state == &"clinch":
		(r if blue else b).combat.body_hurt = DamageSystem.BODY_HURT_TIME
	if s.t > at - 0.2 and s.combat.grapple.state == &"clinch":
		_shaken(s, b if blue else r, r if blue else b, {"jab": &"short_punch", "elbow": &"c_elbow", "kick": &"knee"}[key], how)
	if play.begins_with("legs"):
		if s.at(at):
			r.commands.grapple = &"takedown"
			r.commands.grapple_dir = StringName(play.get_slice("_", 1))
		if s.at(at + 0.5):
			s.strike(b, StringName(play.get_slice("_", 2)))
	elif play == "trip":
		if s.at(at):
			s.combat.grapple.force_roll = 0.99
			s.strike(b, &"elbow")
		if s.at(at + 0.1):
			r.commands.grapple = &"takedown"
	elif play == "turn":
		if s.at(at):
			b.commands.grapple = &"advance"
			b.commands.grapple_dir = &"left"
		if s.at(at + 0.25):
			s.strike(r, &"elbow")
	elif s.at(at):
		s.strike(b if blue else r, StringName(play.substr(2)))


## The next clean hit of `hitter` drops him: as hard as it takes for that, whatever the strike.
static func _shaken(s: PopProbe.Scene, hitter: Fighter, f: Fighter, id: StringName, how: String) -> void:
	var c := f.combat
	if c.down_state != &"" or c.lost:
		return
	var d: Dictionary = GrappleData.STRIKES[id]
	var g := s.combat.grapple
	var i := 0 if hitter == s.red else 1
	var one := float(d.damage) * DefenseSystem.defence_factor(f.attributes, d.zone) \
			* StaminaSystem.curve(StaminaSystem.POWER, hitter.combat.stamina) * StrikeSystem.stale_damage_factor(hitter.combat.stale)
	if g.cage >= 0:
		one *= GrappleData.PINNED_STRIKE_MUL if i == g.cage else GrappleData.PRESS_STRIKE_MUL
	# (attribute_modifier is a straight line.)
	var at0 := FighterAttributes.attribute_modifier(0.0)
	var per := (FighterAttributes.attribute_modifier(100.0) - at0) / 100.0
	hitter.attributes = hitter.attributes.duplicate()
	hitter.attributes.punch_power = ((6.6 if how == "down" else 9.0) / one - at0) / per
	c.getup_guard = 0.0
	f.health.body = minf(f.health.body, 1.0)
	var chin := DamageSystem.chin(c, f.health.head)
	c.daze = DamageSystem.KNOCKDOWN * chin if how == "down" else DamageSystem.KO * chin
	c.daze_delay = 1.0
