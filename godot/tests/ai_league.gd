extends SceneTree
## Balance report: AI-vs-AI fights for every archetype pair and difficulty pairing.
## Run: Godot_..._console.exe --headless --path godot --script res://tests/ai_league.gd [-- fights=N]
## Optional: `only=difficulty` or `only=archetypes` runs one table.
## Every fight ends by KO, TKO, submission or (after MAX_TIME) points.

const IDS: Array[StringName] = [&"striker", &"wrestler", &"bjj"]
const MAX_TIME := 180.0
const METHODS: Array[StringName] = [&"ko", &"tko", &"submission", &"points"]

## Per archetype over every fight it took part in (all tables): fights, takedowns, clinches,
## sprawls, sweeps, chokes locked, submissions won, wins by method.
var _arch := {}


func _init() -> void:
	var n := 20
	var only := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("fights="):
			n = int(arg.substr(7))
		elif arg.begins_with("only="):
			only = arg.substr(5)
	for id in IDS:
		_arch[id] = { blocks = 0, timed = 0, moves = 0, fights = 0, takedowns = 0, clinches = 0, sprawls = 0, sweeps = 0, chokes = 0,
			submissions = 0, ko = 0, tko = 0, submission = 0, points = 0 }
	var total := { ko = 0, tko = 0, submission = 0, points = 0, n = 0 }
	var t0 := Time.get_ticks_msec()
	if only != "archetypes":
		print("== Difficulty (same archetype, A = row level vs B = column level): A wins / finishes / avg time / methods")
		for id in IDS:
			for la in 3:
				for lb in 3:
					if la == lb:
						continue
					var r := _series(id, la, id, lb, n, total)
					print("  %-8s %-6s vs %-6s  A wins %3d%%  finishes %3d%%  avg %5.1fs  %s" % [id,
						AIStyles.LEVEL_NAMES[la], AIStyles.LEVEL_NAMES[lb], r.win, r.fin, r.time, _methods(r)])
	if only != "difficulty":
		print("== Archetypes at Normal vs Normal (both corners): row wins against column")
		for x in IDS.size():
			for y in range(x + 1, IDS.size()):
				var ia := IDS[x]
				var ib := IDS[y]
				var r2 := _series(ia, 1, ib, 1, n, total)
				var r3 := _series(ib, 1, ia, 1, n, total)
				var win := (float(r2.win) + 100.0 - float(r3.win)) * 0.5
				var fin := (float(r2.fin) + float(r3.fin)) * 0.5
				print("  %-8s vs %-8s  wins %3d%%  finishes %3d%%  avg %5.1fs  %s | %s" % [ia, ib, round(win),
					round(fin), (r2.time + r3.time) * 0.5, _methods(r2), _methods(r3)])
	print("== Methods over all fights above (%d fights)" % total.n)
	var line := " "
	for m in METHODS:
		line += " %s %d%%" % [m, round(100.0 * total[m] / maxf(1.0, total.n))]
	print(line)
	print("== Per archetype (per fight): takedowns / clinches / sprawls / sweeps / chokes locked / submissions; wins by method")
	for id in IDS:
		var a: Dictionary = _arch[id]
		var f := maxf(1.0, a.fights)
		print("  %-8s %4d fights  td %.2f  clinch %.2f  sprawl %.2f  sweep %.2f  choke %.2f  sub %.2f (total %d)  wins: ko %d tko %d sub %d points %d" % [
			id, a.fights, a.takedowns / f, a.clinches / f, a.sprawls / f, a.sweeps / f, a.chokes / f,
			a.submissions / f, a.submissions, a.ko, a.tko, a.submission, a.points])
		print("           transitions %.2f  blocked %.2f (timed %.2f)" % [a.moves / f, a.blocks / f, a.timed / f])
	print("== Stats (Normal vs Normal, striker vs wrestler): per fighter thrown / landed / blocked")
	var duel := AIDuel.new(&"striker", 1, &"wrestler", 1, 7)
	duel.run(MAX_TIME)
	print("  time %.1fs winner %d method %s  thrown %s landed %s blocked %s knockdowns %s takedowns %s ground %.1fs" % [
		duel.time, duel.combat.winner, duel.combat.method, duel.thrown, duel.landed, duel.blocked,
		duel.knockdowns, duel.takedowns, duel.ground_time])
	print("done in %.1f s" % ((Time.get_ticks_msec() - t0) / 1000.0))
	quit()


func _methods(r: Dictionary) -> String:
	return "ko %d tko %d sub %d pts %d" % [r.ko, r.tko, r.submission, r.points]


## A's win %, finish %, average fight time and method counts. Points decide fights without
## a finish.
func _series(ia: StringName, la: int, ib: StringName, lb: int, n: int, total: Dictionary) -> Dictionary:
	var r := { win = 0, fin = 0, time = 0.0, ko = 0, tko = 0, submission = 0, points = 0 }
	var wins := 0.0
	var t := 0.0
	for i in n:
		var duel := AIDuel.new(ia, la, ib, lb, 1000 + i)
		var w := duel.run(MAX_TIME)
		var m: StringName = &"points"
		if w >= 0:
			r.fin += 1
			m = duel.combat.method
		else:
			w = duel.points_winner()
		r[m] += 1
		total[m] += 1
		total.n += 1
		if w == 0:
			wins += 1.0
		elif w < 0:
			wins += 0.5
		t += duel.time
		var ids: Array[StringName] = [ia, ib]
		for k in 2:
			var a: Dictionary = _arch[ids[k]]
			a.fights += 1
			a.takedowns += duel.takedowns[k]
			a.clinches += duel.clinches[k]
			a.sprawls += duel.sprawls[k]
			a.sweeps += duel.sweeps[k]
			a.chokes += duel.chokes[k]
			a.submissions += duel.submissions[k]
			a.blocks += duel.blocks[k]
			a.timed += duel.timed_blocks[k]
			a.moves += duel.transitions[k]
			if w == k:
				a[m] += 1
	r.win = int(round(100.0 * wins / n))
	r.fin = int(round(100.0 * r.fin / n))
	r.time = t / n
	return r
