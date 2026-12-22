class_name PoseLibrary
extends RefCounted
## Key poses of one fighter (stance style + height): orthodox guard stance, high-guard block
## and per strike: wind-up / chamber, full extension (head level and body level) and an
## optional re-chamber. Built once in setup (allocations are fine here), evaluated every
## frame by FighterAnimator.
##
## Extension poses put the fist / ankle EXACTLY on the strike's hit path end point
## (StrikeData `to`, y += body_drop for body-level punches) converted to model space
## (y unchanged, x/z divided by the height scale because the model is uniformly scaled).
## A reach assist moves the pelvis (and steps the feet) towards the target until the
## shoulder / hip is within the limb's reach, so the IK always lands on the target.

## Archetype stance parameters (port of the prototype's STANCE_STYLES).
const STYLES := {
	# Light, bouncy, tall but soft-kneed, high tight guard.
	&"striker": { crouch = 0.022, lean = 0.0, bounce = 0.022, bounce_hz = 2.1, guard = 0.02, width = 1.0 },
	# Low level-change-ready crouch, hands low and forward to hand-fight.
	&"wrestler": { crouch = 0.07, lean = 0.22, bounce = 0.006, bounce_hz = 1.2, guard = -0.09, width = 1.25 },
	# Square-ish, medium crouch, open hands for grips.
	&"bjj": { crouch = 0.035, lean = 0.1, bounce = 0.01, bounce_hz = 1.5, guard = -0.05, width = 1.1 },
}

## Rest ankle height of the model (foot bone origin above the sole).
const ANKLE_Y := 0.0865

class StrikeKeys:
	extends RefCounted
	var windup := FighterPose.new()
	var extend := FighterPose.new()
	var extend_body: FighterPose = null
	var retract: FighterPose = null
	## Hand / foot path bulge between wind-up and extension (model space, hooks/kicks).
	var arc := Vector3.ZERO
	## Model-space targets (for tests).
	var target := Vector3.ZERO
	var target_body := Vector3.ZERO
	var side := 0
	var is_kick := false

var style: Dictionary
var height := 1.0
var rig: FighterRig
var stance := FighterPose.new()
var block := FighterPose.new()
var strikes := {}  # StringName -> StrikeKeys


func build(r: FighterRig, style_id: StringName, height_scale: float) -> void:
	rig = r
	style = STYLES.get(style_id, STYLES[&"striker"])
	height = height_scale
	_build_stance(stance)
	_build_block()
	for id: StringName in StrikeData.STRIKE_IDS:
		strikes[id] = _build_strike(id)


## Fighter-local sim point -> model space.
func to_model(p: Vector3) -> Vector3:
	return Vector3(p.x / height, p.y, p.z / height)


func _build_stance(t: FighterPose) -> void:
	var crouch: float = style.crouch
	var lean: float = style.lean
	var g: float = style.guard
	var w: float = style.width
	var v := t.v
	v[FighterPose.HIP_POS] = Vector3(-0.01, 0.9 - crouch, -0.03)
	v[FighterPose.HIP_ROT] = Vector3(0.05 + lean * 0.3, -0.5, 0.0)
	v[FighterPose.SPINE_ROT] = Vector3(0.1 + lean * 0.6, -0.12, 0.0)
	v[FighterPose.NECK_ROT] = Vector3(0.1, 0.0, 0.0)
	v[FighterPose.CLAV_L] = Vector3(0.12, 0.08, 0)
	v[FighterPose.CLAV_R] = Vector3(0.1, 0.08, 0)
	v[FighterPose.ELBOW_L] = Vector3(0.35, -1.0, -0.2)
	v[FighterPose.ELBOW_R] = Vector3(-0.3, -1.0, -0.1)
	v[FighterPose.WRIST_L] = Vector3(0.0, 0.0, 0.0)
	v[FighterPose.WRIST_R] = Vector3(0.0, 0.0, 0.0)
	v[FighterPose.FOOT_L] = Vector3(0.13 * w, ANKLE_Y, 0.24 + crouch * 0.6)
	v[FighterPose.FOOT_R] = Vector3(-0.16 * w, ANKLE_Y + 0.035, -0.25 - crouch * 0.6)
	v[FighterPose.FOOT_L_ROT] = Vector3(0.0, -0.25, 0.0)
	v[FighterPose.FOOT_R_ROT] = Vector3(0.3, -0.75, 0.0)
	v[FighterPose.KNEE_L] = Vector3(0.15, 0.0, 1.0)
	v[FighterPose.KNEE_R] = Vector3(-0.45, 0.0, 1.0)
	v[FighterPose.TOES] = Vector3(0.0, -0.3, 0.0)
	v[FighterPose.MISC] = Vector3(0.9, 0.0, 0.0)
	t.v = v
	# Hands relative to the head: lead fist forward at cheek height, rear fist at the chin.
	var head := rig.fk_head(t)
	v[FighterPose.HAND_L] = head + Vector3(0.11, -0.19 + g, 0.3 - g * 0.6)
	v[FighterPose.HAND_R] = head + Vector3(-0.1, -0.17 + g, 0.19 - g * 0.6)
	t.v = v


func _put(p: FighterPose, ch: int, val: Vector3) -> void:
	p.v[ch] = val


func _add(p: FighterPose, ch: int, val: Vector3) -> void:
	p.v[ch] = p.v[ch] + val


func _val(p: FighterPose, ch: int) -> Vector3:
	return p.v[ch]


## Moves the pelvis (and steps the feet) until `point` (shoulder / hip of `side`) is at
## `ratio` x reach from `target`. Returns the applied shift.
func _reach_assist(p: FighterPose, target: Vector3, side: int, kick: bool, ratio: float,
		lead_step: float, rear_step: float) -> Vector3:
	var total := Vector3.ZERO
	for _i in 4:
		var root := rig.fk_hip(p, side) if kick else rig.fk_shoulder(p, side)
		var reach := (rig.max_leg_reach(side) if kick else rig.max_arm_reach(side)) * ratio
		var d := target - root
		var dist := d.length()
		if dist <= reach + 0.002:
			break
		var shift := d / dist * (dist - reach)
		if kick:
			shift.y = clampf(shift.y, -0.05, 0.08)
		else:
			shift.y = clampf(shift.y, -0.15, 0.03)
		_add(p, FighterPose.HIP_POS, shift)
		total += shift
	var step := Vector3(total.x, 0.0, total.z)
	_add(p, FighterPose.FOOT_L, step * lead_step)
	_add(p, FighterPose.FOOT_R, step * rear_step)
	return total


## Keeps a guard hand at the chin for the given pose.
func _guard_hand(p: FighterPose, side: int, fwd := 0.16) -> void:
	var head := rig.fk_head(p)
	var x := 0.08 if side == 0 else -0.08
	_put(p, FighterPose.HAND_L + side, head + Vector3(x, -0.15, fwd))
	_put(p, FighterPose.ELBOW_L + side, Vector3(0.25 if side == 0 else -0.25, -1.0, -0.1))


# -----------------------------------------------------------------------------
# Strikes
# -----------------------------------------------------------------------------

func _build_strike(id: StringName) -> StrikeKeys:
	var def: Dictionary = StrikeData.STRIKES[id]
	var k := StrikeKeys.new()
	k.is_kick = def.kind == &"kick"
	k.side = 0 if (def.limb == &"hand_l" or def.limb == &"foot_l") else 1
	k.target = to_model(def.to)
	if k.is_kick:
		_build_kick(id, k)
		return k
	k.windup.assign(_punch_windup(id, k))
	k.extend = FighterPose.new()
	_build_punch(id, k, false, k.extend)
	if def.can_target_body:
		k.target_body = to_model(def.to + Vector3(0, float(def.body_drop), 0))
		k.extend_body = FighterPose.new()
		_build_punch(id, k, true, k.extend_body)
	match def.path:
		&"hook":
			k.arc = Vector3(0.16 if k.side == 0 else -0.16, 0.04, 0.06)
		&"uppercut":
			k.arc = Vector3(0.0, -0.1, 0.02)
		_:
			k.arc = Vector3.ZERO
	return k


func _build_punch(id: StringName, k: StrikeKeys, body: bool, p: FighterPose) -> void:
	p.assign(stance)
	var dip := -0.1 if body else 0.0
	var lean := 0.25 if body else 0.0
	var ratio := 0.97
	var lead_step := 0.8
	var rear_step := 0.35
	var off := 1 - k.side
	match id:
		&"jab":
			_add(p, FighterPose.HIP_ROT, Vector3(0.03, -0.25, 0.0))
			_add(p, FighterPose.SPINE_ROT, Vector3(0.1 + lean, -0.25, 0.04))
			_add(p, FighterPose.HIP_POS, Vector3(0.0, -0.02 + dip, 0.06))
			_put(p, FighterPose.CLAV_L, Vector3(0.4, 0.2, 0))
			_put(p, FighterPose.ELBOW_L, Vector3(0.6, -1.0, -0.2))
			_put(p, FighterPose.WRIST_L, Vector3(-1.2, 0.0, 0.0))
		&"cross":
			_add(p, FighterPose.HIP_ROT, Vector3(0.04, 0.75, 0.0))
			_add(p, FighterPose.SPINE_ROT, Vector3(0.12 + lean, 0.45, -0.05))
			_add(p, FighterPose.HIP_POS, Vector3(0.0, -0.03 + dip, 0.08))
			_put(p, FighterPose.CLAV_R, Vector3(0.4, 0.2, 0))
			_put(p, FighterPose.ELBOW_R, Vector3(-0.6, -1.0, -0.2))
			_put(p, FighterPose.WRIST_R, Vector3(1.2, 0.0, 0.0))
			_put(p, FighterPose.FOOT_R_ROT, Vector3(0.55, -0.15, 0.0))
			_add(p, FighterPose.FOOT_R, Vector3(0.0, 0.04, 0.0))
			_put(p, FighterPose.TOES, Vector3(0.0, -0.5, 0.0))
			_put(p, FighterPose.KNEE_R, Vector3(0.3, 0.0, 1.0))
			lead_step = 0.5
			rear_step = 0.6
		&"lead_hook":
			_add(p, FighterPose.HIP_ROT, Vector3(0.0, -0.35, 0.0))
			_add(p, FighterPose.SPINE_ROT, Vector3(0.05 + lean, -0.35, 0.05 if not body else 0.18))
			_add(p, FighterPose.HIP_POS, Vector3(0.0, -0.04 + dip, 0.03))
			_put(p, FighterPose.CLAV_L, Vector3(0.25, 0.25, 0))
			_put(p, FighterPose.ELBOW_L, Vector3(1.0, 0.15, -0.3))
			_put(p, FighterPose.WRIST_L, Vector3(-0.2, 0.0, 0.0))
			_put(p, FighterPose.FOOT_L_ROT, Vector3(0.2, -0.75, 0.0))
			_put(p, FighterPose.KNEE_L, Vector3(-0.3, 0.0, 1.0))
			ratio = 0.72
		&"rear_hook":
			_add(p, FighterPose.HIP_ROT, Vector3(0.0, 0.8, 0.0))
			_add(p, FighterPose.SPINE_ROT, Vector3(0.08 + lean, 0.5, -0.04 if not body else -0.15))
			_add(p, FighterPose.HIP_POS, Vector3(0.0, -0.04 + dip, 0.06))
			_put(p, FighterPose.CLAV_R, Vector3(0.25, 0.25, 0))
			_put(p, FighterPose.ELBOW_R, Vector3(-1.0, 0.15, -0.3))
			_put(p, FighterPose.WRIST_R, Vector3(0.2, 0.0, 0.0))
			_put(p, FighterPose.FOOT_R_ROT, Vector3(0.6, -0.1, 0.0))
			_add(p, FighterPose.FOOT_R, Vector3(0.0, 0.04, 0.0))
			_put(p, FighterPose.TOES, Vector3(0.0, -0.5, 0.0))
			_put(p, FighterPose.KNEE_R, Vector3(0.35, 0.0, 1.0))
			ratio = 0.72
			lead_step = 0.5
			rear_step = 0.6
		_:  # uppercut (rear hand)
			_add(p, FighterPose.HIP_ROT, Vector3(-0.05, 0.6, 0.0))
			_add(p, FighterPose.SPINE_ROT, Vector3(-0.08, 0.3, -0.06))
			_add(p, FighterPose.HIP_POS, Vector3(0.0, 0.0, 0.05))
			_put(p, FighterPose.CLAV_R, Vector3(0.2, 0.2, 0))
			_put(p, FighterPose.ELBOW_R, Vector3(-0.2, -1.0, -0.1))
			_put(p, FighterPose.WRIST_R, Vector3(-1.2, 0.0, 0.0))
			_put(p, FighterPose.FOOT_R_ROT, Vector3(0.55, -0.2, 0.0))
			_add(p, FighterPose.FOOT_R, Vector3(0.0, 0.04, 0.0))
			_put(p, FighterPose.TOES, Vector3(0.0, -0.5, 0.0))
			ratio = 0.8
			lead_step = 0.6
			rear_step = 0.5
	var target := k.target_body if body else k.target
	if body:
		# Level change: knees bend, hips drop, torso leans in.
		_add(p, FighterPose.KNEE_L, Vector3(0, 0, 0.2))
	_reach_assist(p, target, k.side, false, ratio, lead_step, rear_step)
	_put(p, FighterPose.HAND_L + k.side, target)
	_guard_hand(p, off, 0.15)


func _punch_windup(id: StringName, k: StrikeKeys) -> FighterPose:
	var def: Dictionary = StrikeData.STRIKES[id]
	var p := FighterPose.new()
	p.assign(stance)
	var wf := 0.25
	match id:
		&"jab":
			wf = 0.25
			_add(p, FighterPose.HIP_ROT, Vector3(0.0, 0.06, 0.0))
			_add(p, FighterPose.HIP_POS, Vector3(0.0, -0.02, -0.01))
		&"cross":
			wf = 0.3
			_add(p, FighterPose.HIP_ROT, Vector3(0.0, -0.12, 0.0))
			_add(p, FighterPose.SPINE_ROT, Vector3(0.0, -0.06, 0.0))
			_add(p, FighterPose.HIP_POS, Vector3(0.0, -0.025, -0.02))
		&"lead_hook":
			wf = 0.55
			_add(p, FighterPose.HIP_ROT, Vector3(0.0, 0.15, 0.0))
			_add(p, FighterPose.SPINE_ROT, Vector3(0.0, 0.1, -0.08))
			_add(p, FighterPose.HIP_POS, Vector3(0.0, -0.04, 0.0))
			_put(p, FighterPose.ELBOW_L, Vector3(1.0, -0.4, -0.3))
		&"rear_hook":
			wf = 0.55
			_add(p, FighterPose.HIP_ROT, Vector3(0.0, -0.2, 0.0))
			_add(p, FighterPose.SPINE_ROT, Vector3(0.0, -0.1, 0.08))
			_add(p, FighterPose.HIP_POS, Vector3(0.0, -0.04, -0.02))
			_put(p, FighterPose.ELBOW_R, Vector3(-1.0, -0.4, -0.3))
		_:
			# Uppercut: dip, lean towards the punching side, rear hand sinks.
			wf = 0.9
			_add(p, FighterPose.HIP_ROT, Vector3(0.0, -0.1, 0.0))
			_add(p, FighterPose.SPINE_ROT, Vector3(0.12, -0.05, 0.12))
			_add(p, FighterPose.HIP_POS, Vector3(0.0, -0.1, 0.0))
			_put(p, FighterPose.ELBOW_R, Vector3(-0.2, -1.0, 0.1))
			_put(p, FighterPose.WRIST_R, Vector3(-0.8, 0.0, 0.0))
	var ch := FighterPose.HAND_L + k.side
	var from := to_model(def.from)
	_put(p, ch, _val(stance, ch).lerp(from, wf))
	_guard_hand(p, 1 - k.side, 0.16)
	return p


func _build_kick(id: StringName, k: StrikeKeys) -> void:
	# 0 = leg kick, 1 = head kick.
	var hi := 0.0 if id == &"leg_kick" else (0.6 if id == &"body_kick" else 1.0)
	var p := k.extend
	p.assign(stance)
	# Pivot on the lead foot: hips turn over towards the target, torso counter-leans back.
	_add(p, FighterPose.HIP_ROT, Vector3(-0.05 - 0.1 * hi, 1.15 + 0.45 * hi, -0.15 - 0.5 * hi))
	_put(p, FighterPose.SPINE_ROT, Vector3(-0.1 - 0.2 * hi, -0.45 - 0.25 * hi, 0.2 + 0.35 * hi))
	_add(p, FighterPose.HIP_POS, Vector3(0.0, 0.02 + 0.04 * hi, 0.1))
	# Support foot pivots: heel turns towards the target, heel up.
	_put(p, FighterPose.FOOT_L_ROT, Vector3(0.25, -1.4 - 0.2 * hi, 0.0))
	_add(p, FighterPose.FOOT_L, Vector3(0.0, 0.025, 0.0))
	_put(p, FighterPose.TOES, Vector3(-0.3, 0.0, 0.0))
	_put(p, FighterPose.KNEE_L, Vector3(-0.6, 0.0, 1.0))
	# Kicking leg: knee turned over (points to the fighter's left), foot pointed.
	_put(p, FighterPose.KNEE_R, Vector3(1.0, 0.4 + 0.4 * hi, 0.3))
	_put(p, FighterPose.FOOT_R_ROT, Vector3(0.9, 0.0, 0.0))
	_put(p, FighterPose.MISC, Vector3(0.85, 0.0, 1.0))
	_reach_assist(p, k.target, 1, true, 0.985, 0.0, 0.0)
	# The support foot steps in under the shifted hips.
	var shift := _val(p, FighterPose.HIP_POS) - _val(stance, FighterPose.HIP_POS)
	_add(p, FighterPose.FOOT_L, Vector3(shift.x * 0.6, 0.0, shift.z * 0.75))
	_put(p, FighterPose.FOOT_R, k.target)
	# Arms: rear arm swings down/back for counter-balance, lead glove covers the chin.
	var ch := rig.fk_chest(_val(p, FighterPose.HIP_POS), _val(p, FighterPose.HIP_ROT), _val(p, FighterPose.SPINE_ROT))
	_put(p, FighterPose.HAND_R, ch.origin + ch.basis * Vector3(-0.42, -0.3 + 0.1 * hi, -0.22))
	_put(p, FighterPose.ELBOW_R, ch.basis * Vector3(-0.3, -0.3, -1.0))
	_guard_hand(p, 0, 0.14)

	# Chamber: knee lifts and turns over, foot tucked; support foot starts to pivot.
	var w := k.windup
	w.assign(stance)
	_add(w, FighterPose.HIP_ROT, Vector3(-0.03, 0.55 + 0.3 * hi, -0.05 - 0.2 * hi))
	_put(w, FighterPose.SPINE_ROT, Vector3(0.0 - 0.1 * hi, -0.25 - 0.1 * hi, 0.08 + 0.15 * hi))
	_add(w, FighterPose.HIP_POS, Vector3(0.0, 0.01 + 0.02 * hi, 0.05))
	_put(w, FighterPose.FOOT_L_ROT, Vector3(0.15, -0.9 - 0.2 * hi, 0.0))
	_put(w, FighterPose.KNEE_L, Vector3(-0.3, 0.0, 1.0))
	var hip_r := rig.fk_hip(w, 1)
	_put(w, FighterPose.FOOT_R, hip_r + Vector3(0.0 + 0.1 * hi, -0.62 + 0.3 * hi, -0.05))
	_put(w, FighterPose.KNEE_R, Vector3(0.3 + 0.6 * hi, 0.2, 1.0))
	_put(w, FighterPose.FOOT_R_ROT, Vector3(0.6, -0.2, 0.0))
	_put(w, FighterPose.TOES, Vector3(0.0, 0.0, 0.0))
	_put(w, FighterPose.MISC, Vector3(0.9, 0.0, 0.7))
	var wch := rig.fk_chest(_val(w, FighterPose.HIP_POS), _val(w, FighterPose.HIP_ROT), _val(w, FighterPose.SPINE_ROT))
	_put(w, FighterPose.HAND_R, wch.origin + wch.basis * Vector3(-0.3, -0.12, 0.05))
	_guard_hand(w, 0, 0.16)

	k.retract = FighterPose.new()
	k.retract.lerp_poses(stance, w, 0.75)
	k.arc = Vector3(0.12, 0.05 + 0.05 * hi, 0.0)


# -----------------------------------------------------------------------------
# Block
# -----------------------------------------------------------------------------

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
