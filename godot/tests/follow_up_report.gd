extends SceneTree
## What happens after a knockdown? AI against AI for every archetype pair and difficulty: blue is
## dropped in one of the four ways (FALLS) in front of red, then both do what they want until he is
## up again, the ground game has begun or it is over (FollowUpSystem, AIFollowUp, docs/nachsetzen.md).
##   Godot --headless --path godot --script res://tests/follow_up_report.gd [-- runs=N part=K/P]
## runs=N per pairing, difficulty and fall (default 6), part=K/P only every Pth.

const IDS: Array[StringName] = [&"striker", &"wrestler", &"bjj"]
const COLUMNS: Array[String] = ["downs", "struck", "falling", "hits", "covered", "upkicks", "dives", "punches", "ended", "damage"]
## fall kind, zone
const FALLS: Array = [[&"back", &"head"], [&"back", &"head"], [&"front", &"head"], [&"front", &"body"], [&"front", &"legs"]]


func _init() -> void:
	var runs := 6
	var part := 0
	var parts := 1
	for arg in OS.get_cmdline_user_args():
		var v := arg.get_slice("=", 1)
		match arg.get_slice("=", 0):
			"runs":
				runs = int(v)
			"part":
				part = int(v.get_slice("/", 0))
				parts = maxi(1, int(v.get_slice("/", 1)))
	var n := 0
	var strikes := {}
	print("  per 100 knockdowns: struck = at least one clean follow-up, falling = hits that caught him falling,")
	print("  punches = dives with a punch, ended = the fight ended there")
	for lv in 3:
		var sum := {}
		for c in COLUMNS:
			sum[c] = 0.0
		for red in IDS:
			for blue in IDS:
				for s in runs:
					for fall: Array in FALLS:
						if n % parts == part:
							_fight(red, blue, lv, 7000 + n, fall, sum, strikes)
						n += 1
		var line := "  %-7s %4d" % [AIStyles.LEVEL_NAMES[lv], sum.downs]
		for c in COLUMNS:
			if c != "downs":
				line += "  %s %.0f" % [c, 100.0 * sum[c] / maxf(1.0, sum.downs)]
		print(line)
	print("  strikes %s" % strikes)
	quit()


func _fight(red: StringName, blue: StringName, level: int, seed: int, fall: Array, sum: Dictionary, strikes: Dictionary) -> void:
	var duel := AIDuel.new(red, level, blue, level, seed)
	duel.a.movement.reset(-0.55, 0.0, PI / 2.0)
	duel.b.movement.reset(0.55, 0.0, -PI / 2.0)
	var bs := duel.b.combat
	duel.b.health.head = 55.0
	duel.b.health.body = 55.0
	bs.last_hit_zone = fall[1]
	DamageSystem._knock_down(bs, fall[0], DamageSystem.DOWN_BASE, DamageSystem.chin(bs, 55.0), fall[1] == &"head")
	sum.downs += 1
	var hits := 0
	while not duel.combat.fight_over and duel.time < 8.0 and (bs.down_state != &"" or bs.g_state == &"takedown"):
		var was := bs.down_state
		duel.step()
		for e: CombatEvent in duel.combat.events:
			if e.type == &"takedown" and e.attacker == 0:
				sum.dives += 1
			elif FollowUpData.MOVES.has(e.strike):
				if e.type == &"ko" or e.type == &"tko":
					sum.ended += 1
				elif e.type == &"blocked":
					sum.covered += 1
				elif e.type == &"hit":
					strikes[e.strike] = int(strikes.get(e.strike, 0)) + 1
					if e.attacker == 1:
						sum.upkicks += 1
						continue
					hits += 1
					sum.hits += 1
					sum.damage += e.damage
					sum.punches += 1 if e.strike == &"fu_dive" else 0
					sum.falling += 1 if was == &"falling" else 0
	sum.struck += 1 if hits > 0 else 0
