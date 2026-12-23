extends SceneTree
## Debug dump of the worst contacts of one grapple layout (BodyCollision capsules).
##   ... --script res://tools/body/bc_dbg.gd -- --layout=clinch


func _mk(arch: StringName) -> FighterVisual:
	var v := FighterVisual.new()
	root.add_child(v)
	v.setup(FighterAttributes.ARCHETYPES[arch])
	return v


func _initialize() -> void:
	var layout := "clinch"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--layout="):
			layout = a.substr(9)
	var va := _mk(&"wrestler")
	var vb := _mk(&"bjj")
	var aa := CombatAnimState.new()
	var ab := CombatAnimState.new()
	var bc := BodyCollision.new()
	var strike: StringName = &""
	var frac := 1.0
	for a2 in OS.get_cmdline_user_args():
		if a2.begins_with("--strike="):
			strike = StringName(a2.substr(9))
		if a2.begins_with("--frac="):
			frac = float(a2.substr(7))
	if strike != &"":
		layout = ""
		va.position = Vector3(0, 0, 1.05)
		va.rotation = Vector3(0, PI, 0)
		for an: CombatAnimState in [aa, ab]:
			an.set(&"opp_valid", true)
			an.set(&"opp_pos", Vector3(0, 0, 1.05))
			an.set(&"opp_yaw", PI)
			an.set(&"opp_height", 1.0)
		ab.block = 1.0
	else:
		_layout(va, aa, ab, layout)
	for k in 60:
		va.update_visual(1.0 / 60.0, 0.0, 0.0, aa)
		vb.update_visual(1.0 / 60.0, 0.0, 0.0, ab)
		bc.resolve(va, vb)
	if strike != &"":
		aa.strike = strike
		aa.strike_time_scale = 1.0
		var te := float(StrikeData.STRIKES[strike].startup) * frac
		var tt := 0.0
		while tt < te:
			tt += 1.0 / 60.0
			aa.strike_time = tt
			va.update_visual(1.0 / 60.0, 0.0, 0.0, aa)
			vb.update_visual(1.0 / 60.0, 0.0, 0.0, ab)
			bc.resolve(va, vb)
		va.update_visual(1.0 / 60.0, 0.0, 0.0, aa)
		vb.update_visual(1.0 / 60.0, 0.0, 0.0, ab)
	for pass_i in 2:
		if pass_i == 1:
			bc.resolve(va, vb)
			print("---- after resolve (rounds %d)" % bc.resolves)
		else:
			bc.measure(va, vb)
			print("---- before")
		var x: BodyCollision.Body = bc._bodies[0]
		var y: BodyCollision.Body = bc._bodies[1]
		print("shift A %s  B %s" % [bc.last_shift[0], bc.last_shift[1]])
		for i in BodyCollision.N:
			for j in BodyCollision.N:
				var dp := x.r[i] + y.r[j] - bc._seg_seg(x.a[i], x.b[i], y.a[j], y.b[j])
				if dp > 0.01:
					print("  inter A %-8s B %-8s pen %.3f  s %.2f t %.2f" % [BodyCollision.NAMES[i], BodyCollision.NAMES[j], dp, bc._s, bc._t])
		for f in 2:
			var bd: BodyCollision.Body = bc._bodies[f]
			var sp := bc._self_pairs
			var k := 0
			while k < sp.size():
				var i := sp[k]
				var j := sp[k + 1]
				k += 2
				var dp := bd.r[i] + bd.r[j] - bc._seg_seg(bd.a[i], bd.b[i], bd.a[j], bd.b[j])
				if dp > 0.01:
					print("  self %s %-8s %-8s pen %.3f  s %.2f t %.2f" % ["AB"[f], BodyCollision.NAMES[i], BodyCollision.NAMES[j], dp, bc._s, bc._t])
	quit(0)


func _layout(va: FighterVisual, aa: CombatAnimState, ab: CombatAnimState, layout: String) -> void:
	var l: Vector3 = GrapplePoses.LAYOUT[StringName(layout)]
	va.position = Vector3(l.y, 0.0, l.x)
	va.rotation = Vector3(0.0, l.z, 0.0)
	aa.grapple = StringName(layout)
	ab.grapple = StringName(layout)
	aa.grapple_role = &"control" if layout == "clinch" else &"top"
	ab.grapple_role = &"held" if layout == "clinch" else &"bottom"
