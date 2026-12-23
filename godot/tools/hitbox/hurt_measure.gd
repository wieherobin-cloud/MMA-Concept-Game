extends SceneTree
## Hurt volumes vs the rendered skeleton: runs every HurtScenarios sequence for three
## archetype pairings (every archetype attacks and defends) and prints the mismatch table.
##   Godot_v4.8-stable_win64_console.exe --headless --path . --script res://tools/hitbox/hurt_measure.gd \
##       [-- --noidle] [--seqs=stand,strikes] [--max] [--fine] [--tag=before] [--legacy-only]
## Writes build/hitbox/mismatch_<tag>.txt as well.

const PAIRS: Array = [[&"striker", &"wrestler"], [&"wrestler", &"bjj"], [&"bjj", &"striker"]]


func _init() -> void:
	var idle := true
	var seqs: Array[StringName] = HurtScenarios.SEQS.duplicate()
	var stat := "p95"
	var grouped := true
	var tag := "now"
	var legacy_only := false
	for a in OS.get_cmdline_user_args():
		if a == "--noidle":
			idle = false
		elif a.begins_with("--seqs="):
			seqs.clear()
			for s in a.substr(7).split(","):
				seqs.append(StringName(s))
		elif a == "--max":
			stat = "max"
		elif a == "--fine":
			grouped = false
		elif a.begins_with("--tag="):
			tag = a.substr(6)
		elif a == "--legacy-only":
			legacy_only = true
	var stats := HurtStats.new()
	var ref := HurtBodyRef.new()
	var refp := PackedVector3Array()
	var old := HurtVolumes.new()
	var cur := HurtVolumes.new()
	var t0 := Time.get_ticks_msec()
	for pair: Array in PAIRS:
		for sq in seqs:
			var sc := HurtScenarios.new()
			sc.start(root, pair[0], pair[1], sq, idle)
			ref.setup(sc.red.visual)
			while not sc.done():
				sc.step()
				for f: Fighter in [sc.red, sc.blue]:
					ref.measure(f.visual, f.transform, refp)
					var m := f.movement
					old.update_legacy(m.x, m.z, m.yaw, f.height_scale)
					if not legacy_only:
						cur.update_combatant(f, sc.blue if f == sc.red else sc.red)
					stats.add(HurtScenarios.category(f, sc.combat.grapple), refp, old, null if legacy_only else cur)
			sc.finish()
	var mode := "legacy" if legacy_only else "both"
	var txt := "Hurt volumes vs rendered skeleton (idle %s, %s)\n" % ["on" if idle else "off", stat]
	txt += stats.table(mode, stat, grouped)
	print(txt)
	print("measured in %.1f s" % ((Time.get_ticks_msec() - t0) / 1000.0))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://build/hitbox"))
	var f := FileAccess.open("res://build/hitbox/mismatch_%s.txt" % tag, FileAccess.WRITE)
	f.store_string(txt + "\n")
	f.close()
	quit()
