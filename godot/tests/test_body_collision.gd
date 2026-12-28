extends TestCase
## Body collision (BodyCollision, render side): self- and inter-fighter penetration of the
## capsule body model, measured on real Fighter pairs
##  - through the REAL simulation with the AnimLoops scripts (stance, footwork, every strike,
##    blocks, hit reactions, knockdowns, KO, get-ups, leg kicks, body knockdown, the takedown
##    and the ground ladder to the rear-naked choke), and
##  - on the contract grapple layouts of test_anim_grapple_look (clinch, knees, shoot, sprawl,
##    takedown entry / lift, guard, half guard, side control, mount, back, choke, mount punch),
## each run twice: correction off ("before") and on ("after"). Reports the worst penetration
## per state (cm) with the part pair, the per-frame step of the correction (pops) and the cost.
##   ... --script res://tests/test_runner.gd -- --filter=test_body_collision

const GL := preload("res://tests/test_anim_grapple_look.gd")
const DT := 1.0 / 60.0
const SEQS: Array[StringName] = [&"footwork", &"combo", &"kicks", &"hits", &"knockdown", &"ko", &"grapple",
		&"legs", &"bodydown"]
## Largest motion the correction adds to a tracked joint in one frame (m / frame at 60 Hz).
const MAX_CORR_STEP := 0.10
## The same over the grapple layouts as well (m / frame).
const MAX_CORR_STEP_LAYOUT := 0.12
## Absolute residual limits after the correction per state group (m): worst state self,
## worst state inter-fighter, mean self, mean inter over the group. Measured (cm, worst / mean):
##   held    self 1.0 / 0.61   inter 1.4 / 1.4
##   strike  self 8.3 / 2.32   inter 6.5 / 2.74   (raw pose frames where the limb jumps)
##   grapple self 16.5 / 6.63  inter 21.7 / 13.6  (inter: the authored holds, only heads are
##   layout  self 14.7 / 6.25  inter 21.2 / 13.2   corrected between grappling fighters)
## Limits are about 20 % above that: a better pose never fails, a regression of the pass does.
const GROUP_LIMITS := {
	&"held": [0.015, 0.02, 0.008, 0.02],
	&"strike": [0.10, 0.08, 0.03, 0.035],
	&"grapple": [0.20, 0.26, 0.08, 0.165],
	&"layout": [0.18, 0.255, 0.075, 0.16],
}
## Head against head after the correction (m).
const MAX_HEAD := 0.01

var _free: Array[Node] = []


func after_each() -> void:
	for n in _free:
		if is_instance_valid(n):
			n.free()
	_free.clear()


# --- Recording -------------------------------------------------------------------------

## label -> [self, self pair, inter, inter pair, frames]
static func _rec(stats: Dictionary, label: String, self_pen: float, self_pair: String, inter: float, inter_pair: String) -> void:
	if not stats.has(label):
		stats[label] = [0.0, "", 0.0, "", 0]
	var r: Array = stats[label]
	if self_pen > r[0]:
		r[0] = self_pen
		r[1] = self_pair
	if inter > r[2]:
		r[2] = inter
		r[3] = inter_pair
	r[4] += 1


static func _joints(v: FighterVisual, out: PackedVector3Array) -> void:
	var xf := BodyCollision.world_xf(v) * v.model.transform
	var r := v.rig
	out.resize(10)
	for s in 2:
		out[s] = xf * r.fist_pos[s]
		out[2 + s] = xf * r.elbow_pos[s]
		out[4 + s] = xf * r.knee_pos[s]
		out[6 + s] = xf * r.ankle_pos[s]
	out[8] = xf * r.head_pos
	out[9] = xf * r.pelvis_pos


static func fighter_label(f: Fighter) -> String:
	var c := f.combat
	if c.g_state != &"":
		return "g:%s/%s%s" % [c.g_state, c.g_role, ("+" + String(c.g_action)) if c.g_action != &"" else ""]
	if c.g_action != &"":
		return "g:free+%s" % c.g_action
	if c.down_state != &"":
		return "down:%s%s" % [c.down_state, "(ko)" if c.ko else ""]
	if c.strike != &"":
		return "strike:%s%s" % [c.strike, "(body)" if c.level == &"body" else ""]
	if c.won:
		return "celebrate"
	if c.last_hit_zone != &"" and c.last_hit_age < 0.5:
		return "hit:%s%s" % [c.last_hit_zone, "(blocked)" if c.last_hit_blocked else ""]
	if c.guard > 0.5:
		return "block"
	if f.movement.speed() > 0.3:
		return "walk"
	return "stance"


## Per-frame bookkeeping of the correction at 10 joints (fists, elbows, knees, ankles, head,
## pelvis). A pop is a jump of the correction (corrected - raw joint) in one frame while the
## raw joint itself moves smoothly (raw step < SMOOTH_STEP): there the jump is the pass's fault
## and visible. Frames where the raw joint already jumps (the raw elbow of a jab retraction
## swings 30 cm per frame) are the pose's problem: worst raw step is reported separately.
class CorrTrack:
	const SMOOTH_STEP := 0.05
	var raw: Array[PackedVector3Array] = [PackedVector3Array(), PackedVector3Array()]
	var fixed: Array[PackedVector3Array] = [PackedVector3Array(), PackedVector3Array()]
	var prev_raw: Array[PackedVector3Array] = [PackedVector3Array(), PackedVector3Array()]
	var prev_fixed: Array[PackedVector3Array] = [PackedVector3Array(), PackedVector3Array()]
	var has_prev := false
	var worst := 0.0
	var worst_label := ""
	var worst_raw := 0.0
	var worst_raw_label := ""
	var verbose := false
	var n := 0

	func frame(label: String) -> void:
		for i in 2:
			if has_prev:
				for k in 10:
					var rs := raw[i][k].distance_to(prev_raw[i][k])
					if rs > worst_raw:
						worst_raw = rs
						worst_raw_label = "%s joint %d" % [label, k]
					if rs >= SMOOTH_STEP:
						continue
					var st := (fixed[i][k] - raw[i][k]).distance_to(prev_fixed[i][k] - prev_raw[i][k])
					if verbose and st > 0.03:
						print("    pop f%d %s fighter %d joint %d step %.3f m (raw step %.3f)" % [n, label, i, k, st, rs])
					if st > worst:
						worst = st
						worst_label = "%s joint %d" % [label, k]
			prev_raw[i] = raw[i].duplicate()
			prev_fixed[i] = fixed[i].duplicate()
		has_prev = true
		n += 1


## Runs one AnimLoops sequence through the real simulation. Returns {stats, corr, us, n}.
var _trace := 0.0
var _trans_opt := false


func run_loop(seq: StringName, fix: bool) -> Dictionary:
	var parent := Node3D.new()
	(Engine.get_main_loop() as SceneTree).root.add_child(parent)
	_free.append(parent)
	var L := AnimLoops.new()
	_free.append(L)
	L.seq = seq
	var ids := L._fighters()
	var red := Fighter.new()
	red.setup(FighterAttributes.ARCHETYPES[ids[0]], &"red")
	var blue := Fighter.new()
	blue.setup(FighterAttributes.ARCHETYPES[ids[1]], &"blue")
	parent.add_child(red)
	parent.add_child(blue)
	L.red = red
	L.blue = blue
	red.reset_combat()
	blue.reset_combat()
	L.combat.reset(red, blue, 7)
	L.combat.grapple.cage_inradius = Arena.CAGE_INRADIUS
	var d := L._start_dist()
	red.movement.reset(-d / 2.0, 0.0, PI / 2.0)
	blue.movement.reset(d / 2.0, 0.0, -PI / 2.0)
	if seq == &"grapple":
		L.combat.grapple.force_roll = 0.0
	var bc := BodyCollision.new()
	bc.enabled = fix
	bc.transition_limbs = _trans_opt
	var stats := {}
	var heads := {}
	var tr := CorrTrack.new()
	tr.verbose = _trace > 0.0 and fix
	var us := 0.0
	var us_max := 0.0
	var n := int(float(AnimLoops.LENGTH[seq]) * 60.0)
	for step in n:
		L._t = step * DT
		L._script(red, blue)
		L.combat.pre_step(DT, red, blue)
		red.fixed_update(DT, blue)
		blue.fixed_update(DT, red)
		for i in 2:
			FighterMovement.separate_fighters(red.movement, blue.movement)
			L.bounds.constrain(red.movement)
			L.bounds.constrain(blue.movement)
		L.combat.post_step(DT, red, blue)
		L._step += 1
		red.render_update(1.0, DT)
		blue.render_update(1.0, DT)
		_joints(red.visual, tr.raw[0])
		_joints(blue.visual, tr.raw[1])
		var t0 := Time.get_ticks_usec()
		bc.resolve(red.visual, blue.visual, DT)
		var dt_us := float(Time.get_ticks_usec() - t0)
		us += dt_us
		us_max = maxf(us_max, dt_us)
		_joints(red.visual, tr.fixed[0])
		_joints(blue.visual, tr.fixed[1])
		var lr := fighter_label(red)
		var lb := fighter_label(blue)
		if not fix and _trace > 0.0 and bc.worst_head > _trace:
			var hs0 := tr.raw[0][8].distance_to(tr.prev_raw[0][8]) if tr.has_prev else 0.0
			var hs1 := tr.raw[1][8].distance_to(tr.prev_raw[1][8]) if tr.has_prev else 0.0
			print("    raw %s f%d %s / %s head/head %.3f  head steps %.3f %.3f" % [seq, step, lr, lb, bc.worst_head, hs0, hs1])
		if fix and _trace > 0.0 and maxf(bc.worst_self[0], maxf(bc.worst_self[1], bc.worst_inter)) > _trace:
			var tsp := bc.worst_self_pair
			print("    trace %s f%d red %s %.3f %s  blue %s %.3f %s  inter %.3f %s  head/head %.3f" % [seq, step, lr, bc.worst_self[0], BodyCollision.pair_name(tsp[0], tsp[1]), lb, bc.worst_self[1], BodyCollision.pair_name(tsp[2], tsp[3]), bc.worst_inter, BodyCollision.pair_name(bc.worst_inter_pair[0], bc.worst_inter_pair[1]), bc.worst_head])
		tr.frame(String(seq) + " " + lr)
		var sp := bc.worst_self_pair
		_rec(stats, String(seq) + " red " + lr, bc.worst_self[0], BodyCollision.pair_name(sp[0], sp[1]), 0.0, "")
		_rec(stats, String(seq) + " blue " + lb, bc.worst_self[1], BodyCollision.pair_name(sp[2], sp[3]), 0.0, "")
		var pl := lr if lr.begins_with("g:") else (lr if lr != "stance" and lr != "walk" else lb)
		var ip := bc.worst_inter_pair
		_rec(stats, String(seq) + " pair " + pl, 0.0, "", bc.worst_inter, "red " + BodyCollision.pair_name(ip[0], ip[1]))
		heads[pl] = maxf(float(heads.get(pl, 0.0)), bc.worst_head)
	parent.free()
	L.free()
	_free.clear()
	return { stats = stats, heads = heads, corr = tr.worst, corr_at = tr.worst_label, raw_step = tr.worst_raw, raw_at = tr.worst_raw_label, us = us / n, us_max = us_max, n = n }


## Contract grapple layouts (test_anim_grapple_look scenarios) on FighterVisual pairs.
func run_layouts(fix: bool) -> Dictionary:
	var gl := GL.new()
	var va := gl._make(&"wrestler")
	var vb := gl._make(&"bjj")
	var bc := BodyCollision.new()
	bc.enabled = fix
	bc.transition_limbs = _trans_opt
	var stats := {}
	var heads := {}
	var grips := {}
	var tr := CorrTrack.new()
	tr.verbose = _trace > 0.0 and fix
	for d: Dictionary in GL.scenarios():
		# Each scenario teleports both fighters into an unrelated pose: start the pass fresh
		# (in a fight the poses are continuous).
		bc = BodyCollision.new()
		bc.enabled = fix
		bc.transition_limbs = _trans_opt
		var st: StringName = d.get("st", &"")
		vb.position = Vector3.ZERO
		vb.rotation = Vector3.ZERO
		if GrapplePoses.LAYOUT.has(st):
			var l: Vector3 = GrapplePoses.LAYOUT[st]
			va.position = Vector3(l.y, 0.0, l.x)
			va.rotation = Vector3(0.0, l.z, 0.0)
		else:
			va.position = Vector3(0.0, 0.0, float(d.get("sep", 1.0)))
			va.rotation = Vector3(0.0, PI, 0.0)
		var anims: Array[CombatAnimState] = [CombatAnimState.new(), CombatAnimState.new()]
		var vs: Array[FighterVisual] = [va, vb]
		for i in 2:
			gl._reset(anims[i])
			for k in 20:
				vs[i].update_visual(DT, 0.0, 0.0, anims[i])
		tr.has_prev = false
		var T := float(d.get("T", 1.0))
		var t := 0.0
		while t < T - 1e-6:
			var step := minf(DT, T - t)
			t += step
			for i in 2:
				var a := anims[i]
				a.grapple = st
				a.grapple_role = d.get("ra", &"") if i == 0 else d.get("rb", &"")
				a.grapple_prev = d.get("prev", &"")
				a.grapple_prev_role = (&"top" if i == 0 else &"bottom") if a.grapple_prev == &"takedown" else &""
				a.grapple_time = t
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
				vs[i].update_visual(step, 0.0, 0.0, a)
			_joints(va, tr.raw[0])
			_joints(vb, tr.raw[1])
			bc.resolve(va, vb, DT)
			_joints(va, tr.fixed[0])
			_joints(vb, tr.fixed[1])
			tr.frame("layout " + String(d.n))
			if t > 0.3 * T:
				var sp := bc.worst_self_pair
				var ip := bc.worst_inter_pair
				heads["layout %s" % d.n] = maxf(float(heads.get("layout %s" % d.n, 0.0)), bc.worst_head)
				_rec(stats, "layout %s" % d.n, maxf(bc.worst_self[0], bc.worst_self[1]),
						("A " + BodyCollision.pair_name(sp[0], sp[1])) if bc.worst_self[0] >= bc.worst_self[1] \
						else ("B " + BodyCollision.pair_name(sp[2], sp[3])),
						bc.worst_inter, "A " + BodyCollision.pair_name(ip[0], ip[1]))
		var gr := []
		for g: Array in d.get("grips", []):
			var hv := vs[int(g[0])]
			var bv := vs[1 - int(g[0])]
			gr.append(GL.grip_gap(hv, int(g[1]), bv, g[2]))
		grips[d.n] = gr
	va.free()
	vb.free()
	return { stats = stats, heads = heads, grips = grips, corr = tr.worst, corr_at = tr.worst_label }


## Prints the before / after table; returns {before, after, ...} for the asserts.
func report(seqs: Array[StringName] = SEQS) -> Dictionary:
	var before := {}
	var after := {}
	var hb := {}
	var ha := {}
	var lines := PackedStringArray()
	var corr := 0.0
	var corr_at := ""
	var corr_loops := 0.0
	var corr_loops_at := ""
	var us := 0.0
	var us_max := 0.0
	var nus := 0
	for s in seqs:
		var b := run_loop(s, false)
		var a := run_loop(s, true)
		before.merge(b.stats)
		hb.merge(b.heads)
		ha.merge(a.heads)
		after.merge(a.stats)
		if a.corr > corr_loops:
			corr_loops = a.corr
			corr_loops_at = a.corr_at
		if a.corr > corr:
			corr = a.corr
			corr_at = a.corr_at
		us += a.us
		us_max = maxf(us_max, a.us_max)
		nus += 1
		lines.append("  [%s] resolve %.0f us avg (pair, both fighters), %.0f us max, pop max %.3f m (%s), raw pose step max %.3f m (%s)" % [s, a.us, a.us_max, a.corr, a.corr_at, a.raw_step, a.raw_at])
	var lb := run_layouts(false)
	var la := run_layouts(true)
	before.merge(lb.stats)
	hb.merge(lb.heads)
	ha.merge(la.heads)
	after.merge(la.stats)
	if la.corr > corr:
		corr = la.corr
		corr_at = la.corr_at
	var keys := after.keys()
	keys.sort()
	lines.append("  %-52s %6s %6s  %6s %6s  %s" % ["state (frames)", "self0", "self1", "int0", "int1", "worst pairs before -> after"])
	for k: String in keys:
		var b: Array = before.get(k, [0.0, "", 0.0, "", 0])
		var a: Array = after[k]
		if b[0] < 0.002 and b[2] < 0.002 and a[0] < 0.002 and a[2] < 0.002:
			continue
		lines.append("  %-52s %6.1f %6.1f  %6.1f %6.1f  %s %s -> %s %s" % ["%s (%d)" % [k, a[4]], b[0] * 100.0, a[0] * 100.0,
			b[2] * 100.0, a[2] * 100.0, b[1], b[3], a[1], a[3]])
	var hk := ha.keys()
	hk.sort()
	for k: String in hk:
		if float(hb.get(k, 0.0)) > 0.005 or float(ha[k]) > 0.005:
			lines.append("    head/head %-40s %5.1f -> %5.1f cm" % [k, float(hb.get(k, 0.0)) * 100.0, float(ha[k]) * 100.0])
	var gl_lines := PackedStringArray()
	for n: String in la.grips:
		var gs := ""
		for i in (la.grips[n] as Array).size():
			gs += "%+.3f>%+.3f " % [lb.grips[n][i], la.grips[n][i]]
		gl_lines.append("    grips %-13s %s" % [n, gs])
	lines.append("  correction step max %.4f m/frame at %s (fight loops %.4f at %s)" % [corr, corr_at, corr_loops, corr_loops_at])
	print("\n".join(lines))
	print("\n".join(gl_lines))
	return { corr_at_all = corr_at, before = before, heads_after = ha, after = after, corr = corr, corr_loops = corr_loops, corr_loops_at = corr_loops_at,
		us = us / maxf(nus, 1), us_max = us_max,
		grips_before = lb.grips, grips_after = la.grips }


func test_body_collision_report() -> void:
	var seqs: Array[StringName] = SEQS.duplicate()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--bc-seq="):
			seqs.clear()
			for s in arg.substr(9).split(",", false):
				seqs.append(StringName(s))
		if arg == "--bc-trans":
			_trans_opt = true
		if arg.begins_with("--bc-trace="):
			_trace = float(arg.substr(11))
	var r := report(seqs)
	var after: Dictionary = r.after
	# Per group: [n self, sum self, n inter, sum inter].
	var sums := {}
	for k: String in after:
		var a: Array = after[k]
		var g := _group(k)
		var lim: Array = GROUP_LIMITS[g]
		var sm: Array = sums.get(g, [0, 0.0, 0, 0.0])
		var pair := k.find(" pair ") >= 0
		if not pair:
			sm[0] += 1
			sm[1] += float(a[0])
			assert_lt(a[0], lim[0], "%s: self penetration %.3f m (%s)" % [k, a[0], a[1]])
		if pair or g == &"layout":
			sm[2] += 1
			sm[3] += float(a[2])
			assert_lt(a[2], lim[1], "%s: inter-fighter penetration %.3f m (%s)" % [k, a[2], a[3]])
		sums[g] = sm
	for g: StringName in sums:
		var sm: Array = sums[g]
		var lim: Array = GROUP_LIMITS[g]
		if sm[0] > 0:
			assert_lt(sm[1] / sm[0], lim[2], "%s: mean self penetration %.4f m over %d states" % [g, sm[1] / sm[0], sm[0]])
		if sm[2] > 0:
			assert_lt(sm[3] / sm[2], lim[3], "%s: mean inter penetration %.4f m over %d states" % [g, sm[3] / sm[2], sm[2]])
	assert_lt(r.corr_loops, MAX_CORR_STEP, "correction pops in the fight loops %.4f m/frame (%s)" % [r.corr_loops, r.corr_loops_at])
	assert_lt(r.corr, MAX_CORR_STEP_LAYOUT, "correction pops %.4f m/frame (%s)" % [r.corr, r.corr_at_all])
	# Heads not inside each other in the clinch, the shoot / sprawl / takedown and on the back
	# (the fight loop's back entry swings the raw heads 14 cm through each other: the side
	# memory keeps them apart) and in the held layouts there. Other layout transitions start
	# with the torsos 10-22 cm inside each other (see the report): report only.
	for k: String in r.heads_after:
		var loop_state := not k.begins_with("layout") and (k.find("g:back") >= 0 or k.find("g:clinch") >= 0 \
				or k.find("takedown") >= 0 or k.find("+shoot") >= 0 or k.find("+sprawl") >= 0)
		if loop_state or k.find("chok") >= 0 or k in ["layout back", "layout back_choke", "layout clinch",
				"layout clinch_knee", "layout shoot", "layout sprawl", "layout td_entry", "layout td_lift"]:
			assert_lt(float(r.heads_after[k]), MAX_HEAD, "%s: head/head %.3f m" % [k, float(r.heads_after[k])])


## Held states (no fast pose change): the correction must remove the overlap.
static func _is_held(k: String) -> bool:
	for s in [" stance", " walk", " celebrate", " block", " hit:head", " hit:body", " hit:legs", "(ko)"]:
		if k.find(s) >= 0:
			return true
	return false


## State group of a report key: held, strike (strikes, kicks, knockdowns), grapple (fight loop
## in a grapple state) or layout (contract grapple layouts).
static func _group(k: String) -> StringName:
	if k.begins_with("layout"):
		return &"layout"
	if k.find(" g:") >= 0:
		return &"grapple"
	if _is_held(k):
		return &"held"
	return &"strike"
