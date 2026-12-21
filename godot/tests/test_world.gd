extends TestCase
## World layer: quality presets, camera input basis, procedural geometry.

const REQUIRED_KEYS: PackedStringArray = [
	"msaa", "screen_aa", "taa", "scaling_mode", "scaling_scale", "shadow_atlas", "directional_shadow",
	"soft_shadow", "ssao", "ssil", "sdfgi", "ssr", "volumetric_fog", "fog_volume", "glow",
	"crowd_count", "crowd_lights", "lod_threshold", "key_shadow", "fill_shadow", "fence_shadow",
]


func test_presets_complete_and_ordered() -> void:
	var presets: Array = load("res://scripts/core/game_settings.gd").PRESETS
	assert_eq(presets.size(), 4, "LOW, MEDIUM, HIGH, ULTRA")
	var prev_crowd := 0
	for p: Dictionary in presets:
		for k in REQUIRED_KEYS:
			assert_true(p.has(k), "%s has %s" % [p.get("name", "?"), k])
		assert_true(int(p.crowd_count) > prev_crowd, "crowd grows with quality")
		prev_crowd = int(p.crowd_count)


func test_camera_ground_basis_orthonormal() -> void:
	var cam := CameraController.new()
	var b := cam.ground_basis()
	var r := Vector2(b[0], b[1])
	var f := Vector2(b[2], b[3])
	assert_near(r.length(), 1.0, 1e-5, "right unit")
	assert_near(f.length(), 1.0, 1e-5, "forward unit")
	assert_near(r.dot(f), 0.0, 1e-5, "perpendicular")
	# right = forward x up  => (-fz, fx)
	assert_near(r.x, -f.y, 1e-5)
	assert_near(r.y, f.x, 1e-5)
	cam.free()


func test_person_mesh_is_low_poly() -> void:
	var mesh := ArenaGeometry.build_person_mesh()
	var arrays := mesh.surface_get_arrays(0)
	var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var tris := idx.size() / 3
	assert_true(tris > 40 and tris <= 100, "spectator triangles: %d" % tris)


func test_fence_mesh_has_eight_panels() -> void:
	var mesh := ArenaGeometry.build_fence_mesh(0.085, 4.6 / cos(PI / 8.0), 0.2, 1.72)
	var verts: PackedVector3Array = mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	assert_eq(verts.size(), 8 * 6)
	for v in verts:
		assert_true(Vector2(v.x, v.z).length() <= 4.6 / cos(PI / 8.0) + 1e-3, "panel inside circumradius")
