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
	## Spinning strike: the guard hands turn with the chest (chest-local goals of the stance,
	## wind-up, extension and re-chamber, [key][hand]); hand + elbow pole.
	var spin := false
	var hand_c: Array = []
	var pole_c: Array = []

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


## Keeps a guard hand at the chin for the given pose. The offset turns with the chest (its
## yaw relative to the stance): when the torso turns into a cross or a hook the guard stays
## in front of the face instead of the chest turning into the forearm.
func _guard_hand(p: FighterPose, side: int, fwd := 0.16) -> void:
	var head := rig.fk_head(p)
	var x := 0.08 if side == 0 else -0.08
	var turn := Basis(Vector3.UP, GUARD_TURN * (_chest_yaw(p) - _chest_yaw(stance)))
	_put(p, FighterPose.HAND_L + side, head + turn * Vector3(x, -0.15, fwd + GUARD_FWD))
	_put(p, FighterPose.ELBOW_L + side, turn * Vector3(GUARD_POLE.x if side == 0 else -GUARD_POLE.x, GUARD_POLE.y, GUARD_POLE.z))


## Guard hand during strikes: at the chin spot (GUARD_FWD 0: further out broke the
## guard-at-jaw checks of test_anim_strikes), elbow pole forward of the ribs and the offset
## turned with the chest (GUARD_TURN of its yaw), so the forearm stays in front of the chest
## instead of the chest turning into it.
const GUARD_FWD := 0.0
const GUARD_POLE := Vector3(0.7, -0.8, 0.9)
## Share of the chest turn the guard follows (the head turns less than the chest).
const GUARD_TURN := 0.85


func _chest_yaw(p: FighterPose) -> float:
	var ch := rig.fk_chest(_val(p, FighterPose.HIP_POS), _val(p, FighterPose.HIP_ROT), _val(p, FighterPose.SPINE_ROT))
	var f := ch.basis * Vector3(0.0, 0.0, 1.0)
	return atan2(f.x, f.z)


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
		match def.path:
			&"front":
				_build_front_kick(k)
			&"spin":
				_build_spin_kick(k)
			_:
				_build_kick(id, k)
		return k
	if def.path == &"elbow":
		_build_elbow(k)
		return k
	if def.get("airborne", false):
		_build_superman(k)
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
	var chin: float = style.chin
	match id:
		&"jab":
			# Snap from the shoulder: hips turn in a little, the lead shoulder rolls forward and
			# UP to the chin, the head stays behind it; lead foot steps, rear foot pushes.
			_add(p, FighterPose.HIP_ROT, Vector3(0.03, -0.25, 0.0))
			_add(p, FighterPose.SPINE_ROT, Vector3(0.1 + lean, -0.28, 0.05))
			_add(p, FighterPose.HIP_POS, Vector3(0.0, -0.025 + dip, 0.06))
			_put(p, FighterPose.NECK_ROT, Vector3(chin + 0.14, 0.06, 0.0))
			_put(p, FighterPose.CLAV_L, Vector3(0.42, 0.5, 0))
			_put(p, FighterPose.ELBOW_L, Vector3(0.5, -1.0, -0.2))
			_put(p, FighterPose.WRIST_L, Vector3(-1.25, 0.0, 0.0))
		&"cross":
			# Rear hip drives through, rear heel up and the foot pivots (toes in), weight onto
			# the lead leg; rear shoulder rolls up to the chin, lead glove back at the jaw.
			_add(p, FighterPose.HIP_ROT, Vector3(0.05, 0.78, 0.0))
			_add(p, FighterPose.SPINE_ROT, Vector3(0.14 + lean, 0.45, -0.06))
			_add(p, FighterPose.HIP_POS, Vector3(0.0, -0.035 + dip, 0.09))
			_put(p, FighterPose.NECK_ROT, Vector3(chin + 0.14, -0.08, 0.0))
			_put(p, FighterPose.CLAV_R, Vector3(0.42, 0.5, 0))
			_put(p, FighterPose.ELBOW_R, Vector3(-0.5, -1.0, -0.2))
			_put(p, FighterPose.WRIST_R, Vector3(1.25, 0.0, 0.0))
			_put(p, FighterPose.FOOT_R_ROT, Vector3(0.6, -0.1, 0.0))
			_add(p, FighterPose.FOOT_R, Vector3(0.0, 0.045, 0.0))
			_put(p, FighterPose.TOES, Vector3(0.0, -0.55, 0.0))
			_put(p, FighterPose.KNEE_R, Vector3(0.35, 0.0, 1.0))
			_put(p, FighterPose.KNEE_L, Vector3(0.0, 0.0, 1.0))
			lead_step = 0.5
			rear_step = 0.6
		&"lead_hook":
			# Short, tight: weight on the lead leg, hips and lead foot pivot to the right
			# (lead heel up and out), elbow up behind the fist so the forearm is level, palm
			# facing down / in, chin tucked behind the lead shoulder.
			_add(p, FighterPose.HIP_ROT, Vector3(0.0, -0.62, 0.0))
			_add(p, FighterPose.SPINE_ROT, Vector3(0.06 + lean, -0.45, 0.06 if not body else 0.2))
			_add(p, FighterPose.HIP_POS, Vector3(0.015, -0.045 + dip, 0.03))
			_put(p, FighterPose.NECK_ROT, Vector3(chin + 0.12, 0.12, 0.0))
			_put(p, FighterPose.CLAV_L, Vector3(0.3, 0.45, 0))
			_put(p, FighterPose.ELBOW_L, Vector3(1.0, 0.55 if not body else 0.0, -0.25))
			_put(p, FighterPose.WRIST_L, Vector3(-0.35, 0.0, 0.0))
			_put(p, FighterPose.FOOT_L_ROT, Vector3(0.5, -0.85, 0.0))
			_add(p, FighterPose.FOOT_L, Vector3(0.0, 0.045, 0.0))
			_put(p, FighterPose.TOES, Vector3(-0.5, -0.3, 0.0))
			_put(p, FighterPose.KNEE_L, Vector3(-0.45, 0.0, 1.0))
			ratio = 0.72
		&"rear_hook":
			# Rear hip and foot drive (heel up, toes in), elbow up level with the fist, head
			# off the centre line under the lead shoulder's cover, lead glove at the jaw.
			_add(p, FighterPose.HIP_ROT, Vector3(0.0, 0.85, 0.0))
			_add(p, FighterPose.SPINE_ROT, Vector3(0.1 + lean, 0.55, -0.06 if not body else -0.18))
			_add(p, FighterPose.HIP_POS, Vector3(0.0, -0.045 + dip, 0.06))
			_put(p, FighterPose.NECK_ROT, Vector3(chin + 0.12, -0.1, 0.0))
			_put(p, FighterPose.CLAV_R, Vector3(0.3, 0.45, 0))
			_put(p, FighterPose.ELBOW_R, Vector3(-1.0, 0.55 if not body else 0.0, -0.25))
			_put(p, FighterPose.WRIST_R, Vector3(0.35, 0.0, 0.0))
			_put(p, FighterPose.FOOT_R_ROT, Vector3(0.6, -0.05, 0.0))
			_add(p, FighterPose.FOOT_R, Vector3(0.0, 0.045, 0.0))
			_put(p, FighterPose.TOES, Vector3(0.0, -0.55, 0.0))
			_put(p, FighterPose.KNEE_R, Vector3(0.4, 0.0, 1.0))
			ratio = 0.72
			lead_step = 0.5
			rear_step = 0.6
		_:  # uppercut (rear hand)
			# Legs extend out of the dip and drive the rear hip up and through; the elbow stays
			# under the fist (vertical forearm, palm to the face), chin down behind the lead
			# shoulder, lead glove at the jaw.
			_add(p, FighterPose.HIP_ROT, Vector3(-0.06, 0.62, 0.0))
			_add(p, FighterPose.SPINE_ROT, Vector3(-0.06, 0.32, -0.08))
			_add(p, FighterPose.HIP_POS, Vector3(0.0, 0.01, 0.05))
			_put(p, FighterPose.NECK_ROT, Vector3(chin + 0.12, -0.06, 0.0))
			_put(p, FighterPose.CLAV_R, Vector3(0.25, 0.3, 0))
			_put(p, FighterPose.ELBOW_R, Vector3(-0.2, -1.0, -0.1))
			_put(p, FighterPose.WRIST_R, Vector3(-1.2, 0.0, 0.0))
			_put(p, FighterPose.FOOT_R_ROT, Vector3(0.6, -0.15, 0.0))
			_add(p, FighterPose.FOOT_R, Vector3(0.0, 0.045, 0.0))
			_put(p, FighterPose.TOES, Vector3(0.0, -0.55, 0.0))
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
			wf = 0.32
			_add(p, FighterPose.HIP_ROT, Vector3(0.0, 0.15, 0.0))
			_add(p, FighterPose.SPINE_ROT, Vector3(0.0, 0.1, -0.08))
			_add(p, FighterPose.HIP_POS, Vector3(0.0, -0.04, 0.0))
			_put(p, FighterPose.ELBOW_L, Vector3(1.0, -0.1, -0.3))
		&"rear_hook":
			wf = 0.32
			_add(p, FighterPose.HIP_ROT, Vector3(0.0, -0.2, 0.0))
			_add(p, FighterPose.SPINE_ROT, Vector3(0.0, -0.1, 0.08))
			_add(p, FighterPose.HIP_POS, Vector3(0.0, -0.04, -0.02))
			_put(p, FighterPose.ELBOW_R, Vector3(-1.0, -0.1, -0.3))
		_:
			# Uppercut: dip, lean towards the punching side, rear hand sinks.
			wf = 0.6
			_add(p, FighterPose.HIP_ROT, Vector3(0.0, -0.1, 0.0))
			_add(p, FighterPose.SPINE_ROT, Vector3(0.12, -0.05, 0.12))
			_add(p, FighterPose.HIP_POS, Vector3(0.0, -0.11, -0.01))
			_put(p, FighterPose.ELBOW_R, Vector3(-0.2, -1.0, 0.1))
			_put(p, FighterPose.WRIST_R, Vector3(-0.8, 0.0, 0.0))
	var ch := FighterPose.HAND_L + k.side
	var from := to_model(def.from)
	_put(p, ch, _val(stance, ch).lerp(from, wf))
	_guard_hand(p, 1 - k.side, 0.16)
	return p


## Leaping cross. Wind-up: the rear knee comes up (fakes a kick) while the lead leg loads.
## Extension: the rear leg kicks back, both feet are off the mat, the whole body is behind the
## rear hand.
func _build_superman(k: StrikeKeys) -> void:
	var chin: float = style.chin
	var w := k.windup
	w.assign(stance)
	_add(w, FighterPose.HIP_POS, Vector3(0.02, -0.04, 0.05))
	_add(w, FighterPose.HIP_ROT, Vector3(0.05, 0.3, 0.0))
	_add(w, FighterPose.SPINE_ROT, Vector3(0.08, -0.3, 0.05))
	_put(w, FighterPose.FOOT_R, rig.fk_hip(w, 1) + Vector3(0.0, -0.42, 0.12))
	_put(w, FighterPose.KNEE_R, Vector3(0.0, 0.5, 1.0))
	_put(w, FighterPose.FOOT_R_ROT, Vector3(0.5, 0.0, 0.0))
	_put(w, FighterPose.MISC, Vector3(0.9, 0.0, 0.5))
	_add(w, FighterPose.HAND_R, Vector3(-0.05, 0.02, -0.06))
	_put(w, FighterPose.ELBOW_R, Vector3(-0.7, -0.7, -0.4))
	_guard_hand(w, 0, 0.18)
	var p := k.extend
	p.assign(stance)
	_add(p, FighterPose.HIP_POS, Vector3(0.0, 0.07, 0.12))
	_add(p, FighterPose.HIP_ROT, Vector3(0.22, 0.85, 0.0))
	_add(p, FighterPose.SPINE_ROT, Vector3(0.12, 0.5, -0.06))
	_put(p, FighterPose.NECK_ROT, Vector3(chin + 0.1, -0.08, 0.0))
	_put(p, FighterPose.CLAV_R, Vector3(0.45, 0.5, 0.0))
	_put(p, FighterPose.ELBOW_R, Vector3(-0.6, -1.0, -0.2))
	_put(p, FighterPose.WRIST_R, Vector3(1.25, 0.0, 0.0))
	_reach_assist(p, k.target, 1, false, 0.98, 0.0, 0.0)
	_put(p, FighterPose.HAND_R, k.target)
	var hip: Vector3 = _val(p, FighterPose.HIP_POS)
	_put(p, FighterPose.FOOT_R, hip + Vector3(-0.12, -0.5, -0.62))
	_put(p, FighterPose.KNEE_R, Vector3(-0.1, -1.0, 0.5))
	_put(p, FighterPose.FOOT_R_ROT, Vector3(0.7, 0.0, 0.0))
	_put(p, FighterPose.FOOT_L, hip + Vector3(0.1, -0.76, 0.1))
	_put(p, FighterPose.KNEE_L, Vector3(0.0, 0.0, 1.0))
	_put(p, FighterPose.FOOT_L_ROT, Vector3(0.45, 0.0, 0.0))
	_put(p, FighterPose.MISC, Vector3(0.9, 0.0, 0.85))
	_guard_hand(p, 0, 0.15)


## Rear elbow across the target: hips and shoulders turn through, the forearm is folded back to
## the chest and the point of the elbow lands on the strike's target.
func _build_elbow(k: StrikeKeys) -> void:
	var chin: float = style.chin
	var w := k.windup
	w.assign(stance)
	_add(w, FighterPose.HIP_ROT, Vector3(0.0, -0.15, 0.0))
	_add(w, FighterPose.SPINE_ROT, Vector3(0.0, -0.15, 0.06))
	_add(w, FighterPose.HIP_POS, Vector3(0.0, -0.03, -0.01))
	_put(w, FighterPose.ELBOW_R, Vector3(-1.0, 0.3, -0.2))
	_add(w, FighterPose.HAND_R, Vector3(0.0, -0.02, 0.0))
	_guard_hand(w, 0, 0.16)
	var p := k.extend
	p.assign(stance)
	_add(p, FighterPose.HIP_ROT, Vector3(0.05, 0.85, 0.0))
	_add(p, FighterPose.SPINE_ROT, Vector3(0.12, 0.6, -0.08))
	_add(p, FighterPose.HIP_POS, Vector3(0.0, -0.03, 0.1))
	_put(p, FighterPose.NECK_ROT, Vector3(chin + 0.1, -0.1, 0.0))
	_put(p, FighterPose.CLAV_R, Vector3(0.4, 0.5, 0.0))
	_put(p, FighterPose.FOOT_R_ROT, Vector3(0.6, -0.05, 0.0))
	_add(p, FighterPose.FOOT_R, Vector3(0.0, 0.045, 0.0))
	_put(p, FighterPose.TOES, Vector3(0.0, -0.55, 0.0))
	_put(p, FighterPose.KNEE_R, Vector3(0.4, 0.0, 1.0))
	# Pelvis so that the shoulder is exactly an upper arm away from the target.
	var l1 := rig.arm_l1[1]
	var total := Vector3.ZERO
	for _i in 6:
		var d := k.target - rig.fk_shoulder(p, 1)
		var shift := d.normalized() * (d.length() - l1)
		_add(p, FighterPose.HIP_POS, shift)
		total += shift
	_add(p, FighterPose.FOOT_L, Vector3(total.x, 0.0, total.z) * 0.8)
	_add(p, FighterPose.FOOT_R, Vector3(total.x, 0.0, total.z) * 0.5)
	# Forearm folded back across the chest; the elbow pole points at the target.
	var sh := rig.fk_shoulder(p, 1)
	var hand := k.target + Vector3(0.72, -0.05, -0.55).normalized() * rig.arm_l2[1]
	_put(p, FighterPose.HAND_R, hand)
	var u := (hand - sh).normalized()
	var e := k.target - sh
	_put(p, FighterPose.ELBOW_R, (e - u * u.dot(e)).normalized())
	_put(p, FighterPose.WRIST_R, Vector3(0.4, 0.0, 0.0))
	_guard_hand(p, 0, 0.15)


## Rear-leg push kick: knee up to the chest, then the hips drive the sole straight forward.
func _build_front_kick(k: StrikeKeys) -> void:
	var chin: float = style.chin
	var w := k.windup
	w.assign(stance)
	_add(w, FighterPose.HIP_POS, Vector3(0.04, 0.01, 0.06))
	_add(w, FighterPose.HIP_ROT, Vector3(-0.12, 0.55, 0.0))
	_put(w, FighterPose.SPINE_ROT, Vector3(0.1, -0.35, 0.0))
	_put(w, FighterPose.FOOT_R, rig.fk_hip(w, 1) + Vector3(0.0, -0.24, 0.24))
	_put(w, FighterPose.KNEE_R, Vector3(-0.1, 1.0, 0.7))
	_put(w, FighterPose.FOOT_R_ROT, Vector3(-0.1, 0.0, 0.0))
	_put(w, FighterPose.MISC, Vector3(0.9, 0.0, 0.9))
	_put(w, FighterPose.FOOT_L_ROT, Vector3(0.1, 0.1, 0.0))
	_guard_hand(w, 0, 0.17)
	_guard_hand(w, 1, 0.13)
	var p := k.extend
	p.assign(stance)
	_add(p, FighterPose.HIP_ROT, Vector3(-0.34, 0.85, 0.0))
	_put(p, FighterPose.SPINE_ROT, Vector3(0.04, -0.45, 0.0))
	_add(p, FighterPose.HIP_POS, Vector3(0.03, 0.02, 0.14))
	_put(p, FighterPose.NECK_ROT, Vector3(chin + 0.05, 0.0, 0.0))
	_put(p, FighterPose.KNEE_R, Vector3(-0.15, 1.0, 0.1))
	_put(p, FighterPose.FOOT_R_ROT, Vector3(-0.12, 0.0, 0.0))
	_put(p, FighterPose.MISC, Vector3(0.9, 0.0, 1.0))
	_put(p, FighterPose.FOOT_L_ROT, Vector3(0.25, 0.45, 0.0))
	_add(p, FighterPose.FOOT_L, Vector3(0.0, 0.02, 0.0))
	_put(p, FighterPose.TOES, Vector3(-0.35, 0.0, 0.0))
	_put(p, FighterPose.KNEE_L, Vector3(0.3, 0.0, 1.0))
	_reach_assist(p, k.target, 1, true, 0.97, 0.0, 0.0)
	var shift := _val(p, FighterPose.HIP_POS) - _val(stance, FighterPose.HIP_POS)
	_add(p, FighterPose.FOOT_L, Vector3(shift.x * 0.6, 0.0, shift.z * 0.6))
	_put(p, FighterPose.FOOT_R, k.target)
	# Rear arm drops for balance, lead glove at the chin.
	var ch := rig.fk_chest(_val(p, FighterPose.HIP_POS), _val(p, FighterPose.HIP_ROT), _val(p, FighterPose.SPINE_ROT))
	_put(p, FighterPose.HAND_R, ch.origin + ch.basis * Vector3(-0.3, -0.25, 0.05))
	_put(p, FighterPose.ELBOW_R, ch.basis * Vector3(-0.6, -0.3, -1.0))
	_guard_hand(p, 0, 0.14)
	k.retract = FighterPose.new()
	k.retract.lerp_poses(stance, w, 0.8)
	k.arc = Vector3(0.0, 0.04, 0.0)


## Spinning back kick, turning over the right shoulder: the lead foot steps across, the back
## turns to the target, the head looks over the shoulder, then the rear leg drives straight back
## with the heel while the torso leans away.
func _build_spin_kick(k: StrikeKeys) -> void:
	k.spin = true
	var w := k.windup
	w.assign(stance)
	_add(w, FighterPose.HIP_POS, Vector3(-0.02, -0.03, 0.12))
	_put(w, FighterPose.HIP_ROT, Vector3(0.2, -2.35, 0.0))
	_put(w, FighterPose.SPINE_ROT, Vector3(0.2, -0.4, 0.0))
	_put(w, FighterPose.NECK_ROT, Vector3(0.05, -1.2, 0.0))
	_put(w, FighterPose.FOOT_L, Vector3(-0.1, ANKLE_Y + 0.02, 0.2))
	_put(w, FighterPose.FOOT_L_ROT, Vector3(0.22, -1.9, 0.0))
	_put(w, FighterPose.KNEE_L, Vector3(-0.8, 0.0, -0.3))
	_put(w, FighterPose.FOOT_R, rig.fk_hip(w, 1) + Vector3(-0.02, -0.52, -0.02))
	_put(w, FighterPose.KNEE_R, Vector3(-0.75, 0.1, -0.5))
	_put(w, FighterPose.FOOT_R_ROT, Vector3(-0.1, 0.0, 0.0))
	_put(w, FighterPose.MISC, Vector3(0.75, 0.0, 0.9))
	_put(w, FighterPose.TOES, Vector3(-0.3, 0.0, 0.0))
	var p := k.extend
	p.assign(w)
	_put(p, FighterPose.HIP_ROT, Vector3(0.62, -3.35, 0.0))
	_put(p, FighterPose.SPINE_ROT, Vector3(0.3, 0.25, 0.0))
	_put(p, FighterPose.NECK_ROT, Vector3(0.0, -1.6, 0.0))
	_add(p, FighterPose.HIP_POS, Vector3(0.02, 0.05, 0.08))
	_put(p, FighterPose.FOOT_L_ROT, Vector3(0.22, -3.0, 0.0))
	_put(p, FighterPose.KNEE_L, Vector3(-0.15, 0.0, -1.0))
	_put(p, FighterPose.KNEE_R, Vector3(-0.8, -0.8, -0.3))
	_put(p, FighterPose.FOOT_R_ROT, Vector3(-0.15, 0.0, 0.0))
	_put(p, FighterPose.MISC, Vector3(0.75, 0.0, 1.0))
	_reach_assist(p, k.target, 1, true, 0.96, 0.0, 0.0)
	var shift := _val(p, FighterPose.HIP_POS) - _val(w, FighterPose.HIP_POS)
	_add(p, FighterPose.FOOT_L, Vector3(shift.x * 0.5, 0.0, shift.z * 0.6))
	_put(p, FighterPose.FOOT_R, k.target)
	k.retract = FighterPose.new()
	k.retract.lerp_poses(stance, w, 0.8)
	k.arc = Vector3(0.0, 0.03, 0.0)
	# Hands: the stance guard relative to the chest, tight in the turn.
	for key: FighterPose in [stance, w, p, k.retract]:
		var hs: Array[Vector3] = []
		var ps: Array[Vector3] = []
		var st := rig.fk_chest(_val(stance, FighterPose.HIP_POS), _val(stance, FighterPose.HIP_ROT), _val(stance, FighterPose.SPINE_ROT))
		var inv := st.affine_inverse()
		for s in 2:
			var h: Vector3 = inv * _val(stance, FighterPose.HAND_L + s)
			if key != stance:
				h += Vector3(0.0, -0.06, -0.04)
			hs.append(h)
			ps.append(inv.basis * _val(stance, FighterPose.ELBOW_L + s))
		k.hand_c.append(hs)
		k.pole_c.append(ps)
		if key != stance:
			var ch := rig.fk_chest(_val(key, FighterPose.HIP_POS), _val(key, FighterPose.HIP_ROT), _val(key, FighterPose.SPINE_ROT))
			for s in 2:
				_put(key, FighterPose.HAND_L + s, ch * hs[s])
				_put(key, FighterPose.ELBOW_L + s, ch.basis * ps[s])


func _build_kick(id: StringName, k: StrikeKeys) -> void:
	# Rear-leg roundhouse. 0 = leg kick, 1 = head kick.
	var hi := 0.0 if id == &"leg_kick" else (0.6 if id == &"body_kick" else 1.0)
	var p := k.extend
	p.assign(stance)
	# Hips turn over (kicking hip forward and up), the shoulders stay more square to the
	# target and the torso counter-leans back / away from the kick (more for higher kicks).
	_add(p, FighterPose.HIP_ROT, Vector3(-0.05 - 0.1 * hi, 1.3 + 0.55 * hi, -0.2 - 0.65 * hi))
	_put(p, FighterPose.SPINE_ROT, Vector3(-0.08 - 0.17 * hi, -0.5 - 0.25 * hi, 0.14 + 0.24 * hi))
	_add(p, FighterPose.HIP_POS, Vector3(0.0, 0.015 + 0.045 * hi, 0.1))
	_put(p, FighterPose.NECK_ROT, Vector3(float(style.chin) + 0.05, 0.0, 0.0))
	# Support foot steps out a little and pivots on the ball: toes turn OUT (to the left,
	# with the hips), heel turns to the target (~80 deg for the leg kick, ~120 for the head
	# kick). The knee tracks over the toes.
	var fy := 1.15 + 0.7 * hi
	_put(p, FighterPose.FOOT_L_ROT, Vector3(0.22, fy, 0.0))
	_add(p, FighterPose.FOOT_L, Vector3(0.04, 0.02, 0.0))
	_put(p, FighterPose.TOES, Vector3(-0.35, 0.0, 0.0))
	_put(p, FighterPose.KNEE_L, Vector3(sin(fy), 0.0, cos(fy)).lerp(Vector3(0, 0, 1), 0.3))
	# Kicking leg: knee turned over (points to the fighter's left / up) so the shin comes
	# across level; a little bend left for the leg kick (chops down through the thigh), almost
	# straight at the head. Foot pointed (shin and instep are the striking surface).
	# At head height the hip rolls all the way over: the knee points sideways (pole y back
	# to 0), the leg plane lies flat and the instep comes in level (with kick_turn_head).
	_put(p, FighterPose.KNEE_R, Vector3(1.0, 0.25 + 0.6 * hi - 2.1 * maxf(hi - 0.6, 0.0), 0.1))
	_put(p, FighterPose.FOOT_R_ROT, Vector3(0.9, 0.0, 0.0))
	_put(p, FighterPose.MISC, Vector3(0.85, 0.0, 1.0))
	_reach_assist(p, k.target, 1, true, 0.97 - 0.02 * hi, 0.0, 0.0)
	# The support foot steps in under the shifted hips.
	var shift := _val(p, FighterPose.HIP_POS) - _val(stance, FighterPose.HIP_POS)
	_add(p, FighterPose.FOOT_L, Vector3(shift.x * 0.6, 0.0, shift.z * 0.75))
	_put(p, FighterPose.FOOT_R, k.target)
	# Arms: the kicking-side arm swings down and back past the hip (counter-balance,
	# almost straight), the lead glove stays on the chin.
	var ch := rig.fk_chest(_val(p, FighterPose.HIP_POS), _val(p, FighterPose.HIP_ROT), _val(p, FighterPose.SPINE_ROT))
	_put(p, FighterPose.HAND_R, ch.origin + ch.basis * Vector3(-0.3, -0.4 + 0.06 * hi, -0.4))
	_put(p, FighterPose.ELBOW_R, ch.basis * Vector3(-0.4, 0.0, -1.0))
	_put(p, FighterPose.WRIST_R, Vector3(0.0, 0.0, 0.0))
	_put(p, FighterPose.CLAV_L, Vector3(0.25, float(style.shrug) + 0.2, 0.0))
	_guard_hand(p, 0, 0.13)

	# Chamber: small and quick (no telegraph) - a short pivot and hip load, the knee lifts
	# and turns over with the foot tucked, support heel starts to turn, rear arm starts down.
	var w := k.windup
	w.assign(stance)
	_add(w, FighterPose.HIP_ROT, Vector3(-0.03, 0.6 + 0.3 * hi, -0.06 - 0.2 * hi))
	_put(w, FighterPose.SPINE_ROT, Vector3(0.02 - 0.1 * hi, -0.3 - 0.1 * hi, 0.06 + 0.12 * hi))
	_add(w, FighterPose.HIP_POS, Vector3(0.0, 0.01 + 0.02 * hi, 0.05))
	var wy := 0.45 + 0.5 * hi
	_put(w, FighterPose.FOOT_L_ROT, Vector3(0.15, wy, 0.0))
	_add(w, FighterPose.FOOT_L, Vector3(0.0, 0.012, 0.0))
	_put(w, FighterPose.KNEE_L, Vector3(sin(wy), 0.0, cos(wy)).lerp(Vector3(0, 0, 1), 0.4))
	var hip_r := rig.fk_hip(w, 1)
	_put(w, FighterPose.FOOT_R, hip_r + Vector3(0.0 + 0.1 * hi, -0.62 + 0.3 * hi, -0.05))
	_put(w, FighterPose.KNEE_R, Vector3(0.1 + 0.3 * hi, 0.25, 1.0))
	_put(w, FighterPose.FOOT_R_ROT, Vector3(0.6, -0.2, 0.0))
	_put(w, FighterPose.TOES, Vector3(-0.2, -0.3, 0.0))
	_put(w, FighterPose.MISC, Vector3(0.9, 0.0, 0.7))
	var wch := rig.fk_chest(_val(w, FighterPose.HIP_POS), _val(w, FighterPose.HIP_ROT), _val(w, FighterPose.SPINE_ROT))
	_put(w, FighterPose.HAND_R, wch.origin + wch.basis * Vector3(-0.3, -0.2, 0.0))
	_guard_hand(w, 0, 0.15)

	k.retract = FighterPose.new()
	k.retract.lerp_poses(stance, w, 0.75)
	k.arc = Vector3(0.12, 0.05 + 0.05 * hi, 0.35 * hi)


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
