extends "res://tests/test_anim_falls.gd"

func test_zz_diag7() -> void:
	var v := _make(&"striker")
	var a := CombatAnimState.new()
	for k in 10:
		v.update_visual(DT, 0.0, 0.0, a)
	a.ko = true
	a.fall_kind = &"back"
	a.fall_side = 0.6
	a.grapple_prev = &"mount"
	a.grapple_prev_role = &"top"
	a.down_state = &"down"
	var prev := PackedVector3Array()
	var vel := PackedVector3Array()
	var t := 0.0
	var n := 0
	while t < 2.0:
		a.down_time = t
		v.update_visual(DT, 0.0, 0.0, a)
		var j := TC.joints(v)
		if n == 0:
			vel.resize(j.size())
		var bj := 0.0
		var bi := -1
		var bs := 0.0
		for i in j.size():
			if n >= 1:
				var d := j[i] - prev[i]
				bs = maxf(bs, d.length())
				if n >= 2 and (d - vel[i]).length() > bj:
					bj = (d - vel[i]).length()
					bi = i
				vel[i] = d
		if n >= 2 and (bj > 0.03 or bs > 0.08):
			print("t %.3f jerk %.4f joint %d step %.4f pel %s" % [t, bj, bi, bs, j[0]])
		prev = j
		t += DT
		n += 1
	v.free()
