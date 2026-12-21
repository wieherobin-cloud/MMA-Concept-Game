extends SceneTree
## Balance report: AI-vs-AI fights for every archetype pair and difficulty pairing.
## Run: Godot_..._console.exe --headless --path godot --script res://tests/ai_league.gd [-- fights=N]

const IDS: Array[StringName] = [&"striker", &"wrestler", &"bjj"]
const MAX_TIME := 180.0


func _init() -> void:
	var n := 20
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("fights="):
			n = int(arg.substr(7))
	var t0 := Time.get_ticks_msec()
	print("== Difficulty (same archetype, A = row level vs B = column level): A wins / finishes / avg time")
	for id in IDS:
		for la in 3:
			for lb in 3:
				if la == lb:
					continue
				var r := _series(id, la, id, lb, n)
				print("  %-8s %-6s vs %-6s  A wins %3d%%  finishes %3d%%  avg %5.1fs" % [id, AIStyles.LEVEL_NAMES[la], AIStyles.LEVEL_NAMES[lb], r.x, r.y, r.z])
	print("== Archetypes at Normal vs Normal: row wins against column")
	for ia in IDS:
		for ib in IDS:
			var r2 := _series(ia, 1, ib, 1, n)
			print("  %-8s vs %-8s  wins %3d%%  finishes %3d%%  avg %5.1fs" % [ia, ib, r2.x, r2.y, r2.z])
	print("== Stats (Normal vs Normal, striker vs wrestler): per fighter thrown / landed / blocked")
	var duel := AIDuel.new(&"striker", 1, &"wrestler", 1, 7)
	duel.run(MAX_TIME)
	print("  time %.1fs winner %d method %s  thrown %s landed %s blocked %s knockdowns %s" % [duel.time, duel.combat.winner, duel.combat.method, duel.thrown, duel.landed, duel.blocked, duel.knockdowns])
	print("done in %.1f s" % ((Time.get_ticks_msec() - t0) / 1000.0))
	quit()


## Returns Vector3(A win %, finish %, average fight time). Points decide fights without a finish.
func _series(ia: StringName, la: int, ib: StringName, lb: int, n: int) -> Vector3:
	var wins := 0.0
	var fin := 0
	var t := 0.0
	for i in n:
		var duel := AIDuel.new(ia, la, ib, lb, 1000 + i)
		var w := duel.run(MAX_TIME)
		if w >= 0:
			fin += 1
		else:
			w = duel.points_winner()
		if w == 0:
			wins += 1.0
		elif w < 0:
			wins += 0.5
		t += duel.time
	return Vector3(round(100.0 * wins / n), round(100.0 * fin / n), t / n)
