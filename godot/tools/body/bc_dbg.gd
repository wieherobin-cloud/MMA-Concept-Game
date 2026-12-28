extends SceneTree
## Debug dump of the worst contacts of one grapple layout (BodyCollision capsules).
##   ... --script res://tools/body/bc_dbg.gd -- --layout=clinch
## Held states are measured after 1 s in the state (grapple_time advancing, partner
## fields filled as Fighter._fill_opponent does). A technique / transition:
##   --action=escape --actor=1 --u=0.8 [--len=0.8]   (actor 0 top / control, 1 bottom)
##   --takedown=half_guard --u=0.75                   (takedown landing in that state)
##   --same                                           (both fighters wrestler: size check)

const ACT_LEN := { &"escape": 0.8, &"sweep": 0.7, &"advance": 0.7, &"getup": 1.0, &"break": 0.3,
		&"trip": 0.6, &"choke_sink": 1.0, &"shoot": 0.4, &"sprawl": 0.6, &"knee": 0.55 }

var _frame := 0


func _mk(arch: StringName) -> FighterVisual:
	var v := FighterVisual.new()
	root.add_child(v)
	v.setup(FighterAttributes.ARCHETYPES[arch])
	return v


## Nodes added in _initialize are not in the tree yet: run on the first idle frame.
func _process(_delta: float) -> bool:
	_frame += 1
	if _frame == 2:
		_run()
		return true
	return false


func _fill_opp(va: FighterVisual, vb: FighterVisual, aa: CombatAnimState, ab: CombatAnimState) -> void:
	var vs := [va, vb]
	var an := [aa, ab]
	for i in 2:
		var a: CombatAnimState = an[i]
		var o: CombatAnimState = an[1 - i]
		var me: FighterVisual = vs[i]
		var op: FighterVisual = vs[1 - i]
		a.opp_valid = true
		a.opp_height = op.height_scale
		a.opp_pos = me.transform.affine_inverse() * op.position
		a.opp_yaw = wrapf(op.rotation.y - me.rotation.y, -PI, PI)
		a.opp_grapple_action = o.grapple_action
		a.opp_grapple_action_time = o.grapple_action_time
		a.opp_grapple_action_len = o.grapple_action_len
		a.opp_grapple_action_ok = o.grapple_action_ok


func _run() -> void:
	var layout := "clinch"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--layout="):
			layout = a.substr(9)
	# --same: both fighters the same archetype (height scale 0.97 / 0.97 instead of 0.97 / 1.03).
	var va := _mk(&"wrestler")
	var vb := _mk(&"wrestler" if OS.get_cmdline_user_args().has("--same") else &"bjj")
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
	var shoot_u := -1.0
	for a3 in OS.get_cmdline_user_args():
		if a3.begins_with("--shoot="):
			shoot_u = float(a3.substr(8))
	if shoot_u >= 0.0:
		# Double leg from free stance at the shot distance (A shoots), held until shoot_u.
		va.position = Vector3(0, 0, 0.75)
		va.rotation = Vector3(0, PI, 0)
		var dt := 1.0 / 60.0
		var t := 0.0
		while t < 0.5 + shoot_u * 0.4 - 1e-6:
			t += dt
			if t >= 0.5:
				aa.grapple_action = &"shoot"
				aa.grapple_action_time = t - 0.5
				aa.grapple_action_len = 0.4
			_fill_opp(va, vb, aa, ab)
			va.update_visual(dt, 0.0, 0.0, aa)
			vb.update_visual(dt, 0.0, 0.0, ab)
		strike = &""
		layout = ""
	elif strike != &"":
		layout = ""
		va.position = Vector3(0, 0, 1.05)
		va.rotation = Vector3(0, PI, 0)
		for an: CombatAnimState in [aa, ab]:
			an.set(&"opp_valid", true)
			an.set(&"opp_pos", Vector3(0, 0, 1.05))
			an.set(&"opp_yaw", PI)
			an.set(&"opp_height", 1.0)
		ab.block = 1.0
	elif shoot_u < 0.0:
		_layout(va, aa, ab, layout)
	if shoot_u >= 0.0:
		pass
	elif strike != &"":
		for k in 60:
			va.update_visual(1.0 / 60.0, 0.0, 0.0, aa)
			vb.update_visual(1.0 / 60.0, 0.0, 0.0, ab)
			bc.resolve(va, vb)
	else:
		_play(va, vb, aa, ab, bc)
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


## Plays the held state for 1 s, then the optional action / takedown up to --u.
func _play(va: FighterVisual, vb: FighterVisual, aa: CombatAnimState, ab: CombatAnimState,
		bc: BodyCollision) -> void:
	var act: StringName = &""
	var actor := 0
	var u := 1.0
	var len := -1.0
	var land: StringName = &""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--action="):
			act = StringName(a.substr(9))
		elif a.begins_with("--actor="):
			actor = int(a.substr(8))
		elif a.begins_with("--u="):
			u = float(a.substr(4))
		elif a.begins_with("--len="):
			len = float(a.substr(6))
		elif a.begins_with("--takedown="):
			land = StringName(a.substr(11))
	if len <= 0.0:
		len = float(ACT_LEN.get(act, 0.7))
	var dt := 1.0 / 60.0
	var t := 0.0
	var t_end := 1.0
	if land != &"":
		# Double leg from free stance landing in `land`: the takedown state from t = 0.
		for an: CombatAnimState in [aa, ab]:
			an.grapple = &"takedown"
			an.grapple_landing = land
		aa.grapple_role = &"top"
		ab.grapple_role = &"bottom"
		var l: Vector3 = GrapplePoses.LAYOUT[&"takedown"]
		va.position = Vector3(l.y, 0.0, l.x)
		va.rotation = Vector3(0.0, l.z, 0.0)
		t_end = u * GrappleData.TAKEDOWN_TIME
	elif act != &"":
		t_end = 1.0 + u * len
	var actor_a: CombatAnimState = aa if actor == 0 else ab
	while t < t_end - 1e-6:
		t += dt
		aa.grapple_time = t
		ab.grapple_time = t
		if act != &"" and t >= 1.0:
			actor_a.grapple_action = act
			actor_a.grapple_action_time = minf(t - 1.0, len)
			actor_a.grapple_action_len = len
		_fill_opp(va, vb, aa, ab)
		va.update_visual(dt, 0.0, 0.0, aa)
		vb.update_visual(dt, 0.0, 0.0, ab)
	print("layout %s action %s actor %d u %.2f takedown %s" % [aa.grapple, act, actor, u, land])


func _layout(va: FighterVisual, aa: CombatAnimState, ab: CombatAnimState, layout: String) -> void:
	var l: Vector3 = GrapplePoses.LAYOUT[StringName(layout)]
	va.position = Vector3(l.y, 0.0, l.x)
	va.rotation = Vector3(0.0, l.z, 0.0)
	aa.grapple = StringName(layout)
	ab.grapple = StringName(layout)
	aa.grapple_role = &"control" if layout == "clinch" else &"top"
	ab.grapple_role = &"held" if layout == "clinch" else &"bottom"
