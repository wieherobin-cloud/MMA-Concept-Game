extends SceneTree
## What happens in the clinch? AI-vs-AI fights over every archetype pair and difficulty: how long
## the clinches last, how they end, how much of them is spent at the fence, who wins the fights.
##   godot --headless --path godot --script res://tests/clinch_report.gd -- [fights=N] [part=K/N]
## fights: per pairing, corner and difficulty (default 4). part: only every Nth fight (several
## processes at once). The seeds are the same in every run, so two versions can be compared.

const PAIRS: Array = [[&"striker", &"wrestler"], [&"striker", &"bjj"], [&"wrestler", &"bjj"]]
const LIMIT := 180.0


func _init() -> void:
	var fights := 4
	var part := 0
	var parts := 1
	for arg in OS.get_cmdline_user_args():
		var v := arg.get_slice("=", 1)
		if arg.begins_with("fights="):
			fights = int(v)
		elif arg.begins_with("part="):
			part = int(v.get_slice("/", 0))
			parts = maxi(1, int(v.get_slice("/", 1)))
	var n := 0
	for level in 3:
		for pair: Array in PAIRS:
			var t := { fights = 0, wins = 0, draws = 0, fight_s = 0.0, clinches = 0, clinch_s = 0.0, short = 0, cage_s = 0.0,
				pinned = 0, hits = 0, trip = 0, legs = 0, legs_no = 0, brk = 0, ref = 0, other = 0, turn = 0, ko = 0, tko = 0, submission = 0 }
			for k in fights * 2:
				n += 1
				if n % parts != part % parts:
					continue
				_fight(t, pair, level, k)
			# One line per pairing, to be added up by whoever ran several parts.
			print("ROW %s %s-%s %s" % [AIStyles.LEVEL_NAMES[level], pair[0], pair[1], JSON.stringify(t)])
	quit()


func _fight(t: Dictionary, pair: Array, level: int, k: int) -> void:
	var first := k % 2  # both corners
	var d := AIDuel.new(pair[first], level, pair[1 - first], level, 100 + k)
	var g := d.combat.grapple
	var since := -1.0
	while not d.combat.fight_over and d.time < LIMIT:
		var was := g.state
		d.step()
		if g.state == &"clinch":
			if was != &"clinch":
				since = d.time
				t.clinches += 1
			t.clinch_s += AIDuel.DT
			if g.get(&"cage") != null and int(g.get(&"cage")) >= 0:
				t.cage_s += AIDuel.DT
		var how := "other"
		for e: CombatEvent in d.combat.events:
			match e.type:
				&"cage": t.pinned += 1
				&"turn": t.turn += 1
				&"takedown": how = "legs" if g._legs != 0 else "trip"
				&"denied", &"held":
					if e.strike == &"legs":
						t.legs_no += 1
				&"clinch_break": how = "ref" if e.attacker < 0 else "brk"
				&"hit":
					if was == &"clinch":
						t.hits += 1
		if was == &"clinch" and g.state != &"clinch":
			t[how] += 1
			if d.time - since < 2.0:
				t.short += 1
	t.fights += 1
	t.fight_s += d.time
	if d.combat.fight_over:
		t[String(d.combat.method)] += 1
	var w := d.combat.winner if d.combat.fight_over else d.points_winner()
	if w < 0:
		t.draws += 1
	elif w == first:
		t.wins += 1
