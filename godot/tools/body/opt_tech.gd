extends SceneTree
## Key placement search (authoring aid). Runs both fighters through a technique (or a
## takedown) and does a coordinate search on node-frame offsets of chosen channels of one or
## more keys, minimising the worst BodyCollision overlap over the given progress values. It
## prints the best channel values; those are then written into GrapplePoses by hand. It does
## NOT check frame-to-frame jumps: verify every result with the flow tests.
##   ... --script res://tools/body/opt_tech.gd -- --state=mount --action=escape --actor=1
##       --key=1[,2] --us=0.6,0.75,0.9 [--react] [--iters=6] [--step=0.15]
##       [--ch=hip,foot_l,foot_r,knee_l,knee_r,hand_l,hand_r,elbow_l,elbow_r,hiprot,spinerot,neckrot]
##       [--hipz=0.1 --hipy=0.08 --minz=0.15]  (limits: hip travel, feet ahead of the hips)
##   Takedown poses: --state=takedown --td=side_control --actor=0 --akeys=td_drive
##   --react adds the partner's reaction key (GrapplePoses.react_keys) of the technique;
##   --react_only optimizes that key alone.

const ACT_LEN := { &"escape": 0.8, &"sweep": 0.7, &"advance": 0.7, &"getup": 1.0 }
const CH := { "hip": FighterPose.HIP_POS, "foot_l": FighterPose.FOOT_L, "foot_r": FighterPose.FOOT_R,
		"knee_l": FighterPose.KNEE_L, "knee_r": FighterPose.KNEE_R, "hand_l": FighterPose.HAND_L,
		"hand_r": FighterPose.HAND_R, "elbow_l": FighterPose.ELBOW_L, "elbow_r": FighterPose.ELBOW_R,
		"hiprot": FighterPose.HIP_ROT, "spinerot": FighterPose.SPINE_ROT, "neckrot": FighterPose.NECK_ROT }
var td: StringName = &""
var akeys: Array = []
var all_pairs := false

var _frame := 0
var MINZ := 0.15
var HIPZ := 0.1
var HIPY := 0.08
var va: FighterVisual
var vb: FighterVisual
var bc := BodyCollision.new()
var st: StringName
var act: StringName
var actor := 1
var alen := 0.8


func _mk(arch: StringName) -> FighterVisual:
	var v := FighterVisual.new()
	root.add_child(v)
	v.setup(FighterAttributes.ARCHETYPES[arch])
	return v


func _process(_delta: float) -> bool:
	_frame += 1
	if _frame == 2:
		_run()
		return true
	return false


func _fill(aa: CombatAnimState, ab: CombatAnimState) -> void:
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


## Worst overlap (m) at progress u; grip pairs (actor's gloves / forearms) excluded.
func _eval_u(u: float) -> Array:
	var aa := CombatAnimState.new()
	var ab := CombatAnimState.new()
	for an: CombatAnimState in [aa, ab]:
		an.grapple = st
	aa.grapple_role = &"top"
	ab.grapple_role = &"bottom"
	var actor_a: CombatAnimState = aa if actor == 0 else ab
	var dt := 1.0 / 60.0
	var t := 0.0
	var t_end := 1.0 + u * alen
	if td != &"":
		# Start from a settled free stance each time (the takedown blends from the last pose).
		var a0 := CombatAnimState.new()
		var b0 := CombatAnimState.new()
		for i in 90:
			_fill(a0, b0)
			va.update_visual(dt, 0.0, 0.0, a0)
			vb.update_visual(dt, 0.0, 0.0, b0)
		for an: CombatAnimState in [aa, ab]:
			an.grapple = &"takedown"
			an.grapple_landing = td
		t_end = u * GrappleData.TAKEDOWN_TIME
	while t < t_end - 1e-6:
		t += dt
		aa.grapple_time = t
		ab.grapple_time = t
		if t >= 1.0 and td == &"":
			actor_a.grapple_action = act
			actor_a.grapple_action_time = minf(t - 1.0, alen)
			actor_a.grapple_action_len = alen
		_fill(aa, ab)
		va.update_visual(dt, 0.0, 0.0, aa)
		vb.update_visual(dt, 0.0, 0.0, ab)
	bc.measure(va, vb)
	var x: BodyCollision.Body = bc._bodies[0]
	var y: BodyCollision.Body = bc._bodies[1]
	var worst := 0.0
	var wn := ""
	for i in BodyCollision.N:
		for j in BodyCollision.N:
			var ni := String(BodyCollision.NAMES[i])
			var nj := String(BodyCollision.NAMES[j])
			var mine := ni if actor == 0 else nj
			if not all_pairs and (mine.begins_with("glove") or mine.begins_with("fore")):
				continue
			var dp := x.r[i] + y.r[j] - bc._seg_seg(x.a[i], x.b[i], y.a[j], y.b[j])
			if dp > worst:
				worst = dp
				wn = ni + "/" + nj
	return [worst, wn]


func _eval(us: Array) -> Array:
	var w := 0.0
	var s := ""
	for u: float in us:
		var r := _eval_u(u)
		s += " u%.2f:%.1f(%s)" % [u, r[0] * 100.0, r[1]]
		w = maxf(w, r[0])
	return [w, s]


func _run() -> void:
	var klist: Array = [1]
	var us: Array = [0.75]
	var iters := 4
	var react := false
	var react_only := false
	var chs: Array = ["hip", "foot_l", "foot_r", "knee_l", "knee_r"]
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--state="): st = StringName(a.substr(8))
		elif a.begins_with("--action="): act = StringName(a.substr(9))
		elif a.begins_with("--actor="): actor = int(a.substr(8))
		elif a.begins_with("--key="):
			klist = []
			for x in a.substr(6).split(","):
				klist.append(int(x))
		elif a.begins_with("--iters="): iters = int(a.substr(8))
		elif a == "--react": react = true
		elif a == "--react_only":
			react = true
			react_only = true
		elif a == "--all": all_pairs = true
		elif a.begins_with("--td="): td = StringName(a.substr(5))
		elif a.begins_with("--akeys="): akeys = Array(a.substr(8).split(","))
		elif a.begins_with("--minz="): MINZ = float(a.substr(7))
		elif a.begins_with("--hipz="): HIPZ = float(a.substr(7))
		elif a.begins_with("--hipy="): HIPY = float(a.substr(7))
		elif a.begins_with("--us="):
			us = []
			for x in a.substr(5).split(","):
				us.append(float(x))
		elif a.begins_with("--ch="):
			chs = Array(a.substr(5).split(","))
	alen = float(ACT_LEN.get(act, 0.7))
	va = _mk(&"wrestler")
	vb = _mk(&"bjj")
	var l: Vector3 = GrapplePoses.LAYOUT[st]
	va.position = Vector3(l.y, 0.0, l.x)
	va.rotation = Vector3(0.0, l.z, 0.0)
	var gv: FighterVisual = va if actor == 0 else vb
	var keys: Array = []
	if td != &"":
		# a:<key> / b:<key> pick the fighter (A top, B bottom); plain names use --actor.
		for an: String in akeys:
			var fv := gv
			var kn := an
			if an.begins_with("a:") or an.begins_with("b:"):
				fv = va if an.begins_with("a:") else vb
				kn = an.substr(2)
			keys.append(fv.animator.grapples.actions[StringName(kn)])
	elif not react_only:
		for ki: int in klist:
			keys.append(gv.animator.grapples.techs[act][st][ki][1])
	if react:
		# Partner's reaction key: the top's (va) or, for bottom reactions, the bottom's (vb).
		var bkind := GrapplePoses._react_kind_bottom(st, act)
		if bkind != GrapplePoses.RX_NONE:
			keys.append(vb.animator.grapples.react_keys[bkind])
		else:
			keys.append(va.animator.grapples.react_keys[GrapplePoses._react_kind(st, act)])
	var P: Array = []  # [key, channel name]
	for k: GrapplePoses.GKey in keys:
		for c: String in chs:
			P.append([k, c])
	var base: Array = []
	var off: Array = []
	for pr: Array in P:
		var k: GrapplePoses.GKey = pr[0]
		base.append((k.pose.v[CH[pr[1]]] as Vector3) if String(pr[1]).ends_with("rot") else k.root * (k.pose.v[CH[pr[1]]] as Vector3))
		off.append(Vector3.ZERO)
	var val := func(i: int) -> Vector3:
		return (base[i] as Vector3) + (off[i] as Vector3)
	var find := func(k: GrapplePoses.GKey, c: String) -> int:
		for i in P.size():
			if P[i][0] == k and P[i][1] == c:
				return i
		return -1
	var apply := func(i: int) -> void:
		var k: GrapplePoses.GKey = P[i][0]
		k.pose.v[CH[P[i][1]]] = val.call(i) if String(P[i][1]).ends_with("rot") else k.root.inverse() * val.call(i)
	var best: Array = _eval(us)
	print("start %.1f %s" % [best[0] * 100.0, best[1]])
	var step := 0.08
	for a3 in OS.get_cmdline_user_args():
		if a3.begins_with("--step="): step = float(a3.substr(7))
	for it in iters:
		for i in P.size():
			var c: String = P[i][1]
			var hi: int = find.call(P[i][0], "hip")
			for ax in 3:
				for sg: float in [1.0, -1.0]:
					var o: Vector3 = off[i]
					var d := Vector3.ZERO
					d[ax] = step * sg
					off[i] = o + d
					var v: Vector3 = val.call(i)
					var bad := false
					if c == "hip" and (v.y < 0.13 or absf(v.z - (base[i] as Vector3).z) > HIPZ or absf(v.y - (base[i] as Vector3).y) > HIPY):
						bad = true
					if c.begins_with("hand") and v.y < 0.07:
						bad = true
					if c.begins_with("foot") and v.y < 0.08:
						bad = true
					if c.begins_with("foot") and hi >= 0 and v.z < (val.call(hi) as Vector3).z + MINZ:
						bad = true
					if bad:
						off[i] = o
						continue
					apply.call(i)
					var r := _eval(us)
					if r[0] + 0.0005 < best[0]:
						best = r
						print("  it%d k%d %s ax%d %+.2f -> %.1f %s" % [it, keys.find(P[i][0]), c, ax, step * sg, r[0] * 100.0, r[1]])
						break
					off[i] = o
					apply.call(i)
		step *= 0.6
	print("best %.1f %s" % [best[0] * 100.0, best[1]])
	for i in P.size():
		var v: Vector3 = val.call(i)
		print("  k%d %s node (%.3f, %.3f, %.3f)" % [keys.find(P[i][0]), P[i][1], v.x, v.y, v.z])
	quit(0)
