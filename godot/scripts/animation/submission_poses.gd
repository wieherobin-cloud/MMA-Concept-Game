class_name SubmissionPoses
extends RefCounted
## Poses of BOTH fighters in the submissions of the ground positions, by submission id; the
## rear-naked choke is in GrapplePoses. Rules and names: GrappleData.SUBS and MORE_SUBS,
## docs/aufgabegriffe.md. The ones that leave the position (armbar, triangle, ankle lock) have
## their keys in SubmissionKeys.
##
## Each fighter has a way into the lock (`way`: passing keys, then the locked key) and a second key
## for the end of the squeeze. The way follows the attacker's &"choke_sink", the squeeze the progress
## (CombatAnimState.choke), so the picture keeps moving until the tap. What the keys change about the
## hold goes on top of whatever the body does, as GrapplePoses._choke does it.
##
## The key numbers (channel -> value, FighterPose goals) were found by a search over the body
## capsules (BodyCollision): grips on the part they hold, nothing inside the other body by more than
## a squeeze of 1 to 3 cm. Pictures: tools/qa/qa_closeup.gd --case=sub_side_control (sub_mount, sub_guard).

const LET_GO := 0.5
## After letting go, for this long whatever comes next (an escape, the bell) may not throw a limb about
## (FighterAnimator._ease_limbs).
const CALM := 0.9
## Way back out of a submission that has left the position.
const LET_GO_FAR := 1.2
## Time after the tap at which the loser on his back lowers his legs from the guard.
const FEET_DOWN := GrappleData.POST_FIGHT_STANDUP_DELAY + GrappleData.POST_FIGHT_UNTANGLE + 0.15
const LOCKED_AT := 0.9
## The defender follows the attacker at most this fast (1/s): after an own move he may be late.
const FOLLOW := 3.5
const TAP_RATE := 9.0

## submission -> role -> { lock, finish: channels that differ from the hold; via: [progress, { hand:
## node-frame spot in the BOTTOM's frame }]; grips: gloves that hold the partner (left, right) }
const KEYS := {
	&"americana": {
		&"top": {
			grips = Vector2(1.0, 1.0),
			via = [[0.35, { 0: Vector3(-0.04, 0.38, 0.03) }], [0.7, { 0: Vector3(-0.40, 0.17, -0.24) }]],
			lock = {
				FighterPose.HIP_POS: Vector3(-0.069, 0.247, 0.160), FighterPose.HIP_ROT: Vector3(0.904, -0.449, -0.311),
				FighterPose.SPINE_ROT: Vector3(0.564, 0.243, 0.552), FighterPose.NECK_ROT: Vector3(0.749, -0.453, 0.000),
				FighterPose.CLAV_L: Vector3(0.249, -0.556, 0.000), FighterPose.CLAV_R: Vector3(0.296, 0.105, 0.004),
				FighterPose.HAND_L: Vector3(-0.476, 0.047, 0.648), FighterPose.HAND_R: Vector3(-0.438, 0.200, 0.910),
				FighterPose.ELBOW_L: Vector3(0.954, 0.299, -0.034), FighterPose.ELBOW_R: Vector3(-0.240, -0.190, -0.952),
			},
			finish = {
				FighterPose.HIP_POS: Vector3(-0.045, 0.226, 0.191), FighterPose.HIP_ROT: Vector3(0.912, -0.436, -0.325),
				FighterPose.SPINE_ROT: Vector3(0.587, 0.226, 0.539), FighterPose.NECK_ROT: Vector3(0.749, -0.453, 0.001),
				FighterPose.CLAV_L: Vector3(0.250, -0.817, -0.000), FighterPose.CLAV_R: Vector3(0.296, 0.104, 0.004),
				FighterPose.HAND_L: Vector3(-0.477, 0.048, 0.603), FighterPose.HAND_R: Vector3(-0.359, 0.162, 0.910),
				FighterPose.ELBOW_L: Vector3(0.834, 0.455, 0.313), FighterPose.ELBOW_R: Vector3(-0.510, -0.109, -0.853),
			},
		},
		&"bottom": {
			grips = Vector2.ZERO,
			via = [],
			lock = {
				FighterPose.HAND_L: Vector3(0.300, 0.300, 0.420), FighterPose.HAND_R: Vector3(-0.485, 0.743, 0.070),
				FighterPose.ELBOW_L: Vector3(0.954, -0.212, -0.212), FighterPose.ELBOW_R: Vector3(-0.670, 0.034, 0.741),
			},
			finish = {
				FighterPose.HIP_ROT: Vector3(-0.014, 0.117, 0.049), FighterPose.SPINE_ROT: Vector3(-0.003, 0.042, 0.022),
				FighterPose.HAND_L: Vector3(0.300, 0.300, 0.420), FighterPose.HAND_R: Vector3(-0.496, 0.621, 0.074),
				FighterPose.ELBOW_L: Vector3(0.954, -0.212, -0.212), FighterPose.ELBOW_R: Vector3(0.216, -0.676, 0.705),
			},
		},
	},
	&"arm_triangle": {
		&"top": {
			grips = Vector2(1.0, 1.0),
			via = [[0.5, { 0: Vector3(-0.28, 0.30, -0.62), 1: Vector3(0.32, 0.34, -0.55) }]],
			lock = {
				FighterPose.HIP_POS: Vector3(-0.008, 0.385, -0.022), FighterPose.HIP_ROT: Vector3(1.089, 0.068, 0.048),
				FighterPose.SPINE_ROT: Vector3(0.616, 0.545, 0.773), FighterPose.NECK_ROT: Vector3(0.116, -0.153, 0.056),
				FighterPose.CLAV_L: Vector3(0.109, 0.027, -0.003), FighterPose.CLAV_R: Vector3(0.194, 0.053, 0.000),
				FighterPose.HAND_L: Vector3(-0.170, 0.051, 0.634), FighterPose.HAND_R: Vector3(-0.243, 0.137, 0.567),
				FighterPose.ELBOW_L: Vector3(0.336, -0.511, -0.791), FighterPose.ELBOW_R: Vector3(-0.889, -0.012, -0.457),
				FighterPose.MISC: Vector3(0.100, 1.000, 1.000),
			},
			finish = {
				FighterPose.HIP_POS: Vector3(-0.008, 0.385, -0.022), FighterPose.HIP_ROT: Vector3(1.096, 0.068, 0.044),
				FighterPose.SPINE_ROT: Vector3(0.614, 0.593, 0.803), FighterPose.NECK_ROT: Vector3(0.055, -0.321, 0.119),
				FighterPose.CLAV_L: Vector3(0.105, 0.032, -0.007), FighterPose.CLAV_R: Vector3(0.194, 0.053, -0.001),
				FighterPose.HAND_L: Vector3(-0.173, 0.050, 0.634), FighterPose.HAND_R: Vector3(-0.246, 0.135, 0.567),
				FighterPose.ELBOW_L: Vector3(0.384, -0.549, -0.742), FighterPose.ELBOW_R: Vector3(-0.885, -0.030, -0.464),
				FighterPose.MISC: Vector3(0.100, 1.000, 1.000),
			},
		},
		&"bottom": {
			grips = Vector2.ZERO,
			via = [[0.45, { 0: Vector3(0.20, 0.42, -0.42) }]],
			lock = {
				FighterPose.NECK_ROT: Vector3(-0.470, -0.001, 0.022), FighterPose.HAND_L: Vector3(-0.151, 0.825, 0.361),
				FighterPose.HAND_R: Vector3(-0.300, 0.250, 0.420), FighterPose.ELBOW_L: Vector3(0.431, -0.487, 0.760),
				FighterPose.ELBOW_R: Vector3(-0.943, -0.314, 0.105),
			},
			finish = {
				FighterPose.NECK_ROT: Vector3(-0.493, -0.002, 0.052), FighterPose.HAND_L: Vector3(-0.154, 0.829, 0.363),
				FighterPose.HAND_R: Vector3(-0.300, 0.250, 0.420), FighterPose.ELBOW_L: Vector3(0.426, -0.471, 0.773),
				FighterPose.ELBOW_R: Vector3(-0.943, -0.314, 0.105),
			},
		},
	},
	&"guillotine": {
		&"top": {
			grips = Vector2.ZERO,
			via = [],
			lock = {
				FighterPose.HIP_POS: Vector3(-0.220, 0.448, -0.001), FighterPose.HIP_ROT: Vector3(1.246, 0.471, -0.346),
				FighterPose.SPINE_ROT: Vector3(0.531, 0.123, 0.292), FighterPose.NECK_ROT: Vector3(-0.006, -0.027, 0.050),
				FighterPose.HAND_L: Vector3(0.340, 0.066, 0.552), FighterPose.HAND_R: Vector3(-0.343, 0.061, 0.549),
				FighterPose.ELBOW_L: Vector3(0.694, 0.580, -0.425), FighterPose.ELBOW_R: Vector3(-0.646, 0.545, -0.535),
				FighterPose.MISC: Vector3(0.100, 1.000, 1.000),
			},
			finish = {
				FighterPose.HIP_POS: Vector3(-0.267, 0.441, -0.023), FighterPose.HIP_ROT: Vector3(1.224, 0.475, -0.468),
				FighterPose.SPINE_ROT: Vector3(0.568, 0.184, 0.420), FighterPose.NECK_ROT: Vector3(-0.158, -0.032, 0.072),
				FighterPose.HAND_L: Vector3(0.336, 0.063, 0.558), FighterPose.HAND_R: Vector3(-0.340, 0.060, 0.553),
				FighterPose.ELBOW_L: Vector3(0.687, 0.584, -0.433), FighterPose.ELBOW_R: Vector3(-0.680, 0.537, -0.499),
				FighterPose.MISC: Vector3(0.100, 1.000, 1.000),
			},
		},
		&"bottom": {
			grips = Vector2(1.0, 1.0),
			via = [[0.45, { 1: Vector3(-0.44, 0.52, -0.26) }]],
			lock = {
				FighterPose.HIP_POS: Vector3(0.012, -0.105, 0.140), FighterPose.HIP_ROT: Vector3(-0.110, -0.214, -0.026),
				FighterPose.SPINE_ROT: Vector3(1.043, -0.072, 0.701), FighterPose.NECK_ROT: Vector3(0.564, -0.263, -0.066),
				FighterPose.CLAV_L: Vector3(0.097, 0.041, -0.002), FighterPose.CLAV_R: Vector3(0.843, -0.148, 0.000),
				FighterPose.HAND_L: Vector3(0.066, 0.260, 0.476), FighterPose.HAND_R: Vector3(0.017, 0.189, 0.394),
				FighterPose.ELBOW_L: Vector3(0.928, -0.369, -0.061), FighterPose.ELBOW_R: Vector3(0.042, -0.998, 0.048),
				FighterPose.FOOT_L: Vector3(0.075, -0.600, 0.644), FighterPose.FOOT_R: Vector3(-0.069, -0.604, 0.617),
				FighterPose.KNEE_L: Vector3(0.587, 0.113, 0.802), FighterPose.KNEE_R: Vector3(-0.885, -0.282, 0.371),
				FighterPose.MISC: Vector3(0.150, 1.000, 1.000),
			},
			finish = {
				FighterPose.HIP_POS: Vector3(0.015, -0.120, 0.131), FighterPose.HIP_ROT: Vector3(-0.127, -0.362, -0.107),
				FighterPose.SPINE_ROT: Vector3(1.194, -0.024, 0.829), FighterPose.NECK_ROT: Vector3(0.595, -0.444, -0.112),
				FighterPose.CLAV_L: Vector3(0.105, 0.054, -0.004), FighterPose.CLAV_R: Vector3(1.134, -0.248, -0.010),
				FighterPose.HAND_L: Vector3(0.068, 0.276, 0.482), FighterPose.HAND_R: Vector3(0.022, 0.195, 0.394),
				FighterPose.ELBOW_L: Vector3(0.916, -0.375, -0.143), FighterPose.ELBOW_R: Vector3(0.157, -0.987, 0.037),
				FighterPose.FOOT_L: Vector3(0.087, -0.594, 0.659), FighterPose.FOOT_R: Vector3(-0.070, -0.601, 0.638),
				FighterPose.KNEE_L: Vector3(0.655, -0.054, 0.754), FighterPose.KNEE_R: Vector3(-0.912, -0.318, 0.259),
				FighterPose.MISC: Vector3(0.150, 1.000, 1.000),
			},
		},
	},
}

## Free hand that taps: [role, hand, spot in the bottom's frame, how far it lifts].
const TAPS := {
	&"americana": [&"bottom", 0, Vector3(0.28, 0.44, -0.30), Vector3(0.05, 0.12, 0.04)],
	&"arm_triangle": [&"bottom", 1, Vector3(-0.20, 0.52, -0.30), Vector3(-0.08, 0.10, 0.03)],
	&"guillotine": [&"top", 1, Vector3(0.40, 0.055, -0.08), Vector3(0.0, 0.14, 0.03)],
	&"armbar": [&"bottom", 1, Vector3(-0.10, 0.44, -0.30), Vector3(-0.06, 0.13, 0.03)],
	&"triangle": [&"top", 0, Vector3(-0.42, 0.055, 0.12), Vector3(-0.02, 0.15, 0.0)],
	&"ankle_lock": [&"bottom", 0, Vector3(0.42, 0.055, -0.12), Vector3(0.03, 0.15, 0.0)],
}

class Moves:
	extends RefCounted
	var way: Array = []
	var finish: GrapplePoses.GKey

## The submission shown (kept until it has let go) and whether this fighter applies it.
var _id := &""
var _mine := false
## 0..1: how far this fighter is in the submission (the cover-up gives way to it).
var weight := 0.0

var _gp: GrapplePoses
var _sides := {}
var _rest: GrapplePoses.GKey
var _t := 0.0
var _state := &""
var _tap_t0 := -1.0
## The takedown shown last was a standing guillotine.
var pulled := false
## Its keys: role -> [[time share, GKey], ..., the lock in the guard].
var pull := {}
var _tap_w := 0.0
var _out_t := -INF
var _a := FighterPose.new()
var _b := FighterPose.new()
var _c := FighterPose.new()


## After every hold of `gp` is final.
func build(gp: GrapplePoses) -> void:
	_gp = gp
	for id: StringName in KEYS:
		_build_sub(id, KEYS[id])
	for id: StringName in SubmissionKeys.KEYS:
		_build_sub(id, SubmissionKeys.KEYS[id])
	for role: StringName in SubmissionKeys.PULL:
		var way: Array = []
		for v: Array in SubmissionKeys.PULL[role]:
			var k := _key(gp.hold[&"guard"][role], v[2], Vector2.ZERO)
			k.root = Basis(Vector3(1.0, 0.0, 0.0), v[1])
			way.append([v[0], k])
		way.append([1.0, _sides[&"guillotine"][role].way.back()[1]])
		pull[role] = way
	gp._cur_key = null
	# Tapped out on his knees: sits back on his heels, hands on his thighs.
	var g: GrapplePoses.GKey = gp.hold[&"guard"][&"top"]
	_rest = _key(g, {}, Vector2.ZERO)
	gp._use(_rest)
	var p := _rest.pose
	p.v[FighterPose.HIP_POS] += Vector3(0.0, -0.13, -0.16)
	p.v[FighterPose.HIP_ROT] = Vector3(0.25, 0.0, 0.0)
	p.v[FighterPose.SPINE_ROT] = Vector3(0.55, 0.0, 0.0)
	p.v[FighterPose.NECK_ROT] = Vector3(0.6, 0.0, 0.0)
	p.v[FighterPose.MISC] = Vector3(0.1, 1.0, 1.0)
	gp.rig.apply(p)
	for s in 2:
		var sg := 1.0 if s == 0 else -1.0
		var hand := gp.rig.hip_joint_pos[s].lerp(gp.rig.knee_pos[s], 0.72) + Vector3(0.0, 0.12, 0.0)
		gp._arm(p, s, hand, Vector3(0.9 * sg, 0.1, -0.4))


func _build_sub(id: StringName, roles: Dictionary) -> void:
	var st: StringName = GrappleData.sub_state(id)
	_sides[id] = {}
	for role: StringName in roles:
		var d: Dictionary = roles[role]
		var hk: GrapplePoses.GKey = _gp.hold[st][role]
		var side := Moves.new()
		var lock := _key(hk, d.lock, d.grips)
		side.finish = _key(hk, d.finish, d.grips)
		for v: Array in d.get("steps", []):
			side.way.append([v[0], _key(hk, v[1], d.grips), true])
		for v: Array in d.get("via", []):
			var k := _gp._mid_key(hk, lock, v[0])
			for s: int in v[1]:
				k.pose.v[FighterPose.HAND_L + s] = k.root.inverse() * _own(st, role, v[1][s])
			side.way.append([v[0], k, true])
		side.way.append([1.0, lock])
		_gp._tech_grips(st, role, side.way + [[1.0, side.finish]])
		for e: Array in side.way + [[1.0, side.finish]]:
			(e[1] as GrapplePoses.GKey).grip_mask = d.grips
		_sides[id][role] = side


func _key(hk: GrapplePoses.GKey, d: Dictionary, grips: Vector2) -> GrapplePoses.GKey:
	var k := GrapplePoses.GKey.new()
	k.pose.assign(hk.pose)
	k.root = hk.root
	k.live = 0.0
	k.grip_mask = grips
	for ch: int in d:
		k.pose.v[ch] = d[ch]
	return k


## Spot in the bottom's node frame -> this fighter's.
static func _own(st: StringName, role: StringName, p: Vector3) -> Vector3:
	return GrapplePoses.bottom_to_top(st, p) if role == &"top" else p


## He has just let go of a submission, or has just been let go.
func leaving(t: float) -> bool:
	return t - _out_t < CALM


## Adds the submission of the current hold to `out` (root xf).
func apply(a: CombatAnimState, out: FighterPose, xf: Transform3D, t: float) -> void:
	var dt := clampf(t - _t, 0.0, 0.1)
	_t = t
	var wanted := a.sub
	var mine := a.sub_mine
	if a.grapple != _state:
		if weight > 0.0:
			_out_t = t
		# The standing guillotine comes down with the lock on (GrapplePoses._pull_down).
		weight = 1.0 if _state == &"takedown" and pulled and a.grapple == &"guard" else 0.0
		_state = a.grapple
		_id = wanted if weight > 0.0 else &""
		_mine = mine
	if not GrapplePoses.is_ground(_state):
		weight = 0.0
		_tap_t0 = -1.0
		_tap_w = 0.0
		return
	var since := _since_tap(a, t)
	var holding := a.tapped and since < GrapplePoses.TAP_HOLD
	var goal := 0.0
	if _sides.has(wanted) and GrappleData.sub_state(wanted) == _state:
		var act := a.grapple_action if mine else a.opp_grapple_action
		if holding or act == &"choking":
			goal = 1.0
		elif act == &"choke_sink":
			var at := a.grapple_action_time if mine else a.opp_grapple_action_time
			var al := a.grapple_action_len if mine else a.opp_grapple_action_len
			goal = clampf(at / maxf(al, 0.01) / LOCKED_AT, 0.0, 1.0)
		if not mine and a.grapple_action != &"" and a.grapple_action != &"hand_fight":
			goal = 0.0  # busy with a move of his own
	var back := 1.0 / LET_GO
	if SubmissionKeys.KEYS.has(_id):
		back = 1.0 / LET_GO_FAR
	if goal > 0.0 and (wanted != _id or mine != _mine):
		if weight > 0.0:
			# Still on the way out of another one.
			goal = 0.0
			back = 1.0 / LET_GO
		else:
			_id = wanted
			_mine = mine
	if goal <= 0.0 and weight > 0.0:
		_out_t = t
	weight = move_toward(weight, goal, dt * (FOLLOW if goal > weight else back))
	_tap_w += ((1.0 if holding and not _mine else 0.0) - _tap_w) * (1.0 - exp(-TAP_RATE * dt))
	if not _sides.has(_id):
		return
	var role := a.grapple_role
	if weight > 0.0:
		_add(a, out, _state, role, _mine, t)
	if not _mine:
		if _tap_w > 0.002:
			_tap(out, xf, _state, role, t)
		if role == &"top" and since > GrapplePoses.TAP_HOLD:
			_sit_back(out, GrapplePoses._smooth((since - GrapplePoses.TAP_HOLD - 0.25) / 0.9), _rest)
		elif role == &"bottom" and _state == &"guard" and since > FEET_DOWN:
			# The winner gets up from between his legs: he sets his feet down.
			_sit_back(out, GrapplePoses._smooth((since - FEET_DOWN) / 0.8), _gp.hold[&"mount"][&"bottom"])


func _add(a: CombatAnimState, out: FighterPose, st: StringName, role: StringName, mine: bool, t: float) -> void:
	var side: Moves = _sides[_id][role]
	var hk: GrapplePoses.GKey = _gp.hold[st][role]
	var x := Transform3D(hk.root, Vector3.ZERO)
	_b.assign(hk.pose)
	_gp._apply_grip_fix(_b, hk, a)
	_a.assign(_b)
	var lv := _gp.live
	_gp._play_tech(_a, x, side.way, weight, a)
	# The squeeze: deeper with the progress, in pulls.
	var sq := clampf(a.choke, 0.0, 1.0)
	sq = clampf(sq + 0.10 * sq * sin(t * 5.0), 0.0, 1.0) * weight
	if sq > 0.0:
		_c.assign(_a)
		_gp._blend_poses(_a, _c, x, side.finish.pose, x, sq)
		for s in 2:
			_a.v[FighterPose.HAND_L + s] += _gp._grip_off(side.finish, a, s) * sq
	_gp.live = lv
	for ch in FighterPose.COUNT:
		out.v[ch] += _a.v[ch] - _b.v[ch]
	if not mine and a.grapple_action == &"hand_fight":
		# Every press of the defence is a jerk against the hold.
		var u := clampf(a.grapple_action_time / maxf(a.grapple_action_len, GrapplePoses.HAND_FIGHT_TIME), 0.0, 1.0)
		var j := sin(PI * u) * weight
		if role == &"top":
			# The head stays in the arm: he twists against it, hips and trunk.
			out.v[FighterPose.SPINE_ROT] += Vector3(0.0, 0.03, 0.03) * j
			out.v[FighterPose.HIP_ROT] += Vector3(0.0, 0.0, 0.04) * j
		else:
			out.v[FighterPose.SPINE_ROT] += Vector3(0.06, 0.05, 0.05) * j
			out.v[FighterPose.HAND_R if st == &"mount" else FighterPose.HAND_L] += Vector3(0.0, 0.02, 0.05) * j


## The free hand slaps the other one (or the mat) for as long as the hold is on.
func _tap(out: FighterPose, xf: Transform3D, st: StringName, role: StringName, t: float) -> void:
	var d: Array = TAPS[_id]
	var s: int = d[1]
	var at := _own(st, role, (d[2] as Vector3) + (d[3] as Vector3) * absf(sin(t * TAU * 2.0)))
	var ch := FighterPose.HAND_L + s
	out.v[ch] = out.v[ch].lerp(xf.affine_inverse() * at, _tap_w)


func _sit_back(out: FighterPose, w: float, to: GrapplePoses.GKey) -> void:
	if w <= 0.0:
		return
	_c.assign(out)
	var x := Transform3D(to.root, Vector3.ZERO)
	_gp._blend_poses(out, _c, x, to.pose, x, w)


func _since_tap(a: CombatAnimState, t: float) -> float:
	if not a.tapped:
		_tap_t0 = -1.0
		return -1.0
	if _tap_t0 < 0.0 or t < _tap_t0:
		_tap_t0 = t
	return t - _tap_t0
