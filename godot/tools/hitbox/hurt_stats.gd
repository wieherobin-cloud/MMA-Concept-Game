class_name HurtStats
extends RefCounted
## Mismatch statistics between simulation hurt volumes and the rendered skeleton
## (HurtBodyRef), per state category (HurtScenarios.category). Distances in metres.
##
## Columns:
##   legacy  - the old fixed volumes (head sphere, one torso capsule, two straight legs)
##             against the matching skeleton axes: head centre, trunk (abdomen bottom ->
##             chest centre), legs (ankle -> hip).
##   current - HurtVolumes as the simulation builds it now, every volume against its own
##             skeleton reference (HurtProxy point pairs).
## Capsule error = Hausdorff distance between the two axis segments (the largest distance of
## an end point of one axis from the other axis), so the surface of the sim capsule is within
## that distance (+ radius difference, 0 here) of the skeleton's.

const VOLS: Array[String] = ["head", "neck", "chest", "abdomen", "thigh_l", "shin_l", "thigh_r", "shin_r",
	"uarm_l", "farm_l", "uarm_r", "farm_r"]
## Point pairs per volume (HurtProxy indices).
const PAIRS: Array[Vector2i] = [
	Vector2i(HurtProxy.P_HEAD_A, HurtProxy.P_HEAD_B), Vector2i(HurtProxy.P_NECK_A, HurtProxy.P_NECK_B),
	Vector2i(HurtProxy.P_CHEST_L, HurtProxy.P_CHEST_R), Vector2i(HurtProxy.P_ABD_A, HurtProxy.P_ABD_B),
	Vector2i(HurtProxy.P_HIP_L, HurtProxy.P_KNEE_L), Vector2i(HurtProxy.P_KNEE_L, HurtProxy.P_ANKLE_L),
	Vector2i(HurtProxy.P_HIP_R, HurtProxy.P_KNEE_R), Vector2i(HurtProxy.P_KNEE_R, HurtProxy.P_ANKLE_R),
	Vector2i(HurtProxy.P_SH_L, HurtProxy.P_EL_L), Vector2i(HurtProxy.P_EL_L, HurtProxy.P_FIST_L),
	Vector2i(HurtProxy.P_SH_R, HurtProxy.P_EL_R), Vector2i(HurtProxy.P_EL_R, HurtProxy.P_FIST_R),
]
const LEGACY: Array[String] = ["head", "trunk", "leg_l", "leg_r"]

## category -> { n, legacy: PackedFloat32Array per LEGACY column (all samples), cur: per VOLS }
var cats := {}


static func seg_hausdorff(a0: Vector3, a1: Vector3, b0: Vector3, b1: Vector3) -> float:
	return maxf(maxf(_sd(a0, b0, b1), _sd(a1, b0, b1)), maxf(_sd(b0, a0, a1), _sd(b1, a0, a1)))


static func _sd(p: Vector3, a: Vector3, b: Vector3) -> float:
	var ab := b - a
	var t := clampf((p - a).dot(ab) / maxf(ab.length_squared(), 1e-9), 0.0, 1.0)
	return p.distance_to(a + ab * t)


func _cat(name: String) -> Dictionary:
	if not cats.has(name):
		var d := { n = 0, legacy = [], cur = [] }
		for i in LEGACY.size():
			d.legacy.append(PackedFloat32Array())
		for i in VOLS.size():
			d.cur.append(PackedFloat32Array())
		cats[name] = d
	return cats[name]


## One sample: reference points `ref` (world), the old volumes `old` and the current ones
## `vol` (both world, HurtVolumes; `old` may be null).
func add(category: String, ref: PackedVector3Array, old: HurtVolumes, vol: HurtVolumes) -> void:
	for name: String in [category, "ALL"]:
		var d := _cat(name)
		d.n += 1
		var chest_c := (ref[HurtProxy.P_CHEST_L] + ref[HurtProxy.P_CHEST_R]) * 0.5
		var head_c := (ref[HurtProxy.P_HEAD_A] + ref[HurtProxy.P_HEAD_B]) * 0.5
		if old != null:
			d.legacy[0].append(old.head.distance_to(head_c))
			d.legacy[1].append(seg_hausdorff(old.torso_a, old.torso_b, ref[HurtProxy.P_ABD_A], chest_c))
			d.legacy[2].append(seg_hausdorff(old.leg_l_a, old.leg_l_b, ref[HurtProxy.P_ANKLE_L], ref[HurtProxy.P_HIP_L]))
			d.legacy[3].append(seg_hausdorff(old.leg_r_a, old.leg_r_b, ref[HurtProxy.P_ANKLE_R], ref[HurtProxy.P_HIP_R]))
		if vol != null:
			for i in VOLS.size():
				var pr := PAIRS[i]
				d.cur[i].append(seg_hausdorff(vol.p[pr.x], vol.p[pr.y], ref[pr.x], ref[pr.y]))


static func _p(a: PackedFloat32Array, q: float) -> float:
	if a.is_empty():
		return NAN
	var s := a.duplicate()
	s.sort()
	return s[clampi(int(q * (s.size() - 1) + 0.5), 0, s.size() - 1)]


static func _mean(a: PackedFloat32Array) -> float:
	if a.is_empty():
		return NAN
	var t := 0.0
	for x in a:
		t += x
	return t / a.size()


## Groups fine categories (strike phases, roles) for a compact table.
static func group_of(cat: String) -> String:
	if cat.begins_with("strike_"):
		var parts := cat.split("_")
		# strike_<id...>[_body]_<phase>: keep id + phase class (active vs other).
		var phase := parts[parts.size() - 1]
		var id := "_".join(parts.slice(1, parts.size() - 1)).trim_suffix("_body")
		return "strike_%s%s" % [id, " (active)" if phase == "active" else ""]
	return cat


## Table in cm. mode "legacy" / "current" / "both"; stat "p95" or "max".
func table(mode: String, stat := "p95", grouped := true) -> String:
	var rows := {}
	for c: String in cats:
		var g := group_of(c) if grouped else c
		if not rows.has(g):
			rows[g] = []
		rows[g].append(c)
	var names := rows.keys()
	names.sort()
	var lines := PackedStringArray()
	var hdr := "%-34s %6s" % ["state (%s, cm)" % stat, "n"]
	if mode != "current":
		for c in LEGACY:
			hdr += " %7s" % ("old_" + c)
	if mode != "legacy":
		for c in VOLS:
			hdr += " %7s" % c
	lines.append(hdr)
	for g: String in names:
		var n := 0
		var leg: Array[PackedFloat32Array] = []
		var cur: Array[PackedFloat32Array] = []
		for i in LEGACY.size():
			leg.append(PackedFloat32Array())
		for i in VOLS.size():
			cur.append(PackedFloat32Array())
		for c: String in rows[g]:
			var d: Dictionary = cats[c]
			n += int(d.n)
			for i in LEGACY.size():
				leg[i].append_array(d.legacy[i])
			for i in VOLS.size():
				cur[i].append_array(d.cur[i])
		var line := "%-34s %6d" % [g, n]
		if mode != "current":
			for i in LEGACY.size():
				line += " %7.1f" % (100.0 * (_p(leg[i], 0.95) if stat == "p95" else _p(leg[i], 1.0)))
		if mode != "legacy":
			for i in VOLS.size():
				line += " %7.1f" % (100.0 * (_p(cur[i], 0.95) if stat == "p95" else _p(cur[i], 1.0)))
		lines.append(line)
	return "\n".join(lines)


## Largest p95 / max of a volume over the categories whose name starts with `prefix`.
func worst(prefix: String, vol: int, q := 0.95) -> float:
	var w := 0.0
	for c: String in cats:
		if c == "ALL" or not c.begins_with(prefix):
			continue
		w = maxf(w, _p(cats[c].cur[vol], q))
	return w
