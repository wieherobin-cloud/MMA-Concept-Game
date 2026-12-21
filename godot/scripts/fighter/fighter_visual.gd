class_name FighterVisual
extends Node3D
## Fighter character: Quaternius "Universal Base Characters" male body (CC0) with MMA
## gloves, recoloured fight shorts with a waistband, per-archetype skin / hair / beard and
## a fully procedural, simulation-synchronised animation (FighterAnimator -> FighterRig).
## Contract: setup(def), update_visual(delta, loco_forward, loco_right, anim).
## The model faces +Z at rotation 0 (the parent Fighter node applies yaw).

const BODY_SCENE := "res://assets/characters/Superhero_Male_FullBody.gltf"
const HAIR_DIR := "res://assets/characters/hair/"
const TEX_DIR := "res://assets/characters/textures/"
const SKIN_SHADER := "res://assets/shaders/fighter_skin.gdshader"

## Per archetype look: body texture, hair meshes and skin tint strength.
const LOOKS := {
	&"striker": { tex = "T_Superhero_Male_Light.png", hair = ["Hair_SimpleParted"], tint = 0.85 },
	&"wrestler": { tex = "T_Superhero_Male_Light.png", hair = ["Hair_Buzzed", "Hair_Beard"], tint = 0.45 },
	&"bjj": { tex = "T_Superhero_Male_Light.png", hair = ["Hair_Buzzed"], tint = 0.9 },
}

## Average albedo of the two body textures (for the skin tint towards appearance.skin).
const TEX_AVG := {
	"T_Superhero_Male_Light.png": Color(0.69, 0.47, 0.33),
}

static var _body_mesh_cache: ArrayMesh = null
static var _waist_top := 1.0

var rig := FighterRig.new()
var library := PoseLibrary.new()
var animator := FighterAnimator.new()
var skeleton: Skeleton3D
var model: Node3D
var body_material: ShaderMaterial
var height_scale := 1.0


func setup(def: Dictionary) -> void:
	var app: Dictionary = def.appearance
	var archetype: StringName = StringName(String(def.get("id", &"striker")))
	if not LOOKS.has(archetype):
		archetype = &"striker"
	var look: Dictionary = LOOKS[archetype]
	height_scale = float(app.height)

	model = (load(BODY_SCENE) as PackedScene).instantiate() as Node3D
	model.name = "Model"
	model.scale = Vector3.ONE * height_scale
	add_child(model)
	skeleton = model.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D

	_setup_body(model, app, look)
	for h: String in look.hair:
		_attach_hair(h, app.hair)
	_attach_gloves(app)

	rig.setup(skeleton)
	library.build(rig, archetype, height_scale)
	# Deterministic per-corner phase offset for the idle motion.
	animator.setup(rig, library, height_scale, float(hash(String(def.get("name", ""))) % 97) * 0.37)
	rig.apply(library.stance)


func update_visual(delta: float, loco_forward: float, loco_right: float, anim: CombatAnimState) -> void:
	animator.update(delta, loco_forward, loco_right, anim)
	# Root motion of falls / lying / celebration (body space -> scaled model).
	var r := animator.root_xf
	model.transform = Transform3D(r.basis * height_scale, r.origin * height_scale)


# -----------------------------------------------------------------------------
# Look
# -----------------------------------------------------------------------------

func _setup_body(root: Node, app: Dictionary, look: Dictionary) -> void:
	var body: MeshInstance3D = null
	for mi: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		if mi.name == "SuperHero_Male":
			body = mi
		elif mi.name == "Eyebrows":
			var m := StandardMaterial3D.new()
			m.albedo_texture = load(TEX_DIR + "T_Hair_1_BaseColor.png")
			m.albedo_color = (app.hair as Color).lightened(0.05)
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_DEPTH_PRE_PASS
			m.cull_mode = BaseMaterial3D.CULL_DISABLED
			m.roughness = 0.8
			mi.material_override = m
	if body == null:
		return
	body.mesh = _body_mesh(body.mesh as ArrayMesh, look.tex)
	var mat := ShaderMaterial.new()
	mat.shader = load(SKIN_SHADER)
	mat.set_shader_parameter("albedo_tex", load(TEX_DIR + look.tex))
	mat.set_shader_parameter("normal_tex", load(TEX_DIR + "T_Superhero_Male_Normal.png"))
	mat.set_shader_parameter("rough_tex", load(TEX_DIR + "T_Superhero_Male_Roughness.png"))
	var avg: Color = TEX_AVG[look.tex]
	var skin: Color = app.skin
	var t: float = look.tint
	var tint := Vector3(
		lerpf(1.0, clampf(skin.r / avg.r, 0.4, 1.5), t),
		lerpf(1.0, clampf(skin.g / avg.g, 0.4, 1.5), t),
		lerpf(1.0, clampf(skin.b / avg.b, 0.4, 1.5), t))
	mat.set_shader_parameter("skin_tint", Color(tint.x, tint.y, tint.z))
	mat.set_shader_parameter("shorts_color", app.shorts)
	mat.set_shader_parameter("trim_color", app.shorts_trim)
	mat.set_shader_parameter("waist_top", _waist_top)
	body.material_override = mat
	body_material = mat


## The body mesh with the rest-pose height of every vertex baked into COLOR.r (y / 2) and
## the top of the shorts measured from the texture (shared by all fighters).
static func _body_mesh(src: ArrayMesh, tex_name: String) -> ArrayMesh:
	if _body_mesh_cache != null:
		return _body_mesh_cache
	var arrays := src.surface_get_arrays(0)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var colors := PackedColorArray()
	colors.resize(verts.size())
	for i in verts.size():
		colors[i] = Color(verts[i].y * 0.5, 0.0, 0.0, 1.0)
	arrays[Mesh.ARRAY_COLOR] = colors
	# Top of the shorts: highest grey (shorts) vertex around the waist.
	var img: Image = (load(TEX_DIR + tex_name) as Texture2D).get_image()
	if img != null:
		if img.is_compressed():
			img.decompress()
		var top := 0.0
		var w := img.get_width()
		var h := img.get_height()
		for i in verts.size():
			var y := verts[i].y
			if y < 0.8 or y > 1.2:
				continue
			var uv := uvs[i]
			var c := img.get_pixel(clampi(int(uv.x * w), 0, w - 1), clampi(int(uv.y * h), 0, h - 1))
			var mx := maxf(c.r, maxf(c.g, c.b))
			var sat := (mx - minf(c.r, minf(c.g, c.b))) / maxf(mx, 0.001)
			if sat < 0.08 and mx > 0.4 and y > top:
				top = y
		if top > 0.0:
			_waist_top = top
	var flags := src.surface_get_format(0) & Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, flags)
	_body_mesh_cache = mesh
	return mesh


func _attach_hair(hair_name: String, color: Color) -> void:
	var ps := load(HAIR_DIR + hair_name + ".gltf") as PackedScene
	if ps == null:
		return
	var inst := ps.instantiate()
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = load(TEX_DIR + "T_Hair_1_BaseColor.png")
	mat.normal_enabled = true
	mat.normal_texture = load(TEX_DIR + "T_Hair_1_Normal.png")
	mat.albedo_color = color.lightened(0.08)
	mat.roughness = 0.75
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	for mi: MeshInstance3D in inst.find_children("*", "MeshInstance3D", true, false):
		mi.owner = null
		mi.get_parent().remove_child(mi)
		skeleton.add_child(mi)
		mi.skeleton = NodePath("..")
		mi.material_override = mat
	inst.free()


func _attach_gloves(app: Dictionary) -> void:
	var leather := StandardMaterial3D.new()
	leather.albedo_color = app.gloves
	leather.roughness = 0.42
	leather.clearcoat_enabled = true
	leather.clearcoat = 0.25
	leather.clearcoat_roughness = 0.4
	var strap := StandardMaterial3D.new()
	strap.albedo_color = (app.shorts as Color).darkened(0.15)
	strap.roughness = 0.6
	for s in 2:
		var att := BoneAttachment3D.new()
		att.name = "Glove_L" if s == 0 else "Glove_R"
		att.bone_name = "hand_l" if s == 0 else "hand_r"
		skeleton.add_child(att)
		var mi := MeshInstance3D.new()
		mi.mesh = GloveBuilder.get_mesh(1.0 if s == 0 else -1.0)
		mi.set_surface_override_material(0, leather)
		mi.set_surface_override_material(1, strap)
		att.add_child(mi)
