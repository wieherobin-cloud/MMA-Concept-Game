extends SceneTree
## Which submissions happen? AI-vs-AI fights over every archetype pair and difficulty: how often a
## hold is tried, locked, broken and tapped to, how long it is on, how the fights end.
##   godot --headless --path godot --script res://tests/submission_report.gd -- [fights=N] [part=K/N]
## fights: per pairing, corner and difficulty (default 8). part: only every Nth fight (several
## processes at once). read=A,B,... adds up the output files of the parts and prints the tables.
## The seeds are the same in every run, so two versions can be compared.

const PAIRS: Array = [[&"striker", &"wrestler"], [&"striker", &"bjj"], [&"wrestler", &"bjj"]]
## "neck": the guillotine that began standing, against a shot.
const SUBS: Array[StringName] = [&"rnc", &"americana", &"arm_triangle", &"armbar", &"guillotine", &"triangle", &"ankle_lock", &"neck"]
const LIMIT := 180.0


func _init() -> void:
	var fights := 8
	var part := 0
	var parts := 1
	var read := ""
	for arg in OS.get_cmdline_user_args():
		var v := arg.get_slice("=", 1)
		if arg.begins_with("fights="):
			fights = int(v)
		elif arg.begins_with("part="):
			part = int(v.get_slice("/", 0))
			parts = maxi(1, int(v.get_slice("/", 1)))
		elif arg.begins_with("read="):
			read = v
	if read != "":
		_tables(read.split(","))
		quit()
		return
	var n := 0
	for level in 3:
		for pair: Array in PAIRS:
			var t := {}
			for k in fights * 2:
				n += 1
				if n % parts == part % parts:
					_fight(t, pair, level, k)
			print("ROW %s %s-%s %s" % [AIStyles.LEVEL_NAMES[level], pair[0], pair[1], JSON.stringify(t)])
	quit()


static func _add(t: Dictionary, key: String, v := 1.0) -> void:
	t[key] = float(t.get(key, 0.0)) + v


func _fight(t: Dictionary, pair: Array, level: int, k: int) -> void:
	var first := k % 2  # both corners
	var d := AIDuel.new(pair[first], level, pair[1 - first], level, 100 + k)
	var g := d.combat.grapple
	var id: StringName = &""
	var locked := false
	var since := 0.0
	var tried := [false, false]
	var before: StringName = &""
	while not d.combat.fight_over and d.time < LIMIT:
		before = g.state
		d.step()
		if g.state == &"takedown" and before == &"" and g.action_of(1 - g.top) == &"pull":
			_add(t, "neck tried")
		for i in 2:
			var now := g.action_of(i) == &"choke_sink"
			if now and not tried[i]:
				_add(t, "%s tried" % (d.a if i == 0 else d.b).combat.g_sub)
			tried[i] = now
		if g.choke_active and not locked:
			since = d.time
			id = &"neck" if before == &"takedown" else g.sub
			_add(t, "%s locked" % id)
		if locked and not g.choke_active or d.combat.fight_over and d.combat.method == &"submission":
			var how := "tap" if d.combat.fight_over and d.combat.method == &"submission" else "broken"
			_add(t, "%s %s" % [id, how])
			_add(t, "%s %s_s" % [id, how], d.time - since)
		locked = g.choke_active
	_add(t, "fights")
	_add(t, "seconds", d.time)
	_add(t, String(d.combat.method) if d.combat.fight_over else "points")
	var w := d.combat.winner if d.combat.fight_over else d.points_winner()
	_add(t, "wins", 0.5 if w < 0 else (1.0 if w == first else 0.0))


func _tables(files: PackedStringArray) -> void:
	var rows := {}
	var order: Array[String] = []
	for f in files:
		for line in FileAccess.get_file_as_string(f).split("\n"):
			if not line.begins_with("ROW "):
				continue
			var p := line.split(" ", false, 3)
			for key: String in ["%-6s %s" % [p[1], p[2]], "%-6s all" % p[1]]:
				if not rows.has(key):
					rows[key] = {}
					order.append(key)
				var d: Dictionary = JSON.parse_string(p[3])
				for x: String in d:
					_add(rows[key], x, d[x])
	order.sort_custom(func(a: String, b: String) -> bool: return a.ends_with("all") and not b.ends_with("all"))
	print("== Fights: first one's wins, length, how they end")
	for key in order:
		var t: Dictionary = rows[key]
		var n: float = maxf(1.0, t.get("fights", 0.0))
		var line := "  %-26s %4d fights  wins %3d%%  %5.1fs " % [key, n, roundi(100.0 * t.get("wins", 0.0) / n), t.get("seconds", 0.0) / n]
		for m: String in ["ko", "tko", "submission", "points"]:
			line += "  %s %d%%" % [m, roundi(100.0 * t.get(m, 0.0) / n)]
		print(line)
	print("== Submissions per 100 fights: tried / locked / broken / tapped, seconds until broken / tapped")
	for key in order:
		if not key.ends_with("all"):
			continue
		var t: Dictionary = rows[key]
		var n: float = maxf(1.0, t.get("fights", 0.0)) / 100.0
		for st in SUBS:
			var br: float = t.get("%s broken" % st, 0.0)
			var tp: float = t.get("%s tap" % st, 0.0)
			print("  %-7s %-13s %5.1f %5.1f %5.1f %5.1f   %4.1fs %4.1fs" % [key.get_slice(" ", 0), String(st),
				t.get("%s tried" % st, 0.0) / n, t.get("%s locked" % st, 0.0) / n, br / n, tp / n,
				t.get("%s broken_s" % st, 0.0) / maxf(1.0, br), t.get("%s tap_s" % st, 0.0) / maxf(1.0, tp)])
