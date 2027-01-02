extends SceneTree
## Cost of BodyCollision (headless): two fighters in stance 1 m apart and in the clinch
## layout; prints us per resolve() and per part (build, passes, IK re-solve).
##   Godot_v4.8-stable_win64_console.exe --headless --path godot --script res://tools/body/bc_bench.gd


func _mk(arch: StringName) -> FighterVisual:
	var v := FighterVisual.new()
	root.add_child(v)
	v.setup(FighterAttributes.ARCHETYPES[arch])
	return v


func _initialize() -> void:
	var va := _mk(&"wrestler")
	var vb := _mk(&"bjj")
	var bc := BodyCollision.new()
	bc.measure_after = false
	for layout: String in ["stance", "clinch", "mount", "back"]:
		var aa := CombatAnimState.new()
		var ab := CombatAnimState.new()
		vb.position = Vector3.ZERO
		vb.rotation = Vector3.ZERO
		if layout == "stance":
			va.position = Vector3(0, 0, 1.0)
			va.rotation = Vector3(0, PI, 0)
		else:
			var l: Vector3 = GrapplePoses.LAYOUT[StringName(layout)]
			va.position = Vector3(l.y, 0.0, l.x)
			va.rotation = Vector3(0.0, l.z, 0.0)
			aa.grapple = StringName(layout)
			ab.grapple = StringName(layout)
			aa.grapple_role = &"control" if layout == "clinch" else &"top"
			ab.grapple_role = &"held" if layout == "clinch" else &"bottom"
		for k in 60:
			aa.grapple_time = k / 60.0
			ab.grapple_time = k / 60.0
			va.update_visual(1.0 / 60.0, 0.0, 0.0, aa)
			vb.update_visual(1.0 / 60.0, 0.0, 0.0, ab)
		var n := 200
		var t_anim := 0
		var t_res := 0
		var t_meas := 0
		var t_apply := 0
		var res := 0
		for k in n:
			var t0 := Time.get_ticks_usec()
			va.update_visual(1.0 / 60.0, 0.0, 0.0, aa)
			vb.update_visual(1.0 / 60.0, 0.0, 0.0, ab)
			var t1 := Time.get_ticks_usec()
			bc.resolve(va, vb)
			var t2 := Time.get_ticks_usec()
			bc.measure(va, vb)
			var t3 := Time.get_ticks_usec()
			va.rig.reapply(va.animator.pose)
			var t4 := Time.get_ticks_usec()
			t_anim += t1 - t0
			t_res += t2 - t1
			t_meas += t3 - t2
			t_apply += t4 - t3
			res += bc.resolves
		va.update_visual(1.0 / 60.0, 0.0, 0.0, aa)
		vb.update_visual(1.0 / 60.0, 0.0, 0.0, ab)
		bc.measure(va, vb)
		var wp := bc.worst_self_pair
		var ip := bc.worst_inter_pair
		print("   before: self A %.3f %s  B %.3f %s  inter %.3f A %s" % [bc.worst_self[0], BodyCollision.pair_name(wp[0], wp[1]), bc.worst_self[1], BodyCollision.pair_name(wp[2], wp[3]), bc.worst_inter, BodyCollision.pair_name(ip[0], ip[1])])
		bc.resolve(va, vb)
		print("   resolves %d" % bc.resolves)
		bc.measure(va, vb)
		wp = bc.worst_self_pair
		ip = bc.worst_inter_pair
		print("   after: self A %.3f %s  B %.3f %s  inter %.3f A %s" % [bc.worst_self[0], BodyCollision.pair_name(wp[0], wp[1]), bc.worst_self[1], BodyCollision.pair_name(wp[2], wp[3]), bc.worst_inter, BodyCollision.pair_name(ip[0], ip[1])])
		print("%-7s animators %.0f us (both)  resolve %.0f us  measure %.0f us  rig.apply %.0f us  ik rounds/frame %.2f  self %.3f %.3f inter %.3f" % [
			layout, float(t_anim) / n, float(t_res) / n, float(t_meas) / n, float(t_apply) / n, float(res) / n,
			bc.worst_self[0], bc.worst_self[1], bc.worst_inter])
	var T := PackedInt64Array([0, 0, 0, 0, 0, 0])
	for k in 100:
		var t0 := Time.get_ticks_usec()
		bc._load(0, va)
		bc._load(1, vb)
		var t1 := Time.get_ticks_usec()
		bc._candidates(true, true, BodyCollision.CAND_MARGIN)
		var t2 := Time.get_ticks_usec()
		bc._measure(true, true)
		var t3 := Time.get_ticks_usec()
		bc._sweep_fix(true)
		var t4 := Time.get_ticks_usec()
		bc._apply(bc._bodies[0])
		var t5 := Time.get_ticks_usec()
		T[0] += t1 - t0
		T[1] += t2 - t1
		T[2] += t3 - t2
		T[3] += t4 - t3
		T[4] += t5 - t4
	print("last layout: load x2 %d us  candidates %d us (n %d)  measure sweep %d us  fix sweep %d us  apply %d us" % [T[0] / 100, T[1] / 100, bc._cand_n, T[2] / 100, T[3] / 100, T[4] / 100])
	quit(0)
