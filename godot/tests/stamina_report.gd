extends SceneTree
## What does an empty tank cost? Script players against the AI, and AI against AI, sorted by the
## stamina the fighters had (docs/ausdauer_auswertung.md).
##   Godot --headless --path godot --script res://tests/stamina_report.gd [-- fights=N]
## Options: fights=N per pairing (default 12), time=S time limit (180), level=0|1|2 one difficulty
##   only, only=players|ai one half only, bots=hammer,paced,... (BOTS), red=striker (the script
##   player's fighter), csv=PATH writes the raw sums, part=K/N runs every Nth fight (several
##   processes at once), read=A,B,... sums up such files instead of fighting.
## Fighters, seeds and corners are the same in every run, so two versions can be compared.
##
## The script players press buttons like a person: they walk in and
##   hammer   cross, hook, cross, hook ... without a pause, whatever the stamina says
##   paced    the same two strikes in threes, then a step back until PACED_FRESH stamina is there;
##            on the ground it moves only with PACED_GROUND stamina
##   mash     any strike at all without a pause
##   jab / head_kick / body   one button only (body: jabs to the body)

const DT := 1.0 / 60.0
const IDS: Array[StringName] = [&"striker", &"wrestler", &"bjj"]
const BOTS: Array[StringName] = [&"hammer", &"paced", &"mash", &"jab", &"head_kick", &"body"]
## A key press every so often (s): about five a second, more than any strike takes.
const PRESS := 0.2
const PACED_FRESH := 60.0
const PACED_GROUND := 25.0
## Upper ends of the stamina bands: empty, spent, tired, fresh.
const BANDS: Array[float] = [10.0, 25.0, 50.0, 1000.0]
const BAND_NAMES: Array[String] = ["0-10", "10-25", "25-50", "50+"]
const FIELDS: Array[String] = ["bot", "blue", "level", "seed", "time", "winner", "method",
	"t0", "t1", "t2", "t3", "n0", "n1", "n2", "n3", "h0", "h1", "h2", "h3", "d0", "d1", "d2", "d3",
	"l0", "l1", "l2", "l3", "o0", "o1", "o2", "o3", "landed", "taken", "dealt", "low_since"]


class Bot:
	extends RefCounted
	var kind: StringName
	var t := 0.0
	var next := 0.0
	var i := 0
	var left := 3
	var resting := false
	var rng := RandomNumberGenerator.new()

	func _init(k: StringName, seed: int) -> void:
		kind = k
		rng.seed = seed

	func step(me: Variant, op: Variant, g: GrappleSystem) -> void:
		t += DT
		var c: CombatCommands = me.commands
		c.strike = &""
		c.grapple = &""
		c.evade = &""
		c.block = false
		c.body_level = false
		var dx: float = op.movement.x - me.movement.x
		var dz: float = op.movement.z - me.movement.z
		var d := maxf(sqrt(dx * dx + dz * dz), 0.01)
		me.intent.set_to(0.0, 0.0)
		if g.active() or g.is_shooting(1):
			# The same sensible button now and then for every script player.
			if t >= next and (kind != &"paced" or me.combat.stamina >= PACED_GROUND or g.is_shooting(1) or g.choke_active):
				next = t + rng.randf_range(0.35, 0.7)
				c.grapple = &"takedown" if g.is_shooting(1) else &"advance"
			return
		var s: FighterCombatState = me.combat
		if kind == &"paced":
			if left <= 0 and s.strike == &"":
				resting = true
			if resting and s.stamina >= minf(PACED_FRESH, 0.95 * s.max_stamina):
				resting = false
				left = 3
		var want := 1.25 if kind == &"head_kick" else 1.0
		var go := 1.0 if d > want else 0.0
		if resting:
			go = -1.0 if d < 2.0 else 0.0
			c.block = d < 1.6
		me.intent.set_to(dx / d * go, dz / d * go)
		if resting or t < next or d > (1.4 if kind == &"head_kick" else 1.3) or DamageSystem.is_down(op.combat):
			return
		next = t + PRESS
		match kind:
			&"hammer":
				c.strike = &"cross" if i % 2 == 0 else &"lead_hook"
				# The next one only when this one has come out.
				if s.queued == &"":
					i += 1
			&"paced":
				if s.queued == &"" and (s.strike == &"" or StrikeSystem.can_start_queued(s)):
					c.strike = &"cross" if i % 2 == 0 else &"lead_hook"
					i += 1
					left -= 1
				else:
					next = t
			&"mash":
				c.strike = StrikeData.STRIKE_IDS[rng.randi() % StrikeData.STRIKE_IDS.size()]
			&"body":
				c.strike = &"jab"
				c.body_level = true
			_:
				c.strike = kind


func _init() -> void:
	var fights := 12
	var limit := 180.0
	var level := -1
	var only := ""
	var red: StringName = &"striker"
	var bots := BOTS.duplicate()
	var part := 0
	var parts := 1
	var csv := ""
	var rows: Array[Dictionary] = []
	for arg in OS.get_cmdline_user_args():
		var v := arg.get_slice("=", 1)
		match arg.get_slice("=", 0):
			"fights": fights = int(v)
			"time": limit = float(v)
			"level": level = int(v)
			"only": only = v
			"red": red = StringName(v)
			"bots":
				bots.clear()
				for b in v.split(","):
					bots.append(StringName(b))
			"csv": csv = v
			"part":
				part = int(v.get_slice("/", 0))
				parts = maxi(1, int(v.get_slice("/", 1)))
			"read":
				for path in v.split(","):
					_read(path, rows)
	if rows.is_empty():
		var n := 0
		for lv in 3:
			if level >= 0 and lv != level:
				continue
			for blue in IDS:
				for s in fights:
					for bot in bots:
						if only != "ai":
							if n % parts == part:
								rows.append(_fight(bot, red, blue, lv, 6000 + s, limit))
							n += 1
					if only != "players":
						for r in IDS:
							if n % parts == part:
								rows.append(_fight(&"", r, blue, lv, 4000 + s, limit))
							n += 1
	if csv != "":
		_write(csv, rows)
	_summary(rows, bots)
	quit()


## One fight. Per stamina band of the red corner: seconds on the feet (t), strikes thrown (n) and
## landed clean (h), damage of those (d), their length in s (l); o = seconds of the blue corner.
func _fight(bot: StringName, red: StringName, blue: StringName, level: int, seed: int, limit: float) -> Dictionary:
	var D := AIDuel.new(red, level, blue, level, seed)
	var sys := D.combat
	var a := D.a
	var b := D.b
	var script: Bot = Bot.new(bot, seed) if bot != &"" else null
	var r := {bot = String(bot) if bot != &"" else "ai", blue = blue, level = level, seed = seed, landed = 0, taken = 0,
		dealt = 0.0, low_since = 0.0}
	for k in 4:
		for f: String in ["t", "n", "h", "d", "l", "o"]:
			r[f + str(k)] = 0.0
	var thrown_at := 3
	while not sys.fight_over and D.time < limit:
		var before := _band(a.combat.stamina)
		if script:
			_step(D, script)
		else:
			D.step()
		r["t%d" % _band(a.combat.stamina)] += DT
		r["o%d" % _band(b.combat.stamina)] += DT
		var s := a.combat
		if s.strike != &"" and s.prev_elapsed == 0.0:
			thrown_at = before
			r["n%d" % before] += 1
			r["l%d" % before] += StrikeData.strike_duration(s.def, s.time_scale)
		for e: CombatEvent in sys.events:
			if e.type != &"hit":
				continue
			if e.attacker == 0:
				r.landed += 1
				r.dealt += e.damage
				if StrikeData.STRIKES.has(e.strike):
					r["h%d" % thrown_at] += 1
					r["d%d" % thrown_at] += e.damage
			else:
				r.taken += 1
	r.time = D.time
	r.winner = sys.winner if sys.fight_over else -1
	r.method = String(sys.method) if sys.fight_over else "points"
	return r


## AIDuel.step() with the script player in the red corner.
func _step(D: AIDuel, script: Bot) -> void:
	D.time += DT
	var a := D.a
	var b := D.b
	script.step(a, b, D.combat.grapple)
	D.ai_b.step(DT, b, a, D.bounds, b.intent, D.combat.fight_over)
	D.combat.pre_step(DT, a, b)
	a.movement.step(DT, a.intent, b.movement.x, b.movement.z, a.modifiers)
	b.movement.step(DT, b.intent, a.movement.x, a.movement.z, b.modifiers)
	for i in 2:
		FighterMovement.separate_fighters(a.movement, b.movement)
		D.bounds.constrain(a.movement)
		D.bounds.constrain(b.movement)
	D.combat.post_step(DT, a, b)


static func _band(stamina: float) -> int:
	for k in 3:
		if stamina < BANDS[k]:
			return k
	return 3


func _summary(rows: Array[Dictionary], bots: Array[StringName]) -> void:
	for lv in 3:
		var of_level := rows.filter(func(r: Dictionary) -> bool: return int(r.level) == lv)
		if of_level.is_empty():
			continue
		print("== %s" % AIStyles.LEVEL_NAMES[lv])
		for bot: String in Array(bots).map(func(b: StringName) -> String: return String(b)) + ["ai"]:
			var of_bot := of_level.filter(func(r: Dictionary) -> bool: return r.bot == bot)
			if of_bot.is_empty():
				continue
			_line(bot, of_bot)
			if bot == "ai":
				continue
			for blue in IDS:
				_line("  vs " + blue, of_bot.filter(func(r: Dictionary) -> bool: return r.blue == String(blue)))
	print("== Red corner by its stamina when the strike started: thrown per s / length / clean hits / damage per hit")
	for bot: String in Array(bots).map(func(b: StringName) -> String: return String(b)) + ["ai"]:
		var of := rows.filter(func(r: Dictionary) -> bool: return r.bot == bot)
		if of.is_empty():
			continue
		var line := "  %-10s" % bot
		for k in 4:
			var n := maxf(1.0, _sum(of, "n%d" % k))
			var h := maxf(1.0, _sum(of, "h%d" % k))
			line += " | %s: %.1f/s %.2fs %3.0f%% %4.1f" % [BAND_NAMES[k], _sum(of, "n%d" % k) / maxf(0.1, _sum(of, "t%d" % k)),
				_sum(of, "l%d" % k) / n, 100.0 * _sum(of, "h%d" % k) / n, _sum(of, "d%d" % k) / h]
		print(line)


func _line(name: String, of: Array[Dictionary]) -> void:
	if of.is_empty():
		return
	var n := float(of.size())
	var wins := of.filter(func(r: Dictionary) -> bool: return int(r.winner) == 0).size()
	var lost := of.filter(func(r: Dictionary) -> bool: return int(r.winner) == 1).size()
	var won := of.filter(func(r: Dictionary) -> bool: return int(r.winner) == 0)
	var total := maxf(0.1, _sum(of, "time"))
	var line := "  %-13s %3d  won %3.0f%% lost %3.0f%%  avg %5.1fs (wins %5.1fs)  landed %4.1f taken %4.1f dealt %5.0f | red" % [name, of.size(),
		100.0 * wins / n, 100.0 * lost / n, total / n, _sum(won, "time") / maxf(1.0, wins), _sum(of, "landed") / n, _sum(of, "taken") / n, _sum(of, "dealt") / n]
	for k in 4:
		line += " %s %2.0f%%" % [BAND_NAMES[k], 100.0 * _sum(of, "t%d" % k) / total]
	line += " | blue"
	for k in 4:
		line += " %2.0f%%" % (100.0 * _sum(of, "o%d" % k) / total)
	print(line)


static func _sum(rows: Array[Dictionary], key: String) -> float:
	var sum := 0.0
	for r in rows:
		sum += float(r[key])
	return sum


func _write(path: String, rows: Array[Dictionary]) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_csv_line(PackedStringArray(FIELDS))
	for r in rows:
		var line := PackedStringArray()
		for k in FIELDS:
			line.append(str(r[k]))
		f.store_csv_line(line)


func _read(path: String, rows: Array[Dictionary]) -> void:
	var f := FileAccess.open(path, FileAccess.READ)
	var header := f.get_csv_line()
	while not f.eof_reached():
		var line := f.get_csv_line()
		if line.size() < header.size():
			continue
		var r := {}
		for i in header.size():
			r[header[i]] = line[i].to_float() if line[i].is_valid_float() else line[i]
		rows.append(r)
