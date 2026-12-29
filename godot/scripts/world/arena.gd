class_name Arena
extends Node3D
## Procedural broadcast-style octagon arena (fictional, unbranded).
##
## Everything is generated in code so it stays editable: canvas mat (procedural markings
## over CC0 fabric maps), padded posts and rails, analytic chain-link fence, raised
## platform with LED skirt and steps, judges' tables, two-tier bowl with an instanced
## crowd, aisle step lights, LED ribbon boards, overhead lighting rig and the lights.
##
## Draw calls (approx.): mat 1, platform 1, LED boards 1, floor 1, props 1, fence 1 (+1
## shadow caster), posts 1, pads 2, stands 1, crowd 1, step lights 1, truss 1, fixtures 2.
## Shadow-casting lights: the overhead key (always) + one fill (HIGH/ULTRA).
##
## Coordinates: mat surface y = 0 (fighters stand on it), arena floor y = -1.

const CAGE_INRADIUS := 4.6
const FENCE_HEIGHT := 1.75
const PLATFORM_HEIGHT := 1.0
const APRON_WIDTH := 0.7
const POST_RADIUS := 0.085

const STANDS_START := 9.35
const ROW_DEPTH := 0.85
const LOWER_ROWS := 24
const LOWER_ROW_RISE := 0.42
const UPPER_ROWS := 14
const UPPER_ROW_RISE := 0.55
const SEAT_SPACING := 0.52
const AISLES := 12
const AISLE_HALF_WIDTH := 0.6
const RIG_HEIGHT := 9.4
const RIG_HALF := 4.8

const TEX_DIR := "res://assets/textures/"
const SHADER_DIR := "res://scripts/world/shaders/"

var bounds: OctagonBounds = OctagonBounds.new(CAGE_INRADIUS)

## Fade the near side of the cage (posts, pads, fence) where it covers the fight.
var occlusion_fade_enabled := true

## Lights (exposed so Game/cutscenes can tweak them).
var key_light: SpotLight3D
var fill_lights: Array[SpotLight3D] = []
var crowd_lights: Array[SpotLight3D] = []

var _crowd: MultiMeshInstance3D
var _crowd_mat: ShaderMaterial
var _led_mat: ShaderMaterial
var _fence_shadow: MeshInstance3D
var _fence_mat: ShaderMaterial
var _cage_mat: ShaderMaterial
var _mat_mat: ShaderMaterial
var text_atlas: Texture2D  ## baked fictional sponsor/event text (LED boards, mat plates)
var _crowd_total := 0
var _led_surface: SurfaceTool
var _crowd_light_energy := 0.9
var _built := false


func _init() -> void:
	name = "Arena"


func _ready() -> void:
	build()


## Builds the arena once (called from _ready; safe to call earlier).
func build() -> void:
	if _built:
		return
	_built = true
	var vinyl := _vinyl_material()
	_build_mat()
	_build_platform(vinyl)
	_build_floor()
	_build_cage(vinyl)
	_build_stands()
	_build_crowd()
	_build_rig()
	_build_props()
	_build_lights()
	_bake_text_atlas.call_deferred()


## Applies scene-level parts of a GameSettings preset (crowd size, shadow casters).
func apply_quality(p: Dictionary) -> void:
	build()
	_crowd.multimesh.visible_instance_count = mini(int(p.get("crowd_count", 4000)), _crowd_total)
	key_light.shadow_enabled = p.get("key_shadow", true)
	if fill_lights.size() > 0:
		fill_lights[0].shadow_enabled = p.get("fill_shadow", false)
	_fence_shadow.visible = p.get("fence_shadow", true)
	# 0, 1, 2, 4 or 8 crowd washes; fewer lights are brighter to keep the same coverage feel.
	var n_cl: int = clampi(int(p.get("crowd_lights", 4)), 0, crowd_lights.size())
	var stride := crowd_lights.size() / maxi(n_cl, 1)
	for i in crowd_lights.size():
		crowd_lights[i].visible = n_cl > 0 and i % stride == 0
		crowd_lights[i].light_energy = _crowd_light_energy * float(stride)


## Per-frame visual update (crowd motion, LED boards). `time` in seconds.
func update_visual(time: float) -> void:
	_crowd_mat.set_shader_parameter(&"time", time)
	_led_mat.set_shader_parameter(&"time", time)
	_update_occlusion()


## Crowd excitement 0 (calm) .. 1 (roaring); e.g. raise briefly after a big hit.
func set_crowd_hype(h: float) -> void:
	_crowd_mat.set_shader_parameter(&"hype", clampf(h, 0.0, 1.0))


func circumradius() -> float:
	return CAGE_INRADIUS / cos(PI / 8.0)


# ---------------------------------------------------------------------------------------
# Materials

func _tex(path: String) -> Texture2D:
	return load(TEX_DIR + path) as Texture2D


func _vinyl_material() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.022, 0.022, 0.025)
	m.roughness = 0.42
	m.roughness_texture = _tex("fabric_leather_02/fabric_leather_02_rough_1k.jpg")
	m.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
	m.normal_enabled = true
	m.normal_texture = _tex("fabric_leather_02/fabric_leather_02_nor_gl_1k.jpg")
	m.normal_scale = 0.6
	m.clearcoat_enabled = true
	m.clearcoat = 0.35
	m.clearcoat_roughness = 0.35
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	m.uv1_scale = Vector3(1.6, 1.6, 1.6)
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return m


func _plain_material(c: Color, rough: float, metal: float = 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	m.metallic = metal
	return m


func _emissive_material(c: Color, energy: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color.BLACK
	m.emission_enabled = true
	m.emission = c
	m.emission_energy_multiplier = energy
	m.roughness = 0.4
	return m


func _add_mesh(mesh: Mesh, mat: Material, shadows: bool, node_name: String) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	return mi


func _multimesh(mesh: Mesh, xforms: Array[Transform3D], mat: Material, shadows: bool, node_name: String) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = xforms.size()
	for i in xforms.size():
		mm.set_instance_transform(i, xforms[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.name = node_name
	mmi.multimesh = mm
	mmi.material_override = mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)
	return mmi


# ---------------------------------------------------------------------------------------
# Mat, platform, floor

func _build_mat() -> void:
	var mat_r := (CAGE_INRADIUS + APRON_WIDTH) / cos(PI / 8.0)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Rings so the large flat mesh has reasonable vertex density for fog/lighting.
	var rings: PackedFloat32Array = [0.0, 0.35, 0.7, 1.0]
	for ri in rings.size() - 1:
		for i in 8:
			var a0 := (i + 0.5) * PI / 4.0
			var a1 := (i + 1.5) * PI / 4.0
			var d0 := Vector3(sin(a0), 0, cos(a0)) * mat_r
			var d1 := Vector3(sin(a1), 0, cos(a1)) * mat_r
			var p0 := d0 * rings[ri]
			var p1 := d1 * rings[ri]
			var p2 := d1 * rings[ri + 1]
			var p3 := d0 * rings[ri + 1]
			ArenaGeometry.add_quad(st, p0, p1, p2, p3, Vector3.UP,
				Vector2(p0.x, p0.z), Vector2(p1.x, p1.z), Vector2(p2.x, p2.z), Vector2(p3.x, p3.z))
	st.generate_tangents()
	var sm := ShaderMaterial.new()
	sm.shader = load(SHADER_DIR + "octagon_mat.gdshader")
	sm.set_shader_parameter(&"fabric_normal", _tex("denim_fabric_04/denim_fabric_04_nor_gl_1k.jpg"))
	sm.set_shader_parameter(&"fabric_rough", _tex("denim_fabric_04/denim_fabric_04_rough_1k.jpg"))
	sm.set_shader_parameter(&"fabric_albedo", _tex("denim_fabric_04/denim_fabric_04_diff_1k.jpg"))
	sm.set_shader_parameter(&"inradius", CAGE_INRADIUS)
	_add_mesh(st.commit(), sm, false, "Mat")
	_mat_mat = sm


func _build_platform(vinyl: StandardMaterial3D) -> void:
	var mat_r := (CAGE_INRADIUS + APRON_WIDTH) / cos(PI / 8.0)
	var base_r := mat_r + 0.08
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var led := SurfaceTool.new()
	led.begin(Mesh.PRIMITIVE_TRIANGLES)
	var along := 0.0
	for i in 8:
		var a0 := (i + 0.5) * PI / 4.0
		var a1 := (i + 1.5) * PI / 4.0
		var t0 := Vector3(sin(a0), 0, cos(a0))
		var t1 := Vector3(sin(a1), 0, cos(a1))
		var n := ((t0 + t1) * 0.5).normalized()
		# Rounded top edge (bevel) and skirt.
		ArenaGeometry.add_quad(st, t0 * mat_r + Vector3(0, -0.04, 0), t1 * mat_r + Vector3(0, -0.04, 0),
			t1 * base_r + Vector3(0, -PLATFORM_HEIGHT, 0), t0 * base_r + Vector3(0, -PLATFORM_HEIGHT, 0), n)
		ArenaGeometry.add_quad(st, t0 * mat_r, t1 * mat_r, t1 * mat_r + Vector3(0, -0.04, 0), t0 * mat_r + Vector3(0, -0.04, 0), n)
		# LED band on the skirt.
		var lr0 := mat_r + 0.08 * 0.3 + 0.012
		var lr1 := mat_r + 0.08 * 0.75 + 0.012
		var p0 := t0 * lr0 + Vector3(0, -0.3, 0)
		var p1 := t1 * lr0 + Vector3(0, -0.3, 0)
		var p2 := t1 * lr1 + Vector3(0, -0.75, 0)
		var p3 := t0 * lr1 + Vector3(0, -0.75, 0)
		var l := p0.distance_to(p1)
		ArenaGeometry.add_quad(led, p3, p2, p1, p0, n,
			Vector2(along, 0), Vector2(along + l, 0), Vector2(along + l, 1), Vector2(along, 1))
		along += l
	_add_mesh(st.commit(), vinyl, false, "Platform")
	_led_mat = ShaderMaterial.new()
	_led_mat.shader = load(SHADER_DIR + "led_board.gdshader")
	# The LED geometry of the platform, barrier and fascia all share _led_mat.
	_led_surface = led



func _build_floor() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var seg := 48
	var r_out := STANDS_START + 0.2
	var r_in := (CAGE_INRADIUS + APRON_WIDTH) / cos(PI / 8.0) * 0.98
	for i in seg:
		var a0 := TAU * i / seg
		var a1 := TAU * (i + 1) / seg
		var d0 := Vector3(sin(a0), 0, cos(a0))
		var d1 := Vector3(sin(a1), 0, cos(a1))
		var y := Vector3(0, -PLATFORM_HEIGHT, 0)
		ArenaGeometry.add_quad(st, d0 * r_in + y, d1 * r_in + y, d1 * r_out + y, d0 * r_out + y, Vector3.UP)
	var m := _plain_material(Color(0.018, 0.018, 0.022), 0.32)
	m.metallic_specular = 0.6
	_add_mesh(st.commit(), m, false, "Floor")


# ---------------------------------------------------------------------------------------
# Cage

func _build_cage(vinyl: StandardMaterial3D) -> void:
	var R := circumradius()
	var post_xf: Array[Transform3D] = []
	var top_xf: Array[Transform3D] = []
	var bot_xf: Array[Transform3D] = []
	for i in 8:
		var a0 := (i + 0.5) * PI / 4.0
		var a1 := (i + 1.5) * PI / 4.0
		var p0 := Vector3(sin(a0), 0, cos(a0)) * R
		var p1 := Vector3(sin(a1), 0, cos(a1)) * R
		post_xf.append(Transform3D(Basis(), p0 + Vector3(0, (FENCE_HEIGHT + 0.1) * 0.5, 0)))
		var dir := (p1 - p0).normalized()
		var l := p0.distance_to(p1) - POST_RADIUS * 2.0
		var mid := (p0 + p1) * 0.5
		# Top pad: cylinder (axis Y) rotated to lie along the edge.
		top_xf.append(Transform3D(_basis_y_along(dir).scaled_local(Vector3(1, l, 1)), mid + Vector3(0, FENCE_HEIGHT, 0)))
		var nb := Basis(dir, Vector3.UP, dir.cross(Vector3.UP))
		bot_xf.append(Transform3D(nb.scaled_local(Vector3(l, 0.24, 0.11)), mid + Vector3(0, 0.12, 0)))
	var post_mesh := CylinderMesh.new()
	post_mesh.top_radius = POST_RADIUS
	post_mesh.bottom_radius = POST_RADIUS * 1.08
	post_mesh.height = FENCE_HEIGHT + 0.1
	post_mesh.radial_segments = 20
	post_mesh.rings = 1
	_cage_part(post_mesh, post_xf, vinyl, "Posts")
	var top_mesh := CylinderMesh.new()
	top_mesh.top_radius = 0.07
	top_mesh.bottom_radius = 0.07
	top_mesh.height = 1.0
	top_mesh.radial_segments = 14
	top_mesh.rings = 1
	_cage_part(top_mesh, top_xf, vinyl, "TopPads")
	var box := BoxMesh.new()
	_cage_part(box, bot_xf, vinyl, "BottomPads")
	# Post caps (rounded).
	var cap := SphereMesh.new()
	cap.radius = POST_RADIUS * 1.02
	cap.height = POST_RADIUS * 1.2
	cap.radial_segments = 16
	cap.rings = 6
	var cap_xf: Array[Transform3D] = []
	for xf in post_xf:
		cap_xf.append(Transform3D(Basis(), Vector3(xf.origin.x, FENCE_HEIGHT + 0.1, xf.origin.z)))
	_cage_part(cap, cap_xf, vinyl, "PostCaps")

	var fence_mesh := ArenaGeometry.build_fence_mesh(POST_RADIUS, R, 0.2, FENCE_HEIGHT - 0.03)
	var shader := load(SHADER_DIR + "chain_link.gdshader") as Shader
	var fm := ShaderMaterial.new()
	fm.shader = shader
	_add_mesh(fence_mesh, fm, false, "Fence")
	_fence_mat = fm
	# Shadow-only alpha-scissor copy (the visible fence is alpha blended).
	var sh := Shader.new()
	sh.code = shader.code.replace("shader_type spatial;", "shader_type spatial;\n#define SHADOW_CASTER")
	var fsm := ShaderMaterial.new()
	fsm.shader = sh
	_fence_shadow = _add_mesh(fence_mesh, fsm, true, "FenceShadow")
	_fence_shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY


## Basis whose Y axis points along `dir` (for cylinders lying along an edge).
func _basis_y_along(dir: Vector3) -> Basis:
	var y := dir.normalized()
	var x := Vector3.UP.cross(y)
	if x.length_squared() < 1e-6:
		x = Vector3.RIGHT
	x = x.normalized()
	var z := x.cross(y).normalized()
	return Basis(x, y, z)


# ---------------------------------------------------------------------------------------
# Stands, LED boards, step lights

func _lower_row_height(i: int) -> float:
	return -PLATFORM_HEIGHT + 0.45 + i * LOWER_ROW_RISE


func _upper_start_r() -> float:
	return STANDS_START + LOWER_ROWS * ROW_DEPTH + 1.3


func _upper_row_height(j: int) -> float:
	return _lower_row_height(LOWER_ROWS - 1) + 3.3 + j * UPPER_ROW_RISE


func _build_stands() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var seg := 96
	var tread_c := Color(0.05, 0.05, 0.06)
	var riser_c := Color(0.028, 0.028, 0.034)
	var wall_c := Color(0.02, 0.02, 0.024)
	var step_xf: Array[Transform3D] = []
	var ring := func(r0: float, r1: float, y0: float, y1: float, c: Color, n_hint: Vector3) -> void:
		for i in seg:
			var a0 := TAU * i / seg
			var a1 := TAU * (i + 1) / seg
			var d0 := Vector3(sin(a0), 0, cos(a0))
			var d1 := Vector3(sin(a1), 0, cos(a1))
			var n := n_hint
			if n_hint == Vector3.ZERO:
				n = -((d0 + d1) * 0.5).normalized()  # facing the centre
			ArenaGeometry.add_quad_c(st, d0 * r0 + Vector3(0, y0, 0), d1 * r0 + Vector3(0, y0, 0),
				d1 * r1 + Vector3(0, y1, 0), d0 * r1 + Vector3(0, y1, 0), n, c)
	# Barrier wall in front of row 0 (top + front; LED on its face).
	var barrier_top := -PLATFORM_HEIGHT + 1.15
	ring.call(STANDS_START - 0.15, STANDS_START - 0.15, -PLATFORM_HEIGHT, barrier_top, wall_c, Vector3.ZERO)
	ring.call(STANDS_START - 0.15, STANDS_START + 0.05, barrier_top, barrier_top, wall_c, Vector3.UP)
	# Lower bowl.
	var prev_h := -PLATFORM_HEIGHT
	for i in LOWER_ROWS:
		var r := STANDS_START + i * ROW_DEPTH
		var h := _lower_row_height(i)
		ring.call(r, r, prev_h, h, riser_c, Vector3.ZERO)
		ring.call(r, r + ROW_DEPTH, h, h, tread_c, Vector3.UP)
		prev_h = h
	# Walkway + fascia wall (LED ring on it) + upper bowl.
	var r_end_lower := STANDS_START + LOWER_ROWS * ROW_DEPTH
	var r_up := _upper_start_r()
	ring.call(r_end_lower, r_up, prev_h, prev_h, tread_c, Vector3.UP)
	var fascia_top := _upper_row_height(0) - UPPER_ROW_RISE
	ring.call(r_up, r_up, prev_h, fascia_top, wall_c, Vector3.ZERO)
	prev_h = fascia_top
	for j in UPPER_ROWS:
		var r := r_up + j * ROW_DEPTH
		var h := _upper_row_height(j)
		ring.call(r, r, prev_h, h, riser_c, Vector3.ZERO)
		ring.call(r, r + ROW_DEPTH, h, h, tread_c, Vector3.UP)
		prev_h = h
	var r_back := r_up + UPPER_ROWS * ROW_DEPTH
	var roof_y := prev_h + 4.5
	ring.call(r_back, r_back, prev_h, roof_y, wall_c, Vector3.ZERO)
	# Roof (dark) with a ring of house lights.
	ring.call(r_back, 0.5, roof_y, roof_y, Color(0.012, 0.012, 0.015), Vector3.DOWN)

	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.roughness = 0.85
	_add_mesh(st.commit(), m, false, "Stands")

	# LED ribbon boards: barrier front + fascia front (shared LED material).
	var led := _led_surface
	var along := 0.0
	var seg_led := 96
	for spec: Array in [[STANDS_START - 0.16, -PLATFORM_HEIGHT + 0.25, -PLATFORM_HEIGHT + 1.05],
			[r_up - 0.01, _lower_row_height(LOWER_ROWS - 1) + 0.9, _lower_row_height(LOWER_ROWS - 1) + 2.3]]:
		var r: float = spec[0]
		var y0: float = spec[1]
		var y1: float = spec[2]
		for i in seg_led:
			var a0 := TAU * i / seg_led
			var a1 := TAU * (i + 1) / seg_led
			var d0 := Vector3(sin(a0), 0, cos(a0))
			var d1 := Vector3(sin(a1), 0, cos(a1))
			var l := (d1 * r).distance_to(d0 * r)
			var n := -((d0 + d1) * 0.5).normalized()
			ArenaGeometry.add_quad(led, d0 * r + Vector3(0, y0, 0), d1 * r + Vector3(0, y0, 0),
				d1 * r + Vector3(0, y1, 0), d0 * r + Vector3(0, y1, 0), n,
				Vector2(-along, 0), Vector2(-along - l, 0), Vector2(-along - l, 1), Vector2(-along, 1))  # seen from inside: mirror
			along += l
	_add_mesh(led.commit(), _led_mat, false, "LedBoards")

	# Aisle step lights (tiny emissive markers on the risers along every aisle).
	for k in AISLES:
		var a := (k + 0.5) * TAU / AISLES
		var d := Vector3(sin(a), 0, cos(a))
		var t := Vector3(cos(a), 0, -sin(a))
		for i in LOWER_ROWS:
			var r := STANDS_START + i * ROW_DEPTH - 0.01
			var y := _lower_row_height(i) - 0.06
			for s: float in [-1.0, 1.0]:
				step_xf.append(Transform3D(Basis(t, Vector3.UP, d).scaled_local(Vector3(0.12, 0.025, 0.02)), d * r + t * (s * AISLE_HALF_WIDTH) + Vector3(0, y, 0)))
		for j in UPPER_ROWS:
			var r := r_up + j * ROW_DEPTH - 0.01
			var y := _upper_row_height(j) - 0.06
			for s: float in [-1.0, 1.0]:
				step_xf.append(Transform3D(Basis(t, Vector3.UP, d).scaled_local(Vector3(0.12, 0.025, 0.02)), d * r + t * (s * AISLE_HALF_WIDTH) + Vector3(0, y, 0)))
	_multimesh(BoxMesh.new(), step_xf, _emissive_material(Color(1.0, 0.75, 0.45), 4.0), false, "StepLights")


# ---------------------------------------------------------------------------------------
# Crowd

func _build_crowd() -> void:
	var slots: Array[Dictionary] = []
	var seed := 1234567
	# Judges and press at the tables first (always visible).
	for tbl in _table_specs():
		var c: Vector3 = tbl.centre
		var facing: Vector3 = -Vector3(c.x, 0, c.z).normalized()
		var side := Vector3(facing.z, 0, -facing.x)
		for k in int(tbl.seats):
			var off := (k - (int(tbl.seats) - 1) * 0.5) * 0.75
			var p := c + side * off - facing * 0.55
			slots.append({ "p": Vector3(p.x, -PLATFORM_HEIGHT, p.z), "key": -1.0, "front": true })
	# Bowl seats.
	for bowl in 2:
		var rows := LOWER_ROWS if bowl == 0 else UPPER_ROWS
		for i in rows:
			var r: float
			var y: float
			if bowl == 0:
				r = STANDS_START + i * ROW_DEPTH + 0.48
				y = _lower_row_height(i)
			else:
				r = _upper_start_r() + i * ROW_DEPTH + 0.48
				y = _upper_row_height(i)
			var n := int(TAU * r / SEAT_SPACING)
			for k in n:
				var a := (k + (i % 2) * 0.5) * TAU / n
				# Skip aisles.
				var aisle_a := (floorf(a / (TAU / AISLES)) + 0.5) * (TAU / AISLES)
				if absf(a - aisle_a) * r < AISLE_HALF_WIDTH + 0.12:
					continue
				seed = _lcg(seed)
				var key := r + float(seed) / 2147483647.0 * 5.0
				slots.append({ "p": Vector3(sin(a) * r, y, cos(a) * r), "key": key, "front": false })
	slots.sort_custom(func(x: Dictionary, y: Dictionary) -> bool: return x.key < y.key)

	var shirts: PackedColorArray = [
		Color(0.03, 0.03, 0.035), Color(0.03, 0.03, 0.035), Color(0.06, 0.06, 0.07), Color(0.12, 0.12, 0.13),
		Color(0.65, 0.65, 0.65), Color(0.8, 0.8, 0.78), Color(0.05, 0.08, 0.2), Color(0.35, 0.04, 0.05),
		Color(0.25, 0.25, 0.28), Color(0.15, 0.2, 0.12), Color(0.3, 0.42, 0.6), Color(0.5, 0.38, 0.22),
		Color(0.55, 0.1, 0.1), Color(0.02, 0.02, 0.02),
	]
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.use_custom_data = true
	mm.mesh = ArenaGeometry.build_person_mesh()
	mm.instance_count = slots.size()
	for i in slots.size():
		var s: Dictionary = slots[i]
		var p: Vector3 = s.p
		seed = _lcg(seed)
		var r1 := float(seed) / 2147483647.0
		seed = _lcg(seed)
		var r2 := float(seed) / 2147483647.0
		seed = _lcg(seed)
		var r3 := float(seed) / 2147483647.0
		seed = _lcg(seed)
		var r4 := float(seed) / 2147483647.0
		var yaw := atan2(-p.x, -p.z) + (r1 - 0.5) * 0.5
		var sc := 0.92 + r2 * 0.16
		mm.set_instance_transform(i, Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3(sc, sc, sc)), p))
		var shade := 0.7 + 0.3 * r3
		var col := shirts[int(r4 * shirts.size()) % shirts.size()]
		if bool(s.front):
			col = Color(0.03, 0.03, 0.04)  # officials in black
		mm.set_instance_color(i, Color(col.r * shade, col.g * shade, col.b * shade))
		seed = _lcg(seed)
		var excite := pow(float(seed) / 2147483647.0, 2.2)
		seed = _lcg(seed)
		var flags_r := float(seed) / 2147483647.0
		var standing := 1.0 if flags_r < 0.22 and not bool(s.front) else 0.0
		var phone := 2.0 if fmod(flags_r * 37.0, 1.0) < 0.012 and not bool(s.front) else 0.0
		if bool(s.front):
			excite = 0.0
		mm.set_instance_custom_data(i, Color(r1, excite, fmod(r2 * 7.3, 1.0), standing + phone))
	_crowd_total = slots.size()
	_crowd_mat = ShaderMaterial.new()
	_crowd_mat.shader = load(SHADER_DIR + "crowd.gdshader")
	_crowd = MultiMeshInstance3D.new()
	_crowd.name = "Crowd"
	_crowd.multimesh = mm
	_crowd.material_override = _crowd_mat
	_crowd.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_crowd)


func _lcg(s: int) -> int:
	return (s * 16807) % 2147483647


## Total spectator slots available (crowd_count is clamped to this).
func crowd_capacity() -> int:
	return _crowd_total


# ---------------------------------------------------------------------------------------
# Lighting rig and props

func _build_rig() -> void:
	var beams: Array[Transform3D] = []
	var h := RIG_HEIGHT
	var s := RIG_HALF
	var depth := 0.4
	var corners: Array[Vector3] = [Vector3(-s, h, -s), Vector3(s, h, -s), Vector3(s, h, s), Vector3(-s, h, s)]
	# Square box truss: 4 chords per side + zig-zag lacing on the vertical faces.
	var sides: Array = []
	for i in 4:
		sides.append([corners[i], corners[(i + 1) % 4]])
	# Two inner cross beams.
	sides.append([Vector3(-s, h, 0), Vector3(s, h, 0)])
	sides.append([Vector3(0, h, -s), Vector3(0, h, s)])
	for sd: Array in sides:
		var a: Vector3 = sd[0]
		var b: Vector3 = sd[1]
		var dir := (b - a).normalized()
		var perp := dir.cross(Vector3.UP).normalized()
		var offs: Array[Vector3] = [
			perp * depth * 0.5 + Vector3.UP * depth * 0.5, -perp * depth * 0.5 + Vector3.UP * depth * 0.5,
			perp * depth * 0.5 - Vector3.UP * depth * 0.5, -perp * depth * 0.5 - Vector3.UP * depth * 0.5,
		]
		for o in offs:
			beams.append(ArenaGeometry.beam_xform(a + o - dir * depth * 0.5, b + o + dir * depth * 0.5, 0.045))
		var n := int(a.distance_to(b) / depth)
		for k in n:
			var p0 := a + dir * (k * depth)
			var p1 := a + dir * ((k + 1) * depth)
			for sgn: float in [-1.0, 1.0]:
				var side_o: Vector3 = perp * depth * 0.5 * sgn
				var up0 := Vector3.UP * depth * 0.5 * (1.0 if k % 2 == 0 else -1.0)
				beams.append(ArenaGeometry.beam_xform(p0 + side_o + up0, p1 + side_o - up0, 0.02))
	# Suspension cables.
	for c in corners:
		beams.append(ArenaGeometry.beam_xform(c + Vector3(0, depth * 0.5, 0), Vector3(c.x * 0.6, h + 14.0, c.z * 0.6), 0.03))
	var metal := _plain_material(Color(0.09, 0.09, 0.1), 0.45, 0.8)
	_multimesh(BoxMesh.new(), beams, metal, false, "Truss")

	# Fixtures: cans hanging under the frame, aimed at the octagon.
	var cans: Array[Transform3D] = []
	var lenses: Array[Transform3D] = []
	var per_side := 7
	for i in 4:
		var a := corners[i]
		var b := corners[(i + 1) % 4]
		for k in per_side:
			var p := a.lerp(b, (k + 0.5) / per_side) + Vector3(0, -depth * 0.5 - 0.25, 0)
			var aim := (Vector3(p.x * 0.15, 0.5, p.z * 0.15) - p).normalized()
			_add_fixture(cans, lenses, p, aim)
	for x: float in [-2.4, 2.4]:
		for z: float in [-2.4, 2.4]:
			var p := Vector3(x, h - depth * 0.5 - 0.25, z)
			_add_fixture(cans, lenses, p, Vector3.DOWN)
	var can_mesh := CylinderMesh.new()
	can_mesh.top_radius = 0.15
	can_mesh.bottom_radius = 0.13
	can_mesh.height = 0.38
	can_mesh.radial_segments = 12
	can_mesh.rings = 1
	_multimesh(can_mesh, cans, _plain_material(Color(0.03, 0.03, 0.035), 0.5, 0.6), false, "FixtureCans")
	var lens_mesh := CylinderMesh.new()
	lens_mesh.top_radius = 0.12
	lens_mesh.bottom_radius = 0.12
	lens_mesh.height = 0.01
	lens_mesh.radial_segments = 12
	lens_mesh.rings = 1
	_multimesh(lens_mesh, lenses, _emissive_material(Color(1.0, 0.96, 0.9), 12.0), false, "FixtureLenses")


func _add_fixture(cans: Array[Transform3D], lenses: Array[Transform3D], p: Vector3, aim: Vector3) -> void:
	# Cylinder Y axis = -aim (lens at the bottom end, facing `aim`).
	var b := _basis_y_along(-aim)
	cans.append(Transform3D(b, p))
	lenses.append(Transform3D(b, p + aim * 0.195))


func _table_specs() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var r := (CAGE_INRADIUS + APRON_WIDTH) / cos(PI / 8.0) + 1.35
	# Three judges' tables on alternate sides + a longer press/commentary table.
	for a: float in [PI * 0.5, PI * 1.0, PI * 1.5]:
		out.append({ "centre": Vector3(sin(a) * r, -PLATFORM_HEIGHT, cos(a) * r), "len": 1.8, "seats": 2 })
	out.append({ "centre": Vector3(sin(PI * 0.25) * (r + 0.3), -PLATFORM_HEIGHT, cos(PI * 0.25) * (r + 0.3)), "len": 3.4, "seats": 4 })
	return out


func _build_props() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var screens := SurfaceTool.new()
	screens.begin(Mesh.PRIMITIVE_TRIANGLES)
	for tbl in _table_specs():
		var c: Vector3 = tbl.centre
		var facing := -Vector3(c.x, 0, c.z).normalized()
		var side := Vector3(facing.z, 0, -facing.x)
		var b := Basis(side, Vector3.UP, -facing)
		var l: float = tbl.len
		# Table top + front skirt (draped black).
		ArenaGeometry.add_box(st, Transform3D(b, c + Vector3(0, 0.74, 0)), Vector3(l, 0.04, 0.7), Color(0.04, 0.04, 0.045))
		ArenaGeometry.add_box(st, Transform3D(b, c + Vector3(0, 0.37, 0) + facing * 0.33), Vector3(l, 0.72, 0.03), Color(0.03, 0.03, 0.035))
		# Laptops / monitors (emissive screens face the seated officials, i.e. away from the cage).
		var seats := int(tbl.seats)
		for k in seats:
			var off := (k - (seats - 1) * 0.5) * 0.75
			var p := c + side * off + facing * 0.05 + Vector3(0, 0.76, 0)
			ArenaGeometry.add_box(st, Transform3D(b, p), Vector3(0.34, 0.015, 0.24), Color(0.08, 0.08, 0.09))
			var sp := p + Vector3(0, 0.12, 0) + facing * 0.13
			var sb := b.rotated(side, -0.25)
			ArenaGeometry.add_box(screens, Transform3D(sb, sp), Vector3(0.32, 0.22, 0.01), Color.WHITE)
	# Steps up to the apron at the two gates.
	var mat_r := (CAGE_INRADIUS + APRON_WIDTH) / cos(PI / 8.0)
	var inr := mat_r * cos(PI / 8.0)
	for a: float in [PI * 0.75, PI * 1.75]:
		var d := Vector3(sin(a), 0, cos(a))
		var t := Vector3(cos(a), 0, -sin(a))
		var b := Basis(t, Vector3.UP, d)
		for k in 4:
			var top := -PLATFORM_HEIGHT + (k + 1) * 0.25
			var rr := inr + 0.08 + (3 - k) * 0.32 + 0.16
			var depth_total := 0.32
			ArenaGeometry.add_box(st, Transform3D(b, d * rr + Vector3(0, (top - PLATFORM_HEIGHT) * 0.5, 0)), Vector3(1.4, top + PLATFORM_HEIGHT, depth_total), Color(0.035, 0.035, 0.04))
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.roughness = 0.6
	_add_mesh(st.commit(), m, true, "Props")
	var sm := _emissive_material(Color(0.55, 0.7, 1.0), 2.0)
	_add_mesh(screens.commit(), sm, false, "Screens")


func _build_lights() -> void:
	var warm := Color(1.0, 0.96, 0.9)
	# Overhead key: one shadowed spot straight down covering cage + apron.
	key_light = SpotLight3D.new()
	key_light.name = "KeyLight"
	key_light.position = Vector3(0, RIG_HEIGHT - 0.6, 0)
	key_light.rotation = Vector3(-PI / 2.0, 0, 0)
	key_light.light_color = warm
	key_light.light_energy = 17.0
	key_light.spot_range = 16.0
	key_light.spot_angle = 40.0
	key_light.spot_angle_attenuation = 0.35
	key_light.spot_attenuation = 1.0
	key_light.shadow_enabled = true
	key_light.shadow_bias = 0.03
	key_light.shadow_normal_bias = 0.6
	key_light.shadow_blur = 1.2
	key_light.light_size = 0.25
	key_light.light_volumetric_fog_energy = 0.6
	key_light.light_specular = 0.6
	add_child(key_light)
	# Four fill spots from the rig corners, aimed at chest height (shape the fighters,
	# create the visible beams in the haze). First one optionally casts shadows.
	for i in 4:
		var a := (i + 0.5) * PI / 2.0
		var sl := SpotLight3D.new()
		sl.name = "FillLight%d" % i
		var p := Vector3(sin(a) * RIG_HALF * 1.2, RIG_HEIGHT - 0.4, cos(a) * RIG_HALF * 1.2)
		sl.position = p
		sl.look_at_from_position(p, Vector3(-p.x * 0.12, 0.9, -p.z * 0.12), Vector3.UP)
		sl.light_color = Color(0.92, 0.95, 1.0)
		sl.light_energy = 7.0
		sl.spot_range = 18.0
		sl.spot_angle = 30.0
		sl.spot_angle_attenuation = 0.6
		sl.shadow_enabled = false
		sl.shadow_bias = 0.04
		sl.shadow_blur = 1.5
		sl.light_volumetric_fog_energy = 1.4
		sl.light_specular = 0.5
		fill_lights.append(sl)
		add_child(sl)
	# Dim crowd washes from the rig level outwards (no shadows, no fog).
	for i in 8:
		var a := (i + 0.25) * TAU / 8.0
		var sl := SpotLight3D.new()
		sl.name = "CrowdLight%d" % i
		var p := Vector3(sin(a) * 8.0, 17.0, cos(a) * 8.0)
		sl.position = p
		sl.look_at_from_position(p, Vector3(sin(a) * 15.0, 0.5, cos(a) * 15.0), Vector3.UP)
		sl.light_color = Color(1.0, 0.85, 0.7)
		sl.light_energy = _crowd_light_energy
		sl.spot_range = 40.0
		sl.spot_angle = 50.0
		sl.spot_angle_attenuation = 0.8
		sl.shadow_enabled = false
		sl.light_volumetric_fog_energy = 0.0
		sl.light_specular = 0.1
		crowd_lights.append(sl)
		add_child(sl)



## Visible cage part (fading vinyl, no shadows) + a shadow-only copy with the plain vinyl,
## so the near-side fade never changes the shadows.
func _cage_part(mesh: Mesh, xforms: Array[Transform3D], vinyl: StandardMaterial3D, node_name: String) -> void:
	if _cage_mat == null:
		_cage_mat = ShaderMaterial.new()
		_cage_mat.shader = load(SHADER_DIR + "cage_vinyl.gdshader")
		_cage_mat.set_shader_parameter(&"leather_normal", _tex("fabric_leather_02/fabric_leather_02_nor_gl_1k.jpg"))
		_cage_mat.set_shader_parameter(&"leather_rough", _tex("fabric_leather_02/fabric_leather_02_rough_1k.jpg"))
	_multimesh(mesh, xforms, _cage_mat, false, node_name)
	var sh := _multimesh(mesh, xforms, vinyl, true, node_name + "Shadow")
	sh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY


## Feeds the near-cage fade with the current camera's focus (fight centre + extent).
func _update_occlusion() -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var focus: Vector3
	var half_w := 2.2
	var half_h := 1.5
	if cam is CameraController:
		var cc := cam as CameraController
		focus = cc.focus_point()
		half_w = cc.focus_half_width()
		half_h = cc.focus_half_height()
	else:
		focus = cam.global_position - cam.global_basis.z * 7.0
	var enabled := 1.0 if occlusion_fade_enabled else 0.0
	_cage_mat.set_shader_parameter(&"occ_focus", focus)
	_cage_mat.set_shader_parameter(&"occ_half_width", half_w)
	_cage_mat.set_shader_parameter(&"occ_half_height", half_h)
	_cage_mat.set_shader_parameter(&"occ_enabled", enabled)
	_fence_mat.set_shader_parameter(&"occ_focus", focus)
	_fence_mat.set_shader_parameter(&"occ_half_width", half_w)
	_fence_mat.set_shader_parameter(&"occ_half_height", half_h)
	_fence_mat.set_shader_parameter(&"occ_enabled", enabled)


# ---------------------------------------------------------------------------------------
# Text atlas: real (fictional, unbranded) text rendered once with Labels in a SubViewport,
# then copied to a mipmapped ImageTexture. Layout (2048 x 1024): rows 0..5 = LED board
# lines (2048 x 128 each), rows 6..7 = 4 mat-plate cells of 512 x 128 each.

const LED_TEXTS: PackedStringArray = [
	"FIGHT NIGHT  LIVE", "MAIN EVENT", "OCTAGON SERIES", "KORVEX ENERGY", "VALTRIX FIGHT GEAR", "NORDHALT WATCHES",
]
const MAT_TEXTS: PackedStringArray = ["KORVEX", "VALTRIX", "NORDHALT", "FIGHT NIGHT"]


func _bake_text_atlas() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var vp := SubViewport.new()
	vp.size = Vector2i(2048, 1024)
	vp.transparent_bg = true
	vp.disable_3d = true
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	var font := FontVariation.new()
	font.base_font = ThemeDB.fallback_font
	font.variation_embolden = 0.9
	font.spacing_glyph = 4
	for i in LED_TEXTS.size():
		vp.add_child(_atlas_label(LED_TEXTS[i], Rect2(0, i * 128, 2048, 128), font, 100))
	for k in MAT_TEXTS.size():
		vp.add_child(_atlas_label(MAT_TEXTS[k], Rect2((k % 4) * 512, (6 + k / 4) * 128, 512, 128), font, 72))
	add_child(vp)
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var img := vp.get_texture().get_image()
	vp.queue_free()
	if img == null or img.is_empty():
		return
	img.generate_mipmaps()
	text_atlas = ImageTexture.create_from_image(img)
	_led_mat.set_shader_parameter(&"text_atlas", text_atlas)
	_mat_mat.set_shader_parameter(&"text_atlas", text_atlas)


func _atlas_label(text: String, rect: Rect2, font: Font, size: int) -> Label:
	var l := Label.new()
	l.text = text
	l.position = rect.position
	l.size = rect.size
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.clip_text = true
	var ls := LabelSettings.new()
	ls.font = font
	ls.font_size = size
	ls.font_color = Color.WHITE
	l.label_settings = ls
	return l
