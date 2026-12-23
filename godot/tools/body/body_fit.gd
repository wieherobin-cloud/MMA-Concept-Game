extends SceneTree
## Measures the character mesh around its bones (rest pose, model scale 1) to size the
## capsule body model of BodyCollision. For every body part: the bone segment, the vertices
## skinned mostly to that part's bones, and percentiles of their distance to the segment.
##   Godot_v4.8-stable_win64_console.exe --headless --path godot --script res://tools/body/body_fit.gd
## Output is a table; the radii chosen in body_collision.gd are the p70 values (soft tissue
## compresses, the outermost vertices are muscle bulges at one side only).

const BODY_SCENE := "res://assets/characters/Superhero_Male_FullBody.gltf"

## Part -> [segment start bone, segment end bone (or "" = sphere), bones whose vertices count].
const PARTS := {
	"head": ["Head", "", ["Head"]],
	"neck": ["neck_01", "Head", ["neck_01"]],
	"chest": ["spine_02", "spine_03", ["spine_03", "spine_02"]],
	"abdomen": ["spine_01", "spine_02", ["spine_01"]],
	"pelvis": ["pelvis", "spine_01", ["pelvis"]],
	"upperarm_l": ["upperarm_l", "lowerarm_l", ["upperarm_l"]],
	"lowerarm_l": ["lowerarm_l", "hand_l", ["lowerarm_l"]],
	"thigh_l": ["thigh_l", "calf_l", ["thigh_l"]],
	"calf_l": ["calf_l", "foot_l", ["calf_l"]],
	"foot_l": ["foot_l", "ball_l", ["foot_l", "ball_l"]],
}


func _initialize() -> void:
	var model := (load(BODY_SCENE) as PackedScene).instantiate() as Node3D
	root.add_child(model)
	var sk := model.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	var body: MeshInstance3D = null
	for mi: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		if mi.name == "SuperHero_Male":
			body = mi
	var rest: Array[Transform3D] = []
	rest.resize(sk.get_bone_count())
	for i in sk.get_bone_count():
		var p := sk.get_bone_parent(i)
		rest[i] = sk.get_bone_rest(i) if p < 0 else rest[p] * sk.get_bone_rest(i)
	var mesh := body.mesh as ArrayMesh
	var arr := mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var bones: PackedInt32Array = arr[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = arr[Mesh.ARRAY_WEIGHTS]
	var per := bones.size() / verts.size()
	# Skin bone index -> skeleton bone (the skin may remap).
	var skin := body.skin
	var map := PackedInt32Array()
	if skin != null:
		for k in skin.get_bind_count():
			var nm := skin.get_bind_name(k)
			map.append(sk.find_bone(nm) if nm != "" else skin.get_bind_bone(k))
	# Mesh space -> skeleton space (node transforms between them).
	var mesh_to_sk := Transform3D.IDENTITY  # both nodes sit at the scene root with identity transforms
	print("mesh->skeleton xf: %s   verts %d  influences %d" % [mesh_to_sk, verts.size(), per])
	var dom := PackedInt32Array()
	dom.resize(verts.size())
	for i in verts.size():
		var best := -1
		var bw := -1.0
		for k in per:
			var w := weights[i * per + k]
			if w > bw:
				bw = w
				best = bones[i * per + k]
		dom[i] = map[best] if map.size() > 0 else best
	for part: String in PARTS:
		var d: Array = PARTS[part]
		var a := rest[sk.find_bone(d[0])].origin
		var b := a if d[1] == "" else rest[sk.find_bone(d[1])].origin
		var ids := PackedInt32Array()
		for nm: String in d[2]:
			ids.append(sk.find_bone(nm))
		var ds := PackedFloat32Array()
		var tmin := INF
		var tmax := -INF
		var cen := Vector3.ZERO
		var bb := AABB()
		var bb_init := false
		for i in verts.size():
			if not ids.has(dom[i]):
				continue
			var v := mesh_to_sk * verts[i]
			cen += v
			if not bb_init:
				bb = AABB(v, Vector3.ZERO)
				bb_init = true
			else:
				bb = bb.expand(v)
			var ab := b - a
			var t := 0.0 if ab.length_squared() < 1e-9 else clampf((v - a).dot(ab) / ab.length_squared(), -0.5, 1.5)
			tmin = minf(tmin, t)
			tmax = maxf(tmax, t)
			var q := a + ab * clampf(t, 0.0, 1.0)
			ds.append(v.distance_to(q))
		if ds.is_empty():
			print("%-11s no vertices" % part)
			continue
		cen /= ds.size()
		ds.sort()
		var n := ds.size()
		print("%-11s n %5d  len %.3f  t[%.2f..%.2f]  r p50 %.3f p70 %.3f p90 %.3f max %.3f  a %s b %s  centroid %s\n             aabb %s .. %s" % [
			part, n, a.distance_to(b), tmin, tmax, ds[n / 2], ds[n * 7 / 10], ds[n * 9 / 10], ds[n - 1],
			a, b, cen, bb.position, bb.end])
	slices(verts, dom, sk)
	quit(0)


## Torso cross-sections: for y slices of the trunk vertices (pelvis, spine, neck, clavicles),
## the x half width and z front / back (p95 of the slice) - for the horizontal capsules.
static func slices(verts: PackedVector3Array, dom: PackedInt32Array, sk: Skeleton3D) -> void:
	var trunk := PackedInt32Array()
	for nm in ["pelvis", "spine_01", "spine_02", "spine_03", "clavicle_l", "clavicle_r", "neck_01"]:
		trunk.append(sk.find_bone(nm))
	var y := 0.86
	while y < 1.62:
		var xs := PackedFloat32Array()
		var zf := PackedFloat32Array()
		var zb := PackedFloat32Array()
		for i in verts.size():
			var v := verts[i]
			if v.y < y or v.y >= y + 0.04 or not trunk.has(dom[i]):
				continue
			xs.append(absf(v.x))
			if v.z > 0.0:
				zf.append(v.z)
			else:
				zb.append(-v.z)
		xs.sort()
		zf.sort()
		zb.sort()
		if xs.size() > 4:
			print("  y %.2f  n %4d  half_w p95 %.3f max %.3f  front p95 %.3f  back p95 %.3f" % [y + 0.02, xs.size(),
				xs[xs.size() * 95 / 100], xs[xs.size() - 1],
				zf[zf.size() * 95 / 100] if zf.size() > 0 else 0.0, zb[zb.size() * 95 / 100] if zb.size() > 0 else 0.0])
		y += 0.04
