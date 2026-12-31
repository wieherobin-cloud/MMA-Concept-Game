extends SceneTree
## How stamina, damage and the judges' scores develop from round to round, AI against AI with every
## rule on. What the fighters bring into each round, what they do in it and how it is scored:
##   godot --headless --path godot --script res://tests/rounds_report.gd -- [rounds=5] [minutes=3]
##       [fights=4] [level=0|1|2] [seed=500]
## fights=N per pairing and corner (9 pairings). part=K/N and out=PATH: several processes at once,
## read=A,B,... prints the tables of their files.

const IDS: Array[StringName] = [&"striker", &"wrestler", &"bjj"]


func _init() -> void:
	var opt := { rounds = "5", minutes = "3", fights = "4", level = "-1", seed = "500", part = "0/1", out = "", read = "" }
	for arg in OS.get_cmdline_user_args():
		opt[arg.get_slice("=", 0)] = arg.get_slice("=", 1)
	var rows: Array[Dictionary] = []
	if opt.read != "":
		for path: String in String(opt.read).split(","):
			for line in FileAccess.get_file_as_string(path).split("\n", false):
				rows.append(JSON.parse_string(line))
	else:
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
		for k in int(opt.fights):
			for a in IDS:
				for b in IDS:
					n += 1
					if n % parts == part:
						rows.append(_fight(a, b, lv, int(opt.seed) + k, int(opt.rounds), float(opt.minutes) * 60.0))
	return rows


func _fight(a: StringName, b: StringName, lv: int, seed: int, rounds: int, seconds: float) -> Dictionary:
	var d := AIDuel.new(a, lv, b, lv, seed)
	var m := FightManager.new()
	m.rounds = rounds
	m.round_seconds = seconds
	d.rounds = m
	var list: Array[Dictionary] = [_begin(d)]
	while not d.combat.fight_over:
		var landed: int = d.landed[0] + d.landed[1]
		var live := m.live()
		d.step()
		m.skip()
		var r: Dictionary = list[-1]
		r.landed += d.landed[0] + d.landed[1] - landed
		if live:
			r.time += AIDuel.DT
			r.tired += float(d.a.combat.stamina < 25.0) + float(d.b.combat.stamina < 25.0)
		if m.event == FightManager.BREAK or m.event == &"decision":
			r.scores = []
			for j in Scorecard.JUDGES:
				var s := m.card.round_score(m.round_no - 1, j)
				r.scores.append([s.x, s.y])
		elif m.event == FightManager.ROUND:
			list.append(_begin(d))
	return { a = String(a), b = String(b), level = lv, winner = d.combat.winner, method = String(d.combat.method),
		verdict = m.card.verdict_text() if d.combat.method == &"decision" else "", rounds = list }


## What both bring into the round.
func _begin(d: AIDuel) -> Dictionary:
	var r := { landed = 0, time = 0.0, tired = 0.0, stamina = [], most = [], head = [], body = [], legs = [] }
	for c: AIDuel.Combatant in [d.a, d.b]:
		r.stamina.append(c.combat.stamina)
		r.most.append(c.combat.max_stamina)
		r.head.append(c.health.head)
		r.body.append(c.health.body)
		r.legs.append(minf(c.health.leg_l, c.health.leg_r))
	return r


static func _mean(of: Array, key: String) -> float:
	var sum := 0.0
	var n := 0
	for r: Dictionary in of:
		for v: float in r[key]:
			sum += v
			n += 1
	return sum / maxf(1.0, n)


func _tables(rows: Array[Dictionary]) -> void:
	for lv in 3:
		var at := rows.filter(func(r: Dictionary) -> bool: return int(r.level) == lv)
		if at.is_empty():
			continue
		var judged := at.filter(func(r: Dictionary) -> bool: return r.method == "decision")
		var verdicts := {}
		for r: Dictionary in judged:
			verdicts[r.verdict] = int(verdicts.get(r.verdict, 0)) + 1
		print("== %s: %d fights, %d to the judges %s" % [AIStyles.LEVEL_NAMES[lv], at.size(), judged.size(), verdicts])
		for k in 5:
			var of: Array[Dictionary] = []
			var ended := 0
			var close := 0
			var one_sided := 0
			var even := 0
			var scored := 0
			var apart := 0
			for r: Dictionary in at:
				if r.rounds.size() <= k:
					continue
				var q: Dictionary = r.rounds[k]
				of.append(q)
				ended += int(r.rounds.size() == k + 1 and r.method != "decision")
				if not q.has("scores"):
					continue
				scored += 1
				var by := []
				for s: Array in q.scores:
					by.append(int(s[0]) - int(s[1]))
				apart += int(by.min() != by.max())
				by.sort()
				close += int(absi(by[1]) == 1)
				one_sided += int(absi(by[1]) >= 2)
				even += int(by[1] == 0)
			if of.is_empty():
				continue
			var time := 0.0
			var landed := 0.0
			var tired := 0.0
			for q in of:
				time += float(q.time)
				landed += float(q.landed)
				tired += float(q.tired)
			print("  round %d: %3d fights, %3d end in it | start: stamina %3.0f of %3.0f, head %3.0f, body %3.0f, legs %3.0f | %4.1f hits a minute, under 25 stamina %2.0f %% of the time | %d x 10-9, %d x 10-8, %d x 10-10, judges differ in %d of %d" % [
				k + 1, of.size(), ended, _mean(of, "stamina"), _mean(of, "most"), _mean(of, "head"), _mean(of, "body"), _mean(of, "legs"),
				landed / time * 60.0, 100.0 * tired * AIDuel.DT / (2.0 * time), close, one_sided, even, apart, scored])
