extends TestCase
## Grappling "look" checks on two real fighters placed with the contract layout
## (docs/phase5_grappling.md section 4), as the game renders them:
##  - grips: the fist of every declared grip touches the partner body part it holds
##    (surface gap of the glove to a capsule model of that part);
##  - torso interpenetration: capsule model of pelvis / chest / head of both fighters;
##  - nothing below the mat.
## A = wrestler (top / control / attacker), B = bjj (bottom / held / defender), as in
## character_preview --phase5. `report()` prints the measured table (used by the QA notes).

## Glove radius around the fist centre (m, world).
const FIST_R := 0.05
## Capsule radii (m, world) of the body model.
const R_PELVIS := 0.13
const R_CHEST := 0.13
const R_HEAD := 0.1
const R_NECK := 0.06
const R_THIGH := 0.075
const R_SHIN := 0.05
const R_UPPER := 0.05
const R_FORE := 0.04
## Grip tolerance: |gap| below this counts as touching.
const GRIP_TOL := 0.03
## Allowed torso interpenetration (soft tissue compresses a few cm).
const PEN_TOL := 0.04
## The rear-naked choke compresses the neck: forearm may sit this deep in the neck capsule.
const CHOKE_SQUEEZE := 0.045
## Largest bone move per frame (60 fps) through a technique and its outcome (7 m/s: a
## fast limb in a scramble; an IK flip or a pop jumps 0.2 - 0.5 m in one frame).
const FLOW_MAX := 0.12
## Pair used by report() (the preview pair: the smallest top against the tallest bottom).
const ARCH_A := &"wrestler"
const ARCH_B := &"bjj"

var _vis: Array[FighterVisual] = []
var flow_where := ""


## Scenario table: state, roles, timing, actions and the grips to check.
## Grip: [fighter (0 = A, 1 = B), hand (0 = left, 1 = right), partner part].
static func scenarios() -> Array[Dictionary]:
	var s: Array[Dictionary] = []
	s.append({ n = "clinch", st = &"clinch", ra = &"control", rb = &"held",
			grips = [[0, 0, &"neck"], [0, 1, &"neck"], [1, 0, &"back"], [1, 1, &"back"]] })
	s.append({ n = "clinch_knee", st = &"clinch", ra = &"control", rb = &"held", aa = &"knee", a0 = 0.6, al = 0.55, T = 0.85,
			grips = [[0, 0, &"neck"], [0, 1, &"neck"]] })
	s.append({ n = "shoot", st = &"", aa = &"shoot", al = 0.4, T = 0.38, sep = 0.7, grips = [[0, 0, &"thigh"], [0, 1, &"thigh"]] })
	s.append({ n = "sprawl", st = &"", aa = &"stuffed", al = 0.7, T = 0.3, sep = 0.7, ba = &"sprawl", bl = 0.6, b0 = 0.0,
			grips = [[1, 0, &"back"], [1, 1, &"back"]] })
	s.append({ n = "td_entry", st = &"takedown", ra = &"top", rb = &"bottom", T = 0.25,
			grips = [[0, 0, &"thigh"], [0, 1, &"thigh"]] })
	s.append({ n = "td_lift", st = &"takedown", ra = &"top", rb = &"bottom", T = 0.5, grips = [] })
	# Takedown landing straight in half guard (CombatAnimState.grapple_landing).
	s.append({ n = "td_half_75", st = &"takedown", ra = &"top", rb = &"bottom", T = 0.675, land = &"half_guard", grips = [] })
	s.append({ n = "td_half_end", st = &"takedown", ra = &"top", rb = &"bottom", T = 0.9, land = &"half_guard",
			grips = [[0, 1, &"head"], [1, 0, &"back"]] })
	# The shooter flattened by the sprawl itself (opp_grapple_action), mid-sprawl.
	s.append({ n = "sprawl_react", st = &"", aa = &"shoot", al = 0.4, T = 0.38, sep = 0.7, ba = &"sprawl", bl = 0.6, b0 = 0.0,
			grips = [[1, 0, &"back"], [1, 1, &"back"]] })
	s.append({ n = "guard", st = &"guard", ra = &"top", rb = &"bottom", prev = &"takedown",
			grips = [[0, 0, &"chest"], [0, 1, &"chest"], [1, 0, &"forearm"], [1, 1, &"forearm"]] })
	s.append({ n = "half_guard", st = &"half_guard", ra = &"top", rb = &"bottom", prev = &"takedown",
			grips = [[0, 1, &"head"], [1, 0, &"back"]] })
	s.append({ n = "side_control", st = &"side_control", ra = &"top", rb = &"bottom", prev = &"takedown",
			grips = [[0, 1, &"head"], [1, 0, &"hips"], [1, 1, &"neck"]] })
	s.append({ n = "mount", st = &"mount", ra = &"top", rb = &"bottom", prev = &"takedown",
			grips = [[0, 0, &"chest"], [0, 1, &"chest"], [1, 0, &"hips"], [1, 1, &"hips"]] })
	s.append({ n = "back", st = &"back", ra = &"top", rb = &"bottom", prev = &"takedown",
			grips = [[0, 0, &"chest"], [0, 1, &"chest"]] })
	s.append({ n = "back_choke", st = &"back", ra = &"top", rb = &"bottom", prev = &"takedown",
			aa = &"choking", a0 = 0.6, al = 5.0, T = 1.5, choke = 0.6, ba = &"hand_fight", b0 = 1.38, bl = 0.3,
			grips = [[0, 1, &"neck", &"fore"], [0, 0, &"fore_r", &"self"], [1, 0, &"forearm"], [1, 1, &"forearm"]] })
	s.append({ n = "mount_punch", st = &"mount", ra = &"top", rb = &"bottom", prev = &"takedown",
			aa = &"g_punch", a0 = 0.6, al = 0.43, T = 0.78, grips = [[0, 1, &"head"]] })
	s.append({ n = "mount_elbow", st = &"mount", ra = &"top", rb = &"bottom", prev = &"takedown",
			aa = &"g_elbow", a0 = 0.6, al = 0.65, T = 0.92, grips = [[0, 1, &"head", &"elbow"]] })
	s.append_array(tech_scenarios())
	return s


## Position techniques at the end of each key phase: [state, action, actor (0 = top A,
## 1 = bottom B), duration, [[u, grips], ...]].
const TECHS := [
	[&"guard", &"getup", 1, 0.9, [[0.25, [[1, 0, &"upper_r"]]], [0.5, []], [0.96, []]]],
	[&"side_control", &"escape", 1, 0.8, [[0.35, [[1, 0, &"hips"], [1, 1, &"neck"]]], [0.8, [[1, 0, &"hips"], [1, 1, &"neck"]]]]],
	[&"half_guard", &"escape", 1, 0.8, [[0.4, []], [0.8, []]]],
	[&"mount", &"escape", 1, 0.8, [[0.3, [[1, 0, &"forearm"], [1, 1, &"forearm"]]], [0.75, [[1, 0, &"thigh"], [1, 1, &"hips"]]]]],
	[&"back", &"escape", 1, 0.8, [[0.37, [[1, 0, &"forearm"], [1, 1, &"glove"]]], [0.9, []]]],
	[&"guard", &"sweep", 1, 0.7, [[0.35, [[1, 0, &"back"]]], [0.8, [[1, 0, &"back"]]]]],
	[&"half_guard", &"sweep", 1, 0.7, [[0.35, [[1, 0, &"back"]]], [0.85, [[1, 0, &"back"], [1, 1, &"thigh"]]]]],
	[&"guard", &"advance", 0, 0.7, [[0.35, [[0, 0, &"thigh"], [0, 1, &"thigh"]]], [0.8, [[0, 1, &"head"], [0, 0, &"chest"]]]]],
	[&"half_guard", &"advance", 0, 0.7, [[0.4, [[0, 1, &"head"]]], [0.8, [[0, 1, &"head"], [0, 0, &"hips"]]]]],
	[&"side_control", &"advance", 0, 0.7, [[0.4, []], [0.8, []]]],
	[&"mount", &"advance", 0, 0.9, [[0.3, [[0, 1, &"chest"]]], [0.46, [[0, 1, &"chest"], [0, 0, &"head"]]], [0.64, [[0, 1, &"chest"]]], [0.81, [[0, 0, &"chest"], [0, 1, &"chest"]]], [0.97, [[0, 0, &"chest"], [0, 1, &"chest"]]]]],
]


static func tech_scenarios() -> Array[Dictionary]:
	var s: Array[Dictionary] = []
	for e: Array in TECHS:
		for ph: Array in e[4]:
			var u: float = ph[0]
			var d := { n = "%s_%s_%d" % [e[0], e[1], roundi(u * 100.0)], st = e[0], ra = &"top", rb = &"bottom",
					prev = &"takedown", T = 0.5 + u * float(e[3]) + 0.001, grips = ph[1] }
			if int(e[2]) == 0:
				d.merge({ aa = e[1], a0 = 0.5, al = e[3] })
			else:
				d.merge({ ba = e[1], b0 = 0.5, bl = e[3] })
			s.append(d)
	return s


func after_each() -> void:
	for v in _vis:
		if is_instance_valid(v):
			v.free()
	_vis.clear()


func _make(arch: StringName) -> FighterVisual:
	var v := FighterVisual.new()
	(Engine.get_main_loop() as SceneTree).root.add_child(v)
	v.setup(FighterAttributes.ARCHETYPES[arch])
	v.animator.idle_enabled = false
	_vis.append(v)
	return v


static func pose_global(sk: Skeleton3D, b: int) -> Transform3D:
	var t := sk.get_bone_pose(b)
	var p := sk.get_bone_parent(b)
	while p >= 0:
		t = sk.get_bone_pose(p) * t
		p = sk.get_bone_parent(p)
	return t


static func bone_w(v: FighterVisual, b: int) -> Transform3D:
	return v.transform * v.model.transform * pose_global(v.skeleton, b)


## World capsules [a, b, radius] of one body part of `v`.
static func part(v: FighterVisual, name: StringName) -> Array:
	var r := v.rig
	var pel := bone_w(v, r.b_pelvis).origin
	var s1 := bone_w(v, r.b_spine[0]).origin
	var s3 := bone_w(v, r.b_spine[2]).origin
	var nk := bone_w(v, r.b_neck).origin
	var hd := bone_w(v, r.b_head)
	var hc := hd * (Vector3(0.0, 0.09, 0.02) / v.height_scale * v.height_scale)
	match name:
		&"head":
			return [[hc, hc, R_HEAD]]
		&"neck":
			return [[nk, hd.origin, R_NECK]]
		&"chest", &"back":
			return [[s1, s3, R_CHEST]]
		&"hips":
			return [[pel, s1, R_PELVIS]]
		&"torso":
			return [[pel, s1, R_PELVIS], [s1, s3, R_CHEST], [hc, hc, R_HEAD]]
		&"thigh":
			var out := []
			for s in 2:
				out.append([bone_w(v, r.b_thigh[s]).origin, bone_w(v, r.b_calf[s]).origin, R_THIGH])
			return out
		&"upper_l", &"upper_r":
			var si := 0 if name == &"upper_l" else 1
			return [[bone_w(v, r.b_upper[si]).origin, bone_w(v, r.b_lower[si]).origin, R_UPPER]]
		&"forearm":
			var out := []
			for s in 2:
				out.append([bone_w(v, r.b_lower[s]).origin, bone_w(v, r.b_hand[s]).origin, R_FORE])
			return out
	return []


static func fist_w(v: FighterVisual, s: int) -> Vector3:
	return bone_w(v, v.rig.b_hand[s]) * Vector3(0.0, FighterRig.FIST_OFFSET, 0.0)


## Closest distance between segments p1-q1 and p2-q2.
static func seg_dist(p1: Vector3, q1: Vector3, p2: Vector3, q2: Vector3) -> float:
	var d1 := q1 - p1
	var d2 := q2 - p2
	var r := p1 - p2
	var a := d1.dot(d1)
	var e := d2.dot(d2)
	var f := d2.dot(r)
	var s := 0.0
	var t := 0.0
	if a <= 1e-9 and e <= 1e-9:
		return p1.distance_to(p2)
	if a <= 1e-9:
		t = clampf(f / e, 0.0, 1.0)
	else:
		var c := d1.dot(r)
		if e <= 1e-9:
			s = clampf(-c / a, 0.0, 1.0)
		else:
			var b := d1.dot(d2)
			var den := a * e - b * b
			s = clampf((b * f - c * e) / den, 0.0, 1.0) if den > 1e-9 else 0.0
			t = (b * s + f) / e
			if t < 0.0:
				t = 0.0
				s = clampf(-c / a, 0.0, 1.0)
			elif t > 1.0:
				t = 1.0
				s = clampf((b - c) / a, 0.0, 1.0)
	return (p1 + d1 * s).distance_to(p2 + d2 * t)


## BodyCollision capsule indices of a named body part (what a grip may hold).
static func bc_parts(name: StringName) -> PackedInt32Array:
	var BC := BodyCollision
	match name:
		&"head":
			return PackedInt32Array([BC.HEAD])
		&"neck":
			return PackedInt32Array([BC.NECK])
		&"chest", &"back":
			return PackedInt32Array([BC.CHEST, BC.ABDOMEN])
		&"hips":
			return PackedInt32Array([BC.PELVIS, BC.ABDOMEN])
		&"torso":
			return PackedInt32Array([BC.PELVIS, BC.ABDOMEN, BC.CHEST, BC.HEAD])
		&"thigh":
			return PackedInt32Array([BC.THIGH_L, BC.THIGH_R])
		&"upper_l":
			return PackedInt32Array([BC.UPPER_L])
		&"upper_r":
			return PackedInt32Array([BC.UPPER_R])
		&"forearm":
			return PackedInt32Array([BC.FORE_L, BC.FORE_R])
		&"fore_r":
			return PackedInt32Array([BC.FORE_R])
		&"glove":
			return PackedInt32Array([BC.GLOVE_L, BC.GLOVE_R])
	var i := BC.NAMES.find(name)
	return PackedInt32Array([i]) if i >= 0 else PackedInt32Array()


## Surface gap (m, negative = inside) between capsule `i` of `hand` and the part `name` of
## `body`, both as BodyCollision builds them from the rendered bodies: a grip is one limb
## thickness (the glove / forearm capsule) off the body surface.
static func bc_gap(hand: FighterVisual, i: int, body: FighterVisual, name: StringName) -> float:
	var bc := BodyCollision.new()
	if not bc._load(0, hand) or not bc._load(1, body):
		return INF
	var x: BodyCollision.Body = bc._bodies[0]
	var y: BodyCollision.Body = bc._bodies[1]
	var best := INF
	for j in bc_parts(name):
		best = minf(best, bc._seg_seg(x.a[i], x.b[i], y.a[j], y.b[j]) - x.r[i] - y.r[j])
	return best


## Surface gap of a glove to a body part (negative = inside).
static func grip_gap(hand: FighterVisual, s: int, body: FighterVisual, name: StringName) -> float:
	return bc_gap(hand, BodyCollision.GLOVE_L + s, body, name)


## Surface gap of the forearm (elbow - wrist) of arm `s` to a body part.
static func fore_gap(hand: FighterVisual, s: int, body: FighterVisual, name: StringName) -> float:
	return bc_gap(hand, BodyCollision.FORE_L + s, body, name)


## Deepest torso-torso interpenetration between the two fighters (m, >= 0).
static func torso_pen(a: FighterVisual, b: FighterVisual) -> float:
	var worst := 0.0
	for ca: Array in part(a, &"torso"):
		for cb: Array in part(b, &"torso"):
			var d := seg_dist(ca[0], ca[1], cb[0], cb[1])
			worst = maxf(worst, float(ca[2]) + float(cb[2]) - d)
	return worst


static func lowest(v: FighterVisual) -> float:
	var low := INF
	for b in v.skeleton.get_bone_count():
		if b != v.rig.b_root:
			low = minf(low, bone_w(v, b).origin.y)
	return low


func _reset(a: CombatAnimState) -> void:
	a.grapple = &""
	a.grapple_role = &""
	a.grapple_prev = &""
	a.grapple_prev_role = &""
	a.grapple_action = &""
	a.block = 0.0
	a.choke = 0.0
	a.tapped = false
	a.ko = false
	a.hit_zone = &""


## Places and runs scenario `d`; returns { pen = max torso pen over the run, low, grips }.
func run(d: Dictionary, va: FighterVisual, vb: FighterVisual) -> Dictionary:
	var st: StringName = d.get("st", &"")
	var lay := st
	vb.position = Vector3.ZERO
	vb.rotation = Vector3.ZERO
	if GrapplePoses.LAYOUT.has(lay):
		var l: Vector3 = GrapplePoses.LAYOUT[lay]
		va.position = Vector3(l.y, 0.0, l.x)
		va.rotation = Vector3(0.0, l.z, 0.0)
	else:
		va.position = Vector3(0.0, 0.0, float(d.get("sep", 1.0)))
		va.rotation = Vector3(0.0, PI, 0.0)
	var anims: Array[CombatAnimState] = [CombatAnimState.new(), CombatAnimState.new()]
	var vs: Array[FighterVisual] = [va, vb]
	for i in 2:
		_reset(anims[i])
		for k in 20:
			vs[i].update_visual(1.0 / 60.0, 0.0, 0.0, anims[i])
	var dt := 1.0 / 60.0
	var T := float(d.get("T", 1.0))
	var t := 0.0
	var pen := 0.0
	var low := INF
	var fast := 0.0
	var arm: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO]
	while t < T - 1e-6:
		var step := minf(dt, T - t)
		t += step
		for i in 2:
			var a := anims[i]
			a.grapple = st
			a.grapple_role = d.get("ra", &"") if i == 0 else d.get("rb", &"")
			a.grapple_prev = d.get("prev", &"")
			a.grapple_prev_role = (&"top" if i == 0 else &"bottom") if a.grapple_prev == &"takedown" else &""
			a.grapple_time = t
			a.grapple_landing = d.get("land", &"") if st == &"takedown" else &""
			var act: StringName = d.get("aa", &"") if i == 0 else d.get("ba", &"")
			var t0: float = float(d.get("a0", 0.0)) if i == 0 else float(d.get("b0", 0.0))
			var al: float = float(d.get("al", 0.5)) if i == 0 else float(d.get("bl", 0.5))
			if act != &"" and t >= t0 and t <= t0 + al:
				a.grapple_action = act
				a.grapple_action_time = t - t0
				a.grapple_action_len = al
			else:
				a.grapple_action = &""
			a.choke = float(d.get("choke", 0.0)) * clampf((t - 0.6) / 0.5, 0.0, 1.0)
		fill_opp(vs, anims)
		for i in 2:
			vs[i].update_visual(step, 0.0, 0.0, anims[i])
			var fist := fist_w(vs[i], 1)
			var elbow := bone_w(vs[i], vs[i].rig.b_lower[1]).origin
			if anims[i].grapple_action != &"" and anims[i].grapple_action_time > dt:
				fast = maxf(fast, maxf(fist.distance_to(arm[i]), elbow.distance_to(arm[i + 2])) / step)
			arm[i] = fist
			arm[i + 2] = elbow
		if t > 0.3 * T:
			pen = maxf(pen, torso_pen(va, vb))
		low = minf(low, minf(lowest(va), lowest(vb)))
	var gr := []
	for g: Array in d.get("grips", []):
		var hv := vs[int(g[0])]
		var bv := vs[1 - int(g[0])]
		var mode: StringName = g[3] if g.size() > 3 else &""
		if mode == &"self":
			bv = hv
		if mode == &"elbow":
			gr.append(elbow_gap(hv, int(g[1]), bv, g[2]))
			continue
		gr.append(fore_gap(hv, int(g[1]), bv, g[2]) if mode == &"fore" else grip_gap(hv, int(g[1]), bv, g[2]))
	return { pen = pen, low = low, grips = gr, end_pen = torso_pen(va, vb), fast = fast,
			lift = Vector2(va.animator.root_xf.origin.y, vb.animator.root_xf.origin.y),
			low_bones = "%s/%s" % [lowest_name(va), lowest_name(vb)] }


## Prints the measured table for every scenario.
func report() -> Array:
	var va := _make(ARCH_A)
	var vb := _make(ARCH_B)
	var rows := []
	for d in scenarios():
		var r := run(d, va, vb)
		var gs := ""
		var gl: Array = d.get("grips", [])
		for i in gl.size():
			gs += "%s%s>%s %+.3f  " % ["AB"[int(gl[i][0])], "LR"[int(gl[i][1])], gl[i][2], r.grips[i]]
		print("  %-13s pen %.3f (end %.3f)  low %+.3f (%s)  lift %.3f/%.3f  %s" % [d.n, r.pen, r.end_pen, r.low, r.low_bones, r.lift.x, r.lift.y, gs])
		rows.append([d, r])
	return rows


func test_grapple_look_grips_contact_and_mat() -> void:
	var rows := report()
	for row: Array in rows:
		var d: Dictionary = row[0]
		var r: Dictionary = row[1]
		assert_gt(r.low, -0.02, "%s: lowest bone %.3f m" % [d.n, r.low])
		assert_lt(r.end_pen, PEN_TOL, "%s: torso interpenetration %.3f m" % [d.n, r.end_pen])
		var gl: Array = d.get("grips", [])
		for i in gl.size():
			var gap: float = r.grips[i]
			# The choking forearm squeezes the throat: up to CHOKE_SQUEEZE into the neck is the technique.
			var fore: bool = gl[i].size() > 3 and gl[i][3] == &"fore"
			var ok := gap < GRIP_TOL and gap > -(CHOKE_SQUEEZE if fore else GRIP_TOL)
			assert_true(ok, "%s: grip %s hand %d on %s gap %.3f m" % [d.n, "AB"[int(gl[i][0])], gl[i][1], gl[i][2], gap])


## Body sizes that meet: smallest top on the tallest bottom, the other way round, even.
const SIZES := [[&"wrestler", &"bjj"], [&"bjj", &"wrestler"], [&"striker", &"striker"]]
## A strike has landed when fist, elbow or knee is this close to the surface at the impact...
const HIT_TOL := 0.045
## ... and a blow to the body may press this far into the soft part.
const HIT_PRESS := 0.05
## Fastest fist / elbow of the striking arm (m/s): a hard punch, not a jump of the pose.
const HIT_SPEED := 12.5
## Highest place for the lower side of the head of a fighter flat on his back (m).
const HEAD_ON_MAT := 0.09


## Every strike in a hold arrives: at its impact the fist, the elbow or the knee is on the
## part it is thrown at, the bodies do not sink into each other for it, and the arm gets
## there at the speed of a punch.
func test_strikes_in_a_hold_land_on_the_body() -> void:
	for pair: Array in SIZES:
		var va := _make(pair[0])
		var vb := _make(pair[1])
		var who := "%s on %s" % pair
		for st: StringName in GrapplePoses.GROUND_STATES:
			for id: StringName in [&"g_punch", &"g_elbow", &"g_body"]:
				if st != &"guard" or id != &"g_elbow":  # (that one is thrown as a punch)
					_check_hit(st, id, 0, va, vb, who)
		_check_hit(&"guard", &"g_up_punch", 1, va, vb, who)
		_check_hit(&"clinch", &"short_punch", 0, va, vb, who)
		_check_hit(&"clinch", &"knee", 0, va, vb, who)


func _check_hit(st: StringName, id: StringName, actor: int, va: FighterVisual, vb: FighterVisual, pair: String) -> void:
	var data: Dictionary = GrappleData.STRIKES[id]
	var stands := st == &"clinch"
	var d := { n = id, st = st, ra = &"control" if stands else &"top", rb = &"held" if stands else &"bottom",
			prev = &"" if stands else &"takedown", T = 0.6 + float(data.windup) + 0.001, grips = [] }
	var k := "a" if actor == 0 else "b"
	d[k + "a"] = id
	d[k + "0"] = 0.6
	d[k + "l"] = float(data.windup) + float(data.recovery)
	var r := run(d, va, vb)
	var by: FighterVisual = va if actor == 0 else vb
	var on: FighterVisual = vb if actor == 0 else va
	var to: StringName = &"head" if data.zone == &"head" else &"chest"
	var gap := 0.0
	match id:
		&"g_elbow":
			gap = elbow_gap(by, 1, on, to)
		&"knee":
			gap = minf(bc_gap(by, BodyCollision.THIGH_R, on, to), bc_gap(by, BodyCollision.SHIN_R, on, to))
		_:
			gap = grip_gap(by, 1, on, to)
	var who := "%s %s, %s" % [st, id, pair]
	print("  hit %-44s gap %+.3f pen %.3f arm %.1f m/s" % [who, gap, r.end_pen, r.fast])
	assert_true(gap < HIT_TOL and gap > -(HIT_TOL if to == &"head" else HIT_PRESS), "%s: %.3f m off the %s" % [who, gap, to])
	assert_lt(r.end_pen, PEN_TOL, "%s: torso interpenetration %.3f m" % [who, r.end_pen])
	assert_lt(r.fast, HIT_SPEED, "%s: arm moves %.1f m/s" % [who, r.fast])


## A fighter flat on his back lays his head down (it used to hover a hand's breadth up).
func test_head_of_the_lying_fighter_rests_on_the_mat() -> void:
	for pair: Array in SIZES:
		var va := _make(pair[0])
		var vb := _make(pair[1])
		for st: StringName in [&"half_guard", &"side_control", &"mount"]:
			run({ n = st, st = st, ra = &"top", rb = &"bottom", prev = &"takedown", T = 1.0 }, va, vb)
			var c: Array = part(vb, &"head")[0]
			var y: float = minf(c[0].y, c[1].y) - float(c[2])
			assert_true(y > -0.02 and y < HEAD_ON_MAT, "%s, %s on %s: head %.3f m above the mat" % [st, pair[0], pair[1], y])


## Surface gap of the elbow tip (elbow joint + forearm radius) to a body part.
static func elbow_gap(hand: FighterVisual, s: int, body: FighterVisual, name: StringName) -> float:
	var e := bone_w(hand, hand.rig.b_lower[s]).origin
	var best := INF
	for c: Array in part(body, name):
		best = minf(best, seg_dist(e, e, c[0], c[1]) - float(c[2]) - R_FORE)
	return best


## Name of the lowest bone of `v` (report).
static func lowest_name(v: FighterVisual) -> String:
	var low := INF
	var nm := ""
	for b in v.skeleton.get_bone_count():
		if b != v.rig.b_root and bone_w(v, b).origin.y < low:
			low = bone_w(v, b).origin.y
			nm = v.skeleton.get_bone_name(b)
	return nm


## Largest per-frame bone move (m, 60 fps) of both fighters through hold -> technique ->
## outcome step -> next state (`stop` >= 1), or stopped (blocked / held) at progress `stop`
## and back into the hold.
func tech_flow(e: Array, stop: float, va: FighterVisual, vb: FighterVisual) -> float:
	var ok := stop >= 1.0
	var st: StringName = e[0]
	var id: StringName = e[1]
	var actor := int(e[2])
	var al := float(e[3])
	var l: Vector3 = GrapplePoses.LAYOUT[st]
	vb.position = Vector3.ZERO
	vb.rotation = Vector3.ZERO
	va.position = Vector3(l.y, 0.0, l.x)
	va.rotation = Vector3(0.0, l.z, 0.0)
	var vs: Array[FighterVisual] = [va, vb]
	var anims: Array[CombatAnimState] = [CombatAnimState.new(), CombatAnimState.new()]
	var to: StringName = st
	if ok:
		match id:
			&"advance": to = GrappleData.ADVANCE_TO[st]
			&"escape": to = GrappleData.ESCAPE_TO[st]
			&"sweep": to = GrappleData.SWEEP_TO[st]
			_: to = &"standup"
	var dt := 1.0 / 60.0
	var t := 0.0
	var worst := 0.0
	var last := PackedVector3Array()
	var where := ""
	var v: FighterVisual = vs[actor]
	while t < 0.4 + al + 0.7:
		t += dt
		var ta := t - 0.4
		var after := ta > al
		for i in 2:
			var a := anims[i]
			var role := &"top" if i == 0 else &"bottom"
			if after and to != st:
				a.grapple = to
				a.grapple_prev = st
				a.grapple_prev_role = role
				if id == &"sweep":
					role = &"bottom" if i == 0 else &"top"
				a.grapple_time = ta - al
			else:
				a.grapple = st
				a.grapple_prev = &"takedown"
				a.grapple_prev_role = role
				a.grapple_time = t + 1.0
			a.grapple_role = role
			a.grapple_action = &""
			a.grapple_action_ok = false
			if i == actor and ta >= 0.0 and ta <= al * minf(stop, 1.0) + dt * 1.01:
				a.grapple_action = id
				a.grapple_action_time = minf(ta, al)
				a.grapple_action_len = al
				a.grapple_action_ok = ok and ta > al
		fill_opp(vs, anims)
		for i in 2:
			vs[i].update_visual(dt, 0.0, 0.0, anims[i])
		# Both fighters: the actor and the partner reacting to it.
		var cur := PackedVector3Array()
		for fv in vs:
			for b in fv.skeleton.get_bone_count():
				cur.append(bone_w(fv, b).origin)
		if last.size() == cur.size() and ta > -0.05:
			var fw := 0.0
			var nb := v.skeleton.get_bone_count()
			for fi in 2:
				for b: int in flow_bones(vs[fi]):
					var dd := cur[b + fi * nb].distance_to(last[b + fi * nb])
					fw = maxf(fw, dd)
					if dd > worst:
						worst = dd
						where = "%s%s@%.2f" % ["AB"[fi], vs[fi].skeleton.get_bone_name(b), ta / al]
			if fw > 0.1:
				where += " %.2f:%.2f" % [ta / al, fw]
		last = cur
	flow_where = where
	return worst


## Techniques move in one piece: no pop entering, inside, or leaving them (success into
## the next state, failure back into the hold). Measured per frame at 60 fps.
## The choke is one only when the forearm lies across the FRONT of the throat: from his right
## to the left side of the neck, in front of it (contact alone would also pass behind it).
func test_choking_forearm_lies_across_the_front_of_the_throat() -> void:
	var va := _make(ARCH_A)
	var vb := _make(ARCH_B)
	for d in scenarios():
		if d.n != "back_choke":
			continue
		run(d, va, vb)
		var bc := BodyCollision.new()
		assert_true(bc._load(0, va) and bc._load(1, vb), "bodies loaded")
		var x: BodyCollision.Body = bc._bodies[0]
		var y: BodyCollision.Body = bc._bodies[1]
		var neck := y.a[BodyCollision.NECK].lerp(y.b[BodyCollision.NECK], 0.5)
		var to_chest := (BodyCollision.world_xf(vb).basis * vb.model.transform.basis * vb.rig.chest_xf.basis).orthonormalized().inverse()
		# Forearm in the frame of his chest (x = his left, z = front), seen from his neck.
		var e := to_chest * (x.a[BodyCollision.FORE_R] - neck)
		var w := to_chest * (x.b[BodyCollision.FORE_R] - neck)
		assert_true((e.x < 0.0) != (w.x < 0.0), "forearm crosses the neck line (x %.2f .. %.2f)" % [e.x, w.x])
		var c := e.lerp(w, clampf(e.x / (e.x - w.x), 0.0, 1.0)) if absf(e.x - w.x) > 0.001 else e
		assert_gt(c.z, 0.05, "forearm in front of the throat (z %.3f m)" % c.z)
		assert_lt(absf(c.y), 0.08, "forearm at the height of the throat (y %.3f m)" % c.y)


func test_techniques_flow_without_pops() -> void:
	var va := _make(ARCH_A)
	var vb := _make(ARCH_B)
	for e: Array in TECHS:
		# Success, held at the last moment, blocked early and half way.
		for stop: float in [1.0, GrappleData.DENY_UNTIL, 0.3, 0.5]:
			var w := tech_flow(e, stop, va, vb)
			print("  flow %-13s %-8s %.2f max %.3f m/frame (%s)" % [e[0], e[1], stop, w, flow_where])
			assert_lt(w, FLOW_MAX, "%s %s to %.2f: bone moved %.3f m in one frame" % [e[0], e[1], stop, w])


## Body bones for the flow check: no finger / toe-tip marker bones.
## Techniques that follow each other, as GrappleSystem plays them: the top's chain of passes,
## the bottom's escapes, a block answered by the other fighter's move (which starts while
## the stopped technique still relaxes), and a second try.
## [state, [[id, actor (0 = top A, 1 = bottom B), length, stop (as in tech_flow), gap before], ...]]
const CHAINS := [
	[&"guard", [[&"advance", 0, 0.8, 1.0, 0.4], [&"advance", 0, 0.8, 1.0, 0.0], [&"advance", 0, 0.8, 1.0, 0.0]]],
	[&"mount", [[&"escape", 1, 0.8, 1.0, 0.4], [&"escape", 1, 0.8, 1.0, 0.0], [&"getup", 1, 0.9, 1.0, 0.0]]],
	[&"side_control", [[&"escape", 1, 0.8, 1.0, 0.4], [&"sweep", 1, 0.8, 0.72, 0.0], [&"advance", 0, 0.7, 1.0, 0.1]]],
	[&"guard", [[&"advance", 0, 0.7, 0.5, 0.4], [&"sweep", 1, 0.7, 0.6, 0.1], [&"advance", 0, 0.7, 1.0, 0.1]]],
	[&"guard", [[&"advance", 0, 0.7, 0.7, 0.4], [&"getup", 1, 0.9, 1.0, 0.05]]],
	[&"half_guard", [[&"advance", 0, 0.7, 0.72, 0.4], [&"escape", 1, 0.7, 1.0, 0.05]]],
	[&"half_guard", [[&"escape", 1, 0.7, 0.7, 0.4], [&"advance", 0, 0.7, 1.0, 0.05]]],
	[&"side_control", [[&"advance", 0, 0.7, 0.5, 0.4], [&"escape", 1, 0.7, 1.0, 0.05]]],
	[&"side_control", [[&"escape", 1, 0.7, 0.72, 0.4], [&"advance", 0, 0.7, 1.0, 0.05]]],
	[&"mount", [[&"escape", 1, 0.8, 0.5, 0.4], [&"escape", 1, 0.8, 1.0, 0.45]]],
	[&"back", [[&"escape", 1, 0.8, 0.6, 0.4], [&"escape", 1, 0.8, 1.0, 0.45]]],
	[&"side_control", [[&"advance", 0, 0.8, 1.0, 0.4], [&"advance", 0, 0.9, 1.0, 0.0], [&"escape", 1, 0.8, 1.0, 0.0]]],
	[&"mount", [[&"advance", 0, 0.9, 0.72, 0.4], [&"escape", 1, 0.8, 1.0, 0.05]]],
	[&"mount", [[&"escape", 1, 0.8, 0.6, 0.4], [&"advance", 0, 0.9, 1.0, 0.05]]],
	[&"mount", [[&"advance", 0, 0.9, 0.5, 0.4], [&"advance", 0, 0.9, 1.0, 0.45]]],
	[&"mount", [[&"escape", 1, 0.8, 0.7, 0.4], [&"advance", 0, 0.75, 1.0, 0.0]]],
]


## Largest per-frame bone move (m, 60 fps) of both fighters through a row of CHAINS. The
## top's node follows the layouts like GrappleSystem._write_layout.
func chain_flow(st: StringName, steps: Array, va: FighterVisual, vb: FighterVisual) -> float:
	var l: Vector3 = GrapplePoses.LAYOUT[st]
	vb.position = Vector3.ZERO
	vb.rotation = Vector3.ZERO
	va.position = Vector3(l.y, 0.0, l.x)
	va.rotation = Vector3(0.0, l.z, 0.0)
	var vs: Array[FighterVisual] = [va, vb]
	var anims: Array[CombatAnimState] = [CombatAnimState.new(), CombatAnimState.new()]
	var dt := 1.0 / 60.0
	var prev := &"takedown"
	var st_t := 1.0
	var k := 0
	var at: float = -float(steps[0][4])
	var tail := 0.9
	var worst := 0.0
	var last := PackedVector3Array()
	flow_where = ""
	while tail > 0.0:
		st_t += dt
		var id := &""
		var actor := 0
		var length := 0.0
		var ok := false
		var step := k
		if k >= steps.size():
			tail -= dt
		else:
			at += dt
			if at >= 0.0:
				id = steps[k][0]
				actor = steps[k][1]
				length = steps[k][2]
				if at >= length * minf(steps[k][3], 1.0):
					if float(steps[k][3]) >= 1.0:
						ok = true
						prev = st
						match id:
							&"advance": st = GrappleData.ADVANCE_TO[st]
							&"escape": st = GrappleData.ESCAPE_TO[st]
							_: st = &"standup"
						st_t = 0.0
					else:
						id = &""
					k += 1
					at = -float(steps[k][4]) if k < steps.size() else 0.0
		for i in 2:
			var a := anims[i]
			_reset(a)
			a.grapple = st
			a.grapple_role = &"top" if i == 0 else &"bottom"
			a.grapple_prev = prev
			a.grapple_prev_role = a.grapple_role
			a.grapple_time = st_t
			a.grapple_action_ok = false
			if i == actor and id != &"":
				a.grapple_action = id
				a.grapple_action_time = length if ok else at
				a.grapple_action_len = length
				a.grapple_action_ok = ok
		if GrapplePoses.LAYOUT.has(st):
			var lt: Vector3 = GrapplePoses.LAYOUT[st]
			var f := 1.0 - exp(-GrappleData.LAYOUT_RATE * dt)
			va.position += (Vector3(lt.y, 0.0, lt.x) - va.position) * f
			va.rotation.y = wrapf(va.rotation.y + wrapf(lt.z - va.rotation.y, -PI, PI) * f, -PI, PI)
		fill_opp(vs, anims)
		for i in 2:
			vs[i].update_visual(dt, 0.0, 0.0, anims[i])
		var cur := PackedVector3Array()
		for fv in vs:
			for b in fv.skeleton.get_bone_count():
				cur.append(bone_w(fv, b).origin)
		if last.size() == cur.size() and (step > 0 or at > -0.05):
			var nb := va.skeleton.get_bone_count()
			for fi in 2:
				for b: int in flow_bones(vs[fi]):
					var dd := cur[b + fi * nb].distance_to(last[b + fi * nb])
					if dd > worst:
						worst = dd
						flow_where = "%s%s in step %d (%s %.2f s, state %.2f s)" % ["AB"[fi], vs[fi].skeleton.get_bone_name(b),
								step, st, at, st_t]
		last = cur
	return worst


func test_technique_chains_flow_without_pops() -> void:
	var va := _make(ARCH_A)
	var vb := _make(ARCH_B)
	for c: Array in CHAINS:
		var names := ""
		for e: Array in c[1]:
			names += " %s %s%.2f" % ["AB"[int(e[1])], e[0], e[3]]
		var w := chain_flow(c[0], c[1], va, vb)
		print("  chain %-12s%s max %.3f m/frame (%s)" % [c[0], names, w, flow_where])
		assert_lt(w, FLOW_MAX, "%s%s: bone moved %.3f m in one frame (%s)" % [c[0], names, w, flow_where])


static func flow_bones(v: FighterVisual) -> PackedInt32Array:
	var out := PackedInt32Array()
	for b in v.skeleton.get_bone_count():
		var n := v.skeleton.get_bone_name(b).to_lower()
		var skip := false
		for w: String in ["leaf", "thumb", "index", "middle", "ring", "pinky", "ball"]:
			if n.contains(w):
				skip = true
		if not skip and b != v.rig.b_root:
			out.append(b)
	return out


## Opponent fields as Fighter._fill_opponent fills them in the game (after both fighters'
## own fields of this step are set).
static func fill_opp(vs: Array[FighterVisual], anims: Array[CombatAnimState]) -> void:
	for i in 2:
		var a := anims[i]
		var o := anims[1 - i]
		a.opp_valid = true
		a.opp_height = vs[1 - i].height_scale
		a.opp_pos = vs[i].transform.affine_inverse() * vs[1 - i].position
		a.opp_yaw = wrapf(vs[1 - i].rotation.y - vs[i].rotation.y, -PI, PI)
		a.opp_grapple_action = o.grapple_action
		a.opp_grapple_action_time = o.grapple_action_time
		a.opp_grapple_action_len = o.grapple_action_len
		a.opp_grapple_action_ok = o.grapple_action_ok
		# As Fighter.render_update: the node's own position / yaw (dead blend across node moves).
		a.self_pos = vs[i].position
		a.self_yaw = vs[i].rotation.y


## Largest per-frame bone move of both fighters through a fixed sequence of steps:
## [[state, top action, top t0, top len, bottom action, bottom t0, bottom len, landing], T].
func seq_flow(st: StringName, steps: Dictionary, va: FighterVisual, vb: FighterVisual) -> float:
	var l: Vector3 = GrapplePoses.LAYOUT.get(st, Vector3(0.7, 0.0, PI))
	vb.position = Vector3.ZERO
	vb.rotation = Vector3.ZERO
	va.position = Vector3(l.y, 0.0, l.x)
	va.rotation = Vector3(0.0, l.z, 0.0)
	var vs: Array[FighterVisual] = [va, vb]
	var anims: Array[CombatAnimState] = [CombatAnimState.new(), CombatAnimState.new()]
	var dt := 1.0 / 60.0
	var t := 0.0
	var worst := 0.0
	var last := PackedVector3Array()
	var T: float = steps.T
	while t < T:
		t += dt
		for i in 2:
			var a := anims[i]
			_reset(a)
			var sw: float = steps.get("switch", INF)
			a.grapple = steps.st if t < sw else steps.get("st2", steps.st)
			a.grapple_role = (&"top" if i == 0 else &"bottom") if a.grapple != &"" else &""
			a.grapple_prev = &"" if t < sw else steps.st
			a.grapple_prev_role = a.grapple_role if t >= sw else &""
			a.grapple_time = t if t < sw else t - sw
			a.grapple_landing = steps.get("land", &"") if a.grapple == &"takedown" else &""
			var act: StringName = steps.get("aa" if i == 0 else "ba", &"")
			var t0: float = steps.get("a0" if i == 0 else "b0", 0.0)
			var al: float = steps.get("al" if i == 0 else "bl", 0.5)
			if act != &"" and t >= t0 and t <= t0 + al:
				a.grapple_action = act
				a.grapple_action_time = t - t0
				a.grapple_action_len = al
			# A follow-up action right after the first one (the shoot ends in "stuffed").
			var act2: StringName = steps.get("aa2" if i == 0 else "ba2", &"")
			var al2: float = steps.get("al2" if i == 0 else "bl2", 0.5)
			if act2 != &"" and t > t0 + al and t <= t0 + al + al2:
				a.grapple_action = act2
				a.grapple_action_time = t - t0 - al
				a.grapple_action_len = al2
		# The top's node follows the state's layout like GrappleSystem._write_layout.
		var ls: StringName = anims[0].grapple
		if GrapplePoses.LAYOUT.has(ls):
			var lt: Vector3 = GrapplePoses.LAYOUT[ls]
			var k := 1.0 - exp(-GrappleData.LAYOUT_RATE * dt)
			va.position += (Vector3(lt.y, 0.0, lt.x) - va.position) * k
			va.rotation.y = wrapf(va.rotation.y + wrapf(lt.z - va.rotation.y, -PI, PI) * k, -PI, PI)
		fill_opp(vs, anims)
		for i in 2:
			vs[i].update_visual(dt, 0.0, 0.0, anims[i])
		var cur := PackedVector3Array()
		for fv in vs:
			for b in fv.skeleton.get_bone_count():
				cur.append(bone_w(fv, b).origin)
		if last.size() == cur.size() and t > float(steps.get("from", 0.15)):
			var nb := va.skeleton.get_bone_count()
			for fi in 2:
				for b: int in flow_bones(vs[fi]):
					var dd := cur[b + fi * nb].distance_to(last[b + fi * nb])
					if dd > worst:
						worst = dd
						flow_where = "%s%s@%.2f" % ["AB"[fi], vs[fi].skeleton.get_bone_name(b), t]
					if dd > 0.1 and OS.has_environment("FLOWDBG"):
						print("  spike ", "AB"[fi], vs[fi].skeleton.get_bone_name(b), " t ", snappedf(t, 0.01), " ", snappedf(dd, 0.001))
		last = cur
	return worst


## The takedown lands straight in half guard and the sprawl flattens the shooter without a
## pop (both fighters, 60 fps).
func test_landing_and_sprawl_flow_without_pops() -> void:
	var va := _make(ARCH_A)
	var vb := _make(ARCH_B)
	# As GrappleSystem plays it: the shoot runs out under the sprawl and ends stuffed.
	# Landings: from the slam on (the drive entry is the takedown's own, the same for every
	# landing); the top's node moves to the landing layout after the state change.
	var w2 := seq_flow(&"", { st = &"", aa = &"shoot", a0 = 0.3, al = 0.4, aa2 = &"stuffed", al2 = 0.7,
			ba = &"sprawl", b0 = 0.35, bl = 0.6, T = 1.6, from = 0.32 }, va, vb)
	print("  flow shoot+sprawl max %.3f m/frame (%s)" % [w2, flow_where])
	assert_lt(w2, FLOW_MAX, "shoot under a sprawl: %.3f m in one frame" % w2)
	var w3 := seq_flow(&"", { st = &"", aa = &"shoot", a0 = 0.3, al = 0.4, aa2 = &"stuffed", al2 = 0.7,
			T = 1.6, from = 0.32 }, va, vb)
	print("  flow shoot+stuffed max %.3f m/frame (%s)" % [w3, flow_where])
	assert_lt(w3, FLOW_MAX, "shoot ending stuffed: %.3f m in one frame" % w3)
	for land: StringName in [&"guard", &"half_guard", &"side_control"]:
		var w4 := seq_flow(&"takedown", { st = &"takedown", st2 = land, switch = 0.9, land = land, T = 1.6,
				from = 0.7 }, va, vb)
		print("  flow takedown->%s max %.3f m/frame (%s)" % [land, w4, flow_where])
		assert_lt(w4, FLOW_MAX, "takedown into %s: %.3f m in one frame" % [land, w4])
	# Side control is 0.78 m and a quarter turn from the takedown layout: GrappleSystem moves
	# the node 0.12 m / 14 deg in the first frame; the animator's dead blend re-expresses its
	# start root relative to the moved node (self_pos / self_yaw, see fill_opp). The poses
	# themselves are also measured without it.
	va.animator.grapple_dead_blend = false
	vb.animator.grapple_dead_blend = false
	var w5 := seq_flow(&"takedown", { st = &"takedown", st2 = &"side_control", switch = 0.9, land = &"side_control",
			T = 1.6, from = 0.7 }, va, vb)
	va.animator.grapple_dead_blend = true
	vb.animator.grapple_dead_blend = true
	print("  flow takedown->side_control without dead blend max %.3f m/frame (%s)" % [w5, flow_where])
	assert_lt(w5, FLOW_MAX, "takedown into side control: %.3f m in one frame" % w5)
