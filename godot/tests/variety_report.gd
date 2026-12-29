extends SceneTree
## How varied does the AI fight on its feet, and does it react to the situation and to habits?
##   godot --headless --path godot --script res://tests/variety_report.gd -- [ai=N] [bots=N]
## ai=N: whole AI fights per pairing, corner and difficulty (default 8, 0 = none)
## bots=N: script players with one habit each against every AI (default 0)
## level=0|1|2 one difficulty only, seed=N first seed (default 100), out=PATH / part=K/N / read=A,B,...
## like in balance_report.gd. habits=onetwo,... only these. off=situation,memory (or both) switches these parts of AIMind off.
##
## An attack = strikes with less than GAP s between them. The tables show
##   attacks    different attacks as if all were equally common (2 ^ entropy), per fighter and fight,
##              over his first FIRST attacks so that long fights do not look more varied
##   repeat     share of attacks that are the same as the one before
##   jab/cross  share of these two among all strikes
##   situation  how much the choice depends on the situation: mutual information in 1/1000 bit between
##              situation and kind of strike, minus what chance alone gives (shuffled situations)
## and for the habits: share of the player's strikes that land clean in his first and later thirds of
## a round, and how often he wins.

const IDS: Array[StringName] = [&"striker", &"wrestler", &"bjj"]
const HABITS: Array[StringName] = [&"onetwo", &"jab", &"legkick", &"takedown", &"smart"]
const TacticBots := preload("res://tests/ai_tactics.gd")
const BalanceReport := preload("res://tests/balance_report.gd")
const GAP := 0.7
const FIRST := 12
const SITUATIONS: Array[StringName] = [&"fence", &"tired", &"leg", &"body", &"guard", &"cornered", &"weary"]


func _init() -> void:
	var opt := { ai = "8", bots = "0", level = "-1", seed = "100", out = "", part = "0/1", read = "", off = "", habits = "" }
	for arg in OS.get_cmdline_user_args():
		opt[arg.get_slice("=", 0)] = arg.get_slice("=", 1)
	var rows: Array[Dictionary] = []
	if opt.read != "":
		for path: String in String(opt.read).split(","):
			for line in FileAccess.get_file_as_string(path).split("\n", false):
				rows.append(JSON.parse_string(line))
	else:
		var mind: Variant = load("res://scripts/ai/ai_mind.gd") if ResourceLoader.exists("res://scripts/ai/ai_mind.gd") else null
		if mind:
			for part: String in String(opt.off).split(",", false):
				mind.off[StringName(part)] = true
		rows = _run(opt)
	if opt.out != "":
		var f := FileAccess.open(opt.out, FileAccess.WRITE)
		for r in rows:
			f.store_line(JSON.stringify(r))
	else:
		_tables(rows)
	quit()


func _run(opt: Dictionary) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	var part := int(String(opt.part).get_slice("/", 0))
	var parts := maxi(1, int(String(opt.part).get_slice("/", 1)))
	var n := 0
	for lv in 3:
		if int(opt.level) >= 0 and lv != int(opt.level):
			continue
		for k in int(opt.ai):
			for a in IDS:
				for b in IDS:
					n += 1
					if n % parts == part:
						rows.append(_fight("ai", a, b, lv, int(opt.seed) + k))
		for k in int(opt.bots):
			for h in HABITS:
				if opt.habits != "" and not (String(h) in String(opt.habits).split(",")):
					continue
				for b in IDS:
					n += 1
					if n % parts == part:
						rows.append(_fight(String(h), &"striker", b, lv, int(opt.seed) + k))
	return rows


## What the opponent and the attacker himself look like when an attack begins.
static func _situation(d: AIDuel, me: AIDuel.Combatant, opp: AIDuel.Combatant) -> Array:
	return [
		d.bounds.distance_to_fence(opp.movement.x, opp.movement.z) < 1.6,
		opp.combat.stamina < 40.0,
		minf(opp.health.leg_l, opp.health.leg_r) < 65.0,
		opp.health.body < 65.0,
		opp.combat.guard > 0.5,
		d.bounds.distance_to_fence(me.movement.x, me.movement.z) < 1.3,
		me.combat.stamina < 45.0,
	]


func _fight(kind: String, a: StringName, b: StringName, lv: int, seed: int) -> Dictionary:
	var d := AIDuel.new(a, lv, b, lv, seed)
	if kind != "ai":
		var p := BalanceReport.Player.new(a, lv, seed)
		p.bot = TacticBots.Bot.new(StringName(kind), seed)
		p.grapple = d.combat.grapple
		d.ai_a = p
	d.rounds = FightManager.new()
	var r := { kind = kind, a = String(a), b = String(b), level = lv, thrown = [0, 0, 0], hits = [0, 0, 0], shoots = [0, 0, 0], downs = [0, 0, 0] }
	var attacks: Array = [[], []]  # per fighter: [strikes, situation]
	var last := [-9.0, -9.0]
	var was_shooting := false
	var rocked := [-9.0, -9.0]
	r.hurt = {}  # what a hurt fighter does first within 2 s
	while not d.combat.fight_over:
		d.step()
		d.rounds.skip()
		var third := mini(2, int(d.rounds.round_time / 60.0))
		for i in 2:
			var me := d.a if i == 0 else d.b
			var s := me.combat
			if s.strike != &"" and s.prev_elapsed == 0.0:
				if d.time - last[i] > GAP:
					attacks[i].append([[], _situation(d, me, d.b if i == 0 else d.a)])
				attacks[i][-1][0].append(String(s.strike) + ("_b" if s.level == &"body" else ""))
				if i == 0:
					r.thrown[third] += 1
			if rocked[i] < -1.0 and rocked[i] != -2.0 and (s.rocked or s.stun > 0.0 or s.body_hurt > 0.0) and s.g_state == &"" and not DamageSystem.is_down(s):
				rocked[i] = d.time
			elif rocked[i] >= 0.0:
				var what := ""
				if s.strike != &"" and s.prev_elapsed == 0.0:
					what = "strike"
				elif s.g_action in [&"clinch", &"shoot"]:
					what = "grab"
				elif DamageSystem.is_down(s) or s.g_state != &"" or d.combat.fight_over:
					what = "caught"
				elif d.time - rocked[i] > 2.0:
					what = "cover"
				if what != "":
					r.hurt[what] = r.hurt.get(what, 0) + 1
					rocked[i] = -2.0
			elif not (s.rocked or s.stun > 0.0 or s.body_hurt > 0.0):
				rocked[i] = -9.0
			if s.strike != &"":
				last[i] = d.time
		var shooting := d.combat.grapple.is_shooting(0)
		if shooting and not was_shooting:
			r.shoots[third] += 1
		was_shooting = shooting
		for e: CombatEvent in d.combat.events:
			if e.attacker == 0 and e.type == &"hit" and StrikeData.STRIKES.has(e.strike):
				r.hits[third] += 1
			elif e.attacker == 0 and e.type == &"takedown":
				r.downs[third] += 1
	r.attacks = attacks
	r.winner = d.combat.winner
	r.time = d.time
	return r


static func _effective(counts: Dictionary) -> float:
	var n := 0.0
	for k: Variant in counts:
		n += counts[k]
	var h := 0.0
	for k: Variant in counts:
		h -= counts[k] / n * log(counts[k] / n) / log(2.0)
	return pow(2.0, h)


## Mutual information in bit between a yes/no situation and the kind of strike.
static func _shared(kinds: Array, yes: Array) -> float:
	var joint := {}
	var by_kind := {}
	var ny := 0.0
	for i in kinds.size():
		by_kind[kinds[i]] = by_kind.get(kinds[i], 0.0) + 1.0
		if yes[i]:
			ny += 1.0
			joint[kinds[i]] = joint.get(kinds[i], 0.0) + 1.0
	var n := float(kinds.size())
	var h := 0.0
	for k: String in by_kind:
		for part: Array in [[joint.get(k, 0.0), ny], [by_kind[k] - joint.get(k, 0.0), n - ny]]:
			if part[0] > 0.0:
				h += part[0] / n * log(part[0] * n / (part[1] * by_kind[k])) / log(2.0)
	return h


func _tables(rows: Array[Dictionary]) -> void:
	for lv in 3:
		var at := rows.filter(func(r: Dictionary) -> bool: return int(r.level) == lv)
		if at.is_empty():
			continue
		print("== %s" % AIStyles.LEVEL_NAMES[lv])
		for id in IDS:
			_fighter(String(id), at.filter(func(r: Dictionary) -> bool: return r.kind == "ai"))
		var hurt := {}
		var sum := 0.0
		for r: Dictionary in at:
			if r.kind == "ai":
				for k: String in r.hurt:
					hurt[k] = hurt.get(k, 0.0) + r.hurt[k]
					sum += r.hurt[k]
		if sum > 0.0:
			var line := "  hurt (%d), first within 2 s:" % sum
			for k: String in ["strike", "grab", "cover", "caught"]:
				line += "  %s %.0f%%" % [k, 100.0 * hurt.get(k, 0.0) / sum]
			print(line)
		for h in HABITS:
			var of := at.filter(func(r: Dictionary) -> bool: return r.kind == String(h))
			if of.is_empty():
				continue
			var t := [0.0, 0.0, 0.0, 0.0]
			var td := [0.0, 0.0, 0.0, 0.0]
			for r: Dictionary in of:
				for k in 3:
					t[mini(k, 1) * 2] += float(r.thrown[k])
					t[mini(k, 1) * 2 + 1] += float(r.hits[k])
					td[mini(k, 1) * 2] += float(r.shoots[k])
					td[mini(k, 1) * 2 + 1] += float(r.downs[k])
			print("  habit %-9s %3d fights  wins %3.0f%%  %3.0fs  lands %2.0f%% (%2.0f%% first minute) | takedowns %2.0f%%, %2.0f%%" % [h, of.size(),
				100.0 * of.filter(func(r: Dictionary) -> bool: return int(r.winner) == 0).size() / of.size(),
				of.reduce(func(x: float, r: Dictionary) -> float: return x + float(r.time), 0.0) / of.size(),
				100.0 * (t[1] + t[3]) / maxf(1.0, t[0] + t[2]), 100.0 * t[1] / maxf(1.0, t[0]), 100.0 * td[1] / maxf(1.0, td[0]), 100.0 * td[3] / maxf(1.0, td[2])])


func _fighter(id: String, rows: Array) -> void:
	var varied := 0.0
	var fights := 0
	var same := 0
	var pairs := 0
	var strikes := 0
	var straight := 0
	var kinds := []
	var situations := []
	for r: Dictionary in rows:
		for i in 2:
			if (r.a if i == 0 else r.b) != id:
				continue
			var list: Array = r.attacks[i]
			var seen := {}
			for k in list.size():
				var key := ",".join(PackedStringArray(list[k][0]))
				if k < FIRST:
					seen[key] = seen.get(key, 0) + 1
				if k > 0:
					pairs += 1
					same += int(key == ",".join(PackedStringArray(list[k - 1][0])))
				for x: String in list[k][0]:
					strikes += 1
					straight += int(x in ["jab", "cross"])
					kinds.append(x)
					situations.append(list[k][1])
			if list.size() >= FIRST:
				varied += _effective(seen)
				fights += 1
	if kinds.is_empty():
		return
	var line := "  %-9s attacks %4.1f of %d (%d fights)  repeat %4.1f%%  jab/cross %2.0f%%  strikes %d | situation" % [id, varied / maxf(1.0, fights), FIRST,
		fights, 100.0 * same / maxf(1.0, pairs), 100.0 * straight / strikes, strikes]
	var rng := RandomNumberGenerator.new()
	rng.seed = 1
	var sum := 0.0
	for k in SITUATIONS.size():
		var yes := situations.map(func(s: Array) -> bool: return s[k])
		var real := _shared(kinds, yes)
		var chance := 0.0
		for t in 5:
			for i in range(yes.size() - 1, 0, -1):
				var j := rng.randi_range(0, i)
				var x: bool = yes[i]
				yes[i] = yes[j]
				yes[j] = x
			chance += _shared(kinds, yes) / 5.0
		sum += real - chance
		line += " %s %.0f" % [SITUATIONS[k], 1000.0 * (real - chance)]
	print(line + " = %.0f" % (1000.0 * sum))
