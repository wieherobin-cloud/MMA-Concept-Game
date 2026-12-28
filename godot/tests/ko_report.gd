extends SceneTree
## How do fights end? AI-vs-AI fights over every archetype pair and difficulty, sorted by the
## cause of the finish (KO by a hard or a light hit, third knockdown, stoppage on the feet or on the
## ground, submission, points), with the hit that ended it and the knockdowns on the way.
##   Godot --headless --path godot --script res://tests/ko_report.gd [-- fights=N]
## Options: fights=N per pairing and difficulty (default 4: 108 fights, about a minute),
##   time=S time limit (180), level=0|1|2 one difficulty only, csv=PATH also writes one line per
##   fight, part=K/N runs only every Nth fight (several processes at once), read=A,B,... sums up
##   such files instead of fighting.
## Fighters, seeds and corners are the same in every run, so two versions can be compared.

const IDS: Array[StringName] = [&"striker", &"wrestler", &"bjj"]
## A knockout hit / a knockdown head hit below this is a light one here, whatever the rules say (so
## old versions compare).
const HARD_DAMAGE := 7.0
const HARD_DOWN_DAMAGE := 6.0
const FIELDS: Array[String] = ["red", "blue", "level", "seed", "time", "cause", "winner", "strike",
	"damage", "counter", "head_before", "stamina_before", "rocked", "downs", "min_feet", "down_light"]
const CAUSES := {
	"ko_hard": "KO, hard clean hit",
	"ko_light": "KO, light hit (below %.0f damage)" % HARD_DAMAGE,
	"tko_downs": "TKO, third knockdown",
	"tko_stand": "TKO, stopped on the feet",
	"tko_ground": "TKO, stopped on the ground",
	"submission": "Submission",
	"points": "No finish (time limit)",
}


func _init() -> void:
	var fights := 4
	var limit := 180.0
	var level := -1
	var part := 0
	var parts := 1
	var csv := ""
	var rows: Array[Dictionary] = []
	for arg in OS.get_cmdline_user_args():
		var v := arg.get_slice("=", 1)
		match arg.get_slice("=", 0):
			"fights":
				fights = int(v)
			"time":
				limit = float(v)
			"level":
				level = int(v)
			"csv":
				csv = v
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
			for red in IDS:
				for blue in IDS:
					for s in fights:
						if n % parts == part:
							rows.append(_fight(red, blue, lv, 4000 + s, limit))
						n += 1
	if csv != "":
		_write(csv, rows)
	_summary(rows)
	quit()


## One fight; `cause` is a key of CAUSES. The *_before values are the loser's just before the
## step that ended it, `min_feet` the shortest time (s) anyone stood between two knockdowns.
func _fight(red: StringName, blue: StringName, level: int, seed: int, limit: float) -> Dictionary:
	var duel := AIDuel.new(red, level, blue, level, seed)
	var sys := duel.combat
	var both: Array[AIDuel.Combatant] = [duel.a, duel.b]
	var head := [100.0, 100.0]
	var stamina := [100.0, 100.0]
	var rocked := [false, false]
	var up_since := [-INF, -INF]
	var was_down := [false, false]
	var r := {red = red, blue = blue, level = level, seed = seed, cause = "points", winner = -1, strike = "",
		damage = 0.0, counter = false, head_before = 0.0, stamina_before = 0.0, rocked = false,
		downs = 0, min_feet = INF, down_light = 0}
	while not sys.fight_over and duel.time < limit:
		for i in 2:
			head[i] = both[i].health.head
			stamina[i] = both[i].combat.stamina
			rocked[i] = both[i].combat.rocked
		var ground := sys.grapple.on_ground()
		duel.step()
		for e: CombatEvent in sys.events:
			if e.type == &"knockdown":
				var d := 1 - e.attacker
				r.downs += 1
				r.min_feet = minf(r.min_feet, duel.time - up_since[d])
				if e.zone == &"head" and e.damage < HARD_DOWN_DAMAGE:
					r.down_light += 1
			elif e.type == &"ko" or e.type == &"tko":
				var l := 1 - e.attacker
				if e.type == &"tko":
					r.cause = "tko_ground" if ground else "tko_stand"
					if both[l].combat.knockdowns >= DamageSystem.MAX_KNOCKDOWNS:
						r.cause = "tko_downs"
				else:
					r.cause = "ko_hard" if e.damage >= HARD_DAMAGE else "ko_light"
				r.strike = e.strike
				r.damage = e.damage
				r.counter = e.counter
				r.head_before = head[l]
				r.stamina_before = stamina[l]
				r.rocked = rocked[l]
		for i in 2:
			var down := both[i].combat.down_state != &""
			if was_down[i] and not down:
				up_since[i] = duel.time
			was_down[i] = down
	if sys.method == &"submission":
		r.cause = "submission"
	r.time = duel.time
	r.winner = sys.winner if sys.fight_over else duel.points_winner()
	return r


func _summary(rows: Array[Dictionary]) -> void:
	var n := maxi(1, rows.size())
	print("== %d fights: how they ended" % rows.size())
	for key: String in CAUSES:
		var of := rows.filter(func(r: Dictionary) -> bool: return r.cause == key)
		var line := "  %-32s %4d  %5.1f %%" % [CAUSES[key], of.size(), 100.0 * of.size() / n]
		if of.size() > 0 and (key.begins_with("ko") or key.begins_with("tko")):
			line += "   damage %4.1f  head before %3.0f  stamina %3.0f  rocked %3.0f %%  counter %3.0f %%" % [
				_mean(of, "damage"), _mean(of, "head_before"), _mean(of, "stamina_before"),
				100.0 * _mean(of, "rocked"), 100.0 * _mean(of, "counter")]
		print(line)
	print("== Length and difficulty")
	for lv in 3:
		var of := rows.filter(func(r: Dictionary) -> bool: return r.level == lv)
		if of.is_empty():
			continue
		var line := "  %-7s %4d fights  avg %5.1f s " % [AIStyles.LEVEL_NAMES[lv], of.size(), _mean(of, "time")]
		for key: String in CAUSES:
			var c := of.filter(func(r: Dictionary) -> bool: return r.cause == key).size()
			line += "  %s %d" % [key, c]
		print(line)
	print("== Strikes that ended a fight by KO")
	var by := {}
	for r in rows:
		if r.cause.begins_with("ko"):
			var name := "%s%s" % ["counter " if r.counter else "", r.strike]
			by[name] = int(by.get(name, 0)) + 1
	var names := by.keys()
	names.sort_custom(func(a: String, b: String) -> bool: return by[a] > by[b])
	for name: String in names:
		print("  %-24s %4d" % [name, by[name]])
	var downs := 0
	var light := 0
	var feet := INF
	for r in rows:
		downs += int(r.downs)
		light += int(r.down_light)
		feet = minf(feet, float(r.min_feet))
	print("== Knockdowns: %d (%.2f per fight), %d by a light head hit, shortest time on the feet between two: %s" % [
		downs, float(downs) / n, light, "-" if is_inf(feet) else "%.1f s" % feet])


static func _mean(rows: Array[Dictionary], key: String) -> float:
	var sum := 0.0
	for r in rows:
		sum += float(r[key])
	return sum / maxf(1.0, rows.size())


func _write(path: String, rows: Array[Dictionary]) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_csv_line(PackedStringArray(FIELDS))
	for r in rows:
		var line := PackedStringArray()
		for k in FIELDS:
			line.append(str(int(r[k]) if r[k] is bool else r[k]))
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
		if r.min_feet is String:
			r.min_feet = INF  # nobody was knocked down twice
		rows.append(r)
