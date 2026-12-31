class_name StrikePoses
extends RefCounted
## The hand-made key poses of all strikes. Each strike is a short run of poses on a smooth
## curve (StrikeTrack): load -> drive -> contact -> through -> back -> stance.
##
## Every body part has its own timing: the feet and hips go first, the trunk follows, the limb
## comes last and is still fast at the contact; on the way back the limb leads and the trunk
## settles after it (_mix: weights per group of channels between two poses).
##
## Contact poses put the fist / ankle / elbow exactly on the end point of the strike's hit path
## (StrikeData `to`, y += body_drop for body-level punches): that is the strike at the end of its
## range. The animator moves body and limb from there to the real opponent (StrikeContact).
##
## Units and axes: FighterPose. Hip and trunk turns at the contact are absolute (a square
## stance turns less into a cross than a bladed one).

const HIP_POS := FighterPose.HIP_POS
const HIP_ROT := FighterPose.HIP_ROT
const SPINE := FighterPose.SPINE_ROT
const NECK := FighterPose.NECK_ROT
const CLAV := FighterPose.CLAV_L
const HAND := FighterPose.HAND_L
const ELBOW := FighterPose.ELBOW_L
const WRIST := FighterPose.WRIST_L
const FOOT := FighterPose.FOOT_L
const KNEE := FighterPose.KNEE_L
const FOOT_ROT := FighterPose.FOOT_L_ROT
const MISC := FighterPose.MISC
const TOES := FighterPose.TOES

## Channel groups with their own timing (weights of _mix, in this order).
const G_HIPS := 0
const G_TRUNK := 1
const G_ARM := 2    # striking arm (kicks: both arms)
const G_OFF := 3    # guard arm
const G_LEGS := 4   # standing legs
const G_KICK := 5   # kicking leg

## Speed of the striking limb at the contact, x its average speed on the way in.
const PUNCH_SPEED := 1.35
const KICK_SPEED := 1.2
## Guard hand during strikes: offset from the head and elbow pole, turned with this share of
## the chest's turn (the head turns less than the chest).
const GUARD_POLE := Vector3(0.7, -0.8, 0.9)
const GUARD_TURN := 0.85
## How far the point of the elbow turns on round the shoulder after the contact (rad).
const ELBOW_THROUGH := 0.6


## One strike of one fighter, ready to play.
class Keys:
	extends RefCounted
	var track := StrikeTrack.new()
	## Same strike at body level (punches), or null.
	var body: Keys = null
	var side := 0
	var is_kick := false
	var is_elbow := false
	## Contact key in model space: striking joint (shoulder / hip), end of the limb, way of the
	## hips from the stance and of each foot over the mat.
	var root := Vector3.ZERO
	var target := Vector3.ZERO
	var lunge := Vector3.ZERO
	var feet: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
	## Follow-through: what the through key adds to the contact key (track space).
	var follow := PackedVector3Array()
	## The stance in track space.
	var base := PackedVector3Array()


var lib: PoseLibrary
var rig: FighterRig
var st: FighterPose
var chin := 0.24
var shrug := 0.16
## Strike in work.
var _k: Keys
var _def: Dictionary
var _group := PackedByteArray()
var _zero := PackedVector3Array()
var _st_track := PackedVector3Array()


func setup(l: PoseLibrary) -> void:
	lib = l
	rig = l.rig
	st = l.stance
	chin = l.style.chin
	shrug = l.style.shrug
	_zero.resize(FighterPose.COUNT)
	_group.resize(FighterPose.COUNT)


func build(id: StringName) -> Keys:
	var def: Dictionary = StrikeData.STRIKES[id]
	var k := _build(def, false)
	if def.can_target_body:
		k.body = _build(def, true)
	return k


func _build(def: Dictionary, low: bool) -> Keys:
	_def = def
	_k = Keys.new()
	_k.is_kick = def.kind == &"kick"
	_k.is_elbow = def.limb == &"elbow_r"
	_k.side = 0 if (def.limb == &"hand_l" or def.limb == &"foot_l") else 1
	var to: Vector3 = def.to
	if low:
		to.y += float(def.body_drop)
	_k.target = lib.to_model(to)
	_set_groups()
	_st_track = _raw(st)
	_k.base = _st_track
	match def.id:
		&"jab":
			_jab(low)
		&"cross":
			_cross(low)
		&"lead_hook":
			_lead_hook(low)
		&"rear_hook":
			_rear_hook(low)
		&"uppercut":
			_uppercut()
		&"elbow":
			_elbow()
		&"superman":
			_superman()
		&"front_kick":
			_front_kick()
		&"spin_kick":
			_spin_kick()
		_:
			_roundhouse(def.id)
	var limb := PackedInt32Array()
	if _k.is_kick:
		limb.append(FOOT + _k.side)
	else:
		limb.append(HAND + _k.side)
	if _k.is_elbow:
		# The point of the elbow strikes, not the fist.
		limb.append(ELBOW + _k.side)
	_k.track.finish(limb, KICK_SPEED if _k.is_kick else PUNCH_SPEED)
	return _k


# -----------------------------------------------------------------------------
# Track space
# -----------------------------------------------------------------------------

func _set_groups() -> void:
	var s := _k.side
	for i in FighterPose.COUNT:
		_group[i] = G_TRUNK
	for i: int in [HIP_POS, HIP_ROT, FighterPose.ADD_HIP_POS, FighterPose.ADD_HIP_ROT]:
		_group[i] = G_HIPS
	for j in 2:
		for i: int in [HAND, ELBOW, WRIST, CLAV]:
			_group[i + j] = G_ARM if (_k.is_kick or j == s) else G_OFF
		for i: int in [FOOT, KNEE, FOOT_ROT]:
			_group[i + j] = G_KICK if (_k.is_kick and j == s) else G_LEGS
	_group[TOES] = G_LEGS
	_group[MISC] = G_KICK if _k.is_kick else G_LEGS


## Pose -> track space: hands and elbow poles in the chest's frame (they swing round with the
## trunk), the kicking foot from its hip joint.
func _raw(p: FighterPose) -> PackedVector3Array:
	var d := p.v.duplicate()
	var inv := rig.fk_chest(p.v[HIP_POS], p.v[HIP_ROT], p.v[SPINE]).affine_inverse()
	for s in 2:
		d[HAND + s] = inv * p.v[HAND + s]
		d[ELBOW + s] = inv.basis * p.v[ELBOW + s]
	if _k.is_kick:
		d[FOOT + _k.side] = p.v[FOOT + _k.side] - rig.fk_hip(p, _k.side)
	return d


func _track(p: FighterPose) -> PackedVector3Array:
	var d := _raw(p)
	for i in d.size():
		d[i] -= _st_track[i]
	return d


## Pose between `a` and `b` (track space) with a weight per group:
## hips, trunk, striking arm, guard arm, standing legs, kicking leg.
func _mix(a: PackedVector3Array, b: PackedVector3Array, w: Array[float]) -> PackedVector3Array:
	var d := PackedVector3Array()
	d.resize(a.size())
	for i in a.size():
		d[i] = a[i].lerp(b[i], w[mini(_group[i], w.size() - 1)])
	return d


## Adds a key at phase `u` (0..1 way out, 1..2 rest of the active phase, 2..3 recovery).
func _key(u: float, d: PackedVector3Array, limb := 0.0, hips := 0.0, feet := 0.0, follow := 0.0) -> void:
	_k.track.add(StrikeContact.time_at(_def, 1.0, u), d, Vector4(limb, hips, feet, follow))


## Contact pose `p`: stores what the fit needs and adds the key.
func _contact(p: FighterPose, root: Vector3) -> PackedVector3Array:
	_k.root = root
	_k.lunge = _v(p, HIP_POS) - _v(st, HIP_POS)
	for s in 2:
		var f := _v(p, FOOT + s) - _v(st, FOOT + s)
		_k.feet[s] = Vector3(f.x, 0.0, f.z)
	var d := _track(p)
	_k.track.contact = _k.track.times.size()
	_key(1.0, d, 1.0, 1.0, 1.0)
	return d


## Follow-through: the contact pose and what comes on top.
func _through(u: float, contact: PackedVector3Array, p: FighterPose) -> PackedVector3Array:
	var d := _track(p)
	_k.follow = d.duplicate()
	for i in d.size():
		_k.follow[i] -= contact[i]
	_key(u, d, 1.0, 1.0, 1.0, 1.0)
	return d


# -----------------------------------------------------------------------------
# Pose helpers (model space)
# -----------------------------------------------------------------------------

static func _v(p: FighterPose, ch: int) -> Vector3:
	return p.v[ch]


static func _put(p: FighterPose, ch: int, val: Vector3) -> void:
	p.v[ch] = val


static func _add(p: FighterPose, ch: int, val: Vector3) -> void:
	p.v[ch] = p.v[ch] + val


func _copy(p: FighterPose) -> FighterPose:
	var q := FighterPose.new()
	q.assign(p)
	return q


## Hip and chest turn (absolute yaws, rad); pitch and roll are added to the stance's.
func _turn(p: FighterPose, hips: float, spine: float, pitch := 0.0, roll := 0.0, hip_pitch := 0.0, hip_roll := 0.0) -> void:
	_put(p, HIP_ROT, Vector3(_v(st, HIP_ROT).x + hip_pitch, hips, hip_roll))
	_put(p, SPINE, Vector3(_v(st, SPINE).x + pitch, spine, roll))


func _chest(p: FighterPose) -> Transform3D:
	return rig.fk_chest(p.v[HIP_POS], p.v[HIP_ROT], p.v[SPINE])


static func _yaw_of(b: Basis) -> float:
	var f := b * Vector3(0.0, 0.0, 1.0)
	return atan2(f.x, f.z)


## Guard hand at the chin. The offset turns with the chest: when the trunk turns into a cross
## or a hook the guard stays in front of the face instead of the chest turning into the forearm.
func _guard(p: FighterPose, side: int, fwd := 0.15) -> void:
	var head := rig.fk_head(p)
	var sgn := 1.0 if side == 0 else -1.0
	var b := Basis(Vector3.UP, GUARD_TURN * (_yaw_of(_chest(p).basis) - _yaw_of(_chest(st).basis)))
	_put(p, HAND + side, head + b * Vector3(0.08 * sgn, -0.15, fwd))
	_put(p, ELBOW + side, b * Vector3(GUARD_POLE.x * sgn, GUARD_POLE.y, GUARD_POLE.z))


## Arm from its joints: directions of the upper arm and the forearm in the chest's frame
## (x = left, y = up, z = out of the chest).
func _arm(p: FighterPose, side: int, upper: Vector3, fore: Vector3) -> void:
	var ch := _chest(p).basis
	var u := (ch * upper).normalized()
	_put(p, HAND + side, rig.fk_shoulder(p, side) + u * rig.arm_l1[side] + (ch * fore).normalized() * rig.arm_l2[side])
	_put(p, ELBOW + side, u)


## Leg from its joints: directions of the thigh and the shin (model axes).
func _leg(p: FighterPose, side: int, thigh: Vector3, shin: Vector3) -> void:
	var u := thigh.normalized()
	_put(p, FOOT + side, rig.fk_hip(p, side) + u * rig.leg_l1[side] + shin.normalized() * rig.leg_l2[side])
	_put(p, KNEE + side, u)


## Direction `d` as the hips face (x = left, z = ahead of the pelvis) in model axes.
static func _facing(p: FighterPose, d: Vector3) -> Vector3:
	return Basis(Vector3.UP, _v(p, HIP_ROT).y) * d


## Moves the hips (and the feet by their share) until the shoulder / hip joint is `ratio` x the
## limb's length away from `target`.
func _reach(p: FighterPose, target: Vector3, ratio: float, l := -1.0) -> void:
	var kick := _k.is_kick
	var side := _k.side
	if l < 0.0:
		l = (rig.max_leg_reach(side) if kick else rig.max_arm_reach(side)) * ratio
	var total := Vector3.ZERO
	for _i in 6:
		var root := rig.fk_hip(p, side) if kick else rig.fk_shoulder(p, side)
		var d := target - root
		var dist := d.length()
		if dist <= l + 0.001:
			break
		var shift := d / dist * (dist - l)
		shift.y = clampf(shift.y, -0.05, 0.08) if kick else clampf(shift.y, -0.15, 0.03)
		_add(p, HIP_POS, shift)
		total += shift
	var share: Vector2 = StrikeContact.SPEC[_def.id].step
	_add(p, FOOT, Vector3(total.x, 0.0, total.z) * share.x)
	if not kick:
		_add(p, FOOT + 1, Vector3(total.x, 0.0, total.z) * share.y)


## Foot on the ball, turned by `yaw`: heel `lift` m up (the ankle goes with it).
func _on_ball(p: FighterPose, side: int, pitch: float, yaw: float, lift: float, knee: Vector3) -> void:
	_put(p, FOOT_ROT + side, Vector3(pitch, yaw, 0.0))
	_add(p, FOOT + side, Vector3(0.0, lift, 0.0))
	var t := _v(p, TOES)
	if side == 0:
		t.x = -pitch
	else:
		t.y = -pitch
	_put(p, TOES, t)
	_put(p, KNEE + side, knee)


# -----------------------------------------------------------------------------
# Straight punches
# -----------------------------------------------------------------------------

## Snaps out of the shoulder: no wind-up, the hips turn in a little, the lead shoulder rolls up
## to the chin, the rear foot pushes; back on the same line at once.
func _jab(low: bool) -> void:
	var load := _copy(st)
	_add(load, HIP_POS, Vector3(0.0, -0.014 if not low else -0.05, -0.008))
	_add(load, HIP_ROT, Vector3(0.0, 0.05, 0.0))
	_add(load, SPINE, Vector3(0.0, 0.04, 0.0))
	var p := _copy(st)
	_turn(p, -0.80, -0.42, 0.10 + (0.25 if low else 0.0), 0.05, 0.03)
	_add(p, HIP_POS, Vector3(0.0, -0.125 if low else -0.025, 0.06))
	_put(p, NECK, Vector3(chin + 0.14, 0.06, 0.0))
	_put(p, CLAV, Vector3(0.42, 0.5, 0.0))
	_put(p, ELBOW, Vector3(0.5, -1.0, -0.2))
	_put(p, WRIST, Vector3(-1.25, 0.0, 0.0))
	_reach(p, _k.target, 0.97)
	_put(p, HAND, _k.target)
	_guard(p, 1)
	var a := _track(load)
	_key(0.24, a)
	# The contact is stored after the drive key: build it first, add it in order.
	var c := _track(p)
	_key(0.64, _mix(a, c, [0.66, 0.46, 0.34, 0.6, 0.8]), 0.34, 0.66, 1.0)
	c = _contact(p, rig.fk_shoulder(p, 0))
	var f := _copy(p)
	_add(f, HIP_POS, Vector3(0.0, 0.0, 0.014))
	_add(f, SPINE, Vector3(0.02, -0.07, 0.0))
	_add(f, CLAV, Vector3(0.05, 0.0, 0.0))
	_add(f, HAND, Vector3(0.0, 0.0, 0.028))
	_through(1.65, c, f)
	_key(2.22, _mix(_zero, c, [0.86, 0.74, 0.44, 0.6, 0.85]), 0.44, 0.86, 0.8)
	_key(2.52, _mix(_zero, c, [0.44, 0.28, 0.03, 0.15, 0.4]), 0.03, 0.44, 0.3)
	_key(2.92, _zero)


## Rear foot turns, the hip drives through, the shoulder follows and the hand comes last;
## the weight ends over the lead leg and the head off the line.
func _cross(low: bool) -> void:
	var load := _copy(st)
	_add(load, HIP_POS, Vector3(-0.014, -0.028 if not low else -0.06, -0.024))
	_add(load, HIP_ROT, Vector3(0.0, -0.13, 0.0))
	_add(load, SPINE, Vector3(0.0, -0.08, 0.02))
	_add(load, CLAV + 1, Vector3(-0.1, 0.0, 0.0))
	_add(load, HAND + 1, Vector3(-0.01, -0.012, -0.02))
	var p := _copy(st)
	_turn(p, 0.22, 0.31, 0.14 + (0.25 if low else 0.0), -0.06, 0.05)
	_add(p, HIP_POS, Vector3(0.012, -0.135 if low else -0.035, 0.09))
	_put(p, NECK, Vector3(chin + 0.14, -0.08, 0.0))
	_put(p, CLAV + 1, Vector3(0.42, 0.5, 0.0))
	_put(p, ELBOW + 1, Vector3(-0.5, -1.0, -0.2))
	_put(p, WRIST + 1, Vector3(1.25, 0.0, 0.0))
	_on_ball(p, 1, 0.6, -0.1, 0.045, Vector3(0.35, 0.0, 1.0))
	_put(p, KNEE, Vector3(0.0, 0.0, 1.0))
	_reach(p, _k.target, 0.97)
	_put(p, HAND + 1, _k.target)
	_guard(p, 0)
	var a := _track(load)
	_key(0.27, a)
	var c := _track(p)
	_key(0.66, _mix(a, c, [0.72, 0.46, 0.24, 0.6, 0.78]), 0.24, 0.72, 1.0)
	c = _contact(p, rig.fk_shoulder(p, 1))
	var f := _copy(p)
	_add(f, HIP_POS, Vector3(0.0, -0.005, 0.016))
	_add(f, HIP_ROT, Vector3(0.0, 0.05, 0.0))
	_add(f, SPINE, Vector3(0.03, 0.10, 0.0))
	_add(f, HAND + 1, Vector3(0.015, -0.005, 0.034))
	_through(1.65, c, f)
	_key(2.23, _mix(_zero, c, [0.88, 0.78, 0.46, 0.75, 0.9]), 0.46, 0.88, 0.8)
	_key(2.52, _mix(_zero, c, [0.46, 0.30, 0.03, 0.2, 0.42]), 0.03, 0.46, 0.3)
	_key(2.92, _zero)


# -----------------------------------------------------------------------------
# Hooks and uppercut
# -----------------------------------------------------------------------------

## Coils onto the lead leg, then hip, trunk and the bent arm come round in one piece; the
## elbow is up behind the fist, the lead foot pivots.
func _lead_hook(low: bool) -> void:
	var load := _copy(st)
	_add(load, HIP_POS, Vector3(0.024, -0.045 if not low else -0.10, 0.0))
	_add(load, HIP_ROT, Vector3(0.0, 0.24, 0.0))
	_add(load, SPINE, Vector3(0.04 + (0.12 if low else 0.0), 0.16, -0.10))
	_put(load, CLAV, Vector3(-0.05, shrug * 0.6, 0.0))
	_add(load, HAND, Vector3(0.05, -0.05 if low else -0.01, -0.05))
	_put(load, ELBOW, Vector3(0.9, -0.55, -0.35))
	_guard(load, 1)
	var p := _copy(st)
	_turn(p, -1.02, -0.22, 0.06 + (0.22 if low else 0.0), 0.2 if low else 0.06)
	_add(p, HIP_POS, Vector3(0.015, -0.145 if low else -0.045, 0.03))
	_put(p, NECK, Vector3(chin + 0.12, 0.12, 0.0))
	_put(p, CLAV, Vector3(0.24, 0.42, 0.0))
	# Elbow behind the fist: from a low stance the arm comes up a little more.
	_put(p, ELBOW, Vector3(1.0, 0.0 if low else 0.08 + clampf(1.40 - rig.fk_shoulder(st, 0).y, 0.0, 0.1) * 1.6, -0.25))
	_put(p, WRIST, Vector3(-0.35, 0.0, 0.0))
	_on_ball(p, 0, 0.5, -0.85, 0.045, Vector3(-0.45, 0.0, 1.0))
	_reach(p, _k.target, 0.72)
	_put(p, HAND, _k.target)
	_guard(p, 1)
	var a := _track(load)
	_key(0.36, a)
	var c := _track(p)
	# Swinging in from outside: the arm hangs behind the turning trunk, elbow already up.
	var m := _between(load, p, 0.62, 0.44)
	_put(m, CLAV, Vector3(0.08, 0.3, 0.0))
	_put(m, HAND, _k.target + Vector3(0.27, -0.03, -0.27))
	_put(m, ELBOW, Vector3(1.0, -0.15 if not low else -0.4, -0.5))
	_guard(m, 1)
	_key(0.72, _mix(_mix(a, c, [0.62, 0.44, 0.5, 0.6, 0.7]), _track(m), [0.0, 0.0, 1.0, 0.0, 0.0]), 0.4, 0.62, 1.0)
	c = _contact(p, rig.fk_shoulder(p, 0))
	var f := _copy(p)
	_add(f, HIP_ROT, Vector3(0.0, -0.10, 0.0))
	_add(f, SPINE, Vector3(0.0, -0.16, 0.0))
	_add(f, HAND, Vector3(-0.09, -0.012, 0.0))
	_through(1.7, c, f)
	var back := _mix(_zero, c, [0.9, 0.82, 0.5, 0.7, 0.88])
	_key(2.26, back, 0.5, 0.9, 0.8)
	_key(2.54, _mix(_zero, c, [0.46, 0.31, 0.03, 0.2, 0.4]), 0.03, 0.46, 0.3)
	_key(2.92, _zero)


## The same from the back: rear foot and hip drive, the trunk comes round over the lead leg.
func _rear_hook(low: bool) -> void:
	var load := _copy(st)
	_add(load, HIP_POS, Vector3(-0.022, -0.045 if not low else -0.10, -0.028))
	_add(load, HIP_ROT, Vector3(0.0, -0.2, 0.0))
	_add(load, SPINE, Vector3(0.04 + (0.12 if low else 0.0), -0.13, 0.09))
	_put(load, CLAV + 1, Vector3(-0.08, shrug * 0.6, 0.0))
	_add(load, HAND + 1, Vector3(-0.05, -0.05 if low else -0.01, -0.04))
	_put(load, ELBOW + 1, Vector3(-0.9, -0.55, -0.35))
	_guard(load, 0)
	var p := _copy(st)
	_turn(p, 0.30, 0.36, 0.10 + (0.22 if low else 0.0), -0.18 if low else -0.06)
	_add(p, HIP_POS, Vector3(0.0, -0.145 if low else -0.045, 0.06))
	_put(p, NECK, Vector3(chin + 0.12, -0.1, 0.0))
	_put(p, CLAV + 1, Vector3(0.24, 0.42, 0.0))
	_put(p, ELBOW + 1, Vector3(-1.0, 0.0 if low else 0.08, -0.25))
	_put(p, WRIST + 1, Vector3(0.35, 0.0, 0.0))
	_on_ball(p, 1, 0.6, -0.05, 0.045, Vector3(0.4, 0.0, 1.0))
	_reach(p, _k.target, 0.72)
	_put(p, HAND + 1, _k.target)
	_guard(p, 0)
	var a := _track(load)
	_key(0.36, a)
	var c := _track(p)
	var m := _between(load, p, 0.64, 0.44)
	_put(m, CLAV + 1, Vector3(0.08, 0.3, 0.0))
	_arm(m, 1, Vector3(-0.90, -0.16 if not low else -0.42, 0.36), Vector3(0.10, 0.42 if not low else 0.05, 0.90))
	_guard(m, 0)
	_key(0.72, _mix(_mix(a, c, [0.64, 0.44, 0.5, 0.6, 0.72]), _track(m), [0.0, 0.0, 1.0, 0.0, 0.0]), 0.4, 0.64, 1.0)
	c = _contact(p, rig.fk_shoulder(p, 1))
	var f := _copy(p)
	_add(f, HIP_ROT, Vector3(0.0, 0.10, 0.0))
	_add(f, SPINE, Vector3(0.0, 0.16, 0.0))
	_add(f, HAND + 1, Vector3(0.09, -0.02, 0.0))
	_through(1.7, c, f)
	_key(2.25, _mix(_zero, c, [0.9, 0.82, 0.48, 0.7, 0.88]), 0.48, 0.9, 0.8)
	_key(2.52, _mix(_zero, c, [0.46, 0.31, 0.03, 0.2, 0.4]), 0.03, 0.46, 0.3)
	_key(2.92, _zero)


## Dips over the rear leg with the hand at the ribs, then the legs push the hip up and through
## and the fist rises in front of the chest, palm to the face.
func _uppercut() -> void:
	var load := _copy(st)
	_add(load, HIP_POS, Vector3(-0.02, -0.115, -0.01))
	_add(load, HIP_ROT, Vector3(0.05, -0.14, 0.0))
	_add(load, SPINE, Vector3(0.16, -0.06, 0.13))
	_put(load, NECK, Vector3(chin + 0.05, 0.0, 0.0))
	_put(load, CLAV + 1, Vector3(-0.05, -0.05, 0.0))
	_put(load, WRIST + 1, Vector3(-0.9, 0.0, 0.0))
	_arm(load, 1, Vector3(-0.28, -0.95, 0.10), Vector3(0.22, -0.02, 0.97))
	_guard(load, 0)
	var p := _copy(st)
	_turn(p, 0.10, 0.20, 0.02, -0.08, -0.03)
	_add(p, HIP_POS, Vector3(0.0, -0.022, 0.055))
	_put(p, NECK, Vector3(chin + 0.12, -0.06, 0.0))
	_put(p, CLAV + 1, Vector3(0.25, 0.3, 0.0))
	_put(p, ELBOW + 1, Vector3(-0.2, -1.0, -0.1))
	_put(p, WRIST + 1, Vector3(-1.2, 0.0, 0.0))
	_on_ball(p, 1, 0.6, -0.15, 0.045, Vector3(0.2, 0.0, 1.0))
	_reach(p, _k.target, 0.8)
	_put(p, HAND + 1, _k.target)
	_guard(p, 0)
	var a := _track(load)
	_key(0.42, a)
	var c := _track(p)
	var m := _between(load, p, 0.62, 0.46)
	_put(m, CLAV + 1, Vector3(0.1, 0.1, 0.0))
	_arm(m, 1, Vector3(-0.16, -0.86, 0.48), Vector3(0.10, 0.42, 0.90))
	_guard(m, 0)
	_key(0.74, _mix(_mix(a, c, [0.62, 0.46, 0.5, 0.6, 0.7]), _track(m), [0.0, 0.0, 1.0, 0.0, 0.0]), 0.4, 0.62, 1.0)
	c = _contact(p, rig.fk_shoulder(p, 1))
	var f := _copy(p)
	_add(f, HIP_POS, Vector3(0.0, 0.02, 0.01))
	_add(f, SPINE, Vector3(-0.09, 0.08, 0.0))
	_add(f, CLAV + 1, Vector3(0.0, 0.14, 0.0))
	_add(f, HAND + 1, Vector3(0.01, 0.08, -0.01))
	_through(1.7, c, f)
	_key(2.26, _mix(_zero, c, [0.86, 0.78, 0.48, 0.7, 0.86]), 0.48, 0.86, 0.8)
	_key(2.54, _mix(_zero, c, [0.44, 0.29, 0.03, 0.2, 0.4]), 0.03, 0.44, 0.3)
	_key(2.92, _zero)


# -----------------------------------------------------------------------------
# Elbow and superman punch
# -----------------------------------------------------------------------------

## Rear elbow across: the arm folds, the elbow comes up to the side, hips and shoulders turn
## it through the target; the hand stays at the own chest.
func _elbow() -> void:
	# He only lifts the elbow out of the guard, hardly winding up: the arm has eight frames.
	var load := _copy(st)
	_add(load, HIP_POS, Vector3(-0.006, -0.035, -0.006))
	_add(load, HIP_ROT, Vector3(0.0, -0.05, 0.0))
	_add(load, SPINE, Vector3(0.02, -0.03, 0.05))
	_put(load, CLAV + 1, Vector3(0.05, 0.25, 0.0))
	_arm(load, 1, Vector3(-0.66, -0.52, 0.62), Vector3(0.40, 0.58, 0.62))
	_put(load, WRIST + 1, Vector3(0.3, 0.0, 0.0))
	_guard(load, 0)
	# Then the legs push up and the trunk throws the folded arm round.
	var p := _copy(st)
	_turn(p, 0.29, 0.46, 0.08, -0.08, 0.02)
	_add(p, HIP_POS, Vector3(0.0, 0.012, 0.10))
	_put(p, NECK, Vector3(chin + 0.1, -0.1, 0.0))
	_put(p, CLAV + 1, Vector3(0.4, 0.6, 0.0))
	_on_ball(p, 1, 0.6, -0.05, 0.045, Vector3(0.4, 0.0, 1.0))
	# The shoulder stands exactly an upper arm away from the target.
	_reach(p, _k.target, 1.0, rig.arm_l1[1])
	_fold(p, _k.target, Vector3(0.72, -0.05, -0.55))
	_put(p, WRIST + 1, Vector3(0.4, 0.0, 0.0))
	_guard(p, 0)
	var a := _track(load)
	_key(0.28, a)
	var c := _track(p)
	_key(0.66, _mix(a, c, [0.50, 0.36, 0.40, 0.55, 0.7]), 0.36, 0.50, 1.0)
	c = _contact(p, rig.fk_shoulder(p, 1))
	# The elbow cuts on across him at the height at which it came in, and is only stopped in the
	# recovery: within the active phase the arm would have one frame for it.
	var f := _copy(p)
	_add(f, HIP_ROT, Vector3(0.0, 0.06, 0.0))
	_add(f, SPINE, Vector3(0.0, 0.10, 0.0))
	var d := (_k.target - _k.root).normalized()
	_fold(f, rig.fk_shoulder(f, 1) + Basis(Vector3.UP, ELBOW_THROUGH) * Vector3(d.x, d.y * 0.8, d.z), Vector3(0.55, -0.40, -0.55))
	_through(2.12, c, f)
	_key(2.42, _mix(_zero, c, [0.80, 0.66, 0.46, 0.66, 0.8]), 0.46, 0.8, 0.7)
	_key(2.70, _mix(_zero, c, [0.36, 0.24, 0.06, 0.2, 0.32]), 0.06, 0.36, 0.2)
	_key(3.0, _zero)


## Folded rear arm: the point of the elbow at `at`, the forearm along `fore` (model axes).
func _fold(p: FighterPose, at: Vector3, fore: Vector3) -> void:
	var sh := rig.fk_shoulder(p, 1)
	_put(p, HAND + 1, sh + (at - sh).normalized() * rig.arm_l1[1] + fore.normalized() * rig.arm_l2[1])
	_put(p, ELBOW + 1, (at - sh).normalized())


## Leaping cross: loads the lead leg, the rear knee comes up as if to kick, he pushes off, and
## in the air the rear leg kicks back while the hand goes out; lands lead foot first.
func _superman() -> void:
	var load := _copy(st)
	_add(load, HIP_POS, Vector3(0.02, -0.10, 0.03))
	_add(load, SPINE, Vector3(0.12, 0.0, 0.0))
	_on_ball(load, 1, 0.55, -0.4, 0.05, Vector3(-0.2, 0.0, 1.0))
	_guard(load, 0, 0.17)
	var fake := _copy(st)
	_add(fake, HIP_POS, Vector3(0.03, 0.03, 0.08))
	_add(fake, HIP_ROT, Vector3(-0.04, 0.34, 0.0))
	_add(fake, SPINE, Vector3(0.04, -0.34, 0.04))
	_leg(fake, 1, Vector3(-0.05, -0.12, 1.0), Vector3(0.0, -1.0, -0.42))
	_put(fake, FOOT_ROT + 1, Vector3(0.4, 0.0, 0.0))
	_put(fake, MISC, Vector3(0.9, 0.0, 0.7))
	_on_ball(fake, 0, 0.45, -0.1, 0.05, Vector3(0.0, 0.0, 1.0))
	_put(fake, CLAV + 1, Vector3(-0.1, shrug, 0.0))
	_guard(fake, 0, 0.18)
	var p := _copy(st)
	_add(p, HIP_POS, Vector3(0.0, 0.07, 0.12))
	_turn(p, 0.29, 0.36, 0.12, -0.06, 0.22)
	_put(p, NECK, Vector3(chin + 0.1, -0.08, 0.0))
	_put(p, CLAV + 1, Vector3(0.45, 0.5, 0.0))
	_put(p, ELBOW + 1, Vector3(-0.6, -1.0, -0.2))
	_put(p, WRIST + 1, Vector3(1.25, 0.0, 0.0))
	_reach(p, _k.target, 0.98)
	_put(p, HAND + 1, _k.target)
	_leg(p, 1, Vector3(-0.10, -0.80, -0.60), Vector3(-0.05, -0.22, -0.97))
	_put(p, FOOT_ROT + 1, Vector3(0.7, 0.0, 0.0))
	_leg(p, 0, Vector3(0.10, -0.90, 0.42), Vector3(0.05, -0.92, -0.38))
	_put(p, FOOT_ROT, Vector3(0.45, 0.0, 0.0))
	_put(p, MISC, Vector3(0.9, 0.0, 0.85))
	_guard(p, 0)
	# In the air: the hip opens, the hand is still cocked at the ear.
	var air := _between(fake, p, 0.55, 0.12)
	_add(air, HIP_POS, Vector3(0.0, 0.035, 0.0))
	_leg(air, 1, Vector3(-0.08, -0.88, 0.30), Vector3(-0.03, -0.45, -0.88))
	_leg(air, 0, Vector3(0.08, -0.96, 0.16), Vector3(0.03, -0.96, -0.24))
	_put(air, FOOT_ROT, Vector3(0.6, -0.05, 0.0))
	_put(air, FOOT_ROT + 1, Vector3(0.6, 0.0, 0.0))
	_put(air, MISC, Vector3(0.9, 0.0, 0.8))
	_put(air, CLAV + 1, Vector3(-0.12, 0.3, 0.0))
	_arm(air, 1, Vector3(-0.80, -0.42, -0.10), Vector3(0.42, 0.72, 0.55))
	_guard(air, 0, 0.17)
	_key(0.2, _track(load))
	_key(0.5, _track(fake), 0.0, 0.2)
	_key(0.78, _track(air), 0.15, 0.6)
	var c := _contact(p, rig.fk_shoulder(p, 1))
	var f := _copy(p)
	_add(f, HIP_POS, Vector3(0.0, -0.03, 0.01))
	_add(f, SPINE, Vector3(0.05, 0.10, 0.0))
	_add(f, HAND + 1, Vector3(0.02, -0.02, 0.02))
	_leg(f, 0, Vector3(0.10, -0.92, 0.38), Vector3(0.05, -0.99, -0.12))
	_through(1.7, c, f)
	# Landing: the lead foot takes the weight, the rear one steps down behind.
	var land := _copy(st)
	_add(land, HIP_POS, Vector3(0.0, -0.085, 0.10))
	_add(land, HIP_ROT, Vector3(0.10, 0.45, 0.0))
	_add(land, SPINE, Vector3(0.14, 0.18, 0.0))
	_put(land, FOOT + 1, _v(st, FOOT + 1) + Vector3(0.0, 0.10, 0.10))
	_put(land, FOOT_ROT + 1, Vector3(0.7, -0.5, 0.0))
	_guard(land, 0, 0.16)
	_guard(land, 1, 0.20)
	_key(2.28, _track(land), 0.1, 0.4)
	var rest := _copy(st)
	_add(rest, HIP_POS, Vector3(0.0, -0.05, 0.04))
	_add(rest, SPINE, Vector3(0.06, 0.05, 0.0))
	_key(2.6, _track(rest))
	_key(3.0, _zero)


# -----------------------------------------------------------------------------
# Kicks
# -----------------------------------------------------------------------------

## Rear-leg roundhouse to leg, body or head. The lead foot steps out and turns, the knee comes
## up and round with the heel at the backside, the hip rolls over and the shin whips across;
## the leg folds again before it is set down. The rear arm swings back against the kick.
func _roundhouse(id: StringName) -> void:
	# 0 = leg, 0.6 = body, 1 = head.
	var hi := 0.0 if id == &"leg_kick" else (0.6 if id == &"body_kick" else 1.0)
	var p := _copy(st)
	_put(p, HIP_ROT, Vector3(_v(st, HIP_ROT).x - 0.05 - 0.1 * hi, 0.74 + 0.55 * hi, -0.2 - 0.65 * hi))
	_put(p, SPINE, Vector3(-0.08 - 0.17 * hi, -0.5 - 0.25 * hi, 0.14 + 0.24 * hi))
	_add(p, HIP_POS, Vector3(0.0, 0.015 + 0.045 * hi, 0.1))
	_put(p, NECK, Vector3(chin + 0.05, 0.0, 0.0))
	# Support foot on the ball, heel to the target.
	var fy := 1.15 + 0.7 * hi
	_add(p, FOOT, Vector3(0.04, 0.0, 0.0))
	_on_ball(p, 0, 0.22, fy, 0.02, Vector3(sin(fy), 0.0, cos(fy)).lerp(Vector3(0, 0, 1), 0.3))
	# Knee turned over; at head height it points sideways and the leg lies flat.
	_put(p, KNEE + 1, Vector3(1.0, 0.25 + 0.6 * hi - 2.1 * maxf(hi - 0.6, 0.0), 0.1))
	var turn := -(0.5 if hi < 1.0 else 1.0)
	_put(p, FOOT_ROT + 1, Vector3(0.65, 0.0, turn))
	_put(p, MISC, Vector3(0.85, 0.0, 1.0))
	_reach(p, _k.target, 0.97 - 0.01 * hi)
	_put(p, FOOT + 1, _k.target)
	_kick_arms(p, Vector3(-0.3, -0.4 + 0.06 * hi, -0.4))
	var foot0 := _v(p, FOOT)
	var hip0 := _v(p, HIP_POS)

	# Step: the weight goes onto the lead foot, which is set out and turned already.
	var load := _copy(st)
	_add(load, HIP_POS, Vector3(0.035, -0.02, 0.35 * (hip0.z - _v(st, HIP_POS).z)))
	_put(load, HIP_ROT, _v(st, HIP_ROT) + Vector3(0.0, 0.30, 0.0))
	_add(load, SPINE, Vector3(0.04, -0.12, 0.0))
	_put(load, FOOT, Vector3(foot0.x, _v(st, FOOT).y + 0.01, foot0.z))
	_put(load, FOOT_ROT, Vector3(0.08, 0.45 + 0.25 * hi, 0.0))
	_put(load, KNEE, Vector3(0.45, 0.0, 1.0))
	_on_ball(load, 1, 0.62, -0.45, 0.055, Vector3(-0.1, 0.0, 1.0))
	_guard(load, 0, 0.16)
	# Knee up and round, heel at the backside.
	var knee := _copy(p)
	_put(knee, HIP_POS, _v(st, HIP_POS).lerp(hip0, 0.7) + Vector3(0.01, 0.0, 0.0))
	_put(knee, HIP_ROT, _v(st, HIP_ROT).lerp(_v(p, HIP_ROT), 0.52))
	_put(knee, SPINE, _v(st, SPINE).lerp(_v(p, SPINE), 0.5))
	_put(knee, FOOT_ROT, Vector3(0.18, lerpf(_v(st, FOOT_ROT).y, fy, 0.62), 0.0))
	_put(knee, KNEE, _v(st, KNEE).lerp(_v(p, KNEE), 0.6))
	var up: float = [-0.62, -0.16, 0.12][0 if hi == 0.0 else (1 if hi < 1.0 else 2)]
	_leg(knee, 1, Vector3(-0.42, up, 0.80), Vector3(-0.42, -0.50 - 0.25 * hi, -0.72 + 0.15 * hi))
	_put(knee, FOOT_ROT + 1, Vector3(0.55, 0.0, turn * 0.4))
	_put(knee, MISC, Vector3(0.88, 0.0, 0.85))
	_kick_arms(knee, Vector3(-0.30, -0.16, 0.16))
	# The hip rolls over: the knee points at the target, the shin still hangs behind.
	var whip := _copy(p)
	_put(whip, HIP_POS, _v(st, HIP_POS).lerp(hip0, 0.93))
	_put(whip, HIP_ROT, _v(st, HIP_ROT).lerp(_v(p, HIP_ROT), 0.86))
	_put(whip, SPINE, _v(st, SPINE).lerp(_v(p, SPINE), 0.84))
	_put(whip, FOOT_ROT, Vector3(0.22, lerpf(_v(st, FOOT_ROT).y, fy, 0.9), 0.0))
	var to := (_k.target - rig.fk_hip(whip, 1)).normalized()
	if id == &"body_kick":
		# Up into the ribs from below: under the elbow, not through the arm.
		_leg(whip, 1, Vector3(to.x - 0.02, to.y - 0.10, to.z), Vector3(-0.84, -0.42, 0.24))
	else:
		_leg(whip, 1, Vector3(to.x + 0.02, to.y + 0.10, to.z), Vector3(-0.86, to.y * 0.9, 0.28))
	_put(whip, FOOT_ROT + 1, Vector3(0.65, 0.0, turn * 0.8))
	_kick_arms(whip, Vector3(-0.34, -0.36, -0.12))
	_key(0.24, _track(load), 0.0, 0.35, 1.0)
	_key(0.58, _track(knee), 0.10, 0.7, 1.0)
	_key(0.82, _track(whip), 0.45, 0.93, 1.0)
	var c := _contact(p, rig.fk_hip(p, 1))
	# Through the target: the hip turns on, the leg follows it across.
	var f := _copy(p)
	_add(f, HIP_ROT, Vector3(0.0, 0.16, 0.0))
	_add(f, SPINE, Vector3(0.0, -0.05, 0.0))
	_add(f, FOOT + 1, Vector3(0.13, -0.03, -0.04))
	_through(1.75, c, f)
	# Folds back the way it came and is set down.
	var fold := _copy(p)
	_put(fold, HIP_POS, _v(st, HIP_POS).lerp(hip0, 0.72))
	_put(fold, HIP_ROT, _v(st, HIP_ROT).lerp(_v(p, HIP_ROT), 0.55))
	_put(fold, SPINE, _v(st, SPINE).lerp(_v(p, SPINE), 0.5))
	_put(fold, FOOT_ROT, Vector3(0.16, lerpf(_v(st, FOOT_ROT).y, fy, 0.6), 0.0))
	_put(fold, KNEE, _v(st, KNEE).lerp(_v(p, KNEE), 0.55))
	_leg(fold, 1, Vector3(-0.22, up * 0.7 - 0.12, 0.92), Vector3(-0.46, -0.86, -0.20))
	_put(fold, FOOT_ROT + 1, Vector3(0.45, 0.0, turn * 0.3))
	_put(fold, MISC, Vector3(0.88, 0.0, 0.8))
	_kick_arms(fold, Vector3(-0.28, -0.22, 0.06))
	_key(2.34, _track(fold), 0.12, 0.7, 0.9)
	_key(2.74, _track(_set_down(0.32)), 0.0, 0.25, 0.35)
	_key(3.0, _zero)


## Arms of a roundhouse: the rear hand at `at` (chest's frame, from the chest), the lead glove
## at the chin.
func _kick_arms(p: FighterPose, at: Vector3) -> void:
	var ch := _chest(p)
	_put(p, HAND + 1, ch * at)
	_put(p, ELBOW + 1, ch.basis * Vector3(-0.5, -0.35, -0.8))
	_put(p, WRIST + 1, Vector3.ZERO)
	_put(p, CLAV, Vector3(0.25, shrug + 0.2, 0.0))
	_guard(p, 0, 0.13)


## The kicking foot comes down behind on its ball; `w` = how much of the kick's step and turn
## the lead foot still has.
func _set_down(w: float) -> FighterPose:
	var p := _copy(st)
	_add(p, HIP_POS, Vector3(0.01, -0.02, 0.05))
	_add(p, HIP_ROT, Vector3(0.0, 0.22, 0.0))
	_add(p, SPINE, Vector3(0.04, -0.08, 0.0))
	_put(p, FOOT, _v(st, FOOT) + _k.feet[0] * w + Vector3(0.0, 0.012, 0.0))
	_put(p, FOOT_ROT, _v(st, FOOT_ROT) + Vector3(0.05, 0.9 * w, 0.0))
	_add(p, FOOT + 1, Vector3(-0.02, 0.045, 0.05))
	_put(p, FOOT_ROT + 1, Vector3(0.55, -0.65, 0.0))
	_put(p, TOES, Vector3(-0.05, -0.55, 0.0))
	_guard(p, 0, 0.16)
	_guard(p, 1, 0.16)
	return p


## Push kick: knee to the chest, then the hips drive the sole straight into the belly.
func _front_kick() -> void:
	var load := _copy(st)
	_add(load, HIP_POS, Vector3(0.045, -0.015, 0.06))
	_add(load, HIP_ROT, Vector3(0.0, 0.22, 0.0))
	_add(load, SPINE, Vector3(0.04, -0.10, 0.0))
	_on_ball(load, 1, 0.62, -0.4, 0.055, Vector3(-0.1, 0.0, 1.0))
	_guard(load, 0, 0.17)
	var up := _copy(st)
	_add(up, HIP_POS, Vector3(0.05, 0.015, 0.10))
	_put(up, HIP_ROT, Vector3(-0.14, -0.02, 0.0))
	_put(up, SPINE, Vector3(0.10, -0.32, 0.0))
	_leg(up, 1, Vector3(0.0, 0.42, 0.90), Vector3(0.02, -0.98, 0.10))
	_put(up, FOOT_ROT + 1, Vector3(-0.15, 0.0, 0.0))
	_put(up, MISC, Vector3(0.9, 0.0, 0.9))
	_on_ball(up, 0, 0.10, 0.12, 0.0, Vector3(0.1, 0.0, 1.0))
	_guard(up, 0, 0.17)
	_guard(up, 1, 0.14)
	var p := _copy(st)
	_put(p, HIP_ROT, Vector3(_v(st, HIP_ROT).x - 0.34, 0.29, 0.0))
	_put(p, SPINE, Vector3(0.04, -0.45, 0.0))
	_add(p, HIP_POS, Vector3(0.03, 0.02, 0.14))
	_put(p, NECK, Vector3(chin + 0.05, 0.0, 0.0))
	_put(p, KNEE + 1, Vector3(-0.15, 1.0, 0.1))
	_put(p, FOOT_ROT + 1, Vector3(0.22, 0.0, 0.0))
	_put(p, MISC, Vector3(0.9, 0.0, 1.0))
	_on_ball(p, 0, 0.25, 0.45, 0.02, Vector3(0.3, 0.0, 1.0))
	_reach(p, _k.target, 0.97)
	_put(p, FOOT + 1, _k.target)
	_balance_arm(p)
	_guard(p, 0, 0.14)
	var a := _track(up)
	var c := _track(p)
	_key(0.24, _track(load), 0.0, 0.2, 0.0)
	_key(0.60, a, 0.05, 0.4, 0.5)
	_key(0.84, _mix(a, c, [0.55, 0.5, 0.5, 0.5, 0.8, 0.44]), 0.44, 0.7, 1.0)
	c = _contact(p, rig.fk_hip(p, 1))
	var f := _copy(p)
	_add(f, HIP_POS, Vector3(0.0, 0.005, 0.03))
	_add(f, HIP_ROT, Vector3(-0.05, 0.05, 0.0))
	_add(f, FOOT + 1, Vector3(0.0, 0.0, 0.06))
	_through(1.8, c, f)
	var fold := _copy(up)
	_add(fold, HIP_POS, Vector3(-0.01, -0.015, 0.02))
	_leg(fold, 1, Vector3(-0.04, 0.02, 1.0), Vector3(-0.02, -0.98, -0.12))
	_key(2.36, _track(fold), 0.05, 0.5, 0.7)
	_key(2.76, _track(_set_down(0.25)), 0.0, 0.15, 0.25)
	_key(3.0, _zero)


## Rear arm out and down for balance.
func _balance_arm(p: FighterPose) -> void:
	var ch := _chest(p)
	_put(p, HAND + 1, ch * Vector3(-0.3, -0.25, 0.05))
	_put(p, ELBOW + 1, ch.basis * Vector3(-0.6, -0.3, -1.0))


## Spinning back kick over the right shoulder: the lead foot steps across, the back turns to
## the target and the head looks round, the heel drives straight back; he turns on the same way
## and lands in his stance, facing the opponent again.
func _spin_kick() -> void:
	var y0 := _v(st, HIP_ROT).y
	var step := _copy(st)
	_add(step, HIP_POS, Vector3(0.0, -0.045, 0.08))
	_put(step, HIP_ROT, Vector3(0.12, -1.25, 0.0))
	_put(step, SPINE, Vector3(0.16, -0.40, 0.0))
	_put(step, NECK, Vector3(chin, -0.20, 0.0))
	_put(step, FOOT, Vector3(-0.06, PoseLibrary.ANKLE_Y + 0.02, 0.24))
	_put(step, FOOT_ROT, Vector3(0.15, -1.15, 0.0))
	_put(step, KNEE, Vector3(-0.8, 0.0, 0.4))
	_on_ball(step, 1, 0.55, -1.0, 0.045, Vector3(-0.8, 0.0, 0.5))
	_hug(step)
	# Back to the target, knee chambered, looking over the shoulder. (Leg directions as the hips
	# face, x = left: the kicking leg stays on its own side of the standing leg all the way.)
	var turn := _copy(step)
	_put(turn, HIP_POS, _v(st, HIP_POS) + Vector3(-0.02, -0.02, 0.14))
	_put(turn, HIP_ROT, Vector3(0.28, -2.55, 0.0))
	_put(turn, SPINE, Vector3(0.24, -0.30, 0.0))
	_put(turn, NECK, Vector3(0.05, -4.20, 0.0))
	_put(turn, FOOT, Vector3(-0.09, PoseLibrary.ANKLE_Y + 0.02, 0.24))
	_put(turn, FOOT_ROT, Vector3(0.22, -2.25, 0.0))
	_put(turn, KNEE, Vector3(-0.8, 0.0, -0.4))
	_leg(turn, 1, _facing(turn, Vector3(-0.08, -0.72, 0.69)), _facing(turn, Vector3(0.0, -0.70, -0.70)))
	_put(turn, FOOT_ROT + 1, Vector3(-0.15, 0.0, 0.0))
	_put(turn, MISC, Vector3(0.75, 0.0, 0.9))
	_put(turn, TOES, Vector3(-0.22, 0.0, 0.0))
	_hug(turn)
	var p := _copy(turn)
	_put(p, HIP_ROT, Vector3(0.62, -3.35, 0.0))
	_put(p, SPINE, Vector3(0.3, 0.25, 0.0))
	_put(p, NECK, Vector3(0.0, -4.70, 0.0))
	_add(p, HIP_POS, Vector3(0.02, 0.05, 0.08))
	_put(p, FOOT_ROT, Vector3(0.22, -3.0, 0.0))
	_put(p, KNEE, Vector3(-0.15, 0.0, -1.0))
	_put(p, KNEE + 1, Vector3(-0.35, -0.95, -0.2))
	_put(p, FOOT_ROT + 1, Vector3(-0.40, 0.0, 0.0))
	_put(p, MISC, Vector3(0.75, 0.0, 1.0))
	_reach(p, _k.target, 0.96)
	_put(p, FOOT + 1, _k.target)
	_hug(p)
	# The knee passes under the hip beside the standing knee, the heel already drawn up behind.
	var pass_by := _between(turn, p, 0.62, 0.6)
	_leg(pass_by, 1, _facing(pass_by, Vector3(-0.10, -0.98, -0.14)), _facing(pass_by, Vector3(0.05, 0.12, -1.0)))
	_hug(pass_by)
	_key(0.24, _track(step), 0.0, 0.2, 0.3)
	_key(0.60, _track(turn), 0.05, 0.5, 0.7)
	_key(0.84, _track(pass_by), 0.42, 0.75, 0.9)
	var c := _contact(p, rig.fk_hip(p, 1))
	var f := _copy(p)
	_add(f, HIP_POS, Vector3(0.0, 0.005, 0.02))
	_add(f, FOOT + 1, Vector3(0.0, 0.0, 0.05))
	_through(1.8, c, f)
	# On round: the knee drops beside the standing leg, the heel is drawn in and the leg goes with
	# the turning hips, past the front to its place behind.
	var fold := _copy(p)
	_put(fold, HIP_POS, _v(st, HIP_POS) + Vector3(-0.01, 0.0, 0.15))
	_put(fold, HIP_ROT, Vector3(0.24, -4.35, 0.0))
	_put(fold, SPINE, Vector3(0.18, -0.12, 0.0))
	_put(fold, NECK, Vector3(0.1, -5.90, 0.0))
	_put(fold, FOOT, Vector3(0.02, PoseLibrary.ANKLE_Y + 0.02, 0.26))
	_put(fold, FOOT_ROT, Vector3(0.22, -4.2, 0.0))
	_put(fold, KNEE, Vector3(0.9, 0.0, -0.3))
	_leg(fold, 1, _facing(fold, Vector3(-0.35, -0.93, -0.10)), _facing(fold, Vector3(-0.10, -0.60, -0.80)))
	_put(fold, KNEE + 1, _facing(fold, Vector3(-0.2, -0.5, 0.8)))
	_put(fold, MISC, Vector3(0.6, 0.0, 0.9))
	_hug(fold)
	_key(2.30, _track(fold), 0.1, 0.4, 0.5)
	var down := _copy(st)
	_add(down, HIP_POS, Vector3(0.0, -0.05, 0.05))
	_put(down, HIP_ROT, Vector3(0.12, y0 - TAU + 0.42, 0.0))
	_add(down, SPINE, Vector3(0.06, 0.06, 0.0))
	_put(down, NECK, Vector3(chin, -TAU, 0.0))
	_put(down, FOOT_ROT, Vector3(0.1, _v(st, FOOT_ROT).y - TAU + 0.45, 0.0))
	_put(down, FOOT_ROT + 1, Vector3(0.55, -0.4, 0.0))
	_add(down, FOOT + 1, Vector3(-0.05, 0.06, 0.10))
	_put(down, TOES, Vector3(-0.1, -0.55, 0.0))
	_hug(down)
	_key(2.70, _track(down), 0.0, 0.1, 0.1)
	var end := _zero.duplicate()
	end[HIP_ROT] = Vector3(0.0, -TAU, 0.0)
	end[FOOT_ROT] = Vector3(0.0, -TAU, 0.0)
	end[NECK] = Vector3(0.0, -TAU, 0.0)
	_key(3.0, end)


## Both gloves tight at the chest, carried round by it.
func _hug(p: FighterPose) -> void:
	var ch := _chest(p)
	for s in 2:
		_put(p, HAND + s, ch * (_st_track[HAND + s] + Vector3(0.0, -0.06, -0.04)))
		_put(p, ELBOW + s, ch.basis * _st_track[ELBOW + s])


## Pose with the hips `hips` and the trunk `trunk` of the way from `a` to `b` (legs with the
## hips); the arms are left to the caller.
func _between(a: FighterPose, b: FighterPose, hips: float, trunk: float) -> FighterPose:
	var p := FighterPose.new()
	p.lerp_poses(a, b, hips)
	for ch: int in [SPINE, NECK, CLAV, CLAV + 1]:
		_put(p, ch, _v(a, ch).lerp(_v(b, ch), trunk))
	return p
