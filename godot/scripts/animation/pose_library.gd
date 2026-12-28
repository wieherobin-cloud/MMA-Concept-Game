class_name PoseLibrary
extends RefCounted
## Stance and guard of one fighter (stance style + height) and his strikes (StrikePoses). Built
## once in setup (allocations are fine here), evaluated every frame by FighterAnimator.

## Archetype stance parameters (port of the prototype's STANCE_STYLES).
## blade = pelvis yaw (negative = bladed, lead hip forward), chest = extra spine yaw,
## length = foot spacing front to back, weight = pelvis forward over the feet (+ = on the lead
## leg), chin = head pitched down (looking through the brows), shrug = shoulders raised to
## the chin, reach = lead glove distance out in front of the face.
const STYLES := {
	# Long bladed stance, light and bouncy, weight a touch on the rear leg (ready to kick /
	# check), high tight guard, chin down behind the lead shoulder. `heels` = heel lift of the
	# bounce (on the balls of the feet), `jitter` = tempo drift of the bounce (rhythm).
	&"striker": { crouch = 0.03, lean = 0.04, bounce = 0.022, bounce_hz = 2.1, heels = 1.0, jitter = 0.35, guard = 0.02, width = 1.0,
			blade = -0.56, chest = -0.14, length = 1.08, weight = -0.025, chin = 0.24, shrug = 0.16, reach = 0.0 },
	# Low level-change-ready crouch, hips back, chest over the knees, hands low and forward
	# to hand-fight, weight on the lead leg.
	&"wrestler": { crouch = 0.08, lean = 0.24, bounce = 0.006, bounce_hz = 1.2, heels = 0.0, jitter = 1.6, guard = -0.09, width = 1.25,
			blade = -0.42, chest = -0.06, length = 1.0, weight = 0.02, chin = 0.3, shrug = 0.12, reach = 0.05 },
	# Square-ish, medium crouch, weight centred, open hands out front for grips.
	&"bjj": { crouch = 0.045, lean = 0.12, bounce = 0.01, bounce_hz = 1.5, heels = 0.35, jitter = 1.2, guard = -0.05, width = 1.15,
			blade = -0.32, chest = -0.04, length = 0.9, weight = 0.0, chin = 0.22, shrug = 0.1, reach = 0.04 },
}

## Rest ankle height of the model (foot bone origin above the sole).
const ANKLE_Y := 0.0865

var style: Dictionary
var height := 1.0
var rig: FighterRig
var stance := FighterPose.new()
var block := FighterPose.new()
var strikes := {}  # StringName -> StrikePoses.Keys


func build(r: FighterRig, style_id: StringName, height_scale: float) -> void:
	rig = r
	style = STYLES.get(style_id, STYLES[&"striker"])
	height = height_scale
	_build_stance(stance)
	_build_block()
	var poses := StrikePoses.new()
	poses.setup(self)
	for id: StringName in StrikeData.STRIKE_IDS:
		strikes[id] = poses.build(id)


## Fighter-local sim point -> model space.
func to_model(p: Vector3) -> Vector3:
	return Vector3(p.x / height, p.y, p.z / height)


func _build_stance(t: FighterPose) -> void:
	var crouch: float = style.crouch
	var lean: float = style.lean
	var g: float = style.guard
	var w: float = style.width
	var ln: float = style.length
	var v := t.v
	# Pelvis between the feet (weight), sitting into soft knees; lead hip forward (bladed).
	v[FighterPose.HIP_POS] = Vector3(-0.01, 0.9 - crouch, -0.03 + float(style.weight) - lean * 0.08)
	v[FighterPose.HIP_ROT] = Vector3(0.06 + lean * 0.3, float(style.blade), 0.0)
	v[FighterPose.SPINE_ROT] = Vector3(0.12 + lean * 0.6, float(style.chest), 0.0)
	# Chin down (looking through the brows), shoulders up around the jaw.
	v[FighterPose.NECK_ROT] = Vector3(float(style.chin), 0.0, 0.0)
	v[FighterPose.CLAV_L] = Vector3(0.14, float(style.shrug), 0)
	v[FighterPose.CLAV_R] = Vector3(0.12, float(style.shrug) * 0.9, 0)
	# Elbows down and in over the ribs (not flared), soft wrists.
	v[FighterPose.ELBOW_L] = Vector3(0.3, -1.0, -0.15)
	v[FighterPose.ELBOW_R] = Vector3(-0.25, -1.0, -0.05)
	v[FighterPose.WRIST_L] = Vector3(-0.15, 0.0, 0.0)
	v[FighterPose.WRIST_R] = Vector3(0.15, 0.0, 0.0)
	# Feet: lead toes slightly in, rear foot angled out ~45 deg on the ball (heel light).
	v[FighterPose.FOOT_L] = Vector3(0.13 * w, ANKLE_Y, (0.24 + crouch * 0.6) * ln)
	v[FighterPose.FOOT_R] = Vector3(-0.16 * w, ANKLE_Y + 0.035, (-0.25 - crouch * 0.6) * ln)
	v[FighterPose.FOOT_L_ROT] = Vector3(0.0, -0.25, 0.0)
	v[FighterPose.FOOT_R_ROT] = Vector3(0.3, -0.75, 0.0)
	# Knees track over the toes: lead knee slightly in, rear knee in towards the lead.
	v[FighterPose.KNEE_L] = Vector3(0.05, 0.0, 1.0)
	v[FighterPose.KNEE_R] = Vector3(-0.35, 0.0, 1.0)
	v[FighterPose.TOES] = Vector3(0.0, -0.3, 0.0)
	v[FighterPose.MISC] = Vector3(0.9, 0.0, 0.0)
	t.v = v
	# Hands relative to the head: lead fist forward at cheek height, rear fist at the jaw.
	var head := rig.fk_head(t)
	var r: float = style.reach
	v[FighterPose.HAND_L] = head + Vector3(0.11, -0.19 + g, 0.3 - g * 0.6 + r)
	v[FighterPose.HAND_R] = head + Vector3(-0.09, -0.17 + g, 0.17 - g * 0.6 + r * 0.5)
	t.v = v


func _put(p: FighterPose, ch: int, val: Vector3) -> void:
	p.v[ch] = val


func _add(p: FighterPose, ch: int, val: Vector3) -> void:
	p.v[ch] = p.v[ch] + val


func _build_block() -> void:
	var p := block
	p.assign(stance)
	_add(p, FighterPose.HIP_POS, Vector3(0.0, -0.05, 0.0))
	_add(p, FighterPose.HIP_ROT, Vector3(0.0, 0.12, 0.0))
	_add(p, FighterPose.SPINE_ROT, Vector3(0.12, 0.05, 0.0))
	_put(p, FighterPose.NECK_ROT, Vector3(0.3, 0.0, 0.0))
	_put(p, FighterPose.CLAV_L, Vector3(0.2, 0.2, 0))
	_put(p, FighterPose.CLAV_R, Vector3(0.2, 0.2, 0))
	var head := rig.fk_head(p)
	_put(p, FighterPose.HAND_L, head + Vector3(0.075, 0.0, 0.14))
	_put(p, FighterPose.HAND_R, head + Vector3(-0.075, -0.01, 0.13))
	_put(p, FighterPose.ELBOW_L, Vector3(0.2, -1.0, 0.25))
	_put(p, FighterPose.ELBOW_R, Vector3(-0.2, -1.0, 0.25))
	_put(p, FighterPose.WRIST_L, Vector3(0.6, 0.0, 0.0))
	_put(p, FighterPose.WRIST_R, Vector3(-0.6, 0.0, 0.0))
