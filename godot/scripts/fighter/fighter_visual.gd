class_name FighterVisual
extends Node3D
## Fighter character: one own model per archetype (sculpted, painted and rigged by
## tools/sculpt: body, head, eyes, hair, fight shorts, MMA gloves) on the shared 65-bone
## skeleton, with a fully procedural, simulation-synchronised animation
## (FighterAnimator -> FighterRig) and a face (FaceRig).
## Contract: setup(def), update_visual(delta, loco_forward, loco_right, anim).
## The model faces +Z at rotation 0 (the parent Fighter node applies yaw).

const CHAR_DIR := "res://assets/characters/"
const SHADER_DIR := "res://assets/shaders/"
const ARCHETYPES: Array[StringName] = [&"striker", &"wrestler", &"bjj"]

## Colour of the eyes per archetype.
const IRIS := {
	&"striker": Color(0.30, 0.17, 0.08),
	&"wrestler": Color(0.20, 0.30, 0.38),
	&"bjj": Color(0.20, 0.11, 0.05),
}
## Tiles of the pore detail across the body and head sheets.
const PORES := { "body": Vector2(26.0, 26.0), "head": Vector2(12.0, 6.0) }
## Marks of the fight: first region (FightMarks.Region) on the sheets of each skin part, how far a
## full bruise swells in the regions of the head (m: eyes, nose and mouth, then cheeks and jaw),
## and the smallest change that is sent to the shader.
const MARKS := { "head": FightMarks.Region.EYE_L, "body": FightMarks.Region.RIBS_L }
const SWELL_A := Vector4(0.0042, 0.0042, 0.0014, 0.0028)
const SWELL_B := Vector4(0.0028, 0.0028, 0.0020, 0.0020)
const MARK_STEP := 0.01

## Ground strikes thrown with the fist (the elbow and the knee leave the hands open).
const FIST_ACTIONS: Array[StringName] = [&"g_punch", &"g_body", &"g_up_punch", &"short_punch"]

var rig := FighterRig.new()
var library := PoseLibrary.new()
var animator := FighterAnimator.new()
var face := FaceRig.new()
var skeleton: Skeleton3D
var model: Node3D
var height_scale := 1.0

## Left and right hand models: closed fists and open, gripping hands (one of them shows).
var _fists: Array[MeshInstance3D] = [null, null]
var _grips: Array[MeshInstance3D] = [null, null]
var _open := false
## Skin materials in the order of MARKS, and the marks and the sweat they show.
var _skin: Array[ShaderMaterial] = []
var _shown_red := PackedFloat32Array()
var _shown_bruise := PackedFloat32Array()
var _shown_sweat := -1.0


static func scene_path(archetype: StringName) -> String:
	return "%s%s/%s.glb" % [CHAR_DIR, archetype, archetype]


## `corner` &"red" / &"blue" colours the shorts and glove straps; without one they stay as painted.
func setup(def: Dictionary, corner: StringName = &"") -> void:
	var app: Dictionary = def.appearance
	var archetype: StringName = StringName(String(def.get("id", &"striker")))
	if not ARCHETYPES.has(archetype):
		archetype = &"striker"
	height_scale = float(app.height)

	model = (load(scene_path(archetype)) as PackedScene).instantiate() as Node3D
	model.name = "Model"
	model.scale = Vector3.ONE * height_scale
	add_child(model)
	skeleton = model.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D

	var materials := _materials(archetype, app)
	for part: String in MARKS:
		_skin.append(materials[part.capitalize()])
	_shown_red.resize(FightMarks.REGIONS)
	_shown_bruise.resize(FightMarks.REGIONS)
	_dress(materials["Gear"], archetype, corner, bool(def.get("second_look", false)))
	for mi: MeshInstance3D in skeleton.find_children("*", "MeshInstance3D", true, false):
		for s in mi.mesh.get_surface_count():
			mi.set_surface_override_material(s, materials[mi.mesh.surface_get_material(s).resource_name])
	for s in 2:
		var side := "L" if s == 0 else "R"
		_fists[s] = skeleton.get_node("Fist" + side) as MeshInstance3D
		_grips[s] = skeleton.get_node("Grip" + side) as MeshInstance3D
		_grips[s].visible = false

	rig.setup(skeleton)
	library.build(rig, archetype, height_scale)
	# Deterministic per-corner phase offset for the idle motion.
	var id := hash(String(def.get("name", "")))
	animator.setup(rig, library, height_scale, float(id % 97) * 0.37)
	face.setup(skeleton.get_node("Face") as MeshInstance3D, materials["Eyes"], id)
	rig.apply(library.stance)


func update_visual(delta: float, loco_forward: float, loco_right: float, anim: CombatAnimState) -> void:
	animator.update(delta, loco_forward, loco_right, anim)
	# Root motion of falls / lying / celebration (body space -> scaled model).
	var r := animator.root_xf
	model.transform = Transform3D(r.basis * height_scale, r.origin * height_scale)
	face.update(delta, anim, rig, model.transform)
	var open := _hands_open(anim)
	if open != _open:
		_open = open
		for s in 2:
			_fists[s].visible = not open
			_grips[s].visible = open


## Puts the marks of the fight on the skin; materials are only touched when something changed.
func show_marks(marks: FightMarks) -> void:
	if absf(marks.sweat - _shown_sweat) > MARK_STEP:
		_shown_sweat = marks.sweat
		for m in _skin:
			m.set_shader_parameter("sweat", _shown_sweat)
	for p in _skin.size():
		var first := p * 8
		var changed := false
		for r in range(first, first + 8):
			var red := marks.red(r)
			var bruise := marks.bruise(r)
			if absf(red - _shown_red[r]) > MARK_STEP or absf(bruise - _shown_bruise[r]) > MARK_STEP \
					or (red == 0.0 and _shown_red[r] > 0.0):
				_shown_red[r] = red
				_shown_bruise[r] = bruise
				changed = true
		if changed:
			_send_marks(_skin[p], first)


func _send_marks(m: ShaderMaterial, first: int) -> void:
	var any := false
	var swells := false
	for r in range(first, first + 8):
		any = any or _shown_red[r] > 0.0
		swells = swells or (first == MARKS["head"] and _shown_bruise[r] > 0.0)
	m.set_shader_parameter("marked", any)
	m.set_shader_parameter("swells", swells)
	m.set_shader_parameter("red_a", _four(_shown_red, first))
	m.set_shader_parameter("red_b", _four(_shown_red, first + 4))
	m.set_shader_parameter("bruise_a", _four(_shown_bruise, first))
	m.set_shader_parameter("bruise_b", _four(_shown_bruise, first + 4))


static func _four(v: PackedFloat32Array, i: int) -> Vector4:
	return Vector4(v[i], v[i + 1], v[i + 2], v[i + 3])


## Open hands while grappling, on the mat and out cold; fists for everything else.
static func _hands_open(anim: CombatAnimState) -> bool:
	if anim == null or anim.strike != &"" or anim.celebrate > 0.0:
		return false
	if anim.down_state != &"":
		return true
	return anim.grapple != &"" and not FIST_ACTIONS.has(anim.grapple_action) \
			and not (anim.grapple == &"takedown" and anim.grapple_punch)


# -----------------------------------------------------------------------------
# Look
# -----------------------------------------------------------------------------

## Shader materials by the material names of the model.
static func _materials(archetype: StringName, app: Dictionary) -> Dictionary:
	var out := {}
	for part: String in ["body", "head", "gear"]:
		var m := _shader_material("gear" if part == "gear" else "skin")
		for kind: String in ["albedo", "normal", "orm"]:
			m.set_shader_parameter(kind + "_tex", load("%s%s/%s_%s_%s.webp" % [CHAR_DIR, archetype, archetype, part, kind]))
		if PORES.has(part):
			m.set_shader_parameter("detail_tex", load(CHAR_DIR + "skin_detail.webp"))
			m.set_shader_parameter("detail_scale", PORES[part])
			for sheet: String in ["a", "b"]:
				m.set_shader_parameter("marks_%s_tex" % sheet, load("%s%s/%s_%s_marks_%s.png" % [CHAR_DIR, archetype, archetype, part, sheet]))
			if part == "head":
				for sheet: String in ["a", "b"]:
					m.set_shader_parameter("swell_%s_tex" % sheet, load("%s%s/%s_head_swell_%s.png" % [CHAR_DIR, archetype, archetype, sheet]))
				m.set_shader_parameter("swell_a", SWELL_A)
				m.set_shader_parameter("swell_b", SWELL_B)
		out[part.capitalize()] = m
	out["Eyes"] = _shader_material("eye")
	out["Eyes"].set_shader_parameter("iris_color", IRIS[archetype])
	out["Hair"] = _shader_material("hair")
	out["Hair"].set_shader_parameter("hair_color", app.hair)
	return out


## Main colour of the painted shorts and glove straps (linear, as in paintgear.mjs).
const PAINT := {
	&"striker": Vector3(0.46, 0.012, 0.022), &"wrestler": Vector3(0.010, 0.055, 0.42), &"bjj": Vector3(0.010, 0.19, 0.060),
}
const CORNER_COLOR := {&"red": Vector3(0.46, 0.012, 0.022), &"blue": Vector3(0.010, 0.055, 0.42)}


## Shorts and glove straps in the colour of the corner; `second` = the second outfit.
static func _dress(gear: ShaderMaterial, archetype: StringName, corner: StringName, second: bool) -> void:
	if not CORNER_COLOR.has(corner):
		return
	gear.set_shader_parameter("paint_color", PAINT[archetype])
	gear.set_shader_parameter("corner_color", CORNER_COLOR[corner])
	gear.set_shader_parameter("recolor", 1.0)
	gear.set_shader_parameter("second", 1.0 if second else 0.0)


static func _shader_material(shader: String) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load(SHADER_DIR + shader + ".gdshader")
	return m
