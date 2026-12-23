class_name HurtVolumeView
extends Node3D
## Debug view of the simulation hurt volumes (F4 in the game, `--hitboxes` to start with it on):
## translucent capsules of every fighter's HurtVolumes, rebuilt each frame from the CURRENT
## simulation state through HurtProxy exactly as CombatSystem builds them for the hit test.
## Red = head / neck, orange = chest / abdomen, yellow = thighs / shins (damage volumes),
## blue = arms (no damage volumes: blocking is guard + arc; only the cosmetic arm contact).
## Read-only: never writes simulation state. Shown at the sim step (no render interpolation).
##
## Use: `var v := HurtVolumeView.new(); add_child(v); v.fighters = [red, blue]`.

const KEY := KEY_F4
const SEGS: Array[Vector2i] = [
	Vector2i(HurtProxy.P_HEAD_A, HurtProxy.P_HEAD_B), Vector2i(HurtProxy.P_NECK_A, HurtProxy.P_NECK_B),
	Vector2i(HurtProxy.P_CHEST_L, HurtProxy.P_CHEST_R), Vector2i(HurtProxy.P_ABD_A, HurtProxy.P_ABD_B),
	Vector2i(HurtProxy.P_HIP_L, HurtProxy.P_KNEE_L), Vector2i(HurtProxy.P_KNEE_L, HurtProxy.P_ANKLE_L),
	Vector2i(HurtProxy.P_HIP_R, HurtProxy.P_KNEE_R), Vector2i(HurtProxy.P_KNEE_R, HurtProxy.P_ANKLE_R),
	Vector2i(HurtProxy.P_SH_L, HurtProxy.P_EL_L), Vector2i(HurtProxy.P_EL_L, HurtProxy.P_FIST_L),
	Vector2i(HurtProxy.P_SH_R, HurtProxy.P_EL_R), Vector2i(HurtProxy.P_EL_R, HurtProxy.P_FIST_R),
]
const RADII: Array[float] = [HitDetection.HEAD_R, HitDetection.NECK_R, HitDetection.CHEST_R,
	HitDetection.ABDOMEN_R, HitDetection.THIGH_R, HitDetection.SHIN_R, HitDetection.THIGH_R,
	HitDetection.SHIN_R, HitDetection.UPPER_ARM_R, HitDetection.FOREARM_R, HitDetection.UPPER_ARM_R,
	HitDetection.FOREARM_R]
const COLORS: Array[Color] = [Color(1, 0.15, 0.15), Color(1, 0.15, 0.15), Color(1, 0.55, 0.1),
	Color(1, 0.55, 0.1), Color(1, 0.9, 0.1), Color(1, 0.9, 0.1), Color(1, 0.9, 0.1), Color(1, 0.9, 0.1),
	Color(0.2, 0.5, 1), Color(0.2, 0.5, 1), Color(0.2, 0.5, 1), Color(0.2, 0.5, 1)]

## Fighters to show (Fighter nodes; [red, blue]).
var fighters: Array = []
var _vol := HurtVolumes.new()
var _mi: Array[MeshInstance3D] = []
var _caps: Array[CapsuleMesh] = []


func _ready() -> void:
	visible = "--hitboxes" in OS.get_cmdline_user_args()
	var mats: Array[StandardMaterial3D] = []
	for c in COLORS:
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.albedo_color = Color(c, 0.38)
		m.no_depth_test = true
		m.render_priority = 10
		mats.append(m)
	for f in 2:
		for i in SEGS.size():
			var cap := CapsuleMesh.new()
			cap.radial_segments = 16
			cap.rings = 4
			var mi := MeshInstance3D.new()
			mi.mesh = cap
			mi.material_override = mats[i]
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(mi)
			_mi.append(mi)
			_caps.append(cap)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.is_echo() and (event as InputEventKey).keycode == KEY:
		visible = not visible


func _process(_delta: float) -> void:
	if not visible:
		return
	for f in 2:
		var ok := f < fighters.size() and is_instance_valid(fighters[f])
		if ok:
			_vol.update_combatant(fighters[f], fighters[1 - f] if fighters.size() > 1 else null)
		for i in SEGS.size():
			var mi := _mi[f * SEGS.size() + i]
			mi.visible = ok
			if ok:
				_place(mi, _caps[f * SEGS.size() + i], _vol.p[SEGS[i].x], _vol.p[SEGS[i].y],
						RADII[i] * _vol.scale)


static func _place(mi: MeshInstance3D, cap: CapsuleMesh, a: Vector3, b: Vector3, r: float) -> void:
	var ab := b - a
	var l := ab.length()
	cap.radius = r
	cap.height = l + 2.0 * r
	var y := ab / l if l > 1e-5 else Vector3.UP
	var x := y.cross(Vector3.FORWARD if absf(y.z) < 0.9 else Vector3.RIGHT).normalized()
	var z := x.cross(y)
	mi.global_transform = Transform3D(Basis(x, y, z), (a + b) * 0.5)
