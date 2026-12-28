extends SceneTree
## Measures the fighter models around their bones (rest pose, model scale 1) to size the two
## capsule bodies: BodyCollision (render side) and HitDetection / HurtProxy (hit volumes).
##   Godot_v4.8-stable_win64_console.exe --headless --path godot --script res://tools/body/body_fit.gd
## For every capsule: percentiles of the distance between its axis and the skin that belongs to
## its bones, per fighter, next to the radius in use. BodyCollision radii are about the median
## to p70 (soft tissue compresses, the outermost vertices are bulges on one side only), hit
## volumes about p75 (the capsule surface sits on the skin). `-- <model.gltf>` measures others.

## Part -> [axis end a, axis end b, bones whose vertices count, radius in use]. An end is a
## point in model space or a bone name (left side; the bodies are symmetric).
static func parts() -> Dictionary:
	var bc := BodyCollision
	var q := HurtProxy.REST_POINTS
	return {
		"collision head": [bc.REST_HEAD[0], bc.REST_HEAD[1], ["Head"], bc.RADIUS[bc.HEAD]],
		"collision neck": ["neck_01", "Head", ["neck_01"], bc.RADIUS[bc.NECK]],
		"collision chest": [bc.REST_CHEST[0], bc.REST_CHEST[1], ["spine_03", "spine_02"], bc.RADIUS[bc.CHEST]],
		"collision abdomen": [bc.REST_ABDOMEN[0], bc.REST_ABDOMEN[1], ["spine_01"], bc.RADIUS[bc.ABDOMEN]],
		"collision pelvis": [bc.REST_PELVIS[0], bc.REST_PELVIS[1], ["pelvis"], bc.RADIUS[bc.PELVIS]],
		"collision upper arm": ["upperarm_l", "lowerarm_l", ["upperarm_l"], bc.RADIUS[bc.UPPER_L]],
		"collision forearm": ["lowerarm_l", "hand_l", ["lowerarm_l"], bc.RADIUS[bc.FORE_L]],
		"collision thigh": ["thigh_l", "calf_l", ["thigh_l"], bc.RADIUS[bc.THIGH_L]],
		"collision shin": ["calf_l", "foot_l", ["calf_l"], bc.RADIUS[bc.SHIN_L]],
		"collision foot": ["foot_l", "ball_l", ["foot_l", "ball_l"], bc.RADIUS[bc.FOOT_L]],
		"hit head": [q[0], q[1], ["Head"], HitDetection.HEAD_R],
		"hit neck": [q[2], q[3], ["neck_01"], HitDetection.NECK_R],
		"hit chest": [q[4], q[5], ["spine_03", "spine_02"], HitDetection.CHEST_R],
		"hit abdomen": [q[6], q[7], ["spine_01", "pelvis"], HitDetection.ABDOMEN_R],
		"hit thigh": ["thigh_l", "calf_l", ["thigh_l"], HitDetection.THIGH_R],
		"hit shin": ["calf_l", "foot_l", ["calf_l"], HitDetection.SHIN_R],
		"hit upper arm": ["upperarm_l", "lowerarm_l", ["upperarm_l"], HitDetection.UPPER_ARM_R],
		"hit forearm": ["lowerarm_l", "hand_l", ["lowerarm_l"], HitDetection.FOREARM_R],
	}


func _initialize() -> void:
	var models := OS.get_cmdline_user_args()
	if models.is_empty():
		for id in FighterVisual.ARCHETYPES:
			models.append(FighterVisual.scene_path(id))
	var table := parts()
	var cols := {}
	for path in models:
		cols[path] = _measure(path, table)
	print("%-20s %6s   %s" % ["", "in use", "  ".join(PackedStringArray(Array(models).map(
			func(p: String) -> String: return "%-31s" % (p.get_file().get_basename() + "  p50 / p70 / p75 / p90")))) ])
	for part: String in table:
		var line := "%-20s %6.3f  " % [part, table[part][3]]
		for path in models:
			var d: PackedFloat32Array = cols[path][part]
			line += " %.3f / %.3f / %.3f / %.3f    " % [_pct(d, 0.5), _pct(d, 0.7), _pct(d, 0.75), _pct(d, 0.9)]
		print(line)
	for path in models:
		print("\n", path.get_file(), ": trunk slices")
		for l: String in cols[path].slices:
			print(l)
	quit(0)


static func _pct(d: PackedFloat32Array, q: float) -> float:
	return d[mini(int(d.size() * q), d.size() - 1)] if d.size() > 0 else 0.0


## Distances (sorted) of the skin to every capsule axis of `table`, weighted by nothing but the
## even vertex spread, plus the trunk slices.
func _measure(path: String, table: Dictionary) -> Dictionary:
	var model := (load(path) as PackedScene).instantiate() as Node3D
	root.add_child(model)
	var sk := model.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	var rest: Array[Transform3D] = []
	rest.resize(sk.get_bone_count())
	for i in sk.get_bone_count():
		var p := sk.get_bone_parent(i)
		rest[i] = sk.get_bone_rest(i) if p < 0 else rest[p] * sk.get_bone_rest(i)
	# Skin only: no hair, eyes, cloth or gloves.
	var verts := PackedVector3Array()
	var dom := PackedInt32Array()
	for mi: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		if mi.name in [&"Body", &"Face", &"SuperHero_Male"]:
			_collect(mi, sk, verts, dom)
	var out := {}
	for part: String in table:
		var d: Array = table[part]
		var a: Vector3 = rest[sk.find_bone(d[0])].origin if d[0] is String else d[0]
		var b: Vector3 = rest[sk.find_bone(d[1])].origin if d[1] is String else d[1]
		var ids := PackedInt32Array()
		for nm: String in d[2]:
			ids.append(sk.find_bone(nm))
		var ds := PackedFloat32Array()
		for i in verts.size():
			if ids.has(dom[i]):
				ds.append(verts[i].distance_to(Geometry3D.get_closest_point_to_segment(verts[i], a, b)))
		ds.sort()
		out[part] = ds
	out["slices"] = _slices(verts, dom, sk)
	model.free()
	return out


## Vertices of one mesh and the bone that moves each of them most.
static func _collect(mi: MeshInstance3D, sk: Skeleton3D, verts: PackedVector3Array, dom: PackedInt32Array) -> void:
	var map := PackedInt32Array()
	for k in mi.skin.get_bind_count():
		var nm := mi.skin.get_bind_name(k)
		map.append(sk.find_bone(nm) if nm != "" else mi.skin.get_bind_bone(k))
	for s in mi.mesh.get_surface_count():
		var arr := mi.mesh.surface_get_arrays(s)
		var pos: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var bones: PackedInt32Array = arr[Mesh.ARRAY_BONES]
		var weights: PackedFloat32Array = arr[Mesh.ARRAY_WEIGHTS]
		var per := bones.size() / pos.size()
		for i in pos.size():
			var best := 0
			for k in per:
				if weights[i * per + k] > weights[i * per + best]:
					best = k
			verts.append(pos[i])
			dom.append(map[bones[i * per + best]])


## Trunk cross-sections: x half width and z front / back (p95) every 4 cm.
static func _slices(verts: PackedVector3Array, dom: PackedInt32Array, sk: Skeleton3D) -> PackedStringArray:
	var trunk := PackedInt32Array()
	for nm: String in ["pelvis", "spine_01", "spine_02", "spine_03", "clavicle_l", "clavicle_r", "neck_01"]:
		trunk.append(sk.find_bone(nm))
	var out := PackedStringArray()
	var y := 0.90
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
		out.append("  y %.2f  half width %.3f  front %.3f  back %.3f" % [y + 0.02, _pct(xs, 0.95), _pct(zf, 0.95), _pct(zb, 0.95)])
		y += 0.08
	return out
