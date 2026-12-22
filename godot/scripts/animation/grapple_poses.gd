class_name GrapplePoses
extends RefCounted
## Phase 5 grappling animation: clinch, takedowns, ground positions, ground strikes, the
## rear-naked choke and the standing grapple actions (reach, shoot, sprawl, ...), driven
## only by the Phase 5 fields of CombatAnimState (docs/phase5_grappling.md, section 5).
##
## Like DownPoses, a grapple pose = body-space goals (FighterPose) + a ROOT transform of the
## whole model. Every key is authored in the fighter's NODE frame (x = left, y = up, z =
## forward, model units, origin on the mat under the hips) with a root rotation (upright,
## lying on the back, rolled onto a hip); the helpers convert node-frame goals into body
## space. In ground states the simulation puts the fighter's root at the HIPS (contract
## section 4), so every ground key has its pelvis right above the root. Standing keys
## (clinch, shoot, sprawl, ...) are upright, pelvis over the feet, as in the guard stance.
##
## evaluate() blends absolute keys into `out` and returns the root. `live` says how much of
## the live standing layers (idle, hit reaction, block, damage: standing - stance) the
## animator adds on top: 1 for standing poses, 0 on the ground. The ground layers (small
## hit reactions, cover-up, rocked, KO, choke reactions) are added by ground_layers().
##
## The partner's body parts (head, chest, hips, knees) come from the partner's key pose
## evaluated on this fighter's own rig and moved through the contract layout table, so
## hands land on the partner's head / chest without knowing the other fighter.
## No allocations in evaluate() / ground_layers().

## Blend from the previous grapple state (grapple_prev / grapple_prev_role), seconds.
const BLEND_TIME := 0.3
## A role swap (sweep) moves every limb across the body: blend a little longer.
const SWAP_BLEND_TIME := 0.45
## Contract state / action times (GrappleData starting values, copied).
const TAKEDOWN_TIME := 0.9
const DIVE_TIME := 0.5
const STANDUP_TIME := 0.8
const HAND_FIGHT_TIME := 0.3
## Ground / clinch strikes: [windup (= impact time), recovery] in seconds.
const STRIKES := {
	&"g_punch": Vector2(0.18, 0.25),
	&"g_elbow": Vector2(0.30, 0.35),
	&"g_body": Vector2(0.2, 0.25),
	&"g_up_punch": Vector2(0.2, 0.3),
	&"knee": Vector2(0.25, 0.3),
	&"short_punch": Vector2(0.15, 0.25),
}
## Layout of the top fighter's hips relative to the bottom fighter's hips (contract
## section 4): x = fwd, y = lat (bottom's left), z = yaw offset. Clinch: control vs held.
const LAYOUT := {
	&"clinch": Vector3(0.6, 0.0, PI),
	&"takedown": Vector3(0.35, 0.0, PI),
	&"guard": Vector3(0.5, 0.0, PI),
	&"half_guard": Vector3(0.35, 0.1, PI),
	&"side_control": Vector3(-0.3, 0.45, -PI * 0.5),
	&"mount": Vector3(-0.05, 0.0, PI),
	&"back": Vector3(-0.3, 0.0, 0.0),
}
const GROUND_STATES: Array[StringName] = [&"guard", &"half_guard", &"side_control", &"mount", &"back"]
const FREE_ACTIONS: Array[StringName] = [&"clinch_reach", &"whiff", &"shoot", &"sprawl", &"stuffed", &"dive"]
const TOP_STRIKES: Array[StringName] = [&"g_punch", &"g_elbow", &"g_body"]
const ARM_CHANNELS: Array[int] = [FighterPose.HAND_L, FighterPose.HAND_R, FighterPose.ELBOW_L,
		FighterPose.ELBOW_R, FighterPose.WRIST_L, FighterPose.WRIST_R, FighterPose.CLAV_L, FighterPose.CLAV_R]

## Lying on the back: body up -> node -Z (head behind the hips), body forward -> node up.
static var SUPINE := Basis.from_euler(Vector3(-PI * 0.5, 0.0, 0.0))

class GKey:
	extends RefCounted
	var pose := FighterPose.new()
	var root := Basis.IDENTITY
	## 1 for standing keys (live layers apply), 0 for ground keys.
	var live := 1.0

var lib: PoseLibrary
var rig: FighterRig
var downs: DownPoses

var standing := GKey.new()
## state -> role -> GKey
var hold := {}
## state -> role -> strike -> [windup GKey, impact GKey]
var strikes := {}
var actions := {}  # StringName -> GKey (standing actions, standup / takedown phases)
var choke_key := GKey.new()

## Output of the last evaluate(): live weight and the root (for ground_layers).
var live := 1.0
var root := Transform3D.IDENTITY

# Landmarks (partner frame) collected while building.
var _lm := {}

# Scratch (evaluate).
var _ka := FighterPose.new()
var _kb := FighterPose.new()
var _kc := FighterPose.new()
var _ko_w := 0.0

# Authoring frame.
var _R := Basis.IDENTITY
var _Ri := Basis.IDENTITY


static func is_free_action(a: StringName) -> bool:
	return a != &"" and FREE_ACTIONS.has(a)


static func is_ground(state: StringName) -> bool:
	return GROUND_STATES.has(state)


## Node-frame point of the BOTTOM / held fighter -> node frame of the top / control fighter.
static func bottom_to_top(state: StringName, p: Vector3) -> Vector3:
	var l: Vector3 = LAYOUT[state]
	return Basis(Vector3.UP, -l.z) * (p - Vector3(l.y, 0.0, l.x))


static func top_to_bottom(state: StringName, p: Vector3) -> Vector3:
	var l: Vector3 = LAYOUT[state]
	return Basis(Vector3.UP, l.z) * p + Vector3(l.y, 0.0, l.x)


static func _smooth(x: float) -> float:
	if x <= 0.0:
		return 0.0
	if x >= 1.0:
		return 1.0
	return x * x * (3.0 - 2.0 * x)


static func _rolled_supine(roll: float) -> Basis:
	return Basis(Vector3(0, 0, 1), roll) * SUPINE


# =============================================================================
# Build
# =============================================================================

func build(library: PoseLibrary, down_poses: DownPoses) -> void:
	lib = library
	rig = library.rig
	downs = down_poses
	standing.pose.assign(lib.stance)
	for st: StringName in GROUND_STATES:
		hold[st] = { &"top": GKey.new(), &"bottom": GKey.new() }
	hold[&"clinch"] = { &"control": GKey.new(), &"held": GKey.new() }

	_build_bottom_torsos()
	for st: StringName in GROUND_STATES:
		_collect(st, &"bottom")
	_build_tops()
	for st: StringName in GROUND_STATES:
		_collect(st, &"top")
	_build_bottom_limbs()
	for st: StringName in GROUND_STATES:
		_collect(st, &"bottom")
	_build_clinch()
	_build_standing_actions()
	_build_transitions()
	_build_choke()
	_build_strikes()
	rig.apply(lib.stance)


func _key(st: StringName, role: StringName) -> GKey:
	return hold[st][role]


## Starts authoring `k` from `base` with the given root rotation.
func _begin(k: GKey, base: FighterPose, r: Basis, live_w: float) -> FighterPose:
	k.pose.assign(base)
	k.root = r
	k.live = live_w
	_R = r
	_Ri = r.inverse()
	return k.pose


func _use(k: GKey) -> FighterPose:
	_R = k.root
	_Ri = k.root.inverse()
	return k.pose


func _put(p: FighterPose, ch: int, v: Vector3) -> void:
	p.v[ch] = v


func _pelvis(p: FighterPose, v: Vector3) -> void:
	p.v[FighterPose.HIP_POS] = _Ri * v


func _hip_w(p: FighterPose, s: int) -> Vector3:
	return _R * rig.fk_hip(p, s)


func _shoulder_w(p: FighterPose, s: int) -> Vector3:
	return _R * rig.fk_shoulder(p, s)


func _head_w(p: FighterPose) -> Vector3:
	return _R * rig.fk_head(p)


## Leg to a node-frame foot goal with a node-frame knee direction.
func _leg(p: FighterPose, s: int, foot: Vector3, knee_dir: Vector3, follow := 1.0) -> void:
	p.v[FighterPose.FOOT_L + s] = _Ri * foot
	p.v[FighterPose.KNEE_L + s] = _Ri * knee_dir
	var m: Vector3 = p.v[FighterPose.MISC]
	if s == 0:
		m.y = follow
	else:
		m.z = follow
	p.v[FighterPose.MISC] = m


## Foot flat on the mat (sole down in the node frame), toes turned out by `yaw`.
func _flat_foot(p: FighterPose, s: int, yaw: float) -> void:
	p.v[FighterPose.FOOT_L_ROT + s] = (_Ri * Basis(Vector3.UP, yaw)).get_euler(EULER_ORDER_YXZ)
	var m: Vector3 = p.v[FighterPose.MISC]
	if s == 0:
		m.y = 0.0
	else:
		m.z = 0.0
	p.v[FighterPose.MISC] = m


## Kneeling leg: knee on the mat in direction `hdir` (node frame, horizontal) from the hip,
## at exactly thigh length, shin along the mat in direction `fdir`.
func _knee_down(p: FighterPose, s: int, hdir: Vector3, fdir: Vector3, ky := 0.075) -> void:
	var h := _hip_w(p, s)
	var l1 := rig.leg_l1[s]
	var l2 := rig.leg_l2[s]
	var dy := h.y - ky
	var horiz := sqrt(maxf(l1 * l1 - dy * dy, 0.0))
	var hd := Vector3(hdir.x, 0.0, hdir.z).normalized()
	var k := Vector3(h.x, maxf(ky, h.y - l1), h.z) + hd * horiz
	var fd := Vector3(fdir.x, 0.0, fdir.z).normalized()
	var f := k + fd * l2 * 0.995
	f.y = maxf(f.y, 0.085)
	_leg(p, s, f, k - (h + f) * 0.5, 1.0)


func _arm(p: FighterPose, s: int, hand: Vector3, elbow_dir: Vector3) -> void:
	p.v[FighterPose.HAND_L + s] = _Ri * hand
	p.v[FighterPose.ELBOW_L + s] = _Ri * elbow_dir


## Records the landmarks (node frame of the PARTNER) of a hold key.
func _collect(st: StringName, role: StringName) -> void:
	var k := _key(st, role)
	rig.apply(k.pose)
	var r := k.root
	# Head centre (the bone origin is at the base of the skull).
	var head := r * (rig.head_pos + rig.chest_xf.basis * Vector3(0.0, 0.08, 0.03))
	var chest := r * rig.chest_xf.origin
	var pelvis := r * rig.pelvis_pos
	var lm := {}
	var top := role == &"top"
	var conv := func(v: Vector3) -> Vector3:
		return top_to_bottom(st, v) if top else bottom_to_top(st, v)
	lm.head = conv.call(head)
	lm.chest = conv.call(chest)
	lm.pelvis = conv.call(pelvis)
	lm.chest_up = (Basis(Vector3.UP, LAYOUT[st].z if top else -LAYOUT[st].z) * (r * rig.chest_xf.basis * Vector3(0, 0, 1))).normalized()
	lm.knee_l = conv.call(r * rig.knee_pos[0])
	lm.knee_r = conv.call(r * rig.knee_pos[1])
	lm.hip_l = conv.call(r * rig.fk_hip(k.pose, 0))
	lm.hip_r = conv.call(r * rig.fk_hip(k.pose, 1))
	lm.fist_l = conv.call(r * rig.fist_pos[0])
	lm.fist_r = conv.call(r * rig.fist_pos[1])
	lm.elbow_r = conv.call(r * rig.elbow_pos[1])
	# Own frame landmarks too.
	lm.own_head = head
	lm.own_chest = chest
	_lm[String(st) + "_" + String(role)] = lm


## Partner landmark `name` as seen from (st, role) = what the partner role collected.
func _partner(st: StringName, role: StringName, name: StringName) -> Vector3:
	var other := &"bottom" if role == &"top" else &"top"
	return _lm[String(st) + "_" + String(other)][name]


# --- Bottom fighters ------------------------------------------------------------

func _lying_base(k: GKey, r: Basis) -> FighterPose:
	var p := _begin(k, lib.stance, r, 0.0)
	_put(p, FighterPose.HIP_ROT, Vector3.ZERO)
	_put(p, FighterPose.SPINE_ROT, Vector3(0.1, 0.0, 0.0))
	_put(p, FighterPose.NECK_ROT, Vector3(0.3, 0.0, 0.0))
	_put(p, FighterPose.CLAV_L, Vector3(0.1, 0.05, 0.0))
	_put(p, FighterPose.CLAV_R, Vector3(0.1, 0.05, 0.0))
	_put(p, FighterPose.WRIST_L, Vector3.ZERO)
	_put(p, FighterPose.WRIST_R, Vector3.ZERO)
	_put(p, FighterPose.TOES, Vector3.ZERO)
	_put(p, FighterPose.MISC, Vector3(0.6, 1.0, 1.0))
	_pelvis(p, Vector3(0.0, 0.14, 0.0))
	# Default: knees up, feet flat.
	for s in 2:
		var sg := 1.0 if s == 0 else -1.0
		_leg(p, s, Vector3(0.19 * sg, 0.085, 0.42), Vector3(0.25 * sg, 1.0, 0.3), 0.0)
		_flat_foot(p, s, 0.15 * sg)
		_arm(p, s, Vector3(0.2 * sg, 0.3, -0.3), Vector3(0.8 * sg, -0.3, 0.0))
	return p


func _build_bottom_torsos() -> void:
	# Guard: shoulders a little off the mat, chin tucked, hips curled up onto the top's thighs.
	var p := _lying_base(_key(&"guard", &"bottom"), SUPINE)
	_pelvis(p, Vector3(0.0, 0.17, 0.0))
	_put(p, FighterPose.HIP_ROT, Vector3(-0.25, 0.0, 0.0))
	_put(p, FighterPose.SPINE_ROT, Vector3(0.55, 0.0, 0.0))
	_put(p, FighterPose.NECK_ROT, Vector3(0.45, 0.0, 0.0))
	# Half guard: rolled onto the right hip, facing the top (who is on the bottom's left).
	p = _lying_base(_key(&"half_guard", &"bottom"), _rolled_supine(-0.45))
	_pelvis(p, Vector3(0.0, 0.16, 0.0))
	_put(p, FighterPose.SPINE_ROT, Vector3(0.35, 0.0, 0.0))
	_put(p, FighterPose.NECK_ROT, Vector3(0.4, 0.0, 0.0))
	# Side control: flat, head turned towards the top.
	p = _lying_base(_key(&"side_control", &"bottom"), SUPINE)
	_put(p, FighterPose.SPINE_ROT, Vector3(0.05, 0.0, 0.0))
	_put(p, FighterPose.NECK_ROT, Vector3(0.25, 0.35, 0.0))
	# Mount: flat, chin tucked.
	p = _lying_base(_key(&"mount", &"bottom"), SUPINE)
	_put(p, FighterPose.SPINE_ROT, Vector3(0.12, 0.0, 0.0))
	_put(p, FighterPose.NECK_ROT, Vector3(0.4, 0.0, 0.0))
	# Back: seated upright on the mat, legs forward, leaning back into the top.
	p = _begin(_key(&"back", &"bottom"), lib.stance, Basis.IDENTITY, 0.0)
	_pelvis(p, Vector3(0.0, 0.15, 0.0))
	_put(p, FighterPose.HIP_ROT, Vector3(-0.55, 0.0, 0.0))
	_put(p, FighterPose.SPINE_ROT, Vector3(0.25, 0.0, 0.0))
	_put(p, FighterPose.NECK_ROT, Vector3(0.1, 0.0, 0.0))
	_put(p, FighterPose.TOES, Vector3.ZERO)
	_put(p, FighterPose.MISC, Vector3(0.8, 0.0, 0.0))
	for s in 2:
		var sg := 1.0 if s == 0 else -1.0
		_leg(p, s, Vector3(0.24 * sg, 0.085, 0.62), Vector3(0.35 * sg, 1.0, 0.2), 0.0)
		_flat_foot(p, s, 0.25 * sg)
		var head := _head_w(p)
		_arm(p, s, head + Vector3(0.09 * sg, -0.2, 0.12), Vector3(0.4 * sg, -1.0, 0.0))


# --- Top fighters ---------------------------------------------------------------

func _top_base(k: GKey, pelvis_y: float, hip_pitch: float, spine_pitch: float, neck: float) -> FighterPose:
	var p := _begin(k, lib.stance, Basis.IDENTITY, 0.0)
	_pelvis(p, Vector3(0.0, pelvis_y, 0.0))
	_put(p, FighterPose.HIP_ROT, Vector3(hip_pitch, 0.0, 0.0))
	_put(p, FighterPose.SPINE_ROT, Vector3(spine_pitch, 0.0, 0.0))
	_put(p, FighterPose.NECK_ROT, Vector3(neck, 0.0, 0.0))
	_put(p, FighterPose.CLAV_L, Vector3(0.2, 0.05, 0.0))
	_put(p, FighterPose.CLAV_R, Vector3(0.2, 0.05, 0.0))
	_put(p, FighterPose.WRIST_L, Vector3.ZERO)
	_put(p, FighterPose.WRIST_R, Vector3.ZERO)
	_put(p, FighterPose.TOES, Vector3.ZERO)
	_put(p, FighterPose.MISC, Vector3(0.9, 1.0, 1.0))
	return p


## Partner point (from its collected landmarks) as seen by (st, role), clamped above the mat.
func _target(st: StringName, role: StringName, name: StringName, off := Vector3.ZERO) -> Vector3:
	var v := _partner(st, role, name) + off
	v.y = maxf(v.y, 0.08)
	return v


func _build_tops() -> void:
	# Guard: kneeling upright between the legs, hands on the bottom's chest / belly.
	var st := &"guard"
	var p := _top_base(_key(st, &"top"), 0.44, 0.6, 0.35, 0.55)
	for s in 2:
		var sg := 1.0 if s == 0 else -1.0
		_knee_down(p, s, Vector3(0.55 * sg, 0.0, 0.5), Vector3(0.3 * sg, 0.0, -1.0))
		_arm(p, s, _target(st, &"top", &"chest", Vector3(0.12 * sg, 0.12, -0.12)), Vector3(0.8 * sg, -0.5, -0.2))
	# Half guard: low, chest down on the bottom, right leg trapped; right arm cross-face,
	# left arm underhook / post.
	st = &"half_guard"
	p = _top_base(_key(st, &"top"), 0.4, 1.0, 0.35, 0.3)
	_knee_down(p, 0, Vector3(0.7, 0.0, 0.5), Vector3(0.4, 0.0, -1.0))
	_knee_down(p, 1, Vector3(-0.15, 0.0, 1.0), Vector3(-0.2, 0.0, -1.0))
	_arm(p, 1, _target(st, &"top", &"head", Vector3(-0.08, 0.06, 0.0)), Vector3(-0.8, 0.0, -0.4))
	_arm(p, 0, _target(st, &"top", &"chest", Vector3(0.22, 0.02, 0.05)), Vector3(0.8, -0.3, -0.3))
	# Side control: chest across the bottom's chest, perpendicular, knees at the near side.
	st = &"side_control"
	p = _top_base(_key(st, &"top"), 0.3, 1.3, 0.25, 0.35)
	_knee_down(p, 0, Vector3(0.3, 0.0, 1.0), Vector3(0.15, 0.0, -1.0))
	_knee_down(p, 1, Vector3(-0.3, 0.0, 1.0), Vector3(-0.15, 0.0, -1.0))
	_arm(p, 1, _target(st, &"top", &"head", Vector3(-0.05, -0.02, 0.12)), Vector3(-0.7, 0.2, -0.5))
	_arm(p, 0, _target(st, &"top", &"pelvis", Vector3(0.05, 0.0, 0.15)), Vector3(0.7, 0.0, -0.4))
	# Mount: sitting on the belly, knees on the mat either side, hands on the chest.
	st = &"mount"
	p = _top_base(_key(st, &"top"), 0.4, 0.15, 0.2, 0.6)
	for s in 2:
		var sg := 1.0 if s == 0 else -1.0
		_knee_down(p, s, Vector3(1.0 * sg, 0.0, 0.45), Vector3(0.2 * sg, 0.0, -1.0))
		_arm(p, s, _target(st, &"top", &"chest", Vector3(0.15 * sg, 0.14, 0.0)), Vector3(0.8 * sg, -0.6, -0.2))
	# Back: seated behind, hooks in, seat-belt grip across the chest.
	st = &"back"
	p = _top_base(_key(st, &"top"), 0.15, -0.35, 0.45, 0.25)
	for s in 2:
		var sg := 1.0 if s == 0 else -1.0
		# Hooks: insteps over the inside of the bottom's thighs (visible, not under the legs).
		_leg(p, s, Vector3(0.12 * sg, 0.24, 0.6), Vector3(1.0 * sg, 0.6, 0.1), 1.0)
	var bc := _partner(st, &"top", &"chest")
	_arm(p, 1, bc + Vector3(0.1, -0.02, 0.13), Vector3(-0.6, 0.6, -0.2))  # over the right shoulder
	_arm(p, 0, bc + Vector3(-0.05, -0.12, 0.12), Vector3(0.8, -0.6, -0.2))  # under the left arm
	_put(p, FighterPose.NECK_ROT, Vector3(0.2, 0.25, 0.0))
	_put(p, FighterPose.HIP_POS, p.v[FighterPose.HIP_POS] + Vector3(-0.04, 0.0, 0.0))


func _build_bottom_limbs() -> void:
	# Guard: legs wrapped around the top's waist, ankles crossed behind the back.
	var st := &"guard"
	var p := _use(_key(st, &"bottom"))
	var tp := _partner(st, &"bottom", &"pelvis")
	for s in 2:
		var sg := 1.0 if s == 0 else -1.0
		_leg(p, s, tp + Vector3(-0.07 * sg, 0.12, 0.22), Vector3(1.0 * sg, 0.8, 0.1), 1.0)
	var th := _partner(st, &"bottom", &"head")
	_arm(p, 0, th + Vector3(0.02, -0.05, 0.08), Vector3(0.8, -0.2, -0.3))  # collar tie on the neck
	_arm(p, 1, _partner(st, &"bottom", &"fist_l") + Vector3(0.0, 0.06, -0.02), Vector3(-0.8, -0.2, -0.3))  # wrist control
	# Half guard: legs around the top's right leg (left on the bottom's side), underhook.
	st = &"half_guard"
	p = _use(_key(st, &"bottom"))
	var kr := _partner(st, &"bottom", &"knee_r")
	var hr := _partner(st, &"bottom", &"hip_r")
	var thigh := kr.lerp(hr, 0.35)
	_leg(p, 0, thigh + Vector3(0.18, 0.05, 0.12), Vector3(0.8, 1.0, 0.2), 1.0)
	_leg(p, 1, thigh + Vector3(0.1, -0.06, 0.2), Vector3(-0.2, 0.3, 1.0), 1.0)
	th = _partner(st, &"bottom", &"head")
	var tc := _partner(st, &"bottom", &"chest")
	_arm(p, 0, tc + Vector3(-0.05, 0.12, 0.05), Vector3(0.8, 0.3, -0.3))  # underhook
	_arm(p, 1, th + Vector3(-0.12, -0.1, 0.05), Vector3(-0.8, -0.4, 0.0))  # forearm frame on the neck
	# Side control: knees up, feet flat; near arm frames on the hip, far arm on the neck.
	st = &"side_control"
	p = _use(_key(st, &"bottom"))
	tp = _partner(st, &"bottom", &"pelvis")
	th = _partner(st, &"bottom", &"head")
	tc = _partner(st, &"bottom", &"chest")
	_arm(p, 0, tp.lerp(tc, 0.35) + Vector3(-0.05, -0.05, 0.0), Vector3(1.0, -0.4, 0.2))
	_arm(p, 1, tc.lerp(th, 0.6) + Vector3(-0.12, -0.08, 0.0), Vector3(-0.6, -0.8, 0.0))
	# Near leg (on the top's side) stretched out low, far knee up to push off.
	_leg(p, 0, Vector3(0.2, 0.09, 0.72), Vector3(0.6, 1.0, 0.2), 0.0)
	_leg(p, 1, Vector3(-0.22, 0.085, 0.45), Vector3(-0.3, 1.0, 0.3), 0.0)
	_flat_foot(p, 1, -0.2)
	_put(p, FighterPose.FOOT_L_ROT, Vector3(1.9, 0.3, 0.0))
	# Mount: knees up, both hands push on the top's hips.
	st = &"mount"
	p = _use(_key(st, &"bottom"))
	tp = _partner(st, &"bottom", &"pelvis")
	for s in 2:
		var sg := 1.0 if s == 0 else -1.0
		_arm(p, s, tp + Vector3(0.16 * sg, 0.02, -0.08), Vector3(0.9 * sg, -0.4, 0.0))
		_leg(p, s, Vector3(0.2 * sg, 0.085, 0.36), Vector3(0.3 * sg, 1.0, 0.3), 0.0)
		_flat_foot(p, s, 0.2 * sg)


# --- Clinch -----------------------------------------------------------------------

func _clinch_base(k: GKey) -> FighterPose:
	var p := _begin(k, lib.stance, Basis.IDENTITY, 1.0)
	_put(p, FighterPose.HIP_POS, Vector3(0.03, 0.86, -0.02))
	_put(p, FighterPose.HIP_ROT, Vector3(0.15, -0.12, 0.0))
	_put(p, FighterPose.SPINE_ROT, Vector3(0.38, 0.12, -0.15))
	_put(p, FighterPose.NECK_ROT, Vector3(0.2, 0.25, -0.1))
	_put(p, FighterPose.FOOT_L, Vector3(0.17, PoseLibrary.ANKLE_Y, 0.1))
	_put(p, FighterPose.FOOT_R, Vector3(-0.19, PoseLibrary.ANKLE_Y + 0.02, -0.24))
	_put(p, FighterPose.FOOT_L_ROT, Vector3(0.0, -0.15, 0.0))
	_put(p, FighterPose.FOOT_R_ROT, Vector3(0.15, -0.45, 0.0))
	_put(p, FighterPose.TOES, Vector3(0.0, -0.15, 0.0))
	return p


func _build_clinch() -> void:
	# Partner's head / back in this fighter's frame (both lean in the same way): the
	# partner's own point (x, y, z) -> (-x, y, 0.6 - z).
	var tmp := GKey.new()
	var p := _clinch_base(tmp)
	var ph := rig.fk_head(p)
	var opp_head := Vector3(-ph.x, ph.y, 0.6 - ph.z)
	var pc := rig.fk_chest(p.v[FighterPose.HIP_POS], p.v[FighterPose.HIP_ROT], p.v[FighterPose.SPINE_ROT])
	var opp_back := Vector3(-pc.origin.x, pc.origin.y - 0.12, 0.6 - pc.origin.z + 0.14)
	_lm["clinch_opp_head"] = opp_head
	_lm["clinch_opp_chest"] = Vector3(-pc.origin.x, pc.origin.y - 0.05, 0.6 - pc.origin.z - 0.12)
	# Control: double collar tie (plum), hands behind the partner's neck, elbows in.
	p = _clinch_base(_key(&"clinch", &"control"))
	_arm(p, 0, opp_head + Vector3(0.05, -0.1, 0.07), Vector3(0.3, -1.0, -0.1))
	_arm(p, 1, opp_head + Vector3(-0.05, -0.12, 0.07), Vector3(-0.3, -1.0, -0.1))
	_put(p, FighterPose.WRIST_L, Vector3(0.0, 0.6, 0.0))
	_put(p, FighterPose.WRIST_R, Vector3(0.0, 0.6, 0.0))
	# Held: body lock, hands locked behind the partner's back, head on the shoulder.
	p = _clinch_base(_key(&"clinch", &"held"))
	_arm(p, 0, opp_back + Vector3(-0.02, 0.0, 0.0), Vector3(1.0, -0.3, -0.2))
	_arm(p, 1, opp_back + Vector3(-0.1, 0.02, 0.0), Vector3(-1.0, -0.3, -0.2))


# --- Standing actions ----------------------------------------------------------------

func _standing_key(id: StringName) -> FighterPose:
	var k := GKey.new()
	actions[id] = k
	return _begin(k, lib.stance, Basis.IDENTITY, 1.0)


func _build_standing_actions() -> void:
	# Clinch reach: step in, both hands out to collar height.
	var p := _standing_key(&"clinch_reach")
	_put(p, FighterPose.HIP_POS, Vector3(0.0, 0.86, 0.08))
	_put(p, FighterPose.HIP_ROT, Vector3(0.15, -0.15, 0.0))
	_put(p, FighterPose.SPINE_ROT, Vector3(0.25, 0.05, 0.0))
	_put(p, FighterPose.FOOT_L, Vector3(0.15, PoseLibrary.ANKLE_Y, 0.36))
	_arm(p, 0, Vector3(0.1, 1.42, 0.62), Vector3(0.5, -1.0, -0.2))
	_arm(p, 1, Vector3(-0.12, 1.4, 0.58), Vector3(-0.5, -1.0, -0.2))
	# Whiff: grabbing air low and forward, off balance.
	p = _standing_key(&"whiff")
	_put(p, FighterPose.HIP_POS, Vector3(0.0, 0.8, 0.14))
	_put(p, FighterPose.HIP_ROT, Vector3(0.35, -0.1, 0.0))
	_put(p, FighterPose.SPINE_ROT, Vector3(0.4, 0.1, 0.1))
	_put(p, FighterPose.NECK_ROT, Vector3(0.1, 0.0, 0.0))
	_put(p, FighterPose.FOOT_L, Vector3(0.15, PoseLibrary.ANKLE_Y, 0.42))
	_arm(p, 0, Vector3(0.18, 0.98, 0.66), Vector3(0.6, -0.8, 0.0))
	_arm(p, 1, Vector3(-0.12, 1.02, 0.62), Vector3(-0.6, -0.8, 0.0))
	# Shoot: level change and penetration step, arms around the legs.
	p = _standing_key(&"shoot")
	_put(p, FighterPose.HIP_POS, Vector3(0.0, 0.56, 0.12))
	_put(p, FighterPose.HIP_ROT, Vector3(0.75, -0.1, 0.0))
	_put(p, FighterPose.SPINE_ROT, Vector3(0.3, 0.0, 0.0))
	_put(p, FighterPose.NECK_ROT, Vector3(0.0, 0.0, 0.0))
	_put(p, FighterPose.TOES, Vector3(0.0, -0.6, 0.0))
	_leg(p, 0, Vector3(0.16, PoseLibrary.ANKLE_Y, 0.52), Vector3(0.1, 0.0, 1.0), 0.0)
	_put(p, FighterPose.FOOT_L_ROT, Vector3(0.0, -0.1, 0.0))
	_leg(p, 1, Vector3(-0.18, 0.11, -0.62), Vector3(-0.1, -0.2, 1.0), 0.0)
	_put(p, FighterPose.FOOT_R_ROT, Vector3(1.0, -0.2, 0.0))
	_arm(p, 0, Vector3(0.24, 0.6, 0.72), Vector3(0.7, -0.5, -0.3))
	_arm(p, 1, Vector3(-0.22, 0.58, 0.7), Vector3(-0.7, -0.5, -0.3))
	# Dive (follow up on a downed opponent): long low lunge, hands reaching to the mat.
	p = _standing_key(&"dive")
	_put(p, FighterPose.HIP_POS, Vector3(0.0, 0.5, 0.25))
	_put(p, FighterPose.HIP_ROT, Vector3(1.0, 0.0, 0.0))
	_put(p, FighterPose.SPINE_ROT, Vector3(0.35, 0.0, 0.0))
	_put(p, FighterPose.NECK_ROT, Vector3(0.3, 0.0, 0.0))
	_put(p, FighterPose.TOES, Vector3(0.0, -0.6, 0.0))
	_leg(p, 0, Vector3(0.16, PoseLibrary.ANKLE_Y, 0.55), Vector3(0.2, 0.0, 1.0), 0.0)
	_leg(p, 1, Vector3(-0.18, 0.11, -0.62), Vector3(-0.1, -0.2, 1.0), 0.0)
	_put(p, FighterPose.FOOT_R_ROT, Vector3(1.0, -0.2, 0.0))
	_arm(p, 0, Vector3(0.26, 0.25, 0.95), Vector3(0.6, -0.3, -0.4))
	_arm(p, 1, Vector3(-0.26, 0.25, 0.92), Vector3(-0.6, -0.3, -0.4))
	# Sprawl: hips drop and go back, legs kicked out behind, chest down over the shooter.
	p = _standing_key(&"sprawl")
	_put(p, FighterPose.HIP_POS, Vector3(0.0, 0.42, -0.5))
	_put(p, FighterPose.HIP_ROT, Vector3(1.05, 0.0, 0.0))
	_put(p, FighterPose.SPINE_ROT, Vector3(0.35, 0.0, 0.0))
	_put(p, FighterPose.NECK_ROT, Vector3(0.35, 0.0, 0.0))
	_put(p, FighterPose.TOES, Vector3(-0.6, -0.6, 0.0))
	_leg(p, 0, Vector3(0.26, 0.09, -1.2), Vector3(0.5, -0.3, 0.0), 0.0)
	_leg(p, 1, Vector3(-0.26, 0.09, -1.2), Vector3(-0.5, -0.3, 0.0), 0.0)
	_put(p, FighterPose.FOOT_L_ROT, Vector3(1.25, 0.0, 0.0))
	_put(p, FighterPose.FOOT_R_ROT, Vector3(1.25, 0.0, 0.0))
	_arm(p, 0, Vector3(0.17, 0.52, 0.42), Vector3(0.8, -0.5, -0.2))
	_arm(p, 1, Vector3(-0.17, 0.52, 0.42), Vector3(-0.8, -0.5, -0.2))
	# Stuffed: stuck low, head pushed down, hands on the partner's hips.
	p = _standing_key(&"stuffed")
	_put(p, FighterPose.HIP_POS, Vector3(0.0, 0.62, -0.08))
	_put(p, FighterPose.HIP_ROT, Vector3(0.9, -0.1, 0.0))
	_put(p, FighterPose.SPINE_ROT, Vector3(0.45, 0.0, 0.0))
	_put(p, FighterPose.NECK_ROT, Vector3(0.7, 0.0, 0.0))
	_put(p, FighterPose.MISC, Vector3(0.3, 0.0, 0.0))
	_leg(p, 0, Vector3(0.17, PoseLibrary.ANKLE_Y, 0.3), Vector3(0.2, 0.0, 1.0), 0.0)
	_leg(p, 1, Vector3(-0.18, PoseLibrary.ANKLE_Y + 0.03, -0.38), Vector3(-0.3, 0.0, 1.0), 0.0)
	_arm(p, 0, Vector3(0.22, 0.72, 0.5), Vector3(0.7, -0.6, -0.2))
	_arm(p, 1, Vector3(-0.22, 0.72, 0.48), Vector3(-0.7, -0.6, -0.2))
	# Clinch break: frames on the partner's chest, push off, lean back.
	var oc: Vector3 = _lm["clinch_opp_chest"]
	for role: StringName in [&"control", &"held"]:
		var k := GKey.new()
		actions[StringName("break_" + String(role))] = k
		p = _begin(k, _key(&"clinch", role).pose, Basis.IDENTITY, 1.0)
		_put(p, FighterPose.HIP_POS, Vector3(0.0, 0.88, -0.1))
		_put(p, FighterPose.SPINE_ROT, Vector3(0.0, 0.0, 0.0))
		_put(p, FighterPose.HIP_ROT, Vector3(-0.05, -0.1, 0.0))
		_put(p, FighterPose.NECK_ROT, Vector3(0.15, 0.0, 0.0))
		_arm(p, 0, oc + Vector3(0.13, 0.05, -0.08), Vector3(0.4, -1.0, 0.0))
		_arm(p, 1, oc + Vector3(-0.13, 0.05, -0.08), Vector3(-0.4, -1.0, 0.0))
		_put(p, FighterPose.WRIST_L, Vector3(0.0, -0.8, 0.0))
		_put(p, FighterPose.WRIST_R, Vector3(0.0, -0.8, 0.0))
		# Trip: hips turn in, right leg reaps behind the partner's lead leg, arms pull.
		k = GKey.new()
		actions[StringName("trip_" + String(role))] = k
		p = _begin(k, _key(&"clinch", role).pose, Basis.IDENTITY, 1.0)
		_put(p, FighterPose.HIP_ROT, Vector3(0.2, 0.55, 0.0))
		_put(p, FighterPose.SPINE_ROT, Vector3(0.3, 0.35, 0.05))
		_put(p, FighterPose.HIP_POS, Vector3(0.05, 0.84, 0.06))
		_put(p, FighterPose.FOOT_L, Vector3(0.12, PoseLibrary.ANKLE_Y, 0.12))
		_leg(p, 1, Vector3(-0.02, 0.2, 0.62), Vector3(0.2, 0.2, 1.0), 1.0)
		_put(p, FighterPose.FOOT_R_ROT, Vector3(0.3, 0.6, 0.0))
		var hl: Vector3 = p.v[FighterPose.HAND_L]
		var hr: Vector3 = p.v[FighterPose.HAND_R]
		_put(p, FighterPose.HAND_L, hl + Vector3(-0.08, -0.05, -0.08))
		_put(p, FighterPose.HAND_R, hr + Vector3(0.02, -0.08, -0.08))
		# (A sprawl in the clinch, against a trip, uses the standing sprawl key.)
		_build_clinch_strikes(role)


func _build_clinch_strikes(role: StringName) -> void:
	var base := _key(&"clinch", role)
	var oh: Vector3 = _lm["clinch_opp_head"]
	if not strikes.has(&"clinch"):
		strikes[&"clinch"] = {}
	var tab := {}
	strikes[&"clinch"][role] = tab
	# Knee: pull down with the grip, right knee drives up into the body.
	var w := GKey.new()
	var p := _begin(w, base.pose, Basis.IDENTITY, 1.0)
	_put(p, FighterPose.HIP_ROT, Vector3(0.05, -0.25, 0.0))
	_put(p, FighterPose.HIP_POS, Vector3(0.05, 0.88, -0.08))
	_leg(p, 1, Vector3(-0.15, 0.3, -0.42), Vector3(-0.1, -0.3, 1.0), 1.0)
	var i := GKey.new()
	p = _begin(i, base.pose, Basis.IDENTITY, 1.0)
	_put(p, FighterPose.HIP_ROT, Vector3(-0.15, -0.1, 0.0))
	_put(p, FighterPose.SPINE_ROT, Vector3(0.5, 0.1, -0.1))
	_put(p, FighterPose.HIP_POS, Vector3(0.05, 0.92, 0.04))
	_leg(p, 1, Vector3(-0.1, 0.42, 0.1), Vector3(0.0, 0.6, 1.0), 1.0)
	_put(p, FighterPose.FOOT_L_ROT, Vector3(0.2, -0.3, 0.0))
	_put(p, FighterPose.TOES, Vector3(-0.3, 0.0, 0.0))
	_put(p, FighterPose.HAND_L, base.pose.v[FighterPose.HAND_L] + Vector3(0.0, -0.1, -0.05))
	_put(p, FighterPose.HAND_R, base.pose.v[FighterPose.HAND_R] + Vector3(0.0, -0.1, -0.05))
	tab[&"knee"] = [w, i]
	# Short punch: right hand comes off the grip, short uppercut to the chin.
	w = GKey.new()
	p = _begin(w, base.pose, Basis.IDENTITY, 1.0)
	_put(p, FighterPose.HIP_ROT, Vector3(0.15, -0.35, 0.0))
	_put(p, FighterPose.SPINE_ROT, Vector3(0.38, -0.15, -0.1))
	_arm(p, 1, Vector3(-0.26, 1.08, 0.08), Vector3(-0.5, -1.0, -0.3))
	i = GKey.new()
	p = _begin(i, base.pose, Basis.IDENTITY, 1.0)
	_put(p, FighterPose.HIP_ROT, Vector3(0.15, 0.25, 0.0))
	_put(p, FighterPose.SPINE_ROT, Vector3(0.3, 0.25, -0.1))
	_arm(p, 1, oh + Vector3(0.0, -0.13, -0.1), Vector3(-0.3, -1.0, -0.2))
	_put(p, FighterPose.WRIST_R, Vector3(-1.0, 0.0, 0.0))
	tab[&"short_punch"] = [w, i]


# --- Takedown / standup phases ----------------------------------------------------

func _build_transitions() -> void:
	# Top drives through onto the knees, chest forward, arms wrapped around the hips.
	var k := GKey.new()
	actions[&"td_drive"] = k
	var p := _top_base(k, 0.46, 1.0, 0.25, 0.2)
	_pelvis(p, Vector3(0.0, 0.46, 0.12))
	for s in 2:
		var sg := 1.0 if s == 0 else -1.0
		_knee_down(p, s, Vector3(0.3 * sg, 0.0, 0.6), Vector3(0.25 * sg, 0.0, -1.0))
		_arm(p, s, Vector3(0.2 * sg, 0.42, 0.75), Vector3(0.7 * sg, -0.4, -0.3))
	# Top entry at contact (takedown state, 0.35 m in front of the partner): low, head to
	# the outside of the partner's hip, arms around the thighs.
	k = GKey.new()
	actions[&"td_entry"] = k
	p = _begin(k, actions[&"shoot"].pose, Basis.IDENTITY, 1.0)
	_put(p, FighterPose.HIP_POS, Vector3(0.1, 0.58, -0.12))
	_put(p, FighterPose.HIP_ROT, Vector3(0.7, -0.3, 0.0))
	_put(p, FighterPose.SPINE_ROT, Vector3(0.3, -0.1, 0.12))
	_put(p, FighterPose.NECK_ROT, Vector3(0.1, -0.3, 0.0))
	_leg(p, 0, Vector3(0.2, PoseLibrary.ANKLE_Y, 0.3), Vector3(0.3, 0.0, 1.0), 0.0)
	_leg(p, 1, Vector3(-0.15, 0.11, -0.65), Vector3(-0.1, -0.7, 1.0), 0.0)
	_arm(p, 0, Vector3(0.2, 0.6, 0.48), Vector3(0.8, -0.4, -0.2))
	_arm(p, 1, Vector3(-0.15, 0.62, 0.5), Vector3(-0.8, -0.4, -0.2))
	# Bottom: knees buckle, falling backwards, arms reaching for the shoulders.
	k = GKey.new()
	actions[&"td_fall"] = k
	p = _begin(k, downs.buckle, Basis.IDENTITY, 0.0)
	_put(p, FighterPose.HIP_POS, Vector3(0.0, 0.6, -0.15))
	_put(p, FighterPose.HIP_ROT, Vector3(-0.35, 0.0, 0.0))
	_put(p, FighterPose.SPINE_ROT, Vector3(-0.1, 0.0, 0.0))
	_put(p, FighterPose.NECK_ROT, Vector3(0.35, 0.0, 0.0))
	_put(p, FighterPose.MISC, Vector3(0.5, 0.0, 0.0))
	_put(p, FighterPose.FOOT_L, Vector3(0.15, PoseLibrary.ANKLE_Y, 0.2))
	_put(p, FighterPose.FOOT_R, Vector3(-0.17, PoseLibrary.ANKLE_Y, -0.05))
	_put(p, FighterPose.FOOT_L_ROT, Vector3(0.0, -0.1, 0.0))
	_put(p, FighterPose.FOOT_R_ROT, Vector3(0.0, -0.3, 0.0))
	_arm(p, 0, Vector3(0.12, 0.95, 0.3), Vector3(0.8, -0.5, -0.3))
	_arm(p, 1, Vector3(-0.22, 0.92, 0.26), Vector3(-0.8, -0.5, -0.3))
	# Stand up: sit up with a hand posted behind (technical stand-up)...
	k = GKey.new()
	actions[&"sit_post"] = k
	p = _begin(k, lib.stance, Basis.IDENTITY, 0.0)
	_pelvis(p, Vector3(0.0, 0.16, 0.0))
	_put(p, FighterPose.HIP_ROT, Vector3(-0.3, 0.25, 0.0))
	_put(p, FighterPose.SPINE_ROT, Vector3(0.35, 0.1, 0.0))
	_put(p, FighterPose.NECK_ROT, Vector3(0.1, 0.0, 0.0))
	_put(p, FighterPose.TOES, Vector3.ZERO)
	_put(p, FighterPose.MISC, Vector3(0.9, 0.0, 0.0))
	_leg(p, 0, Vector3(0.18, 0.085, 0.42), Vector3(0.3, 1.0, 0.3), 0.0)
	_flat_foot(p, 0, 0.1)
	_leg(p, 1, Vector3(-0.28, 0.085, 0.22), Vector3(-1.0, 0.6, 0.2), 0.0)
	_flat_foot(p, 1, -0.4)
	_arm(p, 1, Vector3(-0.3, 0.07, -0.32), Vector3(-0.3, 0.0, -1.0))
	var head := _head_w(p)
	_arm(p, 0, head + Vector3(0.1, -0.15, 0.2), Vector3(0.6, -1.0, 0.0))
	# ...then up onto one knee, lead foot planted, hands back up.
	k = GKey.new()
	actions[&"rise_knee"] = k
	p = _top_base(k, 0.5, 0.25, 0.15, 0.1)
	_pelvis(p, Vector3(0.0, 0.5, -0.06))
	_put(p, FighterPose.HIP_ROT, Vector3(0.25, -0.25, 0.0))
	_leg(p, 0, Vector3(0.15, PoseLibrary.ANKLE_Y, 0.36), Vector3(0.15, 0.0, 1.0), 0.0)
	_put(p, FighterPose.FOOT_L_ROT, Vector3(0.0, -0.2, 0.0))
	_knee_down(p, 1, Vector3(-0.1, 0.0, -0.35), Vector3(-0.1, 0.0, -1.0))
	_put(p, FighterPose.MISC, Vector3(0.9, 0.0, 1.0))
	head = _head_w(p)
	_arm(p, 0, head + Vector3(0.12, -0.2, 0.25), Vector3(0.35, -1.0, -0.2))
	_arm(p, 1, head + Vector3(-0.1, -0.18, 0.18), Vector3(-0.3, -1.0, -0.1))


func _build_choke() -> void:
	# Rear-naked choke: right forearm under the chin, hand to the far shoulder, left hand
	# behind the head, chest pressed into the back.
	var base := _key(&"back", &"top")
	var p := _begin(choke_key, base.pose, Basis.IDENTITY, 0.0)
	var bh := _partner(&"back", &"top", &"head")
	_put(p, FighterPose.SPINE_ROT, Vector3(0.6, -0.1, 0.0))
	_put(p, FighterPose.CLAV_R, Vector3(0.45, 0.1, 0.0))
	_arm(p, 1, bh + Vector3(0.13, -0.17, 0.03), Vector3(-0.3, -0.3, 1.0))
	_arm(p, 0, bh + Vector3(0.06, 0.04, -0.1), Vector3(1.0, 0.3, -0.3))
	_put(p, FighterPose.NECK_ROT, Vector3(0.25, 0.4, 0.0))
	_lm["choke_arm"] = top_to_bottom(&"back", bh + Vector3(0.0, -0.17, 0.1))


func _build_strikes() -> void:
	for st: StringName in GROUND_STATES:
		var tab := {}
		strikes[st] = { &"top": tab, &"bottom": {} }
		var base := _key(st, &"top")
		var head := _partner(st, &"top", &"head")
		var chest := _partner(st, &"top", &"chest")
		var up: Vector3 = _lm[String(st) + "_bottom"].chest_up
		# Face surface: from the head centre towards where the partner looks.
		var face := head + up * 0.1
		face.y = maxf(face.y, 0.2)
		for id: StringName in TOP_STRIKES:
			var w := GKey.new()
			var p := _begin(w, base.pose, Basis.IDENTITY, 0.0)
			var sh := _shoulder_w(p, 1)
			var i := GKey.new()
			match id:
				&"g_punch":
					_arm(p, 1, sh + Vector3(-0.08, 0.3, -0.12), Vector3(-0.6, -0.2, -1.0))
					_put(p, FighterPose.SPINE_ROT, base.pose.v[FighterPose.SPINE_ROT] + Vector3(-0.15, -0.3, 0.0))
					p = _begin(i, base.pose, Basis.IDENTITY, 0.0)
					_put(p, FighterPose.SPINE_ROT, base.pose.v[FighterPose.SPINE_ROT] + Vector3(0.15, 0.3, 0.0))
					_arm(p, 1, face + Vector3(0.0, 0.03, 0.0), Vector3(-0.5, 0.3, -1.0))
					_put(p, FighterPose.WRIST_R, Vector3(1.2, 0.0, 0.0))
				&"g_elbow":
					_arm(p, 1, sh + Vector3(0.02, 0.38, 0.05), Vector3(-0.8, 0.8, 0.0))
					_put(p, FighterPose.SPINE_ROT, base.pose.v[FighterPose.SPINE_ROT] + Vector3(-0.2, -0.3, 0.1))
					p = _begin(i, base.pose, Basis.IDENTITY, 0.0)
					_put(p, FighterPose.SPINE_ROT, base.pose.v[FighterPose.SPINE_ROT] + Vector3(0.25, 0.35, -0.1))
					var tgt := face + Vector3(0.24, 0.12, 0.0)
					tgt.y = maxf(tgt.y, 0.25)
					_arm(p, 1, tgt, Vector3(-0.4, -0.6, 0.6))
				_:  # g_body
					_arm(p, 1, sh + Vector3(-0.15, 0.15, -0.2), Vector3(-0.8, 0.0, -0.6))
					_put(p, FighterPose.SPINE_ROT, base.pose.v[FighterPose.SPINE_ROT] + Vector3(-0.1, -0.25, 0.0))
					p = _begin(i, base.pose, Basis.IDENTITY, 0.0)
					_put(p, FighterPose.SPINE_ROT, base.pose.v[FighterPose.SPINE_ROT] + Vector3(0.1, 0.25, 0.0))
					var rib := chest + Basis(Vector3.UP, -float(LAYOUT[st].z)) * Vector3(0.17, 0.02, 0.06)
					rib.y = maxf(rib.y, 0.18)
					_arm(p, 1, rib, Vector3(-0.7, 0.0, -0.6))
			tab[id] = [w, i]
	# Up-punch from guard: right hand from the chest up to the top's face.
	var gb := _key(&"guard", &"bottom")
	var w2 := GKey.new()
	var p2 := _begin(w2, gb.pose, gb.root, 0.0)
	var sh2 := _shoulder_w(p2, 1)
	_arm(p2, 1, sh2 + Vector3(-0.05, 0.12, 0.12), Vector3(-1.0, -0.2, 0.0))
	var i2 := GKey.new()
	p2 = _begin(i2, gb.pose, gb.root, 0.0)
	var th := _partner(&"guard", &"bottom", &"head")
	_arm(p2, 1, th + Vector3(0.0, -0.06, -0.12), Vector3(-1.0, -0.3, 0.0))
	_put(p2, FighterPose.SPINE_ROT, gb.pose.v[FighterPose.SPINE_ROT] + Vector3(0.15, 0.0, 0.15))
	_put(p2, FighterPose.WRIST_R, Vector3(1.2, 0.0, 0.0))
	strikes[&"guard"][&"bottom"][&"g_up_punch"] = [w2, i2]


# =============================================================================
# Evaluate
# =============================================================================

## Pose of a state's steady hold (used as the target and as the blend source).
func _hold_pose(state: StringName, role: StringName, a: CombatAnimState, block: float, out: FighterPose,
		from_down: bool) -> Transform3D:
	match state:
		&"":
			out.assign(standing.pose)
			live = 1.0
			return Transform3D.IDENTITY
		&"clinch":
			var k: GKey = hold[&"clinch"].get(role, hold[&"clinch"][&"held"])
			out.assign(k.pose)
			if block > 0.001:
				_arms_toward(out, lib.stance, block)
			live = 1.0
			return Transform3D.IDENTITY
		&"takedown":
			var r := &"top" if role == &"top" else &"bottom"
			var land := &"side_control" if (from_down or a.grapple_action == &"dive") else &"guard"
			var k: GKey = hold[land][r]
			out.assign(k.pose)
			live = 0.0
			return Transform3D(k.root, Vector3.ZERO)
		&"standup":
			out.assign(standing.pose)
			live = 1.0
			return Transform3D.IDENTITY
	if hold.has(state):
		var k: GKey = hold[state].get(role, hold[state][&"bottom"])
		out.assign(k.pose)
		live = 0.0
		return Transform3D(k.root, Vector3.ZERO)
	out.assign(standing.pose)
	live = 1.0
	return Transform3D.IDENTITY


static func blend_xf(a: Transform3D, b: Transform3D, t: float) -> Transform3D:
	if t <= 0.0:
		return a
	if t >= 1.0:
		return b
	var q := a.basis.get_rotation_quaternion().slerp(b.basis.get_rotation_quaternion(), t)
	return Transform3D(Basis(q), a.origin.lerp(b.origin, t))


func _arms_toward(p: FighterPose, target: FighterPose, w: float) -> void:
	for ch: int in ARM_CHANNELS:
		p.v[ch] = p.v[ch].lerp(target.v[ch], w)


func _lerp_key(out: FighterPose, xf: Transform3D, k: GKey, w: float) -> Transform3D:
	if w <= 0.0:
		return xf
	out.lerp_poses(out, k.pose, minf(w, 1.0))
	live = lerpf(live, k.live, minf(w, 1.0))
	return blend_xf(xf, Transform3D(k.root, Vector3.ZERO), w)


## Main entry: writes the key-space pose (absolute goals) into `out` and returns the root
## transform. Afterwards `live` holds the weight of the live standing layers.
## `from_down`: the fighter was lying (Phase 3 down state) when the grapple started.
func evaluate(a: CombatAnimState, out: FighterPose, t: float, from_down: bool) -> Transform3D:
	var state := a.grapple
	var role := a.grapple_role
	var gt := maxf(a.grapple_time, 0.0)
	var block := clampf(a.block, 0.0, 1.0)
	var xf: Transform3D
	match state:
		&"takedown":
			xf = _takedown(a, out, gt, from_down)
		&"standup":
			xf = _standup(a, out, gt, block, from_down)
		_:
			xf = _hold_pose(state, role, a, block, out, from_down)
			var bt := SWAP_BLEND_TIME if (a.grapple_prev_role != role and a.grapple_prev != &"") else BLEND_TIME
			if gt < bt:
				var w := _smooth(gt / bt)
				var cur_live := live
				var pxf := _hold_pose(a.grapple_prev, a.grapple_prev_role, a, block, _ka, from_down)
				var prev_live := live
				out.lerp_poses(_ka, out, w)
				live = lerpf(prev_live, cur_live, w)
				xf = blend_xf(pxf, xf, w)
	xf = _action(a, out, xf, t)
	root = xf
	return xf


func _takedown(a: CombatAnimState, out: FighterPose, gt: float, from_down: bool) -> Transform3D:
	var dive := a.grapple_action == &"dive"
	var dur := TAKEDOWN_TIME
	if dive:
		dur = a.grapple_action_len if a.grapple_action_len > 0.0 else DIVE_TIME
	var u := clampf(gt / dur, 0.0, 1.0)
	var block := clampf(a.block, 0.0, 1.0)
	# Start pose: the previous state (standing, clinch) or lying (dive on a downed fighter).
	var xf0: Transform3D
	if a.grapple_role == &"bottom" and from_down:
		xf0 = downs.lying(a, _kb)
		xf0 = _centre_on_hips(_kb, xf0)
	else:
		xf0 = _hold_pose(a.grapple_prev, a.grapple_prev_role, a, block, _kb, false)
	var live0 := live if not (a.grapple_role == &"bottom" and from_down) else 0.0
	var land := &"side_control" if (dive or from_down) else &"guard"
	if a.grapple_role == &"top":
		var end: GKey = hold[land][&"top"]
		var mid: GKey = actions[&"dive"] if dive else actions[&"td_entry"]
		var drive: GKey = actions[&"td_drive"]
		if u < 0.3:
			var w := _smooth(u / 0.3)
			out.lerp_poses(_kb, mid.pose, w)
			live = lerpf(live0, mid.live * 0.6, w)
			return blend_xf(xf0, Transform3D.IDENTITY, w)
		if u < 0.65:
			var w := _smooth((u - 0.3) / 0.35)
			out.lerp_poses(mid.pose, drive.pose, w)
			live = lerpf(0.6, 0.0, w)
			return Transform3D.IDENTITY
		out.lerp_poses(drive.pose, end.pose, _smooth((u - 0.65) / 0.35))
		live = 0.0
		return Transform3D(end.root, Vector3.ZERO)
	# Bottom.
	var lie: GKey = hold[land][&"bottom"]
	if from_down:
		var w := _smooth(u / 0.6)
		out.lerp_poses(_kb, lie.pose, w)
		live = 0.0
		return blend_xf(xf0, Transform3D(lie.root, Vector3.ZERO), w)
	var fall: GKey = actions[&"td_fall"]
	if u < 0.35:
		var w := _smooth(u / 0.35)
		out.lerp_poses(_kb, fall.pose, w)
		live = lerpf(live0, 0.0, w)
		return blend_xf(xf0, Transform3D.IDENTITY, w)
	# Tipping over backwards accelerates (gravity).
	var v := (u - 0.35) / 0.65
	out.lerp_poses(fall.pose, lie.pose, _smooth(v))
	live = 0.0
	return blend_xf(Transform3D.IDENTITY, Transform3D(lie.root, Vector3.ZERO), minf(1.0, v * v * 1.15))


## Phase 3 lying root pivots at the feet; recentre it so the hips sit over the root.
func _centre_on_hips(p: FighterPose, xf: Transform3D) -> Transform3D:
	var pel := xf * (p.v[FighterPose.HIP_POS] as Vector3)
	return Transform3D(xf.basis, xf.origin - Vector3(pel.x, 0.0, pel.z))


func _standup(a: CombatAnimState, out: FighterPose, gt: float, block: float, from_down: bool) -> Transform3D:
	var u := clampf(gt / STANDUP_TIME, 0.0, 1.0)
	var xf0 := _hold_pose(a.grapple_prev, a.grapple_prev_role, a, block, _kb, from_down)
	var live0 := live
	# The loser of a finished fight stays down.
	if a.grapple_role == &"bottom" and (a.ko or a.tapped):
		out.assign(_kb)
		live = live0
		return xf0
	var rise: GKey = actions[&"rise_knee"]
	if a.grapple_role == &"top" or a.grapple_prev == &"clinch" or live0 > 0.5:
		if u < 0.45:
			var w := _smooth(u / 0.45)
			out.lerp_poses(_kb, rise.pose, w)
			live = lerpf(live0, 0.0, w)
			return blend_xf(xf0, Transform3D.IDENTITY, w)
		var w2 := _smooth((u - 0.45) / 0.55)
		out.lerp_poses(rise.pose, standing.pose, w2)
		live = w2
		return Transform3D.IDENTITY
	var sit: GKey = actions[&"sit_post"]
	if u < 0.35:
		var w := _smooth(u / 0.35)
		out.lerp_poses(_kb, sit.pose, w)
		live = 0.0
		return blend_xf(xf0, Transform3D.IDENTITY, w)
	if u < 0.7:
		out.lerp_poses(sit.pose, rise.pose, _smooth((u - 0.35) / 0.35))
		live = 0.0
		return Transform3D.IDENTITY
	var w3 := _smooth((u - 0.7) / 0.3)
	out.lerp_poses(rise.pose, standing.pose, w3)
	live = w3
	return Transform3D.IDENTITY


## Timed actions on top of the state pose.
func _action(a: CombatAnimState, out: FighterPose, xf: Transform3D, t: float) -> Transform3D:
	var id := a.grapple_action
	if id == &"":
		return xf
	var at := maxf(a.grapple_action_time, 0.0)
	var al := a.grapple_action_len
	var state := a.grapple
	var role := a.grapple_role
	if STRIKES.has(id):
		return _strike(a, id, at, out, xf)
	if al <= 0.0:
		al = 0.5
	var u := clampf(at / al, 0.0, 1.0)
	match id:
		&"clinch_reach":
			return _lerp_key(out, xf, actions[id], _smooth(u / 0.8))
		&"whiff":
			return _lerp_key(out, xf, actions[id], _smooth(u / 0.3) * (1.0 - _smooth((u - 0.55) / 0.45)))
		&"shoot":
			return _lerp_key(out, xf, actions[id], _smooth(u / 0.6))
		&"dive":
			if state == &"takedown":
				return xf
			return _lerp_key(out, xf, actions[id], _smooth(u / 0.7))
		&"sprawl":
			return _lerp_key(out, xf, actions[id], _smooth(u / 0.25) * (1.0 - _smooth((u - 0.72) / 0.28)))
		&"stuffed":
			return _lerp_key(out, xf, actions[id], _smooth(u / 0.15) * (1.0 - _smooth((u - 0.6) / 0.4)))
		&"break":
			var k: GKey = actions[&"break_control" if role == &"control" else &"break_held"]
			return _lerp_key(out, xf, k, _smooth(u / 0.4) * (1.0 - _smooth((u - 0.7) / 0.3)))
		&"trip":
			var k: GKey = actions[&"trip_control" if role == &"control" else &"trip_held"]
			return _lerp_key(out, xf, k, _smooth(u / 0.55))
		&"choke_sink":
			return _lerp_key(out, xf, choke_key, _smooth(u / 0.85))
		&"choking":
			xf = _lerp_key(out, xf, choke_key, 1.0)
			# Squeeze: chest into the back, elbow pulls in, pulsing with the progress.
			var sq := clampf(a.choke, 0.0, 1.0) * (0.6 + 0.4 * absf(sin(t * 5.0)))
			out.v[FighterPose.SPINE_ROT] += Vector3(-0.12 * sq, 0.0, 0.0)
			out.v[FighterPose.HAND_R] += Vector3(0.02, 0.0, -0.04) * sq
			return xf
		&"getup":
			var w := _smooth(u / 0.55) * 0.8
			if u > 0.85 and not a.grapple_action_ok:
				w *= 1.0 - _smooth((u - 0.85) / 0.15)
			return _lerp_key(out, xf, actions[&"sit_post"], w)
		&"standup":
			return _lerp_key(out, xf, actions[&"rise_knee"], _smooth(u / 0.8) * 0.6)
		&"advance":
			var e := sin(PI * u)
			_add_w(out, xf, FighterPose.HIP_POS, Vector3(0.06, 0.1, 0.08) * e)
			_add_w(out, xf, FighterPose.FOOT_L, Vector3(0.05, 0.05, 0.12) * e)
			_add_w(out, xf, FighterPose.FOOT_R, Vector3(0.05, 0.05, 0.12) * sin(PI * clampf(u * 1.4 - 0.4, 0.0, 1.0)))
			out.v[FighterPose.SPINE_ROT] += Vector3(0.15 * e, 0.0, 0.0)
			return xf
		&"escape":
			# Bridge (hips up), then shrimp (hips out to the side, turn onto the hip).
			var b := sin(PI * clampf(u / 0.55, 0.0, 1.0))
			var sh := sin(PI * clampf((u - 0.35) / 0.65, 0.0, 1.0))
			_add_w(out, xf, FighterPose.HIP_POS, Vector3(-0.14 * sh, 0.16 * b, -0.04 * sh))
			for s in 2:
				_add_w(out, xf, FighterPose.FOOT_L + s, Vector3(0.0, 0.02 * b, -0.06 * b))
			return blend_xf(xf, Transform3D(Basis(Vector3(0, 0, 1), -0.45 * sh) * xf.basis, xf.origin), 1.0)
		&"sweep":
			var e := sin(PI * u)
			var r := _smooth(u / 0.7) * (1.0 - _smooth((u - 0.8) / 0.2))
			_add_w(out, xf, FighterPose.HIP_POS, Vector3(0.0, 0.18 * e, 0.0))
			for s in 2:
				_add_w(out, xf, FighterPose.FOOT_L + s, Vector3(0.1, 0.22 * e, 0.0))
				_add_w(out, xf, FighterPose.HAND_L + s, Vector3(0.12, 0.0, 0.1) * e)
			return Transform3D(Basis(Vector3(0, 0, 1), 0.5 * r) * xf.basis, xf.origin)
	return xf


## Adds a node-frame offset to a position channel of a pose under root `xf`.
func _add_w(p: FighterPose, xf: Transform3D, ch: int, d: Vector3) -> void:
	p.v[ch] += xf.basis.inverse() * d


func _strike(a: CombatAnimState, id: StringName, at: float, out: FighterPose, xf: Transform3D) -> Transform3D:
	var state := a.grapple
	var role := a.grapple_role
	if not strikes.has(state):
		return xf
	var by_role: Dictionary = strikes[state]
	if not by_role.has(role):
		return xf
	var tab: Dictionary = by_role[role]
	if not tab.has(id):
		return xf
	var keys: Array = tab[id]
	var wk: GKey = keys[0]
	var ik: GKey = keys[1]
	var tw: Vector2 = STRIKES[id]
	var t_imp := tw.x
	var t_rec := tw.y
	# Wind-up (first 55 % of the time to impact), extension exactly at impact, hold, recover.
	if at < t_imp:
		var u := at / t_imp
		if u < 0.55:
			_kc.lerp_poses(out, wk.pose, _smooth(u / 0.55))
		else:
			_kc.lerp_poses(wk.pose, ik.pose, _smooth((u - 0.55) / 0.45))
		out.assign(_kc)
		return xf
	var v := (at - t_imp) / t_rec
	if v < 0.15:
		out.assign(ik.pose)
		return xf
	var w := 1.0 - _smooth((v - 0.15) / 0.85)
	out.lerp_poses(out, ik.pose, w)
	return xf


## Ground layers (weight gw = 1 - live): breathing, small hit reactions, cover-up, choke
## reactions, hand fighting, tap, rocked and KO. Works in body space of the current root.
func ground_layers(a: CombatAnimState, p: FighterPose, gw: float, t: float, dt: float) -> void:
	_ko_w += ((1.0 if (a.ko and a.grapple_role == &"bottom") else 0.0) - _ko_w) * (1.0 - exp(-6.0 * dt))
	if gw <= 0.001:
		return
	var inv := root.basis.inverse()
	p.v[FighterPose.SPINE_ROT] += Vector3(sin(t * TAU * 0.55) * 0.025 * gw, 0.0, 0.0)
	var bottom := a.grapple_role == &"bottom"
	var choked := bottom and a.grapple == &"back" and (a.choke > 0.0 or a.grapple_action == &"hand_fight" or a.tapped)
	# Head / body flinch.
	if a.hit_zone != &"" and a.hit_age >= 0.0 and a.hit_age < 0.45:
		var age := a.hit_age
		var env := _smooth(age / 0.05) * (1.0 - _smooth((age - 0.05) / 0.4))
		var s := env * clampf(a.hit_strength, 0.0, 1.0) * gw
		var side := clampf(a.hit_side, -1.0, 1.0)
		if a.hit_blocked:
			s *= 0.4
		if a.hit_zone == &"head":
			p.v[FighterPose.NECK_ROT] += Vector3(-0.3 * s, -side * 0.55 * s, side * 0.25 * s)
			p.v[FighterPose.ADD_SPINE_ROT] += Vector3(-0.06 * s, -side * 0.06 * s, 0.0)
		else:
			p.v[FighterPose.ADD_SPINE_ROT] += Vector3(0.22 * s, 0.0, side * 0.08 * s)
			p.v[FighterPose.NECK_ROT] += Vector3(0.12 * s, 0.0, 0.0)
			p.v[FighterPose.HAND_L] += Vector3(-0.02, -0.04, -0.02) * s
			p.v[FighterPose.HAND_R] += Vector3(0.02, -0.04, -0.02) * s
	var head := rig.fk_head(p)
	var cb := rig.fk_chest(p.v[FighterPose.HIP_POS], p.v[FighterPose.HIP_ROT], p.v[FighterPose.SPINE_ROT]).basis
	# Choked: head strains back, both hands on the choking arm (hand fighting), tapping.
	if choked:
		var c := clampf(maxf(a.choke * 4.0, 1.0 if a.grapple_action == &"hand_fight" else 0.0), 0.0, 1.0) * gw
		p.v[FighterPose.NECK_ROT] += Vector3(-0.25 * a.choke, 0.0, 0.1 * a.choke) * gw
		var arm: Vector3 = inv * (_lm["choke_arm"] as Vector3)
		var tug := 0.0
		if a.grapple_action == &"hand_fight":
			var hu := clampf(a.grapple_action_time / maxf(a.grapple_action_len, HAND_FIGHT_TIME), 0.0, 1.0)
			tug = sin(PI * hu)
		for s in 2:
			var sg := 1.0 if s == 0 else -1.0
			var tgt := arm + inv * Vector3(0.08 * sg - 0.02, -0.03 - 0.06 * tug, 0.05 + 0.03 * tug)
			p.v[FighterPose.HAND_L + s] = (p.v[FighterPose.HAND_L + s] as Vector3).lerp(tgt, c)
			p.v[FighterPose.ELBOW_L + s] = (p.v[FighterPose.ELBOW_L + s] as Vector3).lerp(inv * Vector3(0.6 * sg, -1.0, 0.2), c)
		if a.tapped:
			# Left hand taps the choking arm, ~4 taps per second.
			var tap := absf(sin(t * TAU * 2.0))
			var tgt := arm + inv * Vector3(0.12, 0.02 + 0.09 * tap, 0.08)
			p.v[FighterPose.HAND_L] = (p.v[FighterPose.HAND_L] as Vector3).lerp(tgt, gw)
			p.v[FighterPose.ELBOW_L] = inv * Vector3(1.0, -0.3, 0.2)
	else:
		# Cover-up: both gloves over the face.
		var b := clampf(a.block, 0.0, 1.0) * gw
		if b > 0.001:
			for s in 2:
				var sg := 1.0 if s == 0 else -1.0
				var tgt := head + cb * Vector3(0.065 * sg, -0.02, 0.15)
				p.v[FighterPose.HAND_L + s] = (p.v[FighterPose.HAND_L + s] as Vector3).lerp(tgt, b)
				p.v[FighterPose.ELBOW_L + s] = (p.v[FighterPose.ELBOW_L + s] as Vector3).lerp(cb * Vector3(0.35 * sg, -1.0, 0.25), b)
				p.v[FighterPose.WRIST_L + s] = (p.v[FighterPose.WRIST_L + s] as Vector3).lerp(Vector3(0.6 * sg, 0.0, 0.0), b)
			p.v[FighterPose.NECK_ROT] += Vector3(0.15 * b, 0.0, 0.0)
	# Rocked: head lolls and wobbles, arms go slack towards the mat.
	var r := clampf(a.rocked, 0.0, 1.0) * gw
	if r > 0.001:
		p.v[FighterPose.NECK_ROT] += Vector3(sin(t * 1.7) * 0.15, sin(t * 1.1 + 1.0) * 0.3, sin(t * 2.3) * 0.15) * r
		var m: Vector3 = p.v[FighterPose.MISC]
		p.v[FighterPose.MISC] = Vector3(m.x * (1.0 - 0.5 * r), m.y, m.z)
		if bottom:
			for s in 2:
				p.v[FighterPose.HAND_L + s] += inv * Vector3(0.0, -0.08, 0.0) * r
	# KO (bottom): limp, arms drop to the mat, head turned away, no gaze.
	var k := _ko_w * gw
	if k > 0.001:
		var m2: Vector3 = p.v[FighterPose.MISC]
		p.v[FighterPose.MISC] = Vector3(m2.x * (1.0 - k), m2.y, m2.z)
		p.v[FighterPose.NECK_ROT] = (p.v[FighterPose.NECK_ROT] as Vector3).lerp(Vector3(0.1, 0.6, 0.3), k)
		for s in 2:
			var sg := 1.0 if s == 0 else -1.0
			p.v[FighterPose.HAND_L + s] += inv * Vector3(0.25 * sg, -0.6, 0.0) * k
