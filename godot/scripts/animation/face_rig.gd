class_name FaceRig
extends RefCounted
## Face of a fighter (render only): blinks, a grimace on clean hits and in chokes, heavy lids
## while rocked, shut eyes after a KO, and eyes that stay on the opponent while the head moves.
## Drives the two morph targets of the head model ("blink", "pain") and the gaze of the eye
## shader. No gameplay effect.

## Blink: seconds to close and to open again, and the pause between two blinks.
const BLINK_CLOSE := 0.06
const BLINK_OPEN := 0.13
const BLINK_PAUSE := Vector2(2.2, 5.5)
## The grimace already closes the lids this far (share of a full blink).
const PAIN_LIDS := 0.57
## Reach of the eyes in their sockets (radians, sideways and up / down) and how fast they turn.
const GAZE_MAX := Vector2(0.42, 0.30)
const GAZE_RATE := 18.0
## Height of the opponent's face (m at height scale 1).
const FACE_HEIGHT := 1.62

var head: MeshInstance3D
var eyes: ShaderMaterial
var blink := 0.0
var pain := 0.0
var gaze := Vector2.ZERO

var _i_blink := -1
var _i_pain := -1
var _rng := RandomNumberGenerator.new()
var _next := 1.0
var _phase := 10.0
var _shown := Vector2(-1.0, -1.0)


func setup(head_mesh: MeshInstance3D, eye_material: ShaderMaterial, id: int) -> void:
	head = head_mesh
	eyes = eye_material
	_rng.seed = id
	_next = _rng.randf_range(0.4, BLINK_PAUSE.y)
	if head != null:
		_i_blink = head.find_blend_shape_by_name(&"blink")
		_i_pain = head.find_blend_shape_by_name(&"pain")


func update(dt: float, anim: CombatAnimState, rig: FighterRig, model: Transform3D) -> void:
	if head == null or _i_blink < 0 or _i_pain < 0:
		return
	# Blinking.
	_next -= dt
	_phase += dt
	if _next <= 0.0:
		_next = _rng.randf_range(BLINK_PAUSE.x, BLINK_PAUSE.y)
		_phase = 0.0
	var lid := 0.0
	if _phase < BLINK_CLOSE:
		lid = _phase / BLINK_CLOSE
	elif _phase < BLINK_CLOSE + BLINK_OPEN:
		lid = 1.0 - (_phase - BLINK_CLOSE) / BLINK_OPEN
	var hurt := 0.0
	var speed := 14.0
	if anim != null:
		hurt = maxf(_hit(anim), maxf(0.75 * anim.stun, maxf(0.6 * anim.body_hurt, 0.9 * anim.choke)))
		hurt = maxf(hurt, 0.3 * anim.ground_hurt)
		if anim.hit_zone != &"" and anim.hit_zone != &"legs" and anim.hit_age < 0.12:
			lid = 1.0
		if anim.strike != &"":
			hurt = maxf(hurt, 0.28)
		lid = maxf(lid, 0.42 * anim.rocked)
		if anim.down_state == &"falling" or anim.down_state == &"down":
			lid = maxf(lid, 0.3)
		if anim.ko:
			# Out cold: shut while he falls and lies; they open again when he comes round.
			var out := anim.down_state != &"down" or anim.down_time < DownPoses.COME_AT
			lid = maxf(lid, 1.0 if out else 0.45)
			hurt = minf(hurt, 0.15)
			speed = 9.0
		elif anim.tapped:
			lid = maxf(lid, 0.8)
	pain = lerpf(pain, hurt, 1.0 - exp(-(26.0 if hurt > pain else 5.0) * dt))
	# A blink is fast by itself; everything else eases.
	blink = maxf(lid, lerpf(blink, lid, 1.0 - exp(-speed * dt))) if lid < blink else lerpf(blink, lid, 1.0 - exp(-45.0 * dt))
	show_expression(blink, pain)
	_look(dt, anim, rig, model)


## Puts an expression on the face (0..1 each).
func show_expression(lid: float, grimace: float) -> void:
	var show_blink := clampf(lid, 0.0, 1.0 - PAIN_LIDS * grimace)
	var fresh := absf(show_blink - _shown.x) > 0.004 or absf(grimace - _shown.y) > 0.004
	if fresh and eyes != null:
		eyes.set_shader_parameter("shut", clampf(show_blink + PAIN_LIDS * grimace, 0.0, 1.0))
	if absf(show_blink - _shown.x) > 0.004:
		head.set_blend_shape_value(_i_blink, show_blink)
		_shown.x = show_blink
	if absf(grimace - _shown.y) > 0.004:
		head.set_blend_shape_value(_i_pain, grimace)
		_shown.y = grimace


## 0..1 pain from the last clean hit: snaps in, fades over half a second or more.
static func _hit(anim: CombatAnimState) -> float:
	if anim.hit_zone == &"" or anim.hit_blocked:
		return 0.0
	var hold := 0.18 + 0.35 * anim.hit_strength
	return clampf(0.45 + 0.75 * anim.hit_strength, 0.0, 1.0) * (1.0 - smoothstep(hold, hold + 0.5, anim.hit_age))


## Turns the eyes to the opponent's face (straight ahead without an opponent).
func _look(dt: float, anim: CombatAnimState, rig: FighterRig, model: Transform3D) -> void:
	if eyes == null:
		return
	var want := Vector2.ZERO
	if anim != null and not anim.ko:
		var pose := rig.skeleton.get_bone_global_pose(rig.b_head)
		var dir := Vector3(0.0, 0.0, 1.0)
		if anim.opp_valid and anim.grapple == &"":
			var at := model.affine_inverse() * (anim.opp_pos + Vector3(0.0, FACE_HEIGHT * anim.opp_height, 0.0))
			if at.distance_squared_to(pose.origin) > 0.04:
				dir = (at - pose.origin).normalized()
		# Direction in the frame of the head (x = own left, y up, z ahead).
		var d := (pose.basis.orthonormalized() * rig.rest_g[rig.b_head].basis.inverse()).inverse() * dir
		if d.z > 0.1:
			want = Vector2(atan2(d.x, d.z), asin(clampf(d.y, -1.0, 1.0))).clamp(-GAZE_MAX, GAZE_MAX)
	gaze = gaze.lerp(want, 1.0 - exp(-GAZE_RATE * dt))
	eyes.set_shader_parameter("gaze", gaze)
