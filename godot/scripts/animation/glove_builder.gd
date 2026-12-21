class_name GloveBuilder
extends RefCounted
## Builds a 4 oz open-finger MMA glove mesh from primitives (merged into one ArrayMesh with
## two surfaces: padded leather shell, wrist strap). Geometry is in the hand bone's local
## frame of the Quaternius / UE5 mannequin: +Y runs along the fingers, the palm faces
## +X * palm_sign (+1 left hand, -1 right hand), the thumb is on +Z.
## The fingers are curled into a fist by FighterRig, so the glove is shaped as a fist.

static var _cache := {}


static func get_mesh(palm_sign: float) -> ArrayMesh:
	var key := int(palm_sign)
	if _cache.has(key):
		return _cache[key]
	var m := _build(palm_sign)
	_cache[key] = m
	return m


static func _ellipsoid(st: SurfaceTool, center: Vector3, half: Vector3, basis := Basis()) -> void:
	var s := SphereMesh.new()
	s.radius = 1.0
	s.height = 2.0
	s.radial_segments = 20
	s.rings = 10
	st.append_from(s, 0, Transform3D(basis * Basis.from_scale(half), center))


static func _cylinder(st: SurfaceTool, center: Vector3, r: Vector2, h: float, r_bottom := -1.0) -> void:
	var c := CylinderMesh.new()
	c.top_radius = 1.0
	c.bottom_radius = 1.0 if r_bottom < 0.0 else r_bottom
	c.height = h
	c.radial_segments = 20
	c.rings = 1
	st.append_from(c, 0, Transform3D(Basis.from_scale(Vector3(r.x, 1.0, r.y)), center))


static func _build(ps: float) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	# Shell: padded back of the fist + knuckle roll + palm + thumb + cuff.
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Fist body (slightly towards the back of the hand).
	_ellipsoid(st, Vector3(-0.004 * ps, 0.068, 0.002), Vector3(0.046, 0.062, 0.053))
	# Thick knuckle padding over the back and front of the fist.
	_ellipsoid(st, Vector3(-0.014 * ps, 0.088, 0.0), Vector3(0.036, 0.046, 0.056))
	_ellipsoid(st, Vector3(-0.002 * ps, 0.118, 0.0), Vector3(0.042, 0.026, 0.05))
	# Thumb (open finger glove: thin leather over it).
	_ellipsoid(st, Vector3(0.024 * ps, 0.062, 0.046), Vector3(0.017, 0.034, 0.016), Basis(Vector3(1, 0, 0), -0.5))
	# Cuff around the wrist.
	_cylinder(st, Vector3(0.0, 0.006, 0.0), Vector2(0.042, 0.047), 0.07, 0.88)
	st.generate_normals()
	st.commit(mesh)
	# Strap.
	var st2 := SurfaceTool.new()
	st2.begin(Mesh.PRIMITIVE_TRIANGLES)
	_cylinder(st2, Vector3(0.0, 0.012, 0.0), Vector2(0.0455, 0.0505), 0.032, 1.0)
	st2.generate_normals()
	st2.commit(mesh)
	return mesh
