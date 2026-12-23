extends TestCase
## Falls, get-ups and leg-kick reactions (DownPoses): variant selection, exact mat contacts
## of the hand-placed key poses, continuity (no pops), nothing below the mat, no floating
## while lying, planted feet that stay put while the knees give, get-ups that end exactly in
## the stance, the cage clamp, and the leg-kick reaction. Every test prints its numbers.

const TC := preload("res://tests/test_character.gd")
const DT := 1.0 / 60.0
const CASES := [
	# [name, fall_kind, ko, hit_zone, limp, expected variant]
	["back", &"back", false, &"head", 0.0, &"back"],
	["back_ko", &"back", true, &"head", 0.0, &"back_ko"],
	["body", &"front", false, &"body", 0.0, &"body"],
	["leg", &"front", false, &"legs", 1.0, &"leg"],
	["face_ko", &"front", true, &"body", 0.0, &"face_ko"],
]


func _make(arch: StringName, clips := false) -> FighterVisual:
	var v := FighterVisual.new()
	(Engine.get_main_loop() as SceneTree).root.add_child(v)
	v.setup(FighterAttributes.ARCHETYPES[arch])
	v.animator.idle_enabled = false
	v.animator.clip_ko_enabled = clips
	v.animator.clip_layer_enabled = false
	v.animator.set(&"clip_getup_enabled", false)
	v.animator.set(&"clip_stagger_enabled", false)
	return v


static func _setup_fall(a: CombatAnimState, c: Array, side: float) -> void:
	a.fall_kind = c[1]
	a.ko = c[2]
	a.hit_zone = c[3]
	a.hit_age = 0.0
	a.hit_strength = 1.0
	a.limp = c[4]
	a.limp_leg = 0
	a.fall_side = side


func test_variant_selection() -> void:
	var v := _make(&"striker")
	for c: Array in CASES:
		var a := CombatAnimState.new()
		for k in 10:
			v.update_visual(DT, 0.0, 0.0, a)
		_setup_fall(a, c, 0.3)
		a.down_state = &"falling"
		a.down_time = 0.0
		v.update_visual(DT, 0.0, 0.0, a)
		assert_eq(v.animator.downs.variant, c[5], "%s fall variant" % c[0])
		v.update_visual(DT, 0.0, 0.0, CombatAnimState.new())
	v.free()


## Knees and fists that the key poses put on the mat sit exactly on it (joint centre one
## body-part radius above the mat), solved through the real rig.
func test_key_pose_contacts_are_exact() -> void:
	var lines := PackedStringArray()
	for arch: StringName in [&"striker", &"wrestler", &"bjj"]:
		var v := _make(arch)
		var d := v.animator.downs
		assert_eq(d.contact_errors.size(), 0, "%s: all contacts reachable %s" % [arch, str(d.contact_errors)])
		var worst := 0.0
		var worst_name := ""
		# [pose, knees on the mat (bit 0 left, bit 1 right), fists on the mat]
		var keys := [
			["quad", d.quad, 3, 3], ["quad_leg_l", d.quad_leg[0], 3, 2], ["quad_leg_r", d.quad_leg[1], 3, 1],
			["fl_knee_l", d.fl_knee[0], 1, 0], ["fl_knee_r", d.fl_knee[1], 2, 0],
			["fb_knee", d.fb_knee, 2, 0], ["fb_kneel", d.fb_kneel, 3, 0], ["fb_post", d.fb_post, 3, 1],
			["fk_knees", d.fk_knees, 3, 0], ["gk_rock", d.gk_rock, 3, 3], ["gk_post", d.gk_post, 2, 0],
			["bk_sit_l", d.bk_sit[0], 0, 1], ["bk_sit_r", d.bk_sit[1], 0, 2], ["gb_sit", d.gb_sit, 0, 2],
		]
		for k: Array in keys:
			var p: FighterPose = k[1]
			v.rig.apply(p)
			for s in 2:
				if int(k[2]) & (1 << s):
					var e := absf(v.rig.knee_pos[s].y - DownPoses.R_KNEE)
					if e > worst:
						worst = e
						worst_name = "%s knee %d" % [k[0], s]
				if int(k[3]) & (1 << s):
					var e2 := absf(v.rig.fist_pos[s].y - DownPoses.POST_Y)
					if e2 > worst:
						worst = e2
						worst_name = "%s fist %d" % [k[0], s]
		lines.append("  %-8s worst mat contact error %.4f m (%s)" % [arch, worst, worst_name])
		assert_lt(worst, 0.006, "%s: %s on the mat (%.4f)" % [arch, worst_name, worst])
		v.free()
	print("\n".join(lines))


## Each fall variant: fall -> down -> get-up -> standing. Measures the largest per-frame
## joint step (pops), the lowest bone (mat), how far the lying body floats above the mat,
## how far a planted foot slides while the knees give, and the end of the get-up vs the
## stance.
func test_falls_and_getups() -> void:
	var lines := PackedStringArray()
	for arch: StringName in [&"striker", &"wrestler", &"bjj"]:
		var ref := _make(arch)
		ref.update_visual(DT, 0.0, 0.0, CombatAnimState.new())
		var stance := TC.end_points(ref)
		ref.free()
		for c: Array in CASES:
			for side: float in [-0.6, 0.4]:
				var v := _make(arch)
				var r := _run_fall(v, c, side, stance)
				var name := "%s %s side %.1f" % [arch, c[0], side]
				if arch == &"striker":
					lines.append("  %-26s fall speed %.3f m/frame, get-up speed %.3f, velocity jump %.4f (%s), lowest bone %.3f m, lying float %.3f m, trunk %.3f m, planted slide %.4f m%s" % [
							name, r.fall_v, r.up_v, r.jerk, r.jerk_at, r.low, r.float, r.torso, r.slide,
							"" if c[2] else ", get-up end %.4f m" % r.end])
				# Peak joint speeds: falls are gravity driven, the get-up has to fit GETUP_TIME (1.1 s
				# from lying to the stance is quicker than a real get-up, so stepping feet reach ~6 m/s).
				assert_lt(r.fall_v, 0.12, "%s: fall speed (%.4f m/frame)" % [name, r.fall_v])
				assert_lt(r.up_v, 0.11, "%s: get-up speed (%.4f m/frame)" % [name, r.up_v])
				# Velocity jumps: hitting the mat is a real abrupt stop; a get-up has none.
				assert_lt(r.jerk, 0.06, "%s: no pop / flip (velocity jump %.4f at %s)" % [name, r.jerk, r.jerk_at])
				assert_lt(r.up_j, 0.05, "%s: smooth get-up (velocity jump %.4f)" % [name, r.up_j])
				assert_gt(r.low, -0.02, "%s: above the mat (%.3f)" % [name, r.low])
				assert_lt(r.float, 0.012, "%s: lying on the mat, not floating (%.3f)" % [name, r.float])
				if c[0] != "leg":
					# The trunk rests on the mat (not propped up by an elbow or a knee).
					assert_lt(r.torso, 0.035, "%s: trunk on the mat (%.3f m above)" % [name, r.torso])
				assert_lt(r.slide, 0.01, "%s: planted feet do not slide (%.4f)" % [name, r.slide])
				if not c[2]:
					assert_lt(r.end, 0.02, "%s: get-up ends in the stance (%.4f)" % [name, r.end])
				v.free()
	print("\n".join(lines))


func _run_fall(v: FighterVisual, c: Array, side: float, stance: PackedVector3Array) -> Dictionary:
	var a := CombatAnimState.new()
	for k in 10:
		v.update_visual(DT, 0.0, 0.0, a)
	_setup_fall(a, c, side)
	var prev := TC.joints(v)
	var vel := PackedVector3Array()
	vel.resize(prev.size())
	var res := {"fall_v": 0.0, "up_v": 0.0, "jerk": 0.0, "jerk_at": "", "up_j": 0.0, "low": INF, "float": 0.0,
			"slide": 0.0, "end": 0.0, "torso": 0.0}
	var feet0 := TC.joints(v)
	var t := 0.0
	var down_for := 2.4
	var total := DamageSystem.FALL_TIME + down_for + (0.0 if c[2] else DamageSystem.GETUP_TIME)
	var fl := 0.0
	var n := 0
	while t < total + 0.2:
		if t < DamageSystem.FALL_TIME:
			a.down_state = &"falling"
			a.down_time = t
		elif t < DamageSystem.FALL_TIME + down_for or c[2]:
			a.down_state = &"down"
			a.down_time = t - DamageSystem.FALL_TIME
		elif t < total:
			a.down_state = &"getting_up"
			a.down_time = t - DamageSystem.FALL_TIME - down_for
		else:
			a.down_state = &""
			a.down_time = 0.0
		if a.down_state != &"falling":
			a.limp = 0.0
		if a.hit_age < 0.9:
			a.hit_age += DT
		else:
			a.hit_zone = &""
		v.update_visual(DT, 0.0, 0.0, a)
		if fl == 0.0:
			fl = v.animator.downs.fall_length()
		var j := TC.joints(v)
		var up := a.down_state == &"getting_up" or a.down_state == &""
		for i in j.size():
			var d := j[i] - prev[i]
			var sp := d.length()
			if up:
				res.up_v = maxf(res.up_v, sp)
			else:
				res.fall_v = maxf(res.fall_v, sp)
			if n > 0:
				var jk := (d - vel[i]).length()
				if up:
					res.up_j = maxf(res.up_j, jk)
				if jk > res.jerk:
					res.jerk = jk
					res.jerk_at = "%s %.2f s joint %d" % [a.down_state, a.down_time, i]
			vel[i] = d
		n += 1
		prev = j
		res.low = minf(res.low, TC.lowest_bone(v))
		# Lying (after the landing settle, before the get-up): the lowest joint touches.
		if a.down_state == &"down" and t > fl + 0.45:
			res.float = maxf(res.float, v.animator.floor_clearance)
			var xf := v.model.transform
			var tc := minf((xf * v.rig.pelvis_pos).y - DownPoses.R_PELVIS, (xf * v.rig.chest_xf.origin).y - DownPoses.R_PELVIS)
			res.torso = maxf(res.torso, tc)
		# Planted feet during the first 0.12 s of the fall (knees give, feet stay).
		if a.down_state == &"falling" and t < 0.12:
			for i: int in [8, 9]:
				if j[i].y < feet0[i].y + 0.004:
					res.slide = maxf(res.slide, Vector2(j[i].x - feet0[i].x, j[i].z - feet0[i].z).length())
		t += DT
	if not c[2]:
		res.end = TC.max_dist(TC.end_points(v), stance)
	return res


## A forward KO next to the fence (facing it): the face-down body stays inside the cage.
func test_face_down_ko_stays_inside_the_cage() -> void:
	var cage := GrappleData.CAGE_INRADIUS
	var v := _make(&"striker")
	var a := CombatAnimState.new()
	a.self_pos = Vector3(3.1, 0.0, 0.0)
	a.self_yaw = PI / 2.0
	a.cage_inradius = cage
	for k in 10:
		v.update_visual(DT, 0.0, 0.0, a)
	_setup_fall(a, CASES[4], 0.5)
	var step := 0.0
	var prev := TC.joints(v)
	for k in 120:
		a.down_state = &"falling" if k * DT < DamageSystem.FALL_TIME else &"down"
		a.down_time = k * DT if k * DT < DamageSystem.FALL_TIME else k * DT - DamageSystem.FALL_TIME
		v.update_visual(DT, 0.0, 0.0, a)
		step = maxf(step, TC.max_step(v, prev))
	var c := cos(a.self_yaw)
	var s := sin(a.self_yaw)
	var worst := 0.0
	for j in TC.joints(v):
		var wx := a.self_pos.x + j.x * c + j.z * s
		var wz := a.self_pos.z - j.x * s + j.z * c
		for i in 8:
			var ang := float(i) * PI / 4.0
			worst = maxf(worst, wx * sin(ang) + wz * cos(ang))
	print("  face-down KO facing the fence: furthest joint %.3f m along a fence normal (fence %.2f), max step %.4f" % [worst, cage, step])
	assert_lt(worst, cage - 0.05, "face-down KO lies inside the fence")
	assert_lt(step, 0.2, "keeping inside the cage does not pop")
	v.free()


## Leg-kick reaction (DownPoses.leg_hit, a delta on the standing pose): the kicked foot only
## moves horizontally while it is off the mat, ends exactly where it started, the reaction
## varies, and leg damage makes it heavier.
func test_leg_kick_reaction() -> void:
	var lines := PackedStringArray()
	var peaks := PackedFloat32Array()
	for hurt: float in [0.0, 1.0]:
		for hv in 3:
			var a := CombatAnimState.new()
			a.hit_zone = &"legs"
			a.hit_strength = 0.8
			a.hit_side = 0.5
			a.limp = hurt
			a.limp_leg = 0
			var d := FighterPose.new()
			var prev := Vector3.ZERO
			var bad := 0.0
			var dip := 0.0
			var lift := 0.0
			var t := 0.0
			while t < 0.95:
				a.hit_age = t
				d.set_zero()
				DownPoses.leg_hit(d, a, hv, hurt)
				var f: Vector3 = d.v[FighterPose.FOOT_L]
				var h := Vector2(f.x - prev.x, f.z - prev.z).length()
				# Horizontal motion while the foot is (nearly) on the mat.
				if f.y < 0.004 and prev.y < 0.004:
					bad = maxf(bad, h)
				prev = f
				dip = minf(dip, (d.v[FighterPose.ADD_HIP_POS] as Vector3).y)
				lift = maxf(lift, f.y)
				t += DT
			a.hit_age = 0.9
			d.set_zero()
			DownPoses.leg_hit(d, a, hv, hurt)
			var rest := 0.0
			for i in FighterPose.COUNT:
				rest = maxf(rest, (d.v[i] as Vector3).length())
			lines.append("  leg kick limp %.0f variant %d: foot lift %.3f m, hip dip %.3f m, slide on the mat %.4f m/frame, after 0.9 s %.4f" % [
					hurt, hv, lift, -dip, bad, rest])
			assert_lt(bad, 0.002, "foot does not slide while on the mat (%.4f)" % bad)
			assert_lt(rest, 1e-4, "reaction ends exactly at rest")
			peaks.append(-dip)
	assert_gt(peaks[3], peaks[0] * 1.2, "a hurt leg reacts heavier")
	assert_gt(absf(peaks[2] - peaks[0]), 0.01, "variants differ")
	print("\n".join(lines))


## Back KO fencing response: the forearm is still raised ~1 s after the landing and lies on
## the mat ~2 s after it, without a pop on the way down.
func test_fencing_arm_drops_onto_the_mat() -> void:
	var v := _make(&"striker")
	var a := CombatAnimState.new()
	for k in 10:
		v.update_visual(DT, 0.0, 0.0, a)
	_setup_fall(a, CASES[1], 0.3)
	var t := 0.0
	var fl := 0.0
	var at_1s := 0.0
	var at_25s := 0.0
	var prev := TC.joints(v)
	var step := 0.0
	while t < 5.0:
		a.down_state = &"falling" if t < DamageSystem.FALL_TIME else &"down"
		a.down_time = t if t < DamageSystem.FALL_TIME else t - DamageSystem.FALL_TIME
		v.update_visual(DT, 0.0, 0.0, a)
		if fl == 0.0:
			fl = v.animator.downs.fall_length()
		var fist := (v.model.transform * v.rig.fist_pos[0]).y
		var since := t - fl
		if absf(since - 1.0) < DT * 0.5:
			at_1s = fist
		if absf(since - 2.5) < DT * 0.5:
			at_25s = fist
		var j := TC.joints(v)
		if since > 0.5:
			step = maxf(step, TC.max_dist(prev, j))
		prev = j
		t += DT
	print("  fencing arm: fist %.3f m above the mat 1 s after landing, %.3f m at 2.5 s, max step after landing %.4f m/frame" % [at_1s, at_25s, step])
	assert_gt(at_1s, 0.25, "arm still raised 1 s after the landing")
	assert_lt(at_25s, DownPoses.POST_Y + 0.03, "arm on the mat 2.5 s after the landing")
	assert_lt(step, 0.05, "the arm drop does not pop")
	v.free()


## Body knockdown: the hands and legs stay out of the own body (BodyCollision capsules) in
## the fall, while lying and in the get-up, built into the keys.
func test_body_knockdown_self_overlap() -> void:
	var bc := BodyCollision.new()
	var lines := PackedStringArray()
	for side: float in [-0.6, 0.4]:
		var v := _make(&"striker")
		var o := _make(&"bjj")
		o.position = Vector3(30.0, 0.0, 0.0)
		var a := CombatAnimState.new()
		for k in 10:
			v.update_visual(DT, 0.0, 0.0, a)
		_setup_fall(a, CASES[2], side)
		var t := 0.0
		var worst := 0.0
		var worst_at := ""
		while t < 4.2:
			if t < 0.6:
				a.down_state = &"falling"
				a.down_time = t
			elif t < 3.0:
				a.down_state = &"down"
				a.down_time = t - 0.6
			elif t < 4.1:
				a.down_state = &"getting_up"
				a.down_time = t - 3.0
			else:
				a.down_state = &""
				a.down_time = 0.0
			a.limp = 0.0
			if a.hit_age < 0.9:
				a.hit_age += DT
			else:
				a.hit_zone = &""
			v.update_visual(DT, 0.0, 0.0, a)
			o.update_visual(DT, 0.0, 0.0, CombatAnimState.new())
			bc.measure(v, o)
			if bc.worst_self[0] > worst:
				worst = bc.worst_self[0]
				worst_at = "%s %.2f s %s" % [a.down_state, a.down_time,
						BodyCollision.pair_name(bc.worst_self_pair[0], bc.worst_self_pair[1])]
			t += DT
		lines.append("  body knockdown side %.1f: worst self overlap %.3f m (%s)" % [side, worst, worst_at])
		assert_lt(worst, 0.045, "body knockdown side %.1f: self overlap %.3f m (%s)" % [side, worst, worst_at])
		v.free()
		o.free()
	print("\n".join(lines))


## KO looseness (secondary springs): the fists and the head really lag / bounce, they are at
## rest again after the settle, and the result does not depend on the frame rate (fixed-step
## integration): the 30 fps and 60 fps runs differ by no more with the springs than without.
func test_ko_secondary_motion() -> void:
	var lines := PackedStringArray()
	for ci in [1, 4]:
		var c: Array = CASES[ci]
		var diff := [0.0, 0.0]
		var lag := 0.0
		var head := 0.0
		var rest := 0.0
		for on in 2:
			var runs: Array = []
			for fps: float in [60.0, 30.0]:
				var v := _make(&"striker")
				v.animator.downs.ko_secondary = on == 1
				var a := CombatAnimState.new()
				for k in 10:
					v.update_visual(DT, 0.0, 0.0, a)
				_setup_fall(a, c, 0.3)
				var dt := 1.0 / fps
				var seq: Array = []
				var n := 0
				while n * dt < 3.0:
					var t := n * dt
					a.down_state = &"falling" if t < DamageSystem.FALL_TIME else &"down"
					a.down_time = t if t < DamageSystem.FALL_TIME else t - DamageSystem.FALL_TIME
					v.update_visual(dt, 0.0, 0.0, a)
					var dp := v.animator.downs
					if on == 1 and fps == 60.0:
						var fl := dp.fall_length()
						lag = maxf(lag, maxf(dp._sec_o1[0].length(), dp._sec_o1[1].length()))
						head = maxf(head, dp._sec_o1[4].length())
						if t > fl + DownPoses.SEC_TAIL:
							for i in DownPoses.SEC_N:
								rest = maxf(rest, dp._sec_o1[i].length())
					if fps == 30.0 or n % 2 == 0:
						seq.append(TC.joints(v))
					n += 1
				runs.append(seq)
				v.free()
			for k in mini(runs[0].size(), runs[1].size()):
				diff[on] = maxf(diff[on], TC.max_dist(runs[0][k], runs[1][k]))
		lines.append("  %s secondary: fist lag up to %.3f m, head point %.3f m, rest after settle %.5f m, 30 vs 60 fps %.4f m (keys only %.4f m)" % [
				c[0], lag, head, rest, diff[1], diff[0]])
		assert_gt(lag, 0.08, "%s: the arms flop (fist lag %.3f)" % [c[0], lag])
		assert_gt(head, 0.03, "%s: the head lags / bounces (%.3f)" % [c[0], head])
		# (Faded out from there on; what is left to fade must be small.)
		assert_lt(rest, 0.01, "%s: at rest after the settle (%.4f)" % [c[0], rest])
		assert_lt(diff[1], diff[0] + 0.002, "%s: frame-rate independent (%.4f vs %.4f)" % [c[0], diff[1], diff[0]])
	print("\n".join(lines))
