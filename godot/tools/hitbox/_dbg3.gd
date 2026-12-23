extends SceneTree
func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var ref := HurtBodyRef.new()
	var refp := PackedVector3Array()
	var cur := HurtVolumes.new()
	for pair: Array in [[&"striker", &"wrestler"], [&"wrestler", &"bjj"], [&"bjj", &"striker"]]:
		var sc := HurtScenarios.new()
		sc.start(root, pair[0], pair[1], StringName(args[1]), false)
		ref.setup(sc.red.visual)
		var t := 0.0
		while not sc.done():
			sc.step()
			t += 1.0 / 60.0
			for f: Fighter in [sc.red, sc.blue]:
				var c := HurtScenarios.category(f, sc.combat.grapple)
				if not String(c).begins_with(args[0]):
					continue
				ref.measure(f.visual, f.transform, refp)
				cur.update_combatant(f, sc.blue if f == sc.red else sc.red)
				var e := HurtStats.seg_hausdorff(cur.p[0], cur.p[1], refp[0], refp[1])
				var s := f.combat
				if e > float(args[2]):
					print("%s %.2f %s %s e=%.3f el=%.2f lvl=%s hs=%s age=%.2f str=%.2f ref=%s prox=%s" % [pair[0], t,
						"red" if f == sc.red else "blue", c, e, s.elapsed, s.level, s.last_hit_strike, s.last_hit_age, s.last_hit_strength,
						f.to_local(refp[0]), f.to_local(cur.p[0])])
		sc.finish()
	quit()
