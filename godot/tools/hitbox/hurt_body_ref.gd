class_name HurtBodyRef
extends RefCounted
## Reference hurt-volume points measured on the RENDERED skeleton of a FighterVisual (tools and
## tests only, never used by the simulation). Each HurtProxy point is attached to a bone of the
## Quaternius mannequin: its rest-pose model-space position (HurtProxy.REST_POINTS) is turned
## into a bone-local offset once, then every frame the point follows that bone's current pose.
## Points are written in the frame given to measure() (world, or the Fighter node's local
## frame), so they compare 1:1 with HurtVolumes / HurtProxy output.
##
## The bone poses are composed from the skeleton's LOCAL poses (Skeleton3D global poses only
## refresh once per frame in Godot 4.8 and headless tests pose many times per frame).

## Bone of each point (index = HurtProxy.P_*).
const BONES: Array[String] = [
	"Head", "Head", "neck_01", "Head", "spine_03", "spine_03", "pelvis", "spine_02",
	"thigh_l", "calf_l", "foot_l", "thigh_r", "calf_r", "foot_r",
	"upperarm_l", "lowerarm_l", "hand_l", "upperarm_r", "lowerarm_r", "hand_r",
]

var _bone := PackedInt32Array()
var _off := PackedVector3Array()
var _parent := PackedInt32Array()
var _skel_xf := Transform3D.IDENTITY
var _poses: Array[Transform3D] = []
var _done := PackedByteArray()


func setup(v: FighterVisual) -> void:
	var sk := v.skeleton
	_bone.resize(BONES.size())
	_off.resize(BONES.size())
	for i in BONES.size():
		var b := sk.find_bone(BONES[i])
		assert(b >= 0, "bone %s" % BONES[i])
		_bone[i] = b
		var rest: Vector3 = HurtProxy.REST_POINTS[i]
		if i == HurtProxy.P_FIST_L or i == HurtProxy.P_FIST_R:
			# Glove centre: FIST_OFFSET along the hand (same as FighterRig.fist_pos).
			_off[i] = Vector3(0.0, FighterRig.FIST_OFFSET, 0.0)
		elif rest.is_finite():
			_off[i] = v.rig.rest_g[b].affine_inverse() * rest
		else:
			_off[i] = Vector3.ZERO  # the bone origin itself (joint)
	_parent.resize(sk.get_bone_count())
	for b in sk.get_bone_count():
		_parent[b] = sk.get_bone_parent(b)
	_poses.resize(sk.get_bone_count())
	_done.resize(sk.get_bone_count())
	# Skeleton frame inside the model root (the glTF may put nodes between them).
	_skel_xf = Transform3D.IDENTITY
	var n: Node = sk
	while n != null and n != v.model:
		if n is Node3D:
			_skel_xf = (n as Node3D).transform * _skel_xf
		n = n.get_parent()


## Writes the reference points into `out` (resized to HurtProxy.COUNT) in the frame
## `frame_xf` * visual: pass the Fighter node's transform for world space, IDENTITY for the
## fighter-local (node) frame.
func measure(v: FighterVisual, frame_xf: Transform3D, out: PackedVector3Array) -> void:
	var sk := v.skeleton
	_done.fill(0)
	var xf := frame_xf * v.transform * v.model.transform * _skel_xf
	out.resize(HurtProxy.COUNT)
	for i in HurtProxy.COUNT:
		out[i] = xf * (_global(sk, _bone[i]) * _off[i])


func _global(sk: Skeleton3D, b: int) -> Transform3D:
	if _done[b] != 0:
		return _poses[b]
	var t := sk.get_bone_pose(b)
	var p := _parent[b]
	if p >= 0:
		t = _global(sk, p) * t
	_poses[b] = t
	_done[b] = 1
	return t
