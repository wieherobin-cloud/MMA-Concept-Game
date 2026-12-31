extends SceneTree
## A/B of the hurt volumes in AI fights (same code, HurtVolumes.legacy on / off):
##   Godot_v4.8-stable_win64_console.exe --headless --path . --script res://tools/hitbox/hurt_ab.gd -- fights=12
## Normal vs Normal, every archetype pairing in both corners. Prints strikes thrown / landed /
## blocked per fight, land rate, knockdowns, methods and archetype win rates.

const IDS: Array[StringName] = [&"striker", &"wrestler", &"bjj"]


func _init() -> void:
	var n := 12
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("fights="):
			n = int(arg.substr(7))
	var t0 := Time.get_ticks_msec()
	for leg: bool in [true, false]:
		HurtVolumes.legacy = leg
		var thrown := 0
		var landed := 0
		var blocked := 0
		var kd := 0
		var fights := 0
		var meth := { ko = 0, tko = 0, submission = 0, points = 0 }
		var wins := {}
		var games := {}
		for id in IDS:
			wins[id] = 0.0
			games[id] = 0
		var pair_line := ""
		var lr := {}
		for id in IDS:
			lr[id] = Vector3.ZERO
		for x in IDS.size():
			for y in IDS.size():
				if x == y:
					continue
				var pw := 0.0
				for i in n:
					var duel := AIDuel.new(IDS[x], 1, IDS[y], 1, 1000 + i)
					var w := duel.run(180.0)
					var m: StringName = &"points"
					if w >= 0:
						m = duel.combat.method
					else:
						w = duel.points_winner()
					meth[m] = int(meth.get(m, 0)) + 1
					fights += 1
					for s in 2:
						thrown += int(duel.thrown[s])
						landed += int(duel.landed[s])
						blocked += int(duel.blocked[s])
						kd += int(duel.knockdowns[s])
						var dfd: StringName = IDS[y] if s == 0 else IDS[x]
						lr[dfd] += Vector3(duel.thrown[s], duel.landed[s], duel.blocked[s])
					games[IDS[x]] += 1
					games[IDS[y]] += 1
					if w == 0:
						wins[IDS[x]] += 1.0
						pw += 1.0
					elif w == 1:
						wins[IDS[y]] += 1.0
					else:
						wins[IDS[x]] += 0.5
						wins[IDS[y]] += 0.5
						pw += 0.5
				pair_line += "  %s-%s %d%%" % [IDS[x].left(3), IDS[y].left(3), round(100.0 * pw / n)]
		print("== %s volumes, %d fights" % ["LEGACY" if leg else "BODY", fights])
		print("  per fight: thrown %.1f landed %.1f blocked %.1f  land rate %.1f%%  knockdowns %.2f" % [
			float(thrown) / fights, float(landed) / fights, float(blocked) / fights,
			100.0 * landed / maxf(1.0, thrown), float(kd) / fights])
		var ml := "  methods:"
		for m: StringName in meth:
			ml += " %s %d%%" % [m, round(100.0 * meth[m] / fights)]
		print(ml)
		var wl := "  archetype win rate:"
		for id in IDS:
			wl += " %s %d%%" % [id, round(100.0 * wins[id] / maxf(1, games[id]))]
		print(wl)
		print("  row-vs-col (row wins):" + pair_line)
		var dl := "  vs defender (thrown / landed / blocked per fight):"
		for id in IDS:
			var g := maxf(1.0, games[id])
			dl += "  %s %.1f/%.1f/%.1f (%d%%)" % [id, lr[id].x / g, lr[id].y / g, lr[id].z / g, round(100.0 * lr[id].y / maxf(1.0, lr[id].x))]
		print(dl)
	print("done in %.1f s" % ((Time.get_ticks_msec() - t0) / 1000.0))
	quit()
