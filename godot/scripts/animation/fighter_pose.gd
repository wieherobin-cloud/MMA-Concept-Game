class_name FighterPose
extends RefCounted
## A full-body pose expressed as GOALS in model space (the character's own frame at height
## scale 1: x = fighter's LEFT, y = up, z = forward, metres), not as joint angles.
## FighterRig turns it into bone rotations (spine FK + analytic two-bone IK for the limbs).
##
## Every channel is a Vector3 stored in one PackedVector3Array so poses can be blended,
## added and copied generically without allocating. Euler channels are radians,
## Basis.from_euler order YXZ (x = pitch, + leans forward / tips the toes down;
## y = yaw, + turns to the fighter's left; z = roll, + lifts the LEFT side).

## Pelvis position (absolute) and rotation (relative to the rest pose, model axes).
const HIP_POS := 0
const HIP_ROT := 1
## Extra rotation of the spine (total over spine_01..03, in the pelvis frame).
const SPINE_ROT := 2
## Extra head/neck rotation on top of the gaze stabilisation.
const NECK_ROT := 3
## Clavicles: x = protraction (shoulder forward), y = elevation (shoulder up). z unused.
const CLAV_L := 4
const CLAV_R := 5
## Fist centres (absolute IK goals) and elbow pole directions.
const HAND_L := 6
const HAND_R := 7
const ELBOW_L := 8
const ELBOW_R := 9
## Wrist: x = pronation twist about the forearm, y = flex, z = deviation.
const WRIST_L := 10
const WRIST_R := 11
## Ankle positions (absolute IK goals) and knee pole directions.
const FOOT_L := 12
const FOOT_R := 13
const KNEE_L := 14
const KNEE_R := 15
## Foot rotation: x = pitch (+ toes down), y = yaw (+ toes turn to the fighter's left),
## z = roll. Absolute in model axes for planted feet.
const FOOT_L_ROT := 16
const FOOT_R_ROT := 17
## Misc scalars: x = gaze stabilisation (0..1), y = left foot follows the shin (0 planted,
## 1 pointed like a kicking foot), z = same for the right foot.
const MISC := 18
## Additive torso layer (idle / locomotion bob / hit reactions). The guard hands ride along
## with the chest when these move (see FighterRig.apply).
const ADD_HIP_POS := 19
const ADD_HIP_ROT := 20
const ADD_SPINE_ROT := 21
## Ball (toes) bend for planted feet with a raised heel: x = left, y = right.
const TOES := 22
const COUNT := 23

var v := PackedVector3Array()


func _init() -> void:
	v.resize(COUNT)


func copy_from(o: FighterPose) -> void:
	v = o.v.duplicate()


## Copy (hot path). Packed arrays are shared by reference in GDScript, so `v = o.v` would
## alias the two poses; duplicate() is one native copy of 23 vectors (measured 0.11 us vs
## 2.7 us for the element loop) at the price of a 276-byte allocation.
func assign(o: FighterPose) -> void:
	v = o.v.duplicate()


## self = a + (b - a) * t
func lerp_poses(a: FighterPose, b: FighterPose, t: float) -> void:
	for i in COUNT:
		v[i] = a.v[i].lerp(b.v[i], t)


## self += (b - a) * w  (adds the difference of two poses as a delta)
func add_delta(a: FighterPose, b: FighterPose, w: float) -> void:
	if w == 0.0:
		return
	for i in COUNT:
		v[i] += (b.v[i] - a.v[i]) * w


## self += d * w  (d is itself a delta pose)
func add_scaled(d: FighterPose, w: float) -> void:
	if w == 0.0:
		return
	for i in COUNT:
		v[i] += d.v[i] * w


func set_zero() -> void:
	for i in COUNT:
		v[i] = Vector3.ZERO


## self = a - b
func diff(a: FighterPose, b: FighterPose) -> void:
	for i in COUNT:
		v[i] = a.v[i] - b.v[i]
