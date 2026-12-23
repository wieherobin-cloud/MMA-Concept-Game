extends SceneTree
## Temporary balance probe (round 4). Args: mode=mirror|arch|all n=40
func _init() -> void:
	var n := 40
	var mode := "arch"
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("n="):
			n = int(arg.substr(2))
		elif arg.begins_with("mode="):
			mode = arg.substr(5)
	var pairs: Array = []
	if mode == "mirror" or mode == "all":
		pairs += [[&"bjj", 1, &"bjj", 0], [&"bjj", 2, &"bjj", 0], [&"bjj", 2, &"bjj", 1]]
	if mode == "arch" or mode == "all":
		pairs += [[&"striker", 1, &"wrestler", 1], [&"wrestler", 1, &"bjj", 1], [&"striker", 1, &"bjj", 1]]
	for p in pairs:
		var wins := 0.0
		var meth := {}
		for i in n:
			for swap in 2:
				var d: AIDuel
				if swap == 0:
					d = AIDuel.new(p[0], p[1], p[2], p[3], 1000 + i)
				else:
					d = AIDuel.new(p[2], p[3], p[0], p[1], 1000 + i)
				var w := d.run(180.0)
				var m := "pts"
				if w >= 0:
					m = String(d.combat.method)
				else:
					w = d.points_winner()
				var row_won := (w == 0 and swap == 0) or (w == 1 and swap == 1)
				if w < 0:
					wins += 0.5
				elif row_won:
					wins += 1.0
				var key := ("A_" if row_won else "B_") + m
				meth[key] = meth.get(key, 0) + 1
		print("%s %d vs %s %d: A wins %d%%  %s" % [p[0], p[1], p[2], p[3], int(round(wins * 50.0 / n)), meth])
	quit()
