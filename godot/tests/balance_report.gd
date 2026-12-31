extends SceneTree
## Balance of the AI over whole fights: three rounds, breaks and the judges, with every rule on.
##   godot --headless --path godot --script res://tests/balance_report.gd -- [ai=N] [players=N] [ladder=N]
## ai=N: AI against AI, N fights per pairing, corner and difficulty (default 8, 0 = none)
## players=N: script players (red striker) against each AI, N fights per opponent and difficulty (default 0)
## ladder=N: the same fighter at two difficulties, N per fighter, corner and pair of levels (default 0)
## level=0|1|2: one difficulty only. bots=smart,hammer,...: only these script players.
## seed=N: first seed (default 100); use others to check that a tuning is not made for these fights.
## out=PATH writes one JSON line per fight, part=K/N runs every Nth fight (several processes at once),
## read=A,B,... prints the tables of such files.
## The seeds are the same in every run, so two versions can be compared.

const IDS: Array[StringName] = [&"striker", &"wrestler", &"bjj"]
const METHODS: Array[String] = ["ko", "tko", "submission", "decision", "draw"]
## Script players: from tests/stamina_report.gd (beginners) and tests/ai_tactics.gd (thinking ones).
const SIMPLE: Array[StringName] = [&"hammer", &"mash", &"paced", &"head_kick", &"jab", &"body"]
const TACTICS: Array[StringName] = [&"smart", &"react", &"onetwo", &"legkick", &"front_kick", &"spin_kick", &"superman", &"takedown"]
const SimpleBots := preload("res://tests/stamina_report.gd")
const TacticBots := preload("res://tests/ai_tactics.gd")


## A script player in the place of an AI, so that the whole fight runs exactly like AI against AI.
class Player:
	extends AIController
	var bot: Variant
	var simple := false
	var grapple: GrappleSystem

	var press := 0.0
	var seen := 0.0
	var side: StringName = &""
	var shot := 0.0
	var sprawls := false

	func step(dt: float, me: Variant, opp: Variant, _bounds: OctagonBounds, _intent: MoveIntent, fight_over: bool) -> void:
		if simple:
			bot.step(me, opp, grapple)
		else:
			bot.step(me, opp, Vector2(me.movement.x - opp.movement.x, me.movement.z - opp.movement.z).length(), grapple)
		if grapple.active() or grapple.is_shooting(1):
			_grapple(dt, me, opp)
		if fight_over:
			me.commands.strike = &""
			me.commands.grapple = &""
			me.commands.block = false
			me.intent.set_to(0.0, 0.0)

	## What the older scripts leave out: caught in a submission everybody hammers the button (the
	## beginners 3.5 times a second, the others 5), and the attentive ones (smart, react) block
	## every other transition, 0.3 s after it starts, sprawl, break
	## the clinch, and on their back they cover up and rest instead of wearing themselves out.
	func _grapple(dt: float, me: Variant, opp: Variant) -> void:
		var c: CombatCommands = me.commands
		c.deny = &""
		if me.combat.g_choke > 0.0 and grapple.choker() >= 0 and GrappleData.sub_role(me.combat.g_state) != me.combat.g_role:
			press -= dt
			c.strike = &""
			c.grapple = &""
			c.block = true
			if press <= 0.0:
				press += 1.0 / (3.5 if simple else 5.0)
				c.grapple = &"advance"
			return
		press = 0.0
		# On his back in the guard the button that helps is the one for getting up.
		if me.combat.g_state == &"guard" and me.combat.g_role == &"bottom" and c.grapple != &"":
			c.grapple = &"clinch"
		if not (bot.kind in [&"smart", &"react"]):
			return
		# Sprawls on 60 % of the shoots and trips, 0.25 s after they start; breaks a clinch.
		var act: StringName = opp.combat.g_action
		if act == &"shoot" or act == &"trip" or act == &"legs":
			if shot == 0.0:
				sprawls = bot.rng.randf() < 0.6
			shot += dt
			c.grapple = &"takedown" if sprawls and shot >= 0.25 and shot - dt < 0.25 else &""
			return
		shot = 0.0
		if me.combat.g_state == &"clinch" and c.grapple != &"":
			c.grapple = &"clinch"
		# Does not wear himself out with one attempt after the other.
		if me.combat.g_state != &"" and me.combat.stamina < 25.0:
			c.grapple = &""
		# Covers up on his back while he does nothing else.
		if me.combat.g_role == &"bottom" and me.combat.g_action == &"" and c.grapple == &"" and me.combat.stamina > 25.0:
			c.block = true
		if opp.combat.g_dir == &"":
			seen = 0.0
			side = &""
			return
		if seen == 0.0:
			side = opp.combat.g_dir if bot.rng.randf() < 0.5 else &""
		seen += dt
		if seen >= 0.3 and side != &"" and me.combat.g_action == &"":
			c.block = true
			c.deny = side
			c.grapple = &""

	func reset(_seed: int) -> void:
		pass


func _init() -> void:
	var opt := { ai = "8", players = "0", ladder = "0", level = "-1", bots = "", seed = "100", out = "", part = "0/1", read = "" }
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
	var seed := int(opt.seed)
	var bots: Array[StringName] = []
	for b: StringName in SIMPLE + TACTICS:
		if opt.bots == "" or String(b) in String(opt.bots).split(","):
			bots.append(b)
	var n := 0
	for lv in 3:
		if int(opt.level) >= 0 and lv != int(opt.level):
			continue
		for k in int(opt.ai):
			for a in IDS:
				for b in IDS:
					n += 1
					if n % parts == part:
						rows.append(_fight("ai", a, lv, b, lv, seed + k))
		for k in int(opt.players):
			for bot in bots:
				for b in IDS:
					n += 1
					if n % parts == part:
						rows.append(_fight(String(bot), &"striker", lv, b, lv, seed + k))
	for k in int(opt.ladder):
		for id in IDS:
			for pair: Array in [[1, 0], [2, 1], [2, 0]]:
				for corner in 2:
					n += 1
					if n % parts == part:
						var r := _fight("ladder", id, pair[corner], id, pair[1 - corner], seed + k)
						r.better = pair[0]
						r.worse = pair[1]
						r.better_won = 0.5 if r.winner < 0 else (1.0 if int(r.winner) == corner else 0.0)
						rows.append(r)
	return rows


func _fight(kind: String, a: StringName, la: int, b: StringName, lb: int, seed: int) -> Dictionary:
	var d := AIDuel.new(a, la, b, lb, seed)
	if kind != "ai" and kind != "ladder":
		var p := Player.new(a, la, seed)
		p.simple = StringName(kind) in SIMPLE
		p.bot = SimpleBots.Bot.new(StringName(kind), seed) if p.simple else TacticBots.Bot.new(StringName(kind), seed)
		p.grapple = d.combat.grapple
		d.ai_a = p
	d.rounds = FightManager.new()
	var r := { kind = kind, a = String(a), b = String(b), level = lb, la = la, seed = seed, rocked = 0, downs = 0, followed = 0, locks = 0,
		tap = 0.0 }
	var hurt := [false, false]
	var hurt_t := [0.0, 0.0]
	var hits := [0, 0]
	var locked_at := 0.0
	var was_locked := false
	while not d.combat.fight_over:
		d.step()
		d.rounds.skip()
		if d.combat.grapple.choke_active and not was_locked:
			r.locks += 1
			locked_at = d.time
		was_locked = d.combat.grapple.choke_active
		# How a hurt opponent is dealt with: at least two more hits within 3 s, or the end.
		for i in 2:
			var s: FighterCombatState = (d.b if i == 0 else d.a).combat
			var now := s.rocked or DamageSystem.is_down(s)
			if now and not hurt[i] and d.time > hurt_t[i] + 3.0:
				r.rocked += 1
				hurt_t[i] = d.time
				hits[i] = 0
			hurt[i] = now
		for e: CombatEvent in d.combat.events:
			if e.type == &"hit" and e.attacker >= 0 and hurt_t[e.attacker] > 0.0 and d.time - hurt_t[e.attacker] <= 3.0:
				hits[e.attacker] += 1
				if hits[e.attacker] == 2:
					r.followed += 1
	r.time = d.time
	r.round = d.rounds.round_no
	r.winner = d.combat.winner
	r.method = String(d.combat.method)
	if not (r.method in ["ko", "tko", "submission"]):
		r.method = "draw" if r.winner < 0 else "decision"
	if r.method == "submission":
		r.tap = d.time - locked_at
	r.downs = d.knockdowns[0] + d.knockdowns[1]
	r.ground = d.ground_time
	r.landed = [d.landed[0], d.landed[1]]
	r.takedowns = [d.takedowns[0], d.takedowns[1]]
	return r


static func _sum(of: Array, key: String) -> float:
	var sum := 0.0
	for r: Dictionary in of:
		sum += float(r[key])
	return sum


## Share of `of` (in %) whose `key` is `value`.
static func _pct(of: Array, key: String, value: Variant) -> float:
	return 100.0 * of.filter(func(r: Dictionary) -> bool: return r[key] == value).size() / maxf(1.0, of.size())


func _line(name: String, of: Array, win: float) -> void:
	if of.is_empty():
		return
	var n := float(of.size())
	var line := "  %-22s %4d  wins %3.0f%%  %4.0fs " % [name, of.size(), 100.0 * win, _sum(of, "time") / n]
	for m in METHODS:
		line += " %s %2.0f" % [m.left(3), _pct(of, "method", m)]
	line += " | ends in round"
	for k: int in [1, 2, 3]:
		line += " %2.0f" % (100.0 * of.filter(func(r: Dictionary) -> bool: return int(r.round) == k and not (r.method in ["decision", "draw"])).size() / n)
	print(line + " | rocked %.1f downs %.1f followed %2.0f%% ground %2.0f%% tap %4.1fs" % [_sum(of, "rocked") / n, _sum(of, "downs") / n,
		100.0 * _sum(of, "followed") / maxf(1.0, _sum(of, "rocked")), 100.0 * _sum(of, "ground") / _sum(of, "time"),
		_sum(of, "tap") / maxf(1.0, of.filter(func(r: Dictionary) -> bool: return r.method == "submission").size())])


## Wins of `id` (fighter a) over the rows, both corners; draws count half.
static func _wins(of: Array, id: String) -> float:
	var w := 0.0
	for r: Dictionary in of:
		w += 0.5 if int(r.winner) < 0 else (1.0 if (r.a if int(r.winner) == 0 else r.b) == id else 0.0)
	return w / maxf(1.0, of.size())


func _tables(rows: Array[Dictionary]) -> void:
	for lv in 3:
		var at := rows.filter(func(r: Dictionary) -> bool: return int(r.level) == lv and r.kind != "ladder")
		if at.is_empty():
			continue
		print("== %s" % AIStyles.LEVEL_NAMES[lv])
		var ai := at.filter(func(r: Dictionary) -> bool: return r.kind == "ai")
		if not ai.is_empty():
			_line("AI, all", ai, ai.filter(func(r: Dictionary) -> bool: return int(r.winner) == 0).size() / float(ai.size()))
			for x in 3:
				for y in range(x, 3):
					var i := String(IDS[x])
					var j := String(IDS[y])
					var of := ai.filter(func(r: Dictionary) -> bool: return r.a == i and r.b == j or r.a == j and r.b == i)
					_line("%s - %s" % [i, j], of, _wins(of, i) if i != j else 0.5)
			# Over the two other fighters: how strong is each one on the whole?
			var line := "  overall (against the other two):"
			for id in IDS:
				var of2 := ai.filter(func(r: Dictionary) -> bool: return r.a != r.b and (r.a == String(id) or r.b == String(id)))
				line += "  %s %.0f%%" % [id, 100.0 * _wins(of2, String(id))]
			print(line)
		for bot: StringName in SIMPLE + TACTICS:
			var of := at.filter(func(r: Dictionary) -> bool: return r.kind == String(bot))
			if of.is_empty():
				continue
			_line("player " + String(bot), of, _pct(of, "winner", 0) / 100.0 if of[0].winner is int else _pct(of, "winner", 0.0) / 100.0)
			var by := "      won against"
			for id in IDS:
				var vs := of.filter(func(r: Dictionary) -> bool: return r.b == String(id))
				by += "  %s %.0f%%" % [id, 100.0 * vs.filter(func(r: Dictionary) -> bool: return int(r.winner) == 0).size() / maxf(1.0, vs.size())]
			print(by)
	var ladder := rows.filter(func(r: Dictionary) -> bool: return r.kind == "ladder")
	if not ladder.is_empty():
		print("== Difficulty: the better one wins")
	for pair: Array in [[1, 0], [2, 1], [2, 0]]:
		var of := ladder.filter(func(r: Dictionary) -> bool: return int(r.better) == pair[0] and int(r.worse) == pair[1])
		if not of.is_empty():
			var line := "  %-6s over %-6s %4d fights  %3.0f%%  " % [AIStyles.LEVEL_NAMES[pair[0]], AIStyles.LEVEL_NAMES[pair[1]], of.size(), 100.0 * _sum(of, "better_won") / of.size()]
			for id in IDS:
				var by_id := of.filter(func(r: Dictionary) -> bool: return r.a == String(id))
				line += "  %s %.0f%%" % [id, 100.0 * _sum(by_id, "better_won") / maxf(1.0, by_id.size())]
			print(line)
