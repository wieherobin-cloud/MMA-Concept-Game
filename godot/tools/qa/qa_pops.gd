extends SceneTree
## Jumps of the drawn bodies from one frame to the next (PopProbe) in the scenes of PopScenes and
## in the long HurtScenarios fights:
##   godot --headless --path . --script res://tools/qa/qa_pops.gd -- [--only=dive,clinch] \
##       [--fights=grapple,ground,ai] [--pairs=0,1,2] [--turn=60] [--jolt=0.12] [--trace=fist_r:130:150] [--tag=before]
## Prints the worst value of every scene, then every frame above the limits. The result is also
## written to build/qa/pops_<tag>.txt.

const PAIRS: Array = [[&"striker", &"wrestler"], [&"wrestler", &"bjj"], [&"bjj", &"striker"]]

var _out := PackedStringArray()


func _init() -> void:
	var only := PackedStringArray()
	var fights := PackedStringArray()
	var pairs := PackedStringArray(["0", "1", "2"])
	var turn_max := 60.0
	var jolt_max := 0.12
	var trace := PackedStringArray()
	var tag := "now"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--only="):
			only = a.substr(7).split(",")
		elif a.begins_with("--fights="):
			fights = a.substr(9).split(",")
		elif a.begins_with("--pairs="):
			pairs = a.substr(8).split(",")
		elif a.begins_with("--turn="):
			turn_max = float(a.substr(7))
		elif a.begins_with("--jolt="):
			jolt_max = float(a.substr(7))
		elif a.begins_with("--trace="):
			trace = a.substr(8).split(":")
		elif a.begins_with("--tag="):
			tag = a.substr(6)
	for pi in pairs:
		var pair: Array = PAIRS[int(pi)]
		for name: String in PopScenes.all():
			var hit := only.is_empty() and fights.is_empty()
			for o in only:
				hit = hit or name.begins_with(o)
			if hit:
				_report(name, pair, PopScenes.measure(root, name, pair[0], pair[1]), turn_max, jolt_max, trace)
		for sq in fights:
			var s := HurtScenarios.new()
			s.start(root, pair[0], pair[1], StringName(sq), true)
			var p := PopProbe.new()
			p.run(s, s.length)
			s.finish()
			_report("fight_" + sq, pair, p, turn_max, jolt_max, trace)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://build/qa"))
	var path := "res://build/qa/pops_%s.txt" % tag
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		push_error("qa_pops: cannot write %s (%s)" % [path, error_string(FileAccess.get_open_error())])
		quit(1)
		return
	f.store_string("\n".join(_out) + "\n")
	f.close()
	quit()


func _say(s: String) -> void:
	print(s)
	_out.append(s)


func _report(name: String, pair: Array, p: PopProbe, turn_max: float, jolt_max: float, trace: PackedStringArray) -> void:
	var who := PackedStringArray(["%s(red)" % pair[0], "%s(blue)" % pair[1]])
	var t := p.worst_turn()
	var s := p.worst_step(PopProbe.POINTS)
	var j := p.worst_jolt(PopProbe.POINTS)
	_say("%-34s turn %5.1f %-7s #%-4d %-14s | step %5.1f cm %-7s #%-4d %-14s | jolt %5.1f cm %-7s #%-4d %-14s %s" % [
			name, t.deg, t.bone, t.frame, who[t.who], s.m * 100.0, s.point, s.frame, who[s.who],
			j.m * 100.0, j.point, j.frame, who[j.who], j.tag])
	for i in 2:
		var tr := p.tracks[i]
		for k in range(PopProbe.SKIP, tr.pts.size()):
			var line := ""
			for b in PopProbe.BONES.size():
				var d := p.turn(i, b, k)
				if d > turn_max:
					line += "  %s %.0f°" % [PopProbe.BONES[b], d]
			for q in PopProbe.POINTS.size():
				var d := p.jolt(i, q, k)
				if d > jolt_max:
					line += "  %s %.1f>%.1f cm" % [PopProbe.POINTS[q], p.step(i, q, k - 1) * 100.0, p.step(i, q, k) * 100.0]
			if line != "":
				_say("    #%-4d %-14s %-28s%s" % [k, who[i], tr.tag[k], line])
	if trace.size() == 3:
		var q := PopProbe.POINTS.find(trace[0])
		var b := PopProbe.BONES.find(trace[0])
		for i in 2:
			for k in range(maxi(int(trace[1]), 2), mini(int(trace[2]), p.tracks[i].pts.size())):
				if q >= 0:
					var w := p.tracks[i].pts[k][q]
					_say("    %-14s #%-4d %-26s %.3f %.3f %.3f  step %.1f cm" % [who[i], k, p.tracks[i].tag[k], w.x, w.y, w.z, p.step(i, q, k) * 100.0])
				elif b >= 0:
					_say("    %-14s #%-4d %-26s turn %.1f°" % [who[i], k, p.tracks[i].tag[k], p.turn(i, b, k)])
