class_name ArenaGeometry
## Static mesh-building helpers for the procedural arena (SurfaceTool based).
## Winding is fixed up automatically from the requested outward normal, so callers only
## have to give the four corners of a quad in perimeter order.


## Adds a quad (p0..p3 in perimeter order) facing `n`. UVs per corner.
static func add_quad(st: SurfaceTool, p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3,
		n: Vector3, uv0: Vector2 = Vector2.ZERO, uv1: Vector2 = Vector2.ZERO,
		uv2: Vector2 = Vector2.ZERO, uv3: Vector2 = Vector2.ZERO) -> void:
	# Godot front faces are clockwise: front normal = (c - a) x (b - a).
	var face_n := (p2 - p0).cross(p1 - p0)
	if face_n.dot(n) < 0.0:
		var t := p1
		p1 = p3
		p3 = t
		var tu := uv1
		uv1 = uv3
		uv3 = tu
	st.set_normal(n)
	st.set_uv(uv0); st.add_vertex(p0)
	st.set_uv(uv1); st.add_vertex(p1)
	st.set_uv(uv2); st.add_vertex(p2)
	st.set_uv(uv0); st.add_vertex(p0)
	st.set_uv(uv2); st.add_vertex(p2)
	st.set_uv(uv3); st.add_vertex(p3)


## Adds a quad with a vertex colour.
static func add_quad_c(st: SurfaceTool, p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3,
		n: Vector3, c: Color) -> void:
	st.set_color(c)
	add_quad(st, p0, p1, p2, p3, n)


## Hexahedron from 8 corners: 0..3 bottom ring, 4..7 top ring (same order).
## `uv2_x` = part id, `t` = per-corner UV2.y values. Face normals are flat.
static func add_hexa(st: SurfaceTool, v: PackedVector3Array, uv2_x: float, t: PackedFloat32Array) -> void:
	var centre := Vector3.ZERO
	for p in v:
		centre += p
	centre /= 8.0
	var faces: Array[PackedInt32Array] = [
		PackedInt32Array([0, 1, 2, 3]), PackedInt32Array([4, 5, 6, 7]),
		PackedInt32Array([3, 2, 6, 7]), PackedInt32Array([0, 1, 5, 4]),
		PackedInt32Array([0, 3, 7, 4]), PackedInt32Array([1, 2, 6, 5]),
	]
	for f in faces:
		var a := v[f[0]]
		var b := v[f[1]]
		var c := v[f[2]]
		var d := v[f[3]]
		var fc := (a + b + c + d) * 0.25
		var n := (c - a).cross(d - b).normalized()
		if n.dot(fc - centre) < 0.0:
			n = -n
		var idx := f
		if (c - a).cross(b - a).dot(n) < 0.0:
			idx = PackedInt32Array([f[0], f[3], f[2], f[1]])
		var tri: PackedInt32Array = [idx[0], idx[1], idx[2], idx[0], idx[2], idx[3]]
		for k in tri:
			st.set_normal(n)
			st.set_uv(Vector2.ZERO)
			st.set_uv2(Vector2(uv2_x, t[k]))
			st.add_vertex(v[k])


## Axis-aligned box hexa helper (min/max corners) for add_hexa.
static func box_corners(mn: Vector3, mx: Vector3) -> PackedVector3Array:
	return PackedVector3Array([
		Vector3(mn.x, mn.y, mn.z), Vector3(mx.x, mn.y, mn.z), Vector3(mx.x, mn.y, mx.z), Vector3(mn.x, mn.y, mx.z),
		Vector3(mn.x, mx.y, mn.z), Vector3(mx.x, mx.y, mn.z), Vector3(mx.x, mx.y, mx.z), Vector3(mn.x, mx.y, mx.z),
	])


## Adds a box with the given transform (unit cube -0.5..0.5 scaled by `size`), with UVs in
## metres (triplanar-ish per face) and an optional vertex colour.
static func add_box(st: SurfaceTool, xf: Transform3D, size: Vector3, c: Color = Color.WHITE) -> void:
	var h := size * 0.5
	var dirs: Array[Vector3] = [Vector3.RIGHT, Vector3.LEFT, Vector3.UP, Vector3.DOWN, Vector3.BACK, Vector3.FORWARD]
	st.set_color(c)
	for n in dirs:
		var u: Vector3
		if absf(n.y) > 0.5:
			u = Vector3.RIGHT
		else:
			u = Vector3.UP.cross(n)
		var w := n.cross(u)
		var hc := Vector3(n.x * h.x, n.y * h.y, n.z * h.z)
		var hu := Vector3(u.x * h.x, u.y * h.y, u.z * h.z)
		var hw := Vector3(w.x * h.x, w.y * h.y, w.z * h.z)
		var p0 := hc - hu - hw
		var p1 := hc + hu - hw
		var p2 := hc + hu + hw
		var p3 := hc - hu + hw
		var lu := hu.length() * 2.0
		var lw := hw.length() * 2.0
		add_quad(st, xf * p0, xf * p1, xf * p2, xf * p3, (xf.basis * n).normalized(),
			Vector2(0, 0), Vector2(lu, 0), Vector2(lu, lw), Vector2(0, lw))


## Transform for a unit box (BoxMesh 1x1x1) stretched from a to b with a square section.
static func beam_xform(a: Vector3, b: Vector3, thickness: float) -> Transform3D:
	var d := b - a
	var l := d.length()
	var x := d / maxf(l, 1e-5)
	var up := Vector3.UP if absf(x.y) < 0.95 else Vector3.RIGHT
	var z := x.cross(up).normalized()
	var y := z.cross(x).normalized()
	var basis := Basis(x * l, y * thickness, z * thickness)
	return Transform3D(basis, (a + b) * 0.5)


## Low-poly seated spectator (~80 triangles), facing +Z, feet at y = 0.
## UV2.x = part (0 torso, 1 arm, 2 head, 3 legs); UV2.y see crowd.gdshader.
static func build_person_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var zero8 := PackedFloat32Array([0, 0, 0, 0, 0, 0, 0, 0])
	# Legs: shins + thighs.
	add_hexa(st, box_corners(Vector3(-0.17, 0.0, 0.26), Vector3(0.17, 0.44, 0.38)), 3.0, zero8)
	add_hexa(st, box_corners(Vector3(-0.18, 0.40, -0.06), Vector3(0.18, 0.55, 0.40)), 3.0, zero8)
	# Torso: tapered (wider shoulders), slight forward lean.
	add_hexa(st, PackedVector3Array([
		Vector3(-0.17, 0.50, -0.13), Vector3(0.17, 0.50, -0.13), Vector3(0.17, 0.50, 0.10), Vector3(-0.17, 0.50, 0.10),
		Vector3(-0.215, 1.07, -0.09), Vector3(0.215, 1.07, -0.09), Vector3(0.215, 1.07, 0.12), Vector3(-0.215, 1.07, 0.12),
	]), 0.0, zero8)
	# Head: bottom = face colour, top and back = hair.
	var head := box_corners(Vector3(-0.095, 1.10, -0.07), Vector3(0.095, 1.34, 0.14))
	add_hexa(st, head, 2.0, PackedFloat32Array([1, 1, 0, 0, 1, 1, 1, 1]))
	# Arms: from the shoulder down to the lap (pivot at shoulder, see shader).
	for side: float in [-1.0, 1.0]:
		var sx: float = side * 0.235
		add_hexa(st, PackedVector3Array([
			Vector3(sx - 0.045, 0.60, 0.20), Vector3(sx + 0.045, 0.60, 0.20), Vector3(sx + 0.045, 0.60, 0.30), Vector3(sx - 0.045, 0.60, 0.30),
			Vector3(sx - 0.05, 1.05, -0.05), Vector3(sx + 0.05, 1.05, -0.05), Vector3(sx + 0.05, 1.05, 0.05), Vector3(sx - 0.05, 1.05, 0.05),
		]), 1.0, PackedFloat32Array([1, 1, 1, 1, 0, 0, 0, 0]))
	st.index()
	return st.commit()


## Unit chain-link panel geometry for all 8 sides, UV in metres (u along, v height).
static func build_fence_mesh(post_r: float, circum_r: float, y0: float, y1: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 8:
		var a0 := (i + 0.5) * PI / 4.0
		var a1 := (i + 1.5) * PI / 4.0
		var pa := Vector3(sin(a0), 0, cos(a0)) * circum_r
		var pb := Vector3(sin(a1), 0, cos(a1)) * circum_r
		var dir := (pb - pa).normalized()
		pa += dir * post_r
		pb -= dir * post_r
		var l := pa.distance_to(pb)
		var mid := (pa + pb) * 0.5
		var n := Vector3(mid.x, 0, mid.z).normalized()  # outward
		add_quad(st, Vector3(pa.x, y0, pa.z), Vector3(pb.x, y0, pb.z), Vector3(pb.x, y1, pb.z), Vector3(pa.x, y1, pa.z),
			-n, Vector2(0, 0), Vector2(l, 0), Vector2(l, y1 - y0), Vector2(0, y1 - y0))
	st.generate_tangents()
	return st.commit()
