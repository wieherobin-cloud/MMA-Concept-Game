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
	## Height correction of the grips (hold keys): partner root in this key's node frame
	## and each hand goal relative to it (node frame, built at scale 1 for both).
	var grip_p := Vector3.ZERO
	var grip_d := PackedVector3Array([Vector3.ZERO, Vector3.ZERO])
	var grip_on := false
	## Technique keys: which hands hold the partner (1) and get the size fix.
	var grip_mask := Vector2(1.0, 1.0)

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
# Cache of the PREVIOUS state's hold pose (blends and transitions evaluate it every frame,
# but it only changes with the state; clinch with a raised guard is never cached).
var _hp_pose := FighterPose.new()
var _hp_valid := false
var _hp_state := &""
var _hp_role := &""
var _hp_down := false
var _hp_dive := false
var _hp_land := &""
var _hp_xf := Transform3D.IDENTITY
var _hp_live := 1.0
var _kc := FighterPose.new()
## Scratch pose of _lerp_key.
var _kl := FighterPose.new()
## Scratch pose of the shoot (arms leading the body).
var _kd := FighterPose.new()
var _ko_w := 0.0
var _keep_arms := PackedVector3Array([Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO])
# Last technique frame (finish / release blends): pose, root, live, animator time, id,
# state and role it was played in; start of the release after a failed technique.
var _tk_pose := FighterPose.new()
var _tk_xf := Transform3D.IDENTITY
var _tk_live := 0.0
var _tk_t := -1.0
var _tk_id := &""
var _tk_state := &""
var _tk_role := &""
var _rel_t0 := -1.0
var _rel_xf := Transform3D.IDENTITY
# Technique key being built (_grip marks its gripping hands).
var _cur_key: GKey = null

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


## Where the top's pose of state `st` sits in his node frame right now: exact from the
## partner's node (opp_pos / opp_yaw) while the node is still moving towards the state's
## layout, else from the layout of state `at` (the node's state).
static func _node_fix(a: CombatAnimState, at: StringName, st: StringName) -> Transform3D:
	if not LAYOUT.has(st):
		return Transform3D.IDENTITY
	if a == null or not a.opp_valid:
		return layout_shift(at, st)
	var l: Vector3 = LAYOUT[st]
	var b_in_top := Transform3D(Basis(Vector3.UP, a.opp_yaw), Vector3(a.opp_pos.x, 0.0, a.opp_pos.z))
	return b_in_top * Transform3D(Basis(Vector3.UP, l.z), Vector3(l.y, 0.0, l.x))


## Top node frame of state `to` expressed in the top node frame of state `from` (same
## bottom node): where the top's pose of `to` sits while his node is still at `from`.
static func layout_shift(from: StringName, to: StringName) -> Transform3D:
	if from == to or not LAYOUT.has(from) or not LAYOUT.has(to):
		return Transform3D.IDENTITY
	var lf: Vector3 = LAYOUT[from]
	var lt: Vector3 = LAYOUT[to]
	var tf := Transform3D(Basis(Vector3.UP, lf.z), Vector3(lf.y, 0.0, lf.x))
	var tt := Transform3D(Basis(Vector3.UP, lt.z), Vector3(lt.y, 0.0, lt.x))
	return tf.affine_inverse() * tt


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
	_hp_valid = false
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
	_declip_ground(&"top")
	for st: StringName in GROUND_STATES:
		_collect(st, &"top")
	_build_bottom_limbs()
	_declip_ground(&"bottom")
	for st: StringName in GROUND_STATES:
		_collect(st, &"bottom")
	_build_clinch()
	_declip_clinch()
	_build_standing_actions()
	_build_shots()
	_build_transitions()
	_build_choke()
	_build_strikes()
	_build_techniques()
	_settle_all_grips()
	_build_grip_fix()
	_build_td_follow()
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


# --- Contact geometry ------------------------------------------------------------
# Capsule model of the body (model units ~ metres) used to put gloves ON a body part:
# a grip target = closest point on the part's axis + outward direction * (radius + glove).
# tests/test_anim_grapple_look.gd measures with the same model.
const FIST_R := 0.05
const R_CHEST := 0.13
const R_PELVIS := 0.13
const R_HEAD := 0.1
const R_NECK := 0.06
const R_THIGH := 0.075
const R_FORE := 0.04
const R_UPPER := 0.05


## Model-space transform of bone `b` from the skeleton's current LOCAL poses (build only).
func _bone_m(b: int) -> Transform3D:
	var sk := rig.skeleton
	var t := sk.get_bone_pose(b)
	var par := sk.get_bone_parent(b)
	while par >= 0:
		t = sk.get_bone_pose(par) * t
		par = sk.get_bone_parent(par)
	return t


## Body landmarks of pose `p` under root `r` (node frame of that fighter). Points and the
## chest axes (fwd = chest front, up = along the spine, left).
func _marks(p: FighterPose, r: Basis) -> Dictionary:
	rig.apply(p)
	var m := {}
	var hd := _bone_m(rig.b_head)
	m.head = r * (hd * Vector3(0.0, 0.09, 0.02))
	m.neck = r * _bone_m(rig.b_neck).origin.lerp(hd.origin, 0.5)
	m.s1 = r * _bone_m(rig.b_spine[0]).origin
	m.s3 = r * _bone_m(rig.b_spine[2]).origin
	m.pelvis = r * _bone_m(rig.b_pelvis).origin
	var cb := r * rig.chest_xf.basis
	m.fwd = (cb * Vector3(0, 0, 1)).normalized()
	m.up = (cb * Vector3(0, 1, 0)).normalized()
	m.left = (cb * Vector3(1, 0, 0)).normalized()
	var pb := r * Basis.from_euler(p.v[FighterPose.HIP_ROT], EULER_ORDER_YXZ)
	m.pfwd = (pb * Vector3(0, 0, 1)).normalized()
	for s in 2:
		var sx := "_l" if s == 0 else "_r"
		m["hip" + sx] = r * _bone_m(rig.b_thigh[s]).origin
		m["knee" + sx] = r * _bone_m(rig.b_calf[s]).origin
		m["ankle" + sx] = r * _bone_m(rig.b_foot[s]).origin
		m["sh" + sx] = r * _bone_m(rig.b_upper[s]).origin
		m["elbow" + sx] = r * _bone_m(rig.b_lower[s]).origin
		var hb := _bone_m(rig.b_hand[s])
		m["wrist" + sx] = r * hb.origin
		m["fist" + sx] = r * (hb * Vector3(0.0, FighterRig.FIST_OFFSET, 0.0))
	return m


const _DIRS: Array[String] = ["fwd", "up", "left", "pfwd"]


## Landmarks moved into another frame by `xf` (points transformed, axes rotated).
static func _xmarks(m: Dictionary, xf: Transform3D) -> Dictionary:
	var o := {}
	for k: String in m:
		var v: Vector3 = m[k]
		o[k] = xf.basis * v if _DIRS.has(k) else xf * v
	return o


## Frame change: node frame of the BOTTOM / held fighter -> node frame of the top / control.
static func xf_bottom_to_top(st: StringName) -> Transform3D:
	var l: Vector3 = LAYOUT[st]
	var b := Basis(Vector3.UP, -l.z)
	return Transform3D(b, -(b * Vector3(l.y, 0.0, l.x)))


## Two standing fighters facing each other at centre distance d: partner frame -> own frame.
static func xf_facing(d: float) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, PI), Vector3(0.0, 0.0, d))


## Closest point to `q` on segment a-b.
static func _closest(a: Vector3, b: Vector3, q: Vector3) -> Vector3:
	var ab := b - a
	var l2 := ab.length_squared()
	if l2 < 1e-9:
		return a
	return a + ab * clampf((q - a).dot(ab) / l2, 0.0, 1.0)


## Glove centre touching the capsule a-b (radius r) at the axis point nearest to `near`,
## on the side `dir` (made perpendicular to the axis). `sink` presses the glove in (m).
static func _on(a: Vector3, b: Vector3, r: float, near: Vector3, dir: Vector3, sink := 0.01) -> Vector3:
	var c := _closest(a, b, near)
	var ax := (b - a).normalized() if (b - a).length_squared() > 1e-9 else Vector3.ZERO
	var d := dir - ax * dir.dot(ax)
	if d.length_squared() < 1e-9:
		d = dir
	return c + d.normalized() * (r + FIST_R - sink)


## Glove of arm `s` onto the capsule a-b (radius r) near `near`, on side `dir` if the arm
## reaches it; otherwise the contact point turns round the capsule towards the shoulder
## until it is within reach (a grip that cannot reach stays ON the body, not inside it).
func _grip(p: FighterPose, s: int, a: Vector3, b: Vector3, r: float, near: Vector3, dir: Vector3,
		elbow: Vector3, min_y := 0.09, sink := 0.01) -> Vector3:
	var sh := _shoulder_w(p, s)
	var reach := rig.max_arm_reach(s) * 0.97
	var c := _closest(a, b, near)
	var to_sh := (sh - c).normalized()
	var g := Vector3.ZERO
	for i in 11:
		var d := dir.normalized().lerp(to_sh, float(i) / 10.0)
		g = _on(a, b, r, near, d, sink)
		g.y = maxf(g.y, min_y)
		if sh.distance_to(g) <= reach:
			break
	_arm(p, s, g, elbow)
	if _cur_key != null:
		_cur_key.grip_mask[s] = 1.0
	# The body part aimed at (axis point, node frame): _settle_grips keeps the glove on it.
	_grip_aim[p.get_instance_id() * 2 + s] = c
	return g


## Leans the torso forward (hip pitch) until the shoulder of side `s` is within `frac` of
## the arm's reach of `hand` (node frame). Returns the pitch added.
func _lean_to_reach(p: FighterPose, s: int, hand: Vector3, frac := 0.97, max_add := 0.9) -> float:
	var reach := rig.max_arm_reach(s) * frac
	var added := 0.0
	while added < max_add and _shoulder_w(p, s).distance_to(hand) > reach:
		p.v[FighterPose.SPINE_ROT] += Vector3(0.05, 0.0, 0.0)
		added += 0.05
	return added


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
	# Full landmark set in the partner's frame (_pm).
	var to_bt := xf_bottom_to_top(st)
	_lm["M_" + String(st) + "_" + String(role)] = _xmarks(_marks(k.pose, k.root), to_bt.affine_inverse() if top else to_bt)


## Full landmark set of the partner of (st, role), in this fighter's node frame.
func _pm(st: StringName, role: StringName) -> Dictionary:
	var other := &"bottom" if role == &"top" else &"top"
	return _lm["M_" + String(st) + "_" + String(other)]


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


## Pitches the torso (HIP_ROT.x in [lo, hi]) so the chest (spine_03) lands nearest to the
## node-frame point `target` in the y-z plane, then moves the pelvis up / down by the rest
## of the height error (clamped to `dy_max`). Hips stay over the root.
func _place_chest(p: FighterPose, target: Vector3, lo: float, hi: float, dy_max := 0.12) -> void:
	var best := lo
	var best_e := INF
	var hr: Vector3 = p.v[FighterPose.HIP_ROT]
	var x := lo
	while x <= hi + 1e-6:
		var c := _R * rig.fk_chest(p.v[FighterPose.HIP_POS], Vector3(x, hr.y, hr.z), p.v[FighterPose.SPINE_ROT]).origin
		var e := absf(c.z - target.z) + 0.3 * absf(c.y - target.y)
		if e < best_e:
			best_e = e
			best = x
		x += 0.02
	p.v[FighterPose.HIP_ROT] = Vector3(best, hr.y, hr.z)
	var c2 := _R * rig.fk_chest(p.v[FighterPose.HIP_POS], p.v[FighterPose.HIP_ROT], p.v[FighterPose.SPINE_ROT]).origin
	var dy := clampf(target.y - c2.y, -dy_max, dy_max)
	p.v[FighterPose.HIP_POS] += _Ri * Vector3(0.0, dy, 0.0)


func _build_tops() -> void:
	# Guard: kneeling up between the legs, posture up (back straight, head up), both hands
	# pinning the bottom's belly / lower chest.
	var st := &"guard"
	var m := _pm(st, &"top")
	var p := _top_base(_key(st, &"top"), 0.44, 0.3, 0.18, 0.35)
	for s in 2:
		var sg := 1.0 if s == 0 else -1.0
		_knee_down(p, s, Vector3(0.5 * sg, 0.0, 0.62), Vector3(0.25 * sg, 0.0, -1.0))
	var belly: Vector3 = (m.s1 as Vector3).lerp(m.s3, 0.25)
	var hands: Array[Vector3] = []
	for s in 2:
		var sg := 1.0 if s == 0 else -1.0
		hands.append(_on(m.s1, m.s3, R_CHEST, belly, (m.fwd as Vector3) + Vector3(0.35 * sg, 0.0, 0.0)))
	_lean_to_reach(p, 0, hands[0], 0.9, 0.6)
	_lean_to_reach(p, 1, hands[1], 0.9, 0.6)
	for s in 2:
		var sg := 1.0 if s == 0 else -1.0
		_arm(p, s, hands[s], Vector3(0.8 * sg, -0.4, -0.3))
	_put(p, FighterPose.WRIST_L, Vector3(0.0, -0.2, 0.0))
	_put(p, FighterPose.WRIST_R, Vector3(0.0, -0.2, 0.0))
	# Half guard: low, chest heavy on the bottom, right leg trapped; right arm crossface
	# (forearm across the jaw, hand behind the far side of the head), left arm underhook.
	st = &"half_guard"
	m = _pm(st, &"top")
	p = _top_base(_key(st, &"top"), 0.38, 1.0, 0.35, 0.3)
	_place_chest(p, (m.s3 as Vector3) + Vector3(0.0, 0.39, -0.15), 0.7, 1.4, 0.2)
	_knee_down(p, 0, Vector3(0.7, 0.0, 0.5), Vector3(0.4, 0.0, -1.0))
	_knee_down(p, 1, Vector3(-0.15, 0.0, 1.0), Vector3(-0.2, 0.0, -1.0))
	var own_ch := _R * rig.fk_chest(p.v[FighterPose.HIP_POS], p.v[FighterPose.HIP_ROT], p.v[FighterPose.SPINE_ROT]).origin
	var far := ((m.head as Vector3) - own_ch)
	far.y = 0.0
	_lean_to_reach(p, 1, _on(m.head, m.head, R_HEAD, m.head, far.normalized()))
	_grip(p, 1, m.head, m.head, R_HEAD, m.head, far.normalized() + Vector3(0.0, -0.15, 0.0), Vector3(-0.6, 0.6, -0.2), 0.1)
	_grip(p, 0, m.s1, m.s3, R_CHEST, (m.s1 as Vector3).lerp(m.s3, 0.8), -(m.fwd as Vector3) + far.normalized() * 0.6, Vector3(0.8, -0.2, -0.4))
	# Side control: chest-to-chest across the bottom, hips low, knees tight to the near
	# hip and shoulder; right arm crossface under the head, left arm blocks the near hip.
	st = &"side_control"
	m = _pm(st, &"top")
	p = _top_base(_key(st, &"top"), 0.22, 1.2, 0.25, 0.55)
	_pelvis(p, Vector3(0.0, 0.24, -0.07))
	var cs3: Vector3 = m.s3
	_place_chest(p, Vector3(cs3.x, cs3.y + 0.26, cs3.z - 0.03), 0.9, 1.6, 0.03)
	_knee_down(p, 0, Vector3(0.85, 0.0, 0.35), Vector3(0.1, 0.0, -1.0))
	_knee_down(p, 1, Vector3(-0.85, 0.0, 0.3), Vector3(-0.1, 0.0, -1.0))
	_put(p, FighterPose.NECK_ROT, Vector3(0.75, -0.45, 0.0))
	_put(p, FighterPose.MISC, Vector3(0.15, 1.0, 1.0))
	_lean_to_reach(p, 1, _on(m.head, m.head, R_HEAD, m.head, Vector3(0.0, -0.2, 1.0)))
	_grip(p, 1, m.head, m.head, R_HEAD, m.head, Vector3(0.0, -0.2, 1.0), Vector3(-0.5, 0.7, -0.2), 0.1)
	_grip(p, 0, m.pelvis, m.s1, R_PELVIS, m.pelvis, Vector3(0.0, 0.35, -1.0), Vector3(0.7, 0.2, -0.6))
	_put(p, FighterPose.WRIST_R, Vector3(0.0, 0.4, 0.0))
	# Mount: sitting on the belly, knees high under the armpits, posture up, hands on the
	# chest.
	st = &"mount"
	m = _pm(st, &"top")
	p = _top_base(_key(st, &"top"), 0.42, 0.1, 0.12, 0.5)
	for s in 2:
		var sg := 1.0 if s == 0 else -1.0
		_knee_down(p, s, Vector3(0.62 * sg, 0.0, 0.8), Vector3(0.2 * sg, 0.0, -1.0))
	var chp: Vector3 = (m.s1 as Vector3).lerp(m.s3, 0.55)
	hands.clear()
	for s in 2:
		var sg := 1.0 if s == 0 else -1.0
		hands.append(_on(m.s1, m.s3, R_CHEST, chp, (m.fwd as Vector3) + Vector3(0.45 * sg, 0.0, 0.0)))
	_lean_to_reach(p, 0, hands[0], 0.88, 0.6)
	_lean_to_reach(p, 1, hands[1], 0.88, 0.6)
	for s in 2:
		var sg := 1.0 if s == 0 else -1.0
		_arm(p, s, hands[s], Vector3(0.8 * sg, -0.5, -0.2))
	_put(p, FighterPose.WRIST_L, Vector3(0.0, -0.2, 0.0))
	_put(p, FighterPose.WRIST_R, Vector3(0.0, -0.2, 0.0))
	# Back: seated behind, chest glued to the bottom's back, hooks in (insteps on the inside
	# of the thighs), seat-belt grip (right arm over the shoulder, left under the arm).
	st = &"back"
	m = _pm(st, &"top")
	p = _top_base(_key(st, &"top"), 0.15, -0.3, 0.3, 0.25)
	_pelvis(p, Vector3(-0.03, 0.17, 0.0))
	_place_chest(p, (m.s3 as Vector3) - (m.fwd as Vector3) * 0.31, -0.9, 0.4, 0.02)
	for s in 2:
		var sg := 1.0 if s == 0 else -1.0
		var sx := "_l" if s == 0 else "_r"
		var hip: Vector3 = m["hip" + sx]
		var kn: Vector3 = m["knee" + sx]
		var hook := _on(hip, kn, R_THIGH + 0.03, hip.lerp(kn, 0.62), Vector3(-sg, 0.3, 0.0), 0.0)
		_leg(p, s, hook, Vector3(0.6 * sg, 1.0, 0.2), 1.0)
		_put(p, FighterPose.FOOT_L_ROT + s, Vector3(-0.3, 0.0, 0.0))
	_grip(p, 1, m.s1, m.s3, R_CHEST, (m.s1 as Vector3).lerp(m.s3, 0.95), (m.fwd as Vector3) + (m.left as Vector3) * 0.3, Vector3(-0.5, 0.7, 0.1))
	_grip(p, 0, m.s1, m.s3, R_CHEST, (m.s1 as Vector3).lerp(m.s3, 0.55), (m.fwd as Vector3) - (m.left as Vector3) * 0.1, Vector3(0.9, -0.5, -0.1))
	_put(p, FighterPose.NECK_ROT, Vector3(0.2, 0.3, 0.0))


func _build_bottom_limbs() -> void:
	# Guard: closed guard (ankles crossed behind the top's back), both hands control the
	# top's wrists.
	var st := &"guard"
	var p := _use(_key(st, &"bottom"))
	var m := _pm(st, &"bottom")
	var pb: Vector3 = m.pfwd
	for s in 2:
		var sg := 1.0 if s == 0 else -1.0
		var ank := _on(m.pelvis, m.s1, R_PELVIS + 0.01, m.pelvis, -pb + Vector3(0.25 * sg, 0.0, 0.0), 0.0)
		_leg(p, s, ank + Vector3(-0.06 * sg, 0.0, 0.0), Vector3(1.0 * sg, 0.9, 0.0), 1.0)
	for s in 2:
		var sx := "_l" if s == 0 else "_r"
		# The top's opposite wrist is on this side (they face each other).
		var ox := "_r" if s == 0 else "_l"
		var el: Vector3 = m["elbow" + ox]
		var wr: Vector3 = m["wrist" + ox]
		var sh := _shoulder_w(p, s)
		var sg := 1.0 if s == 0 else -1.0
		_grip(p, s, el, wr, R_FORE, el.lerp(wr, 0.8), sh - wr + Vector3(0.0, 0.25, 0.0), Vector3(0.9 * sg, -0.3, -0.2))
	# Half guard: legs around the top's right leg, left underhook on the top's back, right
	# forearm frame on the neck.
	st = &"half_guard"
	p = _use(_key(st, &"bottom"))
	m = _pm(st, &"bottom")
	var kr: Vector3 = m.knee_r
	var hr: Vector3 = m.hip_r
	var thigh := kr.lerp(hr, 0.35)
	_leg(p, 0, thigh + Vector3(0.18, 0.05, 0.12), Vector3(0.8, 1.0, 0.2), 1.0)
	_leg(p, 1, thigh + Vector3(0.1, -0.06, 0.2), Vector3(-0.2, 0.3, 1.0), 1.0)
	_grip(p, 0, m.s1, m.s3, R_CHEST, (m.s1 as Vector3).lerp(m.s3, 0.85), Vector3(0.0, 1.0, 0.0) - (m.fwd as Vector3) * 0.5, Vector3(0.8, 0.3, -0.3))
	_grip(p, 1, m.neck, m.head, R_NECK, m.neck, _shoulder_w(p, 1) - (m.neck as Vector3), Vector3(-0.8, -0.4, 0.0))
	# Side control: near arm frames on the top's hip, far arm frames against the neck,
	# near leg flat, far knee up to push off.
	st = &"side_control"
	p = _use(_key(st, &"bottom"))
	m = _pm(st, &"bottom")
	var shl := _shoulder_w(p, 0)
	_grip(p, 0, m.pelvis, m.s1, R_PELVIS, (m.pelvis as Vector3).lerp(m.s1, 0.4), shl - (m.pelvis as Vector3) + Vector3(0.0, 0.2, 0.0), Vector3(0.7, 0.6, 0.0))
	var shr := _shoulder_w(p, 1)
	_grip(p, 1, m.neck, m.head, R_NECK, m.neck, shr - (m.neck as Vector3), Vector3(-0.6, -0.8, 0.0))
	_leg(p, 0, Vector3(0.2, 0.09, 0.72), Vector3(0.6, 1.0, 0.2), 0.0)
	_leg(p, 1, Vector3(-0.22, 0.085, 0.45), Vector3(-0.3, 1.0, 0.3), 0.0)
	_flat_foot(p, 1, -0.2)
	_put(p, FighterPose.FOOT_L_ROT, Vector3(1.9, 0.3, 0.0))
	# Mount: knees up, feet flat (ready to bridge), both hands push on the top's hips.
	st = &"mount"
	p = _use(_key(st, &"bottom"))
	m = _pm(st, &"bottom")
	for s in 2:
		var sg := 1.0 if s == 0 else -1.0
		var shs := _shoulder_w(p, s)
		_grip(p, s, m.pelvis, m.s1, R_PELVIS, m.pelvis, shs - (m.pelvis as Vector3), Vector3(0.9 * sg, -0.4, 0.0))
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
	# Partner landmarks: both start from the same clinch base, 0.6 m apart, facing.
	var tmp := GKey.new()
	var p := _clinch_base(tmp)
	var pm := _xmarks(_marks(p, Basis.IDENTITY), xf_facing(0.6))
	var ph := rig.fk_head(p)
	_lm["clinch_opp_head"] = Vector3(-ph.x, ph.y, 0.6 - ph.z)
	var pc := rig.fk_chest(p.v[FighterPose.HIP_POS], p.v[FighterPose.HIP_ROT], p.v[FighterPose.SPINE_ROT])
	_lm["clinch_opp_chest"] = Vector3(-pc.origin.x, pc.origin.y - 0.05, 0.6 - pc.origin.z - 0.12)
	_lm["clinch_pm"] = pm
	# Control: double collar tie (plum): both palms cupped on the back of the partner's
	# neck / head, one hand over the other, elbows pinched in front of the chest.
	p = _clinch_base(_key(&"clinch", &"control"))
	var nk: Vector3 = pm.neck
	var hd: Vector3 = pm.head
	var back: Vector3 = -(pm.fwd as Vector3)
	_arm(p, 0, _on(nk, hd, R_NECK, nk.lerp(hd, 0.3), back + (pm.left as Vector3) * 0.55, -0.015), Vector3(0.25, -1.0, -0.15))
	_arm(p, 1, _on(nk, hd, R_NECK, nk.lerp(hd, 0.1), back - (pm.left as Vector3) * 0.55), Vector3(-0.25, -1.0, -0.15))
	_put(p, FighterPose.WRIST_L, Vector3(0.0, 0.3, 0.0))
	_put(p, FighterPose.WRIST_R, Vector3(0.0, 0.3, 0.0))
	_put(p, FighterPose.CLAV_L, Vector3(0.3, 0.05, 0.0))
	_put(p, FighterPose.CLAV_R, Vector3(0.3, 0.05, 0.0))
	# Held: double underhooks, hands clasped on the partner's upper back, head on the
	# partner's shoulder.
	p = _clinch_base(_key(&"clinch", &"held"))
	var s1: Vector3 = pm.s1
	var s3: Vector3 = pm.s3
	_arm(p, 0, _on(s1, s3, R_CHEST, s1.lerp(s3, 0.6), back - (pm.left as Vector3) * 0.15, -0.005), Vector3(1.0, -0.35, -0.2))
	_arm(p, 1, _on(s1, s3, R_CHEST, s1.lerp(s3, 0.6), back + (pm.left as Vector3) * 0.25), Vector3(-1.0, -0.35, -0.2))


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
	_build_takedown_keys()
	var k := GKey.new()
	var p: FighterPose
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


# --- Shot, sprawl, takedown -----------------------------------------------------------

## Centre distance at the end of a shot (GrappleSystem stops the lunge at ~0.68 m).
const SHOT_SEP := 0.7


## Arms wrapped behind the partner's thighs (double leg). `pm` = partner landmarks in this
## fighter's frame; the partner's right leg is on this fighter's left.
func _double_leg_arms(p: FighterPose, pm: Dictionary, along := 0.55, pole := Vector3(0.75, -0.55, -0.2), out_w := 0.45) -> void:
	var back: Vector3 = -(pm.pfwd as Vector3)
	back.y = 0.0
	back = back.normalized()
	var lf: Vector3 = pm.left
	for s in 2:
		var sg := 1.0 if s == 0 else -1.0
		var sx := "_r" if s == 0 else "_l"
		var hip: Vector3 = pm["hip" + sx]
		var kn: Vector3 = pm["knee" + sx]
		var out := lf * (out_w * (1.0 if s == 1 else -1.0))
		var g := _on(hip, kn, R_THIGH + 0.02, hip.lerp(kn, along), back + out, 0.0)
		_arm(p, s, g, Vector3(pole.x * sg, pole.y, pole.z))
	_put(p, FighterPose.WRIST_L, Vector3(0.0, 0.25, 0.0))
	_put(p, FighterPose.WRIST_R, Vector3(0.0, 0.25, 0.0))


## Hands on the partner's upper back (over the shoulders / around the lats).
func _hands_on_back(p: FighterPose, pm: Dictionary, along: float, spread: float, poles: float) -> void:
	var s1: Vector3 = pm.s1
	var s3: Vector3 = pm.s3
	var bk: Vector3 = -(pm.fwd as Vector3)
	for s in 2:
		var sg := 1.0 if s == 0 else -1.0
		# The partner faces this fighter: its left is on this fighter's right.
		var side: Vector3 = (pm.left as Vector3) * (-sg * spread)
		var g := _on(s1, s3, R_CHEST, s1.lerp(s3, along), bk + side)
		g.y = maxf(g.y, 0.07)
		_arm(p, s, g, Vector3(poles * sg, -0.5, -0.2))


func _build_shots() -> void:
	var stance_m := _xmarks(_marks(lib.stance, Basis.IDENTITY), xf_facing(SHOT_SEP))
	# Shoot (double leg): level change, the lead knee drops to the mat in a deep
	# penetration step, back straight, head up on the outside of the defender's hip, arms
	# wrapped behind the thighs; the rear leg trails on its toes.
	var p := _standing_key(&"shoot")
	_pelvis(p, SHOOT_PELVIS)
	_put(p, FighterPose.HIP_ROT, Vector3(SHOOT_ROT.x, SHOOT_ROT.y, 0.0))
	_put(p, FighterPose.SPINE_ROT, Vector3(SHOOT_ROT.z, SHOOT_SPINE.x, SHOOT_SPINE.y))
	_put(p, FighterPose.NECK_ROT, Vector3(-0.55, SHOOT_SPINE.z, 0.0))
	_put(p, FighterPose.MISC, Vector3(0.3, 0.0, 0.0))
	_knee_down(p, 0, Vector3(0.12, 0.0, 1.0), Vector3(0.1, 0.0, -1.0))
	_leg(p, 1, SHOOT_REAR_FOOT, Vector3(-0.1, -1.0, 0.3), 0.0)
	_put(p, FighterPose.FOOT_R_ROT, Vector3(1.05, -0.2, 0.0))
	_put(p, FighterPose.TOES, Vector3(0.0, -0.7, 0.0))
	_double_leg_arms(p, stance_m, 0.55, Vector3(0.8, -0.4, 0.8), SHOOT_ARM_OUT)
	# Stuffed (sprawled on / shot denied): driven down onto both knees, hips sat back,
	# chest and head low, hands posted on the mat.
	p = _standing_key(&"stuffed")
	_pelvis(p, Vector3(0.0, 0.42, -0.14))
	_put(p, FighterPose.HIP_ROT, Vector3(1.2, 0.0, 0.0))
	_put(p, FighterPose.SPINE_ROT, Vector3(0.3, 0.0, 0.0))
	_put(p, FighterPose.NECK_ROT, Vector3(0.1, 0.0, 0.0))
	_put(p, FighterPose.MISC, Vector3(0.25, 0.0, 0.0))
	_put(p, FighterPose.TOES, Vector3(-0.5, -0.5, 0.0))
	for s in 2:
		var sg := 1.0 if s == 0 else -1.0
		_knee_down(p, s, Vector3(0.28 * sg, 0.0, 1.0), Vector3(0.12 * sg, 0.0, -1.0))
		_put(p, FighterPose.FOOT_L_ROT + s, Vector3(1.3, 0.0, 0.0))
		_arm(p, s, Vector3(0.24 * sg, 0.07, 0.5), Vector3(0.8 * sg, -0.4, 0.6))
	# Flattened (the shooter under a sprawl, opp_grapple_action): hips driven down towards
	# the mat, knees sliding back, chest low, forearms on the mat.
	p = _standing_key(&"flattened")
	_pelvis(p, Vector3(0.0, 0.3, -0.3))
	_put(p, FighterPose.HIP_ROT, Vector3(1.3, 0.0, 0.0))
	_put(p, FighterPose.SPINE_ROT, Vector3(0.25, 0.0, 0.0))
	_put(p, FighterPose.NECK_ROT, Vector3(-0.1, 0.0, 0.0))
	_put(p, FighterPose.MISC, Vector3(0.25, 0.0, 0.0))
	_put(p, FighterPose.TOES, Vector3(-0.5, -0.5, 0.0))
	for s in 2:
		var sg := 1.0 if s == 0 else -1.0
		_knee_down(p, s, Vector3(0.3 * sg, 0.0, -0.35), Vector3(0.1 * sg, 0.0, -1.0))
		_put(p, FighterPose.FOOT_L_ROT + s, Vector3(1.3, 0.0, 0.0))
		_arm(p, s, Vector3(0.2 * sg, 0.07, 0.42), Vector3(0.8 * sg, -0.3, 0.2))
	# Sprawl: hips thrown back and down onto the shooter's head and shoulders, legs kicked
	# straight back on the toes, chest heavy on the upper back, arms whizzer / overhook
	# around the lats. Built on the flattened shooter (both ends of the sprawl).
	var sm := _xmarks(_marks(actions[&"flattened"].pose, Basis.IDENTITY), xf_facing(SHOT_SEP))
	p = _standing_key(&"sprawl")
	_pelvis(p, Vector3(0.0, 0.6, -0.2))
	_put(p, FighterPose.HIP_ROT, Vector3(1.2, 0.0, 0.0))
	_put(p, FighterPose.SPINE_ROT, Vector3(0.3, 0.0, 0.0))
	_put(p, FighterPose.NECK_ROT, Vector3(0.35, 0.0, 0.0))
	_put(p, FighterPose.MISC, Vector3(0.3, 0.0, 0.0))
	var bt: Vector3 = (sm.s3 as Vector3).lerp(sm.s1, 0.25) - (sm.fwd as Vector3) * (2.0 * R_CHEST + 0.01)
	_place_chest(p, bt, 0.7, 1.6, 0.15)
	_put(p, FighterPose.TOES, Vector3(-0.7, -0.7, 0.0))
	for s in 2:
		var sg := 1.0 if s == 0 else -1.0
		_leg(p, s, Vector3(0.2 * sg, 0.1, -0.78), Vector3(0.25 * sg, -1.0, 0.0), 0.0)
		_put(p, FighterPose.FOOT_L_ROT + s, Vector3(1.3, 0.0, 0.0))
	var s1: Vector3 = sm.s1
	var s3: Vector3 = sm.s3
	for s in 2:
		var sg := 1.0 if s == 0 else -1.0
		var g := _on(s1, s3, R_CHEST, s1.lerp(s3, 0.45), -(sm.fwd as Vector3) * 0.5 - (sm.left as Vector3) * sg)
		_arm(p, s, g, Vector3(0.9 * sg, 0.2, -0.3))


func _build_takedown_keys() -> void:
	var to_top := xf_bottom_to_top(&"takedown")
	var to_bot := to_top.affine_inverse()
	# Bottom 1 - hit: the shot lands, hips pushed back, bent over the shooter, rear foot
	# stepping back, hands on the shooter's back.
	var hit := GKey.new()
	actions[&"td_hit"] = hit
	var p := _begin(hit, lib.stance, Basis.IDENTITY, 0.3)
	_pelvis(p, Vector3(0.0, 0.85, -0.25))
	_put(p, FighterPose.HIP_ROT, Vector3(0.3, 0.0, 0.0))
	_put(p, FighterPose.SPINE_ROT, Vector3(0.15, 0.0, 0.0))
	_put(p, FighterPose.NECK_ROT, Vector3(0.15, 0.0, 0.0))
	_leg(p, 0, Vector3(0.17, PoseLibrary.ANKLE_Y, 0.02), Vector3(0.1, 0.0, 1.0), 0.0)
	_leg(p, 1, Vector3(-0.2, PoseLibrary.ANKLE_Y, -0.36), Vector3(-0.1, 0.0, 1.0), 0.0)
	_put(p, FighterPose.FOOT_L_ROT, Vector3(0.0, 0.0, 0.0))
	_put(p, FighterPose.FOOT_R_ROT, Vector3(0.0, -0.2, 0.0))
	# Bottom 2 - lifted: the shooter's shoulder drives through the hips, feet leave the
	# mat, the body tips backwards; the left hand reaches back to post, the right one
	# holds the shooter's shoulder.
	var air := GKey.new()
	actions[&"td_air"] = air
	var ra := Basis(Vector3(1, 0, 0), -0.55)
	p = _begin(air, lib.stance, ra, 0.0)
	_pelvis(p, Vector3(0.0, 0.7, -0.02))
	_put(p, FighterPose.HIP_ROT, Vector3(0.35, 0.0, 0.0))
	_put(p, FighterPose.SPINE_ROT, Vector3(0.45, 0.0, 0.0))
	_put(p, FighterPose.NECK_ROT, Vector3(0.55, 0.0, 0.0))
	_put(p, FighterPose.MISC, Vector3(0.4, 1.0, 1.0))
	_put(p, FighterPose.TOES, Vector3.ZERO)
	_leg(p, 0, Vector3(0.2, 0.3, 0.42), Vector3(0.3, 0.8, 0.5), 1.0)
	_leg(p, 1, Vector3(-0.22, 0.16, 0.3), Vector3(-0.3, 0.6, 0.6), 1.0)
	# Bottom 3 - landing: hips hit the mat, back at ~60 degrees, chin tucked, the posting
	# hand on the mat behind, legs up around the shooter's waist.
	var sit := GKey.new()
	actions[&"td_sit"] = sit
	var rs := Basis(Vector3(1, 0, 0), -1.1)
	p = _begin(sit, lib.stance, rs, 0.0)
	_pelvis(p, Vector3(0.0, 0.17, 0.0))
	_put(p, FighterPose.HIP_ROT, Vector3(-0.2, 0.0, 0.0))
	_put(p, FighterPose.SPINE_ROT, Vector3(0.7, 0.0, 0.0))
	_put(p, FighterPose.NECK_ROT, Vector3(0.6, 0.0, 0.0))
	_put(p, FighterPose.MISC, Vector3(0.3, 1.0, 1.0))
	_put(p, FighterPose.TOES, Vector3.ZERO)
	_leg(p, 0, Vector3(0.24, 0.42, 0.52), Vector3(0.6, 1.0, 0.2), 1.0)
	_leg(p, 1, Vector3(-0.24, 0.36, 0.5), Vector3(-0.6, 1.0, 0.2), 1.0)
	# Top 1 - entry (takedown state, 0.35 m in front): penetration step finished, chest on
	# the hips, head on the outside of the ribs, arms around the thighs.
	var hm := _xmarks(_marks(hit.pose, hit.root), to_top)
	var entry := GKey.new()
	actions[&"td_entry"] = entry
	# Same shot posture as the shoot (upright torso, head up beside his hip), moved in.
	p = _begin(entry, actions[&"shoot"].pose, Basis.IDENTITY, 0.6)
	_pelvis(p, SHOOT_PELVIS + TD_ENTRY_SHIFT)
	p.v[FighterPose.SPINE_ROT] += TD_ENTRY_SPINE
	_knee_down(p, 0, Vector3(0.12, 0.0, 1.0), Vector3(0.1, 0.0, -1.0))
	_leg(p, 1, SHOOT_REAR_FOOT + TD_ENTRY_SHIFT * Vector3(1.0, 0.0, 1.0), Vector3(-0.1, -1.0, 0.3), 0.0)
	# Hands wrap behind his thighs where they reach from the upright shot.
	var hback: Vector3 = -(hm.pfwd as Vector3)
	hback.y = 0.0
	for s in 2:
		var sg := 1.0 if s == 0 else -1.0
		var sx := "_r" if s == 0 else "_l"
		var hip: Vector3 = hm["hip" + sx]
		var kn: Vector3 = hm["knee" + sx]
		_grip(p, s, hip, kn, R_THIGH, hip.lerp(kn, 0.55), hback.normalized() - (hm.left as Vector3) * 0.45 * sg, Vector3(0.8 * sg, -0.4, 0.8), 0.09, -0.025)
	_put(p, FighterPose.WRIST_L, Vector3(0.0, 0.25, 0.0))
	_put(p, FighterPose.WRIST_R, Vector3(0.0, 0.25, 0.0))
	# Top 2 - drive / lift: the trail leg steps up under the hips, the shooter stands into
	# the defender, turns the corner (hips and head to the left) and lifts the thighs.
	var am := _xmarks(_marks(air.pose, air.root), to_top)
	var drive := GKey.new()
	actions[&"td_drive"] = drive
	p = _begin(drive, lib.stance, Basis.IDENTITY, 0.0)
	# Hips back a little and turned further left: the head stays beside his ribs, out of
	# his chest, while the shoulder lifts.
	_pelvis(p, Vector3(0.02, 0.66, -0.19))
	_put(p, FighterPose.HIP_ROT, Vector3(1.04, 0.51, 0.0))
	# Flat back (no hunch): the hips do the bending, spine nearly straight, head up.
	_put(p, FighterPose.SPINE_ROT, Vector3(0.02, 0.03, -0.05))
	_put(p, FighterPose.NECK_ROT, Vector3(-0.45, 0.3, 0.0))
	_put(p, FighterPose.MISC, Vector3(0.3, 0.0, 0.0))
	_put(p, FighterPose.TOES, Vector3(0.0, -0.5, 0.0))
	_leg(p, 0, Vector3(0.2, PoseLibrary.ANKLE_Y, 0.3), Vector3(0.3, 0.0, 1.0), 0.0)
	_leg(p, 1, Vector3(-0.2, PoseLibrary.ANKLE_Y + 0.02, -0.2), Vector3(-0.2, 0.0, 1.0), 0.0)
	_put(p, FighterPose.FOOT_L_ROT, Vector3(0.0, 0.3, 0.0))
	_put(p, FighterPose.FOOT_R_ROT, Vector3(0.25, 0.1, 0.0))
	_double_leg_arms(p, am, 0.35)
	_arm(p, 0, Vector3(0.3, 0.53, 0.228), Vector3(0.822, -0.478, -0.2))
	_arm(p, 1, Vector3(-0.228, 0.646, 0.264), Vector3(-0.822, -0.549, -0.2))
	# Trip from the clinch: body lock, chest to chest, the right leg reaps behind the
	# partner's heel and the partner is tipped backwards over it.
	var trip := GKey.new()
	actions[&"td_trip"] = trip
	p = _begin(trip, lib.stance, Basis.IDENTITY, 0.3)
	_pelvis(p, Vector3(0.0, 0.74, 0.04))
	_put(p, FighterPose.HIP_ROT, Vector3(0.55, 0.3, 0.0))
	_put(p, FighterPose.SPINE_ROT, Vector3(0.35, 0.1, 0.0))
	_put(p, FighterPose.NECK_ROT, Vector3(-0.1, 0.3, 0.0))
	_leg(p, 0, Vector3(0.2, PoseLibrary.ANKLE_Y, 0.25), Vector3(0.3, 0.0, 1.0), 0.0)
	_leg(p, 1, Vector3(-0.05, 0.14, 0.62), Vector3(-0.2, 0.2, 1.0), 1.0)
	_hands_on_back(p, am, 0.4, 0.35, 0.9)
	# Bottom hands: on the shooter's back (hit), right hand on the shoulder and left hand
	# posting behind (air), posting hand on the mat (sit).
	var em := _xmarks(_marks(entry.pose, entry.root), to_bot)
	_use(hit)
	_hands_on_back(hit.pose, em, 0.75, 0.3, 0.8)
	var dm := _xmarks(_marks(drive.pose, drive.root), to_bot)
	p = _use(air)
	var shr := _on(dm.s3, dm.neck, R_CHEST, dm.s3, Vector3(0.0, 1.0, 0.0) + (dm.left as Vector3) * 0.6)
	_arm(p, 1, shr, Vector3(-0.8, -0.3, -0.2))
	_arm(p, 0, Vector3(0.38, 0.35, -0.42), Vector3(0.6, -0.6, 0.3))
	p = _use(sit)
	_arm(p, 0, Vector3(0.33, 0.065, -0.28), Vector3(0.6, -0.2, 0.6))
	_put(p, FighterPose.WRIST_L, Vector3(0.0, -1.0, 0.0))
	var lm := _xmarks(_marks(_key(&"guard", &"top").pose, Basis.IDENTITY), xf_bottom_to_top(&"guard").affine_inverse())
	var sh2 := _on(lm.s3, lm.neck, R_CHEST, lm.s3, Vector3(0.0, 0.6, 0.0) - (lm.fwd as Vector3) * 0.3 + (lm.left as Vector3) * 0.5)
	_arm(p, 1, sh2, Vector3(-0.8, -0.3, 0.0))


## Records, for every hold key, where the partner's root is and where each glove sits
## relative to it, so _apply_grip_fix() can rescale the grips to the real body sizes.
func _build_grip_fix() -> void:
	for st: StringName in hold:
		for role: StringName in hold[st]:
			var k: GKey = hold[st][role]
			var pr := Vector3.ZERO
			if st == &"clinch":
				pr = Vector3(0.0, 0.0, 0.6)
			elif role == &"bottom":
				var l: Vector3 = LAYOUT[st]
				pr = Vector3(l.y, 0.0, l.x)
			k.grip_p = pr
			for s in 2:
				k.grip_d[s] = k.root * (k.pose.v[FighterPose.HAND_L + s] as Vector3) - pr
			# The guard bottom holds the top's wrists, which rest on its own body: no rescale.
			k.grip_on = not (st == &"guard" and role == &"bottom")


## Body sizes: the keys are authored for two fighters of this fighter's size (model units).
## The layout is in metres and the partner is `opp_height` tall: move each glove of hold key
## `k` to (partner root + offset * partner scale) / own scale.
func _apply_grip_fix(out: FighterPose, k: GKey, a: CombatAnimState) -> void:
	if not k.grip_on or a == null or not a.opp_valid or lib.height <= 0.0:
		return
	var ks := lib.height
	var kp := a.opp_height if a.opp_height > 0.0 else ks
	if absf(kp - 1.0) < 1e-4 and absf(ks - 1.0) < 1e-4:
		return
	var ri := k.root.inverse()
	for s in 2:
		var d: Vector3 = k.grip_d[s]
		var fixed := (k.grip_p + d * kp) / ks
		out.v[FighterPose.HAND_L + s] += ri * (fixed - (k.grip_p + d))


func _build_choke() -> void:
	# Rear-naked choke: left hand cups the back of the bottom's head, right arm wraps the
	# neck (elbow in front of the chin, forearm across the throat) and the right hand grips
	# the left biceps; chest stays glued to the back, head tight beside the bottom's head.
	var base := _key(&"back", &"top")
	var p := _begin(choke_key, base.pose, Basis.IDENTITY, 0.0)
	var m := _pm(&"back", &"top")
	_put(p, FighterPose.SPINE_ROT, base.pose.v[FighterPose.SPINE_ROT] + Vector3(0.0, -0.08, 0.0))
	_put(p, FighterPose.CLAV_L, Vector3(0.35, 0.25, 0.0))
	_put(p, FighterPose.CLAV_R, Vector3(0.45, 0.1, 0.0))
	var hd: Vector3 = m.head
	_grip(p, 0, hd, hd, R_HEAD, hd, -(m.fwd as Vector3) + (m.left as Vector3) * 0.25 + Vector3(0.0, 0.2, 0.0), Vector3(0.6, 0.8, 0.5), 0.3, -0.025)
	_put(p, FighterPose.WRIST_L, Vector3(0.0, 0.5, 0.0))
	# Where the left biceps ends up with that arm.
	var mo := _marks(p, Basis.IDENTITY)
	var sh_l: Vector3 = mo.sh_l
	var el_l: Vector3 = mo.elbow_l
	var neck: Vector3 = m.neck
	# Search the biceps grip point and elbow direction that lay the forearm ON the throat
	# (forearm-to-neck surface gap closest to 0, never through the neck or the head).
	var best_e := INF
	var best_t := 0.6
	var best_pole := Vector3(0.0, -0.25, 1.0)
	var hd2: Vector3 = m.head
	for ti in 7:
		var tt := 0.3 + 0.1 * float(ti)
		for pole: Vector3 in [Vector3(0.0, -0.25, 1.0), Vector3(-0.4, 0.0, 1.0), Vector3(-0.6, 0.4, 0.8), Vector3(0.0, 0.5, 1.0), Vector3(-0.3, -0.5, 1.0)]:
			var bq := sh_l.lerp(el_l, tt)
			var g := _grip(p, 1, sh_l, el_l, R_UPPER, bq, neck - bq + Vector3(0.0, -0.3, 0.0), pole, 0.3)
			var mq := _marks(p, Basis.IDENTITY)
			var e0: Vector3 = mq.elbow_r
			var w0: Vector3 = mq.wrist_r
			var gn := _seg_gap(e0, w0, neck, hd2.lerp(neck, 0.4)) - R_NECK - R_FORE
			var gh := _seg_gap(e0, w0, hd2, hd2) - R_HEAD - R_FORE
			var miss := (mq.fist_r as Vector3).distance_to(g)
			var e := absf(gn) + maxf(0.0, -gh) * 3.0 + miss * 2.0
			if e < best_e:
				best_e = e
				best_t = tt
				best_pole = pole
	var bb := sh_l.lerp(el_l, best_t)
	_grip(p, 1, sh_l, el_l, R_UPPER, bb, neck - bb + Vector3(0.0, -0.3, 0.0), best_pole, 0.3, -0.025)
	_put(p, FighterPose.WRIST_R, Vector3(0.0, -0.4, 0.0))
	_put(p, FighterPose.NECK_ROT, Vector3(0.25, 0.45, 0.0))
	mo = _marks(p, Basis.IDENTITY)
	var to_b := xf_bottom_to_top(&"back").affine_inverse()
	_lm["choke_arm"] = to_b * (mo.elbow_r as Vector3).lerp(mo.wrist_r, 0.45)
	_lm["choke_arm_dir"] = (to_b.basis * ((mo.wrist_r as Vector3) - (mo.elbow_r as Vector3))).normalized()


func _build_strikes() -> void:
	for st: StringName in GROUND_STATES:
		var tab := {}
		strikes[st] = { &"top": tab, &"bottom": {} }
		var base := _key(st, &"top")
		var head := _partner(st, &"top", &"head")
		var chest := _partner(st, &"top", &"chest")
		var up: Vector3 = _lm[String(st) + "_bottom"].chest_up
		# Face surface: from the head centre towards where the partner looks.
		var face := head + up * (R_HEAD + FIST_R - 0.015)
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
					_lean_to_reach(p, 1, face, 0.97, 0.7)
					_arm(p, 1, face, Vector3(-0.5, 0.3, -1.0))
					_put(p, FighterPose.WRIST_R, Vector3(1.2, 0.0, 0.0))
				&"g_elbow":
					_arm(p, 1, sh + Vector3(0.02, 0.38, 0.05), Vector3(-0.8, 0.8, 0.0))
					_put(p, FighterPose.SPINE_ROT, base.pose.v[FighterPose.SPINE_ROT] + Vector3(-0.2, -0.3, 0.1))
					p = _begin(i, base.pose, Basis.IDENTITY, 0.0)
					_put(p, FighterPose.SPINE_ROT, base.pose.v[FighterPose.SPINE_ROT] + Vector3(0.25, 0.35, -0.1))
					_elbow_on(p, 1, head)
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


# --- Position techniques (advance, escape, sweep, get-up) -----------------------------
# Each technique is a sequence of key poses in the actor's node frame of the state it
# starts from, built on the partner's hold pose (grips on the partner's body). The action
# blends hold -> key 1 -> key 2 ... and holds the last key until the outcome is revealed.
# Success: the new state's entry blend starts from that last key (see evaluate). Failure:
# the last key relaxes back into the hold key by key (RELEASE_SEG each).

## Failed technique: time per key while rewinding from the last key back into the hold.
const RELEASE_SEG := 0.4
## Entry blend into the new state after a successful technique.
const TECH_FINISH_TIME := 0.4
## Entry blend of the partner (reaction pose -> new hold) after a successful technique.
const REACT_FINISH_TIME := 0.7

## id -> state -> Array of [u_end, GKey].
var techs := {}
## Partner reaction poses (kind -> GKey of the reacting top, same root as his hold): legs
## and hips blend in by the reaction's own curve.
var react_keys := {}
var mount_step_key: GKey = null
var mount_step_side := Vector3.LEFT
const MOUNT_POST_KNEE := Vector2(0.85, 0.6)
## Double-leg shot: pelvis (node frame), hip pitch / yaw + spine pitch, spine yaw / roll +
## neck yaw, rear foot.
const SHOOT_PELVIS := Vector3(-0.1, 0.55, 0.05)
const SHOOT_ROT := Vector3(0.55, 0.2, 0.15)
const SHOOT_SPINE := Vector3(0.4, -0.2, 0.0)
## Wrap of the hands round the thighs (negative: from the inside, behind the knees; the
## outside wrap is out of reach from the upright shot).
const SHOOT_ARM_OUT := -0.7
const TD_ENTRY_SPINE := Vector3(0.0, -0.5, 0.0)
const TD_ENTRY_SHIFT := Vector3(0.0, 0.0, -0.45)
const SHOOT_REAR_FOOT := Vector3(-0.24, 0.1, -0.55)
## The top sits back and to his left as the hooks come out.
const BACK_HOOKS_OUT_HIP := Vector3(-0.28, 0.17, -0.1)
const BACK_HOOKS_OUT_FOOT := Vector3(0.45, 0.085, 0.4)
const BACK_HOOKS_OUT_KNEE := Vector3(0.8, 1.0, 0.1)


## New key from `base` with root `r`; node-frame goals of the base stay where they were.
## Foot goal and knee pole of leg s (node frame), keeping the key's foot-follow weights.
func _leg_keep(p: FighterPose, s: int, foot: Vector3, knee_dir: Vector3) -> void:
	p.v[FighterPose.FOOT_L + s] = _Ri * foot
	p.v[FighterPose.KNEE_L + s] = _Ri * knee_dir


## Takedown landing, top: follow keys halfway between the drive and each landing hold
## (re-authored where the plain blend passes through the falling partner).
func _build_td_follow() -> void:
	var dr: GKey = actions[&"td_drive"]
	for land: StringName in [&"guard", &"half_guard", &"side_control"]:
		var k := _mid_key(dr, hold[land][&"top"], 0.5)
		k.live = lerpf(dr.live, hold[land][&"top"].live, 0.5)
		actions[StringName("td_follow_" + String(land))] = k
		# Bottom: own sit key per landing where the shared one is in the way.
		var sk := GKey.new()
		var sit: GKey = actions[&"td_sit"]
		sk.pose.assign(sit.pose)
		sk.root = sit.root
		sk.live = sit.live
		actions[StringName("td_sit_" + String(land))] = sk
		if land == &"side_control":
			# Lands turned a little onto the left side, hips away from him, knees up
			# and together on the far side (he comes round to the near side).
			_use(sk)
			_pelvis(sk.pose, Vector3(0.0, 0.17, -0.043))
			_put(sk.pose, FighterPose.HIP_ROT, Vector3(-0.28, 0.08, 0.08))
			_leg_keep(sk.pose, 0, Vector3(0.44, 0.62, 0.56), Vector3(0.8, 1.12, 0.08))
			_leg_keep(sk.pose, 1, Vector3(-0.04, 0.36, 0.5), Vector3(-0.72, 0.93, 0.2))
			_arm(sk.pose, 1, Vector3(0.114, 1.022, 0.287), Vector3(-0.8, -0.3, 0.0))
		_use(sk)
		match land:
			&"guard":
				_pelvis(sk.pose, Vector3(0.0, 0.242, 0.0))
				_put(sk.pose, FighterPose.HIP_ROT, Vector3(-0.2, 0.0, 0.0))
				_leg_keep(sk.pose, 1, Vector3(-0.24, 0.36, 0.5), Vector3(-0.6, 1.07, 0.2))
				_arm(sk.pose, 1, Vector3(-0.014, 0.822, 0.287), Vector3(-0.8, -0.3, 0.0))
			&"half_guard":
				_pelvis(sk.pose, Vector3(0.0, 0.17, -0.136))
				_put(sk.pose, FighterPose.HIP_ROT, Vector3(-0.4, 0.0, 0.0))
				_leg_keep(sk.pose, 0, Vector3(0.24, 0.54, 0.52), Vector3(0.6, 1.0, 0.2))
				_arm(sk.pose, 1, Vector3(-0.286, 0.822, 0.287), Vector3(-0.8, -0.3, 0.0))
		_use(k)
		var p := k.pose
		match land:
			&"side_control":
				# Turning the corner: hips stay up and out to his left side, knees come down
				# beside his hips (not onto his thighs), hands on his far hip and near arm.
				_pelvis(p, Vector3(0.19, 0.567, 0.17))
				_put(p, FighterPose.HIP_ROT, Vector3(0.96, 0.26, -0.03))
				_put(p, FighterPose.SPINE_ROT, Vector3(0.045, 0.015, -0.025))
				_leg_keep(p, 0, Vector3(0.095, 0.266, -0.137), Vector3(0.289, -0.903, 0.246))
				_leg_keep(p, 1, Vector3(-0.446, 0.302, -0.246), Vector3(-0.33, -0.899, 0.284))
				_arm(p, 0, Vector3(0.276, -0.024, 0.49), Vector3(0.77, 0.561, -0.305))
				_arm(p, 1, Vector3(-0.367, -0.203, 0.568), Vector3(-0.974, 0.109, 0.197))
			&"guard":
				# Following down between the legs: knees down, chest up, hands on his hips.
				_pelvis(p, Vector3(0.01, 0.55, -0.095))
				_put(p, FighterPose.HIP_ROT, Vector3(0.67, 0.055, 0.0))
				_leg_keep(p, 0, Vector3(0.272, 0.086, 0.009), Vector3(0.158, -0.292, 0.943))
				_leg_keep(p, 1, Vector3(-0.272, 0.096, -0.241), Vector3(-0.109, -0.291, 0.951))
				_arm(p, 0, Vector3(0.179, 0.495, 0.486), Vector3(0.822, -0.504, -0.265))
				_arm(p, 1, Vector3(-0.179, 0.48, 0.476), Vector3(-1.029, -0.292, -0.067))
			&"half_guard":
				# Following down over his right leg: hips high, left knee down outside,
				# right leg still between his, hands on his hips and chest.
				_pelvis(p, Vector3(0.01, 0.666, -0.095))
				_put(p, FighterPose.HIP_ROT, Vector3(1.11, -0.137, 0.12))
				_leg_keep(p, 0, Vector3(0.242, 0.095, 0.221), Vector3(-0.191, -0.114, 0.722))
				_leg_keep(p, 1, Vector3(-0.002, 0.377, -0.113), Vector3(-0.029, -0.374, 0.927))
				_arm(p, 0, Vector3(0.341, 0.363, 0.498), Vector3(0.779, -0.408, -0.331))
				_arm(p, 1, Vector3(-0.293, 0.499, 0.553), Vector3(-0.955, 0.084, -0.284))


## Intermediate technique key: exactly the runtime blend of k1 -> k2 at w (re-authored
## afterwards where the blend passes through the partner).
func _mid_key(k1: GKey, k2: GKey, w: float) -> GKey:
	var k := GKey.new()
	var bx := _blend_poses(k.pose, k1.pose, Transform3D(k1.root, Vector3.ZERO), k2.pose,
			Transform3D(k2.root, Vector3.ZERO), w)
	k.root = bx.basis
	k.live = 0.0
	k.grip_mask = Vector2.ZERO
	_cur_key = k
	_use(k)
	return k


func _tkey(base: GKey, r: Basis) -> GKey:
	var k := GKey.new()
	k.pose.assign(base.pose)
	k.root = base.root
	k.live = 0.0
	var m := r.inverse() * base.root
	for ch: int in [FighterPose.HIP_POS, FighterPose.HAND_L, FighterPose.HAND_R, FighterPose.FOOT_L,
			FighterPose.FOOT_R, FighterPose.ELBOW_L, FighterPose.ELBOW_R, FighterPose.KNEE_L, FighterPose.KNEE_R]:
		k.pose.v[ch] = m * (k.pose.v[ch] as Vector3)
	k.root = r
	k.grip_mask = Vector2.ZERO
	_cur_key = k
	_use(k)
	return k


func _tech(id: StringName, st: StringName, phases: Array) -> void:
	if not techs.has(id):
		techs[id] = {}
	techs[id][st] = phases
	_cur_key = null
	# Size fix of the grips, as for the hold keys (_build_grip_fix). A hand left where the
	# hold put it keeps the hold's setting.
	var role := &"top" if id == &"advance" else &"bottom"
	var hk: GKey = hold[st][role]
	var pr := Vector3.ZERO
	if role == &"bottom":
		var l: Vector3 = LAYOUT[st]
		pr = Vector3(l.y, 0.0, l.x)
	for e: Array in phases:
		var k: GKey = e[1]
		k.grip_p = pr
		k.grip_on = true
		for s in 2:
			var hw := k.root * (k.pose.v[FighterPose.HAND_L + s] as Vector3)
			k.grip_d[s] = hw - pr
			if hw.distance_to(hk.root * (hk.pose.v[FighterPose.HAND_L + s] as Vector3)) < 0.002:
				k.grip_mask[s] = 1.0 if hk.grip_on else 0.0


## Size fix of a technique key's gripping hand s (body frame of the key), see _apply_grip_fix.
func _grip_off(k: GKey, a: CombatAnimState, s: int) -> Vector3:
	if k.grip_mask[s] < 0.5 or a == null or not a.opp_valid or lib.height <= 0.0:
		return Vector3.ZERO
	var ks := lib.height
	var kp := a.opp_height if a.opp_height > 0.0 else ks
	var d: Vector3 = k.grip_d[s]
	return k.root.inverse() * ((k.grip_p + d * kp) / ks - (k.grip_p + d))


## Planted foot (sole on the mat) at a node-frame spot, knee towards `knee_dir`.
func _plant(p: FighterPose, s: int, at: Vector3, knee_dir: Vector3, yaw := 0.0) -> void:
	_leg(p, s, Vector3(at.x, 0.085, at.z), knee_dir, 0.0)
	_flat_foot(p, s, yaw)


## Elbow strike contact: the tip of the elbow of arm `s` on the head surface, forearm folded
## back across the face. Leans the torso so the upper arm reaches exactly.
func _elbow_on(p: FighterPose, s: int, head: Vector3) -> void:
	var l1: float = rig.arm_l1[s]
	var l2: float = rig.arm_l2[s]
	var e := head
	for it in 40:
		var sh := _shoulder_w(p, s)
		e = head + (sh - head).normalized() * (R_HEAD + R_FORE - 0.01)
		var d := sh.distance_to(e)
		if absf(d - l1) < 0.008:
			break
		p.v[FighterPose.SPINE_ROT] += Vector3(0.03 if d > l1 else -0.03, 0.0, 0.0)
	var sh2 := _shoulder_w(p, s)
	var inward := Vector3(1.0 if s == 1 else -1.0, 0.0, 0.0)
	var fold := (sh2 - e).normalized().slerp(inward, 0.55).normalized()
	var hand := e + fold * (l2 + 0.05)
	_arm(p, s, hand, (e - (sh2 + hand) * 0.5).normalized())
	_put(p, FighterPose.WRIST_L + s, Vector3(0.0, 0.3, 0.0))


func _build_techniques() -> void:
	techs.clear()
	_build_getup_tech()
	_build_escape_techs()
	_build_sweep_techs()
	_build_advance_techs()


## Technical stand-up from guard: open the guard and sit up on the right posting hand,
## left forearm framing on the top's shoulder and left foot on his hip; post hand + left
## foot, lift the hips; swing the right leg back through and come up on the knee (rise_knee,
## where the stand-up continues) a step away from the top.
func _build_getup_tech() -> void:
	var st := &"guard"
	var hb := _key(st, &"bottom")
	var m := _pm(st, &"bottom")
	var k1 := _tkey(hb, Basis(Vector3(1, 0, 0), -0.85))
	var p := k1.pose
	_pelvis(p, Vector3(0.0, 0.15, -0.04))
	_put(p, FighterPose.HIP_ROT, Vector3(-0.1, 0.2, 0.0))
	_put(p, FighterPose.SPINE_ROT, Vector3(0.45, 0.15, 0.0))
	_put(p, FighterPose.NECK_ROT, Vector3(0.3, 0.0, 0.0))
	_put(p, FighterPose.MISC, Vector3(0.6, 1.0, 0.0))
	_arm(p, 1, Vector3(-0.32, 0.07, -0.34), Vector3(-0.4, 0.2, -1.0))
	_put(p, FighterPose.WRIST_R, Vector3(0.0, -0.6, 0.0))
	_grip(p, 0, m.sh_r, m.elbow_r, R_UPPER, m.sh_r, _shoulder_w(p, 0) - (m.sh_r as Vector3), Vector3(0.9, -0.5, -0.2))
	var hip_r: Vector3 = m.hip_r
	var foot := _on(m.pelvis, m.s1, R_PELVIS + 0.03, hip_r, m.pfwd, 0.0)
	_leg(p, 0, foot, Vector3(0.7, 0.8, 0.0), 0.3)
	_plant(p, 1, Vector3(-0.22, 0.0, 0.3), Vector3(-0.3, 1.0, 0.3), -0.2)
	# 2 - base: right hand + left foot on the mat, hips up, right leg free to swing back.
	var k2 := _tkey(hb, Basis(Vector3(1, 0, 0), -0.5))
	p = k2.pose
	_pelvis(p, Vector3(-0.03, 0.3, -0.12))
	_put(p, FighterPose.HIP_ROT, Vector3(-0.2, 0.3, 0.1))
	_put(p, FighterPose.SPINE_ROT, Vector3(0.35, 0.15, 0.0))
	_put(p, FighterPose.NECK_ROT, Vector3(0.2, 0.0, 0.0))
	_put(p, FighterPose.MISC, Vector3(0.7, 0.0, 1.0))
	_arm(p, 1, Vector3(-0.3, 0.07, -0.38), Vector3(-0.4, 0.2, -1.0))
	_put(p, FighterPose.WRIST_R, Vector3(0.0, -0.7, 0.0))
	_arm(p, 0, _head_w(p) + Vector3(0.12, -0.12, 0.22), Vector3(0.5, -1.0, 0.0))
	_plant(p, 0, Vector3(0.2, 0.0, 0.22), Vector3(0.3, 1.0, 0.4), 0.15)
	_leg(p, 1, Vector3(-0.1, 0.16, -0.05), Vector3(-0.2, 0.4, 1.0), 1.0)
	# 3 - leg through: up on the right knee behind, left foot in front, hands up; the
	# body has moved back out of the top's reach.
	var k3 := GKey.new()
	k3.pose.assign(actions[&"rise_knee"].pose)
	k3.root = Basis.IDENTITY
	k3.live = 0.0
	_use(k3)
	for ch: int in [FighterPose.HIP_POS, FighterPose.HAND_L, FighterPose.HAND_R, FighterPose.FOOT_L, FighterPose.FOOT_R]:
		k3.pose.v[ch] += Vector3(0.0, -0.06, -0.62)
	_put(k3.pose, FighterPose.HIP_ROT, Vector3(0.45, -0.25, 0.0))
	_tech(&"getup", st, [[0.3, k1], [0.62, k2], [0.95, k3]])


func _build_escape_techs() -> void:
	# Side control: frame on hip and neck and bridge into the top, then shrimp the hips
	# away onto the right side and bring the left knee in between (guard recovery).
	var st := &"side_control"
	var hb := _key(st, &"bottom")
	var m := _pm(st, &"bottom")
	var k1 := _tkey(hb, _rolled_supine(-0.05))
	var p := k1.pose
	_pelvis(p, Vector3(0.0, 0.15, 0.0))
	_put(p, FighterPose.HIP_ROT, Vector3(0.0, 0.0, 0.0))
	_plant(p, 0, Vector3(0.18, 0.0, 0.3), Vector3(0.3, 1.0, 0.3), 0.15)
	_plant(p, 1, Vector3(-0.2, 0.0, 0.3), Vector3(-0.3, 1.0, 0.3), -0.15)
	_esc_frames(p, m)
	var k2 := _tkey(hb, _rolled_supine(-0.85))
	p = k2.pose
	# Hips well out to the right and up off the mat, both knees curled in under his chest
	# (the left knee clears his hip instead of passing through it).
	_pelvis(p, Vector3(-0.27, 0.34, 0.02))
	_put(p, FighterPose.HIP_ROT, Vector3(-0.35, 0.0, 0.0))
	_put(p, FighterPose.SPINE_ROT, Vector3(0.35, 0.0, 0.0))
	_leg(p, 0, Vector3(-0.17, 0.225, 0.32), Vector3(0.9, 0.61, 0.4), 0.5)
	_leg(p, 1, Vector3(-0.15, 0.235, 0.37), Vector3(-0.2, 1.0, 0.4), 0.5)
	_esc_frames(p, m)
	_tech(&"escape", st, [[0.35, k1], [0.8, k2]])
	# Half guard: underhook kept, hips out (shrimp) and the left knee comes across the
	# top's hips as a shield, then the right leg climbs to close the guard.
	st = &"half_guard"
	var thg := _key(st, &"top")
	var rkh := GKey.new()
	rkh.pose.assign(thg.pose)
	rkh.root = thg.root
	# The shield knee pushes his left arm off: the hand posts on the mat ahead.
	_use(rkh)
	_arm(rkh.pose, 0, Vector3(0.26, 0.09, 0.77), Vector3(0.99, -0.2, -0.2))
	react_keys[RX_KNEE_SHIELD] = rkh
	hb = _key(st, &"bottom")
	m = _pm(st, &"bottom")
	k1 = _tkey(hb, _rolled_supine(-0.8))
	p = k1.pose
	# Hips up on the shoulder and back from under him, shield knee high, right foot posted.
	_pelvis(p, Vector3(0.08, 0.28, -0.18))
	_put(p, FighterPose.HIP_ROT, Vector3(-0.4, 0.0, 0.0))
	_leg(p, 0, Vector3(-0.13, 0.48, 0.37), Vector3(0.69, 0.8, 0.6), 0.6)
	_plant(p, 1, Vector3(-0.17, 0.0, 0.49), Vector3(-0.3, 1.0, 0.4), -0.3)
	k2 = _tkey(hb, _rolled_supine(-0.3))
	p = k2.pose
	# Squared up under him, knees wide and feet up on his hips (guard being closed).
	_pelvis(p, Vector3(0.02, 0.26, -0.01))
	_put(p, FighterPose.HIP_ROT, Vector3(-0.35, 0.0, 0.0))
	_put(p, FighterPose.SPINE_ROT, Vector3(0.45, 0.0, 0.0))
	_leg(p, 0, Vector3(0.38, 0.38, 0.33), Vector3(1.0, 0.8, 0.2), 0.4)
	_leg(p, 1, Vector3(-0.12, 0.38, 0.31), Vector3(-1.0, 0.8, 0.2), 0.4)
	_tech(&"escape", st, [[0.4, k1], [0.8, k2]])
	# Mount: upa - trap the top's left arm with both hands and bridge high over the right
	# shoulder; then elbow-knee escape: hips out to the right, left knee inside, legs
	# reaching round the top's right leg (half guard).
	# Guard advance: the bottom's ankles uncross, feet come down, knees up and open.
	st = &"guard"
	var bgk := _key(st, &"bottom")
	var rgo := GKey.new()
	rgo.pose.assign(bgk.pose)
	rgo.root = bgk.root
	_use(rgo)
	# Hips stay pinned under his hands; the left knee (the one he cuts across) falls open
	# flat to the side, the right foot stays up on his hip.
	_leg_keep(rgo.pose, 0, Vector3(0.58, 0.1, 0.28), Vector3(1.0, 0.25, 0.05))
	_leg_keep(rgo.pose, 1, Vector3(-0.24, 0.21, 0.56), Vector3(-0.6, 1.15, 0.2))
	react_keys[RX_GUARD_OPEN] = rgo
	st = &"mount"
	# The top posts up on wide knees while the bottom shrimps out under him.
	var th := _key(st, &"top")
	var rk := GKey.new()
	rk.pose.assign(th.pose)
	rk.root = th.root
	_use(rk)
	for s in 2:
		var sg := 1.0 if s == 0 else -1.0
		_knee_down(rk.pose, s, Vector3(MOUNT_POST_KNEE.x * sg, 0.0, MOUNT_POST_KNEE.y), Vector3(0.2 * sg, 0.0, -1.0))
	# Knees turn to the side the bottom shrimps to (his right knee comes in over the hips).
	rk.pose.v[FighterPose.KNEE_L] = _Ri * Vector3(0.19, -0.19, 0.29)
	rk.pose.v[FighterPose.KNEE_R] = _Ri * Vector3(0.1, -0.19, 0.29)
	react_keys[RX_BRIDGE_MOUNT] = rk
	# While the bottom's knee comes in under his right leg the top steps that foot up
	# (right knee lifts off the mat), then sits back down into the half guard.
	mount_step_key = GKey.new()
	mount_step_key.pose.assign(rk.pose)
	mount_step_key.root = rk.root
	_leg_keep(mount_step_key.pose, 1, MOUNT_STEP_FOOT, MOUNT_STEP_KNEE)
	mount_step_side = (_Ri * Vector3(-1.0, 0.0, 0.3)).normalized()
	hb = _key(st, &"bottom")
	m = _pm(st, &"bottom")
	k1 = _tkey(hb, _rolled_supine(0.5))
	p = k1.pose
	_pelvis(p, Vector3(0.03, 0.14, 0.0))
	_put(p, FighterPose.HIP_ROT, Vector3(0.15, 0.0, 0.0))
	_put(p, FighterPose.NECK_ROT, Vector3(0.3, -0.4, 0.0))
	_plant(p, 0, Vector3(0.17, 0.0, 0.26), Vector3(0.3, 1.0, 0.3), 0.15)
	_plant(p, 1, Vector3(-0.17, 0.0, 0.28), Vector3(-0.3, 1.0, 0.3), -0.15)
	var el: Vector3 = m.elbow_l
	var wr: Vector3 = m.wrist_l
	for s in 2:
		var sg := 1.0 if s == 0 else -1.0
		_grip(p, s, el, wr, R_FORE, el.lerp(wr, 0.35 + 0.4 * float(s)), _shoulder_w(p, s) - wr + Vector3(0.0, -0.1, 0.0), Vector3(0.8 * sg, -0.5, 0.0))
	k2 = _tkey(hb, _rolled_supine(-0.5))
	p = k2.pose
	_pelvis(p, Vector3(-0.05, 0.2, -0.18))
	_put(p, FighterPose.HIP_ROT, Vector3(-0.35, 0.0, 0.0))
	_put(p, FighterPose.SPINE_ROT, Vector3(0.3, 0.0, 0.0))
	var tk: Vector3 = m.knee_r
	_leg(p, 0, Vector3(0.17, 0.22, 0.12), Vector3(0.59, 1.05, 0.15), 0.5)
	_leg(p, 1, Vector3(0.49, 0.085, 0.23), Vector3(-0.05, 0.75, 0.48), 0.6)
	_grip(p, 0, m.knee_r, m.hip_r, R_THIGH, (m.knee_r as Vector3).lerp(m.hip_r, 0.88), _shoulder_w(p, 0) - (m.knee_r as Vector3), Vector3(0.6, 0.3, 0.0), 0.16)
	_grip(p, 1, m.pelvis, m.s1, R_PELVIS, m.pelvis, _shoulder_w(p, 1) - (m.pelvis as Vector3), Vector3(-0.8, -0.5, 0.0), 0.09, -0.02)
	# Halfway: the hips slide down out from under him (flat on the back again) and the left
	# foot pulls in wide, before the knee comes inside; without this the knee passes
	# through his right shin.
	var km := _mid_key(k1, k2, 0.5)
	p = km.pose
	_pelvis(p, Vector3(-0.025, 0.13, -0.09))
	_leg(p, 0, Vector3(0.3, 0.12, 0.05), Vector3(0.5, 0.9, 0.3), 0.3)
	_leg(p, 1, Vector3(0.16, 0.25, 0.255), Vector3(-0.17, 0.9, 0.41), 0.3)
	# Hips back up under him and shifted left; the right foot reaches wide round his leg.
	var kn := _mid_key(km, k2, 0.5)
	p = kn.pose
	_pelvis(p, Vector3(0.017, 0.22, -0.16))
	_leg(p, 0, Vector3(0.5, 0.15, -0.02), Vector3(0.48, 0.84, 0.27), 0.35)
	_leg(p, 1, Vector3(0.36, 0.13, 0.18), Vector3(-0.23, 0.72, 0.65), 0.45)
	_tech(&"escape", st, [[0.3, k1], [0.525, km], [0.64, kn], [0.75, k2]])
	# Back: two-on-one on the seat-belt arm, slide the hips forward and drop the back to the
	# mat on the right, beside the top's leg; then turn in towards him (guard).
	st = &"back"
	# The top loses the hooks: feet come out and post on the mat beside the bottom's hips.
	th = _key(st, &"top")
	rk = GKey.new()
	rk.pose.assign(th.pose)
	rk.root = th.root
	_use(rk)
	_pelvis(rk.pose, BACK_HOOKS_OUT_HIP)
	for s in 2:
		var sg := 1.0 if s == 0 else -1.0
		_leg(rk.pose, s, BACK_HOOKS_OUT_FOOT * Vector3(sg, 1.0, 1.0), BACK_HOOKS_OUT_KNEE * Vector3(sg, 1.0, 1.0), 1.0)
	react_keys[RX_BACK_TURN] = rk
	hb = _key(st, &"bottom")
	m = _pm(st, &"bottom")
	k1 = _tkey(hb, Basis(Vector3(0, 0, 1), 0.35))
	p = k1.pose
	_pelvis(p, Vector3(-0.04, 0.13, 0.22))
	_put(p, FighterPose.HIP_ROT, Vector3(-0.35, 0.0, 0.0))
	el = m.elbow_r
	wr = m.wrist_r
	for s in 2:
		var sg := 1.0 if s == 0 else -1.0
		_grip(p, s, el, wr, R_FORE, el.lerp(wr, 0.4 + 0.4 * float(1 - s)), _shoulder_w(p, s) - wr, Vector3(0.8 * sg, -0.6, 0.0), 0.09, -0.01)
	_plant(p, 0, Vector3(0.22, 0.0, 0.62), Vector3(0.4, 1.0, 0.2), 0.2)
	_plant(p, 1, Vector3(-0.24, 0.0, 0.66), Vector3(-0.4, 1.0, 0.2), -0.2)
	k2 = _tkey(hb, _rolled_supine(-0.9))
	p = k2.pose
	# The hips scoot forward out of his reach before turning in (the back clears his legs).
	_pelvis(p, Vector3(-0.015, 0.24, 0.52))
	_put(p, FighterPose.HIP_ROT, Vector3(-0.3, 0.0, 0.0))
	_put(p, FighterPose.SPINE_ROT, Vector3(0.3, 0.0, 0.0))
	_put(p, FighterPose.NECK_ROT, Vector3(0.4, 0.0, 0.0))
	_leg(p, 0, Vector3(-0.3, 0.3, 0.55), Vector3(0.6, 1.0, 0.3), 0.5)
	_plant(p, 1, Vector3(-0.35, 0.0, 0.95), Vector3(-0.3, 1.0, 0.3), -0.2)
	# Turned in: right hand posts beside the head, left hand up framing in front.
	_arm(p, 1, Vector3(-0.5, 0.07, -0.25), Vector3(-0.6, 0.3, -1.0))
	_arm(p, 0, _head_w(p) + Vector3(0.18, 0.15, 0.22), Vector3(0.6, -1.0, 0.0))
	# Halfway: both hands let go of his arm and come up over the chest (the right one
	# travels over his thigh to the post, not through it).
	km = _mid_key(k1, k2, 0.5)
	_arm(km.pose, 1, Vector3(-0.13, 0.5, -0.28), Vector3(-0.91, -0.07, -0.68))
	_arm(km.pose, 0, Vector3(-0.12, 0.5, 0.0), Vector3(0.67, -0.74, 0.0))
	_tech(&"escape", st, [[0.4, k1], [0.625, km], [0.85, k2]])


## Side-control frames: near forearm on the top's hip, far forearm against his neck.
func _esc_frames(p: FighterPose, m: Dictionary) -> void:
	var shl := _shoulder_w(p, 0)
	_grip(p, 0, m.pelvis, m.s1, R_PELVIS, (m.pelvis as Vector3).lerp(m.s1, 0.4), shl - (m.pelvis as Vector3) + Vector3(0.0, 0.2, 0.0), Vector3(0.7, 0.6, 0.0))
	var shr := _shoulder_w(p, 1)
	_grip(p, 1, m.neck, m.head, R_NECK, m.neck, shr - (m.neck as Vector3), Vector3(-0.6, -0.8, 0.0))


func _build_sweep_techs() -> void:
	# Guard: hip-bump sweep - sit up on the right posting hand, left arm over the top's
	# right shoulder; then bump the hips up into him and roll over the posted side.
	var st := &"guard"
	var hb := _key(st, &"bottom")
	var m := _pm(st, &"bottom")
	var k1 := _tkey(hb, Basis(Vector3(1, 0, 0), -0.75))
	var p := k1.pose
	_pelvis(p, Vector3(0.0, 0.15, 0.02))
	_put(p, FighterPose.HIP_ROT, Vector3(-0.15, 0.2, 0.0))
	_put(p, FighterPose.SPINE_ROT, Vector3(0.5, 0.2, 0.0))
	_put(p, FighterPose.NECK_ROT, Vector3(0.2, 0.0, 0.0))
	_arm(p, 1, Vector3(-0.3, 0.07, -0.28), Vector3(-0.4, 0.2, -1.0))
	_put(p, FighterPose.WRIST_R, Vector3(0.0, -0.6, 0.0))
	_lean_to_reach(p, 0, m.sh_r, 0.9, 0.4)
	_grip(p, 0, m.s3, m.neck, R_CHEST, (m.s3 as Vector3).lerp(m.sh_r, 0.6), -(m.fwd as Vector3) + Vector3(0.0, 0.6, 0.0), Vector3(0.9, 0.3, -0.2))
	_plant(p, 0, Vector3(0.22, 0.0, 0.34), Vector3(0.4, 1.0, 0.3), 0.2)
	_plant(p, 1, Vector3(-0.26, 0.0, 0.3), Vector3(-0.4, 1.0, 0.3), -0.2)
	var k2 := _tkey(hb, Basis(Vector3(0, 0, 1), 0.55) * Basis(Vector3(1, 0, 0), -0.45))
	p = k2.pose
	_pelvis(p, Vector3(-0.05, 0.24, 0.12))
	_put(p, FighterPose.HIP_ROT, Vector3(0.1, 0.3, 0.0))
	_lean_to_reach(p, 0, m.sh_r, 0.9, 0.5)
	_put(p, FighterPose.SPINE_ROT, Vector3(0.45, 0.2, 0.0))
	_put(p, FighterPose.NECK_ROT, Vector3(0.1, 0.3, 0.0))
	_arm(p, 1, Vector3(-0.38, 0.07, -0.12), Vector3(-0.5, 0.3, -1.0))
	_put(p, FighterPose.WRIST_R, Vector3(0.0, -0.6, 0.0))
	_grip(p, 0, m.s3, m.neck, R_CHEST, (m.s3 as Vector3).lerp(m.sh_r, 0.6), -(m.fwd as Vector3) + Vector3(0.0, 0.6, 0.0), Vector3(0.9, 0.3, -0.2))
	_plant(p, 0, Vector3(0.12, 0.0, 0.36), Vector3(0.4, 1.0, 0.3), 0.2)
	_leg(p, 1, Vector3(-0.42, 0.12, 0.25), Vector3(-0.6, 0.6, 0.5), 0.6)
	_tech(&"sweep", st, [[0.35, k1], [0.8, k2]])
	# Half guard: underhook sweep (dogfight) - up on the right elbow, deep left underhook,
	# head in his chest; then up onto the knees and drive through.
	st = &"half_guard"
	hb = _key(st, &"bottom")
	m = _pm(st, &"bottom")
	k1 = _tkey(hb, Basis(Vector3(0, 0, 1), -0.9) * Basis(Vector3(1, 0, 0), -0.9))
	p = k1.pose
	_pelvis(p, Vector3(0.02, 0.16, 0.0))
	_put(p, FighterPose.HIP_ROT, Vector3(0.0, 0.0, 0.0))
	_put(p, FighterPose.SPINE_ROT, Vector3(0.45, 0.0, 0.0))
	_arm(p, 1, Vector3(-0.12, 0.08, -0.2), Vector3(-0.5, 0.1, -1.0))
	_grip(p, 0, m.s1, m.s3, R_CHEST, (m.s1 as Vector3).lerp(m.s3, 0.95), Vector3(0.0, 1.0, 0.0) - (m.fwd as Vector3) * 0.5, Vector3(0.8, 0.3, -0.3))
	# Legs tucked under (sitting on the right hip), ready to come up on the knees.
	_leg(p, 0, Vector3(0.05, 0.09, 0.3), Vector3(0.5, 1.0, 0.3), 0.6)
	_leg(p, 1, Vector3(-0.25, 0.09, 0.05), Vector3(-0.2, 0.3, 1.0), 0.6)
	k2 = _tkey(hb, Basis(Vector3(0, 1, 0), 0.9))
	p = k2.pose
	_pelvis(p, Vector3(-0.5, 0.4, 0.0))
	_put(p, FighterPose.HIP_ROT, Vector3(0.55, 0.0, 0.0))
	_put(p, FighterPose.SPINE_ROT, Vector3(0.35, 0.0, 0.0))
	_put(p, FighterPose.NECK_ROT, Vector3(0.3, 0.0, 0.0))
	_put(p, FighterPose.MISC, Vector3(0.6, 0.0, 0.0))
	var yb := Basis(Vector3(0, 1, 0), 0.9)
	# Combat base: left foot planted forward, right knee down behind, driving through.
	var pel2 := Vector3(-0.5, 0.0, 0.0)
	_plant(p, 0, pel2 + yb * Vector3(0.2, 0.0, 0.3), yb * Vector3(0.3, 0.3, 1.0), 0.9)
	_knee_down(p, 1, yb * Vector3(-0.2, 0.0, -0.4), yb * Vector3(-0.1, 0.0, -1.0))
	_grip(p, 0, m.s1, m.s3, R_CHEST, (m.s1 as Vector3).lerp(m.s3, 0.9), Vector3(0.0, 1.0, 0.0) - (m.fwd as Vector3) * 0.5, Vector3(0.8, 0.3, -0.3))
	_grip(p, 1, m.hip_l, m.knee_l, R_THIGH, m.hip_l, -(m.pfwd as Vector3), Vector3(-0.8, -0.3, -0.3))
	_tech(&"sweep", st, [[0.35, k1], [0.85, k2]])


func _build_advance_techs() -> void:
	# Guard pass to half guard (knee cut): hips up off the heels, both hands pin the hips,
	# left knee into the middle; then the knee cuts across the right thigh, chest drops
	# and the right arm takes the crossface; the right leg stays behind (caught).
	var st := &"guard"
	var ht := _key(st, &"top")
	var m := _pm(st, &"top")
	var k1 := _tkey(ht, Basis.IDENTITY)
	var p := k1.pose
	# Hips back and out to the right (off his legs), left knee down behind, right foot
	# posted forward beside his left hip.
	_pelvis(p, Vector3(-0.37, 0.51, -0.19))
	_put(p, FighterPose.HIP_ROT, Vector3(0.45, 0.0, 0.0))
	_put(p, FighterPose.SPINE_ROT, Vector3(0.1, 0.0, 0.0))
	_leg(p, 0, Vector3(0.326, 0.095, -0.476), Vector3(-0.045, -0.214, 0.224), 1.0)
	_plant(p, 1, Vector3(-0.51, 0.0, 0.25), Vector3(-0.3, 0.2, 1.0), -0.3)
	_lean_to_reach(p, 0, m.hip_r, 0.95, 0.8)
	for s in 2:
		var sg := 1.0 if s == 0 else -1.0
		var hip: Vector3 = m["hip" + ("_r" if s == 0 else "_l")]
		_grip(p, s, hip, m["knee" + ("_r" if s == 0 else "_l")], R_THIGH, hip, Vector3(0.0, 1.0, 0.0), Vector3(0.8 * sg, -0.3, -0.4))
	var k2 := _tkey(ht, Basis(Vector3(0, 1, 0), -0.35))
	p = k2.pose
	# Hips stay back over his right thigh (not on top of his hips); the cutting knee lies
	# across the thigh with the shin on the mat, the trailing knee down behind.
	_pelvis(p, Vector3(0.02, 0.444, 0.2))
	_put(p, FighterPose.HIP_ROT, Vector3(0.95, 0.0, 0.0))
	_put(p, FighterPose.SPINE_ROT, Vector3(0.3, 0.35, 0.0))
	_put(p, FighterPose.NECK_ROT, Vector3(0.4, 0.0, 0.0))
	var yb := Basis(Vector3(0, 1, 0), -0.35)
	_leg(p, 0, Vector3(0.383, 0.085, -0.041), Vector3(-0.333, 0.009, 0.101), 1.0)
	_leg(p, 1, Vector3(-0.058, 0.085, -0.309), Vector3(0.159, -0.041, 0.142), 1.0)
	var head: Vector3 = m.head
	var own := _R * rig.fk_chest(p.v[FighterPose.HIP_POS], p.v[FighterPose.HIP_ROT], p.v[FighterPose.SPINE_ROT]).origin
	var far := head - own
	far.y = 0.0
	_lean_to_reach(p, 1, _on(head, head, R_HEAD, head, far.normalized()), 0.85, 0.9)
	_grip(p, 1, head, head, R_HEAD, head, far.normalized() + Vector3(0.0, -0.15, 0.0), yb * Vector3(-0.6, 0.6, -0.2), 0.1, 0.035)
	_grip(p, 0, m.s1, m.s3, R_CHEST, (m.s1 as Vector3).lerp(m.s3, 0.6), Vector3(1.0, 0.3, 0.0), yb * Vector3(0.8, -0.2, -0.4))
	_tech(&"advance", st, [[0.35, k1], [0.8, k2]])
	# Half guard to side control (knee slide): post the left foot wide, hips up, pull the
	# trapped right knee free and slide it across the hips; then turn the hips towards the
	# head and drop chest-to-chest.
	st = &"half_guard"
	ht = _key(st, &"top")
	m = _pm(st, &"top")
	k1 = _tkey(ht, Basis.IDENTITY)
	p = k1.pose
	_pelvis(p, Vector3(0.05, 0.6, -0.05))
	_put(p, FighterPose.HIP_ROT, Vector3(1.05, 0.15, 0.0))
	_plant(p, 0, Vector3(0.45, 0.0, -0.35), Vector3(0.5, 0.3, 1.0), 0.4)
	_leg(p, 1, Vector3(0.1, 0.2, 0.05), Vector3(0.6, -0.4, 1.0), 0.6)
	k2 = _tkey(ht, Basis(Vector3(0, 1, 0), 0.8))
	p = k2.pose
	yb = Basis(Vector3(0, 1, 0), 0.8)
	_pelvis(p, Vector3(0.12, 0.36, 0.0))
	_put(p, FighterPose.HIP_ROT, Vector3(1.1, 0.0, 0.0))
	_put(p, FighterPose.SPINE_ROT, Vector3(0.25, 0.0, 0.0))
	_knee_down(p, 0, yb * Vector3(0.75, 0.0, 0.55), yb * Vector3(0.1, 0.0, -1.0))
	_knee_down(p, 1, yb * Vector3(-0.7, 0.0, 0.6), yb * Vector3(-0.1, 0.0, -1.0))
	_grip(p, 1, m.head, m.head, R_HEAD, m.head, (m.head as Vector3) - (m.s3 as Vector3) + Vector3(0.0, -0.2, 0.0), yb * Vector3(-0.6, 0.6, -0.2), 0.1)
	_grip(p, 0, m.pelvis, m.s1, R_PELVIS, m.pelvis, yb * Vector3(0.6, 0.3, -1.0), yb * Vector3(0.7, 0.2, -0.6))
	_tech(&"advance", st, [[0.4, k1], [0.8, k2]])
	# Side control to mount: the leg nearest the bottom's legs slides its knee across the
	# belly; then the hips swing over to sit on the belly, knee down on the far side.
	st = &"side_control"
	ht = _key(st, &"top")
	m = _pm(st, &"top")
	k1 = _tkey(ht, Basis.IDENTITY)
	p = k1.pose
	var bp: Vector3 = m.pelvis
	var bs: Vector3 = m.s1
	_pelvis(p, Vector3(0.05, 0.42, 0.0))
	var belly := bp.lerp(bs, 0.6)
	# Knee onto the belly (knee-on-belly step), foot stays out on its side.
	_leg(p, 0, Vector3(0.42, 0.12, 0.0), Vector3(-0.3, 0.6, 1.0), 0.8)
	k2 = _tkey(ht, Basis(Vector3(0, 1, 0), -0.8))
	p = k2.pose
	yb = Basis(Vector3(0, 1, 0), -0.8)
	_pelvis(p, Vector3(belly.x * 0.6, 0.45, belly.z * 0.7))
	_put(p, FighterPose.HIP_ROT, Vector3(0.3, 0.0, 0.0))
	_put(p, FighterPose.SPINE_ROT, Vector3(0.2, 0.0, 0.0))
	_knee_down(p, 0, yb * Vector3(0.6, 0.0, 0.8), yb * Vector3(0.2, 0.0, -1.0))
	_knee_down(p, 1, yb * Vector3(-0.6, 0.0, 0.6), yb * Vector3(-0.2, 0.0, -1.0))
	_tech(&"advance", st, [[0.4, k1], [0.8, k2]])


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
			_apply_grip_fix(out, k, a)
			if block > 0.001:
				_arms_toward(out, lib.stance, block)
			live = 1.0
			return Transform3D.IDENTITY
		&"takedown":
			var r := &"top" if role == &"top" else &"bottom"
			var land := _landing(a, from_down, a.grapple_action == &"dive")
			var k: GKey = hold[land][r]
			out.assign(k.pose)
			_apply_grip_fix(out, k, a)
			live = 0.0
			return Transform3D(k.root, Vector3.ZERO)
		&"standup":
			out.assign(standing.pose)
			live = 1.0
			return Transform3D.IDENTITY
	if hold.has(state):
		var k: GKey = hold[state].get(role, hold[state][&"bottom"])
		out.assign(k.pose)
		_apply_grip_fix(out, k, a)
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
	var wc := minf(w, 1.0)
	live = lerpf(live, k.live, wc)
	# Elbow / knee poles turn (slerp) instead of passing through zero: no IK flip.
	_kl.assign(out)
	_blend_poses(out, _kl, xf, k.pose, Transform3D(k.root, Vector3.ZERO), wc)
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
			xf = _standup(a, out, gt, block, from_down, t)
		_:
			xf = _hold_pose(state, role, a, block, out, from_down)
			var bt := SWAP_BLEND_TIME if (a.grapple_prev_role != role and a.grapple_prev != &"") else BLEND_TIME
			# A half turn round the partner (mount -> back): the longer blend as well.
			if LAYOUT.has(a.grapple_prev) and LAYOUT.has(state) \
					and absf(wrapf(LAYOUT[a.grapple_prev].z - LAYOUT[state].z, -PI, PI)) > 1.0:
				bt = SWAP_BLEND_TIME
			var handled := false
			if _tech_led_here(a, t, gt):
				handled = true
				# Finish of a successful technique: from its last key into the new hold.
				var ft := TECH_FINISH_TIME * (1.25 if role != a.grapple_prev_role else 1.0)
				# The partner of a technique is moved into the new position: a longer settle.
				if _tk_id == &"react":
					ft = REACT_FINISH_TIME
				if gt < ft:
					var wf := _smooth(gt / ft)
					var cl := live
					_kc.assign(out)
					xf = _blend_poses(out, _tk_pose, _tk_xf, _kc, xf, wf)
					live = lerpf(_tk_live, cl, wf)
			elif _tk_t >= 0.0 and _tk_state == state and _tk_role == role and not _is_tech(a, state) \
					and _react_w(a) <= 0.0:
				# Failed technique: relax from its last key back into the hold.
				if _rel_t0 < 0.0:
					_rel_t0 = _tk_t
				if not _release(out, xf, t):
					_tk_t = -1.0
				else:
					xf = _rel_xf
					handled = true
			if not handled and gt < bt:
				var w := _smooth(gt / bt)
				var cur_live := live
				var pxf := _prev_hold_pose(a, block, _ka, from_down)
				var prev_live := live
				out.lerp_poses(_ka, out, w)
				live = lerpf(prev_live, cur_live, w)
				xf = blend_xf(pxf, xf, w)
	xf = _action(a, out, xf, t)
	xf = _react(a, out, xf, t)
	# Landed from a takedown: the node still travels to the new layout (GrappleSystem
	# moves it at LAYOUT_RATE); keep the body where the layout puts it meanwhile.
	if role == &"top" and a.grapple_prev == &"takedown" and is_ground(state) and gt < 1.0:
		if a.opp_valid:
			xf = blend_xf(Transform3D.IDENTITY, _node_fix(a, state, state), 1.0 - _smooth((gt - 0.6) / 0.4)) * xf
		else:
			# No partner data (previews): the node's travel as GrappleSystem moves it.
			var wn := exp(-GrappleData.LAYOUT_RATE * gt) * (1.0 - _smooth((gt - 0.6) / 0.4))
			xf = blend_xf(Transform3D.IDENTITY, layout_shift(&"takedown", state), wn) * xf
	root = xf
	return xf


## State a takedown lands in: CombatAnimState.grapple_landing during the takedown; seen from
## the landed state (blend source = the takedown hold) it is that state. Previews without
## the field: side control after a dive / from the mat, else guard.
func _landing(a: CombatAnimState, from_down: bool, dive: bool) -> StringName:
	if a.grapple == &"takedown":
		if a.grapple_landing != &"" and hold.has(a.grapple_landing):
			return a.grapple_landing
	elif hold.has(a.grapple) and a.grapple != &"clinch":
		return a.grapple
	return &"side_control" if (dive or from_down) else &"guard"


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
		xf0 = _prev_hold_pose(a, block, _kb, false)
	var live0 := live if not (a.grapple_role == &"bottom" and from_down) else 0.0
	var land := _landing(a, from_down, dive)
	var trip := a.grapple_prev == &"clinch"
	if a.grapple_role == &"top":
		var end: GKey = hold[land][&"top"]
		# The landing key belongs to the landing state's layout, but the node stays at the
		# takedown's until the state changes: follow down to where that layout puts him
		# (the node then moves there while the state's entry blend removes the offset).
		var r: Transform3D
		var wl := 0.0
		if dive:
			var dk: GKey = actions[&"dive"]
			if u < 0.3:
				r = _seg(out, _kb, xf0, live0, dk, _smooth(u / 0.3))
			else:
				wl = _smooth((u - 0.3) / 0.7)
				r = _seg(out, dk.pose, Transform3D.IDENTITY, dk.live, end, wl)
		elif trip:
			# Body lock trip: tip the partner over the reaping leg, follow down onto the knees.
			var tk: GKey = actions[&"td_trip"]
			if u < 0.4:
				r = _seg(out, _kb, xf0, live0, tk, _smooth(u / 0.4))
			else:
				wl = _smooth((u - 0.4) / 0.6)
				r = _seg(out, tk.pose, Transform3D.IDENTITY, tk.live, end, wl)
		else:
			# Double leg: finish the penetration step (entry), stand up into the hips and
			# turn the corner (drive), then follow the defender down into the guard.
			var en: GKey = actions[&"td_entry"]
			var dr: GKey = actions[&"td_drive"]
			if u < 0.28:
				r = _seg(out, _kb, xf0, live0, en, _smooth(u / 0.28))
			elif u < 0.52:
				r = _seg(out, en.pose, Transform3D.IDENTITY, en.live, dr, _smooth((u - 0.28) / 0.24))
			else:
				wl = _smooth((u - 0.52) / 0.48)
				# Halfway down a follow key (per landing) keeps him off the falling body;
				# the two halves share the one smooth landing curve.
				var fk: GKey = actions.get(StringName("td_follow_" + String(land)), null)
				if fk == null:
					r = _seg(out, dr.pose, Transform3D.IDENTITY, dr.live, end, wl)
				elif wl < 0.5:
					r = _seg(out, dr.pose, Transform3D.IDENTITY, dr.live, fk, wl * 2.0)
				else:
					r = _seg(out, fk.pose, Transform3D(fk.root, Vector3.ZERO), fk.live, end, wl * 2.0 - 1.0)
		if wl > 0.0:
			r = blend_xf(Transform3D.IDENTITY, _node_fix(a, &"takedown", land), wl) * r
		return r
	# Bottom.
	var lie: GKey = hold[land][&"bottom"]
	if from_down:
		return _seg(out, _kb, xf0, 0.0, lie, _smooth(u / 0.6))
	var hit: GKey = actions[&"td_hit"]
	var air: GKey = actions[&"td_air"]
	var sit: GKey = actions.get(StringName("td_sit_" + String(land)), actions[&"td_sit"])
	# Double leg: bent over the shot (hit), lifted off the feet (air), hips hit the mat
	# with a posting hand (sit), then the back lands and the guard closes. A trip skips the
	# bent-over phase.
	var t_air := 0.4 if trip else 0.5
	if not trip and u < 0.25:
		return _seg(out, _kb, xf0, live0, hit, _smooth(u / 0.25))
	if u < t_air:
		if trip:
			return _seg(out, _kb, xf0, live0, air, _smooth(u / t_air))
		return _seg(out, hit.pose, Transform3D.IDENTITY, hit.live, air, _smooth((u - 0.25) / (t_air - 0.25)))
	if u < 0.74:
		# Falling: accelerates towards the mat (gravity).
		var v := (u - t_air) / (0.74 - t_air)
		return _seg(out, air.pose, Transform3D(air.root, Vector3.ZERO), air.live, sit, v * v)
	var w := _smooth((u - 0.74) / 0.26)
	var xf := _seg(out, sit.pose, Transform3D(sit.root, Vector3.ZERO), sit.live, lie, w)
	return xf




## Plays technique phases [[u_end, GKey], ...] at progress u from the hold (out / xf); the
## last key is held to the end.
func _play_tech(out: FighterPose, xf: Transform3D, ph: Array, u: float, a: CombatAnimState) -> Transform3D:
	var u0 := 0.0
	var pa: GKey = null
	for i in ph.size():
		var ue: float = ph[i][0]
		var k: GKey = ph[i][1]
		if u < ue or i == ph.size() - 1:
			var w := _smooth((u - u0) / maxf(ue - u0, 1e-3))
			var r: Transform3D
			if pa == null:
				# The hold pose in `out` already carries its own size fix.
				_kc.assign(out)
				live = lerpf(live, k.live, w)
				r = _blend_poses(out, _kc, xf, k.pose, Transform3D(k.root, Vector3.ZERO), w)
				for s in 2:
					out.v[FighterPose.HAND_L + s] += _grip_off(k, a, s) * w
			else:
				live = lerpf(pa.live, k.live, w)
				r = _blend_poses(out, pa.pose, Transform3D(pa.root, Vector3.ZERO), k.pose, Transform3D(k.root, Vector3.ZERO), w)
				for s in 2:
					out.v[FighterPose.HAND_L + s] += _grip_off(pa, a, s).lerp(_grip_off(k, a, s), w)
			return r
		u0 = ue
		pa = k
	return xf


## Failed technique: rewinds from its last pose back through the earlier keys into the hold
## in `out` (root xf), RELEASE_SEG per step; result root in _rel_xf. False when done.
func _release(out: FighterPose, xf: Transform3D, t: float) -> bool:
	var ph: Array = techs[_tk_id][_tk_state] if techs.has(_tk_id) else []
	var n := maxi(ph.size(), 1)
	var r := (t - _rel_t0) / RELEASE_SEG
	if r < 0.0 or r >= float(n):
		return false
	var i := int(r)
	var w := _smooth(r - float(i))
	# Step i: from (last pose, or key n-1-i) to (key n-2-i, or the hold).
	var pa: FighterPose = _tk_pose
	var xa := _tk_xf
	if i > 0:
		var ka: GKey = ph[n - 1 - i][1]
		pa = ka.pose
		xa = Transform3D(ka.root, Vector3.ZERO)
	var cl := live
	if i < n - 1:
		var kb: GKey = ph[n - 2 - i][1]
		_rel_xf = _blend_poses(out, pa, xa, kb.pose, Transform3D(kb.root, Vector3.ZERO), w)
		live = lerpf(_tk_live, kb.live, w)
	else:
		_kc.assign(out)
		_rel_xf = _blend_poses(out, pa, xa, _kc, xf, w)
		live = lerpf(_tk_live, cl, w)
	return true


## out = blend of (pa, root xa) and (pb, root xb) by w; returns the blended root. Elbow and
## knee poles turn on the sphere in the node frame (a plain lerp of two poles under two
## different roots can pass through the limb axis and flip the joint).
func _blend_poses(out: FighterPose, pa: FighterPose, xa: Transform3D, pb: FighterPose, xb: Transform3D,
		w: float) -> Transform3D:
	out.lerp_poses(pa, pb, w)
	var xf := blend_xf(xa, xb, w)
	var ri := xf.basis.inverse()
	for ch: int in [FighterPose.ELBOW_L, FighterPose.ELBOW_R, FighterPose.KNEE_L, FighterPose.KNEE_R]:
		var na := (xa.basis * (pa.v[ch] as Vector3)).normalized()
		var nb := (xb.basis * (pb.v[ch] as Vector3)).normalized()
		if na.is_zero_approx() or nb.is_zero_approx():
			continue
		if na.dot(nb) < -0.98:
			# Opposite poles: turn through a perpendicular instead of passing through zero.
			var mid := na.cross(Vector3.UP)
			if mid.length_squared() < 1e-4:
				mid = na.cross(Vector3.RIGHT)
			mid = mid.normalized()
			out.v[ch] = ri * (na.slerp(mid, w * 2.0) if w < 0.5 else mid.slerp(nb, w * 2.0 - 1.0))
			continue
		out.v[ch] = ri * na.slerp(nb, w)
	return xf


## How much hand s grips the partner at progress u (the grip masks of the keys, blended
## like the poses; the hold's own setting before the first key).
func _grip_hand_w(ph: Array, u: float, s: int, hold_on: bool) -> float:
	var u0 := 0.0
	var m0 := 1.0 if hold_on else 0.0
	for i in ph.size():
		var ue: float = ph[i][0]
		var m1: float = (ph[i][1] as GKey).grip_mask[s]
		if u < ue or i == ph.size() - 1:
			return lerpf(m0, m1, _smooth((u - u0) / maxf(ue - u0, 1e-3)))
		u0 = ue
		m0 = m1
	return m0


## True when the current state was just entered by this fighter's technique (its last key
## was played right before the state started).
func _tech_led_here(a: CombatAnimState, t: float, gt: float) -> bool:
	return _tk_t >= 0.0 and _tk_state == a.grapple_prev and _tk_role == a.grapple_prev_role \
			and absf((t - gt) - _tk_t) < 0.1


func _is_tech(a: CombatAnimState, state: StringName) -> bool:
	return techs.has(a.grapple_action) and (techs[a.grapple_action] as Dictionary).has(state)
## One sequence segment: blend (pose a, root xa, live la) -> key k by w.
func _seg(out: FighterPose, pa: FighterPose, xa: Transform3D, la: float, k: GKey, w: float) -> Transform3D:
	out.lerp_poses(pa, k.pose, w)
	live = lerpf(la, k.live, w)
	return blend_xf(xa, Transform3D(k.root, Vector3.ZERO), w)


## Phase 3 lying root pivots at the feet; recentre it so the hips sit over the root.
func _centre_on_hips(p: FighterPose, xf: Transform3D) -> Transform3D:
	var pel := xf * (p.v[FighterPose.HIP_POS] as Vector3)
	return Transform3D(xf.basis, xf.origin - Vector3(pel.x, 0.0, pel.z))


func _standup(a: CombatAnimState, out: FighterPose, gt: float, block: float, from_down: bool,
		t: float) -> Transform3D:
	var u := clampf(gt / STANDUP_TIME, 0.0, 1.0)
	var xf0 := _prev_hold_pose(a, block, _kb, from_down)
	var live0 := live
	# The loser of a finished fight stays down.
	if a.grapple_role == &"bottom" and (a.ko or a.tapped):
		out.assign(_kb)
		live = live0
		return xf0
	var rise: GKey = actions[&"rise_knee"]
	# After a technical stand-up (getup) the bottom is already up on the knee: continue
	# from the last get-up key.
	if a.grapple_role == &"bottom" and _tk_id == &"getup" and _tech_led_here(a, t, gt):
		if u < 0.45:
			var wr := _smooth(u / 0.45)
			live = lerpf(_tk_live, rise.live, wr)
			return _blend_poses(out, _tk_pose, _tk_xf, rise.pose, Transform3D(rise.root, Vector3.ZERO), wr)
		var w4 := _smooth((u - 0.45) / 0.55)
		out.lerp_poses(rise.pose, standing.pose, w4)
		live = w4
		return Transform3D.IDENTITY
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
	if techs.has(id) and (techs[id] as Dictionary).has(state):
		# Outcome step of a success: the new state's finish blend takes over (evaluate).
		if a.grapple_action_ok:
			return xf
		xf = _play_tech(out, xf, techs[id][state], u, a)
		# Grips follow the partner's reaction (he is lifted / tipped by this technique).
		var po := _partner_off(state, id, u)
		if po != Transform3D.IDENTITY:
			var xi := xf.affine_inverse()
			var hk: GKey = hold[state][role]
			for s in 2:
				var mw := _grip_hand_w(techs[id][state], u, s, hk.grip_on)
				if mw > 0.0:
					var h: Vector3 = out.v[FighterPose.HAND_L + s]
					out.v[FighterPose.HAND_L + s] = h.lerp(xi * (po * (xf * h)), mw)
		_tk_pose.assign(out)
		_tk_xf = xf
		_tk_live = live
		_tk_t = t
		_tk_id = id
		_tk_state = state
		_tk_role = role
		_rel_t0 = -1.0
		return xf
	match id:
		&"clinch_reach":
			return _lerp_key(out, xf, actions[id], _smooth(u / 0.8))
		&"whiff":
			return _lerp_key(out, xf, actions[id], _smooth(u / 0.3) * (1.0 - _smooth((u - 0.55) / 0.45)))
		&"shoot":
			# The hands lead (reaching for the legs) and the level change follows: the hand
			# goal never passes through the dropping shoulder (no elbow flip).
			_kd.assign(out)
			xf = _lerp_key(out, xf, actions[id], _smooth(u / 0.6))
			var wa := _smooth(u / 0.45)
			for ch: int in ARM_CHANNELS:
				out.v[ch] = (_kd.v[ch] as Vector3).lerp(actions[id].pose.v[ch], wa)
			return xf
		&"dive":
			if state == &"takedown":
				return xf
			return _lerp_key(out, xf, actions[id], _smooth(u / 0.7))
		&"sprawl":
			return _lerp_key(out, xf, actions[id], _sprawl_w(u))
		&"stuffed":
			return _lerp_key(out, xf, actions[id], _smooth(u / 0.22) * (1.0 - _smooth((u - 0.62) / 0.38)))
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




# --- Partner reactions (opp_grapple_action) ---------------------------------------------
# The partner's action moves this fighter: the shooter is flattened by the sprawl, the top
# is lifted / tipped by bridges and sweeps and follows the turn of a back escape. A
# reaction is a root offset about a pivot (and a few goals) weighted by the partner's
# progress; its last frame feeds the finish / release blends like a technique's.

## Reaction kinds.
enum { RX_NONE, RX_FLATTEN, RX_BRIDGE_MOUNT, RX_BRIDGE_SIDE, RX_HIP_BUMP, RX_DOGFIGHT,
		RX_BACK_TURN, RX_KNEE_SHIELD, RX_GETUP_FRAME, RX_GUARD_OPEN }


## (weight, kind) of the reaction to the partner's current action.
func _react_curve(a: CombatAnimState) -> Vector3:
	if a == null or not a.opp_valid or a.opp_grapple_action == &"" or a.opp_grapple_action_ok:
		return Vector3.ZERO
	if _is_tech(a, a.grapple):
		return Vector3.ZERO
	var ol := a.opp_grapple_action_len if a.opp_grapple_action_len > 0.0 else 0.5
	var u := clampf(a.opp_grapple_action_time / ol, 0.0, 1.0)
	var oid := a.opp_grapple_action
	var st := a.grapple
	if st == &"":
		if oid == &"sprawl" and (a.grapple_action == &"shoot" or a.grapple_action == &"stuffed"):
			return Vector3(_smooth(u / 0.6) * (1.0 - _smooth((u - 0.6) / 0.4)), RX_FLATTEN, u)
		return Vector3.ZERO
	if a.grapple_role == &"bottom":
		# The bottom reacts with his legs only (no rigid offset, the top's grips stay put).
		var bk := _react_kind_bottom(st, oid)
		return Vector3(0.0, bk, u) if bk != RX_NONE else Vector3.ZERO
	if a.grapple_role != &"top":
		return Vector3.ZERO
	var kind := _react_kind(st, oid)
	return Vector3(_react_weight(kind, u), kind, u)


## Reaction of the top to the bottom's technique `id` in state `st`.
static func _react_kind(st: StringName, id: StringName) -> int:
	match String(st) + "/" + String(id):
		"mount/escape": return RX_BRIDGE_MOUNT
		"side_control/escape": return RX_BRIDGE_SIDE
		"guard/sweep": return RX_HIP_BUMP
		"half_guard/sweep": return RX_DOGFIGHT
		"back/escape": return RX_BACK_TURN
		"half_guard/escape": return RX_KNEE_SHIELD
		"guard/getup": return RX_GETUP_FRAME
	return RX_NONE


## Reaction of the bottom to the top's technique `id` in state `st`.
static func _react_kind_bottom(st: StringName, id: StringName) -> int:
	if st == &"guard" and id == &"advance":
		return RX_GUARD_OPEN
	return RX_NONE


## Reaction weight at the partner's progress u (phased with the partner's keys).
## Rigid part of the top's post-up (x, y, z lift; w pitch); the bottom's grips follow it
## through _partner_off.
const MOUNT_STEP_FOOT := Vector3(-0.62, 0.085, -0.1)
const MOUNT_STEP_KNEE := Vector3(-0.8, -0.2, 0.4)
const MOUNT_POST := Vector4(0.0, 0.0, 0.0, 0.0)


static func _react_weight(kind: int, u: float) -> float:
	match kind:
		RX_BRIDGE_MOUNT: return maxf(_mount_bridge_w(u), _mount_post_w(u))
		RX_BRIDGE_SIDE: return _smooth(u / 0.35) * (1.0 - _smooth((u - 0.5) / 0.3))
		RX_HIP_BUMP: return _smooth((u - 0.3) / 0.5)
		RX_DOGFIGHT: return _smooth((u - 0.35) / 0.5)
		RX_BACK_TURN: return _smooth((u - 0.6) / 0.35)
		RX_KNEE_SHIELD: return _smooth(u / 0.4) * 0.8
		RX_GETUP_FRAME: return _smooth((u - 0.1) / 0.4) * (1.0 - _smooth((u - 0.7) / 0.3))
	return 0.0


## Root offset of a reaction (node frame of the reacting fighter): rotation about a pivot
## plus a lift.
## Mount escape, phase 1: the upa bridge tips the top over.
static func _mount_bridge_w(u: float) -> float:
	return _smooth(u / 0.3) * (1.0 - _smooth((u - 0.45) / 0.3))


## Mount escape: the top's right foot steps up while the bottom's knee slides in under it.
static func _mount_step_w(u: float) -> float:
	return _smooth((u - 0.22) / 0.25) * (1.0 - _smooth((u - 0.5) / 0.26))


## Mount escape, phase 2: the top posts up on his knees as the bottom shrimps out under him
## (hips up and back, knees a little wider).
static func _mount_post_w(u: float) -> float:
	return _smooth((u - 0.35) / 0.35)


static func _react_off(kind: int, w: float, u: float = -1.0) -> Transform3D:
	var piv := Vector3.ZERO
	var rb := Basis.IDENTITY
	var lift := Vector3.ZERO
	match kind:
		RX_BRIDGE_MOUNT:
			# Upa: hips driven up, the top tips over his left knee (the bottom's right);
			# then he posts up while the bottom shrimps out.
			var wb := _mount_bridge_w(u) if u >= 0.0 else w
			var wp := _mount_post_w(u) if u >= 0.0 else 0.0
			piv = Vector3(0.25, 0.08, 0.19)
			rb = Basis(Vector3(0, 0, 1), -0.3 * wb) * Basis(Vector3(1, 0, 0), MOUNT_POST.w * wp)
			lift = Vector3(0.0, 0.07 * wb, 0.0) + Vector3(MOUNT_POST.x, MOUNT_POST.y, MOUNT_POST.z) * wp
		RX_BRIDGE_SIDE:
			piv = Vector3(0.0, 0.1, -0.2)
			rb = Basis(Vector3(1, 0, 0), -0.12 * w)
			lift = Vector3(0.0, 0.05 * w, -0.03 * w)
		RX_HIP_BUMP:
			# Bumped over the bottom's posted side: tips over his left knee.
			piv = Vector3(0.23, 0.08, 0.16)
			rb = Basis(Vector3(0, 0, 1), -0.75 * w) * Basis(Vector3(1, 0, 0), -0.15 * w)
		RX_DOGFIGHT:
			piv = Vector3(-0.15, 0.1, 0.0)
			rb = Basis(Vector3(0, 0, 1), 0.5 * w)
			lift = Vector3(0.0, 0.03 * w, 0.0)
		RX_BACK_TURN:
			# Follows the bottom turning in: swings round his hips to the side he faces.
			piv = Vector3(0.0, 0.0, 0.3)
			rb = Basis(Vector3.UP, -0.6 * w)
			lift = Vector3(0.0, -0.02 * w, 0.0)
		RX_KNEE_SHIELD:
			piv = Vector3(0.0, 0.1, 0.0)
			rb = Basis(Vector3(1, 0, 0), -0.2 * w)
			lift = Vector3(0.0, 0.03 * w, -0.06 * w)
		RX_GETUP_FRAME:
			piv = Vector3(0.0, 0.1, -0.2)
			rb = Basis(Vector3(1, 0, 0), -0.12 * w)
			lift = Vector3(0.0, 0.0, -0.02 * w)
	return Transform3D(rb, piv - rb * piv + lift)


## The partner's (top's) reaction to this fighter's technique at progress u, in this
## fighter's node frame (bottom): grips follow the body they hold.
func _partner_off(st: StringName, id: StringName, u: float) -> Transform3D:
	var kind := _react_kind(st, id)
	if kind == RX_NONE or not LAYOUT.has(st):
		return Transform3D.IDENTITY
	var bt := xf_bottom_to_top(st)
	return bt.affine_inverse() * _react_off(kind, _react_weight(kind, u), u) * bt


func _react_w(a: CombatAnimState) -> float:
	return _react_curve(a).x


func _react(a: CombatAnimState, out: FighterPose, xf: Transform3D, t: float) -> Transform3D:
	var rc := _react_curve(a)
	var w := rc.x
	var kind := int(rc.y)
	var lw := _react_leg_w(kind, rc.z) if react_keys.has(kind) else 0.0
	if w <= 0.0 and lw <= 0.0:
		return xf
	if kind == RX_FLATTEN:
		return _lerp_key(out, xf, actions[&"flattened"], w)
	var nx := _react_off(kind, w, rc.z) * xf
	if lw > 0.0:
		_react_legs(out, react_keys[kind], lw, _react_hip_w(kind, rc.z))
		if kind == RX_KNEE_SHIELD:
			# His arms are pushed off by the shield knee.
			for ch: int in [FighterPose.HAND_L, FighterPose.HAND_R]:
				out.v[ch] = (out.v[ch] as Vector3).lerp(react_keys[kind].pose.v[ch], lw)
			for ch: int in [FighterPose.ELBOW_L, FighterPose.ELBOW_R]:
				var a0: Vector3 = out.v[ch]
				var b0: Vector3 = react_keys[kind].pose.v[ch]
				out.v[ch] = a0.normalized().slerp(b0.normalized(), lw) * lerpf(a0.length(), b0.length(), lw)
	if kind == RX_BRIDGE_MOUNT and mount_step_key != null:
		var sw := _mount_step_w(rc.z)
		if sw > 0.0:
			out.v[FighterPose.FOOT_R] = (out.v[FighterPose.FOOT_R] as Vector3).lerp(mount_step_key.pose.v[FighterPose.FOOT_R], sw)
			var a0: Vector3 = out.v[FighterPose.KNEE_R]
			var b0: Vector3 = mount_step_key.pose.v[FighterPose.KNEE_R]
			var kd := a0.normalized().slerp(b0.normalized(), sw)
			out.v[FighterPose.KNEE_R] = kd * lerpf(a0.length(), b0.length(), sw)
	if kind == RX_HIP_BUMP:
		# Left hand reaches out to post on the mat.
		var post := nx.affine_inverse() * Vector3(0.55, 0.07, 0.25)
		out.v[FighterPose.HAND_L] = (out.v[FighterPose.HAND_L] as Vector3).lerp(post, w)
		out.v[FighterPose.ELBOW_L] = (out.v[FighterPose.ELBOW_L] as Vector3).lerp(Vector3(1.0, 0.2, -0.3), w)
	_tk_pose.assign(out)
	_tk_xf = nx
	_tk_live = live
	_tk_t = t
	_tk_id = &"react"
	_tk_state = a.grapple
	_tk_role = a.grapple_role
	_rel_t0 = -1.0
	return nx
## Weight of the reaction key's legs (react_keys) at the partner's progress u.
static func _react_leg_w(kind: int, u: float) -> float:
	match kind:
		RX_BRIDGE_MOUNT: return _mount_post_w(u)
		# Hooks come out as soon as the bottom starts sliding his hips out.
		RX_BACK_TURN: return _smooth(u / 0.35)
		RX_KNEE_SHIELD: return _smooth(u / 0.4)
		# Guard opens as the top's hips come up, before his knee cuts across.
		RX_GUARD_OPEN: return _smooth(u / 0.6)
	return 0.0


## Weight of the reaction key's hips: the back top only sits back once the bottom turns in
## (his seat-belt arm, which the bottom holds, stays put until then).
static func _react_hip_w(kind: int, u: float) -> float:
	if kind == RX_BACK_TURN:
		return _smooth((u - 0.5) / 0.35)
	if kind == RX_GUARD_OPEN:
		return 0.0  # his hands pin the hips; only the legs open
	return _react_leg_w(kind, u)


## Blends hips and legs of the reacting partner towards a reaction key (same root).
func _react_legs(out: FighterPose, k: GKey, w: float, wh: float) -> void:
	if w <= 0.0:
		return
	out.v[FighterPose.HIP_POS] = (out.v[FighterPose.HIP_POS] as Vector3).lerp(k.pose.v[FighterPose.HIP_POS], wh)
	for ch: int in [FighterPose.FOOT_L, FighterPose.FOOT_R]:
		out.v[ch] = (out.v[ch] as Vector3).lerp(k.pose.v[ch], w)
	for ch: int in [FighterPose.KNEE_L, FighterPose.KNEE_R]:
		var a: Vector3 = out.v[ch]
		var b: Vector3 = k.pose.v[ch]
		out.v[ch] = a.normalized().slerp(b.normalized(), w) * lerpf(a.length(), b.length(), w)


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
	# The clinch knee keeps both grips exactly where the hold put them (incl. the size fix).
	var keep := id == &"knee"
	if keep:
		for c in 4:
			_keep_arms[c] = out.v[FighterPose.HAND_L + c]
	# Wind-up (first 55 % of the time to impact), extension exactly at impact, hold, recover.
	if at < t_imp:
		var u := at / t_imp
		if u < 0.55:
			_kc.lerp_poses(out, wk.pose, _smooth(u / 0.55))
		else:
			_kc.lerp_poses(wk.pose, ik.pose, _smooth((u - 0.55) / 0.45))
		out.assign(_kc)
		_restore_arms(out, keep)
		return xf
	var v := (at - t_imp) / t_rec
	if v < 0.15:
		out.assign(ik.pose)
		_restore_arms(out, keep)
		return xf
	var w := 1.0 - _smooth((v - 0.15) / 0.85)
	out.lerp_poses(out, ik.pose, w)
	_restore_arms(out, keep)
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
		# Hands on the outside of the choking forearm (the side away from his own throat),
		# pulling it down off the neck.
		var adir_p: Vector3 = inv * (_lm["choke_arm_dir"] as Vector3)
		var neck_p := head + cb * Vector3(0.0, -0.11, -0.01)
		var outw := arm - neck_p
		outw = (outw - adir_p * outw.dot(adir_p)).normalized()
		for s in 2:
			var sg := 1.0 if s == 0 else -1.0
			var tgt := arm + adir_p * (0.065 * sg - 0.01) + outw * (R_FORE + FIST_R + 0.04) + inv * Vector3(0.0, -0.05, 0.02) * tug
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


## _hold_pose of the previous state (a.grapple_prev / grapple_prev_role), cached while
## its inputs stay the same.
func _prev_hold_pose(a: CombatAnimState, block: float, out: FighterPose, from_down: bool) -> Transform3D:
	var st := a.grapple_prev
	if st == &"clinch" and block > 0.001:
		return _hold_pose(st, a.grapple_prev_role, a, block, out, from_down)
	var dive := a.grapple_action == &"dive"
	var land := _landing(a, from_down, dive) if st == &"takedown" else &""
	if not _hp_valid or st != _hp_state or a.grapple_prev_role != _hp_role or from_down != _hp_down \
			or dive != _hp_dive or land != _hp_land:
		_hp_land = land
		_hp_valid = true
		_hp_state = st
		_hp_role = a.grapple_prev_role
		_hp_down = from_down
		_hp_dive = dive
		_hp_xf = _hold_pose(st, a.grapple_prev_role, a, block, _hp_pose, from_down)
		_hp_live = live
	out.assign(_hp_pose)
	live = _hp_live
	return _hp_xf


## Closest distance between segments p1-q1 and p2-q2 (build-time helper).
static func _seg_gap(p1: Vector3, q1: Vector3, p2: Vector3, q2: Vector3) -> float:
	var best := INF
	for i in 21:
		var a := p1.lerp(q1, float(i) / 20.0)
		best = minf(best, a.distance_to(_closest(p2, q2, a)))
	return best


func _restore_arms(out: FighterPose, keep: bool) -> void:
	if keep:
		for c in 4:
			out.v[FighterPose.HAND_L + c] = _keep_arms[c]


## Weight of the sprawl over its progress u (the hips drop fast, the recovery to the stance
## takes the last 40 %): shared by the sprawler and the shooter flattened under him.
static func _sprawl_w(u: float) -> float:
	return _smooth(u / 0.45) * (1.0 - _smooth((u - 0.6) / 0.4))


# --- Limb clearance (BodyCollision capsules) ----------------------------------------------
# Grips and wraps are aimed at body surfaces; a two-bone limb wrapped round a body can still
# cut through it (the forearm through the chest it wraps, a shin through the hips it locks).
# At build time each hold key's limbs are checked against the partner's capsules exactly as
# BodyCollision builds them, and the hand / foot goal and the elbow / knee are moved out
# until every limb part clears the partner to within DECLIP_TOL.

const DECLIP_TOL := 0.0
## Most a hand / foot goal may move (m), a gripping glove, and the pole turn (rad).
const DECLIP_MOVE_ARM := 0.06
const DECLIP_MOVE_LEG := 0.08
const DECLIP_MOVE_GRIP := 0.12
const DECLIP_POLE_MAX := 0.7
const DECLIP_POLE_MAX_LEG := 0.7
var _bc: BodyCollision = null


## BodyCollision capsules [a, b, r] of the pose currently applied to the rig, through `xf`
## (rig space -> the wanted node frame).
func _bc_caps(xf: Transform3D) -> Array:
	var BC := BodyCollision
	var rg := rig.rest_g
	var p0 := rg[rig.b_pelvis].origin
	var c0 := rg[rig.b_spine[2]].origin
	var h0 := rg[rig.b_head].origin
	var pel := Transform3D(rig.pelvis_basis, rig.pelvis_pos)
	var ch := rig.chest_xf
	var hd := Transform3D(rig.head_basis, rig.head_pos)
	var a := PackedVector3Array()
	var b := PackedVector3Array()
	a.resize(BC.N)
	b.resize(BC.N)
	a[BC.PELVIS] = xf * (pel * (BC.REST_PELVIS[0] - p0))
	b[BC.PELVIS] = xf * (pel * (BC.REST_PELVIS[1] - p0))
	a[BC.ABDOMEN] = xf * ((pel * (BC.REST_ABDOMEN[0] - p0) + ch * (BC.REST_ABDOMEN[0] - c0)) * 0.5)
	b[BC.ABDOMEN] = xf * ((pel * (BC.REST_ABDOMEN[1] - p0) + ch * (BC.REST_ABDOMEN[1] - c0)) * 0.5)
	a[BC.CHEST] = xf * (ch * (BC.REST_CHEST[0] - c0))
	b[BC.CHEST] = xf * (ch * (BC.REST_CHEST[1] - c0))
	a[BC.HEAD] = xf * (hd * (BC.REST_HEAD[0] - h0))
	b[BC.HEAD] = xf * (hd * (BC.REST_HEAD[1] - h0))
	a[BC.NECK] = xf * rig.neck_pos
	b[BC.NECK] = xf * rig.head_pos
	for s in 2:
		var fist := rig.fist_pos[s]
		var wr := rig.wrist_pos[s]
		var ax := (fist - wr) * (1.0 / FighterRig.FIST_OFFSET)
		a[BC.UPPER_L + s] = xf * rig.shoulder_pos[s]
		b[BC.UPPER_L + s] = xf * rig.elbow_pos[s]
		a[BC.FORE_L + s] = xf * rig.elbow_pos[s]
		b[BC.FORE_L + s] = xf * wr
		a[BC.GLOVE_L + s] = xf * (wr + ax * BC.GLOVE_A)
		b[BC.GLOVE_L + s] = xf * (fist + ax * BC.GLOVE_B)
		a[BC.THIGH_L + s] = xf * rig.hip_joint_pos[s]
		b[BC.THIGH_L + s] = xf * rig.knee_pos[s]
		a[BC.SHIN_L + s] = xf * rig.knee_pos[s]
		b[BC.SHIN_L + s] = xf * rig.ankle_pos[s]
		a[BC.FOOT_L + s] = xf * rig.ankle_pos[s]
		b[BC.FOOT_L + s] = xf * rig.toe_pos[s]
	return [a, b]


## Capsules of key `k` placed by `xf` (its node frame -> the wanted frame).
func _key_caps(k: GKey, xf: Transform3D) -> Array:
	rig.apply(k.pose)
	return _bc_caps(xf * Transform3D(k.root, Vector3.ZERO))


## Worst overlap of key `k`'s limbs with the capsules `pc` (same frame as k's node frame).
func _limb_pen(k: GKey, pc: Array) -> float:
	var BC := BodyCollision
	var oc := _key_caps(k, Transform3D.IDENTITY)
	var worst := 0.0
	for i in range(BC.UPPER_L, BC.N):
		for j in BC.N:
			var d := _bc._seg_seg(oc[0][i], oc[1][i], pc[0][j], pc[1][j])
			worst = maxf(worst, BC.RADIUS[i] + BC.RADIUS[j] - d)
	return worst


## Moves key `k`'s limbs out of the partner capsules `pc` (k's node frame).
func _declip(k: GKey, pc: Array, iters := 40, legs := true, arms := true, pole_max := DECLIP_POLE_MAX,
		grip_move := DECLIP_MOVE_GRIP) -> void:
	var BC := BodyCollision
	if _bc == null:
		_bc = BodyCollision.new()
	var ri := k.root.inverse()
	# Authored goals: the clearance may only bend them a little (grips stay on, poles do
	# not flip against the technique keys built from this hold).
	var oc0 := _key_caps(k, Transform3D.IDENTITY)
	var end0: Array[Vector3] = []
	var pole0: Array[Vector3] = []
	var lim: Array[float] = []
	var held: Array[int] = [-1, -1]
	for limb in 4:
		var s := limb % 2
		var arm := limb < 2
		end0.append(k.root * (k.pose.v[(FighterPose.HAND_L if arm else FighterPose.FOOT_L) + s] as Vector3))
		pole0.append((k.pose.v[(FighterPose.ELBOW_L if arm else FighterPose.KNEE_L) + s] as Vector3).normalized())
		var m := DECLIP_MOVE_ARM if arm else DECLIP_MOVE_LEG
		if arm:
			# A glove already on the partner is a grip: it stays where it was put.
			var g := BC.GLOVE_L + s
			var bd := 0.03
			for j in BC.N:
				var pj := BC.RADIUS[g] + BC.RADIUS[j] - _bc._seg_seg(oc0[0][g], oc0[1][g], pc[0][j], pc[1][j])
				if pj > -bd:
					bd = -pj
					held[s] = j
			if held[s] >= 0:
				# A collar tie / head control stays put; body grips may slide round.
				m = 0.03 if held[s] == BC.HEAD or held[s] == BC.NECK else grip_move
		lim.append(m)
	for it in iters:
		var oc := _key_caps(k, Transform3D.IDENTITY)
		var any := false
		for limb in 4:
			var s := limb % 2
			var arm := limb < 2
			if (not arm and not legs) or (arm and not arms):
				continue
			var segs := PackedInt32Array([BC.UPPER_L + s, BC.FORE_L + s, BC.GLOVE_L + s]) if arm \
					else PackedInt32Array([BC.THIGH_L + s, BC.SHIN_L + s, BC.FOOT_L + s])
			var worst := DECLIP_TOL
			var wn := Vector3.ZERO
			var wseg := -1
			for si in segs.size():
				var i := segs[si]
				for j in BC.N:
					var d := _bc._seg_seg(oc[0][i], oc[1][i], pc[0][j], pc[1][j])
					var pen := BC.RADIUS[i] + BC.RADIUS[j] - d
					if pen > worst:
						var c1: Vector3 = (oc[0][i] as Vector3).lerp(oc[1][i], _bc._s)
						var c2: Vector3 = (pc[0][j] as Vector3).lerp(pc[1][j], _bc._t)
						var n := c1 - c2
						if n.length_squared() < 1e-8:
							n = Vector3.UP
						worst = pen
						wn = n.normalized()
						wseg = si
			if wseg < 0:
				continue
			any = true
			var push := wn * (worst - DECLIP_TOL + 0.005)
			var endc := (FighterPose.HAND_L if arm else FighterPose.FOOT_L) + s
			var polec := (FighterPose.ELBOW_L if arm else FighterPose.KNEE_L) + s
			if wseg < 2:
				# Upper arm / thigh / forearm / shin: turn the elbow / knee away (bounded).
				var pole: Vector3 = k.pose.v[polec]
				var np := (pole.normalized() + ri * wn * 0.5).normalized()
				var ang := pole0[limb].angle_to(np)
				var pmax := pole_max if arm else DECLIP_POLE_MAX_LEG
				if ang > pmax:
					np = pole0[limb].slerp(np, pmax / ang)
				k.pose.v[polec] = np * maxf(pole.length(), 1e-3)
				if wseg == 0:
					push *= 0.5
			var e := k.root * (k.pose.v[endc] as Vector3) + push
			var dv := e - end0[limb]
			if dv.length() > lim[limb]:
				e = end0[limb] + dv.normalized() * lim[limb]
			e.y = maxf(e.y, 0.07 if arm else 0.085)
			k.pose.v[endc] = ri * e
			if arm and held[s] >= 0 and held[s] != BC.HEAD and held[s] != BC.NECK:
				# A grip slides along the part it holds: back onto that surface.
				_settle_on(k, s, pc, held[s])
		if not any:
			return


## Glove s of key k back onto partner capsule j (GRIP_SETTLE off its surface).
func _settle_on(k: GKey, s: int, pc: Array, j: int) -> void:
	var BC := BodyCollision
	var g := BC.GLOVE_L + s
	for it in 3:
		var oc := _key_caps(k, Transform3D.IDENTITY)
		var d := _bc._seg_seg(oc[0][g], oc[1][g], pc[0][j], pc[1][j]) - BC.RADIUS[g] - BC.RADIUS[j]
		if absf(d - GRIP_SETTLE) < 0.004:
			return
		var c1: Vector3 = (oc[0][g] as Vector3).lerp(oc[1][g], _bc._s)
		var c2: Vector3 = (pc[0][j] as Vector3).lerp(pc[1][j], _bc._t)
		var n := (c1 - c2).normalized() if (c1 - c2).length_squared() > 1e-8 else Vector3.UP
		var e := k.root * (k.pose.v[FighterPose.HAND_L + s] as Vector3) - n * (d - GRIP_SETTLE)
		e.y = maxf(e.y, 0.07)
		k.pose.v[FighterPose.HAND_L + s] = k.root.inverse() * e


## Limbs cleared per ground hold: [state, role, legs, arms]. Only limbs that wrap or lock
## round the partner (the rest are authored clear, and the technique keys are built from
## these holds, so their limbs stay as they are).
const DECLIP_LIMBS := [
	[&"side_control", &"top", false, true],
	[&"side_control", &"bottom", false, true],
	[&"guard", &"bottom", true, false],
	[&"half_guard", &"bottom", true, false],
	[&"back", &"bottom", false, true],
	[&"back", &"top", false, true],
]


## Limb clearance of the ground holds of `role` against the partner's current keys.
func _declip_ground(role: StringName) -> void:
	if _bc == null:
		_bc = BodyCollision.new()
	for e: Array in DECLIP_LIMBS:
		if e[1] != role:
			continue
		var st: StringName = e[0]
		var other := &"bottom" if role == &"top" else &"top"
		var bt := xf_bottom_to_top(st)
		var to_me := bt if role == &"top" else bt.affine_inverse()
		_declip(_key(st, role), _key_caps(_key(st, other), to_me), 40, e[2], e[3])


## Limb clearance of both clinch roles (held at CLINCH distance, facing).
func _declip_clinch() -> void:
	if _bc == null:
		_bc = BodyCollision.new()
	var c: GKey = hold[&"clinch"][&"control"]
	var h: GKey = hold[&"clinch"][&"held"]
	var l: Vector3 = LAYOUT[&"clinch"]
	for pass_i in 3:
		# Smaller elbow turn: the clinch is entered from the standing guard in 0.2 s.
		_declip(c, _key_caps(h, xf_facing(l.x)), 40, false, true, 0.2, 0.12)
		_declip(h, _key_caps(c, xf_facing(l.x)), 40, false, true, 0.2, 0.12)


## Gripping gloves of key `k` onto the nearest partner capsule of `pc` (k's node frame):
## the glove capsule ends GRIP_SETTLE off that surface (one glove thickness off the body).
## A glove counts as gripping when its key marks it, or (holds) when it is already within
## 5 cm of the partner.
const GRIP_SETTLE := 0.005
## Axis point each _grip aimed at, by pose instance id * 2 + hand (build time).
var _grip_aim := {}


func _settle_grips(k: GKey, pc: Array, marked_only: bool, off := GRIP_SETTLE) -> void:
	var BC := BodyCollision
	if _bc == null:
		_bc = BodyCollision.new()
	var ri := k.root.inverse()
	for s in 2:
		var g := BC.GLOVE_L + s
		var tj := -1
		var aim_key := k.pose.get_instance_id() * 2 + s
		if _grip_aim.has(aim_key):
			# The partner capsule whose axis passes nearest the aimed point.
			var aim: Vector3 = _grip_aim[aim_key]
			var bd := INF
			for j in BC.N:
				var dj := _bc._seg_seg(aim, aim, pc[0][j], pc[1][j]) - BC.RADIUS[j]
				if dj < bd:
					bd = dj
					tj = j
		for it in 6:
			var oc := _key_caps(k, Transform3D.IDENTITY)
			var best := INF
			var bj := -1
			var n := Vector3.ZERO
			for j in BC.N:
				if tj >= 0 and j != tj:
					continue
				var d := _bc._seg_seg(oc[0][g], oc[1][g], pc[0][j], pc[1][j]) - BC.RADIUS[g] - BC.RADIUS[j]
				if d < best:
					bj = j
					best = d
					var c1: Vector3 = (oc[0][g] as Vector3).lerp(oc[1][g], _bc._s)
					var c2: Vector3 = (pc[0][j] as Vector3).lerp(pc[1][j], _bc._t)
					n = (c1 - c2).normalized() if (c1 - c2).length_squared() > 1e-8 else Vector3.UP
			# The part held is the nearest one as authored; it stays the target.
			if tj < 0:
				tj = bj
			var gripping := k.grip_mask[s] > 0.5 if marked_only else (k.grip_mask[s] > 0.5 or best < 0.05)
			if not gripping or absf(best - off) < 0.004:
				break
			var e := k.root * (k.pose.v[FighterPose.HAND_L + s] as Vector3) - n * (best - off)
			e.y = maxf(e.y, 0.07)
			k.pose.v[FighterPose.HAND_L + s] = ri * e


## Grips of all holds and techniques settled on the partner's hold capsules.
func _settle_all_grips() -> void:
	# Holds whose arms were cleared (DECLIP_LIMBS, clinch) keep their gloves as cleared.
	for st: StringName in GROUND_STATES:
		var bt := xf_bottom_to_top(st)
		for role: StringName in [&"top", &"bottom"]:
			var cleared := false
			for e: Array in DECLIP_LIMBS:
				if e[0] == st and e[1] == role and e[3]:
					cleared = true
			if cleared:
				continue
			var other := &"bottom" if role == &"top" else &"top"
			var pc := _key_caps(_key(st, other), bt if role == &"top" else bt.affine_inverse())
			_settle_grips(_key(st, role), pc, false)

	for id: StringName in techs:
		for st: StringName in techs[id]:
			if not LAYOUT.has(st) or not GROUND_STATES.has(st):
				continue
			var role := &"top" if id == &"advance" else &"bottom"
			var other := &"bottom" if role == &"top" else &"top"
			var bt := xf_bottom_to_top(st)
			var pc := _key_caps(_key(st, other), bt if role == &"top" else bt.affine_inverse())
			# A partner moved by this technique (reaction) carries the grips on a rigid offset
			# that only approximates his surface: settle those a little further out.
			var rk := _react_kind(st, id)
			var gain := 0.035 if rk == RX_HIP_BUMP else 0.015
			for e: Array in techs[id][st]:
				# (The mount post-up only turns his knees: no rigid offset there.)
				var rw := _mount_bridge_w(float(e[0])) if rk == RX_BRIDGE_MOUNT else _react_weight(rk, float(e[0]))
				var off := GRIP_SETTLE + gain * rw
				_settle_grips(e[1] as GKey, pc, true, off)

