class_name UalClipSampler
extends RefCounted
## Plays Quaternius "Universal Animation Library 1" clips (CC0, assets/animations/ual1/) on
## the fighter skeleton by MANUAL SAMPLING (no AnimationPlayer / AnimationTree): every
## frame `sample()` reads the clip's bone tracks at time t and writes bone poses, so the
## result can be post-processed (IK overrides, FighterPose goal extraction) in the same
## frame before rendering.
##
## Bone names: the library skeleton ("Mannequin") and Superhero_Male_FullBody use the SAME
## 65 UE5-mannequin bone names (root, pelvis, spine_01..03, neck_01, Head, clavicle_l, ...),
## so no BoneMap / SkeletonProfileHumanoid retarget is needed (it would rename the bones and
## break FighterRig). The rest poses differ (proportions, a few degrees of rest rotation),
## so rotations are transferred as MODEL-SPACE deltas from the rest pose:
##   q_target = (Rt_parent^-1 * Rs_parent) * q_source * (Rs_bone^-1 * Rt_bone)
## (R = global rest rotation, s = source, t = target), the same convention FighterRig uses.
## Only the pelvis and root translations are transferred (scaled by the hip-height ratio);
## other bones keep the target's bone lengths.

const SCENE_PATH := "res://assets/animations/ual1/UAL1_Standard.glb"
const RM_LIBRARY_PATH := "res://assets/animations/ual1/UAL1_Standard_RM.glb"

const T_POS := 0
const T_ROT := 1

## Library (in-place clips) and the source skeleton's rests, shared by all samplers.
static var _lib: AnimationLibrary = null
static var _src_rest_local: Dictionary = {}   # bone name -> Transform3D (local rest)
static var _src_rest_global: Dictionary = {}  # bone name -> Transform3D (global rest)
static var _src_parent: Dictionary = {}       # bone name -> parent bone name ("" = none)

var skeleton: Skeleton3D
## Leave finger bones alone (FighterRig curls them into fists inside the gloves).
var skip_fingers := true
## Remove the horizontal travel of the ROOT bone (RM clips play in place). The pelvis
## keeps its horizontal motion (a fall moves the hips backwards relative to the root).
var in_place := true
## Target / source pelvis height.
var hip_scale := 1.0

var _tgt_rest_global: Array[Transform3D] = []
## Per clip: binding arrays (see _bind).
var _bindings: Dictionary = {}
var _root_bone := -1
var _pelvis_bone := -1


static func library() -> AnimationLibrary:
	_load_source()
	return _lib


static func _load_source() -> void:
	if _lib != null:
		return
	var ps := load(SCENE_PATH) as PackedScene
	if ps == null:
		push_error("UalClipSampler: cannot load " + SCENE_PATH)
		return
	var inst := ps.instantiate()
	var player := inst.find_children("*", "AnimationPlayer", true, false)[0] as AnimationPlayer
	_lib = player.get_animation_library(&"")
	var sk := inst.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	var glob: Array[Transform3D] = []
	glob.resize(sk.get_bone_count())
	for i in sk.get_bone_count():
		# Godot stores parents before children.
		var parent := sk.get_bone_parent(i)
		var r := sk.get_bone_rest(i)
		glob[i] = r if parent < 0 else glob[parent] * r
		var n := sk.get_bone_name(i)
		_src_rest_local[n] = r
		_src_rest_global[n] = glob[i]
		_src_parent[n] = sk.get_bone_name(parent) if parent >= 0 else ""
	inst.free()


static func clip_names() -> PackedStringArray:
	var out := PackedStringArray()
	var lib := library()
	if lib == null:
		return out
	for n in lib.get_animation_list():
		out.append(String(n))
	return out


## Godot's importer strips the "_Loop" suffix of the glTF names ("Idle_Loop" -> "Idle") and
## sets the loop mode instead; Sword_Idle has no suffix and is still a loop.
static func is_loop_clip(clip: StringName) -> bool:
	var lib := library()
	if lib == null or not lib.has_animation(clip):
		return false
	return lib.get_animation(clip).loop_mode != Animation.LOOP_NONE or String(clip) == "Sword_Idle"


static func source_bone_names() -> PackedStringArray:
	_load_source()
	return PackedStringArray(_src_rest_local.keys())


func setup(skel: Skeleton3D) -> void:
	_load_source()
	skeleton = skel
	_tgt_rest_global.resize(skel.get_bone_count())
	for i in skel.get_bone_count():
		var parent := skel.get_bone_parent(i)
		var r := skel.get_bone_rest(i)
		_tgt_rest_global[i] = r if parent < 0 else _tgt_rest_global[parent] * r
	_root_bone = skel.find_bone("root")
	_pelvis_bone = skel.find_bone("pelvis")
	if _pelvis_bone >= 0 and _src_rest_global.has("pelvis"):
		var src_h: float = (_src_rest_global["pelvis"] as Transform3D).origin.y
		hip_scale = _tgt_rest_global[_pelvis_bone].origin.y / maxf(src_h, 0.01)


func get_animation(clip: StringName) -> Animation:
	return _lib.get_animation(clip) if _lib != null and _lib.has_animation(clip) else null


func clip_length(clip: StringName) -> float:
	var a := get_animation(clip)
	return a.length if a != null else 0.0


## Track bindings for a clip (built once): parallel arrays.
func _bind(clip: StringName) -> Dictionary:
	if _bindings.has(clip):
		return _bindings[clip]
	var a := get_animation(clip)
	var tracks := PackedInt32Array()
	var types := PackedInt32Array()
	var bones := PackedInt32Array()
	var pre: Array[Quaternion] = []
	var post: Array[Quaternion] = []
	var src_origin := PackedVector3Array()
	if a != null:
		for ti in a.get_track_count():
			var tt := a.track_get_type(ti)
			if tt != Animation.TYPE_ROTATION_3D and tt != Animation.TYPE_POSITION_3D:
				continue
			var bone_name := String(a.track_get_path(ti).get_concatenated_subnames())
			var b := skeleton.find_bone(bone_name)
			if b < 0 or not _src_rest_global.has(bone_name):
				continue
			if skip_fingers and _is_finger(bone_name):
				continue
			if tt == Animation.TYPE_POSITION_3D and b != _pelvis_bone and b != _root_bone:
				continue
			var parent_t := skeleton.get_bone_parent(b)
			var rt_p := Basis() if parent_t < 0 else _tgt_rest_global[parent_t].basis
			var pn: String = _src_parent[bone_name]
			var rs_p := Basis() if pn == "" else (_src_rest_global[pn] as Transform3D).basis
			var rs_b := (_src_rest_global[bone_name] as Transform3D).basis
			var rt_b := _tgt_rest_global[b].basis
			tracks.append(ti)
			types.append(T_ROT if tt == Animation.TYPE_ROTATION_3D else T_POS)
			bones.append(b)
			pre.append((rt_p.inverse() * rs_p).get_rotation_quaternion())
			post.append((rs_b.inverse() * rt_b).get_rotation_quaternion())
			src_origin.append((_src_rest_local[bone_name] as Transform3D).origin)
	var d := { tracks = tracks, types = types, bones = bones, pre = pre, post = post,
			src_origin = src_origin, anim = a }
	_bindings[clip] = d
	return d


static func _is_finger(n: String) -> bool:
	return n.begins_with("index_") or n.begins_with("middle_") or n.begins_with("ring_") \
			or n.begins_with("pinky_") or n.begins_with("thumb_")


## Writes the clip pose at time `t` (wrapped for loop clips, clamped otherwise) onto the
## skeleton. `weight` < 1 blends from the skeleton's current pose (cross-fades: sample the
## old clip at 1, then the new one at the fade weight).
func sample(clip: StringName, t: float, weight := 1.0) -> void:
	var d := _bind(clip)
	var a: Animation = d.anim
	if a == null:
		return
	var tt := fposmod(t, a.length) if is_loop_clip(clip) else clampf(t, 0.0, a.length)
	var tracks: PackedInt32Array = d.tracks
	var types: PackedInt32Array = d.types
	var bones: PackedInt32Array = d.bones
	var pre: Array[Quaternion] = d.pre
	var post: Array[Quaternion] = d.post
	var src_origin: PackedVector3Array = d.src_origin
	var sk := skeleton
	for i in tracks.size():
		var b := bones[i]
		if types[i] == T_ROT:
			var q := pre[i] * a.rotation_track_interpolate(tracks[i], tt) * post[i]
			if weight < 1.0:
				q = sk.get_bone_pose_rotation(b).slerp(q, weight)
			sk.set_bone_pose_rotation(b, q)
		else:
			var p := a.position_track_interpolate(tracks[i], tt)
			var rest_o := sk.get_bone_rest(b).origin
			# Delta from the source rest, in the parent frame (root and pelvis parents have
			# identical rests in both skeletons), scaled to the target's hip height.
			var dp := (p - src_origin[i]) * hip_scale
			if in_place and b == _root_bone:
				dp = _strip_horizontal(b, dp)
			var np := rest_o + dp
			if weight < 1.0:
				np = sk.get_bone_pose_position(b).lerp(np, weight)
			sk.set_bone_pose_position(b, np)


## Removes the model-horizontal (x/z) part of a translation delta given in the bone's
## parent frame.
func _strip_horizontal(b: int, dp: Vector3) -> Vector3:
	var parent := skeleton.get_bone_parent(b)
	var pb := Basis() if parent < 0 else _tgt_rest_global[parent].basis
	var m := pb * dp
	m.x = 0.0
	m.z = 0.0
	return pb.inverse() * m


## Root motion of a clip in the RM library: model-space displacement of the root bone from
## the first to the last frame (metres at source scale; Vector3.ZERO if the clip is missing).
static func root_motion(rm_lib: AnimationLibrary, clip: StringName) -> Vector3:
	if rm_lib == null or not rm_lib.has_animation(clip):
		return Vector3.ZERO
	var a := rm_lib.get_animation(clip)
	for ti in a.get_track_count():
		if a.track_get_type(ti) != Animation.TYPE_POSITION_3D:
			continue
		if String(a.track_get_path(ti).get_concatenated_subnames()) != "root":
			continue
		var p0 := a.position_track_interpolate(ti, 0.0)
		var p1 := a.position_track_interpolate(ti, a.length)
		# root has no parent: its local frame is model space.
		return p1 - p0
	return Vector3.ZERO
